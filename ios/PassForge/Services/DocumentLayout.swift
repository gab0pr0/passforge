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

/// Proporción real (ancho/alto) de un rectángulo fotografiado en ángulo.
///
/// El enderezado de Core Image deja la imagen con la proporción que *aparenta* en la foto, que
/// se achata cuando el documento está inclinado. Aquí se recupera la real con el método de
/// Zhang y He («Whiteboard scanning and image enhancement», 2007): cámara estenopeica con el punto
/// principal en el centro de la foto. La distancia focal se deduce de las propias esquinas
/// (los lados del documento son perpendiculares); si no se puede, se usa la del gran angular
/// del iPhone (≈ 26 mm equivalentes).
enum PerspectiveAspect {
    struct Point { var x: Double; var y: Double }

    /// 26 mm equivalentes / 43.27 mm (diagonal del formato de 35 mm).
    static let defaultFocalPerDiagonal = 0.6
    /// Inclinación mínima (tangente) en ambos ejes para deducir la focal de la propia foto.
    static let minimumTiltForFocal = 0.2

    /// Esquinas en píxeles de la foto (origen arriba-izquierda).
    static func estimate(topLeft: Point, topRight: Point, bottomRight: Point, bottomLeft: Point,
                         imageWidth: Double, imageHeight: Double) -> Double {
        let apparent = edgeAspect(topLeft, topRight, bottomRight, bottomLeft)
        let cx = imageWidth / 2, cy = imageHeight / 2
        let m1 = V(topLeft.x - cx, topLeft.y - cy, 1)
        let m2 = V(topRight.x - cx, topRight.y - cy, 1)
        let m3 = V(bottomLeft.x - cx, bottomLeft.y - cy, 1)
        let m4 = V(bottomRight.x - cx, bottomRight.y - cy, 1)
        let d2 = m2.cross(m4).dot(m3), d3 = m3.cross(m4).dot(m2)
        guard abs(d2) > 1e-9, abs(d3) > 1e-9 else { return apparent }
        let k2 = m1.cross(m4).dot(m3) / d2
        let k3 = m1.cross(m4).dot(m2) / d3
        guard k2 > 0, k3 > 0 else { return apparent }        // cuadrilátero no convexo
        // Direcciones de los lados (ancho y alto) en coordenadas de la cámara, a la misma escala.
        let n2 = m2.scaled(k2).minus(m1)
        let n3 = m3.scaled(k3).minus(m1)

        let diagonal = (imageWidth * imageWidth + imageHeight * imageHeight).squareRoot()
        var focal = defaultFocalPerDiagonal * diagonal
        // La focal sólo se puede deducir si el documento está inclinado en los dos ejes; si no,
        // el cálculo amplifica el error de las esquinas y se usa la del iPhone.
        func tilt(_ n: V) -> Double { abs(n.z) * focal / max((n.x * n.x + n.y * n.y).squareRoot(), 1e-9) }
        let zz = n2.z * n3.z
        if min(tilt(n2), tilt(n3)) > minimumTiltForFocal, abs(zz) > 1e-12 {
            let f2 = -(n2.x * n3.x + n2.y * n3.y) / zz
            if f2.isFinite, f2 > 0 {
                let f = f2.squareRoot()
                if f > 0.3 * diagonal, f < 3 * diagonal { focal = f }
            }
        }
        let width2 = (n2.x * n2.x + n2.y * n2.y) / (focal * focal) + n2.z * n2.z
        let height2 = (n3.x * n3.x + n3.y * n3.y) / (focal * focal) + n3.z * n3.z
        guard width2 > 0, height2 > 0 else { return apparent }
        let real = (width2 / height2).squareRoot()
        // Si el resultado es absurdo (esquinas mal puestas), se queda la proporción aparente.
        guard real.isFinite, real > 0, real / apparent < 2, apparent / real < 2 else { return apparent }
        return real
    }

    /// Proporción aparente: promedio de los lados opuestos.
    static func edgeAspect(_ tl: Point, _ tr: Point, _ br: Point, _ bl: Point) -> Double {
        func d(_ a: Point, _ b: Point) -> Double { ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot() }
        let w = (d(tl, tr) + d(bl, br)) / 2
        let h = (d(tl, bl) + d(tr, br)) / 2
        return h > 0 ? w / h : 1
    }

    private struct V {
        var x: Double, y: Double, z: Double
        init(_ x: Double, _ y: Double, _ z: Double) { self.x = x; self.y = y; self.z = z }
        func cross(_ b: V) -> V { V(y * b.z - z * b.y, z * b.x - x * b.z, x * b.y - y * b.x) }
        func dot(_ b: V) -> Double { x * b.x + y * b.y + z * b.z }
        func scaled(_ k: Double) -> V { V(x * k, y * k, z * k) }
        func minus(_ b: V) -> V { V(x - b.x, y - b.y, z - b.z) }
    }
}
