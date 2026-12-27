import Foundation

/// Un'app della suite trovata su GitHub.
public struct SuiteApp: Identifiable, Sendable {
    /// Da dove si prende l'app.
    public enum Source: Equatable, Sendable {
        /// Il file zip nel repository pubblico degli aggiornamenti: non serve la chiave.
        case published(zip: URL, sha256: String?)
        /// Il file zip di una release privata: si scarica e basta.
        case release(assetID: Int, sha256: String?)
        /// Nessuna release: si scarica il codice e si compila con lo script del progetto.
        case code(script: String)
    }

    public var id: String { repository }
    public let name: String
    /// Proprietario e nome, come «utente/App».
    public let repository: String
    public var summary: String
    public let version: String?
    /// Che cosa è pubblicato adesso: il nome della release o il commit. Se cambia, c'è un aggiornamento.
    public let revision: String
    public let source: Source
    public var icon: Data?

    public init(
        name: String, repository: String, summary: String, version: String?, revision: String, source: Source, icon: Data?
    ) {
        self.name = name
        self.repository = repository
        self.summary = summary
        self.version = version
        self.revision = revision
        self.source = source
        self.icon = icon
    }
}

/// Che cosa ha installato Installia l'ultima volta.
public struct Receipt: Codable, Equatable, Sendable {
    public let revision: String
    public let version: String?

    public init(revision: String, version: String?) {
        self.revision = revision
        self.version = version
    }
}

public enum Status: Equatable, Sendable {
    case notInstalled, updateAvailable, upToDate

    /// - Parameter installed: la versione che si trova sul Mac, o nil se l'app non c'è.
    public init(app: SuiteApp, isInstalled: Bool, installed: String?, receipt: Receipt?) {
        guard isInstalled else {
            self = .notInstalled
            return
        }
        let current = installed.flatMap(Version.init)
        let latest = app.version.flatMap(Version.init)
        if let current, let latest, current != latest {
            self = current < latest ? .updateAvailable : .upToDate
        } else if case .code = app.source, let receipt, receipt.version == installed, receipt.revision != app.revision {
            // Compilata: stesso numero di versione, ma il codice pubblicato è cambiato.
            self = .updateAvailable
        } else {
            self = .upToDate
        }
    }
}
