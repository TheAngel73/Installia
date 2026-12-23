import CryptoKit
import Foundation

/// Dall'archivio scaricato all'app pronta da installare. Tutto avviene in una cartella temporanea.
public struct Preparer: Sendable {
    public let folder: URL
    /// Il testo scritto dallo script di costruzione, per capire che cosa non ha funzionato.
    public let log: URL

    public init(name: String) throws {
        let files = FileManager.default
        let caches = try files.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        folder = caches.appendingPathComponent("Installia/\(name)-\(UUID().uuidString)")
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let logs = try files.url(for: .libraryDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("Logs/Installia")
        try files.createDirectory(at: logs, withIntermediateDirectories: true)
        log = logs.appendingPathComponent("\(name).log")
    }

    public var archive: URL { folder.appendingPathComponent("archivio") }

    public func clean() { try? FileManager.default.removeItem(at: folder) }

    /// Apre lo zip di una release.
    public func unpackRelease(name: String, sha256: String?) async throws -> URL {
        if let sha256 {
            let digest = SHA256.hash(data: try Data(contentsOf: archive, options: .mappedIfSafe))
            guard digest.map({ String(format: "%02x", $0) }).joined() == sha256.lowercased() else {
                throw Problem.failed("Il file scaricato è rovinato. Riprova.")
            }
        }
        let output = folder.appendingPathComponent("app")
        guard try await Shell.run("/usr/bin/ditto", ["-x", "-k", archive.path, output.path]).status == 0 else {
            throw Problem.failed("Il file scaricato non si apre. Riprova.")
        }
        return try findApp(name: name)
    }

    /// Apre l'archivio del codice.
    public func unpackCode() async throws -> URL {
        let code = folder.appendingPathComponent("codice")
        try FileManager.default.createDirectory(at: code, withIntermediateDirectories: true)
        let result = try await Shell.run("/usr/bin/tar", ["-xzf", archive.path, "-C", code.path, "--strip-components", "1"])
        guard result.status == 0 else { throw Problem.failed("Il codice scaricato non si apre. Riprova.") }
        return code
    }

    /// Esegue lo script del progetto e trova l'app che ha creato.
    /// - Parameter acceptIncomplete: accetta l'app anche se lo script avvisa che le manca qualcosa.
    public func build(name: String, code: URL, script: String, acceptIncomplete: Bool = false) async throws -> URL {
        guard try await Shell.run("/usr/bin/xcode-select", ["-p"]).status == 0 else {
            _ = try? await Shell.run("/usr/bin/xcode-select", ["--install"])
            throw Problem.missingTools
        }
        // Alcuni script lavorano nella cartella Inizio: con una cartella provvisoria non resta niente in giro.
        let home = folder.appendingPathComponent("inizio")
        try FileManager.default.createDirectory(
            at: home.appendingPathComponent("Library/Caches"), withIntermediateDirectories: true)
        var environment = ProcessInfo.processInfo.environment
        environment["HOME"] = home.path
        environment["CFFIXED_USER_HOME"] = home.path
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        environment["LANG"] = "it_IT.UTF-8"

        let file = code.appendingPathComponent(script)
        // Non tutti gli script hanno il permesso di esecuzione: si usa l'interprete della prima riga.
        let result = try await Shell.run(
            Self.interpreter(of: file), [file.path, "--senza-domande"], in: file.deletingLastPathComponent(),
            environment: environment)
        try? result.output.write(to: log, atomically: true, encoding: .utf8)
        guard result.status == 0 else {
            throw Problem.failed("\(name) non si è compilata. I dettagli sono nel registro.")
        }
        if !acceptIncomplete, let warning = Self.warning(in: result.output) { throw Problem.incomplete(warning) }
        return try findApp(name: name)
    }

    /// Gli script finiscono senza errori anche quando manca un componente facoltativo, e lo scrivono fra parentesi:
    /// «(manca LAME: l'esportazione in MP3 non sarà disponibile)».
    static func warning(in output: String) -> String? {
        output.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
            .first { $0.lowercased().hasPrefix("(manca") && $0.hasSuffix(")") }
            .map { "M" + $0.dropFirst(2).dropLast() + "." }
    }

    static func interpreter(of script: URL) -> String {
        let text = (try? String(contentsOf: script, encoding: .utf8)) ?? ""
        return text.prefix { !$0.isNewline }.contains("zsh") ? "/bin/zsh" : "/bin/bash"
    }

    /// Cerca «Nome.app» nella cartella temporanea, senza entrare nelle app.
    func findApp(name: String) throws -> URL {
        let found = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil, options: .skipsPackageDescendants)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "app" } ?? []
        guard
            let app = found.first(where: {
                $0.deletingPathExtension().lastPathComponent.caseInsensitiveCompare(name) == .orderedSame
            })
        else { throw Problem.failed("Non ho trovato \(name).app fra i file creati.") }
        return app
    }
}
