import SwiftUI
import SwiftData

struct LibraryView: View {
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var lock: AppLock
    @Query(sort: [SortDescriptor(\PassCard.updatedAt, order: .reverse)]) private var cards: [PassCard]

    @State private var search = ""
    @State private var category: PassCategory?
    @State private var favoritesOnly = false
    @State private var showTemplates = false
    @State private var showSettings = false
    @State private var editing: PassCard?
    @State private var selected: PassCard?
    @State private var signingReady = true
    @Namespace private var ns

    private var filtered: [PassCard] {
        cards.filter { c in
            (category == nil || c.category == category) &&
            (!favoritesOnly || c.isFavorite) &&
            (search.isEmpty || c.searchableText.localizedCaseInsensitiveContains(search))
        }
        .sorted { ($0.isFavorite ? 0 : 1) < ($1.isFavorite ? 0 : 1) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if !signingReady { setupBanner }
                filterBar
                if filtered.isEmpty {
                    emptyState.padding(.top, 60)
                } else {
                    stack
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("PassForge")
            .searchable(text: $search, prompt: "Buscar en tus pases")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showTemplates = true } label: { Image(systemName: "plus.circle.fill").font(.title2) }
                        .accessibilityLabel("Nuevo pase")
                }
            }
            .sheet(isPresented: $showTemplates) {
                TemplatePickerView { template in
                    showTemplates = false
                    editing = template.makeCard()
                }
            }
            .sheet(item: $editing) { card in PassEditorSheet(card: card, isNew: card.modelContext == nil) }
            .sheet(isPresented: $showSettings, onDismiss: { signingReady = PassSigning.isConfigured }) { SettingsView() }
            .onAppear { signingReady = PassSigning.isConfigured }
            .navigationDestination(item: $selected) { PassDetailView(card: $0) }
        }
    }

    private var setupBanner: some View {
        Button { showSettings = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "key.fill").font(.title3).foregroundStyle(.white)
                    .frame(width: 40, height: 40).background(.orange, in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Configura tu certificado de pases").font(.subheadline.bold())
                    Text("Necesario para añadir pases a Apple Wallet").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(12)
            .background(.background, in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .padding(.horizontal)
        .padding(.top, 4)
    }

    // MARK: Filtros

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("Todos", "square.stack.3d.up", active: category == nil && !favoritesOnly) { category = nil; favoritesOnly = false }
                chip("Favoritos", "star.fill", active: favoritesOnly) { favoritesOnly.toggle() }
                ForEach(PassCategory.allCases.filter { cat in cards.contains { $0.category == cat } }) { cat in
                    chip(cat.title, cat.symbol, active: category == cat) { category = category == cat ? nil : cat }
                }
            }
            .padding(.horizontal)
        }
        .padding(.vertical, 8)
    }

    private func chip(_ title: String, _ symbol: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: { withAnimation(.snappy) { action() } }) {
            Label(title, systemImage: symbol).font(.subheadline.weight(.medium))
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(active ? AnyShapeStyle(.tint) : AnyShapeStyle(.regularMaterial), in: Capsule())
                .foregroundStyle(active ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: active)
    }

    // MARK: Pila estilo Wallet

    private var stack: some View {
        let list = filtered
        return VStack(spacing: -300) {     // las tarjetas se solapan como en Wallet
            ForEach(Array(list.enumerated()), id: \.element.id) { idx, card in
                Button {
                    Task { if await lock.unlock(card) { selected = card } }
                } label: {
                    ZStack(alignment: .top) {
                        PassCardView(card: card, showBarcode: false)
                            .frame(height: 380, alignment: .top)
                        if card.isPrivate && !lock.unlockedPrivate.contains(card.id) {
                            privateOverlay(card)
                        }
                    }
                }
                .buttonStyle(CardPressStyle())
                .zIndex(Double(idx))
                .contextMenu { menu(for: card) }
                .scrollTransition(axis: .vertical) { content, phase in
                    content.scaleEffect(phase.isIdentity ? 1 : 0.96).opacity(phase.isIdentity ? 1 : 0.9)
                }
            }
        }
        .padding(.horizontal)
        .padding(.top, 4)
    }

    private func privateOverlay(_ card: PassCard) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.ultraThinMaterial)
            HStack {
                Image(systemName: card.category.symbol)
                Text(card.displayTitle).bold()
                Spacer()
                Image(systemName: "faceid")
            }
            .padding(.horizontal, 16).frame(height: 64, alignment: .center)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .frame(height: 380)
    }

    @ViewBuilder private func menu(for card: PassCard) -> some View {
        Button(card.isFavorite ? "Quitar de favoritos" : "Favorito", systemImage: card.isFavorite ? "star.slash" : "star") {
            card.isFavorite.toggle()
        }
        Button("Editar", systemImage: "pencil") { Task { if await lock.unlock(card) { editing = card } } }
        Button("Duplicar", systemImage: "plus.square.on.square") { context.insert(card.duplicate()) }
        Divider()
        Button("Eliminar", systemImage: "trash", role: .destructive) { withAnimation { context.delete(card) } }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "wallet.pass").font(.system(size: 60)).foregroundStyle(.tint)
            Text(cards.isEmpty ? "Crea tu primer pase" : "Sin resultados").font(.title2.bold())
            Text(cards.isEmpty
                 ? "Credenciales, membresías, seguros, entradas, boletos y más, directo a Apple Wallet."
                 : "Prueba con otra búsqueda o categoría.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary).padding(.horizontal, 40)
            if cards.isEmpty {
                Button("Elegir plantilla") { showTemplates = true }.buttonStyle(.borderedProminent).controlSize(.large)
            }
        }
    }
}

struct CardPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}
