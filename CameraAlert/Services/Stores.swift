import Foundation
import CameraCore

/// Lista de camere: cea din aplicatie, cea salvata, si actualizarea de pe GitHub.
final class CameraStore {
    private(set) var list: CameraList
    private(set) var source: String
    private let cacheURL: URL

    init() {
        cacheURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("cameras.json")
        let bundledURL = Bundle.main.url(forResource: "cameras", withExtension: "json")!
        // swiftlint:disable:next force_try
        let bundled = try! CameraList.decode(Data(contentsOf: bundledURL))
        list = bundled
        source = "din aplicație"
        if let data = try? Data(contentsOf: cacheURL),
           let cached = try? CameraList.decode(data),
           cached.versiune > bundled.versiune, !cached.camere.isEmpty {
            list = cached
            source = "salvată (descărcată anterior)"
        }
    }

    /// Adresa fisierului raw de pe GitHub (din Setari sau din Info.plist, pusa la build).
    var remoteURL: URL? {
        let custom = UserDefaults.standard.string(forKey: "cameraListURL")?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let fromPlist = Bundle.main.object(forInfoDictionaryKey: "CameraListURL") as? String ?? ""
        let s = custom.isEmpty ? fromPlist : custom
        guard !s.isEmpty, !s.contains("UTILIZATOR") else { return nil }
        return URL(string: s)
    }

    enum RefreshResult {
        case updated(Int)
        case upToDate(Int)
    }

    /// Descarca lista; daca `versiune` e mai mare, o salveaza si o foloseste.
    func refresh() async throws -> RefreshResult {
        guard let url = remoteURL else {
            throw NSError(domain: "camere", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "adresa listei de pe GitHub nu e setată"])
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw NSError(domain: "camere", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "serverul a răspuns cu codul \(http.statusCode)"])
        }
        let remote = try CameraList.decode(data)
        guard !remote.camere.isEmpty else { return .upToDate(list.versiune) }
        if remote.versiune > list.versiune {
            try data.write(to: cacheURL, options: .atomic)
            list = remote
            source = "descărcată de pe GitHub"
            return .updated(remote.versiune)
        }
        return .upToDate(list.versiune)
    }
}

/// O camera vazuta pe drum (butonul „Am vazut o camera”).
struct Sighting: Codable, Identifiable {
    var id = UUID()
    let data: Date
    let lat: Double
    let lon: Double
    let precizieM: Double
    let vitezaKmh: Double?
    let sens: String
    let routeKm: Double?
    let distantaFataDeTraseuM: Double
}

final class SightingStore: ObservableObject {
    @Published private(set) var items: [Sighting] = []
    private let fileURL: URL

    init() {
        fileURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("camere_vazute.json")
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: fileURL), let saved = try? dec.decode([Sighting].self, from: data) {
            items = saved
        }
    }

    func add(_ s: Sighting) {
        items.append(s)
        save()
    }

    func remove(at offsets: IndexSet) {
        items.remove(atOffsets: offsets)
        save()
    }

    func removeAll() {
        items.removeAll()
        save()
    }

    private func encoded() -> Data {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return (try? enc.encode(items)) ?? Data("[]".utf8)
    }

    private func save() {
        try? encoded().write(to: fileURL, options: .atomic)
    }

    /// Fisierul JSON pentru export.
    func exportFile() -> URL {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd_HH-mm"
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("camere_vazute_\(f.string(from: Date())).json")
        try? encoded().write(to: url, options: .atomic)
        return url
    }
}
