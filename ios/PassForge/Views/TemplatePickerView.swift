import SwiftUI

struct TemplatePickerView: View {
    @Environment(\.dismiss) private var dismiss
    let onPick: (PassTemplate) -> Void
    @State private var search = ""

    private var grouped: [(PassCategory, [PassTemplate])] {
        let list = PassTemplate.all.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
        return PassCategory.allCases.compactMap { cat in
            let items = list.filter { $0.category == cat }
            return items.isEmpty ? nil : (cat, items)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    ForEach(grouped, id: \.0) { group in
                        let cat = group.0
                        let items = group.1
                        VStack(alignment: .leading, spacing: 10) {
                            Label(cat.title, systemImage: cat.symbol).font(.headline).padding(.horizontal)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(items) { t in tile(t) }
                                }
                                .padding(.horizontal)
                            }
                        }
                    }
                }
                .padding(.vertical)
            }
            .searchable(text: $search, prompt: "Buscar plantilla")
            .navigationTitle("Nuevo pase")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
        }
    }

    private func tile(_ t: PassTemplate) -> some View {
        Button { onPick(t) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: t.symbol).font(.title2)
                    Spacer()
                    Image(systemName: t.style.symbol).font(.caption).opacity(0.7)
                }
                Spacer()
                Text(t.name).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading).lineLimit(2)
            }
            .foregroundStyle(Color(hex: t.foreground))
            .padding(12)
            .frame(width: 150, height: 100)
            .background(
                LinearGradient(colors: [Color(hex: t.background), Color(hex: t.gradientEnd.isEmpty ? t.background : t.gradientEnd)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(.secondary.opacity(0.25), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
        }
        .buttonStyle(CardPressStyle())
    }
}
