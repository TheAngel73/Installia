import SwiftUI

@main
struct InstalliaApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @StateObject private var suite = Suite()
    /// La stessa impostazione che usa Aggiornamenti.swift.
    @AppStorage("AggiornamentiAutomatici") private var checksAtLaunch = true

    var body: some Scene {
        Window("Installia", id: "main") {
            MainView(suite: suite)
                .frame(minWidth: 520, idealWidth: 580, minHeight: 420, idealHeight: 560)
                .task {
                    delegate.suite = suite
                    await suite.start()
                }
        }
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Controlla aggiornamenti…") { delegate.updater.controllaOra(nil) }
                Toggle("Controlla aggiornamenti all'avvio", isOn: $checksAtLaunch)
            }
            CommandGroup(replacing: .newItem) {
                Button("Aggiorna l'elenco delle app") { Task { await suite.refresh() } }
                    .keyboardShortcut("r")
                    .disabled(suite.screen != .list || suite.isBusy)
                Divider()
                Button("Collega GitHub…") { suite.showConnect() }
                    .disabled(suite.screen != .list || suite.isBusy || suite.isConnected)
                Button("Scollega GitHub") { Task { await suite.disconnect() } }
                    .disabled(suite.isBusy || !suite.isConnected)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor var suite: Suite?

    /// Aggiorna Installia stessa. Le voci del menu le disegna SwiftUI.
    let updater = Aggiornatore(nomeApp: "Installia")

    func applicationWillFinishLaunching(_ notification: Notification) { Theme.install() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let log = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Installia/Installia.log")
        try? FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: log.path) { FileManager.default.createFile(atPath: log.path, contents: nil) }
        updater.registro = log.path
        updater.controllaAllAvvio()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard suite?.isBusy == true else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Installazione in corso"
        alert.informativeText = "Se esci adesso, l'installazione si interrompe."
        alert.addButton(withTitle: "Continua a installare")
        alert.addButton(withTitle: "Esci")
        return alert.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow
    }
}
