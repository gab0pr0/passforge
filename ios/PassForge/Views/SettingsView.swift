import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var lock: AppLock
    @AppStorage("boostBrightness") private var boostBrightness = true
    @AppStorage("tintHex") private var tintHex = "#0A84FF"
    @Query private var cards: [PassCard]

    @State private var mode = PassSigning.mode
    @State private var serverURL = SignerSettings.baseURL
    @State private var apiKey = SignerSettings.apiKey
    @State private var status: Bool?
    @State private var checking = false
    @State private var lockEnabled = false

    @State private var certInfo: CertificateInfo?
    @State private var importing = false
    @State private var pendingP12: Data?
    @State private var p12Password = ""
    @State private var installing = false
    @State private var certError: String?

    private let tints = ["#0A84FF", "#30D158", "#FF375F", "#FF9F0A", "#BF5AF2", "#64D2FF", "#8E8E93"]

    var body: some View {
        NavigationStack {
            Form {
                signingSection

                Section("Seguridad") {
                    Toggle("Bloquear la app con Face ID", isOn: $lockEnabled)
                        .onChange(of: lockEnabled) { _, v in lock.enabled = v }
                    Toggle("Brillo máximo al mostrar códigos", isOn: $boostBrightness)
                }

                Section("Apariencia") {
                    HStack {
                        ForEach(tints, id: \.self) { hex in
                            Circle().fill(Color(hex: hex)).frame(width: 30, height: 30)
                                .overlay(Circle().stroke(Color.primary, lineWidth: tintHex == hex ? 2 : 0).padding(-3))
                                .onTapGesture { tintHex = hex }
                                .frame(maxWidth: .infinity)
                        }
                    }.padding(.vertical, 4)
                }

                Section("Biblioteca") {
                    LabeledContent("Pases guardados", value: "\(cards.count)")
                    LabeledContent("Añadidos a Wallet", value: "\(cards.filter { $0.addedToWalletAt != nil }.count)")
                }

                Section {
                    Label("Tarjetas de crédito/débito: sólo tu banco puede añadirlas a Wallet.", systemImage: "creditcard")
                    Label("Las identificaciones creadas aquí son copias de referencia; la «ID en Wallet» oficial la emite cada gobierno.",
                          systemImage: "person.text.rectangle")
                } header: { Text("Límites de Apple") }
                .font(.footnote)
            }
            .navigationTitle("Ajustes")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                lockEnabled = lock.enabled
                certInfo = await LocalSignerStore.certificateInfo()
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { persistServer(); dismiss() }.bold()
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.pkcs12, .data]) { result in
                guard case .success(let url) = result else { return }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url) { p12Password = ""; pendingP12 = data }
            }
            .alert("Contraseña del certificado", isPresented: Binding(get: { pendingP12 != nil }, set: { if !$0 { pendingP12 = nil } })) {
                SecureField("Contraseña", text: $p12Password)
                Button("Cancelar", role: .cancel) { pendingP12 = nil }
                Button("Importar") { if let d = pendingP12 { Task { await install(d) } } }
            } message: {
                Text("La que pusiste al exportar el .p12 desde Acceso a Llaveros.")
            }
            .alert("No se pudo importar", isPresented: Binding(get: { certError != nil }, set: { if !$0 { certError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(certError ?? "") }
        }
    }

    // MARK: Firma

    @ViewBuilder private var signingSection: some View {
        Section {
            Picker("Firmar pases", selection: $mode) {
                ForEach(SigningMode.allCases) { Text($0.title).tag($0) }
            }
            .onChange(of: mode) { _, m in PassSigning.mode = m }

            if mode == .device {
                if installing {
                    HStack { ProgressView(); Text("Validando certificado…").foregroundStyle(.secondary) }
                } else if let info = certInfo {
                    LabeledContent("Pass Type ID", value: info.passTypeIdentifier ?? "—")
                    LabeledContent("Team ID", value: info.teamIdentifier ?? "—")
                    if let end = info.notAfter {
                        LabeledContent("Vence", value: end.formatted(date: .abbreviated, time: .omitted))
                            .foregroundStyle(end < .now.addingTimeInterval(30 * 86_400) ? Color.orange : Color.primary)
                    }
                    Button("Reemplazar certificado", systemImage: "arrow.triangle.2.circlepath") { importing = true }
                    Button("Eliminar certificado", systemImage: "trash", role: .destructive) {
                        LocalSignerStore.remove(); certInfo = nil
                    }
                } else {
                    Button {
                        importing = true
                    } label: {
                        Label("Importar certificado de pases (.p12)", systemImage: "key.fill").bold()
                    }
                }
            } else {
                TextField("https://tu-servidor.com", text: $serverURL)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("API key", text: $apiKey)
                Button {
                    Task { await check() }
                } label: {
                    HStack {
                        Text("Probar conexión")
                        Spacer()
                        if checking {
                            ProgressView()
                        } else if let status {
                            Image(systemName: status ? "checkmark.circle.fill" : "xmark.octagon.fill")
                                .foregroundStyle(status ? Color.green : Color.red)
                        }
                    }
                }
            }
        } header: {
            Text("Firma de pases")
        } footer: {
            if mode == .device {
                Text("Apple exige que cada pase esté firmado con un certificado **Pass Type ID** (developer.apple.com → Identifiers → Pass Type IDs). Expórtalo desde Acceso a Llaveros como .p12 y pásalo al iPhone por AirDrop o Archivos. Se guarda cifrado en el Llavero de este iPhone y nunca sale de él.")
            } else {
                Text("Usa el servidor incluido en el proyecto (carpeta server/).")
            }
        }
    }

    private func install(_ data: Data) async {
        pendingP12 = nil
        installing = true
        defer { installing = false }
        do {
            certInfo = try await LocalSignerStore.install(p12: data, password: p12Password)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch {
            certError = error.localizedDescription
        }
        p12Password = ""
    }

    private func persistServer() {
        SignerSettings.baseURL = serverURL.trimmingCharacters(in: .whitespaces)
        SignerSettings.apiKey = apiKey.trimmingCharacters(in: .whitespaces)
    }

    private func check() async {
        checking = true; defer { checking = false }
        persistServer()
        status = await SignerClient.health()
    }
}
