import SwiftUI

struct HomeView: View {
    @EnvironmentObject var session: SessionViewModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    let household: Household
    let userId: UUID
    @ObservedObject private var listVM = ListViewModel.shared
    @StateObject private var shopVM = ShopViewModel()
    @State private var showCatalog = false
    @State private var showFinishTrip = false
    @State private var showExpenses = false
    @State private var showStores = false
    @State private var showSettings = false
    @State private var showShopping = false
    @State private var editing: ShoppingItem?
    @State private var selectedCategory: ItemCategory?

    private var accent: Color { session.myColor }

    /// Só as categorias com artigos; com uma só, o filtro não serve para nada.
    private var categories: [ItemCategory] {
        let used = Set(listVM.items.map(\.category))
        return ItemCategory.allCases.filter(used.contains)
    }
    /// O filtro deixa de contar quando a categoria fica sem artigos.
    private var activeCategory: ItemCategory? {
        selectedCategory.flatMap { categories.count > 1 && categories.contains($0) ? $0 : nil }
    }
    private var visibleItems: [ShoppingItem] {
        guard let cat = activeCategory else { return listVM.items }
        return listVM.items.filter { $0.category == cat }
    }
    private var unchecked: [ShoppingItem] { visibleItems.filter { !$0.isChecked } }
    private var checked:   [ShoppingItem] { visibleItems.filter  {  $0.isChecked } }
    private var hasUnchecked: Bool { listVM.items.contains { !$0.isChecked } }

    private var restockSuggestions: [RestockSuggestion] {
        guard activeCategory == nil else { return [] }
        return Restock.suggestions(from: shopVM.purchases, excluding: listVM.items)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if listVM.isOffline { offlineBanner }
            if categories.count > 1 { categoryBar }
            Divider()
            itemList
        }
        .background(Color(.systemGroupedBackground))
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                if let deleted = listVM.lastDeleted { undoBar(deleted) }
                QuickAddBar(listVM: listVM, history: shopVM.habits,
                            accentColor: accent, userName: session.displayName) { showCatalog = true }
            }
            .animation(.easeOut(duration: 0.2), value: listVM.lastDeleted)
        }
        .sheet(isPresented: $showCatalog) {
            CatalogView(listVM: listVM, accentColor: accent, userName: session.displayName)
        }
        .sheet(item: $editing) { item in
            ItemEditorView(item: item) { listVM.update(item, to: $0) }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView().sheetSessionAlerts(session).environmentObject(session)
        }
        .sheet(isPresented: $showFinishTrip) {
            FinishTripView(shopVM: shopVM, listVM: listVM, accentColor: accent).environmentObject(session)
        }
        .sheet(isPresented: $showExpenses) {
            ExpensesView(shopVM: shopVM, accentColor: accent).environmentObject(session)
        }
        .sheet(isPresented: $showStores) {
            StoresView(shopVM: shopVM, accentColor: accent)
        }
        .fullScreenCover(isPresented: $showShopping) {
            ShoppingModeView(listVM: listVM, shopVM: shopVM, accentColor: accent).environmentObject(session)
        }
        .messageAlert(listVM.errorMessage, enabled: !hasSheetOpen) { listVM.errorMessage = nil }
        .task(id: household.id) {
            selectedCategory = nil
            let shopModel = shopVM
            listVM.onRemoteChange = { [weak shopModel] in await shopModel?.refresh() }
            async let items: Void = listVM.load(householdId: household.id, userId: userId)
            async let shop: Void = shopVM.load(householdId: household.id, userId: userId)
            _ = await (items, shop)
        }
        .onChange(of: scenePhase) { old, phase in
            // Ao voltar à app, os outros podem ter mexido na lista.
            if phase == .active, old != .active { Task { await refresh() } }
        }
    }

    /// Com uma folha aberta, o aviso espera que ela feche (o modo loja mostra-o ele próprio).
    private var hasSheetOpen: Bool {
        showCatalog || showFinishTrip || showExpenses || showStores || showSettings || showShopping || editing != nil
    }

    private func refresh() async {
        async let items: Void = listVM.refresh()
        async let shop: Void = shopVM.refresh()
        _ = await (items, shop)
    }

    // MARK: Header
    var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("iList")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                // Com texto muito grande não cabem lado a lado.
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 10))
                layout {
                    householdSwitcher
                    storeSwitcher
                }
                .lineLimit(1)
            }

            Spacer()

            HStack(spacing: 16) {
                if hasUnchecked {
                    Button { showShopping = true } label: {
                        Image(systemName: "cart.fill")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(accent)
                    }
                    .accessibilityLabel(Text("shopping.title"))
                    .accessibilityIdentifier("shopping.open")
                }

                Button { showExpenses = true } label: {
                    Image(systemName: "eurosign.circle")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(Color(.secondaryLabel))
                }
                .accessibilityLabel(Text("expenses.title"))

                Button { showSettings = true } label: {
                    avatarView(name: session.displayName, color: accent, size: 38)
                }
                .accessibilityLabel(Text("settings.title"))
                .accessibilityIdentifier("settings.open")
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 12)
        .background(Color(.systemBackground))
    }

    /// Nome da lista ativa; com várias listas, toca para trocar.
    @ViewBuilder
    var householdSwitcher: some View {
        if session.households.count > 1 {
            Menu {
                ForEach(session.households) { h in
                    Button {
                        Task { await session.select(h) }
                    } label: {
                        if h.id == household.id { Label(h.name, systemImage: "checkmark") } else { Text(h.name) }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(household.name)
                    Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
        } else {
            Text(household.name)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    /// Loja ativa: ordena a lista pelo percurso dos corredores.
    var storeSwitcher: some View {
        Menu {
            Button {
                shopVM.selectStore(nil)
            } label: {
                if shopVM.selectedStoreId == nil {
                    Label("stores.none", systemImage: "checkmark")
                } else {
                    Text("stores.none")
                }
            }
            ForEach(shopVM.stores) { store in
                Button {
                    shopVM.selectStore(store.id)
                } label: {
                    if store.id == shopVM.selectedStoreId {
                        Label(store.name, systemImage: "checkmark")
                    } else {
                        Text(store.name)
                    }
                }
            }
            Divider()
            Button { showStores = true } label: {
                Label("stores.manage", systemImage: "slider.horizontal.3")
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "storefront")
                if let store = shopVM.selectedStore {
                    Text(store.name).lineLimit(1)
                } else {
                    Text("stores.pick")
                }
                Image(systemName: "chevron.down").font(.caption2.weight(.bold))
            }
            .font(.subheadline)
            .foregroundStyle(shopVM.selectedStore == nil ? Color.secondary : accent)
        }
    }

    @ViewBuilder
    var restockStrip: some View {
        let suggestions = restockSuggestions
        if !suggestions.isEmpty {
            RestockStrip(suggestions: suggestions, accentColor: accent) { s in
                listVM.add(ItemFields(name: s.name, category: s.category), addedByName: session.displayName)
            }
        }
    }

    // MARK: Sem ligação
    var offlineBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.slash").foregroundStyle(.orange)
            Text(listVM.pendingCount == 0 ? L("home.offline") : L("home.offline.pending", count: listVM.pendingCount))
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.12))
    }

    // MARK: Repor artigo apagado
    func undoBar(_ item: ShoppingItem) -> some View {
        HStack {
            Text(String(format: L("home.deleted"), item.name)).lineLimit(1)
            Spacer()
            Button("action.undo") { listVM.undoDelete() }
                .fontWeight(.semibold)
                .foregroundStyle(accent)
                .accessibilityIdentifier("undo")
        }
        .font(.subheadline)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .task(id: item.id) {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { listVM.dismissUndo() }
        }
    }

    // MARK: Category chips
    var categoryBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(label: "home.all", icon: "list.bullet", selected: activeCategory == nil) {
                    selectedCategory = nil
                }
                ForEach(categories, id: \.self) { cat in
                    chip(label: cat.localizedKey, icon: cat.icon, selected: activeCategory == cat) {
                        selectedCategory = (activeCategory == cat) ? nil : cat
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(Color(.systemBackground))
    }

    func chip(label: LocalizedStringKey, icon: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.caption)
                Text(label).font(.caption.weight(.semibold))
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 7)
            .background(selected ? accent : Color(.systemGray5))
            .foregroundStyle(selected ? .white : .secondary)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Item list
    var itemList: some View {
        List {
            restockStrip
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)

            if listVM.items.isEmpty {
                Group {
                    if listVM.isLoading { ProgressView("home.loading").padding(.top, 120) } else { emptyState }
                }
                .frame(maxWidth: .infinity)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }

            if shopVM.selectedStore != nil {
                let aisles = unchecked.byAisle(shopVM.selectedStore)
                ForEach(Array(aisles.enumerated()), id: \.element.category) { index, aisle in
                    Section {
                        rows(aisle.items)
                    } header: {
                        aisleHeader(aisle.category, step: index + 1, count: aisle.items.count)
                            .listRowInsets(EdgeInsets())
                    }
                }
            } else if !unchecked.isEmpty {
                Section {
                    rows(unchecked)
                } header: {
                    sectionHeader("home.section.tobuy", count: unchecked.count)
                        .listRowInsets(EdgeInsets())
                }
            }

            if !checked.isEmpty {
                Section {
                    rows(checked)
                } header: {
                    HStack(spacing: 0) {
                        sectionHeader("home.section.incart", count: checked.count)
                        Button("trip.title") { showFinishTrip = true }
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(accent)
                            .padding(.trailing, 20)
                            .textCase(nil)
                            .accessibilityIdentifier("trip.open")
                    }
                    .background(Color(.systemGroupedBackground))
                    .listRowInsets(EdgeInsets())
                }
            }
        }
        .listStyle(.plain)
        .listSectionSpacing(0)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .environment(\.defaultMinListRowHeight, 0)
        .refreshable { await refresh() }
    }

    func rows(_ items: [ShoppingItem]) -> some View {
        ForEach(items) { item in
            ItemRow(item: item, accentColor: accent) { toggle(item) }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color(.systemBackground))
                .alignmentGuide(.listRowSeparatorLeading) { _ in 56 }
                .swipeActions(edge: .trailing, allowsFullSwipe: true) { deleteButton(item) }
                .swipeActions(edge: .leading) { editButton(item).tint(accent) }
                .contextMenu {
                    editButton(item)
                    deleteButton(item)
                }
        }
    }

    private func toggle(_ item: ShoppingItem) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation { listVM.setChecked(item.id, !item.isChecked) }
    }

    private func editButton(_ item: ShoppingItem) -> some View {
        Button { editing = item } label: { Label("item.edit", systemImage: "pencil") }
    }

    private func deleteButton(_ item: ShoppingItem) -> some View {
        Button(role: .destructive) { withAnimation { listVM.delete(item) } } label: {
            Label("item.delete", systemImage: "trash")
        }
    }

    /// Cabeçalho de corredor: número da paragem no percurso + categoria.
    func aisleHeader(_ category: ItemCategory, step: Int, count: Int) -> some View {
        HStack(spacing: 8) {
            Text("\(step)")
                .font(.caption2.monospacedDigit().weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(accent)
                .clipShape(Circle())
            Image(systemName: category.icon).font(.caption)
            Text(category.localizedKey)
                .font(.footnote.weight(.semibold))
            Text("(\(count))")
                .font(.footnote)
                .foregroundStyle(Color(.secondaryLabel))
            Spacer()
        }
        .foregroundStyle(Color(.secondaryLabel))
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(Color(.systemGroupedBackground))
    }

    func sectionHeader(_ title: LocalizedStringKey, count: Int) -> some View {
        HStack {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color(.secondaryLabel))
                .textCase(nil)
            Text("(\(count))")
                .font(.footnote)
                .foregroundStyle(Color(.secondaryLabel))
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(Color(.systemGroupedBackground))
    }

    // MARK: Empty state
    var emptyState: some View {
        VStack(spacing: 20) {
            Image(systemName: "cart")
                .font(.system(size: 64))
                .foregroundStyle(accent.opacity(0.35))

            VStack(spacing: 6) {
                Text("home.empty.title")
                    .font(.title3.weight(.semibold))
                Text("home.empty.subtitle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding()
        .padding(.top, 80)
    }
}

// MARK: - Círculo de marcar (lista e catálogo)
struct CheckCircle: View {
    let isOn: Bool
    let color: Color

    var body: some View {
        ZStack {
            Circle().fill(isOn ? color : .clear)
            Circle().strokeBorder(isOn ? color : Color(.systemGray3), lineWidth: 2)
            if isOn {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: 26, height: 26)
    }
}

// MARK: - Item Row
struct ItemRow: View {
    let item: ShoppingItem
    let accentColor: Color
    let onToggle: () -> Void

    /// Mesma cor que a pessoa tem noutros sítios (pelo id; itens antigos só têm o nome).
    private var addedByColor: Color {
        MemberColor.color(for: item.addedBy?.uuidString ?? item.addedByName ?? "")
    }

    /// A linha toda marca o artigo: na loja, com uma mão, um círculo pequeno falha-se.
    var body: some View {
        Button(action: onToggle) { content }
            .buttonStyle(.plain)
            .accessibilityAddTraits(item.isChecked ? .isSelected : [])
    }

    private var content: some View {
        HStack(spacing: 14) {
            CheckCircle(isOn: item.isChecked, color: accentColor)

            // Name + meta
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(.body.weight(.medium))
                    .strikethrough(item.isChecked, color: .secondary)
                    .foregroundStyle(item.isChecked ? .secondary : .primary)

                HStack(spacing: 5) {
                    Image(systemName: item.category.icon).font(.caption2)
                    Text(item.category.localizedKey).font(.caption)
                    if let amount = item.amountText {
                        Text("·").font(.caption).foregroundStyle(.tertiary)
                        Text(amount).font(.caption.weight(.semibold)).foregroundStyle(.primary)
                    }
                }
                .foregroundStyle(.secondary)
            }

            Spacer()

            // Who added it
            if let name = item.addedByName, !name.isEmpty {
                avatarView(name: name, color: addedByColor, size: 28)
                    .accessibilityLabel(Text(verbatim: name))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .contentShape(Rectangle())
    }
}
