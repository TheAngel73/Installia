import Foundation
import Security

/// La chiave di GitHub, nel Portachiavi di questo Mac.
public enum Keychain {
    private static let query: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword,
        kSecAttrService: "com.theangel73.installia",
        kSecAttrAccount: "github",
    ]

    public static func read() -> String? {
        var item: CFTypeRef?
        let query = query.merging([kSecReturnData: true]) { $1 }
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    public static func save(_ token: String) throws {
        delete()
        let item = query.merging([kSecValueData: Data(token.utf8), kSecAttrLabel: "Installia (GitHub)"]) { $1 }
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else {
            throw Problem.failed("Non riesco a salvare la chiave nel Portachiavi.")
        }
    }

    public static func delete() { SecItemDelete(query as CFDictionary) }
}
