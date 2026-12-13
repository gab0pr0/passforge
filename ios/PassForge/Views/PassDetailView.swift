import SwiftUI
import SwiftData
import PassKit

struct PassDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var card: PassCard

    @State private var flipped = false
    @State private var signing = false
    @State private var signedPass: PKPass?
    @State private var error: String?
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var shareURL: URL?
    @State private var savedBrightness: CGFloat?

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                ZStack {
                    PassCardView(card: card).opacity(flipped ? 0 : 1)
                    BackSideView(card: card).opacity(flipped ? 1 : 0).rotation3DEffect(.degrees(180), axis: (0, 1, 0))
                }
                .rotation3DEffect(.degrees(flipped ? 180 : 0), axis: (0, 1, 0), perspective: 0.5)
                .onTapGesture { withAnimation(.spring(duration: 0.6)) { flipped.toggle() } }
                .sensoryFeedback(.impact(weight: .light), trigger: flipped)

                Text("Toca la tarjeta para ver el reverso").font(.caption).foregroundStyle(.secondary)

                walletButton

                if let added = card.addedToWalletAt {
                    Label("Añadido a Wallet \(added.formatted(.relative(presentation: .named)))", systemImage: "checkmark.seal.fill")
                        .font(.footnote).foregroundStyle(.green)
                }

                actions

                if !card.notes.isEmpty {
                    GroupBox("Notas privadas") { Text(card.notes).frame(maxWidth: .infinity, alignment: .leading) }
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(card.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { card.isFavorite.toggle() } label: { Image(systemName: card.isFavorite ? "star.fill" : "star") }
            }
            ToolbarItem(placement: .topBarTrailing) { Button("Editar") { editing = true } }
        }
        .sheet(isPresented: $editing) { PassEditorSheet(card: card, isNew: false) }
        .sheet(item: Binding(get: { signedPass.map(IdentifiedPass.init) }, set: { if $0 == nil { signedPass = nil } })) { item in
            AddPassSheet(pass: item.pass) { added in
                if added { card.addedToWalletAt = .now }
                signedPass = nil
            }
            .ignoresSafeArea()
        }
        .alert("No se pudo crear el pase", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(error ?? "") }
        .confirmationDialog("¿Eliminar este pase de PassForge?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Eliminar", role: .destructive) { context.delete(card); dismiss() }
        } message: { Text("Si ya está en Wallet, ahí seguirá hasta que lo borres desde Wallet.") }
        .onAppear { boostBrightness() }
        .onDisappear { restoreBrightness() }
    }

    // MARK: Botón principal

    @ViewBuilder private var walletButton: some View {
        if signing {
            ProgressView("Firmando pase…").frame(height: 50)
        } else if PKAddPassesViewController.canAddPasses() {
            AddToWalletButton { Task { await addToWallet() } }
                .frame(height: 50)
                .frame(maxWidth: 320)
        } else {
            Text("Este dispositivo no admite Apple Wallet.").foregroundStyle(.secondary)
        }
    }

    private var actions: some View {
        VStack(spacing: 0) {
            actionRow("Compartir archivo .pkpass", "square.and.arrow.up") { Task { await share() } }
            Divider().padding(.leading, 52)
            actionRow("Duplicar", "plus.square.on.square") { context.insert(card.duplicate()) }
            Divider().padding(.leading, 52)
            actionRow("Eliminar", "trash", role: .destructive) { confirmDelete = true }
        }
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
        .sheet(item: Binding(get: { shareURL.map(IdentifiedURL.init) }, set: { if $0 == nil { shareURL = nil } })) { item in
            ShareSheet(items: [item.url]).presentationDetents([.medium, .large])
        }
    }

    private func actionRow(_ title: String, _ symbol: String, role: ButtonRole? = nil, action: @escaping () -> Void) -> some View {
        Button(role: role, action: action) {
            HStack(spacing: 16) {
                Image(systemName: symbol).frame(width: 24)
                Text(title)
                Spacer()
            }
            .padding(.horizontal, 14).padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .foregroundStyle(role == .destructive ? Color.red : Color.primary)
    }

    // MARK: Firma

    private func signedData() async throws -> (PKPass, Data) {
        if let data = card.lastPkpass, let pass = try? PKPass(data: data) { return (pass, data) }
        let result = try await PassSigning.sign(card)
        card.lastPkpass = result.1
        return result
    }

    private func addToWallet() async {
        signing = true; defer { signing = false }
        do {
            let (pass, _) = try await signedData()
            if PKPassLibrary().containsPass(pass) {
                // Mismo número de serie: Wallet lo reemplaza con la versión nueva.
                _ = PKPassLibrary().replacePass(with: pass)
                card.addedToWalletAt = .now
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } else {
                signedPass = pass
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func share() async {
        signing = true; defer { signing = false }
        do {
            let (_, data) = try await signedData()
            let safeName = card.displayTitle.components(separatedBy: CharacterSet.alphanumerics.inverted).joined(separator: "-")
            let url = FileManager.default.temporaryDirectory.appending(path: "\(safeName.isEmpty ? "pase" : safeName).pkpass")
            try data.write(to: url, options: .atomic)
            shareURL = url
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: Brillo para que el lector escanee bien el código

    private func boostBrightness() {
        guard card.barcodeFormat != .none, !card.barcodeMessage.isEmpty,
              UserDefaults.standard.object(forKey: "boostBrightness") as? Bool ?? true,
              let screen = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen else { return }
        savedBrightness = screen.brightness
        screen.brightness = 1
    }

    private func restoreBrightness() {
        guard let b = savedBrightness, let screen = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen else { return }
        screen.brightness = b
    }
}

private struct IdentifiedPass: Identifiable { let pass: PKPass; var id: String { pass.serialNumber } }
private struct IdentifiedURL: Identifiable { let url: URL; var id: URL { url } }

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
