// Geometría del póster (Poster Generic, iOS 27) para documentos fotografiados.
// Portable (sólo Foundation): se prueba también en Linux.
import Foundation

/// Tipo físico del documento: define su proporción real.
enum DocumentKind: String, Codable, CaseIterable {
    /// ISO/IEC 7810 ID-1 (INE, licencias, credenciales, tarjetas de seguro): 85.6 × 54 mm.
    case idCard
    /// ISO/IEC 7810 ID-3 (página de datos del pasaporte): 125 × 88 mm.
    case passport
    /// Cualquier otro documento: se respeta la proporción de la foto recortada.
    case natural

    /// Proporción ancho/alto en horizontal.
    var landscapeAspect: Double? {
        switch self {
        case .idCard: 85.6 / 54.0
        case .passport: 125.0 / 88.0
        case .natural: nil
        }
    }

    /// Radio de las esquinas redondeadas del documento, como fracción de su lado largo.
    /// ID-1 tiene esquinas de 3.18 mm.
    var cornerRadiusFraction: Double {
        switch self {
        case .idCard: 3.18 / 85.6
        case .passport: 3.18 / 125.0
        case .natural: 0.0
        }
    }

    var title: String {
        switch self {
        case .idCard: "Tamaño tarjeta (85.6 × 54 mm)"
        case .passport: "Pasaporte (125 × 88 mm)"
        case .natural: "Proporción de la foto"
        }
    }
}

struct LayoutRect: Equatable {
    var x: Double, y: Double, width: Double, height: Double   // origen arriba-izquierda
}

enum PosterLayout {
    /// artwork.png: 358 × 448 pt (Apple HIG «Poster pass backgrounds» y Apple Pass Builder:
    /// `@PassImageDescriptor("artwork", size: .required(width: 358, height: 448))`).
    static let width = 358.0
    static let height = 448.0
    /// Zona superior reservada para la cabecera del pase (logo/encabezado).
    static let headerReserve = 64.0
    /// Zona inferior: Apple indica que «una franja de material cubre el borde inferior de la imagen».
    static let footerReserve = 96.0
    /// Tolerancia para reconocer la proporción real tras el recorte (perspectiva imperfecta).
    static let snapTolerance = 0.18

    static var safeHeight: Double { height - headerReserve - footerReserve }

    /// Proporción final: si la foto recortada se parece a la proporción oficial del documento,
    /// se usa la oficial (corrige pequeñas deformaciones del recorte); si no, la de la foto.
    static func aspect(for kind: DocumentKind, detected: Double) -> Double {
        guard detected > 0, let landscape = kind.landscapeAspect else { return detected }
        let target = detected >= 1 ? landscape : 1 / landscape
        return abs(detected - target) / target <= snapTolerance ? target : detected
    }

    /// Rectángulo del documento dentro del póster (en puntos): lo más grande posible
    /// —a todo el ancho si cabe— sin salir de la zona segura, centrado y sin recortes.
    static func documentRect(aspect: Double) -> LayoutRect {
        var w = width
        var h = w / aspect
        if h > safeHeight {
            h = safeHeight
            w = h * aspect
        }
        return LayoutRect(x: (width - w) / 2, y: headerReserve + (safeHeight - h) / 2, width: w, height: h)
    }
}
