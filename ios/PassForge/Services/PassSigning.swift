import Foundation
import PassKit

enum SigningMode: String, CaseIterable, Identifiable {
    case device, server
    var id: String { rawValue }
    var title: String { self == .device ? "En este iPhone" : "Servidor propio" }
}

/// Punto único para firmar: en el iPhone (recomendado) o con el servidor propio.
/// En ambos casos las imágenes NUNCA salen del iPhone: al servidor sólo se envía manifest.json (huellas SHA-1).
enum PassSigning {
    static var mode: SigningMode {
        get { SigningMode(rawValue: UserDefaults.standard.string(forKey: "signingMode") ?? "") ?? .device }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "signingMode") }
    }

    static var isConfigured: Bool {
        mode == .device ? LocalSignerStore.hasCertificate : SignerSettings.isConfigured
    }

    @MainActor
    static func sign(_ card: PassCard) async throws -> (PKPass, Data) {
        let payload = SignerClient.makeRequest(for: card)   // usa UIKit para las imágenes → hilo principal
        let data: Data
        switch mode {
        case .server:
            data = try await SignerClient.signRemotely(payload)
        case .device:
            let identity = try await LocalSignerStore.identity()
            data = try await Task.detached(priority: .userInitiated) { try identity.makePkpass(payload) }.value
        }
        do { return (try PKPass(data: data), data) } catch { throw SignerError.invalidPass }
    }
}

/// Certificado de pases guardado en el Llavero de este iPhone («sólo este dispositivo», sin copia en iCloud).
/// Dos formas de tenerlo:
///  1. Un .p12 exportado desde un Mac.
///  2. Sin Mac: la app crea la clave y la CSR aquí; Apple devuelve un .cer que se empareja con esa clave.
enum LocalSignerStore {
    private static let p12Key = "passCertificateP12"
    private static let passwordKey = "passCertificatePassword"
    private static let cerKey = "passCertificateDER"
    static let wwdrURL = URL(string: "https://www.apple.com/certificateauthority/AppleWWDRCAG4.cer")!

    static var hasCertificate: Bool {
        Keychain.readData(p12Key) != nil || (Keychain.readData(cerKey) != nil && PassKeyStore.existingKey() != nil)
    }

    /// Hay una clave creada en el iPhone esperando su certificado de Apple.
    static var hasPendingKey: Bool { PassKeyStore.existingKey() != nil && Keychain.readData(cerKey) == nil }

    nonisolated(unsafe) private static var cached: PassSigningIdentity?

    // MARK: Opción 1: .p12

    static func install(p12: Data, password: String) async throws -> CertificateInfo {
        let identity = try PassSigningIdentity.load(p12: p12, password: password, wwdr: try await wwdr())
        try Keychain.writeData(p12Key, p12)
        Keychain.write(passwordKey, password)
        try Keychain.writeData(cerKey, nil)
        cached = identity
        return identity.certificate
    }

    // MARK: Opción 2: sin Mac (CSR creada en el iPhone)

    /// Crea (si no existe) la clave privada en el Llavero y devuelve la CSR en PEM para subirla a Apple.
    static func makeCertificateSigningRequest() throws -> Data {
        let key = try PassKeyStore.createKeyIfNeeded()
        return try PassKeyStore.certificateSigningRequest(for: key)
    }

    /// Importa el .cer descargado de developer.apple.com y lo empareja con la clave de este iPhone.
    static func install(certificate cer: Data) async throws -> CertificateInfo {
        guard let key = PassKeyStore.existingKey() else { throw PassCryptoError.noKey }
        let identity = try PassSigningIdentity.load(key: key, certificateDER: cer, wwdr: try await wwdr())
        try Keychain.writeData(cerKey, Data(identity.certificate.der))
        try Keychain.writeData(p12Key, nil)
        Keychain.write(passwordKey, "")
        cached = identity
        return identity.certificate
    }

    // MARK: Común

    /// Elimina el certificado. La clave creada en el iPhone se conserva para poder reutilizar la misma CSR.
    static func remove() {
        try? Keychain.writeData(p12Key, nil)
        Keychain.write(passwordKey, "")
        try? Keychain.writeData(cerKey, nil)
        cached = nil
    }

    static func identity() async throws -> PassSigningIdentity {
        if let cached { return cached }
        let id: PassSigningIdentity
        if let p12 = Keychain.readData(p12Key) {
            id = try PassSigningIdentity.load(p12: p12, password: Keychain.read(passwordKey) ?? "", wwdr: try await wwdr())
        } else if let cer = Keychain.readData(cerKey), let key = PassKeyStore.existingKey() {
            id = try PassSigningIdentity.load(key: key, certificateDER: cer, wwdr: try await wwdr())
        } else {
            throw SignerError.notConfigured
        }
        cached = id
        return id
    }

    static func certificateInfo() async -> CertificateInfo? { try? await identity().certificate }

    /// WWDR G4: incluido en la app → copia en caché → descarga desde apple.com (certificado público de Apple).
    static func wwdr() async throws -> Data {
        if let url = Bundle.main.url(forResource: "AppleWWDRCAG4", withExtension: "cer"), let d = try? Data(contentsOf: url) {
            return d
        }
        let cache = URL.applicationSupportDirectory.appending(path: "AppleWWDRCAG4.cer")
        if let d = try? Data(contentsOf: cache) { return d }
        guard let (d, resp) = try? await URLSession.shared.data(from: wwdrURL),
              (resp as? HTTPURLResponse)?.statusCode == 200, (try? CertificateInfo(data: d)) != nil else {
            throw PassCryptoError.wwdrUnavailable
        }
        try? FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? d.write(to: cache)
        return d
    }
}
