import SwiftUI
import SwiftData
import PhotosUI
import MapKit

struct EditorView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var card: PassCard
    let isNew: Bool

    @State private var showBack = false
    @State private var scanTarget: ScanTarget?
    @State private var barcodePhoto: PhotosPickerItem?
    @State private var ocrPhoto: PhotosPickerItem?
    @State private var ocrFieldID: UUID?
    @State private var ocrLines: [String] = []
    @State private var showLocationSearch = false
    @State private var showOCRPicker = false
    @State private var message: String?

    enum ScanTarget: Identifiable {
        case barcode, field(UUID)
        var id: String { switch self { case .barcode: "barcode"; case .field(let u): u.uuidString } }
    }

    var body: some View {
        NavigationStack {
            Form {
                previewSection
                basicsSection
                designSection
                ForEach(FieldSection.allCases) { fieldsSection($0) }
                barcodeSection
                imagesSection
                relevanceSection
                privacySection
            }
            .navigationTitle(isNew ? "Nuevo pase" : "Editar pase")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                if isNew {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Guardar" : "Listo") { save() }.bold()
                }
            }
            .sheet(item: $scanTarget) { target in scannerSheet(target) }
            .sheet(isPresented: $showLocationSearch) { LocationSearchView(card: card) }
            .photosPicker(isPresented: $showOCRPicker, selection: $ocrPhoto, matching: .images)
            .confirmationDialog("Elige el texto detectado", isPresented: Binding(get: { !ocrLines.isEmpty }, set: { if !$0 { ocrLines = [] } }),
                                titleVisibility: .visible) {
                ForEach(ocrLines.prefix(12), id: \.self) { line in
                    Button(line) { setFieldValue(ocrFieldID, line) }
                }
            }
            .onDisappear { if !isNew { card.lastPkpass = nil; card.updatedAt = .now } }
            .onChange(of: barcodePhoto) { _, item in Task { await readBarcode(from: item) } }
            .onChange(of: ocrPhoto) { _, item in Task { await readText(from: item) } }
            .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {}
        }
    }

    // MARK: Vista previa

    private var previewSection: some View {
        Section {
            VStack(spacing: 12) {
                Picker("Lado", selection: $showBack) {
                    Text("Frente").tag(false)
                    Text("Reverso").tag(true)
                }.pickerStyle(.segmented)
                if showBack { BackSideView(card: card) } else { PassCardView(card: card) }
            }
            .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
            .listRowBackground(Color.clear)
            .animation(.spring(duration: 0.35), value: showBack)
        }
    }

    // MARK: Básico

    private var basicsSection: some View {
        Section("Información") {
            TextField("Nombre en tu biblioteca", text: $card.title)
            Picker("Categoría", selection: $card.category) {
                ForEach(PassCategory.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            Picker("Tipo de pase", selection: $card.style) {
                ForEach(PassStyle.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            if card.style == .boardingPass {
                Picker("Transporte", selection: $card.transit) {
                    ForEach(TransitType.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
            }
            TextField("Emisor / organización", text: $card.organizationName)
            TextField("Texto junto al logo", text: $card.logoText)
            TextField("Descripción (accesibilidad)", text: $card.passDescription)
        }
    }

    // MARK: Diseño

    private static let palettes: [(String, String, String, String)] = [
        ("#000000", "#2C2C2E", "#FFFFFF", "#8E8E93"), ("#FFFFFF", "#F2F2F7", "#000000", "#8E8E93"),
        ("#0A84FF", "#5E5CE6", "#FFFFFF", "#D6E8FF"), ("#30D158", "#0A7D3B", "#FFFFFF", "#D4F7DE"),
        ("#FF375F", "#FF9F0A", "#FFFFFF", "#FFE3EA"), ("#BF5AF2", "#5E5CE6", "#FFFFFF", "#F0DBFF"),
        ("#B8860B", "#3A2A00", "#FFF8E1", "#E6C875"), ("#1B1F3B", "#3F51B5", "#FFFFFF", "#9FA8DA"),
        ("#004D40", "#00897B", "#FFFFFF", "#B2DFDB"), ("#8D6E63", "#3E2723", "#FFFFFF", "#D7CCC8"),
        ("#C0C0C0", "#6E6E73", "#000000", "#3A3A3C"), ("#FF6B00", "#FF2D55", "#FFFFFF", "#FFE0CC"),
    ]

    private var designSection: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Self.palettes.indices, id: \.self) { i in
                        let p = Self.palettes[i]
                        Button {
                            withAnimation { card.backgroundHex = p.0; card.gradientEndHex = p.1; card.foregroundHex = p.2; card.labelHex = p.3 }
                        } label: {
                            LinearGradient(colors: [Color(hex: p.0), Color(hex: p.1)], startPoint: .topLeading, endPoint: .bottomTrailing)
                                .frame(width: 44, height: 30)
                                .clipShape(RoundedRectangle(cornerRadius: 7))
                                .overlay(RoundedRectangle(cornerRadius: 7).stroke(.secondary.opacity(0.4), lineWidth: 0.5))
                        }.buttonStyle(.plain)
                    }
                }.padding(.vertical, 4)
            }
            ColorPicker("Fondo", selection: hexBinding(\.backgroundHex), supportsOpacity: false)
            Toggle("Degradado", isOn: Binding(get: { !card.gradientEndHex.isEmpty },
                                             set: { card.gradientEndHex = $0 ? card.backgroundHex : "" }))
            if !card.gradientEndHex.isEmpty {
                ColorPicker("Segundo color", selection: hexBinding(\.gradientEndHex), supportsOpacity: false)
            }
            ColorPicker("Texto", selection: hexBinding(\.foregroundHex), supportsOpacity: false)
            ColorPicker("Etiquetas", selection: hexBinding(\.labelHex), supportsOpacity: false)
            Button("Contraste automático", systemImage: "circle.lefthalf.filled") {
                let dark = Color(hex: card.backgroundHex).luminance < 0.55
                card.foregroundHex = dark ? "#FFFFFF" : "#000000"
                card.labelHex = dark ? "#C7C7CC" : "#636366"
            }
        } header: { Text("Diseño") } footer: {
            Text("En Wallet el degradado se aplica como imagen de banda o de fondo según el tipo de pase.")
        }
    }

    private func hexBinding(_ kp: ReferenceWritableKeyPath<PassCard, String>) -> Binding<Color> {
        Binding(get: { Color(hex: card[keyPath: kp]) }, set: { card[keyPath: kp] = $0.hexString })
    }

    // MARK: Campos

    private func fieldsSection(_ section: FieldSection) -> some View {
        let items = card.fields(in: section)
        return Section {
            ForEach(items) { f in
                VStack(alignment: .leading, spacing: 6) {
                    TextField("Etiqueta", text: fieldBinding(f.id, \.label))
                        .font(.caption.weight(.semibold)).textInputAutocapitalization(.characters)
                    HStack {
                        TextField("Valor", text: fieldBinding(f.id, \.value), axis: section == .backFields ? .vertical : .horizontal)
                        Menu {
                            if LiveScannerView.isAvailable {
                                Button("Escanear texto con la cámara", systemImage: "text.viewfinder") { scanTarget = .field(f.id) }
                            }
                            Button("Leer texto de una foto", systemImage: "photo") { ocrFieldID = f.id; showOCRPicker = true }
                            Button("Fecha de hoy", systemImage: "calendar") {
                                setFieldValue(f.id, Date.now.formatted(date: .abbreviated, time: .omitted))
                            }
                        } label: { Image(systemName: "wand.and.stars").foregroundStyle(.tint) }
                    }
                }
                .padding(.vertical, 2)
            }
            .onDelete { idx in
                let ids = idx.map { items[$0].id }
                card.fields.removeAll { ids.contains($0.id) }
            }
            .onMove { from, to in
                var moved = items; moved.move(fromOffsets: from, toOffset: to)
                card.fields = card.fields.filter { $0.section != section } + moved
            }
            if items.count < section.limit {
                Button("Añadir campo", systemImage: "plus.circle.fill") {
                    withAnimation { card.fields.append(PassField(section: section, label: "", value: "")) }
                }
            }
        } header: {
            Text(section.title)
        } footer: {
            if section == .primaryFields && card.style == .boardingPass {
                Text("Usa 2 campos: origen y destino. La etiqueta corta (MEX) aparece grande.")
            } else if section == .backFields {
                Text("Teléfonos, enlaces, direcciones y fechas del reverso se vuelven interactivos en Wallet.")
            }
        }
    }

    private func fieldBinding(_ id: UUID, _ kp: WritableKeyPath<PassField, String>) -> Binding<String> {
        Binding(
            get: { card.fields.first { $0.id == id }?[keyPath: kp] ?? "" },
            set: { v in
                var all = card.fields
                if let i = all.firstIndex(where: { $0.id == id }) { all[i][keyPath: kp] = v; card.fields = all }
            })
    }

    private func setFieldValue(_ id: UUID?, _ v: String) {
        guard let id else { return }
        fieldBinding(id, \.value).wrappedValue = v
    }

    // MARK: Código de barras

    private var barcodeSection: some View {
        Section {
            Picker("Formato", selection: $card.barcodeFormat) {
                ForEach(BarcodeFormat.allCases) { Text($0.title).tag($0) }
            }
            if card.barcodeFormat != .none {
                TextField("Contenido del código", text: $card.barcodeMessage, axis: .vertical)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                TextField("Texto bajo el código (opcional)", text: $card.barcodeAltText)
                if LiveScannerView.isAvailable {
                    Button("Escanear código con la cámara", systemImage: "barcode.viewfinder") { scanTarget = .barcode }
                }
                PhotosPicker(selection: $barcodePhoto, matching: .images) {
                    Label("Importar código desde foto o captura", systemImage: "photo.badge.plus")
                }
            }
        } header: { Text("Código") } footer: {
            Text("Copia el código de tu tarjeta física, entrada o membresía: escanéalo y Wallet lo mostrará igual.")
        }
    }

    // MARK: Imágenes

    private var imagesSection: some View {
        Section {
            ForEach(card.style.allowedImages) { slot in ImageSlotRow(card: card, slot: slot) }
        } header: { Text("Imágenes") } footer: {
            Text("Se ajustan automáticamente a los tamaños de Wallet (@1x, @2x, @3x). Si no eliges icono, se genera uno.")
        }
    }

    // MARK: Fecha y lugar

    private var relevanceSection: some View {
        Section {
            Toggle("Mostrar en pantalla bloqueada en una fecha", isOn: optionalDate(\.relevantDate))
            if card.relevantDate != nil {
                DatePicker("Fecha relevante", selection: Binding(get: { card.relevantDate ?? .now }, set: { card.relevantDate = $0 }))
            }
            Toggle("Fecha de caducidad", isOn: optionalDate(\.expirationDate))
            if card.expirationDate != nil {
                DatePicker("Caduca", selection: Binding(get: { card.expirationDate ?? .now }, set: { card.expirationDate = $0 }))
            }
            Button {
                showLocationSearch = true
            } label: {
                LabeledContent("Ubicación", value: card.locationName.isEmpty ? "Ninguna" : card.locationName)
            }
            if card.latitude != nil {
                TextField("Mensaje al llegar (ej. «Tu gimnasio está cerca»)", text: $card.locationText)
                Button("Quitar ubicación", role: .destructive) { card.latitude = nil; card.longitude = nil; card.locationName = "" }
            }
        } header: { Text("Fecha y lugar") } footer: {
            Text("Wallet sugerirá el pase en la pantalla bloqueada cerca de esa fecha o lugar.")
        }
    }

    private func optionalDate(_ kp: ReferenceWritableKeyPath<PassCard, Date?>) -> Binding<Bool> {
        Binding(get: { card[keyPath: kp] != nil }, set: { card[keyPath: kp] = $0 ? .now.addingTimeInterval(86_400) : nil })
    }

    // MARK: Privacidad

    private var privacySection: some View {
        Section("Privacidad y notas") {
            Toggle("Proteger con Face ID en esta app", isOn: $card.isPrivate)
            Toggle("Impedir compartir desde Wallet", isOn: $card.sharingProhibited)
            TextField("Notas privadas (no van a Wallet)", text: $card.notes, axis: .vertical)
        }
    }

    // MARK: Escáner

    @ViewBuilder private func scannerSheet(_ target: ScanTarget) -> some View {
        NavigationStack {
            LiveScannerView(mode: isBarcode(target) ? .barcode : .text) { result in
                switch target {
                case .barcode:
                    card.barcodeMessage = result.text
                    if let f = result.format { card.barcodeFormat = f }
                case .field(let id):
                    setFieldValue(id, result.text)
                }
                scanTarget = nil
            }
            .ignoresSafeArea()
            .navigationTitle(isBarcode(target) ? "Apunta al código" : "Toca el texto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { scanTarget = nil } } }
        }
    }

    private func isBarcode(_ t: ScanTarget) -> Bool {
        if case .barcode = t { return true }
        return false
    }

    private func readBarcode(from item: PhotosPickerItem?) async {
        guard let data = try? await item?.loadTransferable(type: Data.self) else { return }
        barcodePhoto = nil
        if let found = await ImageAnalyzer.barcodes(in: data).first {
            card.barcodeMessage = found.0
            card.barcodeFormat = found.1
        } else {
            message = "No se encontró ningún código en la imagen."
        }
    }

    private func readText(from item: PhotosPickerItem?) async {
        guard let data = try? await item?.loadTransferable(type: Data.self) else { return }
        ocrPhoto = nil
        let lines = await ImageAnalyzer.text(in: data)
        if lines.isEmpty { message = "No se detectó texto." } else { ocrLines = lines }
    }

    private func save() {
        card.updatedAt = .now
        card.lastPkpass = nil   // el diseño cambió: hay que volver a firmar
        if isNew { context.insert(card) }
        try? context.save()
        dismiss()
    }
}

// MARK: - Fila de imagen

private struct ImageSlotRow: View {
    @Bindable var card: PassCard
    let slot: PassImageSlot
    @State private var item: PhotosPickerItem?

    var body: some View {
        HStack {
            if let d = card.image(slot), let img = UIImage(data: d) {
                Image(uiImage: img).resizable().scaledToFill().frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                RoundedRectangle(cornerRadius: 8).fill(.quaternary).frame(width: 44, height: 44)
                    .overlay(Image(systemName: "photo").foregroundStyle(.secondary))
            }
            PhotosPicker(slot.title, selection: $item, matching: .images)
            Spacer()
            if card.image(slot) != nil {
                Button(role: .destructive) { card.setImage(nil, for: slot) } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
            }
        }
        .onChange(of: item) { _, new in
            Task {
                if let d = try? await new?.loadTransferable(type: Data.self) {
                    // Guardamos una versión reducida para no inflar la base de datos.
                    card.setImage(UIImage(data: d)?.preparingThumbnail(of: CGSize(width: 1200, height: 1200))?.pngData() ?? d, for: slot)
                }
                item = nil
            }
        }
    }
}

// MARK: - Reverso

struct BackSideView: View {
    let card: PassCard
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            let back = card.fields(in: .backFields)
            if back.isEmpty {
                Text("Sin campos en el reverso").foregroundStyle(.secondary).frame(maxWidth: .infinity)
            }
            ForEach(back) { f in
                VStack(alignment: .leading, spacing: 3) {
                    Text(f.label).font(.caption).foregroundStyle(.secondary)
                    Text(f.value.isEmpty ? "—" : f.value).font(.body)
                }
                Divider()
            }
        }
        .padding()
        .frame(maxWidth: .infinity, minHeight: 300, alignment: .top)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 18))
    }
}

// MARK: - Búsqueda de ubicación

struct LocationSearchView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var card: PassCard
    @State private var query = ""
    @State private var results: [MKMapItem] = []

    var body: some View {
        NavigationStack {
            List(results, id: \.self) { item in
                Button {
                    card.latitude = item.placemark.coordinate.latitude
                    card.longitude = item.placemark.coordinate.longitude
                    card.locationName = item.name ?? "Ubicación"
                    if card.locationText.isEmpty { card.locationText = "Estás cerca de \(item.name ?? "aquí")" }
                    dismiss()
                } label: {
                    VStack(alignment: .leading) {
                        Text(item.name ?? "").foregroundStyle(.primary)
                        Text(item.placemark.title ?? "").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .overlay { if results.isEmpty { ContentUnavailableView("Busca un lugar", systemImage: "mappin.and.ellipse") } }
            .searchable(text: $query, prompt: "Gimnasio, estadio, aeropuerto…")
            .task(id: query) {
                guard query.count > 2 else { results = []; return }
                try? await Task.sleep(for: .milliseconds(300))
                let req = MKLocalSearch.Request(); req.naturalLanguageQuery = query
                results = (try? await MKLocalSearch(request: req).start().mapItems) ?? []
            }
            .navigationTitle("Ubicación").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
        }
    }
}
