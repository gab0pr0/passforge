// Solicitud de firma de certificado (CSR, PKCS#10) para pedir a Apple el certificado de pases
// sin necesidad de un Mac. Portable (sólo Foundation): la firma la aporta el llamador.
import Foundation

enum CertificateRequest {
    static let oidCommonName = "2.5.4.3"
    static let oidEmail = "1.2.840.113549.1.9.1"
    static let oidSHA256WithRSA = "1.2.840.113549.1.1.11"

    /// - Parameters:
    ///   - publicKeyPKCS1: clave pública RSA en formato PKCS#1 (lo que devuelve SecKeyCopyExternalRepresentation).
    ///   - sign: firma SHA-256 + RSA PKCS#1 v1.5 con la clave privada correspondiente.
    /// - Returns: la CSR en DER.
    static func make(commonName: String, email: String? = nil, publicKeyPKCS1: [UInt8],
                     sign: (Data) throws -> Data) throws -> Data {
        var rdns: [[UInt8]] = []
        if let email, !email.isEmpty {
            rdns.append(DER.set([DER.sequence([DER.oid(oidEmail), DER.tlv(0x16, Array(email.utf8))])]))   // IA5String
        }
        rdns.append(DER.set([DER.sequence([DER.oid(oidCommonName), DER.tlv(0x0C, Array(commonName.utf8))])]))  // UTF8String
        let subject = DER.sequence(rdns)

        let spki = DER.sequence([
            DER.sequence([DER.oid(PKCS7.oidRSA), DER.null]),
            DER.tlv(0x03, [0x00] + publicKeyPKCS1),          // BIT STRING
        ])
        let info = DER.sequence([
            DER.integer(0),
            subject,
            spki,
            [0xA0, 0x00],                                    // attributes [0] vacío
        ])
        let signature = try sign(Data(info))
        return Data(DER.sequence([
            info,
            DER.sequence([DER.oid(oidSHA256WithRSA), DER.null]),
            DER.tlv(0x03, [0x00] + Array(signature)),
        ]))
    }

    static func pem(_ der: Data) -> String {
        let b64 = der.base64EncodedString(options: [.lineLength64Characters, .endLineWithLineFeed])
        return "-----BEGIN CERTIFICATE REQUEST-----\n\(b64)\n-----END CERTIFICATE REQUEST-----\n"
    }
}
