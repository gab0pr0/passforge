// Prueba de PassPackager.swift en Linux: firma con OpenSSL (en el iPhone se usa Security/CryptoKit).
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

let a = CommandLine.arguments   // payload.json signer.pem wwdr.pem key.pem out.pkpass
let payload = try JSONDecoder().decode(PassPayload.self, from: Data(contentsOf: URL(fileURLWithPath: a[1])))
let signer = try CertificateInfo(data: Data(contentsOf: URL(fileURLWithPath: a[2])))
let wwdr = try CertificateInfo(data: Data(contentsOf: URL(fileURLWithPath: a[3])))
print("Pass Type ID:", signer.passTypeIdentifier ?? "-", "| Team:", signer.teamIdentifier ?? "-",
      "| Emisor:", signer.issuerName ?? "-", "| Vence:", signer.notAfter.map { "\($0)" } ?? "-")
precondition(signer.issuerTLV == wwdr.subjectTLV, "el emisor no coincide con WWDR")

let pkpass = try PKPassBuilder.build(
    payload,
    passTypeIdentifier: signer.passTypeIdentifier!, teamIdentifier: signer.teamIdentifier!,
    sha1Hex: { hex(try! sh(["openssl", "dgst", "-sha1", "-binary"], input: $0)) },
    signManifest: { manifest in
        try PKCS7.detachedSignature(
            content: manifest, signer: signer, chain: [wwdr], algorithm: .rsa,
            sha256: { try! sh(["openssl", "dgst", "-sha256", "-binary"], input: $0) },
            sign: { try sh(["openssl", "dgst", "-sha256", "-sign", a[4]], input: $0) })
    })
try pkpass.write(to: URL(fileURLWithPath: a[5]))
print("pkpass:", pkpass.count, "bytes")
