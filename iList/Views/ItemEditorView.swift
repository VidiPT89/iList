import SwiftUI

/// Editar um artigo da lista: nome, categoria e quantidade.
struct ItemEditorView: View {
    let onSave: (ItemFields) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var category: ItemCategory
    @State private var quantity: String
    @State private var unit: ItemUnit?

    init(item: ShoppingItem, onSave: @escaping (ItemFields) -> Void) {
        self.onSave = onSave
        _name = State(initialValue: item.name)
        _category = State(initialValue: item.category)
        _quantity = State(initialValue: item.quantity ?? "")
        _unit = State(initialValue: item.unit.flatMap(ItemUnit.parse))
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section("item.product") {
                    TextField("item.product.placeholder", text: $name)
                        .accessibilityIdentifier("editor.name")
                }

                Section("item.category") {
                    Picker("item.category", selection: $category) {
                        ForEach(ItemCategory.allCases, id: \.self) { cat in
                            Label(cat.localizedKey, systemImage: cat.icon).tag(cat)
                        }
                    }
                    .pickerStyle(.navigationLink)
                }

                Section("item.quantity") {
                    TextField("item.quantity.placeholder", text: $quantity)
                        .keyboardType(.decimalPad)
                        .accessibilityIdentifier("editor.quantity")
                    Picker("item.unit", selection: $unit) {
                        Text("unit.piece").tag(ItemUnit?.none)
                        ForEach(ItemUnit.allCases) { Text($0.label).tag(ItemUnit?.some($0)) }
                    }
                }
            }
            .navigationTitle("item.edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.save") {
                        let amount = quantity.trimmingCharacters(in: .whitespaces)
                        onSave(ItemFields(name: trimmedName, category: category,
                                          quantity: amount.isEmpty ? nil : amount,
                                          unit: amount.isEmpty ? nil : unit?.rawValue))
                        dismiss()
                    }
                    .disabled(trimmedName.isEmpty)
                    .fontWeight(.semibold)
                }
            }
        }
    }
}
