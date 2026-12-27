import AppKit
import InstalliaCore

/// Lo stato della finestra: le app trovate, quali sono installate e che cosa si sta facendo.
@MainActor
final class Suite: ObservableObject {
    enum Screen { case connect, list }

    struct Entry: Identifiable {
        enum Phase: Equatable {
            case idle, waiting
            case working(String)
            case failed(String, log: URL?)
            /// Compilata, ma senza una funzione: si installa solo se lo si chiede.
            case incomplete(String)
        }

        let app: SuiteApp
        var installed: InstalledApp?
        var status: Status
        var phase = Phase.idle
        var icon: NSImage?

        var id: String { app.id }
        var isActive: Bool {
            switch phase {
            case .idle, .failed, .incomplete: false
            case .waiting, .working: true
            }
        }
    }

    @Published var screen = Screen.list
    @Published var entries: [Entry] = []
    @Published var typedToken = ""
    @Published private(set) var isLoading = false
    @Published private(set) var isConnected = false
    @Published var problem: String?

    private var token: String? { didSet { isConnected = token != nil } }
    private let installer = Installer()
    private var queue: [String] = []
    private var isInstalling = false
    private var acceptedIncomplete: Set<String> = []
    private var hasStarted = false

    var isBusy: Bool { isInstalling || isLoading }
    /// Le app da installare o da aggiornare.
    var pending: [Entry] { entries.filter { $0.status != .upToDate && !$0.isActive } }

    // MARK: - GitHub

    func start() async {
        guard !hasStarted else { return }
        hasStarted = true
        token = Keychain.read()
        await refresh()
    }

    /// Cerca le app pubblicate e, se c'è la chiave, anche quelle che si trovano solo nei repository privati.
    func refresh() async {
        guard !isBusy else { return }
        isLoading = true
        defer { isLoading = false }
        problem = nil
        var published: [SuiteApp]?, own: [SuiteApp]?
        do { published = try await GitHub().publishedApps() } catch { problem = error.localizedDescription }
        if let token {
            do { own = try await GitHub(token: token).ownApps() } catch Problem.badToken {
                Keychain.delete()
                self.token = nil
                problem = "La chiave di GitHub è scaduta o è stata revocata. Le app pubblicate funzionano lo stesso; per vedere anche le altre, collega di nuovo GitHub."
            } catch { problem = error.localizedDescription }
        }
        // Senza risposta resta l'elenco di prima.
        guard published != nil || own != nil else { return }
        entries = GitHub.merge(published: published ?? [], own: own ?? []).map { app in
            var app = app
            if app.summary.isEmpty { app.summary = KnownApps.summary(app.name) }
            if app.icon == nil { app.icon = KnownApps.icon(app.name) }
            var entry = Entry(app: app, status: .notInstalled)
            check(&entry)
            return entry
        }
    }

    func showConnect() {
        problem = nil
        typedToken = ""
        screen = .connect
    }

    func cancelConnect() {
        problem = nil
        typedToken = ""
        screen = .list
    }

    func connect() async {
        let typed = typedToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty, !isBusy else { return }
        isLoading = true
        problem = nil
        do {
            _ = try await GitHub(token: typed).ownApps()
            try Keychain.save(typed)
            token = typed
        } catch Problem.badToken {
            problem = "GitHub non riconosce questa chiave. Controlla di averla copiata tutta."
        } catch { problem = error.localizedDescription }
        isLoading = false
        guard problem == nil else { return }
        cancelConnect()
        await refresh()
    }

    func disconnect() async {
        Keychain.delete()
        token = nil
        await refresh()
    }

    // MARK: - Installazione

    func install(_ ids: [String], acceptIncomplete: Bool = false) {
        guard !isLoading else { return }
        if acceptIncomplete { acceptedIncomplete.formUnion(ids) }
        for id in ids where !queue.contains(id) {
            guard entries.contains(where: { $0.id == id && !$0.isActive }) else { continue }
            queue.append(id)
            set(id, .waiting)
        }
        guard !isInstalling else { return }
        isInstalling = true
        Task {
            while !queue.isEmpty { await installNext(queue.removeFirst()) }
            isInstalling = false
        }
    }

    private func installNext(_ id: String) async {
        guard let app = entries.first(where: { $0.id == id })?.app else { return }
        let acceptIncomplete = acceptedIncomplete.remove(id) != nil
        var log: URL?
        do {
            set(id, .working("Scarico…"))
            let preparer = try Preparer(name: app.name)
            defer { preparer.clean() }
            try await GitHub(token: token).download(app, to: preparer.archive)

            let ready: URL
            switch app.source {
            case .release(_, let sha256), .published(_, let sha256):
                ready = try await preparer.unpackRelease(name: app.name, sha256: sha256)
            case .code(let script):
                set(id, .working("Compilo, può volerci qualche minuto…"))
                let code = try await preparer.unpackCode()
                log = preparer.log
                ready = try await preparer.build(name: app.name, code: code, script: script, acceptIncomplete: acceptIncomplete)
            }
            log = nil
            set(id, .working("Installo…"))
            let installed = try await installer.install(ready, name: app.name)
            Receipts.save(Receipt(revision: app.revision, version: installed.version), for: id)
            update(id) {
                $0.phase = .idle
                check(&$0)
            }
        } catch let warning as Problem where warning.isIncomplete {
            set(id, .incomplete(warning.localizedDescription))
        } catch {
            let hasLog = log.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
            let isMissingTools = error as? Problem == .missingTools
            set(id, .failed(error.localizedDescription, log: hasLog && !isMissingTools ? log : nil))
        }
    }

    func open(_ entry: Entry) {
        guard let url = entry.installed?.url else { return }
        NSWorkspace.shared.open(url)
    }

    private func check(_ entry: inout Entry) {
        let installed = installer.installed(entry.app.name)
        entry.installed = installed
        entry.status = Status(
            app: entry.app, isInstalled: installed != nil, installed: installed?.version, receipt: Receipts.read(entry.id))
        entry.icon = installed.map { NSWorkspace.shared.icon(forFile: $0.url.path) } ?? entry.app.icon.flatMap(NSImage.init(data:))
    }

    private func set(_ id: String, _ phase: Entry.Phase) { update(id) { $0.phase = phase } }

    private func update(_ id: String, _ change: (inout Entry) -> Void) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        change(&entries[index])
    }
}

/// Che cosa ha installato Installia su questo Mac.
private enum Receipts {
    static func read(_ id: String) -> Receipt? {
        UserDefaults.standard.data(forKey: "installata " + id).flatMap { try? JSONDecoder().decode(Receipt.self, from: $0) }
    }

    static func save(_ receipt: Receipt, for id: String) {
        UserDefaults.standard.set(try? JSONEncoder().encode(receipt), forKey: "installata " + id)
    }
}
