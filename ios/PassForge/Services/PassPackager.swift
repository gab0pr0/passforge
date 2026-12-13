// Núcleo portable (sólo Foundation) para construir y firmar archivos .pkpass:
// pass.json, manifest.json, firma PKCS#7 (CMS) desacoplada y empaquetado ZIP.
// No depende de UIKit ni Security para poder probarse también en Linux.
import Foundation

// MARK: - Datos del pase

struct PassPayload: Codable {
    struct Field: Codable { let label: String; let value: String; let alignment: String }
    struct Barcode: Codable { let format: String; let message: String; let altText: String? }
    struct Location: Codable { let latitude: Double; let longitude: Double; let relevantText: String? }
    let style: String
    let transitType: String?
    let serialNumber: String
    let organizationName: String
    let description: String
    let logoText: String?
    let backgroundColor: String
    let foregroundColor: String
    let labelColor: String
    let fields: [String: [Field]]
    let barcode: Barcode?
    let relevantDate: String?
    let expirationDate: String?
    let locations: [Location]
    let sharingProhibited: Bool
    /// Nombre de archivo (icon.png, logo@2x.png…) → PNG en base64.
    let images: [String: String]
}

enum PassPackageError: LocalizedError {
    case missingIcon, invalidImage(String), invalidCertificate(String), signing(String)
    var errorDescription: String? {
        switch self {
        case .missingIcon: "Falta el icono del pase."
        case .invalidImage(let n): "La imagen \(n) no es un PNG válido."
        case .invalidCertificate(let m): "Certificado no válido: \(m)"
        case .signing(let m): "No se pudo firmar el pase: \(m)"
        }
    }
}

// MARK: - pass.json

enum PassJSON {
    static let styles = ["generic", "storeCard", "eventTicket", "boardingPass", "coupon", "posterGeneric"]
    static let sections = ["headerFields", "primaryFields", "secondaryFields", "auxiliaryFields", "backFields"]
    static let barcodeFormats = ["qr": "PKBarcodeFormatQR", "pdf417": "PKBarcodeFormatPDF417",
                                 "aztec": "PKBarcodeFormatAztec", "code128": "PKBarcodeFormatCode128"]
    static let transitTypes = ["PKTransitTypeAir", "PKTransitTypeBoat", "PKTransitTypeBus", "PKTransitTypeGeneric", "PKTransitTypeTrain"]

    static func rgb(_ hex: String) -> String? {
        let s = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard s.count == 6, let n = Int(s, radix: 16) else { return nil }
        return "rgb(\((n >> 16) & 255), \((n >> 8) & 255), \(n & 255))"
    }

    static func make(_ p: PassPayload, passTypeIdentifier: String, teamIdentifier: String) throws -> Data {
        let style = styles.contains(p.style) ? p.style : "generic"
        var body: [String: Any] = [:]
        var counter = 0
        for section in sections {
            body[section] = (p.fields[section] ?? []).prefix(20).map { f -> [String: Any] in
                var field: [String: Any] = ["key": "\(section)_\(counter)", "label": f.label, "value": f.value]
                counter += 1
                if ["left", "center", "right", "natural"].contains(f.alignment) {
                    field["textAlignment"] = "PKTextAlignment" + f.alignment.prefix(1).uppercased() + f.alignment.dropFirst()
                }
                if section == "backFields" {
                    field["dataDetectorTypes"] = ["PKDataDetectorTypePhoneNumber", "PKDataDetectorTypeLink",
                                                  "PKDataDetectorTypeAddress", "PKDataDetectorTypeCalendarEvent"]
                }
                return field
            }
        }
        if style == "boardingPass" {
            body["transitType"] = transitTypes.contains(p.transitType ?? "") ? p.transitType! : "PKTransitTypeGeneric"
        }

        var pass: [String: Any] = [
            "formatVersion": 1,
            "passTypeIdentifier": passTypeIdentifier,
            "teamIdentifier": teamIdentifier,
            "serialNumber": p.serialNumber,
            "organizationName": p.organizationName,
            "description": p.description,
        ]
        if style == "posterGeneric" {
            // iOS 27+: póster. iOS 26 y anteriores usan el estilo genérico (recomendación de Apple, WWDC26).
            pass["posterGeneric"] = body
            pass["generic"] = body
        } else {
            pass[style] = body
        }
        if let t = p.logoText, !t.isEmpty { pass["logoText"] = t }
        if let c = rgb(p.backgroundColor) { pass["backgroundColor"] = c }
        if let c = rgb(p.foregroundColor) { pass["foregroundColor"] = c }
        if let c = rgb(p.labelColor) { pass["labelColor"] = c }
        if let b = p.barcode, !b.message.isEmpty, let format = barcodeFormats[b.format] {
            var bc: [String: Any] = ["format": format, "message": b.message, "messageEncoding": "iso-8859-1"]
            if let alt = b.altText, !alt.isEmpty { bc["altText"] = alt }
            pass["barcodes"] = [bc]
            if b.format != "code128" { pass["barcode"] = bc }   // compatibilidad con iOS antiguos
        }
        if let d = p.relevantDate { pass["relevantDate"] = d }
        if let d = p.expirationDate { pass["expirationDate"] = d }
        if !p.locations.isEmpty {
            pass["locations"] = p.locations.prefix(10).map { l -> [String: Any] in
                var o: [String: Any] = ["latitude": l.latitude, "longitude": l.longitude]
                if let t = l.relevantText, !t.isEmpty { o["relevantText"] = t }
                return o
            }
        }
        if p.sharingProhibited { pass["sharingProhibited"] = true }
        return try JSONSerialization.data(withJSONObject: pass, options: [.sortedKeys])
    }
}

// MARK: - Ensamblado del .pkpass

enum PKPassBuilder {
    static let imageNames = ["icon", "logo", "strip", "thumbnail", "background", "footer", "artwork"]

    static func isAllowedImageName(_ name: String) -> Bool {
        guard name.hasSuffix(".png") else { return false }
        var base = String(name.dropLast(4))
        if base.hasSuffix("@2x") || base.hasSuffix("@3x") { base = String(base.dropLast(3)) }
        return imageNames.contains(base)
    }

    /// Archivos del pase + manifest.json, listos para firmar.
    struct Prepared {
        let files: [(String, Data)]
        let manifest: Data
    }

    /// - Parameters:
    ///   - sha1Hex: hash SHA-1 en hexadecimal (para manifest.json).
    ///   - signManifest: devuelve la firma PKCS#7 (DER) de manifest.json.
    static func build(_ payload: PassPayload, passTypeIdentifier: String, teamIdentifier: String,
                      sha1Hex: (Data) -> String, signManifest: (Data) throws -> Data) throws -> Data {
        let prepared = try prepare(payload, passTypeIdentifier: passTypeIdentifier, teamIdentifier: teamIdentifier, sha1Hex: sha1Hex)
        return assemble(prepared, signature: try signManifest(prepared.manifest))
    }

    /// Paso 1: pass.json, imágenes y manifest.json. Sólo el manifest (huellas SHA-1) necesita firmarse.
    static func prepare(_ payload: PassPayload, passTypeIdentifier: String, teamIdentifier: String,
                        sha1Hex: (Data) -> String) throws -> Prepared {
        var files: [(String, Data)] = []
        files.append(("pass.json", try PassJSON.make(payload, passTypeIdentifier: passTypeIdentifier, teamIdentifier: teamIdentifier)))
        for name in payload.images.keys.sorted() where isAllowedImageName(name) {
            guard let data = Data(base64Encoded: payload.images[name]!),
                  data.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) else {
                throw PassPackageError.invalidImage(name)
            }
            files.append((name, data))
        }
        guard files.contains(where: { $0.0 == "icon.png" }) else { throw PassPackageError.missingIcon }

        var manifest: [String: String] = [:]
        for (name, data) in files { manifest[name] = sha1Hex(data) }
        let manifestData = try JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys])
        return Prepared(files: files, manifest: manifestData)
    }

    /// Paso 2: añade manifest.json y la firma, y empaqueta el .pkpass.
    static func assemble(_ prepared: Prepared, signature: Data) -> Data {
        ZipWriter.archive(prepared.files + [("manifest.json", prepared.manifest), ("signature", signature)])
    }
}

// MARK: - DER (ASN.1) mínimo

enum DER {
    static func length(_ n: Int) -> [UInt8] {
        if n < 0x80 { return [UInt8(n)] }
        var bytes: [UInt8] = []
        var v = n
        while v > 0 { bytes.insert(UInt8(v & 0xFF), at: 0); v >>= 8 }
        return [0x80 | UInt8(bytes.count)] + bytes
    }
    static func tlv(_ tag: UInt8, _ content: [UInt8]) -> [UInt8] { [tag] + length(content.count) + content }
    static func sequence(_ parts: [[UInt8]]) -> [UInt8] { tlv(0x30, parts.flatMap { $0 }) }
    /// SET OF en DER: los elementos se ordenan por su codificación.
    static func set(_ parts: [[UInt8]]) -> [UInt8] {
        tlv(0x31, parts.sorted { $0.lexicographicallyPrecedes($1) }.flatMap { $0 })
    }
    static func integer(_ v: Int) -> [UInt8] {
        var bytes: [UInt8] = []
        var x = v
        repeat { bytes.insert(UInt8(x & 0xFF), at: 0); x >>= 8 } while x > 0
        if bytes[0] & 0x80 != 0 { bytes.insert(0, at: 0) }
        return tlv(0x02, bytes)
    }
    static let null: [UInt8] = [0x05, 0x00]
    static func octetString(_ d: [UInt8]) -> [UInt8] { tlv(0x04, d) }
    static func oid(_ dotted: String) -> [UInt8] {
        let arcs = dotted.split(separator: ".").compactMap { UInt64($0) }
        var out: [UInt8] = [UInt8(arcs[0] * 40 + arcs[1])]
        for arc in arcs.dropFirst(2) {
            var chunk: [UInt8] = [UInt8(arc & 0x7F)]
            var v = arc >> 7
            while v > 0 { chunk.insert(UInt8(v & 0x7F) | 0x80, at: 0); v >>= 7 }
            out += chunk
        }
        return tlv(0x06, out)
    }
    static func utcTime(_ date: Date) -> [UInt8] {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyMMddHHmmss'Z'"
        return tlv(0x17, Array(f.string(from: date).utf8))
    }

    // Lectura

    struct Node {
        let tag: UInt8
        let start: Int        // inicio del TLV completo
        let contentStart: Int
        let end: Int          // fin (exclusivo)
        func raw(_ b: [UInt8]) -> [UInt8] { Array(b[start..<end]) }
        func content(_ b: [UInt8]) -> [UInt8] { Array(b[contentStart..<end]) }
    }

    static func read(_ b: [UInt8], at i: Int) throws -> Node {
        guard i + 1 < b.count else { throw PassPackageError.invalidCertificate("DER truncado") }
        let tag = b[i]
        var len = Int(b[i + 1])
        var p = i + 2
        if len & 0x80 != 0 {
            let n = len & 0x7F
            guard n > 0, n <= 4, p + n <= b.count else { throw PassPackageError.invalidCertificate("longitud DER inválida") }
            len = 0
            for k in 0..<n { len = (len << 8) | Int(b[p + k]) }
            p += n
        }
        guard p + len <= b.count else { throw PassPackageError.invalidCertificate("DER truncado") }
        return Node(tag: tag, start: i, contentStart: p, end: p + len)
    }

    static func children(_ b: [UInt8], of node: Node) throws -> [Node] {
        var out: [Node] = []
        var i = node.contentStart
        while i < node.end { let c = try read(b, at: i); out.append(c); i = c.end }
        return out
    }

    static func oidString(_ content: [UInt8]) -> String {
        guard let first = content.first else { return "" }
        var arcs: [UInt64] = [UInt64(first / 40), UInt64(first % 40)]
        var v: UInt64 = 0
        for byte in content.dropFirst() {
            v = (v << 7) | UInt64(byte & 0x7F)
            if byte & 0x80 == 0 { arcs.append(v); v = 0 }
        }
        return arcs.map(String.init).joined(separator: ".")
    }

    static func time(_ node: Node, _ b: [UInt8]) -> Date? {
        let s = String(decoding: node.content(b), as: UTF8.self)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = node.tag == 0x17 ? "yyMMddHHmmss'Z'" : "yyyyMMddHHmmss'Z'"
        return f.date(from: s)
    }
}

// MARK: - Certificado X.509 (sólo lo necesario)

struct CertificateInfo {
    let der: [UInt8]
    let serialTLV: [UInt8]
    let issuerTLV: [UInt8]
    let subjectTLV: [UInt8]
    let subject: [String: String]     // OID → valor
    let issuer: [String: String]
    let notAfter: Date?

    static let oidUID = "0.9.2342.19200300.100.1.1"
    static let oidOU = "2.5.4.11"
    static let oidCN = "2.5.4.3"

    var passTypeIdentifier: String? { subject[Self.oidUID] }
    var teamIdentifier: String? { subject[Self.oidOU] }
    var commonName: String? { subject[Self.oidCN] }
    var issuerName: String? { issuer[Self.oidCN] }
    var isPassCertificate: Bool { passTypeIdentifier?.hasPrefix("pass.") == true }

    init(der: [UInt8]) throws {
        self.der = der
        let cert = try DER.read(der, at: 0)
        guard cert.tag == 0x30, let tbs = try DER.children(der, of: cert).first, tbs.tag == 0x30 else {
            throw PassPackageError.invalidCertificate("formato desconocido")
        }
        var parts = try DER.children(der, of: tbs)
        if parts.first?.tag == 0xA0 { parts.removeFirst() }   // versión
        guard parts.count >= 5 else { throw PassPackageError.invalidCertificate("estructura incompleta") }
        serialTLV = parts[0].raw(der)
        issuerTLV = parts[2].raw(der)
        subjectTLV = parts[4].raw(der)
        let validity = try DER.children(der, of: parts[3])
        notAfter = validity.count == 2 ? DER.time(validity[1], der) : nil
        subject = try Self.names(der, parts[4])
        issuer = try Self.names(der, parts[2])
    }

    /// Acepta DER o PEM.
    init(data: Data) throws {
        if let text = String(data: data, encoding: .utf8), text.contains("-----BEGIN CERTIFICATE-----") {
            let body = text.components(separatedBy: "-----BEGIN CERTIFICATE-----")[1]
                .components(separatedBy: "-----END CERTIFICATE-----")[0]
                .components(separatedBy: .whitespacesAndNewlines).joined()
            guard let der = Data(base64Encoded: body) else { throw PassPackageError.invalidCertificate("PEM inválido") }
            try self.init(der: Array(der))
        } else {
            try self.init(der: Array(data))
        }
    }

    private static func names(_ b: [UInt8], _ name: DER.Node) throws -> [String: String] {
        var out: [String: String] = [:]
        for rdn in try DER.children(b, of: name) {
            for atv in try DER.children(b, of: rdn) {
                let kv = try DER.children(b, of: atv)
                guard kv.count == 2, kv[0].tag == 0x06 else { continue }
                out[DER.oidString(kv[0].content(b))] = String(decoding: kv[1].content(b), as: UTF8.self)
            }
        }
        return out
    }
}

// MARK: - PKCS#7 / CMS SignedData desacoplado

enum PKCS7 {
    enum KeyAlgorithm { case rsa, ecdsa }

    static let oidData = "1.2.840.113549.1.7.1"
    static let oidSignedData = "1.2.840.113549.1.7.2"
    static let oidSHA256 = "2.16.840.1.101.3.4.2.1"
    static let oidRSA = "1.2.840.113549.1.1.1"
    static let oidECDSASHA256 = "1.2.840.10045.4.3.2"
    static let oidContentType = "1.2.840.113549.1.9.3"
    static let oidMessageDigest = "1.2.840.113549.1.9.4"
    static let oidSigningTime = "1.2.840.113549.1.9.5"

    /// - Parameter sign: firma los bytes recibidos (atributos firmados) con SHA-256 + la clave privada.
    static func detachedSignature(content: Data, signer: CertificateInfo, chain: [CertificateInfo],
                                  algorithm: KeyAlgorithm, signingTime: Date = Date(),
                                  sha256: (Data) -> Data, sign: (Data) throws -> Data) throws -> Data {
        let digestAlg = DER.sequence([DER.oid(oidSHA256), DER.null])
        let attributes: [[UInt8]] = [
            DER.sequence([DER.oid(oidContentType), DER.set([DER.oid(oidData)])]),
            DER.sequence([DER.oid(oidSigningTime), DER.set([DER.utcTime(signingTime)])]),
            DER.sequence([DER.oid(oidMessageDigest), DER.set([DER.octetString(Array(sha256(content)))])]),
        ]
        let signedAttrsSet = DER.set(attributes)                       // lo que se firma (etiqueta SET)
        let signedAttrsImplicit = [0xA0] + Array(signedAttrsSet.dropFirst())  // [0] IMPLICIT en SignerInfo
        let signature = try sign(Data(signedAttrsSet))

        let sigAlg = algorithm == .rsa
            ? DER.sequence([DER.oid(oidRSA), DER.null])
            : DER.sequence([DER.oid(oidECDSASHA256)])

        let signerInfo = DER.sequence([
            DER.integer(1),
            DER.sequence([signer.issuerTLV, signer.serialTLV]),
            digestAlg,
            signedAttrsImplicit,
            sigAlg,
            DER.octetString(Array(signature)),
        ])
        let signedData = DER.sequence([
            DER.integer(1),
            DER.set([digestAlg]),
            DER.sequence([DER.oid(oidData)]),                          // contenido desacoplado
            DER.tlv(0xA0, ([signer] + chain).flatMap { $0.der }),       // certificates [0] IMPLICIT
            DER.set([signerInfo]),
        ])
        return Data(DER.sequence([DER.oid(oidSignedData), DER.tlv(0xA0, signedData)]))
    }
}

// MARK: - ZIP (sin compresión, suficiente para .pkpass)

enum ZipWriter {
    private static let crcTable: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func crc32(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFFFFFF
        for b in data { c = crcTable[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFFFFFF
    }

    static func archive(_ files: [(String, Data)], date: Date = Date()) -> Data {
        var out = Data()
        var central = Data()
        let (dosTime, dosDate) = dos(date)

        func u16(_ v: UInt16, _ d: inout Data) { d.append(UInt8(v & 0xFF)); d.append(UInt8(v >> 8)) }
        func u32(_ v: UInt32, _ d: inout Data) { for s in stride(from: 0, to: 32, by: 8) { d.append(UInt8((v >> UInt32(s)) & 0xFF)) } }

        for (name, data) in files {
            let nameBytes = Data(name.utf8)
            let crc = crc32(data)
            let offset = UInt32(out.count)
            // Cabecera local
            u32(0x04034B50, &out); u16(20, &out); u16(0x0800, &out); u16(0, &out)
            u16(dosTime, &out); u16(dosDate, &out); u32(crc, &out)
            u32(UInt32(data.count), &out); u32(UInt32(data.count), &out)
            u16(UInt16(nameBytes.count), &out); u16(0, &out)
            out.append(nameBytes); out.append(data)
            // Directorio central
            u32(0x02014B50, &central); u16(20, &central); u16(20, &central); u16(0x0800, &central); u16(0, &central)
            u16(dosTime, &central); u16(dosDate, &central); u32(crc, &central)
            u32(UInt32(data.count), &central); u32(UInt32(data.count), &central)
            u16(UInt16(nameBytes.count), &central); u16(0, &central); u16(0, &central)
            u16(0, &central); u16(0, &central); u32(0, &central); u32(offset, &central)
            central.append(nameBytes)
        }
        let cdOffset = UInt32(out.count)
        out.append(central)
        u32(0x06054B50, &out); u16(0, &out); u16(0, &out)
        u16(UInt16(files.count), &out); u16(UInt16(files.count), &out)
        u32(UInt32(central.count), &out); u32(cdOffset, &out); u16(0, &out)
        return out
    }

    private static func dos(_ date: Date) -> (UInt16, UInt16) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let hour: Int = c.hour ?? 0, minute: Int = c.minute ?? 0, second: Int = c.second ?? 0
        let year: Int = max((c.year ?? 1980) - 1980, 0), month: Int = c.month ?? 1, dayOfMonth: Int = c.day ?? 1
        let time: Int = (hour << 11) | (minute << 5) | (second / 2)
        let day: Int = (year << 9) | (month << 5) | dayOfMonth
        return (UInt16(truncatingIfNeeded: time), UInt16(truncatingIfNeeded: day))
    }
}
