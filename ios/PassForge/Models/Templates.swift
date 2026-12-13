import Foundation

/// Plantillas listas para usar. Cada una define estilo, colores y campos sugeridos.
struct PassTemplate: Identifiable {
    let id: String
    let name: String
    let symbol: String
    let category: PassCategory
    let style: PassStyle
    let background: String
    let gradientEnd: String
    let foreground: String
    let label: String
    let barcode: BarcodeFormat
    let fields: [(FieldSection, String, String)]
    var transit: TransitType = .air
    /// Plantillas de documentos: se crean con una foto (sin formularios) y van a Wallet como póster.
    var documentKind: DocumentKind? = nil

    func makeCard() -> PassCard {
        let c = PassCard()
        c.style = style
        c.category = category
        c.transit = transit
        c.title = name
        c.passDescription = name
        c.backgroundHex = background
        c.gradientEndHex = gradientEnd
        c.foregroundHex = foreground
        c.labelHex = label
        c.barcodeFormat = barcode
        if let documentKind {
            c.documentKind = documentKind
            c.sharingProhibited = true
            c.barcodeFormat = .none
            c.gradientEndHex = ""
            c.fields = []
        } else {
            c.fields = fields.map { PassField(section: $0.0, label: $0.1, value: $0.2) }
        }
        return c
    }

    static let all: [PassTemplate] = [
        // Identificación
        .init(id: "id-personal", name: "Identificación personal", symbol: "person.text.rectangle", category: .identity, style: .generic,
              background: "#0B3D91", gradientEnd: "#1565C0", foreground: "#FFFFFF", label: "#BBDEFB", barcode: .pdf417,
              fields: [(.headerFields, "No.", ""), (.primaryFields, "Nombre", ""), (.secondaryFields, "Fecha de nacimiento", ""),
                       (.secondaryFields, "Nacionalidad", ""), (.auxiliaryFields, "Expedición", ""), (.auxiliaryFields, "Vigencia", ""),
                       (.backFields, "Domicilio", ""), (.backFields, "Aviso", "Copia de referencia. No sustituye al documento oficial.")], documentKind: .idCard),
        .init(id: "license", name: "Licencia de conducir", symbol: "car.fill", category: .vehicle, style: .generic,
              background: "#1B5E20", gradientEnd: "#2E7D32", foreground: "#FFFFFF", label: "#C8E6C9", barcode: .pdf417,
              fields: [(.headerFields, "Tipo", "B"), (.primaryFields, "Titular", ""), (.secondaryFields, "No. licencia", ""),
                       (.secondaryFields, "Vigencia", ""), (.auxiliaryFields, "Restricciones", "Ninguna"),
                       (.backFields, "Aviso", "Copia de referencia. No sustituye al documento oficial.")], documentKind: .idCard),
        .init(id: "passport", name: "Pasaporte (referencia)", symbol: "book.closed.fill", category: .identity, style: .generic,
              background: "#4A148C", gradientEnd: "#6A1B9A", foreground: "#FFFFFF", label: "#E1BEE7", barcode: .none,
              fields: [(.headerFields, "País", ""), (.primaryFields, "Nombre", ""), (.secondaryFields, "No. pasaporte", ""),
                       (.secondaryFields, "Vigencia", ""), (.auxiliaryFields, "Nacimiento", ""),
                       (.backFields, "Aviso", "Copia de referencia. No sustituye al documento oficial.")], documentKind: .passport),
        .init(id: "employee", name: "Credencial de empleado", symbol: "briefcase.fill", category: .work, style: .generic,
              background: "#263238", gradientEnd: "#37474F", foreground: "#FFFFFF", label: "#90A4AE", barcode: .qr,
              fields: [(.headerFields, "ID", ""), (.primaryFields, "Nombre", ""), (.secondaryFields, "Puesto", ""),
                       (.secondaryFields, "Departamento", ""), (.backFields, "En caso de extravío", "")], documentKind: .idCard),
        .init(id: "student", name: "Credencial de estudiante", symbol: "graduationcap.fill", category: .education, style: .generic,
              background: "#BF360C", gradientEnd: "#E64A19", foreground: "#FFFFFF", label: "#FFCCBC", barcode: .code128,
              fields: [(.headerFields, "Ciclo", ""), (.primaryFields, "Alumno", ""), (.secondaryFields, "Matrícula", ""),
                       (.secondaryFields, "Carrera", "")], documentKind: .idCard),
        .init(id: "business", name: "Tarjeta de presentación", symbol: "person.crop.square", category: .work, style: .generic,
              background: "#FFFFFF", gradientEnd: "#F2F2F7", foreground: "#000000", label: "#8E8E93", barcode: .qr,
              fields: [(.primaryFields, "Nombre", ""), (.secondaryFields, "Cargo", ""), (.auxiliaryFields, "Teléfono", ""),
                       (.auxiliaryFields, "Correo", ""), (.backFields, "Web", "")]),
        // Salud
        .init(id: "insurance", name: "Seguro médico", symbol: "cross.case.fill", category: .health, style: .generic,
              background: "#006064", gradientEnd: "#00838F", foreground: "#FFFFFF", label: "#B2EBF2", barcode: .code128,
              fields: [(.headerFields, "Plan", ""), (.primaryFields, "Asegurado", ""), (.secondaryFields, "No. póliza", ""),
                       (.secondaryFields, "Vigencia", ""), (.backFields, "Teléfono de emergencias", ""), (.backFields, "Red hospitalaria", "")], documentKind: .idCard),
        .init(id: "medical", name: "Ficha médica de emergencia", symbol: "heart.text.square.fill", category: .health, style: .generic,
              background: "#B71C1C", gradientEnd: "#D32F2F", foreground: "#FFFFFF", label: "#FFCDD2", barcode: .qr,
              fields: [(.primaryFields, "Nombre", ""), (.secondaryFields, "Tipo de sangre", ""), (.secondaryFields, "Alergias", ""),
                       (.backFields, "Medicamentos", ""), (.backFields, "Contacto de emergencia", "")]),
        .init(id: "vaccine", name: "Certificado de vacunación", symbol: "syringe.fill", category: .health, style: .generic,
              background: "#0D47A1", gradientEnd: "#1976D2", foreground: "#FFFFFF", label: "#BBDEFB", barcode: .qr,
              fields: [(.primaryFields, "Nombre", ""), (.secondaryFields, "Vacuna", ""), (.secondaryFields, "Dosis", ""),
                       (.auxiliaryFields, "Fecha", "")], documentKind: .natural),
        // Membresías
        .init(id: "gym", name: "Gimnasio", symbol: "figure.strengthtraining.traditional", category: .membership, style: .storeCard,
              background: "#111111", gradientEnd: "#2B2B2B", foreground: "#FFFFFF", label: "#FFD60A", barcode: .qr,
              fields: [(.primaryFields, "Socio", ""), (.secondaryFields, "Membresía", ""), (.secondaryFields, "Vence", "")]),
        .init(id: "loyalty", name: "Tarjeta de puntos", symbol: "star.circle.fill", category: .shopping, style: .storeCard,
              background: "#E65100", gradientEnd: "#FB8C00", foreground: "#FFFFFF", label: "#FFE0B2", barcode: .code128,
              fields: [(.headerFields, "Puntos", "0"), (.primaryFields, "Saldo", ""), (.secondaryFields, "Miembro", "")]),
        .init(id: "library", name: "Biblioteca", symbol: "books.vertical.fill", category: .membership, style: .storeCard,
              background: "#3E2723", gradientEnd: "#5D4037", foreground: "#FFFFFF", label: "#D7CCC8", barcode: .code128,
              fields: [(.primaryFields, "Usuario", ""), (.secondaryFields, "No. lector", "")]),
        .init(id: "club", name: "Club / asociación", symbol: "person.3.fill", category: .membership, style: .generic,
              background: "#1A237E", gradientEnd: "#283593", foreground: "#FFFFFF", label: "#C5CAE9", barcode: .qr,
              fields: [(.primaryFields, "Miembro", ""), (.secondaryFields, "Categoría", ""), (.secondaryFields, "Desde", "")]),
        .init(id: "giftcard", name: "Tarjeta de regalo", symbol: "gift.fill", category: .shopping, style: .storeCard,
              background: "#880E4F", gradientEnd: "#C2185B", foreground: "#FFFFFF", label: "#F8BBD0", barcode: .code128,
              fields: [(.primaryFields, "Saldo", ""), (.secondaryFields, "No. tarjeta", ""), (.backFields, "PIN", "")]),
        .init(id: "coupon", name: "Cupón de descuento", symbol: "tag.fill", category: .shopping, style: .coupon,
              background: "#F50057", gradientEnd: "#FF4081", foreground: "#FFFFFF", label: "#FFE4EC", barcode: .qr,
              fields: [(.primaryFields, "Descuento", "20%"), (.secondaryFields, "Válido hasta", ""), (.backFields, "Condiciones", "")]),
        // Viajes y eventos
        .init(id: "flight", name: "Pase de abordar", symbol: "airplane", category: .travel, style: .boardingPass,
              background: "#0A84FF", gradientEnd: "#5E5CE6", foreground: "#FFFFFF", label: "#D6E8FF", barcode: .pdf417,
              fields: [(.headerFields, "Vuelo", ""), (.primaryFields, "MEX", "Ciudad de México"), (.primaryFields, "MAD", "Madrid"),
                       (.auxiliaryFields, "Pasajero", ""), (.auxiliaryFields, "Asiento", ""), (.auxiliaryFields, "Puerta", ""),
                       (.auxiliaryFields, "Embarque", "")], transit: .air),
        .init(id: "train", name: "Boleto de tren / autobús", symbol: "tram.fill", category: .travel, style: .boardingPass,
              background: "#2E7D32", gradientEnd: "#43A047", foreground: "#FFFFFF", label: "#C8E6C9", barcode: .aztec,
              fields: [(.primaryFields, "Origen", ""), (.primaryFields, "Destino", ""), (.auxiliaryFields, "Vagón", ""),
                       (.auxiliaryFields, "Asiento", ""), (.auxiliaryFields, "Salida", "")], transit: .train),
        .init(id: "hotel", name: "Reservación de hotel", symbol: "bed.double.fill", category: .travel, style: .generic,
              background: "#37474F", gradientEnd: "#546E7A", foreground: "#FFFFFF", label: "#CFD8DC", barcode: .qr,
              fields: [(.primaryFields, "Hotel", ""), (.secondaryFields, "Check-in", ""), (.secondaryFields, "Check-out", ""),
                       (.auxiliaryFields, "Confirmación", ""), (.backFields, "Dirección", "")]),
        .init(id: "concert", name: "Concierto / evento", symbol: "music.mic", category: .event, style: .eventTicket,
              background: "#000000", gradientEnd: "#311B92", foreground: "#FFFFFF", label: "#B388FF", barcode: .qr,
              fields: [(.headerFields, "Fecha", ""), (.primaryFields, "Evento", ""), (.secondaryFields, "Lugar", ""),
                       (.auxiliaryFields, "Sección", ""), (.auxiliaryFields, "Fila", ""), (.auxiliaryFields, "Asiento", "")]),
        .init(id: "cinema", name: "Cine", symbol: "film.fill", category: .event, style: .eventTicket,
              background: "#1A1A1A", gradientEnd: "#B71C1C", foreground: "#FFFFFF", label: "#FFCDD2", barcode: .qr,
              fields: [(.primaryFields, "Película", ""), (.secondaryFields, "Sala", ""), (.secondaryFields, "Hora", ""),
                       (.auxiliaryFields, "Asientos", "")]),
        .init(id: "parking", name: "Estacionamiento / acceso", symbol: "parkingsign.circle.fill", category: .vehicle, style: .generic,
              background: "#01579B", gradientEnd: "#0277BD", foreground: "#FFFFFF", label: "#B3E5FC", barcode: .qr,
              fields: [(.primaryFields, "Placa", ""), (.secondaryFields, "Lugar", ""), (.secondaryFields, "Vigencia", "")]),
        .init(id: "wifi", name: "Wi-Fi", symbol: "wifi", category: .other, style: .generic,
              background: "#212121", gradientEnd: "#424242", foreground: "#FFFFFF", label: "#9E9E9E", barcode: .qr,
              fields: [(.primaryFields, "Red", ""), (.secondaryFields, "Contraseña", "")]),
        .init(id: "blank", name: "En blanco", symbol: "plus.rectangle.on.rectangle", category: .other, style: .generic,
              background: "#1C1C1E", gradientEnd: "", foreground: "#FFFFFF", label: "#AEAEB2", barcode: .none,
              fields: [(.primaryFields, "Título", "")]),
    ]
}
