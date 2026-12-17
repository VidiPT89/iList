import Foundation
import Supabase

/// Avisa quando outra pessoa altera a lista.
///
/// Duas limitações a contornar:
/// - o Supabase não envia os `DELETE` a quem filtra por lista, por isso quem altera também manda
///   um aviso (broadcast, sem dados) no mesmo canal;
/// - quando a ligação cai, o SDK continua a dar o canal como subscrito e não volta a entrar nele.
///   Por isso vigia-se a ligação e, se ela cair, o canal é refeito de raiz.
@MainActor
final class RealtimeSync {
    struct Handlers {
        /// Mudaram artigos.
        var onItems: @MainActor () -> Void
        /// Mudaram lojas ou compras (e talvez artigos).
        var onShop: @MainActor () -> Void
        /// A ligação caiu ou não se conseguiu abrir.
        var onDrop: @MainActor () -> Void
    }

    private static let itemsEvent = "changed"
    private static let shopEvent = "shop"

    private var channel: RealtimeChannelV2?
    private var householdId: UUID?
    /// Lista pretendida. Pode estar à frente de `householdId` enquanto se fecha o canal anterior.
    private var wantedId: UUID?
    private var isStale = false
    private var listeners: [Task<Void, Never>] = []
    /// Abrir e fechar correm um de cada vez: fechar um canal morto pode demorar 10 segundos.
    private var work: Task<Void, Never>?
    private var client: RealtimeClientV2 { SupabaseService.shared.client.realtimeV2 }

    /// Pede a ligação sem esperar por ela. Não faz nada se já estiver boa.
    func connect(householdId: UUID, handlers: Handlers) {
        wantedId = householdId
        enqueue { [weak self] in await self?.open(householdId, handlers) }
    }

    func disconnect() {
        wantedId = nil
        enqueue { [weak self] in
            guard let self, self.wantedId == nil else { return }
            await self.close()
        }
    }

    func notifyItemsChanged() async { await notify(Self.itemsEvent) }
    func notifyShopChanged() async { await notify(Self.shopEvent) }

    private func notify(_ event: String) async {
        guard !isStale, let channel, channel.status == .subscribed else { return }
        await channel.broadcast(event: event, message: [:])
    }

    private func enqueue(_ operation: @escaping @MainActor () async -> Void) {
        let previous = work
        work = Task {
            await previous?.value
            await operation()
        }
    }

    private func open(_ id: UUID, _ handlers: Handlers) async {
        guard wantedId == id else { return }
        if householdId == id, !isStale, channel?.status == .subscribed { return }
        let isReconnection = householdId == id
        await close()
        guard wantedId == id else { return }

        let channel = client.channel("shopping:\(id.uuidString)")
        self.channel = channel
        householdId = id
        let rows = channel.postgresChange(AnyAction.self, schema: "public", table: "shopping_items",
                                          filter: .eq("household_id", value: id))
        let items = channel.broadcastStream(event: Self.itemsEvent)
        let shop = channel.broadcastStream(event: Self.shopEvent)
        listeners = [
            Task { for await _ in rows { handlers.onItems() } },
            Task { for await _ in items { handlers.onItems() } },
            Task { for await _ in shop { handlers.onShop() } }
        ]
        do {
            try await channel.subscribeWithError()
        } catch {
            print("[iList] realtime falhou: \(error)")
            isStale = true
            handlers.onDrop()
            return
        }
        listeners.append(Task { [weak self, client] in
            for await status in client.statusChange where status != .connected {
                guard let self, !Task.isCancelled else { return }
                self.isStale = true
                handlers.onDrop()
                return
            }
        })
        // O que mudou enquanto não havia ligação não é reenviado.
        if isReconnection { handlers.onShop() }
    }

    private func close() async {
        listeners.forEach { $0.cancel() }
        listeners = []
        householdId = nil
        isStale = false
        if let old = channel {
            channel = nil
            await client.removeChannel(old)
        }
    }
}
