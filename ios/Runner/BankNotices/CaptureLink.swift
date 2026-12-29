import Foundation
import Security

/// Con qué se presenta este teléfono para entregar avisos. No es la sesión: no ve nada de la persona, no
/// vence con ella y se anula aparte. El atajo no puede renovar la sesión: si lo hiciera a la vez que la
/// app, sacaría a la persona.
struct CaptureLink: Codable, Equatable {
    /// Sin `/v1`: «https://api.inti.co».
    var server: String
    var device: String
    var secret: String

    var authorization: String { "Inti-Capture \(device).\(secret)" }

    func url(_ path: String) -> URL? { URL(string: "\(server)/v1/capture/\(path)") }

    private static let item: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "co.inti.app.avisos",
        kSecAttrAccount as String: "credencial",
    ]

    /// En el llavero. Se lee con el teléfono bloqueado, después del primer desbloqueo, y no pasa a otro
    /// teléfono con la copia. `false` si el llavero no la recibió.
    func save() -> Bool {
        guard let data = try? JSONEncoder().encode(self) else { return false }
        Self.erase()
        var item = Self.item
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    static func load() -> CaptureLink? {
        var query = item
        query[kSecReturnData as String] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess,
              let data = found as? Data
        else { return nil }
        return try? JSONDecoder().decode(CaptureLink.self, from: data)
    }

    static func erase() {
        SecItemDelete(item as CFDictionary)
    }

    /// No está. Es distinto de no poder leerla, que pasa antes del primer desbloqueo.
    static var isMissing: Bool { SecItemCopyMatching(item as CFDictionary, nil) == errSecItemNotFound }
}
