// Pruebas del núcleo portable en Linux (en el iPhone se usan Security/CryptoKit en lugar de OpenSSL).
import Foundation

func sh(_ args: [String], input: Data? = nil) throws -> Data {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    p.arguments = args
    let out = Pipe(); p.standardOutput = out
    let inp = Pipe(); if input != nil { p.standardInput = inp }
    try p.run()
    if let input { inp.fileHandleForWriting.write(input); try inp.fileHandleForWriting.close() }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    guard p.terminationStatus == 0 else { throw NSError(domain: "sh", code: Int(p.terminationStatus)) }
    return data
}
func hex(_ d: Data) -> String { d.map { String(format: "%02x", $0) }.joined() }
func check(_ cond: Bool, _ msg: String) { if !cond { print("FALLO:", msg); exit(1) } else { print("OK:", msg) } }

let a = CommandLine.arguments
switch a[1] {
case "pass":   // payload.json signer.pem wwdr.pem key.pem out.pkpass
    let payload = try JSONDecoder().decode(PassPayload.self, from: Data(contentsOf: URL(fileURLWithPath: a[2])))
    let signer = try CertificateInfo(data: Data(contentsOf: URL(fileURLWithPath: a[3])))
    let wwdr = try CertificateInfo(data: Data(contentsOf: URL(fileURLWithPath: a[4])))
    print("Pass Type ID:", signer.passTypeIdentifier ?? "-", "| Team:", signer.teamIdentifier ?? "-")
    check(signer.issuerTLV == wwdr.subjectTLV, "el emisor coincide con WWDR")
    // Firma en dos pasos: sólo el manifest viaja al "firmante".
    let prepared = try PKPassBuilder.prepare(payload, passTypeIdentifier: signer.passTypeIdentifier!,
                                             teamIdentifier: signer.teamIdentifier!,
                                             sha1Hex: { hex(try! sh(["openssl", "dgst", "-sha1", "-binary"], input: $0)) })
    let manifest = try JSONSerialization.jsonObject(with: prepared.manifest) as! [String: String]
    check(manifest.values.allSatisfy { $0.count == 40 }, "manifest sólo contiene huellas SHA-1 (\(manifest.count) archivos)")
    let signature = try PKCS7.detachedSignature(
        content: prepared.manifest, signer: signer, chain: [wwdr], algorithm: .rsa,
        sha256: { try! sh(["openssl", "dgst", "-sha256", "-binary"], input: $0) },
        sign: { try sh(["openssl", "dgst", "-sha256", "-sign", a[5]], input: $0) })
    let pkpass = PKPassBuilder.assemble(prepared, signature: signature)
    try pkpass.write(to: URL(fileURLWithPath: a[6]))
    print("pkpass:", pkpass.count, "bytes")

case "csr":    // key.pem pubkey-pkcs1.der out.csr
    let pub = try Data(contentsOf: URL(fileURLWithPath: a[3]))
    let der = try CertificateRequest.make(commonName: "PassForge", email: "pases@example.com", publicKeyPKCS1: Array(pub),
                                          sign: { try sh(["openssl", "dgst", "-sha256", "-sign", a[2]], input: $0) })
    try CertificateRequest.pem(der).write(toFile: a[4], atomically: true, encoding: .utf8)
    print("CSR:", der.count, "bytes")

case "layout":
    let ine = PosterLayout.documentRect(aspect: PosterLayout.aspect(for: .idCard, detected: 1.52))
    print("INE:", ine)
    check(ine.width == 358, "INE a todo el ancho (358 pt)")
    check(abs(ine.width / ine.height - 85.6 / 54) < 1e-9, "INE en proporción real 85.6 × 54")
    check(ine.y >= PosterLayout.headerReserve && ine.y + ine.height <= PosterLayout.height - PosterLayout.footerReserve,
          "INE dentro de la zona segura (arriba \(Int(ine.y)) pt, abajo \(Int(448 - ine.y - ine.height)) pt de color liso)")
    let pas = PosterLayout.documentRect(aspect: PosterLayout.aspect(for: .passport, detected: 1.47))
    print("Pasaporte:", pas)
    check(pas.width == 358 && abs(pas.width / pas.height - 125.0 / 88) < 1e-9, "pasaporte a todo el ancho y proporción 125 × 88")
    let hoja = PosterLayout.documentRect(aspect: PosterLayout.aspect(for: .natural, detected: 0.707))
    print("Hoja A4:", hoja)
    check(hoja.height == PosterLayout.safeHeight && abs(hoja.width / hoja.height - 0.707) < 1e-9, "hoja vertical sin deformar ni recortar")
    check(PosterLayout.aspect(for: .idCard, detected: 0.64) == 54 / 85.6, "INE vertical reconocida")
    check(PosterLayout.aspect(for: .idCard, detected: 1.0) == 1.0, "proporción muy distinta se respeta")

default: print("modo desconocido"); exit(2)
}
