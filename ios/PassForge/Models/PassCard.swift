import Foundation
import SwiftData
import SwiftUI

// MARK: - Enums

enum PassStyle: String, Codable, CaseIterable, Identifiable {
    case generic, storeCard, eventTicket, boardingPass, coupon
    var id: String { rawValue }
    var title: String {
        switch self {
        case .generic: "Genérico"
        case .storeCard: "Tarjeta de tienda / lealtad"
        case .eventTicket: "Entrada a evento"
        case .boardingPass: "Pase de abordar"
        case .coupon: "Cupón"
        }
    }
    var symbol: String {
        switch self {
        case .generic: "rectangle.on.rectangle"
        case .storeCard: "creditcard"
        case .eventTicket: "ticket"
        case .boardingPass: "airplane"
        case .coupon: "tag"
        }
    }
    /// Imágenes que Apple permite para cada estilo.
    var allowedImages: [PassImageSlot] {
        switch self {
        case .generic: [.logo, .icon, .thumbnail]
        case .storeCard, .coupon: [.logo, .icon, .strip]
        case .eventTicket: [.logo, .icon, .strip, .thumbnail, .background]
        case .boardingPass: [.logo, .icon, .footer]
        }
    }
}

enum PassCategory: String, Codable, CaseIterable, Identifiable {
    case identity, membership, health, travel, event, shopping, education, work, vehicle, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .identity: "Identificación"
        case .membership: "Membresías"
        case .health: "Salud y seguros"
        case .travel: "Viajes"
        case .event: "Eventos"
        case .shopping: "Compras y cupones"
        case .education: "Educación"
        case .work: "Trabajo"
        case .vehicle: "Vehículo"
        case .other: "Otros"
        }
    }
    var symbol: String {
        switch self {
        case .identity: "person.text.rectangle"
        case .membership: "star.circle"
        case .health: "cross.case"
        case .travel: "airplane.departure"
        case .event: "ticket"
        case .shopping: "bag"
        case .education: "graduationcap"
        case .work: "briefcase"
        case .vehicle: "car"
        case .other: "square.grid.2x2"
        }
    }
}

enum BarcodeFormat: String, Codable, CaseIterable, Identifiable {
    case none, qr, pdf417, aztec, code128
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: "Sin código"
        case .qr: "QR"
        case .pdf417: "PDF417"
        case .aztec: "Aztec"
        case .code128: "Code 128"
        }
    }
}

enum TransitType: String, Codable, CaseIterable, Identifiable {
    case air = "PKTransitTypeAir", train = "PKTransitTypeTrain", bus = "PKTransitTypeBus"
    case boat = "PKTransitTypeBoat", generic = "PKTransitTypeGeneric"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .air: "Avión"; case .train: "Tren"; case .bus: "Autobús"; case .boat: "Barco"; case .generic: "Otro"
        }
    }
    var symbol: String {
        switch self {
        case .air: "airplane"; case .train: "tram.fill"; case .bus: "bus.fill"; case .boat: "ferry.fill"; case .generic: "arrow.right"
        }
    }
}

enum FieldSection: String, Codable, CaseIterable, Identifiable {
    case headerFields, primaryFields, secondaryFields, auxiliaryFields, backFields
    var id: String { rawValue }
    var title: String {
        switch self {
        case .headerFields: "Encabezado (arriba a la derecha)"
        case .primaryFields: "Principal"
        case .secondaryFields: "Secundario"
        case .auxiliaryFields: "Auxiliar"
        case .backFields: "Reverso (detalles)"
        }
    }
    /// Máximo de campos que Wallet muestra por sección.
    var limit: Int {
        switch self {
        case .headerFields: 3
        case .primaryFields: 2
        case .secondaryFields, .auxiliaryFields: 4
        case .backFields: 20
        }
    }
}

enum PassImageSlot: String, CaseIterable, Identifiable {
    case icon, logo, strip, thumbnail, background, footer
    var id: String { rawValue }
    var title: String {
        switch self {
        case .icon: "Icono (notificaciones)"
        case .logo: "Logo"
        case .strip: "Banda (imagen ancha)"
        case .thumbnail: "Foto / miniatura"
        case .background: "Fondo"
        case .footer: "Pie"
        }
    }
    /// Tamaño en puntos (@1x) recomendado por Apple.
    var pointSize: CGSize {
        switch self {
        case .icon: CGSize(width: 38, height: 38)   // Apple Pass Builder: icon 38 × 38 pt
        case .logo: CGSize(width: 160, height: 50)
        case .strip: CGSize(width: 375, height: 123)
        case .thumbnail: CGSize(width: 90, height: 90)
        case .background: CGSize(width: 180, height: 220)
        case .footer: CGSize(width: 286, height: 15)
        }
    }
    /// strip/background/footer se recortan para llenar; logo/thumbnail/icon se ajustan.
    var fills: Bool { [.strip, .background, .footer].contains(self) }
}

// MARK: - Field

struct PassField: Codable, Identifiable, Hashable {
    var id = UUID()
    var section: FieldSection
    var label: String
    var value: String
    var alignment: String = "natural"
}

// MARK: - Model

@Model
final class PassCard {
    var id: UUID = UUID()
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var serialNumber: String = UUID().uuidString

    var styleRaw: String = PassStyle.generic.rawValue
    var categoryRaw: String = PassCategory.other.rawValue
    var transitRaw: String = TransitType.air.rawValue

    var title: String = ""              // nombre interno en la biblioteca
    var organizationName: String = ""
    var passDescription: String = ""
    var logoText: String = ""

    var backgroundHex: String = "#1C1C1E"
    var foregroundHex: String = "#FFFFFF"
    var labelHex: String = "#AEAEB2"
    var gradientEndHex: String = ""     // sólo para la vista previa / fondo generado

    var fieldsData: Data = Data()

    var barcodeRaw: String = BarcodeFormat.qr.rawValue
    var barcodeMessage: String = ""
    var barcodeAltText: String = ""

    var relevantDate: Date?
    var expirationDate: Date?
    var latitude: Double?
    var longitude: Double?
    var locationName: String = ""
    var locationText: String = ""

    var sharingProhibited: Bool = false
    var isFavorite: Bool = false
    var isPrivate: Bool = false         // requiere Face ID para verse
    var notes: String = ""
    var addedToWalletAt: Date?

    @Attribute(.externalStorage) var iconImage: Data?
    @Attribute(.externalStorage) var logoImage: Data?
    @Attribute(.externalStorage) var stripImage: Data?
    @Attribute(.externalStorage) var thumbnailImage: Data?
    @Attribute(.externalStorage) var backgroundImage: Data?
    @Attribute(.externalStorage) var footerImage: Data?
    @Attribute(.externalStorage) var lastPkpass: Data?

    // Documento fotografiado (póster). Todo se guarda sólo en este iPhone.
    var documentKindRaw: String = ""            // vacío = pase normal (con campos)
    var documentQuadData: Data = Data()         // esquinas elegidas sobre la foto original
    var documentRotation: Int = 0               // cuartos de vuelta aplicados tras enderezar
    @Attribute(.externalStorage) var documentSource: Data?    // foto original (para reajustar esquinas)
    @Attribute(.externalStorage) var documentImage: Data?     // documento recortado y enderezado
    @Attribute(.externalStorage) var posterPreview: Data?     // póster tal como irá a Wallet (vista previa)

    init() {}

    // MARK: Computed

    var style: PassStyle {
        get { PassStyle(rawValue: styleRaw) ?? .generic }
        set { styleRaw = newValue.rawValue }
    }
    var category: PassCategory {
        get { PassCategory(rawValue: categoryRaw) ?? .other }
        set { categoryRaw = newValue.rawValue }
    }
    var transit: TransitType {
        get { TransitType(rawValue: transitRaw) ?? .air }
        set { transitRaw = newValue.rawValue }
    }
    var barcodeFormat: BarcodeFormat {
        get { BarcodeFormat(rawValue: barcodeRaw) ?? .none }
        set { barcodeRaw = newValue.rawValue }
    }
    var fields: [PassField] {
        get { (try? JSONDecoder().decode([PassField].self, from: fieldsData)) ?? [] }
        set { fieldsData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }
    func fields(in section: FieldSection) -> [PassField] { fields.filter { $0.section == section } }

    var isDocument: Bool { !documentKindRaw.isEmpty }
    var documentKind: DocumentKind? {
        get { DocumentKind(rawValue: documentKindRaw) }
        set { documentKindRaw = newValue?.rawValue ?? "" }
    }
    var documentQuad: Quad? {
        get { try? JSONDecoder().decode(Quad.self, from: documentQuadData) }
        set { documentQuadData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }

    var displayTitle: String {
        if !title.isEmpty { return title }
        if !organizationName.isEmpty { return organizationName }
        return "Pase sin nombre"
    }

    func image(_ slot: PassImageSlot) -> Data? {
        switch slot {
        case .icon: iconImage
        case .logo: logoImage
        case .strip: stripImage
        case .thumbnail: thumbnailImage
        case .background: backgroundImage
        case .footer: footerImage
        }
    }
    func setImage(_ data: Data?, for slot: PassImageSlot) {
        switch slot {
        case .icon: iconImage = data
        case .logo: logoImage = data
        case .strip: stripImage = data
        case .thumbnail: thumbnailImage = data
        case .background: backgroundImage = data
        case .footer: footerImage = data
        }
    }

    var searchableText: String {
        ([title, organizationName, passDescription, logoText, notes, category.title]
         + fields.flatMap { [$0.label, $0.value] }).joined(separator: " ")
    }

    /// Copia profunda (para "Duplicar").
    func duplicate() -> PassCard {
        let c = PassCard()
        c.styleRaw = styleRaw; c.categoryRaw = categoryRaw; c.transitRaw = transitRaw
        c.title = title.isEmpty ? "" : "\(title) (copia)"
        c.organizationName = organizationName; c.passDescription = passDescription; c.logoText = logoText
        c.backgroundHex = backgroundHex; c.foregroundHex = foregroundHex; c.labelHex = labelHex; c.gradientEndHex = gradientEndHex
        c.fieldsData = fieldsData
        c.barcodeRaw = barcodeRaw; c.barcodeMessage = barcodeMessage; c.barcodeAltText = barcodeAltText
        c.relevantDate = relevantDate; c.expirationDate = expirationDate
        c.latitude = latitude; c.longitude = longitude; c.locationName = locationName; c.locationText = locationText
        c.sharingProhibited = sharingProhibited; c.isPrivate = isPrivate; c.notes = notes
        for slot in PassImageSlot.allCases { c.setImage(image(slot), for: slot) }
        c.documentKindRaw = documentKindRaw; c.documentQuadData = documentQuadData; c.documentRotation = documentRotation
        c.documentSource = documentSource; c.documentImage = documentImage; c.posterPreview = posterPreview
        return c
    }
}
