import Foundation
import PassKit

/// Configuración del servidor de firma (guardada: URL en UserDefaults, API key en Llavero).
enum SignerSettings {
    static let urlKey = "signerURL"
    static var baseURL: String {
        get { UserDefaults.standard.string(forKey: urlKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: urlKey) }
    }
    static var apiKey: String {
        get { Keychain.read("signerAPIKey") ?? "" }
        set { Keychain.write("signerAPIKey", newValue) }
    }
    static var isConfigured: Bool { URL(string: baseURL) != nil && !baseURL.isEmpty && !apiKey.isEmpty }
}

enum SignerError: LocalizedError {
    case notConfigured, server(String), invalidPass
    var errorDescription: String? {
        switch self {
        case .notConfigured: "Primero importa tu certificado de pases (.p12) en Ajustes → Firma de pases."
        case .server(let m): m
        case .invalidPass: "El servidor devolvió un pase que Wallet no acepta. Revisa los certificados."
        }
    }
}

struct SignerClient {
    typealias Request = PassPayload

    static func makeRequest(for card: PassCard) -> Request {
        if card.isDocument { return documentRequest(for: card) }
        var grouped: [String: [Request.Field]] = [:]
        for section in FieldSection.allCases {
            grouped[section.rawValue] = card.fields(in: section).prefix(section.limit)
                .map { .init(label: $0.label, value: $0.value, alignment: $0.alignment) }
        }

        var images: [String: String] = [:]
        let icon = card.iconImage ?? card.logoImage ?? card.thumbnailImage
            ?? PassImageProcessor.defaultIcon(background: card.backgroundHex, foreground: card.foregroundHex, symbol: card.category.symbol)
        if let icon { for (k, v) in PassImageProcessor.renditions(for: icon, slot: .icon) { images[k] = v.base64EncodedString() } }
        for slot in card.style.allowedImages where slot != .icon {
            if let d = card.image(slot) {
                for (k, v) in PassImageProcessor.renditions(for: d, slot: slot) { images[k] = v.base64EncodedString() }
            }
        }
        // Degradado: si no hay imagen de fondo/banda y el usuario eligió un 2º color, lo generamos.
        if !card.gradientEndHex.isEmpty {
            if card.style == .eventTicket, card.backgroundImage == nil, card.thumbnailImage == nil,
               let g = PassImageProcessor.gradient(from: card.backgroundHex, to: card.gradientEndHex, size: PassImageSlot.background.pointSize) {
                for (k, v) in PassImageProcessor.renditions(for: g, slot: .background) { images[k] = v.base64EncodedString() }
            } else if [.storeCard, .coupon].contains(card.style), card.stripImage == nil,
                      let g = PassImageProcessor.gradient(from: card.backgroundHex, to: card.gradientEndHex, size: PassImageSlot.strip.pointSize) {
                for (k, v) in PassImageProcessor.renditions(for: g, slot: .strip) { images[k] = v.base64EncodedString() }
            }
        }

        let iso = ISO8601DateFormatter()
        var locations: [Request.Location] = []
        if let lat = card.latitude, let lon = card.longitude {
            locations.append(.init(latitude: lat, longitude: lon, relevantText: card.locationText.isEmpty ? nil : card.locationText))
        }
        let barcode: Request.Barcode? = (card.barcodeFormat == .none || card.barcodeMessage.isEmpty) ? nil :
            .init(format: card.barcodeFormat.rawValue, message: card.barcodeMessage,
                  altText: card.barcodeAltText.isEmpty ? nil : card.barcodeAltText)

        return Request(
            style: card.style.rawValue,
            transitType: card.style == .boardingPass ? card.transit.rawValue : nil,
            serialNumber: card.serialNumber,
            organizationName: card.organizationName.isEmpty ? card.displayTitle : card.organizationName,
            description: card.passDescription.isEmpty ? card.displayTitle : card.passDescription,
            logoText: card.logoText.isEmpty ? nil : card.logoText,
            backgroundColor: card.backgroundHex, foregroundColor: card.foregroundHex, labelColor: card.labelHex,
            fields: grouped, barcode: barcode,
            relevantDate: card.relevantDate.map { iso.string(from: $0) },
            expirationDate: card.expirationDate.map { iso.string(from: $0) },
            locations: locations, sharingProhibited: card.sharingProhibited, images: images)
    }

    /// Documento fotografiado → póster de iOS 27 (posterGeneric) con la foto como artwork.
    /// Sin campos, sin códigos, sin datos extraídos del documento.
    static func documentRequest(for card: PassCard) -> Request {
        var images: [String: String] = [:]
        if let icon = PassImageProcessor.defaultIcon(background: card.backgroundHex, foreground: card.foregroundHex,
                                                     symbol: card.category.symbol) {
            for (k, v) in PassImageProcessor.renditions(for: icon, slot: .icon) { images[k] = v.base64EncodedString() }
        }
        if let data = card.documentImage, let doc = DocumentProcessor.loadOriented(data, maxDimension: 8192) {
            for (k, v) in PosterComposer.artworkFiles(document: doc, kind: card.documentKind ?? .natural,
                                                      backgroundHex: card.backgroundHex) {
                images[k] = v.base64EncodedString()
            }
        }
        var empty: [String: [Request.Field]] = [:]
        for section in FieldSection.allCases { empty[section.rawValue] = [] }
        return Request(
            style: "posterGeneric", transitType: nil, serialNumber: card.serialNumber,
            organizationName: card.displayTitle, description: card.displayTitle, logoText: nil,
            backgroundColor: card.backgroundHex, foregroundColor: card.foregroundHex, labelColor: card.labelHex,
            fields: empty, barcode: nil, relevantDate: nil, expirationDate: nil, locations: [],
            sharingProhibited: true, images: images)
    }

    // MARK: Servidor propio (sólo recibe manifest.json, nunca imágenes ni datos)

    private struct ServerIdentity: Decodable { let passTypeIdentifier: String; let teamIdentifier: String }

    private static func request(_ path: String, method: String = "GET", body: Data? = nil) async throws -> Data {
        guard SignerSettings.isConfigured, let url = URL(string: SignerSettings.baseURL)?.appending(path: path) else {
            throw SignerError.notConfigured
        }
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.httpMethod = method
        req.setValue(SignerSettings.apiKey, forHTTPHeaderField: "x-api-key")
        if let body { req.httpBody = body; req.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw SignerError.server("Sin respuesta del servidor") }
        guard http.statusCode == 200 else {
            let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
            throw SignerError.server(msg ?? "Error del servidor (\(http.statusCode))")
        }
        return data
    }

    /// Arma el pase en el iPhone y pide al servidor sólo la firma de manifest.json (huellas SHA-1).
    static func signRemotely(_ payload: Request) async throws -> Data {
        let id = try JSONDecoder().decode(ServerIdentity.self, from: try await request("v1/identity"))
        let prepared = try PKPassBuilder.prepare(payload, passTypeIdentifier: id.passTypeIdentifier,
                                                 teamIdentifier: id.teamIdentifier, sha1Hex: PassHash.sha1Hex)
        let body = try JSONSerialization.data(withJSONObject: ["manifest": prepared.manifest.base64EncodedString()])
        let signature = try await request("v1/sign", method: "POST", body: body)
        return PKPassBuilder.assemble(prepared, signature: signature)
    }

    static func health() async -> Bool {
        guard let url = URL(string: SignerSettings.baseURL)?.appending(path: "health") else { return false }
        guard let (_, resp) = try? await URLSession.shared.data(from: url) else { return false }
        return (resp as? HTTPURLResponse)?.statusCode == 200
    }
}
