import Foundation

/// Alteração feita no telemóvel que ainda não foi confirmada pelo servidor.
struct PendingChange: Codable, Equatable, Identifiable {
    enum Kind: Codable, Equatable {
        case insert(ShoppingItem)
        case update(ItemFields)
        case setChecked(Bool)
        case delete
    }

    let id: UUID
    let itemId: UUID
    let householdId: UUID
    let kind: Kind

    init(itemId: UUID, householdId: UUID, kind: Kind) {
        id = UUID()
        self.itemId = itemId
        self.householdId = householdId
        self.kind = kind
    }
}

/// Campos que se podem editar num artigo já existente.
struct ItemFields: Codable, Equatable {
    var name: String
    var category: ItemCategory
    var quantity: String?
    var unit: String?

    enum CodingKeys: String, CodingKey { case name, category, quantity, unit }

    /// Escreve `null` explícito: sem isto, apagar a quantidade não chegava ao servidor.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(category, forKey: .category)
        try c.encode(quantity, forKey: .quantity)
        try c.encode(unit, forKey: .unit)
    }
}

extension Array where Element == ShoppingItem {
    /// Lista do servidor com as alterações locais por cima, pela ordem em que foram feitas.
    func applying(_ changes: [PendingChange]) -> [ShoppingItem] {
        var result = self
        for change in changes {
            let index = result.firstIndex { $0.id == change.itemId }
            switch change.kind {
            case .insert(let item):
                if index == nil { result.insert(item, at: 0) }
            case .update(let fields):
                guard let index else { continue }
                result[index].name = fields.name
                result[index].category = fields.category
                result[index].quantity = fields.quantity
                result[index].unit = fields.unit
            case .setChecked(let checked):
                if let index { result[index].isChecked = checked }
            case .delete:
                if let index { result.remove(at: index) }
            }
        }
        return result
    }
}
