import Foundation
import Security

// The key enters via stdin only. Send only ciphertext through developer file transfer.
let attributes: [String: Any] = [
    kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
    kSecAttrKeyClass as String: kSecAttrKeyClassPublic,
    kSecAttrKeySizeInBits as String: 256
]
guard CommandLine.arguments.count == 3,
      let data = try? Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])),
      let recipient = SecKeyCreateWithData(data as CFData, attributes as CFDictionary, nil),
      let value = readLine(), value.hasPrefix("sk-"), value.count < 4096,
      let sealed = SecKeyCreateEncryptedData(recipient, .eciesEncryptionCofactorX963SHA256AESGCM,
                                           Data(value.utf8) as CFData, nil) as Data? else {
    FileHandle.standardError.write(Data("Could not prepare the device transfer.\n".utf8))
    exit(1)
}
try sealed.write(to: URL(fileURLWithPath: CommandLine.arguments[2]), options: .atomic)
