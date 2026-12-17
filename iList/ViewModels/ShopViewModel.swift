import Foundation
import Supabase

/// Lojas, compras terminadas e histórico da lista ativa.
@MainActor
final class ShopViewModel: ObservableObject {
    @Published private(set) var stores: [Store] = []
    @Published private(set) var trips: [Trip] = []
    @Published private(set) var purchases: [Purchase] = [] {
        didSet { habits = Restock.categories(from: purchases) }
    }
    /// Categoria em que a casa costuma pôr cada artigo.
    private(set) var habits: [String: ItemCategory] = [:]
    @Published private(set) var selectedStoreId: UUID?
    @Published var errorMessage: String?

    private var supabase: SupabaseClient { SupabaseService.shared.client }
    private(set) var householdId: UUID?
    private var userId: UUID?
    private let cache = LocalCache()

    var selectedStore: Store? { stores.first { $0.id == selectedStoreId } }

    private func storeKey(_ hId: UUID) -> String { "selectedStore.\(hId.uuidString)" }

    func selectStore(_ id: UUID?) {
        selectedStoreId = id
        if let hId = householdId { UserDefaults.standard.set(id?.uuidString, forKey: storeKey(hId)) }
    }

    /// Mostra primeiro o que está guardado (o percurso da loja faz falta mesmo sem rede) e depois atualiza.
    func load(householdId: UUID, userId: UUID) async {
        if self.householdId != householdId || self.userId != userId {
            self.householdId = householdId
            self.userId = userId
            let saved = cache.load(CachedShop.self, cacheFile(householdId), user: userId) ?? CachedShop()
            stores = saved.stores
            trips = saved.trips
            purchases = saved.purchases
            restoreSelectedStore()
        }
        await refresh()
    }

    func refresh() async {
        #if DEBUG
        if AppConfig.isDemo { loadDemo(); return }
        #endif
        async let s: Void = fetchStores()
        async let t: Void = fetchTrips()
        async let p: Void = fetchPurchases()
        _ = await (s, t, p)
        restoreSelectedStore()
    }

    private func restoreSelectedStore() {
        guard let hId = householdId else { return }
        let saved = UserDefaults.standard.string(forKey: storeKey(hId))
        let id = stores.first { $0.id.uuidString == saved }?.id
        if id != selectedStoreId { selectedStoreId = id }
    }

    private func cacheFile(_ hId: UUID) -> String { "shop-\(hId.uuidString)" }

    private func saveToCache() {
        guard let hId = householdId, let userId, !AppConfig.isDemo else { return }
        cache.save(CachedShop(stores: stores, trips: trips, purchases: purchases), cacheFile(hId), user: userId)
    }

    #if DEBUG
    private func loadDemo() {
        guard stores.isEmpty, trips.isEmpty else { return }
        stores = [DemoData.store]
        trips = DemoData.trips
        purchases = DemoData.purchases
    }

    private func finishDemoTrip(storeName: String?, totalCents: Int?, paidBy: UUID?) {
        let list = ListViewModel.shared
        let bought = list.items.filter(\.isChecked)
        trips.insert(Trip(id: UUID(), storeName: storeName, totalCents: totalCents, paidBy: paidBy,
                          paidByName: DemoData.members.first { $0.userId == paidBy }?.name,
                          itemCount: bought.count, settled: false, finishedAt: Date()), at: 0)
        bought.forEach { list.delete($0) }
        list.dismissUndo()
    }
    #endif

    func fetchStores() async {
        guard let hId = householdId else { return }
        do {
            let loaded: [Store] = try await supabase.from("stores")
                .select("id,household_id,name,category_order")
                .eq("household_id", value: hId.uuidString)
                .order("created_at").execute().value
            guard hId == householdId else { return }
            stores = loaded
            saveToCache()
        } catch {
            print("[iList] fetchStores falhou: \(error)")
        }
    }

    func fetchTrips() async {
        guard let hId = householdId else { return }
        do {
            let loaded: [Trip] = try await supabase.from("trips")
                .select("id,store_name,total_cents,paid_by,paid_by_name,item_count,settled,finished_at")
                .eq("household_id", value: hId.uuidString)
                .order("finished_at", ascending: false)
                .limit(200).execute().value
            guard hId == householdId else { return }
            trips = loaded
            saveToCache()
        } catch {
            print("[iList] fetchTrips falhou: \(error)")
        }
    }

    /// Último ano de compras: chega para perceber o ritmo de cada artigo.
    func fetchPurchases() async {
        guard let hId = householdId else { return }
        let since = Calendar.current.date(byAdding: .day, value: -365, to: Date()) ?? Date()
        do {
            let loaded: [Purchase] = try await supabase.from("purchases")
                .select("name,category,purchased_at")
                .eq("household_id", value: hId.uuidString)
                .gte("purchased_at", value: since.ISO8601Format())
                .order("purchased_at", ascending: false)
                .limit(3000).execute().value
            guard hId == householdId else { return }
            purchases = loaded
            saveToCache()
        } catch {
            print("[iList] fetchPurchases falhou: \(error)")
        }
    }

    // MARK: - Lojas
    func saveStore(id: UUID?, name raw: String, order: [ItemCategory]) async -> Bool {
        guard let hId = householdId else { return false }
        let name = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        guard !name.isEmpty else { return false }
        let store = StoreUpsert(id: id ?? UUID(), householdId: hId, name: name,
                                categoryOrder: order.map(\.rawValue))
        do {
            try await supabase.from("stores").upsert(store).execute()
            await fetchStores()
            if id == nil { selectStore(store.id) }
            await announce()
            return true
        } catch {
            fail(error)
            return false
        }
    }

    func deleteStore(_ store: Store) async {
        do {
            try await supabase.from("stores").delete().eq("id", value: store.id.uuidString).execute()
            stores.removeAll { $0.id == store.id }
            if selectedStoreId == store.id { selectStore(nil) }
            saveToCache()
            await announce()
        } catch {
            fail(error)
        }
    }

    // MARK: - Compras
    /// Guarda a compra e o histórico; os artigos no carrinho saem da lista (no servidor, de uma vez).
    func finishTrip(storeName: String?, totalCents: Int?, paidBy: UUID?) async -> Bool {
        guard let hId = householdId else { return false }
        #if DEBUG
        if AppConfig.isDemo {
            finishDemoTrip(storeName: storeName, totalCents: totalCents, paidBy: paidBy)
            return true
        }
        #endif
        struct Params: Encodable {
            let p_household_id: UUID
            let p_store_name: String?
            let p_total_cents: Int?
            let p_paid_by: UUID?
        }
        do {
            try await supabase.rpc("finish_trip", params: Params(
                p_household_id: hId, p_store_name: storeName,
                p_total_cents: totalCents, p_paid_by: paidBy
            )).execute()
            async let t: Void = fetchTrips()
            async let p: Void = fetchPurchases()
            _ = await (t, p)
            await announce()
            return true
        } catch {
            fail(error)
            return false
        }
    }

    /// Compras com valor ainda por acertar.
    var openTrips: [Trip] { trips.filter { !$0.settled && $0.totalCents != nil } }

    /// Marca como acertadas as compras em aberto que estão à vista: uma que outra pessoa tenha
    /// acabado de registar não entrou nas contas mostradas.
    func settleAll() async {
        let ids = openTrips.map(\.id.uuidString)
        guard !ids.isEmpty else { return }
        do {
            try await supabase.from("trips").update(["settled": true])
                .in("id", values: ids)
                .execute()
            await fetchTrips()
            await announce()
        } catch {
            fail(error)
        }
    }

    func deleteTrip(_ trip: Trip) async {
        do {
            try await supabase.from("trips").delete().eq("id", value: trip.id.uuidString).execute()
            trips.removeAll { $0.id == trip.id }
            saveToCache()
            await fetchPurchases()
            await announce()
        } catch {
            fail(error)
        }
    }

    private func announce() async { await ListViewModel.shared.announceShopChange() }

    func showOffline() { errorMessage = L("error.offline") }

    private func fail(_ error: Error) {
        print("[iList] erro: \(error)")
        errorMessage = error is URLError ? L("error.offline") : L("error.generic")
    }
}

/// Lojas e histórico guardados no telemóvel.
private struct CachedShop: Codable {
    var stores: [Store] = []
    var trips: [Trip] = []
    var purchases: [Purchase] = []
}
