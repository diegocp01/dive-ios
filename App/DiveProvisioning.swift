import Foundation
import Security

/// Exchange files only inside this app's paired developer container. The private
/// key never leaves Keychain. A transferred API key cannot enable sharing.
enum DiveProvisioning {
    private static let tag = Data(((Bundle.main.bundleIdentifier ?? "Dive") + ".install").utf8)
    private static let directory = URL.documentsDirectory
    private static let inbox = directory.appending(path: "dive-key.sealed")
    private static let receipt = directory.appending(path: "dive-key.saved")

    private static func recipient() -> SecKey? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: tag,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecReturnRef as String: true
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess, let result { return (result as! SecKey) }
        guard status == errSecItemNotFound else { return nil }
        let config: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeySizeInBits as String: 256,
            kSecPrivateKeyAttrs as String: [
                kSecAttrApplicationTag as String: tag,
                kSecAttrIsPermanent as String: true,
                kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            ] as [String: Any]
        ]
        return SecKeyCreateRandomKey(config as CFDictionary, nil)
    }

    static func prepare() {
        guard let secret = recipient(), let publicKey = SecKeyCopyPublicKey(secret),
              let data = SecKeyCopyExternalRepresentation(publicKey, nil) as Data? else { return }
        try? data.write(to: directory.appending(path: "dive-install.pub"), options: .atomic)
        guard let package = try? Data(contentsOf: inbox), package.count < 8192 else { return }
        defer { try? FileManager.default.removeItem(at: inbox) }
        guard SecretStore.get(.openai) == nil,
              let plaintext = SecKeyCreateDecryptedData(secret, .eciesEncryptionCofactorX963SHA256AESGCM, package as CFData, nil) as Data?,
              let value = String(data: plaintext, encoding: .utf8),
              let key = KeyProvider.cleaned(value), key.hasPrefix("sk-"),
              SecretStore.set(key, for: .openai), SecretStore.get(.openai) == key else { return }
        try? package.write(to: receipt, options: .atomic)
    }
}
