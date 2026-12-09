import Foundation

/// Afla sensul de mers din cum se schimba routeKm.
/// Sensul se hotaraste (sau se schimba) doar dupa ce camionul s-a deplasat
/// cel putin `thresholdKm` pe traseu fata de ultimul punct de referinta,
/// ca zgomotul GPS sa nu-l faca sa sara de la un sens la altul.
public struct DirectionTracker: Sendable {
    public var thresholdKm: Double
    public private(set) var direction: TravelDirection?
    private var anchorKm: Double?

    public init(thresholdKm: Double = 0.3) {
        self.thresholdKm = thresholdKm
    }

    @discardableResult
    public mutating func update(routeKm: Double) -> TravelDirection? {
        guard let anchor = anchorKm else {
            anchorKm = routeKm
            return direction
        }
        let delta = routeKm - anchor
        if abs(delta) >= thresholdKm {
            direction = delta > 0 ? .spreBucuresti : .spreCluj
            anchorKm = routeKm
        }
        return direction
    }

    public mutating func reset() {
        direction = nil
        anchorKm = nil
    }
}
