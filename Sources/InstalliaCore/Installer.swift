import AppKit

/// Un'app già presente sul Mac.
public struct InstalledApp: Equatable, Sendable {
    public let url: URL
    public let identifier: String
    public let version: String?

    /// Restituisce nil se in quel punto non c'è un'app.
    public init?(at url: URL) {
        // Letto dal file: `Bundle` ricorda le informazioni della versione precedente.
        guard let data = try? Data(contentsOf: url.appendingPathComponent("Contents/Info.plist")),
            let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
            let identifier = info["CFBundleIdentifier"] as? String
        else { return nil }
        self.url = url
        self.identifier = identifier
        version = info["CFBundleShortVersionString"] as? String
        minimumSystem = info["LSMinimumSystemVersion"] as? String
    }

    let minimumSystem: String?
}

/// Mette le app nella cartella Applicazioni, o le sostituisce dove si trovano già.
public struct Installer: Sendable {
    /// Dove si cercano le app; si installa nella prima in cui si può scrivere.
    let folders: [URL]
    let desktop: URL
    /// I droplet, che di solito si tengono sulla Scrivania: solo questi si cercano anche lì.
    static let droplets: Set<String> = ["Convertia"]

    public init(
        folders: [URL] = [
            URL(fileURLWithPath: "/Applications"),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
        ],
        desktop: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
    ) {
        self.folders = folders
        self.desktop = desktop
    }

    /// L'app già presente, che si aggiorna dove si trova. Per un droplet la copia sulla Scrivania viene prima delle altre.
    public func installed(_ name: String) -> InstalledApp? {
        let places = Self.droplets.contains(name) ? [desktop] + folders : folders
        return places.lazy.compactMap { InstalledApp(at: $0.appendingPathComponent("\(name).app")) }.first
    }

    /// Controlla l'app nuova, chiude quella aperta e la sostituisce. Se qualcosa va storto resta quella di prima.
    @discardableResult
    public func install(_ source: URL, name: String) async throws -> InstalledApp {
        guard let new = InstalledApp(at: source) else { throw Problem.failed("L'app \(name) è incompleta.") }
        try await check(new, name: name)

        let old = installed(name)
        if let old, old.identifier != new.identifier {
            throw Problem.failed("C'è già un'altra app che si chiama \(name): non l'ho toccata.")
        }
        let files = FileManager.default
        let folder = try old?.url.deletingLastPathComponent() ?? writableFolder()
        let destination = folder.appendingPathComponent("\(name).app")
        let id = UUID().uuidString
        let staged = folder.appendingPathComponent(".\(name)-\(id).app")
        let backup = folder.appendingPathComponent(".\(name)-\(id)-prima.app")
        defer { try? files.removeItem(at: staged) }
        guard try await Shell.run("/usr/bin/ditto", [source.path, staged.path]).status == 0 else {
            throw Problem.failed("Non riesco a scrivere nella cartella \(folder.path).")
        }

        let wasOpen = try await quit(new.identifier, name: name, at: destination)
        if old != nil {
            do { try files.moveItem(at: destination, to: backup) } catch {
                throw Problem.failed(
                    "macOS non mi lascia sostituire \(name). Consenti Installia in Impostazioni di Sistema › Privacy e sicurezza › Gestione app, poi riprova.")
            }
        }
        do { try files.moveItem(at: staged, to: destination) } catch {
            if old != nil { try? files.moveItem(at: backup, to: destination) }
            throw Problem.failed("Non riesco a mettere \(name) in \(folder.path).")
        }
        try? files.removeItem(at: backup)
        LSRegisterURL(destination as CFURL, true)
        if wasOpen { await open(destination) }
        guard let result = InstalledApp(at: destination) else { throw Problem.failed("L'app \(name) è incompleta.") }
        return result
    }

    private func check(_ app: InstalledApp, name: String) async throws {
        if let minimum = app.minimumSystem.flatMap(Version.init) {
            let system = ProcessInfo.processInfo.operatingSystemVersion
            let current = Version("\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)")!
            if current < minimum { throw Problem.failed("\(name) richiede macOS \(minimum) o successivo.") }
        }
        if !Machine.isAppleSilicon, let kinds = Bundle(url: app.url)?.executableArchitectures?.map(\.intValue),
            !kinds.contains(NSBundleExecutableArchitectureX86_64)
        {
            throw Problem.failed("\(name) funziona solo sui Mac con processore Apple.")
        }
        // Un'app con la firma rovinata non si aprirebbe.
        guard try await Shell.run("/usr/bin/codesign", ["--verify", "--deep", app.url.path]).status == 0 else {
            throw Problem.failed("La firma di \(name) non è valida: non l'ho installata.")
        }
    }

    private func writableFolder() throws -> URL {
        let files = FileManager.default
        if let folder = folders.first(where: { files.isWritableFile(atPath: $0.path) }) { return folder }
        guard let last = folders.last else { throw Problem.failed("Manca la cartella Applicazioni.") }
        try files.createDirectory(at: last, withIntermediateDirectories: true)
        return last
    }

    /// Chiude l'app come farebbe ⌘Q e aspetta che finiscano anche i suoi programmi di servizio.
    /// - Returns: se era aperta.
    private func quit(_ identifier: String, name: String, at url: URL) async throws -> Bool {
        let path = url.resolvingSymlinksInPath().path
        func running() -> [NSRunningApplication] {
            NSRunningApplication.runningApplications(withBundleIdentifier: identifier).filter {
                !$0.isTerminated && $0.bundleURL?.resolvingSymlinksInPath().path == path
            }
        }
        let open = running()
        open.forEach { $0.terminate() }
        for _ in 0..<60 {
            if running().isEmpty, try await !Self.isBusy(path) { return !open.isEmpty }
            try await Task.sleep(nanoseconds: 500_000_000)
        }
        throw Problem.failed("\(name) è ancora aperta. Chiudila e riprova.")
    }

    private static func isBusy(_ path: String) async throws -> Bool {
        let list = try await Shell.run("/bin/ps", ["-axo", "args="]).output
        return list.contains(path + "/Contents/")
    }

    @MainActor
    private func open(_ url: URL) async {
        _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}
