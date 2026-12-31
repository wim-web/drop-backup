import Foundation
import Security

struct SecretStore {
    let volumeID: String
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "jp.local.ssddrop.zip",
         kSecAttrAccount as String: volumeID]
    }

    func read() throws -> String? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let code = SecItemCopyMatching(q as CFDictionary, &result)
        if code == errSecItemNotFound { return nil }
        guard code == errSecSuccess, let data = result as? Data,
              let password = String(data: data, encoding: .utf8), !password.isEmpty else { throw failure(code) }
        return password
    }

    func save(_ password: String, replace: Bool = false) throws {
        if replace {
            let update = [kSecValueData as String: Data(password.utf8)]
            let result = SecItemUpdate(query as CFDictionary, update as CFDictionary)
            if result == errSecSuccess { return }
            if result != errSecItemNotFound { throw failure(result) }
        }
        var q = query
        q[kSecAttrLabel as String] = "Drop Backup – ZIP password"
        q[kSecValueData as String] = Data(password.utf8)
        let status = SecItemAdd(q as CFDictionary, nil)
        guard status == errSecSuccess else { throw failure(status) }
    }

    func forget() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw failure(status) }
    }

    func failure(_ code: OSStatus) -> Problem {
        Problem("キーチェーンにアクセスできませんでした（\(code)）。")
    }
}
