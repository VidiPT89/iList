import Foundation

extension AppConfig {
    /// Dados de exemplo em memória, sem conta nem rede (argumento `-demo`). Só em Debug.
    static var isDemo: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-demo")
        #else
        false
        #endif
    }

    static var defaultItemBackend: ItemBackend {
        #if DEBUG
        if isDemo { return MemoryItemBackend(items: DemoData.items) }
        #endif
        return SupabaseItemBackend()
    }

    /// O modo de demonstração não toca nos dados guardados da conta.
    static var defaultCache: LocalCache {
        isDemo ? LocalCache(root: .temporaryDirectory.appending(path: "demo-\(UUID().uuidString)")) : LocalCache()
    }
}

#if DEBUG
/// Servidor em memória: testes e modo de demonstração.
actor MemoryItemBackend: ItemBackend {
    private(set) var items: [ShoppingItem]
    private(set) var sentCount = 0
    private var failure: Error?

    init(items: [ShoppingItem] = []) { self.items = items }

    /// Faz falhar tudo até se passar `nil` (por exemplo, simular falta de rede).
    func fail(with error: Error?) { failure = error }
    func replaceItems(_ new: [ShoppingItem]) { items = new }

    func fetchItems(householdId: UUID) async throws -> [ShoppingItem] {
        if let failure { throw failure }
        return items.filter { $0.householdId == householdId }
    }

    func send(_ change: PendingChange) async throws {
        if let failure { throw failure }
        items = items.applying([change])
        sentCount += 1
    }
}

enum DemoData {
    static let me = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!
    static let other = UUID(uuidString: "00000000-0000-0000-0000-0000000000B2")!
    static let household = Household(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000C3")!,
                                     name: "Casa", inviteCode: "DEMX2345")
    static let members = [
        HouseholdMember(userId: me, name: "Rita", role: "owner"),
        HouseholdMember(userId: other, name: "Tiago", role: "member")
    ]
    static let store = Store(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000D4")!,
                             householdId: household.id, name: "Mercado",
                             categoryOrder: ["Vegetais & Fruta", "Padaria", "Laticínios"])

    static let items: [ShoppingItem] = [
        item("Leite meio-gordo", .laticinios, "6", "L", by: other),
        item("Banana", .vegetaisFruta, "1", "kg", by: me),
        item("Tomate", .vegetaisFruta, nil, nil, by: other),
        item("Pão saloio", .padaria, "1", nil, by: me),
        item("Detergente loiça", .limpeza, nil, nil, by: other),
        item("Café moído", .bebidas, "2", "pct.", by: me, checked: true)
    ]

    static let trips: [Trip] = [
        trip(store: "Mercado", cents: 4235, by: members[0], count: 14, daysAgo: 3),
        trip(store: "Mercado", cents: 1890, by: members[1], count: 1, daysAgo: 9)
    ]

    static let purchases: [Purchase] = [1, 2, 3, 4].map {
        Purchase(name: "Ovos M", category: ItemCategory.laticinios.rawValue, purchasedAt: daysAgo($0 * 8))
    }

    private static func daysAgo(_ days: Int) -> Date { Date().addingTimeInterval(-86_400 * Double(days)) }

    private static func item(_ name: String, _ category: ItemCategory, _ quantity: String?, _ unit: String?,
                             by user: UUID, checked: Bool = false) -> ShoppingItem {
        ShoppingItem(id: UUID(), householdId: household.id, name: name, category: category, quantity: quantity,
                     unit: unit, isChecked: checked, addedBy: user,
                     addedByName: members.first { $0.userId == user }?.name, createdAt: Date())
    }

    private static func trip(store: String, cents: Int, by: HouseholdMember, count: Int, daysAgo days: Int) -> Trip {
        Trip(id: UUID(), storeName: store, totalCents: cents, paidBy: by.userId, paidByName: by.name,
             itemCount: count, settled: false, finishedAt: daysAgo(days))
    }
}
#endif
