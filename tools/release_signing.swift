// Signs release DMGs so the app's updater can tell a real release from anything else.
//
//   swift tools/release_signing.swift keygen        creates the key in the login Keychain, prints the public key
//   swift tools/release_signing.swift public-key    prints the public key
//   swift tools/release_signing.swift sign FILE     writes FILE.sig (base64 Ed25519 signature of FILE)
//
// The private key never leaves the Keychain of the Mac that makes releases: it is not printed,
// not written to a file and not part of the repository. Paste the public key into
// Sources/PersonalTools/Platform/Updates/ReleaseSigningKey.swift.
import CryptoKit
import Foundation
import Security

let service = "id.rezajuliandri.personaltools.release-signing"
let account = "ed25519"

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("error: \(message)\n".utf8))
    exit(1)
}

func storedKey() -> Curve25519.Signing.PrivateKey? {
    let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: service,
        kSecAttrAccount as String: account,
        kSecReturnData as String: true,
    ]
    var result: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let raw = result as? Data else { return nil }
    return try? Curve25519.Signing.PrivateKey(rawRepresentation: raw)
}

func createKey() -> Curve25519.Signing.PrivateKey {
    guard storedKey() == nil else { fail("a release signing key already exists; refusing to replace it") }
    let key = Curve25519.Signing.PrivateKey()
    let attributes: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: service,
        kSecAttrAccount as String: account,
        kSecAttrLabel as String: "Personal Tools release signing key",
        kSecValueData as String: key.rawRepresentation,
    ]
    let status = SecItemAdd(attributes as CFDictionary, nil)
    guard status == errSecSuccess else { fail("could not store the key in the Keychain (\(status))") }
    return key
}

func publicKeyText(of key: Curve25519.Signing.PrivateKey) -> String {
    key.publicKey.rawRepresentation.base64EncodedString()
}

let arguments = CommandLine.arguments.dropFirst()
switch arguments.first {
case "keygen":
    print(publicKeyText(of: createKey()))
case "public-key":
    guard let key = storedKey() else { fail("no release signing key in the Keychain; run keygen first") }
    print(publicKeyText(of: key))
case "sign":
    guard let path = arguments.dropFirst().first else { fail("usage: sign FILE") }
    guard let key = storedKey() else { fail("no release signing key in the Keychain; run keygen first") }
    guard let contents = FileManager.default.contents(atPath: path) else { fail("cannot read \(path)") }
    let signature = try key.signature(for: contents).base64EncodedString()
    try (signature + "\n").write(toFile: path + ".sig", atomically: true, encoding: .utf8)
    print("Signed \(path) -> \(path).sig")
default:
    fail("usage: release_signing.swift keygen | public-key | sign FILE")
}
