import Foundation
import CryptoKit
import Security

/// 이 아이폰의 차량 키(P-256 개인키). 키체인에 보관 — 앱을 지웠다 다시 깔아도 남아 있어 다시 등록할 필요 없음.
enum KeyStore {
    private static let service = "com.blankishworks.tesla-headup-keyfob.key"
    private static let account = "p256"

    /// 32바이트 개인키 스칼라 (없으면 새로 만들어 저장)
    static func privateScalar() -> Data {
        if let d = load() { return d }
        let d = P256.KeyAgreement.PrivateKey().rawRepresentation
        save(d)
        return d
    }

    private static func load() -> Data? {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let d = out as? Data, d.count == 32 else { return nil }
        return d
    }

    private static func save(_ d: Data) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = d
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }
}
