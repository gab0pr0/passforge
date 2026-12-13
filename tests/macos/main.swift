// Pruebas en macOS con los frameworks reales de Apple (Security, Vision, Core Image, Core Graphics).
import Foundation
import Security
import UniformTypeIdentifiers

func check(_ cond: Bool, _ msg: String) { if !cond { print("FALLO:", msg); exit(1) } else { print("OK:", msg) } }
func file(_ p: String) throws -> Data { try Data(contentsOf: URL(fileURLWithPath: p)) }

let a = CommandLine.arguments
switch a[1] {
case "p12":   // payload.json pass.p12 password wwdr.pem out.pkpass
    let payload = try JSONDecoder().decode(PassPayload.self, from: file(a[2]))
    let identity = try PassSigningIdentity.load(p12: file(a[3]), password: a[4], wwdr: file(a[5]))
    check(identity.certificate.passTypeIdentifier == "pass.com.ejemplo.passforge", "p12 importado (\(identity.algorithm))")
    do { _ = try PassSigningIdentity.load(p12: file(a[3]), password: "incorrecta", wwdr: file(a[5])); check(false, "contraseña") }
    catch PassCryptoError.wrongPassword { print("OK: contraseña incorrecta detectada") }
    try identity.makePkpass(payload).write(to: URL(fileURLWithPath: a[6]))

case "newkey":   // out.csr  — clave RSA nueva (como en el iPhone) + CSR
    var error: Unmanaged<CFError>?
    let attrs: [String: Any] = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits as String: 2048]
    guard let key = SecKeyCreateRandomKey(attrs as CFDictionary, &error) else { fatalError("clave") }
    try PassKeyStore.certificateSigningRequest(for: key).write(to: URL(fileURLWithPath: a[2]))
    // Guarda la clave para el siguiente paso (sólo en la prueba).
    let priv = SecKeyCopyExternalRepresentation(key, &error)! as Data
    try priv.write(to: URL(fileURLWithPath: a[2] + ".key"))
    print("OK: CSR creada con Security.framework")

case "poster":   // foto.jpg csr.key cert.cer wwdr.pem otra.cer outdir
    let out = URL(fileURLWithPath: a[7])
    // 1. Recorte automático con Vision + Core Image
    guard let r = DocumentProcessor.process(photo: try file(a[2])) else { fatalError("no se pudo procesar la foto") }
    let aspect = Double(r.document.width) / Double(r.document.height)
    print("Foto \(r.source.width)×\(r.source.height) → documento \(r.document.width)×\(r.document.height) (proporción \(String(format: "%.3f", aspect)))")
    print("Esquinas detectadas:", r.quad.points.map { String(format: "(%.3f, %.3f)", $0.x, $0.y) }.joined(separator: " "))
    check(r.detected, "documento detectado automáticamente")
    // La foto de prueba es una credencial de 85.6 × 54 mm inclinada ~30° (tests/fixtures/generar_foto.py).
    check(abs(aspect - 85.6 / 54) / (85.6 / 54) < 0.06, "enderezado con la proporción real de la tarjeta (1.585), no la aparente")
    check(PosterLayout.aspect(for: .idCard, detected: aspect) == 85.6 / 54, "reconocida como tamaño tarjeta: se muestra en 85.6 × 54 exactos")
    try DocumentProcessor.encode(r.document, type: .png)!.write(to: out.appendingPathComponent("1-documento-recortado.png"))
    // 2. Póster (artwork) en las tres escalas
    let files = PosterComposer.artworkFiles(document: r.document, kind: .idCard, backgroundHex: "#0B3D91")
    check(Set(files.keys) == ["artwork.png", "artwork@2x.png", "artwork@3x.png"], "artwork @1x/@2x/@3x generados")
    for (name, data) in files {
        try data.write(to: out.appendingPathComponent("2-" + name))
        let img = DocumentProcessor.loadOriented(data, maxDimension: 9999)!
        let s = name.contains("@3x") ? 3 : name.contains("@2x") ? 2 : 1
        check(img.width == 358 * s && img.height == 448 * s, "\(name) mide \(img.width)×\(img.height) px (358×448 pt @\(s)x)")
    }
    print("Tamaño del póster @3x:", files["artwork@3x.png"]!.count / 1024, "KB")
    // 3. Clave creada "en el iPhone" + certificado de Apple → pase firmado
    var error: Unmanaged<CFError>?
    let keyAttrs: [String: Any] = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA, kSecAttrKeyClass as String: kSecAttrKeyClassPrivate]
    guard let key = SecKeyCreateWithData(try file(a[3]) as CFData, keyAttrs as CFDictionary, &error) else { fatalError("clave") }
    let identity = try PassSigningIdentity.load(key: key, certificateDER: file(a[4]), wwdr: file(a[5]))
    check(identity.certificate.teamIdentifier == "ABCDE12345", "certificado .cer emparejado con la clave del iPhone")
    do { _ = try PassSigningIdentity.load(key: key, certificateDER: file(a[6]), wwdr: file(a[5])); check(false, "cert ajeno") }
    catch PassCryptoError.keyMismatch { print("OK: certificado de otra clave rechazado") }
    var images = files.mapValues { $0.base64EncodedString() }
    images["icon.png"] = files["artwork.png"]!.base64EncodedString()   // cualquier PNG vale para la prueba
    var empty: [String: [PassPayload.Field]] = [:]
    for s in ["headerFields", "primaryFields", "secondaryFields", "auxiliaryFields", "backFields"] { empty[s] = [] }
    let payload = PassPayload(style: "posterGeneric", transitType: nil, serialNumber: "DOC-TEST", organizationName: "Identificación personal",
                              description: "Identificación personal", logoText: nil, backgroundColor: "#0B3D91",
                              foregroundColor: "#FFFFFF", labelColor: "#C7C7CC", fields: empty, barcode: nil,
                              relevantDate: nil, expirationDate: nil, locations: [], sharingProhibited: true, images: images)
    let pkpass = try identity.makePkpass(payload)
    try pkpass.write(to: out.appendingPathComponent("documento.pkpass"))
    print("OK: pase póster firmado (\(pkpass.count / 1024) KB)")

default: print("modo desconocido"); exit(2)
}
