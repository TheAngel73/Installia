import Foundation

/// Un errore da mostrare così com'è a chi usa l'app.
public enum Problem: LocalizedError, Equatable {
    case badToken
    case offline
    case github(Int, String)
    case missingTools
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .badToken: "GitHub non accetta più la chiave: è scaduta o è stata revocata."
        case .offline: "GitHub non risponde. Controlla la connessione a Internet."
        case .github(let code, let message): "GitHub ha risposto con un errore (\(code)): \(message)"
        case .missingTools:
            "Servono gli strumenti per sviluppatori di Apple (gratuiti). Si è aperta la finestra per installarli: al termine riprova."
        case .failed(let message): message
        }
    }
}
