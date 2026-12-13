import SwiftUI
import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins

// MARK: - Colores hex

extension Color {
    init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        var n: UInt64 = 0
        Scanner(string: s).scanHexInt64(&n)
        self.init(red: Double((n >> 16) & 0xFF) / 255, green: Double((n >> 8) & 0xFF) / 255, blue: Double(n & 0xFF) / 255)
    }

    var hexString: String {
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        func c(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", c(r), c(g), c(b))
    }

    /// Luminancia relativa, para elegir texto claro u oscuro automáticamente.
    var luminance: Double {
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }
}

// MARK: - Códigos de barras (vista previa local)

enum BarcodeRenderer {
    private static let context = CIContext()

    static func image(message: String, format: BarcodeFormat) -> UIImage? {
        guard !message.isEmpty, let data = message.data(using: .isoLatin1) ?? message.data(using: .utf8) else { return nil }
        let output: CIImage?
        switch format {
        case .none: return nil
        case .qr:
            let f = CIFilter.qrCodeGenerator(); f.message = data; f.correctionLevel = "M"; output = f.outputImage
        case .pdf417:
            let f = CIFilter.pdf417BarcodeGenerator(); f.message = data; output = f.outputImage
        case .aztec:
            let f = CIFilter.aztecCodeGenerator(); f.message = data; output = f.outputImage
        case .code128:
            let f = CIFilter.code128BarcodeGenerator(); f.message = data; f.quietSpace = 4; output = f.outputImage
        }
        guard let ci = output?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let cg = context.createCGImage(ci, from: ci.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

// MARK: - Preparación de imágenes para el .pkpass

enum PassImageProcessor {
    /// Redimensiona a @1x/@2x/@3x como PNG con los nombres que espera Wallet.
    static func renditions(for data: Data, slot: PassImageSlot) -> [String: Data] {
        guard let src = UIImage(data: data) else { return [:] }
        var out: [String: Data] = [:]
        for scale in [1, 2, 3] {
            let size = slot.pointSize
            let name = scale == 1 ? "\(slot.rawValue).png" : "\(slot.rawValue)@\(scale)x.png"
            if let png = render(src, into: size, scale: CGFloat(scale), fill: slot.fills) { out[name] = png }
        }
        return out
    }

    private static func render(_ image: UIImage, into box: CGSize, scale: CGFloat, fill: Bool) -> Data? {
        let iw = image.size.width, ih = image.size.height
        guard iw > 0, ih > 0 else { return nil }
        let ratio = fill ? max(box.width / iw, box.height / ih) : min(box.width / iw, box.height / ih)
        let drawn = CGSize(width: iw * ratio, height: ih * ratio)
        // En modo "ajustar" el lienzo toma el tamaño de la imagen (logos sin márgenes vacíos).
        let canvas = fill ? box : drawn
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: canvas, format: format)
        return renderer.pngData { _ in
            image.draw(in: CGRect(x: (canvas.width - drawn.width) / 2, y: (canvas.height - drawn.height) / 2,
                                  width: drawn.width, height: drawn.height))
        }
    }

    /// Icono automático (obligatorio en Wallet) a partir del color y un símbolo.
    static func defaultIcon(background: String, foreground: String, symbol: String) -> Data? {
        let size = CGSize(width: 114, height: 114)   // 38 pt @3x
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).pngData { ctx in
            UIColor(Color(hex: background)).setFill()
            UIBezierPath(rect: CGRect(origin: .zero, size: size)).fill()   // Wallet redondea el icono
            let cfg = UIImage.SymbolConfiguration(pointSize: 56, weight: .semibold)
            if let sym = UIImage(systemName: symbol, withConfiguration: cfg)?
                .withTintColor(UIColor(Color(hex: foreground)), renderingMode: .alwaysOriginal) {
                let r = CGRect(x: (size.width - sym.size.width) / 2, y: (size.height - sym.size.height) / 2,
                               width: sym.size.width, height: sym.size.height)
                sym.draw(in: r)
            }
            _ = ctx
        }
    }

    /// Fondo con degradado generado (usado como "background" o "strip" si el usuario lo activa).
    static func gradient(from a: String, to b: String, size: CGSize) -> Data? {
        let format = UIGraphicsImageRendererFormat(); format.scale = 3
        return UIGraphicsImageRenderer(size: size, format: format).pngData { ctx in
            let colors = [UIColor(Color(hex: a)).cgColor, UIColor(Color(hex: b)).cgColor] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                ctx.cgContext.drawLinearGradient(g, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
            }
        }
    }
}
