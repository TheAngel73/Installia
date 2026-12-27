import InstalliaCore
import SwiftUI

struct MainView: View {
    @ObservedObject var suite: Suite

    var body: some View {
        Group {
            switch suite.screen {
            case .connect: ConnectView(suite: suite)
            case .list: ListView(suite: suite)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .font(Theme.font(13))
        .foregroundStyle(Theme.text)
        .tint(Theme.accent)
        .background(Theme.background)
    }
}

// MARK: - Elenco

private struct ListView: View {
    @ObservedObject var suite: Suite

    var body: some View {
        VStack(spacing: 0) {
            header
            Theme.line.frame(height: 1)
            if let problem = suite.problem {
                Text(problem)
                    .foregroundStyle(Theme.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, 14)
            }
            if suite.entries.isEmpty {
                empty.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(suite.entries) { entry in
                            EntryRow(entry: entry, suite: suite)
                            if entry.id != suite.entries.last?.id { Theme.line.frame(height: 1).padding(.leading, 84) }
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
            if !suite.isConnected { connectBar }
        }
    }

    private var connectBar: some View {
        VStack(spacing: 0) {
            Theme.line.frame(height: 1)
            HStack(spacing: 12) {
                Text("Per vedere anche le app non ancora pubblicate, collega GitHub.")
                    .font(Theme.font(12))
                    .foregroundStyle(Theme.dim)
                Spacer(minLength: 0)
                Button("Collega GitHub") { suite.showConnect() }.buttonStyle(.themed).disabled(suite.isBusy)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
        .background(Theme.panel)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text(title).font(Theme.font(15, .semibold)).accessibilityAddTraits(.isHeader)
            if suite.isLoading { ProgressView().controlSize(.small) }
            Spacer()
            Button("Controlla") { Task { await suite.refresh() } }
                .buttonStyle(.themed)
                .disabled(suite.isBusy)
                .help("Cerca su GitHub app nuove e aggiornamenti (⌘R)")
            if suite.pending.count > 1 {
                Button(suite.pending.contains { $0.status == .notInstalled } ? "Installa tutte" : "Aggiorna tutte") {
                    suite.install(suite.pending.map(\.id))
                }
                .buttonStyle(.themedPrimary)
                .disabled(suite.isLoading)
            }
        }
        .padding(.horizontal, 20)
        .frame(height: 52)
        .background(Theme.panel)
    }

    private var title: String {
        if suite.entries.isEmpty { return "Le tue app" }
        let missing = suite.entries.filter { $0.status == .notInstalled }.count
        let updates = suite.entries.filter { $0.status == .updateAvailable }.count
        switch (missing, updates) {
        case (0, 0): return "Tutto installato e aggiornato"
        case (0, 1): return "1 aggiornamento"
        case (0, _): return "\(updates) aggiornamenti"
        case (_, 0): return "\(missing) app da installare"
        default: return "\(missing) app da installare, \(updates) da aggiornare"
        }
    }

    @ViewBuilder private var empty: some View {
        if suite.isLoading {
            Text("Cerco le tue app su GitHub…").foregroundStyle(Theme.dim)
        } else if suite.problem == nil {
            Text("Nessuna app trovata").font(Theme.font(15, .semibold))
        }
    }
}

private struct EntryRow: View {
    let entry: Suite.Entry
    let suite: Suite

    var body: some View {
        HStack(spacing: 14) {
            icon.frame(width: 50, height: 50).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(entry.app.name).font(Theme.font(14, .semibold))
                    Text(version).font(Theme.font(12)).foregroundStyle(Theme.dim).monospacedDigit()
                }
                detail.font(Theme.font(12)).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            action
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    @ViewBuilder private var icon: some View {
        if let image = entry.icon {
            Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
        } else {
            RoundedRectangle(cornerRadius: 11).fill(Theme.raised).padding(4)
                .overlay { Text(entry.app.name.prefix(1)).font(Theme.font(20, .semibold)).foregroundStyle(Theme.dim) }
        }
    }

    /// «1.5 → 1.6» quando c'è un aggiornamento con un numero nuovo.
    private var version: String {
        let latest = entry.app.version ?? "", installed = entry.installed?.version ?? ""
        switch entry.status {
        case .notInstalled: return latest
        case .upToDate: return installed
        case .updateAvailable: return installed == latest ? installed : "\(installed) → \(latest)"
        }
    }

    @ViewBuilder private var detail: some View {
        switch entry.phase {
        case .waiting: Text("In attesa…").foregroundStyle(Theme.dim)
        case .working(let step): Text(step).foregroundStyle(Theme.link)
        case .failed(let message, let log):
            VStack(alignment: .leading, spacing: 4) {
                Text(message).foregroundStyle(Theme.red).textSelection(.enabled)
                if let log {
                    Button("Apri il registro") { NSWorkspace.shared.open(log) }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.link)
                }
            }
        case .incomplete(let warning): Text(warning).foregroundStyle(Theme.yellow).textSelection(.enabled)
        case .idle: Text(entry.app.summary).foregroundStyle(Theme.dim).lineLimit(2)
        }
    }

    @ViewBuilder private var action: some View {
        if case .working = entry.phase {
            ProgressView().controlSize(.small).frame(width: 60)
        } else if entry.phase != .waiting {
            HStack(spacing: 8) {
                if entry.installed != nil {
                    Button("Apri") { suite.open(entry) }.buttonStyle(.themed).accessibilityLabel("Apri \(entry.app.name)")
                }
                if case .incomplete = entry.phase {
                    Button("Installa comunque") { suite.install([entry.id], acceptIncomplete: true) }
                        .buttonStyle(.themedPrimary)
                        .disabled(suite.isLoading)
                }
                if let title = installTitle {
                    Button(title) { suite.install([entry.id]) }
                        .buttonStyle(.themedPrimary)
                        .disabled(suite.isLoading)
                        .accessibilityLabel("\(title) \(entry.app.name)")
                }
            }
            .fixedSize()
        }
    }

    private var installTitle: String? {
        switch entry.phase {
        case .failed: return "Riprova"
        case .incomplete: return nil
        default: break
        }
        switch entry.status {
        case .notInstalled: return "Installa"
        case .updateAvailable: return "Aggiorna"
        case .upToDate: return nil
        }
    }
}

// MARK: - Collegamento

private struct ConnectView: View {
    @ObservedObject var suite: Suite

    /// La pagina di GitHub già compilata: sola lettura del codice, valida un anno.
    static let page = URL(
        string: "https://github.com/settings/personal-access-tokens/new?name=Installia&description=Installa%20le%20mie%20app%20sul%20Mac&expires_in=366&contents=read")!

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Collega GitHub").font(Theme.font(20, .semibold)).accessibilityAddTraits(.isHeader)
                Text("Le app pubblicate si installano senza chiave. Questa serve solo per vedere anche quelle che stanno ancora nei tuoi repository privati.")
                    .foregroundStyle(Theme.dim)
            }
            step(1) {
                Text("Apri GitHub: la pagina è già compilata.")
                Link("Crea la chiave", destination: Self.page).buttonStyle(.themed)
            }
            step(2) {
                Text("In «Repository access» scegli «All repositories», poi premi «Generate token» in fondo.")
            }
            step(3) {
                Text("Copia la chiave e incollala qui.")
                HStack(spacing: 8) {
                    SecureField("Chiave", text: $suite.typedToken, prompt: Text("github_pat_…").foregroundColor(Theme.dim.opacity(0.6)))
                        .labelsHidden()
                        .textFieldStyle(.plain)
                        .padding(.horizontal, 9)
                        .frame(height: 27)
                        .background(Theme.field, in: RoundedRectangle(cornerRadius: 6))
                        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line) }
                        .onSubmit { connect() }
                    Button("Collega") { connect() }
                        .buttonStyle(.themedPrimary)
                        .disabled(suite.typedToken.isEmpty || suite.isLoading)
                    if suite.isLoading { ProgressView().controlSize(.small) }
                }
                Button("Annulla") { suite.cancelConnect() }.buttonStyle(.themed).disabled(suite.isLoading)
            }
            if let problem = suite.problem { Text(problem).foregroundStyle(Theme.red) }
            Text("La chiave può solo leggere e resta nel Portachiavi di questo Mac.")
                .font(Theme.font(12))
                .foregroundStyle(Theme.dim)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 440)
        .padding(28)
    }

    private func connect() { Task { await suite.connect() } }

    private func step(_ number: Int, @ViewBuilder content: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(number)").font(Theme.font(13, .semibold)).foregroundStyle(Theme.accent).frame(width: 10, alignment: .leading)
            VStack(alignment: .leading, spacing: 8, content: content)
        }
    }
}
