import SwiftUI

struct CatalogView: View {
    @ObservedObject var listVM: ListViewModel
    let accentColor: Color
    let userName: String
    @Environment(\.dismiss) var dismiss

    @State private var searchText = ""
    @State private var expandedCategories: Set<ItemCategory> = []
    @State private var pendingItem: CatalogItem?

    // Filtered catalog grouped by category
    private var filtered: [ItemCategory: [CatalogItem]] {
        Dictionary(grouping: CatalogData.search(searchText), by: \.category)
    }

    private var isSearching: Bool { !searchText.trimmingCharacters(in: .whitespaces).isEmpty }

    /// Ao pesquisar, os resultados aparecem sempre abertos.
    private func isExpanded(_ cat: ItemCategory) -> Bool { isSearching || expandedCategories.contains(cat) }

    private var totalSelected: Int {
        listVM.items.filter { !$0.isChecked }.count
    }

    var body: some View {
        let filtered = filtered
        NavigationStack {
            VStack(spacing: 0) {
                // Search bar
                searchBar

                Divider()

                if filtered.isEmpty {
                    emptySearch
                } else {
                    catalogList(filtered)
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("catalog.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("catalog.close") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if totalSelected > 0 {
                        Text(String(format: L("catalog.selectedCount"), totalSelected))
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(accentColor.opacity(0.15))
                            .foregroundStyle(accentColor)
                            .clipShape(Capsule())
                    }
                }
            }
            .sheet(item: $pendingItem) { item in
                CatalogQuantitySheet(item: item, accentColor: accentColor) { qty, unit in
                    listVM.add(ItemFields(name: item.displayName, category: item.category,
                                          quantity: qty, unit: unit?.rawValue),
                               addedByName: userName)
                }
                .presentationDetents([.height(360)])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(24)
            }
        }
    }

    // MARK: Search bar
    var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .font(.system(size: 15))

            TextField("catalog.search", text: $searchText)
                .autocorrectionDisabled()

            if !searchText.isEmpty {
                Button { searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .accessibilityLabel(Text("catalog.clear"))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color(.secondarySystemGroupedBackground))
    }

    // MARK: Main list
    func catalogList(_ filtered: [ItemCategory: [CatalogItem]]) -> some View {
        let listed = Set(listVM.items.filter { !$0.isChecked }.map { Restock.key($0.name) })
        return ScrollView {
            LazyVStack(spacing: 12, pinnedViews: .sectionHeaders) {
                ForEach(ItemCategory.allCases, id: \.self) { cat in
                    if let catItems = filtered[cat] {
                        Section {
                            if isExpanded(cat) {
                                VStack(spacing: 0) {
                                    ForEach(catItems) { item in
                                        CatalogRow(
                                            item: item,
                                            isInList: listed.contains(Restock.key(item.name))
                                                || listed.contains(Restock.key(item.englishName)),
                                            accentColor: accentColor
                                        ) {
                                            toggle(item)
                                        }

                                        if item != catItems.last {
                                            Divider().padding(.leading, 52)
                                        }
                                    }
                                }
                                .background(Color(.secondarySystemGroupedBackground))
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                                .padding(.horizontal, 16)
                            }
                        } header: {
                            categoryHeader(cat)
                        }
                    }
                }
                Spacer().frame(height: 20)
            }
            .padding(.top, 4)
        }
    }

    // MARK: Category header
    func categoryHeader(_ cat: ItemCategory) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                if expandedCategories.contains(cat) {
                    expandedCategories.remove(cat)
                } else {
                    expandedCategories.insert(cat)
                }
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: cat.icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(accentColor)
                    .frame(width: 28, height: 28)
                    .background(accentColor.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 7))

                Text(cat.localizedKey)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)

                Spacer()

                // Count of items in list for this category
                let inList = listVM.items.filter { $0.category == cat && !$0.isChecked }.count
                if inList > 0 {
                    Text("\(inList)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .frame(minWidth: 20, minHeight: 20)
                        .background(accentColor, in: Capsule())
                }

                Image(systemName: isExpanded(cat)
                      ? "chevron.up" : "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(.systemGroupedBackground))
        }
        .buttonStyle(.plain)
        .disabled(isSearching)
    }

    // MARK: Empty search
    var emptySearch: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "magnifyingglass")
                .font(.system(size: 48))
                .foregroundStyle(accentColor.opacity(0.4))
            Text(String(format: L("catalog.noResults"), searchText))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
        }
        .padding()
    }

    // MARK: Logic
    private func toggle(_ item: CatalogItem) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if let listed = listVM.unchecked(named: [item.name, item.englishName]) {
            listVM.delete(listed)
        } else {
            pendingItem = item   // mostra o sheet de quantidade
        }
    }
}

// MARK: - Catalog Quantity Sheet
struct CatalogQuantitySheet: View {
    let item: CatalogItem
    let accentColor: Color
    let onAdd: (String, ItemUnit?) -> Void

    @Environment(\.dismiss) var dismiss
    @State private var quantity = 1
    @State private var selectedUnit: ItemUnit?

    private let units: [ItemUnit?] = [nil] + ItemUnit.allCases

    var body: some View {
        VStack(spacing: 0) {

            // Item header
            HStack(spacing: 14) {
                Image(systemName: item.category.icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(accentColor)
                    .frame(width: 38, height: 38)
                    .background(accentColor.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.displayName)
                        .font(.headline)
                    Text(item.category.localizedKey)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.top, 28)
            .padding(.bottom, 24)

            // Quantity stepper
            HStack(spacing: 36) {
                Button {
                    if quantity > 1 {
                        quantity -= 1
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(quantity > 1 ? accentColor : Color(.systemGray3))
                        .frame(width: 48, height: 48)
                        .background(Color(.systemGray6))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)

                Text("\(quantity)")
                    .font(.system(size: 52, weight: .bold, design: .rounded))
                    .frame(minWidth: 60)
                    .multilineTextAlignment(.center)
                    .contentTransition(.numericText())
                    .animation(.spring(response: 0.2), value: quantity)

                Button {
                    quantity += 1
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(accentColor)
                        .frame(width: 48, height: 48)
                        .background(Color(.systemGray6))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }
            .padding(.bottom, 22)

            // Unit picker
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(units, id: \.self) { unit in
                        Button {
                            selectedUnit = unit
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        } label: {
                            Text(unit?.label ?? L("unit.piece"))
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 18)
                                .padding(.vertical, 8)
                                .background(selectedUnit == unit ? accentColor : Color(.systemGray5))
                                .foregroundStyle(selectedUnit == unit ? .white : .secondary)
                                .clipShape(Capsule())
                                .animation(.easeInOut(duration: 0.15), value: selectedUnit)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 24)
            }
            .padding(.bottom, 22)

            // Add button
            Button {
                onAdd("\(quantity)", selectedUnit)
                dismiss()
            } label: {
                Text("catalog.addToList")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(accentColor)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 24)
        }
        .background(Color(.systemGroupedBackground))
    }
}

// MARK: - Catalog Row
struct CatalogRow: View {
    let item: CatalogItem
    let isInList: Bool
    let accentColor: Color
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 14) {
                CheckCircle(isOn: isInList, color: accentColor)
                .animation(.spring(response: 0.25, dampingFraction: 0.7), value: isInList)

                Text(item.displayName)
                    .font(.body)
                    .foregroundStyle(isInList ? accentColor : .primary)
                    .animation(.easeInOut(duration: 0.15), value: isInList)

                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isInList ? .isSelected : [])
    }
}
