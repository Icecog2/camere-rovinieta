import Foundation

public struct AlertConfig: Sendable {
    /// Alerta de dinainte: la cati km pe traseu inainte de prima camera din grup.
    public var beforeKm: Double = 10
    /// Mesajul de dupa: la cati km dupa ultima camera din grup.
    public var afterKm: Double = 2.5
    /// Daca am trecut de mai mult de atat dupa ultima camera fara mesaj, nu-l mai dau.
    public var afterMaxKm: Double = 12
    /// Distanta maxima intre doua camere din acelasi grup.
    public var groupGapKm: Double = 10
    /// Peste distanta asta de polilinie sunt „in afara traseului”.
    public var offRouteM: Double = 1500
    /// Deplasarea minima pe traseu inainte de a hotari sensul.
    public var directionThresholdKm: Double = 0.3
    /// Cate repetari (in afara de prima alerta).
    public var maxRepeats: Int = 10
    public var repeatInterval: TimeInterval = 60
    /// Sub viteza asta mai mult de `parkedAfter` secunde = pauza.
    public var parkedSpeedKmh: Double = 10
    public var parkedAfter: TimeInterval = 120
    /// In afara traseului: alerta pentru camere mai aproape de atat (linie dreapta).
    public var offRouteAlertKm: Double = 10
    /// Marja dupa care starea unui grup se reseteaza cand ai iesit din zona lui.
    public var zoneResetMarginKm: Double = 1

    public init() {}
}

public enum AlertKind: String, Codable, Sendable {
    case before   // alerta de dinainte (ecran rosu)
    case after    // mesajul de dupa (ecran verde)
}

public struct ActiveAlert: Identifiable, Equatable, Sendable {
    /// Unic pentru fiecare alerta data (folosit si ca prefix pentru notificari).
    public let id: String
    public let kind: AlertKind
    /// Grupul (nul pentru alertele din afara traseului).
    public let groupId: String?
    public let cameraName: String
    public let cameraCount: Int
    public let firedAt: Date
    /// Textul de la momentul alertei.
    public let text: String
    /// Textul actualizat (distanta scade), pentru ecran si pentru repetari.
    public internal(set) var currentText: String
    /// Distanta ramasa pana la prima camera (doar pentru `before`).
    public internal(set) var distanceKm: Double?
    public internal(set) var repeatsDone: Int = 0
    public let offRoute: Bool
}

public enum CancelReason: String, Sendable {
    case passedCamera = "ai trecut de camera"
    case replaced = "inlocuita de o alerta noua"
    case directionChanged = "s-a schimbat sensul"
    case expired = "s-a terminat numarul de repetari"
    case disabled = "alertele au fost oprite"
    case movedAway = "camera nu mai e aproape"
}

public enum EngineEvent: Equatable, Sendable {
    /// Alerta noua: arata ecranul, trimite notificarea (+ repetarile programate), citeste textul.
    case fire(ActiveAlert)
    /// A venit timpul unei repetari: citeste din nou textul (notificarea e deja programata).
    case repeatDue(ActiveAlert, number: Int)
    /// Alerta a fost anulata: sterge notificarile si ecranul.
    case cancel(ActiveAlert, CancelReason)
    /// Alerta a fost confirmata („Am inteles”).
    case confirmed(ActiveAlert)
    /// Mesaj pentru jurnal.
    case log(String)
}

public struct NextCamera: Equatable, Sendable {
    public let name: String
    public let distanceKm: Double
}

public struct EngineStatus: Equatable, Sendable {
    public var onRoute: Bool = false
    public var routeKm: Double?
    public var offsetM: Double?
    public var direction: TravelDirection?
    public var nextCamera: NextCamera?
    public var parked: Bool = false
    public var hasFix: Bool = false

    public init() {}
}

/// Inima aplicatiei: primeste pozitii GPS si hotaraste cand vin alertele.
/// Nu stie nimic de iOS; aplicatia transforma evenimentele in notificari, voce si ecrane.
public final class AlertEngine {
    private enum GroupState { case beforeFired, afterFired }

    public let config: AlertConfig
    public let route: RoutePolyline
    public let cameras: [CameraOnRoute]
    public let groups: [TravelDirection: [CameraGroup]]

    public private(set) var status = EngineStatus()
    public private(set) var active: ActiveAlert?
    public var enabled = true

    private var tracker: DirectionTracker
    private var groupState: [String: GroupState] = [:]
    private var lowSpeedSince: Date?
    private var offRouteLastDist: [String: Double] = [:]
    private var offRouteAnnounced: Set<String> = []
    private var counter = 0

    public init(route: RoutePolyline, cameras: [Camera], config: AlertConfig = AlertConfig()) {
        self.config = config
        self.route = route
        let placed = Grouping.place(cameras, on: route)
        self.cameras = placed
        var g: [TravelDirection: [CameraGroup]] = [:]
        for d in TravelDirection.allCases {
            g[d] = Grouping.groups(placed, direction: d, maxGapKm: config.groupGapKm)
        }
        self.groups = g
        self.tracker = DirectionTracker(thresholdKm: config.directionThresholdKm)
    }

    /// Uita tot ce s-a anuntat (cursa noua).
    public func resetTrip() {
        tracker.reset()
        groupState.removeAll()
        offRouteLastDist.removeAll()
        offRouteAnnounced.removeAll()
        lowSpeedSince = nil
        active = nil
        status = EngineStatus()
    }

    // MARK: - Pozitie noua

    /// - Parameters:
    ///   - speedKmh: viteza GPS, sau nil daca nu se stie.
    public func update(location: GeoPoint, speedKmh: Double?, at now: Date) -> [EngineEvent] {
        var events: [EngineEvent] = []

        // Pauza (parcat)
        if let v = speedKmh, v >= 0 {
            if v < config.parkedSpeedKmh {
                if lowSpeedSince == nil { lowSpeedSince = now }
            } else {
                lowSpeedSince = nil
            }
        }
        let wasParked = status.parked
        status.parked = lowSpeedSince.map { now.timeIntervalSince($0) > config.parkedAfter } ?? false
        if status.parked != wasParked {
            events.append(.log(status.parked ? "Pauză: stai pe loc de peste 2 minute" : "Pornit din nou după pauză"))
        }
        status.hasFix = true

        let proj = route.project(location)
        status.offsetM = proj.distanceM

        if proj.distanceM > config.offRouteM {
            if status.onRoute || status.routeKm == nil {
                events.append(.log(String(format: "În afara traseului (%.1f km de traseu)", proj.distanceM / 1000)))
            }
            status.onRoute = false
            status.routeKm = nil
            status.direction = nil
            tracker.reset()
            events += offRouteUpdate(location: location, now: now)
            return events
        }

        if !status.onRoute {
            events.append(.log(String(format: "Pe traseu, km %.1f", proj.routeKm)))
            offRouteLastDist.removeAll()
            offRouteAnnounced.removeAll()
            if let a = active, a.offRoute {
                active = nil
                events.append(.cancel(a, .movedAway))
            }
        }
        status.onRoute = true
        status.routeKm = proj.routeKm

        let previous = tracker.direction
        let dir = tracker.update(routeKm: proj.routeKm)
        status.direction = dir
        if let p = previous, let d = dir, p != d {
            events.append(.log("Sensul s-a schimbat: \(d.label)"))
            groupState.removeAll()
            if let a = active {
                active = nil
                events.append(.cancel(a, .directionChanged))
            }
        } else if previous == nil, let d = dir {
            events.append(.log("Sens: \(d.label)"))
        }
        guard let direction = dir else {
            status.nextCamera = nil
            return events
        }

        let km = proj.routeKm
        let list = groups[direction] ?? []

        // 1. Resetari si treceri de prima camera
        for g in list {
            let dFirst = g.distanceToFirst(fromKm: km)
            let dLast = g.distancePastLast(fromKm: km)
            if let st = groupState[g.id] {
                let leftAhead = dFirst > config.beforeKm + config.zoneResetMarginKm
                let leftBehind: Bool
                switch st {
                case .afterFired: leftBehind = dLast > config.afterKm + config.zoneResetMarginKm
                case .beforeFired: leftBehind = dLast > config.afterMaxKm
                }
                if leftAhead || leftBehind {
                    groupState[g.id] = nil
                }
            }
            if let a = active, a.kind == .before, a.groupId == g.id {
                if dFirst <= 0 {
                    active = nil
                    events.append(.cancel(a, .passedCamera))
                } else {
                    var upd = a
                    upd.distanceKm = dFirst
                    upd.currentText = AlertTexts.before(group: g, distanceKm: dFirst)
                    active = upd
                }
            }
        }

        if enabled {
            // 2. Alerta de dinainte (cel mult una, cea mai apropiata)
            var beforeCandidate: (CameraGroup, Double)?
            if !status.parked {
                for g in list where groupState[g.id] == nil {
                    let dFirst = g.distanceToFirst(fromKm: km)
                    if dFirst > 0 && dFirst <= config.beforeKm {
                        if beforeCandidate == nil || dFirst < beforeCandidate!.1 {
                            beforeCandidate = (g, dFirst)
                        }
                    }
                }
            }

            // 3. Mesajul de dupa
            for g in list where groupState[g.id] == .beforeFired {
                let dLast = g.distancePastLast(fromKm: km)
                guard dLast >= config.afterKm, !status.parked else { continue }
                groupState[g.id] = .afterFired
                if dLast > config.afterMaxKm {
                    continue
                }
                let laterAlready = list.contains { $0.index > g.index && groupState[$0.id] == .beforeFired }
                    || (beforeCandidate.map { $0.0.index > g.index } ?? false)
                if laterAlready {
                    events.append(.log("Mesajul de după pentru \(g.first.camera.nume) sărit: a venit deja alerta pentru grupul următor"))
                    if let a = active, a.groupId == g.id {
                        active = nil
                        events.append(.cancel(a, .replaced))
                    }
                    continue
                }
                let text = AlertTexts.after(group: g)
                events += fire(kind: .after, groupId: g.id, name: g.last.camera.nume, count: g.cameras.count,
                               text: text, distance: nil, offRoute: false, now: now)
            }

            if let (g, dFirst) = beforeCandidate {
                groupState[g.id] = .beforeFired
                let text = AlertTexts.before(group: g, distanceKm: dFirst)
                events += fire(kind: .before, groupId: g.id, name: g.first.camera.nume, count: g.cameras.count,
                               text: text, distance: dFirst, offRoute: false, now: now)
            }
        }

        // Urmatoarea camera pe sensul meu
        var next: NextCamera?
        for c in cameras where c.camera.applies(to: direction) {
            let d = (c.routeKm - km) * direction.sign
            if d > 0, next == nil || d < next!.distanceKm {
                next = NextCamera(name: c.camera.nume, distanceKm: d)
            }
        }
        status.nextCamera = next
        return events
    }

    private func offRouteUpdate(location: GeoPoint, now: Date) -> [EngineEvent] {
        var events: [EngineEvent] = []
        var nearest: NextCamera?
        for c in cameras {
            let dKm = Geo.distance(location, c.camera.point) / 1000
            let id = c.camera.id
            if nearest == nil || dKm < nearest!.distanceKm {
                nearest = NextCamera(name: c.camera.nume, distanceKm: dKm)
            }
            if dKm > config.offRouteAlertKm + 2 {
                offRouteAnnounced.remove(id)
                if let a = active, a.groupId == "off#\(id)" {
                    active = nil
                    events.append(.cancel(a, .movedAway))
                }
            }
            let prev = offRouteLastDist[id]
            offRouteLastDist[id] = dKm
            guard enabled, !status.parked, dKm < config.offRouteAlertKm,
                  !offRouteAnnounced.contains(id), let p = prev, dKm < p - 0.005 else { continue }
            offRouteAnnounced.insert(id)
            events += fire(kind: .before, groupId: "off#\(id)", name: c.camera.nume, count: 1,
                           text: AlertTexts.offRoute(camera: c.camera, distanceKm: dKm),
                           distance: dKm, offRoute: true, now: now)
        }
        status.nextCamera = nearest
        return events
    }

    private func fire(kind: AlertKind, groupId: String?, name: String, count: Int, text: String,
                      distance: Double?, offRoute: Bool, now: Date) -> [EngineEvent] {
        var events: [EngineEvent] = []
        if let a = active {
            active = nil
            events.append(.cancel(a, .replaced))
        }
        counter += 1
        let id = "a\(Int(now.timeIntervalSince1970))-\(counter)"
        let alert = ActiveAlert(id: id, kind: kind, groupId: groupId, cameraName: name, cameraCount: count,
                                firedAt: now, text: text, currentText: text, distanceKm: distance,
                                repeatsDone: 0, offRoute: offRoute)
        active = alert
        events.append(.fire(alert))
        return events
    }

    // MARK: - Timp (repetari)

    /// Se cheama des (la fiecare pozitie si dintr-un timer): da repetarile la fiecare minut.
    public func tick(now: Date) -> [EngineEvent] {
        guard var a = active else { return [] }
        let elapsed = now.timeIntervalSince(a.firedAt)
        let n = Int(elapsed / config.repeatInterval)
        if n > config.maxRepeats {
            active = nil
            return [.cancel(a, .expired)]
        }
        if n > a.repeatsDone {
            a.repeatsDone = n
            active = a
            return [.repeatDue(a, number: n)]
        }
        return []
    }

    // MARK: - Confirmare

    /// „Am inteles” (buton, notificare sau voce). Fara id = alerta curenta.
    public func confirm(alertId: String? = nil) -> [EngineEvent] {
        guard let a = active, alertId == nil || alertId == a.id else { return [] }
        active = nil
        return [.confirmed(a)]
    }

    /// Alertele au fost oprite din buton.
    public func disable() -> [EngineEvent] {
        enabled = false
        guard let a = active else { return [] }
        active = nil
        return [.cancel(a, .disabled)]
    }

    // MARK: - Ajutoare pentru ecrane si teste

    public func groupList(_ direction: TravelDirection) -> [CameraGroup] { groups[direction] ?? [] }
}
