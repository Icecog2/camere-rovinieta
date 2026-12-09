import XCTest
@testable import CameraCore

final class ProjectionTests: XCTestCase {
    func testPointOnLine() {
        let r = Synthetic.route(lengthKm: 100)
        XCTAssertEqual(r.lengthKm, 100, accuracy: 0.01)
        let p = r.project(Synthetic.point(km: 42.37))
        XCTAssertEqual(p.routeKm, 42.37, accuracy: 0.005)
        XCTAssertLessThan(p.distanceM, 1)
    }

    func testPointBesideLine() {
        let r = Synthetic.route(lengthKm: 100)
        let p = r.project(Synthetic.point(km: 10.5, offsetKm: 0.8))
        XCTAssertEqual(p.routeKm, 10.5, accuracy: 0.01)
        XCTAssertEqual(p.distanceM, 800, accuracy: 5)
    }

    func testBeyondEndsClamps() {
        let r = Synthetic.route(lengthKm: 50)
        XCTAssertEqual(r.project(Synthetic.point(km: -3)).routeKm, 0, accuracy: 0.001)
        XCTAssertEqual(r.project(Synthetic.point(km: 53)).routeKm, 50, accuracy: 0.01)
        XCTAssertEqual(r.project(Synthetic.point(km: 53)).distanceM, 3000, accuracy: 10)
    }

    func testPointAtKmRoundTrip() {
        let r = Synthetic.route(lengthKm: 100)
        for km in [0.0, 1.234, 50, 99.9] {
            XCTAssertEqual(r.project(r.point(atKm: km)).routeKm, km, accuracy: 0.001)
        }
    }

    func testHaversine() {
        // 1 grad de latitudine ~ 111,19 km
        let d = Geo.distance(GeoPoint(lat: 45, lon: 24), GeoPoint(lat: 46, lon: 24))
        XCTAssertEqual(d / 1000, 111.19, accuracy: 0.05)
    }
}

final class DirectionTests: XCTestCase {
    func testNeedsThreeHundredMeters() {
        var t = DirectionTracker()
        XCTAssertNil(t.update(routeKm: 100.0))
        XCTAssertNil(t.update(routeKm: 100.1))
        XCTAssertNil(t.update(routeKm: 100.29))
        XCTAssertEqual(t.update(routeKm: 100.31), .spreBucuresti)
    }

    func testNoiseDoesNotFlip() {
        var t = DirectionTracker()
        t.update(routeKm: 50)
        t.update(routeKm: 50.4)
        XCTAssertEqual(t.direction, .spreBucuresti)
        // zgomot GPS de +-150 m in jurul aceluiasi loc
        for d in [0.15, -0.1, 0.12, -0.15, 0.05, -0.2] {
            XCTAssertEqual(t.update(routeKm: 50.4 + d), .spreBucuresti)
        }
    }

    func testDecreasingIsSpreCluj() {
        var t = DirectionTracker()
        t.update(routeKm: 300)
        XCTAssertEqual(t.update(routeKm: 299.6), .spreCluj)
    }

    func testUTurn() {
        var t = DirectionTracker()
        t.update(routeKm: 10)
        t.update(routeKm: 11)
        XCTAssertEqual(t.direction, .spreBucuresti)
        t.update(routeKm: 10.9)
        XCTAssertEqual(t.direction, .spreBucuresti)
        t.update(routeKm: 10.69)
        XCTAssertEqual(t.direction, .spreCluj)
    }
}

final class GroupingTests: XCTestCase {
    func testGroupsByGapAndDirection() {
        let r = Synthetic.route()
        let cams = [
            Synthetic.camera("a", km: 20),
            Synthetic.camera("b", km: 26, sens: .spreBucuresti),
            Synthetic.camera("c", km: 27, sens: .spreCluj),
            Synthetic.camera("d", km: 50),
            Synthetic.camera("e", km: 59.9, sens: .spreBucuresti),
        ]
        let placed = Grouping.place(cams, on: r)
        let up = Grouping.groups(placed, direction: .spreBucuresti)
        XCTAssertEqual(up.map { $0.cameras.map(\.camera.id) }, [["a", "b"], ["d", "e"]])
        let down = Grouping.groups(placed, direction: .spreCluj)
        XCTAssertEqual(down.map { $0.cameras.map(\.camera.id) }, [["d"], ["c", "a"]])
        XCTAssertEqual(down[1].first.camera.id, "c")
        XCTAssertEqual(down[1].last.camera.id, "a")
    }

    func testExactlyTenKmStartsNewGroup() {
        let r = Synthetic.route()
        let placed = Grouping.place([Synthetic.camera("a", km: 20), Synthetic.camera("b", km: 30.05)], on: r)
        XCTAssertEqual(Grouping.groups(placed, direction: .spreBucuresti).count, 2)
    }
}

final class TextTests: XCTestCase {
    func testTexts() {
        let r = Synthetic.route()
        let one = Grouping.groups(Grouping.place([Synthetic.camera("x", km: 50)], on: r), direction: .spreBucuresti)[0]
        XCTAssertEqual(AlertTexts.before(group: one, distanceKm: 9.8), "Atenție: cameră rovinietă în 10 km — Cam x")
        XCTAssertEqual(AlertTexts.after(group: one), "Ai trecut de cameră — Cam x")
        let three = Grouping.groups(Grouping.place([Synthetic.camera("1", km: 50), Synthetic.camera("2", km: 52),
                                                    Synthetic.camera("3", km: 54)], on: r), direction: .spreBucuresti)[0]
        XCTAssertEqual(AlertTexts.before(group: three, distanceKm: 10), "Atenție: 3 camere în următorii 14 km — prima: Cam 1")
        XCTAssertEqual(AlertTexts.after(group: three), "Ai trecut de cele 3 camere")
    }

    func testSpoken() {
        let s = AlertTexts.spoken("Atenție: cameră rovinietă în 10 km — A10 km 52 (Mirăslău)")
        XCTAssertEqual(s, "Atenție: cameră rovinietă în 10 kilometri , A10 kilometrul 52 , Mirăslău")
    }

    func testVoiceMatcher() {
        for ok in ["Am înțeles", "am inteles", "OK", "ok gata", "Gata", "bine, am înțeles!", "O K", "okay"] {
            XCTAssertTrue(VoiceMatcher.isConfirmation(ok), ok)
        }
        for no in ["", "nu", "cât mai e", "bookmark", "gătit"] {
            XCTAssertFalse(VoiceMatcher.isConfirmation(no), no)
        }
    }
}
