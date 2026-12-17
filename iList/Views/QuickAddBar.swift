import SwiftUI

/// Barra fixa no fundo da lista: escrever e juntar, com sugestões e acesso ao catálogo.
struct QuickAddBar: View {
    @ObservedObject var listVM: ListViewModel
    let history: [String: ItemCategory]
    let accentColor: Color
    let userName: String
    let onOpenCatalog: () -> Void

    @State private var text = ""
    @State private var notice: String?
    @FocusState private var focused: Bool

    /// Só o artigo que se está a escrever (depois da última vírgula) dá sugestões.
    private var suggestions: [CatalogItem] {
        guard focused, let last = QuickAdd.split(text).last else { return [] }
        let name = QuickAdd.item(last)?.name ?? last
        return CatalogData.suggestions(name).filter {
            listVM.unchecked(named: [$0.name, $0.englishName]) == nil
        }
    }

    private var canAdd: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(spacing: 8) {
            if let notice {
                Text(notice)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .transition(.opacity)
            }

            let matches = suggestions
            if !matches.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(matches) { item in
                            Button { choose(item) } label: {
                                Label(item.displayName, systemImage: item.category.icon)
                                    .font(.subheadline.weight(.medium))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(accentColor.opacity(0.14), in: Capsule())
                                    .foregroundStyle(.primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }

            HStack(spacing: 10) {
                Button(action: onOpenCatalog) {
                    Image(systemName: "square.grid.2x2.fill")
                        .font(.system(size: 19))
                        .foregroundStyle(.white)
                        .frame(width: 46, height: 46)
                        .background(accentColor, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("catalog.title"))
                .accessibilityIdentifier("catalog.open")

                HStack(spacing: 6) {
                    TextField("quickadd.placeholder", text: $text)
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit(addTyped)
                        .accessibilityIdentifier("quickadd.field")

                    if canAdd {
                        Button(action: addTyped) {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.title2)
                                .foregroundStyle(accentColor)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("item.add"))
                        .accessibilityIdentifier("quickadd.add")
                    }
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 46)
                .background(Color(.secondarySystemGroupedBackground), in: Capsule())
            }
            .padding(.horizontal, 16)
        }
        .padding(.vertical, 10)
        .background(.bar)
        .animation(.easeOut(duration: 0.2), value: notice)
        .task(id: notice) {
            guard notice != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { notice = nil }
        }
    }

    private func addTyped() {
        let parsed = QuickAdd.parse(text, history: history)
        guard !parsed.isEmpty else { return }
        add(parsed)
        text = ""
        focused = true   // para escrever logo o próximo
    }

    /// Mantém a quantidade e os artigos já escritos antes: "leite, 2 kg bat" + Batata.
    private func choose(_ item: CatalogItem) {
        var parsed = QuickAdd.parse(text, history: history)
        let typed = parsed.popLast()
        parsed.append(ItemFields(name: item.displayName, category: item.category,
                                 quantity: typed?.quantity, unit: typed?.unit))
        add(parsed)
        text = ""
        focused = true
    }

    private func add(_ fields: [ItemFields]) {
        let repeated = fields.filter { listVM.add($0, addedByName: userName) == .alreadyListed }
        notice = repeated.isEmpty ? nil
            : String(format: L("quickadd.already"), repeated.map(\.name).joined(separator: ", "))
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}
