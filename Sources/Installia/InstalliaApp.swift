import SwiftUI

@main
struct InstalliaApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @StateObject private var suite = Suite()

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
                Button("Controlla aggiornamenti") { Task { await suite.refresh() } }
                    .keyboardShortcut("r")
                    .disabled(suite.screen != .list || suite.isBusy)
                Button("Scollega GitHub") { suite.disconnect() }
                    .disabled(suite.screen != .list || suite.isBusy)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor var suite: Suite?

    func applicationWillFinishLaunching(_ notification: Notification) { Theme.install() }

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
