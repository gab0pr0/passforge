// Firma de pases en el propio iPhone con el certificado Pass Type ID (.p12) del usuario.
import Foundation
import Security
import CryptoKit

enum PassCryptoError: LocalizedError {
    case wrongPassword, unreadableP12, noIdentity, notPassCertificate, expired(Date)
    case wwdrMismatch(String), wwdrUnavailable, keychain(OSStatus)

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
        let info = try CertificateInfo(der: Array(SecCertificateCopyData(cert) as Data))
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
            sha1Hex: { Insecure.SHA1.hash(data: $0).map { String(format: "%02x", $0) }.joined() },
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
