import Foundation

/// Sensul unei camere, asa cum e scris in cameras.json.
public enum CameraSens: String, Codable, Sendable {
    case spreBucuresti = "spre_bucuresti"
    case spreCluj = "spre_cluj"
    case ambele
}

/// Sensul de mers al camionului pe traseu.
/// Traseul e desenat de la Dej spre Bucuresti, deci routeKm creste spre Bucuresti.
public enum TravelDirection: String, Codable, Sendable, CaseIterable {
    case spreBucuresti = "spre_bucuresti"
    case spreCluj = "spre_cluj"

    /// +1 cand routeKm creste, -1 cand scade.
    public var sign: Double { self == .spreBucuresti ? 1 : -1 }

    public var label: String { self == .spreBucuresti ? "spre București" : "spre Cluj" }

    public var opposite: TravelDirection { self == .spreBucuresti ? .spreCluj : .spreBucuresti }
}

public struct Camera: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let drum: String?
    public let km: Double?
    public let nume: String
    public let lat: Double
    public let lon: Double
    public let sens: CameraSens
    public let precizieKm: Double?
    public let sursa: String?

    enum CodingKeys: String, CodingKey {
        case id, drum, km, nume, lat, lon, sens
        case precizieKm = "precizie_km"
        case sursa
    }

    public init(id: String, nume: String, lat: Double, lon: Double, sens: CameraSens,
                drum: String? = nil, km: Double? = nil, precizieKm: Double? = nil, sursa: String? = nil) {
        self.id = id
        self.nume = nume
        self.lat = lat
        self.lon = lon
        self.sens = sens
        self.drum = drum
        self.km = km
        self.precizieKm = precizieKm
        self.sursa = sursa
    }

    public var point: GeoPoint { GeoPoint(lat: lat, lon: lon) }

    /// Camera conteaza pentru sensul dat?
    public func applies(to direction: TravelDirection) -> Bool {
        switch sens {
        case .ambele: return true
        case .spreBucuresti: return direction == .spreBucuresti
        case .spreCluj: return direction == .spreCluj
        }
    }
}

public struct CameraList: Codable, Sendable {
    public let versiune: Int
    public let actualizat: String?
    public let nota: String?
    public let camere: [Camera]

    public init(versiune: Int, actualizat: String? = nil, nota: String? = nil, camere: [Camera]) {
        self.versiune = versiune
        self.actualizat = actualizat
        self.nota = nota
        self.camere = camere
    }

    public static func decode(_ data: Data) throws -> CameraList {
        try JSONDecoder().decode(CameraList.self, from: data)
    }
}

/// Formatul fisierului route.json generat de tools/build_route.py.
public struct RouteFile: Codable, Sendable {
    public let versiune: Int
    public let lungime_km: Double?
    public let puncte: [[Double]]   // [[lat, lon], ...]

    public static func decode(_ data: Data) throws -> RouteFile {
        try JSONDecoder().decode(RouteFile.self, from: data)
    }
}
