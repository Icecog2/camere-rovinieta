import Foundation

/// O camera asezata pe traseu.
public struct CameraOnRoute: Hashable, Sendable {
    public let camera: Camera
    public let routeKm: Double
    /// Cat de departe (metri) e camera de polilinie.
    public let offsetM: Double

    public init(camera: Camera, routeKm: Double, offsetM: Double) {
        self.camera = camera
        self.routeKm = routeKm
        self.offsetM = offsetM
    }
}

/// Camere apropiate (sub 10 km una de alta), pe un sens, in ordinea in care le intalnesti.
public struct CameraGroup: Identifiable, Hashable, Sendable {
    public let direction: TravelDirection
    /// Pozitia grupului in ordinea de mers (0 = primul intalnit).
    public let index: Int
    public let cameras: [CameraOnRoute]

    public var id: String { "\(direction.rawValue)#\(cameras[0].camera.id)" }
    public var first: CameraOnRoute { cameras[0] }
    public var last: CameraOnRoute { cameras[cameras.count - 1] }
    public var spanKm: Double { abs(last.routeKm - first.routeKm) }

    /// Distanta pe traseu pana la prima camera (pozitiva = inainte de ea).
    public func distanceToFirst(fromKm km: Double) -> Double {
        (first.routeKm - km) * direction.sign
    }

    /// Distanta pe traseu dupa ultima camera (pozitiva = ai trecut de ea).
    public func distancePastLast(fromKm km: Double) -> Double {
        (km - last.routeKm) * direction.sign
    }
}

public enum Grouping {
    /// Proiecteaza camerele pe traseu.
    public static func place(_ cameras: [Camera], on route: RoutePolyline) -> [CameraOnRoute] {
        cameras.map {
            let p = route.project($0.point)
            return CameraOnRoute(camera: $0, routeKm: p.routeKm, offsetM: p.distanceM)
        }
    }

    /// Grupurile pentru un sens: doar camerele cu sensul respectiv sau `ambele`,
    /// in ordinea de mers; doua camere vecine sub `maxGapKm` (pe traseu) intra in acelasi grup.
    public static func groups(_ cameras: [CameraOnRoute], direction: TravelDirection,
                              maxGapKm: Double = 10) -> [CameraGroup] {
        let sel = cameras
            .filter { $0.camera.applies(to: direction) }
            .sorted { direction == .spreBucuresti ? $0.routeKm < $1.routeKm : $0.routeKm > $1.routeKm }
        var buckets: [[CameraOnRoute]] = []
        for c in sel {
            if let lastCam = buckets.last?.last, abs(c.routeKm - lastCam.routeKm) < maxGapKm {
                buckets[buckets.count - 1].append(c)
            } else {
                buckets.append([c])
            }
        }
        return buckets.enumerated().map { CameraGroup(direction: direction, index: $0.offset, cameras: $0.element) }
    }
}
