import Foundation

/// Icone e descrizioni delle app della suite, incluse in Installia: nella pagina pubblica degli
/// aggiornamenti ci sono solo gli zip. Un'app nuova si vede lo stesso, con la sua iniziale.
enum KnownApps {
    static func icon(_ name: String) -> Data? {
        Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Suite").flatMap { try? Data(contentsOf: $0) }
    }

    static func summary(_ name: String) -> String { summaries[name] ?? "" }

    private static let summaries: [String: String] =
        Bundle.main.url(forResource: "descrizioni", withExtension: "json", subdirectory: "Suite")
        .flatMap { try? Data(contentsOf: $0) }
        .flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
}
