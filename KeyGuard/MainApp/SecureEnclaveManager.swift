import Foundation
import Security
import Combine

class SecureEnclaveManager: ObservableObject {
    @Published var isVaultInitialized = false
    @Published var lastSignature: Data?
    
    private var privateKey: SecKey?
    private var publicKey: SecKey?
    
    enum VaultError: Error {
        case keyGenerationFailed(CFError?)
        case signingFailed(CFError?)
        case vaultNotInitialized
    }
    
    func initializeVault() throws {
        let accessControl = SecAccessControlCreateWithFlags(
            kCFAllocatorDefault,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            [.userPresence, .privateKeyUsage],
            nil
        )!
        
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeySizeInBits as String: 256,
            kSecAttrTokenID as String: kSecAttrTokenIDSecureEnclave,
            kSecPrivateKeyAttrs as String: [
                kSecAttrIsPermanent as String: false, // Ephemeral key for local testing without entitlements
                kSecAttrAccessControl as String: accessControl
            ]
        ]
        
        var error: Unmanaged<CFError>?
        guard let privateKey = SecKeyCreateRandomKey(attributes as CFDictionary, &error) else {
            throw VaultError.keyGenerationFailed(error?.takeRetainedValue())
        }
        
        guard let publicKey = SecKeyCopyPublicKey(privateKey) else {
            throw VaultError.keyGenerationFailed(nil)
        }
        
        self.privateKey = privateKey
        self.publicKey = publicKey
        
        DispatchQueue.main.async {
            self.isVaultInitialized = true
            print("✅ Secure Enclave Ephemeral Key Generated.")
        }
    }
    
    func signData(_ data: Data) throws -> Data {
        guard let privateKey = self.privateKey else {
            throw VaultError.vaultNotInitialized
        }
        
        var error: Unmanaged<CFError>?
        guard let signature = SecKeyCreateSignature(
            privateKey,
            .ecdsaSignatureMessageX962SHA256,
            data as CFData,
            &error
        ) as Data? else {
            throw VaultError.signingFailed(error?.takeRetainedValue())
        }
        
        DispatchQueue.main.async {
            self.lastSignature = signature
            print("✅ Telemetry payload successfully signed by Secure Enclave.")
        }
        
        return signature
    }
}
