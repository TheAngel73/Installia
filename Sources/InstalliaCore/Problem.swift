import Foundation

/// Un errore da mostrare così com'è a chi usa l'app.
public enum Problem: LocalizedError, Equatable {
    case badToken
    case offline
    case tooManyRequests
    case github(Int, String)
    case missingTools
    /// Lo script ha creato l'app, ma avvisa che le manca qualcosa.
    case incomplete(String)
    case failed(String)

    public var isIncomplete: Bool { if case .incomplete = self { true } else { false } }

    public var errorDescription: String? {
        switch self {
        case .badToken: "GitHub non accetta più la chiave: è scaduta o è stata revocata."
        case .offline: "GitHub non risponde. Controlla la connessione a Internet."
        case .tooManyRequests: "Troppi controlli in poco tempo: GitHub chiede di aspettare. Riprova fra un'ora."
        case .github(let code, let message): "GitHub ha risposto con un errore (\(code)): \(message)"
        case .missingTools:
            "Servono gli strumenti per sviluppatori di Apple (gratuiti). Si è aperta la finestra per installarli: al termine riprova."
        case .incomplete(let warning):
            "\(warning) Non l'ho ancora installata."
        case .failed(let message): message
        }
    }
}
