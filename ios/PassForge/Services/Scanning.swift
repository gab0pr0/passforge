import SwiftUI
import VisionKit
import Vision
import PassKit

// MARK: - Escáner en vivo (códigos y texto) con la cámara

struct LiveScannerView: UIViewControllerRepresentable {
    enum Mode { case barcode, text }
    struct Result { let text: String; let format: BarcodeFormat? }

    let mode: Mode
    let onResult: (Result) -> Void

    static var isAvailable: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let types: Set<DataScannerViewController.RecognizedDataType> = mode == .barcode
            ? [.barcode(symbologies: [.qr, .pdf417, .aztec, .code128, .code39, .ean13, .ean8, .upce, .dataMatrix, .itf14])]
            : [.text()]
        let vc = DataScannerViewController(recognizedDataTypes: types, qualityLevel: .accurate,
                                           recognizesMultipleItems: mode == .text, isHighFrameRateTrackingEnabled: false,
                                           isGuidanceEnabled: true, isHighlightingEnabled: true)
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: DataScannerViewController, context: Context) {
        if !vc.isScanning { try? vc.startScanning() }
    }
    func makeCoordinator() -> Coordinator { Coordinator(onResult: onResult) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onResult: (Result) -> Void
        private var done = false
        init(onResult: @escaping (Result) -> Void) { self.onResult = onResult }

        func dataScanner(_ s: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !done, case .barcode(let b) = items.first, let payload = b.payloadStringValue else { return }
            done = true
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            onResult(.init(text: payload, format: BarcodeFormat(symbology: b.observation.symbology)))
        }

        func dataScanner(_ s: DataScannerViewController, didTapOn item: RecognizedItem) {
            switch item {
            case .text(let t): onResult(.init(text: t.transcript, format: nil))
            case .barcode(let b): if let p = b.payloadStringValue { onResult(.init(text: p, format: BarcodeFormat(symbology: b.observation.symbology))) }
            @unknown default: break
            }
        }
    }
}

extension BarcodeFormat {
    init?(symbology: VNBarcodeSymbology) {
        switch symbology {
        case .qr, .microQR: self = .qr
        case .pdf417, .microPDF417: self = .pdf417
        case .aztec: self = .aztec
        case .code128: self = .code128
        default: self = .code128   // EAN/UPC/Code39… se re-codifican como Code128 en Wallet
        }
    }
}

// MARK: - Leer códigos y texto desde una foto o captura de pantalla

enum ImageAnalyzer {
    static func barcodes(in data: Data) async -> [(String, BarcodeFormat)] {
        guard let cg = UIImage(data: data)?.cgImage else { return [] }
        return await withCheckedContinuation { cont in
            let req = VNDetectBarcodesRequest { req, _ in
                let found = (req.results as? [VNBarcodeObservation] ?? []).compactMap { o -> (String, BarcodeFormat)? in
                    guard let p = o.payloadStringValue else { return nil }
                    return (p, BarcodeFormat(symbology: o.symbology) ?? .qr)
                }
                cont.resume(returning: found)
            }
            do { try VNImageRequestHandler(cgImage: cg).perform([req]) } catch { cont.resume(returning: []) }
        }
    }

    static func text(in data: Data) async -> [String] {
        guard let cg = UIImage(data: data)?.cgImage else { return [] }
        return await withCheckedContinuation { cont in
            let req = VNRecognizeTextRequest { req, _ in
                cont.resume(returning: (req.results as? [VNRecognizedTextObservation] ?? []).compactMap { $0.topCandidates(1).first?.string })
            }
            req.recognitionLevel = .accurate
            req.recognitionLanguages = ["es-ES", "es-MX", "en-US"]
            req.usesLanguageCorrection = true
            do { try VNImageRequestHandler(cgImage: cg).perform([req]) } catch { cont.resume(returning: []) }
        }
    }
}

// MARK: - Botón nativo "Agregar a Apple Wallet"

struct AddToWalletButton: UIViewRepresentable {
    let action: () -> Void
    func makeUIView(context: Context) -> PKAddPassButton {
        let b = PKAddPassButton(addPassButtonStyle: .black)
        b.addTarget(context.coordinator, action: #selector(Coordinator.tap), for: .touchUpInside)
        return b
    }
    func updateUIView(_ uiView: PKAddPassButton, context: Context) { context.coordinator.action = action }
    func makeCoordinator() -> Coordinator { Coordinator(action: action) }
    final class Coordinator: NSObject {
        var action: () -> Void
        init(action: @escaping () -> Void) { self.action = action }
        @objc func tap() { action() }
    }
}

/// Hoja nativa para añadir el pase a Wallet.
struct AddPassSheet: UIViewControllerRepresentable {
    let pass: PKPass
    let onFinish: (Bool) -> Void

    func makeUIViewController(context: Context) -> UIViewController {
        guard let vc = PKAddPassesViewController(pass: pass) else { return UIViewController() }
        vc.delegate = context.coordinator
        return vc
    }
    func updateUIViewController(_ vc: UIViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(pass: pass, onFinish: onFinish) }

    final class Coordinator: NSObject, PKAddPassesViewControllerDelegate {
        let pass: PKPass; let onFinish: (Bool) -> Void
        init(pass: PKPass, onFinish: @escaping (Bool) -> Void) { self.pass = pass; self.onFinish = onFinish }
        func addPassesViewControllerDidFinish(_ controller: PKAddPassesViewController) {
            onFinish(PKPassLibrary().containsPass(pass))
        }
    }
}
