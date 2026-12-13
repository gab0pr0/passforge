import Foundation
import PassKit

enum SigningMode: String, CaseIterable, Identifiable {
    case device, server
    var id: String { rawValue }
    var title: String { self == .device ? "En este iPhone" : "Servidor propio" }
}

/// Punto único para firmar: en el iPhone (certificado .p12) o con el servidor.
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
        switch mode {
        case .server:
            return try await SignerClient.sign(payload)
        case .device:
            let identity = try await LocalSignerStore.identity()
            let data = try await Task.detached(priority: .userInitiated) { try identity.makePkpass(payload) }.value
            do { return (try PKPass(data: data), data) } catch { throw SignerError.invalidPass }
        }
    }
}

/// Guarda el .p12 y su contraseña en el Llavero (sólo este dispositivo) y obtiene el certificado WWDR de Apple.
enum LocalSignerStore {
    private static let p12Key = "passCertificateP12"
    private static let passwordKey = "passCertificatePassword"
    static let wwdrURL = URL(string: "https://www.apple.com/certificateauthority/AppleWWDRCAG4.cer")!

    static var hasCertificate: Bool { Keychain.readData(p12Key) != nil }

    /// Valida e importa el certificado. Devuelve su información si todo es correcto.
    static func install(p12: Data, password: String) async throws -> CertificateInfo {
        let identity = try PassSigningIdentity.load(p12: p12, password: password, wwdr: try await wwdr())
        try Keychain.writeData(p12Key, p12)
        Keychain.write(passwordKey, password)
        cached = identity
        return identity.certificate
    }

    static func remove() {
        Keychain.write(p12Key, "")
        Keychain.write(passwordKey, "")
        cached = nil
    }

    nonisolated(unsafe) private static var cached: PassSigningIdentity?

    static func identity() async throws -> PassSigningIdentity {
        if let cached { return cached }
        guard let p12 = Keychain.readData(p12Key) else { throw SignerError.notConfigured }
        let id = try PassSigningIdentity.load(p12: p12, password: Keychain.read(passwordKey) ?? "", wwdr: try await wwdr())
        cached = id
        return id
    }

    static func certificateInfo() async -> CertificateInfo? { try? await identity().certificate }

    /// WWDR G4: incluido en la app → copia en caché → descarga desde apple.com.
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
