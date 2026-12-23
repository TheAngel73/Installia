import Foundation

/// Riconosce le app per Mac dai nomi dei file di un repository: così le app nuove compaiono da sole.
public struct Recipe: Equatable, Sendable {
    public let script: String
    public let versionFile: String?
    public let icon: String?

    /// Restituisce nil se il repository non contiene un'app per Mac.
    public init?(paths: [String]) {
        let paths = paths.sorted { ($0.split(separator: "/").count, $0) < ($1.split(separator: "/").count, $1) }
        func first(_ names: String...) -> String? {
            paths.first { path in names.contains { ($0 as NSString).caseInsensitiveCompare(Recipe.file(path)) == .orderedSame } }
        }
        let icns = paths.first { $0.lowercased().hasSuffix(".icns") }
        let plist = first("Info.plist")
        if let script = first("crea_app.sh") {
            self.script = script
        } else if let script = first("build.sh"), icns != nil || plist != nil {
            self.script = script
        } else {
            return nil
        }
        versionFile = first("VERSIONE") ?? plist
        icon = icns ?? first("icona.png", "AppIcon.png", "icon.png")
    }

    private static func file(_ path: String) -> String { (path as NSString).lastPathComponent }

    /// Legge il numero di versione da un file VERSIONE o da un Info.plist.
    public static func version(in data: Data, path: String) -> String? {
        if path.lowercased().hasSuffix(".plist") {
            let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
            return plist?["CFBundleShortVersionString"] as? String
        }
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// La prima frase di testo del README.
    public static func summary(readme: String) -> String {
        var words: [String] = []
        for line in readme.components(separatedBy: .newlines) {
            let line = line.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || "#<!|>-`=".contains(line.first!) {
                if words.isEmpty { continue } else { break }
            }
            words.append(line)
        }
        let text = words.joined(separator: " ").replacingOccurrences(of: "[*`]", with: "", options: .regularExpression)
        guard let end = text.range(of: #"[.!?](\s|$)"#, options: .regularExpression) else { return text }
        return String(text[..<end.lowerBound])
    }
}
