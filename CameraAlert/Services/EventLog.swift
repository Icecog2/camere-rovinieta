import Foundation

struct LogEntry: Codable, Identifiable {
    var id = UUID()
    let date: Date
    let text: String
}

/// Jurnalul intern: ultimele 500 de evenimente, salvate pe telefon,
/// ca sa se vada dupa cursa daca aplicatia a murit pe drum.
final class EventLog: ObservableObject {
    static let shared = EventLog()

    @Published private(set) var entries: [LogEntry] = []
    private let maxEntries = 500
    private let fileURL: URL
    private var unsaved = 0

    private init() {
        fileURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("jurnal.json")
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([LogEntry].self, from: data) {
            entries = saved
        }
    }

    func add(_ text: String) {
        let entry = LogEntry(date: Date(), text: text)
        let work = { [self] in
            entries.append(entry)
            if entries.count > maxEntries { entries.removeFirst(entries.count - maxEntries) }
            unsaved += 1
            if unsaved >= 10 { save() }
        }
        if Thread.isMainThread { work() } else { DispatchQueue.main.async(execute: work) }
    }

    func save() {
        unsaved = 0
        if let data = try? JSONEncoder().encode(entries) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    func clear() {
        entries.removeAll()
        save()
    }

    static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ro_RO")
        f.dateFormat = "dd.MM HH:mm:ss"
        return f
    }()

    /// Fisier text pentru export (share sheet).
    func exportFile() -> URL {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let text = entries.map { "\(f.string(from: $0.date))  \($0.text)" }.joined(separator: "\n")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("jurnal-camere.txt")
        try? text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}
