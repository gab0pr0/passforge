// Prueba en macOS con el framework Security real: importa un .p12, firma un pase y lo guarda.
import Foundation

let a = CommandLine.arguments   // payload.json pass.p12 password wwdr.pem out.pkpass
let payload = try JSONDecoder().decode(PassPayload.self, from: Data(contentsOf: URL(fileURLWithPath: a[1])))
let identity = try PassSigningIdentity.load(p12: Data(contentsOf: URL(fileURLWithPath: a[2])), password: a[3],
                                            wwdr: Data(contentsOf: URL(fileURLWithPath: a[4])))
print("Identidad:", identity.certificate.passTypeIdentifier!, identity.certificate.teamIdentifier!, identity.algorithm)
do {
    _ = try PassSigningIdentity.load(p12: Data(contentsOf: URL(fileURLWithPath: a[2])), password: "incorrecta",
                                     wwdr: Data(contentsOf: URL(fileURLWithPath: a[4])))
    fatalError("debió rechazar la contraseña")
} catch PassCryptoError.wrongPassword { print("Contraseña incorrecta detectada: OK") }
let data = try identity.makePkpass(payload)
try data.write(to: URL(fileURLWithPath: a[5]))
print("pkpass:", data.count, "bytes")
