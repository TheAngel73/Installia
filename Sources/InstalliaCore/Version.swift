import Foundation

/// Un numero di versione come 1.6.1. «v1.6» e «1.6.0» valgono come «1.6».
public struct Version: Comparable, CustomStringConvertible, Sendable {
    public let description: String
    private let parts: [Int]

    public init?(_ text: String) {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.first == "v" || text.first == "V" { text.removeFirst() }
        let numbers = text.prefix { $0.isNumber || $0 == "." }
        var parts = numbers.split(separator: ".").compactMap { Int($0) }
        guard !parts.isEmpty else { return nil }
        while parts.count > 1, parts.last == 0 { parts.removeLast() }
        self.parts = parts
        description = text
    }

    public static func == (a: Version, b: Version) -> Bool { a.parts == b.parts }
    public static func < (a: Version, b: Version) -> Bool { a.parts.lexicographicallyPrecedes(b.parts) }
}
