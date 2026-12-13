// Detección, recorte y enderezado de documentos fotografiados. Todo ocurre en el dispositivo
// (Vision + Core Image); ninguna imagen se envía a internet. Sin UIKit: compila también en macOS.
import Foundation
import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import UniformTypeIdentifiers
import Vision

/// Cuatro esquinas normalizadas (0…1) con origen arriba-izquierda.
struct Quad: Codable, Equatable {
    var topLeft: CGPoint
    var topRight: CGPoint
    var bottomRight: CGPoint
    var bottomLeft: CGPoint

    static let full = Quad(topLeft: .init(x: 0, y: 0), topRight: .init(x: 1, y: 0),
                           bottomRight: .init(x: 1, y: 1), bottomLeft: .init(x: 0, y: 1))
    static let inset = Quad(topLeft: .init(x: 0.08, y: 0.12), topRight: .init(x: 0.92, y: 0.12),
                            bottomRight: .init(x: 0.92, y: 0.88), bottomLeft: .init(x: 0.08, y: 0.88))

    var points: [CGPoint] {
        get { [topLeft, topRight, bottomRight, bottomLeft] }
        set { topLeft = newValue[0]; topRight = newValue[1]; bottomRight = newValue[2]; bottomLeft = newValue[3] }
    }

    /// Desde una observación de Vision (origen abajo-izquierda).
    init(_ o: VNRectangleObservation) {
        func f(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: 1 - p.y) }
        self.init(topLeft: f(o.topLeft), topRight: f(o.topRight), bottomRight: f(o.bottomRight), bottomLeft: f(o.bottomLeft))
    }

    init(topLeft: CGPoint, topRight: CGPoint, bottomRight: CGPoint, bottomLeft: CGPoint) {
        self.topLeft = topLeft; self.topRight = topRight; self.bottomRight = bottomRight; self.bottomLeft = bottomLeft
    }

    /// Proporción ancho/alto real del documento (corrige el achatamiento de una foto en ángulo).
    func aspect(imageWidth w: Double, imageHeight h: Double) -> Double {
        func p(_ c: CGPoint) -> PerspectiveAspect.Point { .init(x: Double(c.x) * w, y: Double(c.y) * h) }
        return PerspectiveAspect.estimate(topLeft: p(topLeft), topRight: p(topRight), bottomRight: p(bottomRight),
                                          bottomLeft: p(bottomLeft), imageWidth: w, imageHeight: h)
    }
}

enum DocumentProcessor {
    private static let context = CIContext(options: [.useSoftwareRenderer: false])

    /// Decodifica la foto aplicando su orientación EXIF y limitando su tamaño.
    static func loadOriented(_ data: Data, maxDimension: Int = 4096) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxDimension,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }

    /// Busca el documento en la foto. Devuelve nil si no lo encuentra.
    static func detect(in image: CGImage) -> Quad? {
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        let segmentation = VNDetectDocumentSegmentationRequest()
        if (try? handler.perform([segmentation])) != nil,
           let o = segmentation.results?.first, o.confidence > 0.5, Quad(o).isReasonable {
            return Quad(o)
        }
        let rectangles = VNDetectRectanglesRequest()
        rectangles.maximumObservations = 1
        rectangles.minimumSize = 0.2
        rectangles.minimumAspectRatio = 0.3
        rectangles.quadratureTolerance = 30
        rectangles.minimumConfidence = 0.6
        if (try? handler.perform([rectangles])) != nil, let o = rectangles.results?.first, Quad(o).isReasonable {
            return Quad(o)
        }
        return nil
    }

    /// Endereza la zona delimitada por `quad` (corrección de perspectiva) y la gira `rotation` cuartos de vuelta.
    static func correct(_ image: CGImage, quad: Quad, rotation: Int = 0) -> CGImage? {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        func ci(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * w, y: (1 - p.y) * h) }
        let input = CIImage(cgImage: image)
        var output: CIImage
        if quad == .full {
            output = input
        } else {
            let f = CIFilter.perspectiveCorrection()
            f.inputImage = input
            f.topLeft = ci(quad.topLeft)
            f.topRight = ci(quad.topRight)
            f.bottomRight = ci(quad.bottomRight)
            f.bottomLeft = ci(quad.bottomLeft)
            guard let o = f.outputImage else { return nil }
            output = resized(o, toAspect: quad.aspect(imageWidth: Double(w), imageHeight: Double(h)))
        }
        let turns = ((rotation % 4) + 4) % 4
        if turns != 0 {
            // .right = 90° en sentido horario.
            let orientations: [CGImagePropertyOrientation] = [.up, .right, .down, .left]
            output = output.oriented(orientations[turns])
        }
        output = output.transformed(by: CGAffineTransform(translationX: -output.extent.origin.x, y: -output.extent.origin.y))
        return context.createCGImage(output, from: output.extent.integral, format: .RGBA8,
                                     colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
    }

    /// Lado mayor máximo del documento enderezado.
    static let maxDocumentDimension: CGFloat = 4096

    /// Estira un solo eje (sin perder resolución) para dar a la imagen la proporción indicada.
    private static func resized(_ image: CIImage, toAspect target: Double) -> CIImage {
        let e = image.extent
        guard e.width > 1, e.height > 1, target.isFinite, target > 0 else { return image }
        let current = Double(e.width / e.height)
        var sx: CGFloat = target > current ? CGFloat(target / current) : 1
        var sy: CGFloat = target > current ? 1 : CGFloat(current / target)
        let longest = max(e.width * sx, e.height * sy)
        if longest > maxDocumentDimension { sx *= maxDocumentDimension / longest; sy *= maxDocumentDimension / longest }
        if abs(sx - 1) < 0.002, abs(sy - 1) < 0.002 { return image }
        let size = CGSize(width: (e.width * sx).rounded(), height: (e.height * sy).rounded())
        return image
            .transformed(by: CGAffineTransform(translationX: -e.origin.x, y: -e.origin.y))
            .clampedToExtent()
            .transformed(by: CGAffineTransform(scaleX: sx, y: sy))
            .cropped(to: CGRect(origin: .zero, size: size))
    }

    static func encode(_ image: CGImage, type: UTType, quality: Double = 0.92) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    /// Flujo completo para una foto de la galería: orientar, detectar, enderezar.
    static func process(photo data: Data) -> (source: CGImage, quad: Quad, document: CGImage, detected: Bool)? {
        guard let source = loadOriented(data) else { return nil }
        let found = detect(in: source)
        let quad = found ?? .inset
        guard let doc = correct(source, quad: quad) else { return nil }
        return (source, quad, doc, found != nil)
    }
}

private extension Quad {
    /// Descarta detecciones diminutas o degeneradas.
    var isReasonable: Bool {
        let xs = points.map(\.x), ys = points.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return false }
        return (maxX - minX) > 0.15 && (maxY - minY) > 0.1
    }
}

// MARK: - Póster para Apple Wallet

/// Compone artwork.png (358 × 448 pt) con el documento centrado sobre un color liso.
enum PosterComposer {
    struct RGB { let r: CGFloat, g: CGFloat, b: CGFloat }

    static func rgb(hex: String) -> RGB {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        let n = Int(s, radix: 16) ?? 0x1C1C1E
        return RGB(r: CGFloat((n >> 16) & 255) / 255, g: CGFloat((n >> 8) & 255) / 255, b: CGFloat(n & 255) / 255)
    }

    /// Dibuja el póster a la escala indicada (1, 2 o 3).
    static func render(document: CGImage, kind: DocumentKind, backgroundHex: String, scale: Int) -> CGImage? {
        let s = CGFloat(scale)
        let W = Int((PosterLayout.width * Double(s)).rounded()), H = Int((PosterLayout.height * Double(s)).rounded())
        guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let c = rgb(hex: backgroundHex)
        ctx.setFillColor(red: c.r, green: c.g, blue: c.b, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))

        let aspect = PosterLayout.aspect(for: kind, detected: Double(document.width) / Double(document.height))
        let r = PosterLayout.documentRect(aspect: aspect)
        // Píxeles enteros para que los bordes queden nítidos; origen abajo-izquierda en Core Graphics.
        let rect = CGRect(x: (r.x * Double(s)).rounded(), y: (Double(H) - (r.y + r.height) * Double(s)).rounded(),
                          width: (r.width * Double(s)).rounded(), height: (r.height * Double(s)).rounded())
        let radius = max(rect.width, rect.height) * CGFloat(kind.cornerRadiusFraction)
        ctx.saveGState()
        if radius > 0 {
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
            ctx.clip()
        }
        ctx.interpolationQuality = .high
        ctx.draw(document, in: rect)
        ctx.restoreGState()
        return ctx.makeImage()
    }

    /// artwork.png, artwork@2x.png y artwork@3x.png (PNG, como exige Apple).
    static func artworkFiles(document: CGImage, kind: DocumentKind, backgroundHex: String) -> [String: Data] {
        var out: [String: Data] = [:]
        for scale in [1, 2, 3] {
            let name = scale == 1 ? "artwork.png" : "artwork@\(scale)x.png"
            if let img = render(document: document, kind: kind, backgroundHex: backgroundHex, scale: scale),
               let png = DocumentProcessor.encode(img, type: .png) {
                out[name] = png
            }
        }
        return out
    }
}
