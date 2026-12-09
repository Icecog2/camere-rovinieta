import Foundation
@testable import CameraCore

/// Un traseu drept, de la sud la nord pe meridianul 24, lung de `lengthKm`.
/// km-ul de pe traseu creste spre nord (ca „spre Bucuresti” in aplicatie).
enum Synthetic {
    static let lat0 = 45.0
    static let lon0 = 24.0
    static let kmPerDegLat = Geo.earthRadius * .pi / 180 / 1000

    static func route(lengthKm: Double = 200) -> RoutePolyline {
        let n = Int(lengthKm) + 1
        let pts = (0..<n).map { GeoPoint(lat: lat0 + Double($0) / kmPerDegLat, lon: lon0) }
        return RoutePolyline(points: pts)
    }

    static func point(km: Double, offsetKm: Double = 0) -> GeoPoint {
        let lat = lat0 + km / kmPerDegLat
        let lon = lon0 + offsetKm / (kmPerDegLat * cos(lat * .pi / 180))
        return GeoPoint(lat: lat, lon: lon)
    }

    static func camera(_ id: String, km: Double, sens: CameraSens = .ambele) -> Camera {
        let p = point(km: km)
        return Camera(id: id, nume: "Cam \(id)", lat: p.lat, lon: p.lon, sens: sens)
    }
}

/// Plimba un camion pe traseul sintetic si strange evenimentele.
final class Drive {
    let engine: AlertEngine
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    var km: Double
    var log: [(km: Double, event: EngineEvent)] = []
    /// Confirma imediat orice alerta (ca un sofer care apasa „Am inteles”).
    var autoConfirm = false
    let pointAt: (Double, Double) -> GeoPoint

    init(engine: AlertEngine, startKm: Double,
         pointAt: @escaping (Double, Double) -> GeoPoint = { Synthetic.point(km: $0, offsetKm: $1) }) {
        self.engine = engine
        self.km = startKm
        self.pointAt = pointAt
    }

    /// Merge pana la `toKm` cu pasi de `step` km, la `speedKmh`.
    func go(to toKm: Double, step: Double = 0.1, speedKmh: Double = 90, offsetKm: Double = 0) {
        let dir: Double = toKm >= km ? 1 : -1
        while (toKm - km) * dir > 1e-9 {
            km += dir * min(step, abs(toKm - km))
            now += step / speedKmh * 3600
            feed(offsetKm: offsetKm, speedKmh: speedKmh)
        }
    }

    func feed(offsetKm: Double = 0, speedKmh: Double = 90) {
        for e in engine.update(location: pointAt(km, offsetKm), speedKmh: speedKmh, at: now) {
            log.append((km, e))
            if autoConfirm, case .fire = e {
                for c in engine.confirm() { log.append((km, c)) }
            }
        }
        for e in engine.tick(now: now) { log.append((km, e)) }
    }

    /// Sta pe loc `seconds` secunde, cu o citire pe secunda.
    func wait(_ seconds: Int, speedKmh: Double = 0) {
        for _ in 0..<seconds {
            now += 1
            feed(speedKmh: speedKmh)
        }
    }

    var fires: [(km: Double, alert: ActiveAlert)] {
        log.compactMap { if case .fire(let a) = $0.event { return ($0.km, a) } else { return nil } }
    }

    func cancels(_ reason: CancelReason) -> [ActiveAlert] {
        log.compactMap { if case .cancel(let a, let r) = $0.event, r == reason { return a } else { return nil } }
    }

    var repeats: [Int] {
        log.compactMap { if case .repeatDue(_, let n) = $0.event { return n } else { return nil } }
    }
}
