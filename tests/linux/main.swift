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

case "perspective":
    // Cámara estenopeica sintética: un rectángulo de proporción conocida, inclinado en varios ángulos.
    typealias P = PerspectiveAspect.Point
    let (W, H) = (4032.0, 3024.0)
    let focal = 26 / 43.27 * (W * W + H * H).squareRoot()
    func project(aspect: Double, pitch: Double, yaw: Double, roll: Double, distance: Double, noise: Double, seed: inout UInt64) -> [P] {
        func rnd() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 11) / Double(1 << 53) * 2 - 1 }
        let (a, b, c) = (pitch * .pi / 180, yaw * .pi / 180, roll * .pi / 180)
        let w = 1.0, h = 1.0 / aspect
        return [(-w / 2, -h / 2), (w / 2, -h / 2), (w / 2, h / 2), (-w / 2, h / 2)].map { (X, Y) -> P in
            // R = Rz(roll) · Rx(pitch) · Ry(yaw)
            var x = X * cos(b), y = Y, z = -X * sin(b)
            (y, z) = (y * cos(a) - z * sin(a), y * sin(a) + z * cos(a))
            (x, y) = (x * cos(c) - y * sin(c), x * sin(c) + y * cos(c))
            z += distance
            return P(x: focal * x / z + W / 2 + noise * rnd(), y: focal * y / z + H / 2 + noise * rnd())
        }
    }
    var seed: UInt64 = 42
    var worstExact = 0.0, worstNoisy = 0.0, worstApparent = 0.0
    for aspect in [85.6 / 54, 125.0 / 88, 210.0 / 297, 1.0] {
        for pitch in stride(from: -35.0, through: 35.0, by: 7) {
            for yaw in stride(from: -25.0, through: 25.0, by: 5) {
                let roll = (pitch + yaw) / 3, distance = 1.6 + abs(yaw) / 40
                let q = project(aspect: aspect, pitch: pitch, yaw: yaw, roll: roll, distance: distance, noise: 0, seed: &seed)
                let e = PerspectiveAspect.estimate(topLeft: q[0], topRight: q[1], bottomRight: q[2], bottomLeft: q[3], imageWidth: W, imageHeight: H)
                worstExact = max(worstExact, abs(e - aspect) / aspect)
                worstApparent = max(worstApparent, abs(PerspectiveAspect.edgeAspect(q[0], q[1], q[2], q[3]) - aspect) / aspect)
                let n = project(aspect: aspect, pitch: pitch, yaw: yaw, roll: roll, distance: distance, noise: 8, seed: &seed)
                let en = PerspectiveAspect.estimate(topLeft: n[0], topRight: n[1], bottomRight: n[2], bottomLeft: n[3], imageWidth: W, imageHeight: H)
                worstNoisy = max(worstNoisy, abs(en - aspect) / aspect)
            }
        }
    }
    print(String(format: "Peor error: sin corregir %.1f%%, corregido %.3f%%, con esquinas ±8 px %.1f%%", worstApparent * 100, worstExact * 100, worstNoisy * 100))
    check(worstExact < 0.005, "proporción real recuperada en fotos inclinadas hasta 35°")
    check(worstNoisy < 0.06, "tolera esquinas imprecisas (±8 px)")
    let flat = project(aspect: 85.6 / 54, pitch: 0, yaw: 0, roll: 12, distance: 2, noise: 0, seed: &seed)
    let ef = PerspectiveAspect.estimate(topLeft: flat[0], topRight: flat[1], bottomRight: flat[2], bottomLeft: flat[3], imageWidth: W, imageHeight: H)
    check(abs(ef - 85.6 / 54) < 1e-6, "foto de frente: proporción exacta")
    let bad = [P(x: 0, y: 0), P(x: 100, y: 100), P(x: 100, y: 0), P(x: 0, y: 100)]
    let eb = PerspectiveAspect.estimate(topLeft: bad[0], topRight: bad[1], bottomRight: bad[2], bottomLeft: bad[3], imageWidth: W, imageHeight: H)
    check(eb.isFinite && eb > 0, "esquinas cruzadas no rompen el cálculo")

default: print("modo desconocido"); exit(2)
}
