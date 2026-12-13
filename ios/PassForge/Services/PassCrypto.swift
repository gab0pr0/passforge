// Firma de pases en el propio iPhone con el certificado Pass Type ID (.p12) del usuario.
import Foundation
import Security
import CryptoKit

enum PassCryptoError: LocalizedError {
    case wrongPassword, unreadableP12, noIdentity, notPassCertificate, expired(Date)
    case wwdrMismatch(String), wwdrUnavailable, keychain(OSStatus)
    case keyMismatch, noKey, unreadableCertificate

    var errorDescription: String? {
        switch self {
        case .wrongPassword: "La contraseña del certificado no es correcta."
        case .unreadableP12: "No se pudo leer el archivo .p12. Expórtalo desde Acceso a Llaveros (certificado + clave privada)."
        case .noIdentity: "El .p12 no contiene la clave privada. Expórtalo junto con su clave desde Llavero."
        case .notPassCertificate: "Este no es un certificado de pases (Pass Type ID). Créalo en developer.apple.com → Identifiers → Pass Type IDs."
        case .expired(let d): "El certificado caducó el \(d.formatted(date: .long, time: .omitted))."
        case .wwdrMismatch(let issuer): "El certificado intermedio de Apple no corresponde. Tu certificado fue emitido por: \(issuer)."
        case .wwdrUnavailable: "No se pudo obtener el certificado intermedio de Apple (WWDR G4). Conéctate a internet e inténtalo de nuevo."
        case .keychain(let s): "Error del Llavero (\(s))."
        case .keyMismatch: "Este certificado no corresponde a la solicitud (CSR) creada en este iPhone. Crea el certificado en Apple con la CSR de PassForge."
        case .noKey: "Primero crea la solicitud de certificado (CSR) en este iPhone."
        case .unreadableCertificate: "No se pudo leer el certificado. Usa el archivo .cer que descargaste de developer.apple.com."
        }
    }
}

struct PassSigningIdentity {
    let key: SecKey
    let certificate: CertificateInfo
    let wwdr: CertificateInfo
    let algorithm: PKCS7.KeyAlgorithm

    /// Importa el .p12 y lo valida contra el certificado intermedio WWDR.
    static func load(p12: Data, password: String, wwdr wwdrData: Data) throws -> PassSigningIdentity {
        var items: CFArray?
        let status = SecPKCS12Import(p12 as CFData, [kSecImportExportPassphrase as String: password] as CFDictionary, &items)
        switch status {
        case errSecSuccess: break
        case errSecAuthFailed: throw PassCryptoError.wrongPassword
        default: throw PassCryptoError.unreadableP12
        }
        guard let first = (items as? [[String: Any]])?.first,
              let identityRef = first[kSecImportItemIdentity as String] else { throw PassCryptoError.noIdentity }
        let identity = identityRef as! SecIdentity   // CFTypeRef: el cast condicional no es posible

        var keyRef: SecKey?
        var certRef: SecCertificate?
        guard SecIdentityCopyPrivateKey(identity, &keyRef) == errSecSuccess, let key = keyRef,
              SecIdentityCopyCertificate(identity, &certRef) == errSecSuccess, let cert = certRef else {
            throw PassCryptoError.noIdentity
        }
        return try validated(key: key, certificateDER: SecCertificateCopyData(cert) as Data, wwdr: wwdrData)
    }

    /// Clave privada guardada en el Llavero del iPhone + certificado (.cer) emitido por Apple para su CSR.
    static func load(key: SecKey, certificateDER input: Data, wwdr wwdrData: Data) throws -> PassSigningIdentity {
        // Acepta el .cer de Apple (DER) o una copia en PEM.
        guard let parsed = try? CertificateInfo(data: input) else { throw PassCryptoError.unreadableCertificate }
        let certificateDER = Data(parsed.der)
        guard let cert = SecCertificateCreateWithData(nil, certificateDER as CFData) else {
            throw PassCryptoError.unreadableCertificate
        }
        guard let certKey = SecCertificateCopyKey(cert), let pub = SecKeyCopyPublicKey(key),
              let a = SecKeyCopyExternalRepresentation(certKey, nil) as Data?,
              let b = SecKeyCopyExternalRepresentation(pub, nil) as Data?, a == b else {
            throw PassCryptoError.keyMismatch
        }
        return try validated(key: key, certificateDER: certificateDER, wwdr: wwdrData)
    }

    private static func validated(key: SecKey, certificateDER: Data, wwdr wwdrData: Data) throws -> PassSigningIdentity {
        let info = try CertificateInfo(der: Array(certificateDER))
        guard info.isPassCertificate, info.teamIdentifier != nil else { throw PassCryptoError.notPassCertificate }
        if let end = info.notAfter, end < Date() { throw PassCryptoError.expired(end) }

        let wwdr = try CertificateInfo(data: wwdrData)
        guard wwdr.subjectTLV == info.issuerTLV else {
            throw PassCryptoError.wwdrMismatch(info.issuerName ?? "desconocido")
        }

        let attrs = SecKeyCopyAttributes(key) as? [String: Any]
        let isEC = (attrs?[kSecAttrKeyType as String] as? String) == (kSecAttrKeyTypeECSECPrimeRandom as String)
        return PassSigningIdentity(key: key, certificate: info, wwdr: wwdr, algorithm: isEC ? .ecdsa : .rsa)
    }

    func makePkpass(_ payload: PassPayload) throws -> Data {
        try PKPassBuilder.build(
            payload,
            passTypeIdentifier: certificate.passTypeIdentifier!,
            teamIdentifier: certificate.teamIdentifier!,
            sha1Hex: PassHash.sha1Hex,
            signManifest: { manifest in
                try PKCS7.detachedSignature(
                    content: manifest, signer: certificate, chain: [wwdr], algorithm: algorithm,
                    sha256: { Data(SHA256.hash(data: $0)) },
                    sign: { try sign($0) })
            })
    }

    private func sign(_ data: Data) throws -> Data {
        let alg: SecKeyAlgorithm = algorithm == .rsa ? .rsaSignatureMessagePKCS1v15SHA256 : .ecdsaSignatureMessageX962SHA256
        var error: Unmanaged<CFError>?
        guard let sig = SecKeyCreateSignature(key, alg, data as CFData, &error) as Data? else {
            throw PassPackageError.signing(error?.takeRetainedValue().localizedDescription ?? "error desconocido")
        }
        return sig
    }
}

enum PassHash {
    static func sha1Hex(_ data: Data) -> String { Insecure.SHA1.hash(data: data).map { String(format: "%02x", $0) }.joined() }
}

// MARK: - Clave generada en el iPhone (para pedir el certificado sin Mac)

enum PassKeyStore {
    static let tag = Data("com.passforge.pass-signing-key".utf8)

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassKey,
         kSecAttrApplicationTag as String: tag,
         kSecAttrKeyType as String: kSecAttrKeyTypeRSA]
    }

    static func existingKey() -> SecKey? {
        var q = query
        q[kSecReturnRef as String] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let out else { return nil }
        return (out as! SecKey)   // CFTypeRef → SecKey
    }

    /// Crea (una sola vez) una clave RSA de 2048 bits guardada en el Llavero de este dispositivo.
    /// La clave privada nunca sale del iPhone.
    static func createKeyIfNeeded() throws -> SecKey {
        if let k = existingKey() { return k }
        let attrs: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeySizeInBits as String: 2048,
            kSecPrivateKeyAttrs as String: [
                kSecAttrIsPermanent as String: true,
                kSecAttrApplicationTag as String: tag,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            ] as [String: Any],
        ]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateRandomKey(attrs as CFDictionary, &error) else {
            throw PassPackageError.signing(error?.takeRetainedValue().localizedDescription ?? "no se pudo crear la clave")
        }
        return key
    }

    static func deleteKey() { SecItemDelete(query as CFDictionary) }

    /// CSR en formato PEM (.certSigningRequest) para subirla a developer.apple.com.
    static func certificateSigningRequest(for key: SecKey, commonName: String = "PassForge", email: String? = nil) throws -> Data {
        guard let pub = SecKeyCopyPublicKey(key), let pkcs1 = SecKeyCopyExternalRepresentation(pub, nil) as Data? else {
            throw PassCryptoError.noKey
        }
        let der = try CertificateRequest.make(commonName: commonName, email: email, publicKeyPKCS1: Array(pkcs1)) { data in
            var error: Unmanaged<CFError>?
            guard let sig = SecKeyCreateSignature(key, .rsaSignatureMessagePKCS1v15SHA256, data as CFData, &error) as Data? else {
                throw PassPackageError.signing(error?.takeRetainedValue().localizedDescription ?? "firma de la CSR")
            }
            return sig
        }
        return Data(CertificateRequest.pem(der).utf8)
    }
}
