import XCTest
@testable import CameraCore

final class AlertTimingTests: XCTestCase {
    /// Grup de 3 camere (50, 53, 56), o camera doar spre Cluj (80), una doar spre Bucuresti (100).
    func cameras() -> [Camera] {
        [Synthetic.camera("1", km: 50), Synthetic.camera("2", km: 53), Synthetic.camera("3", km: 56),
         Synthetic.camera("opus", km: 80, sens: .spreCluj),
         Synthetic.camera("4", km: 100, sens: .spreBucuresti)]
    }

    func testSpreBucuresti() {
        let e = AlertEngine(route: Synthetic.route(), cameras: cameras())
        let d = Drive(engine: e, startKm: 0)
        d.go(to: 150)
        let f = d.fires
        XCTAssertEqual(f.map { $0.alert.kind }, [.before, .after, .before, .after])
        XCTAssertEqual(f[0].km, 40, accuracy: 0.15)     // 10 km inainte de prima camera
        XCTAssertEqual(f[1].km, 58.5, accuracy: 0.15)   // 2,5 km dupa ultima
        XCTAssertEqual(f[2].km, 90, accuracy: 0.15)
        XCTAssertEqual(f[3].km, 102.5, accuracy: 0.15)
        XCTAssertEqual(f[0].alert.text, "Atenție: 3 camere în următorii 16 km — prima: Cam 1")
        XCTAssertEqual(f[1].alert.text, "Ai trecut de cele 3 camere")
        XCTAssertEqual(f[2].alert.text, "Atenție: cameră rovinietă în 10 km — Cam 4")
        // camera de pe sensul opus (km 80) nu da alerta
        XCTAssertFalse(f.contains { abs($0.km - 70) < 1 || $0.alert.cameraName == "Cam opus" })
        // alertele de dinainte neconfirmate se opresc cand treci de prima camera
        XCTAssertEqual(d.cancels(.passedCamera).count, 2)
    }

    func testSpreCluj() {
        let e = AlertEngine(route: Synthetic.route(), cameras: cameras())
        let d = Drive(engine: e, startKm: 150)
        d.autoConfirm = true
        d.go(to: 0)
        let f = d.fires
        XCTAssertEqual(f.map { $0.alert.kind }, [.before, .after, .before, .after])
        XCTAssertEqual(f[0].km, 90, accuracy: 0.15)     // camera „opus” e acum pe sensul meu
        XCTAssertEqual(f[1].km, 77.5, accuracy: 0.15)
        XCTAssertEqual(f[2].km, 66, accuracy: 0.15)     // grupul 56-53-50 incepe cu 56
        XCTAssertEqual(f[3].km, 47.5, accuracy: 0.15)
        XCTAssertEqual(f[2].alert.cameraName, "Cam 3")
        XCTAssertFalse(f.contains { $0.alert.cameraName == "Cam 4" })
    }

    func testNoDoubleAlertSameGroup() {
        let e = AlertEngine(route: Synthetic.route(), cameras: [Synthetic.camera("x", km: 50)])
        let d = Drive(engine: e, startKm: 0)
        d.autoConfirm = true
        d.go(to: 42)
        // zgomot GPS si opriri scurte in zona
        d.go(to: 41.85); d.go(to: 42.1); d.wait(30, speedKmh: 20); d.go(to: 45)
        XCTAssertEqual(d.fires.filter { $0.alert.kind == .before }.count, 1)
    }

    func testResetAfterLeavingZoneAndUTurn() {
        let e = AlertEngine(route: Synthetic.route(), cameras: [Synthetic.camera("x", km: 50)])
        let d = Drive(engine: e, startKm: 0)
        d.autoConfirm = true
        d.go(to: 100)
        d.go(to: 0)    // intoarcere: sens nou, aceeasi camera („ambele”) da din nou alerta
        let f = d.fires
        XCTAssertEqual(f.map { $0.alert.kind }, [.before, .after, .before, .after])
        XCTAssertEqual(f[2].km, 60, accuracy: 0.15)
        XCTAssertEqual(f[3].km, 47.5, accuracy: 0.15)
    }

    func testParkedNoAlerts() {
        let e = AlertEngine(route: Synthetic.route(), cameras: [Synthetic.camera("x", km: 50)])
        let d = Drive(engine: e, startKm: 30)
        d.go(to: 35)
        d.wait(150)                         // parcat 2,5 minute
        XCTAssertTrue(e.status.parked)
        d.go(to: 41, speedKmh: 5)           // se misca incet, tot pauza
        XCTAssertTrue(d.fires.isEmpty)
        d.go(to: 45, speedKmh: 60)          // pleaca
        XCTAssertEqual(d.fires.count, 1)
        XCTAssertGreaterThan(d.fires[0].km, 41)
    }

    func testOffRoute() {
        let e = AlertEngine(route: Synthetic.route(), cameras: [Synthetic.camera("x", km: 50),
                                                                Synthetic.camera("departe", km: 150)])
        let d = Drive(engine: e, startKm: 30)
        d.go(to: 48, offsetKm: 5)            // paralel cu traseul, la 5 km
        XCTAssertFalse(e.status.onRoute)
        XCTAssertNil(e.status.direction)
        XCTAssertEqual(d.fires.count, 1)
        XCTAssertTrue(d.fires[0].alert.offRoute)
        // sub 10 km in linie dreapta: sqrt(5^2 + 8.66^2) = 10 -> km ~41,34
        XCTAssertEqual(d.fires[0].km, 41.4, accuracy: 0.15)
    }

    func testOffRouteOnlyWhenApproaching() {
        let e = AlertEngine(route: Synthetic.route(), cameras: [Synthetic.camera("x", km: 50)])
        let d = Drive(engine: e, startKm: 52)
        d.go(to: 60, offsetKm: 5)            // ma departez de camera
        XCTAssertTrue(d.fires.isEmpty)
    }
}

final class ConfirmationTests: XCTestCase {
    func makeAtBefore() -> (AlertEngine, Drive) {
        let e = AlertEngine(route: Synthetic.route(), cameras: [Synthetic.camera("x", km: 50)])
        let d = Drive(engine: e, startKm: 30)
        d.go(to: 40.5)
        XCTAssertEqual(e.active?.kind, .before)
        return (e, d)
    }

    func testBeforeRepeatsEveryMinuteMaxTen() {
        let (e, d) = makeAtBefore()
        d.wait(60 * 12, speedKmh: 90)        // sta pe loc (fara sa treaca de camera)
        XCTAssertEqual(d.repeats, Array(1...10))
        XCTAssertEqual(d.cancels(.expired).count, 1)
        XCTAssertNil(e.active)
    }

    func testBeforeConfirmStopsRepeats() {
        let (e, d) = makeAtBefore()
        d.wait(130, speedKmh: 90)
        XCTAssertEqual(d.repeats, [1, 2])
        let id = e.active!.id
        let ev = e.confirm(alertId: id)
        XCTAssertEqual(ev.count, 1)
        guard case .confirmed(let a) = ev[0] else { return XCTFail() }
        XCTAssertEqual(a.kind, .before)
        d.wait(300, speedKmh: 90)
        XCTAssertEqual(d.repeats, [1, 2])
        XCTAssertNil(e.active)
    }

    func testStaleConfirmIgnored() {
        let (e, _) = makeAtBefore()
        XCTAssertTrue(e.confirm(alertId: "alt-id").isEmpty)
        XCTAssertNotNil(e.active)
    }

    func testBeforeStopsWhenPassingCamera() {
        let (e, d) = makeAtBefore()
        d.go(to: 50.2)
        XCTAssertEqual(d.cancels(.passedCamera).count, 1)
        XCTAssertNil(e.active)
    }

    func testAfterRepeatsAndConfirm() {
        let (e, d) = makeAtBefore()
        _ = e.confirm()
        d.go(to: 52.6)
        XCTAssertEqual(e.active?.kind, .after)
        let before = d.repeats.count
        d.wait(60 * 12, speedKmh: 90)
        XCTAssertEqual(Array(d.repeats.dropFirst(before)), Array(1...10))
        XCTAssertNil(e.active)

        // a doua oara: confirmat dupa 3 repetari
        let e2 = AlertEngine(route: Synthetic.route(), cameras: [Synthetic.camera("x", km: 50)])
        let d2 = Drive(engine: e2, startKm: 30)
        d2.autoConfirm = true
        d2.go(to: 52.4)
        d2.autoConfirm = false
        d2.go(to: 52.6)
        XCTAssertEqual(e2.active?.kind, .after)
        d2.wait(185, speedKmh: 90)
        XCTAssertEqual(d2.repeats, [1, 2, 3])
        guard case .confirmed(let a)? = e2.confirm().first else { return XCTFail() }
        XCTAssertEqual(a.kind, .after)
        d2.wait(300, speedKmh: 90)
        XCTAssertEqual(d2.repeats, [1, 2, 3])
    }

    func testDistanceCountsDown() {
        let (e, d) = makeAtBefore()
        d.go(to: 45)
        XCTAssertEqual(e.active?.distanceKm ?? 0, 5, accuracy: 0.01)
        XCTAssertEqual(e.active?.currentText, "Atenție: cameră rovinietă în 5 km — Cam x")
    }

    /// Mesajul de dupa neconfirmat e inlocuit de alerta pentru grupul urmator.
    func testNextBeforeReplacesAfter() {
        let e = AlertEngine(route: Synthetic.route(), cameras: [Synthetic.camera("a", km: 50),
                                                                Synthetic.camera("b", km: 65)])
        let d = Drive(engine: e, startKm: 30)
        d.go(to: 60)
        XCTAssertEqual(d.fires.map { $0.alert.kind }, [.before, .after, .before])
        XCTAssertEqual(d.fires[2].km, 55, accuracy: 0.15)
        let replaced = d.cancels(.replaced)
        XCTAssertEqual(replaced.count, 1)
        XCTAssertEqual(replaced[0].kind, .after)
        XCTAssertEqual(e.active?.kind, .before)
    }

    /// Cand alerta pentru grupul urmator vine inainte de mesajul de dupa, mesajul de dupa se sare.
    func testAfterSkippedWhenNextBeforeCameFirst() {
        let e = AlertEngine(route: Synthetic.route(), cameras: [Synthetic.camera("a", km: 50),
                                                                Synthetic.camera("b", km: 61)])
        let d = Drive(engine: e, startKm: 30)
        d.autoConfirm = true
        d.go(to: 80)
        XCTAssertEqual(d.fires.map { $0.alert.kind }, [.before, .before, .after])
        XCTAssertEqual(d.fires[1].km, 51, accuracy: 0.15)
        XCTAssertEqual(d.fires[2].km, 63.5, accuracy: 0.15)
        XCTAssertEqual(d.fires[2].alert.text, "Ai trecut de cameră — Cam b")
    }

    /// In interiorul unui grup alerta de dinainte e deja oprita (ai trecut de prima camera),
    /// deci la mesajul de dupa nu mai ramane nicio alerta veche.
    func testAfterReplacesUnconfirmedBefore() {
        let e = AlertEngine(route: Synthetic.route(), cameras: [Synthetic.camera("a", km: 50),
                                                                Synthetic.camera("b", km: 58)])
        let d = Drive(engine: e, startKm: 30)
        d.go(to: 61)
        XCTAssertEqual(d.fires.map { $0.alert.kind }, [.before, .after])
        XCTAssertEqual(e.active?.kind, .after)
        XCTAssertEqual(d.fires[1].km, 60.5, accuracy: 0.15)
    }

    func testDisable() {
        let (e, _) = makeAtBefore()
        let ev = e.disable()
        guard case .cancel(_, .disabled)? = ev.first else { return XCTFail() }
        XCTAssertNil(e.active)
    }
}

/// Teste pe traseul si camerele reale (route.json si cameras.json din repo).
final class RealRouteTests: XCTestCase {
    static let repo = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    func load() throws -> (RoutePolyline, [Camera]) {
        let r = try RouteFile.decode(Data(contentsOf: Self.repo.appendingPathComponent("CameraAlert/Resources/route.json")))
        let c = try CameraList.decode(Data(contentsOf: Self.repo.appendingPathComponent("cameras.json")))
        return (RoutePolyline(file: r), c.camere)
    }

    func testAllCamerasNearRoute() throws {
        let (route, cams) = try load()
        XCTAssertEqual(cams.count, 24)
        XCTAssertEqual(route.lengthKm, 513.5, accuracy: 5)
        for c in Grouping.place(cams, on: route) {
            XCTAssertLessThan(c.offsetM, 2000, c.camera.id)
        }
    }

    func testRealGroups() throws {
        let (route, cams) = try load()
        let placed = Grouping.place(cams, on: route)
        let up = Grouping.groups(placed, direction: .spreBucuresti)
        let down = Grouping.groups(placed, direction: .spreCluj)
        XCTAssertEqual(up.count, 11)
        XCTAssertEqual(down.count, 12)
        XCTAssertEqual(down.map(\.cameras.count).max(), 6)   // A10 km 0 ... km 28, spre Cluj
        XCTAssertEqual(down.first { $0.cameras.count == 6 }?.first.camera.id, "A10-1")
    }

    func testFullTripBothWays() throws {
        let (route, cams) = try load()
        for (start, end, beforeCount, afterRange) in [(0.0, route.lengthKm, 11, 9...9),
                                                       (route.lengthKm, 0.0, 12, 10...11)] {
            let e = AlertEngine(route: route, cameras: cams)
            let d = Drive(engine: e, startKm: start) { km, _ in route.point(atKm: km) }
            d.autoConfirm = true
            d.go(to: end, step: 0.2)
            let kinds = d.fires.map { $0.alert.kind }
            let tail = d.log.suffix(6).map { "\($0.km): \($0.event)" }.joined(separator: " | ")
            let endInfo = " ||| km=\(d.km) dir=\(String(describing: e.status.direction)) routeKm=\(String(describing: e.status.routeKm)) onRoute=\(e.status.onRoute) parked=\(e.status.parked) tail=\(tail)"
            let dump = d.fires.map { String(format: "%.1f:%@", $0.km, $0.alert.kind == .before ? "b" : "a") }.joined(separator: " ")
            XCTAssertEqual(kinds.filter { $0 == .before }.count, beforeCount, "de la \(start) la \(end): \(dump)\(endInfo)")
            XCTAssertTrue(afterRange.contains(kinds.filter { $0 == .after }.count), "de la \(start) la \(end): \(dump)\(endInfo)")
            XCTAssertTrue(d.fires.allSatisfy { !$0.alert.offRoute })
        }
    }
}
