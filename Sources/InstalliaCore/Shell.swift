import Foundation

/// Esegue i programmi di sistema.
enum Shell {
    /// - Parameter onLine: riceve ogni riga scritta dal programma, man mano.
    /// - Returns: il codice di uscita e tutto il testo.
    @discardableResult
    static func run(
        _ program: String, _ arguments: [String], in directory: URL? = nil, environment: [String: String]? = nil,
        onLine: (@Sendable (String) -> Void)? = nil
    ) async throws -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = arguments
        process.currentDirectoryURL = directory
        if let environment { process.environment = environment }
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        // Nessuno risponde alle domande degli script.
        process.standardInput = FileHandle.nullDevice

        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do { try process.run() } catch {
                    continuation.resume(throwing: error)
                    return
                }
                var all = Data(), line = Data()
                while case let chunk = pipe.fileHandleForReading.availableData, !chunk.isEmpty {
                    all.append(chunk)
                    guard let onLine else { continue }
                    for byte in chunk {
                        if byte == 10 || byte == 13 {
                            let text = String(decoding: line, as: UTF8.self).trimmingCharacters(in: .whitespaces)
                            if !text.isEmpty { onLine(text) }
                            line.removeAll()
                        } else {
                            line.append(byte)
                        }
                    }
                }
                process.waitUntilExit()
                continuation.resume(returning: (process.terminationStatus, String(decoding: all, as: UTF8.self)))
            }
        }
    }
}
