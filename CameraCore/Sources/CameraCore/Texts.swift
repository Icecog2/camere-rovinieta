import Foundation

/// Textele alertelor (pentru notificare si pentru voce).
public enum AlertTexts {
    public static func before(group: CameraGroup, distanceKm: Double) -> String {
        let d = max(1, Int(distanceKm.rounded()))
        if group.cameras.count == 1 {
            return "Atenție: cameră rovinietă în \(d) km — \(group.first.camera.nume)"
        }
        let total = max(1, Int((distanceKm + group.spanKm).rounded()))
        return "Atenție: \(group.cameras.count) camere în următorii \(total) km — prima: \(group.first.camera.nume)"
    }

    public static func after(group: CameraGroup) -> String {
        if group.cameras.count == 1 {
            return "Ai trecut de cameră — \(group.first.camera.nume)"
        }
        return "Ai trecut de cele \(group.cameras.count) camere"
    }

    public static func offRoute(camera: Camera, distanceKm: Double) -> String {
        let d = max(1, Int(distanceKm.rounded()))
        return "Atenție: cameră rovinietă la \(d) km în linie dreaptă — \(camera.nume)"
    }

    /// Textul pregatit pentru citit cu voce: „km 52” -> „kilometrul 52”, „10 km” -> „10 kilometri”.
    public static func spoken(_ text: String) -> String {
        var s = text
        s = s.replacingOccurrences(of: "—", with: ",")
        s = s.replacingOccurrences(of: "~", with: "")
        s = s.replacingOccurrences(of: #"\bkm (\d)"#, with: "kilometrul $1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\b1 km\b"#, with: "un kilometru", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(\d) km\b"#, with: "$1 kilometri", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(\d+)-(\d+)"#, with: "$1 $2", options: .regularExpression)
        s = s.replacingOccurrences(of: "(", with: ", ").replacingOccurrences(of: ")", with: "")
        return s
    }
}

/// Recunoaste confirmarea vocala: „am înțeles”, „ok”, „gata”.
public enum VoiceMatcher {
    public static func isConfirmation(_ transcript: String) -> Bool {
        let t = transcript
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "ro_RO"))
            .lowercased()
        if t.contains("am inteles") || t.contains("inteles") || t.contains("am intels") { return true }
        let words = t.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        let keys: Set<String> = ["ok", "okay", "okey", "oke", "gata", "inteles"]
        if words.contains(where: { keys.contains($0) }) { return true }
        // „o k” rostit separat
        if let i = words.firstIndex(of: "o"), i + 1 < words.count, words[i + 1] == "k" { return true }
        return false
    }
}
