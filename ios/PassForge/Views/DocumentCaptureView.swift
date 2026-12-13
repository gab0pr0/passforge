import SwiftUI
import SwiftData
import PhotosUI
import VisionKit
import PassKit
import UniformTypeIdentifiers

/// Plantillas de documentos: foto → recorte automático → Apple Wallet. Sin formularios.
/// Todo el procesado ocurre en el iPhone; ninguna foto se envía a internet.
struct DocumentCaptureView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var card: PassCard
    let isNew: Bool

    @State private var showCamera = false
    @State private var photoItem: PhotosPickerItem?
    @State private var working = false
    @State private var adjusting = false
    @State private var signing = false
    @State private var signedPass: PKPass?
    @State private var message: String?
    @State private var addedToWallet = false

    private static let bandColors = ["#0B3D91", "#1B5E20", "#4A148C", "#263238", "#BF360C",
                                     "#006064", "#0D47A1", "#B71C1C", "#1C1C1E", "#8E8E93", "#F2F2F7"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    poster
                    if card.documentImage != nil { adjustRow }
                    captureButtons
                    if card.documentImage != nil {
                        colorRow
                        walletButton
                    }
                    Label("Tus fotos se procesan y guardan sólo en este iPhone.", systemImage: "lock.fill")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(card.displayTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if isNew {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Guardar" : "Listo") { save(); dismiss() }
                        .bold()
                        .disabled(card.documentImage == nil)
                }
            }
            .fullScreenCover(isPresented: $showCamera) {
                DocumentCameraView { image in
                    showCamera = false
                    if let image { Task { await ingestScan(image) } }
                }
                .ignoresSafeArea()
            }
            .fullScreenCover(isPresented: $adjusting) {
                if let data = card.documentSource, let img = UIImage(data: data) {
                    CornerEditorView(image: img, quad: card.documentQuad ?? .full) { quad in
                        Task { await reprocess(quad: quad, rotation: card.documentRotation) }
                    }
                }
            }
            .sheet(item: Binding(get: { signedPass.map(DocumentPass.init) }, set: { if $0 == nil { signedPass = nil } })) { item in
                AddPassSheet(pass: item.pass) { added in
                    signedPass = nil
                    if added || PKPassLibrary().containsPass(item.pass) {
                        card.addedToWalletAt = .now
                        addedToWallet = true
                    }
                }
                .ignoresSafeArea()
            }
            .onChange(of: photoItem) { _, item in Task { await ingestPhoto(item) } }
            .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            }
            .overlay { if working { ProgressView("Procesando…").padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16)) } }
        }
    }

    // MARK: Vista previa (igual que el artwork que irá a Wallet)

    @ViewBuilder private var poster: some View {
        VStack(spacing: 8) {
            Group {
                if let data = card.posterPreview, let img = UIImage(data: data) {
                    Image(uiImage: img).resizable()
                } else {
                    ZStack {
                        Color(hex: card.backgroundHex)
                        VStack(spacing: 14) {
                            Image(systemName: "doc.viewfinder").font(.system(size: 54, weight: .light))
                            Text("Toma una foto de tu documento").font(.headline)
                            Text("La app lo recorta y endereza sola.").font(.subheadline).opacity(0.8)
                        }
                        .foregroundStyle(Color(hex: card.foregroundHex))
                    }
                }
            }
            .aspectRatio(PosterLayout.width / PosterLayout.height, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: .black.opacity(0.2), radius: 12, y: 6)
            .frame(maxWidth: 380)
            if card.posterPreview != nil {
                Text(addedToWallet ? "✓ Añadido a Apple Wallet" : "Así se verá en Apple Wallet")
                    .font(.footnote.weight(addedToWallet ? .semibold : .regular))
                    .foregroundStyle(addedToWallet ? Color.green : Color.secondary)
            }
        }
    }

    // MARK: Controles

    private var captureButtons: some View {
        HStack(spacing: 12) {
            if VNDocumentCameraViewController.isSupported {
                Button { showCamera = true } label: {
                    Label(card.documentImage == nil ? "Tomar foto" : "Volver a tomar", systemImage: "camera.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
            PhotosPicker(selection: $photoItem, matching: .images) {
                Label("Elegir de la galería", systemImage: "photo.on.rectangle").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .controlSize(.large)
    }

    private var adjustRow: some View {
        HStack(spacing: 12) {
            Button { adjusting = true } label: {
                Label("Ajustar esquinas", systemImage: "crop").frame(maxWidth: .infinity)
            }
            .disabled(card.documentSource == nil)
            Button {
                Task { await reprocess(quad: card.documentQuad ?? .full, rotation: card.documentRotation + 1) }
            } label: {
                Label("Girar", systemImage: "rotate.right").frame(maxWidth: .infinity)
            }
        }
        .buttonStyle(.bordered)
    }

    private var colorRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Color de arriba y abajo").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Self.bandColors, id: \.self) { hex in
                        Circle().fill(Color(hex: hex)).frame(width: 34, height: 34)
                            .overlay(Circle().stroke(Color.secondary.opacity(0.4), lineWidth: 0.5))
                            .overlay(Circle().stroke(Color.accentColor, lineWidth: card.backgroundHex == hex ? 3 : 0).padding(-4))
                            .onTapGesture { Task { await setBand(hex) } }
                    }
                }
                .padding(6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var walletButton: some View {
        if signing {
            ProgressView("Creando el pase…").frame(height: 50)
        } else if PKAddPassesViewController.canAddPasses() {
            AddToWalletButton { Task { await addToWallet() } }
                .frame(height: 50)
                .frame(maxWidth: 320)
        }
    }

    // MARK: Procesado (en el iPhone)

    private func ingestScan(_ image: UIImage) async {
        guard let cg = image.normalizedCGImage else { return }
        working = true; defer { working = false }
        await store(source: cg, quad: .full, rotation: 0, document: cg)
    }

    private func ingestPhoto(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        working = true
        defer { working = false; photoItem = nil }
        guard let data = try? await item.loadTransferable(type: Data.self) else {
            message = "No se pudo abrir la foto."; return
        }
        let result = await Task.detached(priority: .userInitiated) { DocumentProcessor.process(photo: data) }.value
        guard let result else { message = "No se pudo leer la imagen."; return }
        await store(source: result.source, quad: result.quad, rotation: 0, document: result.document)
        if !result.detected {
            message = "No encontré los bordes del documento. Ajusta las esquinas."
            adjusting = true
        }
    }

    private func reprocess(quad: Quad, rotation: Int) async {
        guard let data = card.documentSource else { return }
        working = true; defer { working = false }
        let doc = await Task.detached(priority: .userInitiated) { () -> CGImage? in
            guard let src = DocumentProcessor.loadOriented(data, maxDimension: 8192) else { return nil }
            return DocumentProcessor.correct(src, quad: quad, rotation: rotation)
        }.value
        guard let doc, let src = DocumentProcessor.loadOriented(data, maxDimension: 8192) else { return }
        await store(source: src, quad: quad, rotation: rotation, document: doc, keepSource: true)
    }

    private func store(source: CGImage, quad: Quad, rotation: Int, document: CGImage, keepSource: Bool = false) async {
        let kind = card.documentKind ?? .natural
        let band = card.backgroundHex
        let encoded = await Task.detached(priority: .userInitiated) { () -> (Data?, Data?, Data?) in
            let src = keepSource ? nil : DocumentProcessor.encode(source, type: .jpeg, quality: 0.9)
            let doc = DocumentProcessor.encode(document, type: .jpeg, quality: 0.95)
            let preview = PosterComposer.render(document: document, kind: kind, backgroundHex: band, scale: 2)
                .flatMap { DocumentProcessor.encode($0, type: .jpeg, quality: 0.9) }
            return (src, doc, preview)
        }.value
        if let src = encoded.0 { card.documentSource = src }
        card.documentQuad = quad
        card.documentRotation = rotation
        card.documentImage = encoded.1
        card.posterPreview = encoded.2
        documentChanged()
    }

    private func setBand(_ hex: String) async {
        card.backgroundHex = hex
        let dark = Color(hex: hex).luminance < 0.55
        card.foregroundHex = dark ? "#FFFFFF" : "#000000"
        card.labelHex = dark ? "#C7C7CC" : "#636366"
        guard let data = card.documentImage else { return }
        let kind = card.documentKind ?? .natural
        card.posterPreview = await Task.detached(priority: .userInitiated) { () -> Data? in
            guard let doc = DocumentProcessor.loadOriented(data, maxDimension: 8192) else { return nil }
            return PosterComposer.render(document: doc, kind: kind, backgroundHex: hex, scale: 2)
                .flatMap { DocumentProcessor.encode($0, type: .jpeg, quality: 0.9) }
        }.value
        documentChanged()
    }

    private func documentChanged() {
        card.lastPkpass = nil       // hay que volver a firmar
        card.updatedAt = .now
        addedToWallet = false
    }

    private func save() {
        if isNew && card.modelContext == nil { context.insert(card) }
        try? context.save()
    }

    // MARK: Apple Wallet

    private func addToWallet() async {
        save()
        guard PassSigning.isConfigured else {
            message = "Tu documento quedó guardado. Para añadirlo a Apple Wallet falta tu certificado de pases: Ajustes (⚙︎) → Firma de pases."
            return
        }
        signing = true; defer { signing = false }
        do {
            let (pass, data) = try await PassSigning.sign(card)
            card.lastPkpass = data
            signedPass = pass
        } catch {
            message = error.localizedDescription
        }
    }
}

private struct DocumentPass: Identifiable { let pass: PKPass; var id: String { pass.serialNumber } }

extension UIImage {
    /// CGImage con la orientación ya aplicada.
    var normalizedCGImage: CGImage? {
        if imageOrientation == .up, let cg = cgImage { return cg }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in draw(at: .zero) }.cgImage
    }
}

// MARK: - Cámara de documentos de Apple (detecta bordes, endereza y permite ajustar)

struct DocumentCameraView: UIViewControllerRepresentable {
    let onFinish: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let vc = VNDocumentCameraViewController()
        vc.delegate = context.coordinator
        return vc
    }
    func updateUIViewController(_ vc: VNDocumentCameraViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onFinish: (UIImage?) -> Void
        init(onFinish: @escaping (UIImage?) -> Void) { self.onFinish = onFinish }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            onFinish(scan.pageCount > 0 ? scan.imageOfPage(at: scan.pageCount - 1) : nil)
        }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { onFinish(nil) }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { onFinish(nil) }
    }
}

// MARK: - Ajuste manual de las 4 esquinas

struct CornerEditorView: View {
    @Environment(\.dismiss) private var dismiss
    let image: UIImage
    @State var quad: Quad
    let onApply: (Quad) -> Void
    @State private var detecting = false

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let frame = fitted(image.size, in: geo.size)
                ZStack(alignment: .topLeading) {
                    Image(uiImage: image).resizable()
                        .frame(width: frame.width, height: frame.height)
                        .offset(x: frame.minX, y: frame.minY)
                    // Oscurece lo que queda fuera del documento
                    Path { p in
                        p.addRect(CGRect(origin: .zero, size: geo.size))
                        p.addLines(quad.points.map { map($0, frame) })
                        p.closeSubpath()
                    }
                    .fill(Color.black.opacity(0.5), style: FillStyle(eoFill: true))
                    Path { p in
                        p.addLines(quad.points.map { map($0, frame) })
                        p.closeSubpath()
                    }
                    .stroke(Color.accentColor, lineWidth: 2)
                    ForEach(0..<4, id: \.self) { i in
                        Circle()
                            .fill(Color.accentColor.opacity(0.25))
                            .overlay(Circle().stroke(Color.white, lineWidth: 2))
                            .frame(width: 34, height: 34)
                            .contentShape(Circle().inset(by: -14))
                            .position(map(quad.points[i], frame))
                            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                                quad.points[i] = unmap(v.location, frame)
                            })
                    }
                }
            }
            .background(Color.black)
            .navigationTitle("Ajusta las esquinas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.visible, for: .navigationBar, .bottomBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Aplicar") { onApply(quad); dismiss() }.bold()
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Button("Detectar de nuevo", systemImage: "viewfinder") { Task { await redetect() } }
                        .disabled(detecting)
                    Spacer()
                    Button("Toda la imagen", systemImage: "arrow.up.left.and.arrow.down.right") { quad = .full }
                }
            }
        }
    }

    private func redetect() async {
        guard let cg = image.normalizedCGImage else { return }
        detecting = true; defer { detecting = false }
        let found = await Task.detached(priority: .userInitiated) { DocumentProcessor.detect(in: cg) }.value
        if let found { withAnimation(.snappy) { quad = found } }
    }

    private func fitted(_ size: CGSize, in box: CGSize) -> CGRect {
        guard size.width > 0, size.height > 0 else { return .zero }
        let s = min(box.width / size.width, box.height / size.height)
        let w = size.width * s, h = size.height * s
        return CGRect(x: (box.width - w) / 2, y: (box.height - h) / 2, width: w, height: h)
    }
    private func map(_ p: CGPoint, _ f: CGRect) -> CGPoint { CGPoint(x: f.minX + p.x * f.width, y: f.minY + p.y * f.height) }
    private func unmap(_ p: CGPoint, _ f: CGRect) -> CGPoint {
        CGPoint(x: min(max((p.x - f.minX) / f.width, 0), 1), y: min(max((p.y - f.minY) / f.height, 0), 1))
    }
}

/// Abre la pantalla adecuada: foto del documento o editor clásico.
struct PassEditorSheet: View {
    let card: PassCard
    let isNew: Bool
    var body: some View {
        if card.isDocument {
            DocumentCaptureView(card: card, isNew: isNew)
        } else {
            EditorView(card: card, isNew: isNew)
        }
    }
}
