#if targetEnvironment(simulator)
import XCTest
import Security
@testable import Stardive

final class DiveProvisioningTests: XCTestCase {
    func testKeychainHandoffWithoutEnablingSharing() throws {
        guard SecretStore.get(.openai) == nil else { throw XCTSkip("Existing key") }
        let dir = URL.documentsDirectory
        let inbox = dir.appending(path: "dive-key.sealed")
        let receipt = dir.appending(path: "dive-key.saved")
        let previous = UserDefaults.standard.bool(forKey: "duoCloud")
        let fixture = "sk-simulator-only-" + UUID().uuidString
        defer {
            if SecretStore.get(.openai) == fixture { SecretStore.remove(.openai) }
            try? FileManager.default.removeItem(at: receipt)
        }
        DiveProvisioning.prepare()
        let data = try Data(contentsOf: dir.appending(path: "dive-install.pub"))
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeyClass as String: kSecAttrKeyClassPublic,
            kSecAttrKeySizeInBits as String: 256
        ]
        let recipient = try XCTUnwrap(SecKeyCreateWithData(data as CFData, attributes as CFDictionary, nil))
        let sealed = try XCTUnwrap(SecKeyCreateEncryptedData(recipient, .eciesEncryptionCofactorX963SHA256AESGCM,
                                                            Data(fixture.utf8) as CFData, nil) as Data?)
        try sealed.write(to: inbox)
        DiveProvisioning.prepare()
        XCTAssertTrue(SecretStore.get(.openai) == fixture)
        XCTAssertFalse(FileManager.default.fileExists(atPath: inbox.path))
        XCTAssertTrue(try Data(contentsOf: receipt) == sealed)
        XCTAssertEqual(previous, UserDefaults.standard.bool(forKey: "duoCloud"))
    }
}
#endif
