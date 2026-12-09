import Foundation

public struct GeoPoint: Hashable, Codable, Sendable {
    public var lat: Double
    public var lon: Double
    public init(lat: Double, lon: Double) {
        self.lat = lat
        self.lon = lon
    }
}

public enum Geo {
    public static let earthRadius = 6_371_000.0

    /// Distanta in linie dreapta (metri), formula haversine.
    public static func distance(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        let la1 = a.lat * .pi / 180, la2 = b.lat * .pi / 180
        let dLa = la2 - la1
        let dLo = (b.lon - a.lon) * .pi / 180
        let h = sin(dLa / 2) * sin(dLa / 2) + cos(la1) * cos(la2) * sin(dLo / 2) * sin(dLo / 2)
        return 2 * earthRadius * asin(min(1, sqrt(h)))
    }
}

/// Rezultatul proiectiei unui punct pe traseu.
public struct RouteProjection: Equatable, Sendable {
    /// Pozitia pe traseu, in km de la Dej.
    public let routeKm: Double
    /// Distanta (metri) de la punct pana la traseu.
    public let distanceM: Double
}

/// Polilinia traseului, cu distantele cumulate.
public struct RoutePolyline: Sendable {
    public let points: [GeoPoint]
    public let cumulativeM: [Double]

    public var lengthKm: Double { (cumulativeM.last ?? 0) / 1000 }

    public init(points: [GeoPoint]) {
        precondition(points.count >= 2, "traseul are nevoie de cel putin 2 puncte")
        self.points = points
        var cum = [0.0]
        cum.reserveCapacity(points.count)
        for i in 1..<points.count {
            cum.append(cum[i - 1] + Geo.distance(points[i - 1], points[i]))
        }
        self.cumulativeM = cum
    }

    public init(file: RouteFile) {
        self.init(points: file.puncte.map { GeoPoint(lat: $0[0], lon: $0[1]) })
    }

    /// Proiectia punctului pe cel mai apropiat segment al traseului.
    public func project(_ p: GeoPoint) -> RouteProjection {
        // Proiectie locala echirectangulara, centrata pe punct.
        let k = cos(p.lat * .pi / 180)
        let mPerDeg = Geo.earthRadius * .pi / 180
        func xy(_ g: GeoPoint) -> (Double, Double) {
            ((g.lon - p.lon) * mPerDeg * k, (g.lat - p.lat) * mPerDeg)
        }
        var bestD2 = Double.infinity
        var bestKm = 0.0
        var (ax, ay) = xy(points[0])
        for i in 0..<(points.count - 1) {
            let (bx, by) = xy(points[i + 1])
            let dx = bx - ax, dy = by - ay
            let l2 = dx * dx + dy * dy
            var t = 0.0
            if l2 > 0 { t = max(0, min(1, -(ax * dx + ay * dy) / l2)) }
            let qx = ax + t * dx, qy = ay + t * dy
            let d2 = qx * qx + qy * qy
            if d2 < bestD2 {
                bestD2 = d2
                bestKm = (cumulativeM[i] + t * (cumulativeM[i + 1] - cumulativeM[i])) / 1000
            }
            ax = bx; ay = by
        }
        return RouteProjection(routeKm: bestKm, distanceM: sqrt(bestD2))
    }

    /// Punctul de pe traseu aflat la km-ul dat (folosit de modul de test).
    public func point(atKm km: Double) -> GeoPoint {
        let m = max(0, min(km * 1000, cumulativeM.last!))
        var lo = 0, hi = cumulativeM.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if cumulativeM[mid] <= m { lo = mid } else { hi = mid }
        }
        let seg = cumulativeM[hi] - cumulativeM[lo]
        let t = seg > 0 ? (m - cumulativeM[lo]) / seg : 0
        let a = points[lo], b = points[hi]
        return GeoPoint(lat: a.lat + (b.lat - a.lat) * t, lon: a.lon + (b.lon - a.lon) * t)
    }
}
