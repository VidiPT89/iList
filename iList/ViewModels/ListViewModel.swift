import Foundation
import Network
import WidgetKit

/// Artigos da lista ativa. Cada alteração aparece logo, fica guardada no telemóvel e vai para
/// o servidor assim que houver rede.
@MainActor
final class ListViewModel: ObservableObject {
    /// Partilhado com os atalhos da Siri e o widget, que correm sem interface.
    static let shared = ListViewModel(backend: AppConfig.defaultItemBackend,
                                      realtime: AppConfig.isDemo ? nil : RealtimeSync(),
                                      cache: AppConfig.defaultCache)

    enum AddResult: Equatable { case added, alreadyListed }

    @Published private(set) var items: [ShoppingItem] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isOffline = false
    @Published private(set) var pendingCount = 0
    /// O servidor recusou uma alteração e ela foi desfeita.
    @Published var errorMessage: String?
    /// Último artigo apagado, para o poder repor.
    @Published private(set) var lastDeleted: ShoppingItem?

    /// Chamado quando outra pessoa altera a lista (compras e lojas também podem ter mudado).
    var onRemoteChange: (@MainActor () async -> Void)?

    private(set) var householdId: UUID?
    private(set) var userId: UUID?

    private let backend: ItemBackend
    private let realtime: RealtimeSync?
    private let cache: LocalCache
    private let retryDelay: Duration

    /// Último estado confirmado pelo servidor. `items` é isto mais o que está em `pending`.
    private var serverItems: [ShoppingItem] = []
    private var pending: [PendingChange] = []
    /// Sobe a cada alteração aceite: uma leitura começada antes já vem desatualizada.
    private var acceptedChanges = 0
    private var fetchTask: Task<Void, Never>?
    private var needsRefetch = false
    private var remoteTask: Task<Void, Never>?
    private var flushTask: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private var retryIsSlow = false
    private var pathMonitor: NWPathMonitor?
    private var hadNetwork = true

    init(backend: ItemBackend, realtime: RealtimeSync? = nil, cache: LocalCache = LocalCache(),
         retryDelay: Duration = .seconds(15)) {
        self.backend = backend
        self.realtime = realtime
        self.cache = cache
        self.retryDelay = retryDelay
    }

    // MARK: - Abrir / fechar
    /// Mostra a cópia local da lista. Não usa a rede.
    func open(householdId: UUID, userId: UUID) {
        if self.userId != userId {
            self.userId = userId
            pending = cache.load([PendingChange].self, Self.pendingFile, user: userId) ?? []
        }
        if self.householdId != householdId {
            self.householdId = householdId
            lastDeleted = nil
            serverItems = cache.load([ShoppingItem].self, itemsFile(householdId), user: userId) ?? []
        }
        rebuild()
    }

    func load(householdId: UUID, userId: UUID) async {
        open(householdId: householdId, userId: userId)
        startPathMonitor()
        await refresh()
    }

    /// Para os atalhos e o widget: usa a conta e a lista da última utilização.
    func openLastUsed() -> Bool {
        if householdId != nil { return true }
        guard let user = ActiveAccount.userId, let household = ActiveAccount.householdId else { return false }
        open(householdId: household, userId: user)
        return true
    }

    /// Envia o que está por enviar, confirma a ligação em tempo real e vai buscar a lista.
    func refresh() async {
        guard let hId = householdId else { return }
        await flush()
        await fetchItems()
        guard hId == householdId else { return }
        realtime?.connect(householdId: hId, handlers: .init(
            onItems: { [weak self] in self?.remoteItemsChanged() },
            onShop: { [weak self] in
                self?.remoteItemsChanged()
                Task { await self?.onRemoteChange?() }
            },
            onDrop: { [weak self] in self?.scheduleRetry(slow: true) }
        ))
    }

    /// Sem lista ativa (saiu da última). O que é de outras listas e está por enviar continua na fila.
    func close() {
        householdId = nil
        serverItems = []
        lastDeleted = nil
        rebuild()
        realtime?.disconnect()
    }

    /// Fim de sessão: esquece tudo o que é desta conta. Se a sessão acabou sem a pessoa pedir,
    /// `keepingPending` guarda o que falta enviar para quando ela voltar a entrar.
    func reset(keepingPending: Bool = false) {
        pathMonitor?.cancel()
        pathMonitor = nil
        retryTask?.cancel()
        retryTask = nil
        remoteTask?.cancel()
        if keepingPending, let userId {
            cache.clear(user: userId, keeping: Self.pendingFile)
        } else if !keepingPending {
            cache.clear()
        }
        userId = nil
        pending = []
        isOffline = false
        close()
    }

    // MARK: - Ler do servidor
    /// Corre numa tarefa própria: se quem pediu for cancelado (por exemplo, ao trocar de lista),
    /// a leitura continua e serve os outros que estão à espera.
    func fetchItems() async {
        if let running = fetchTask {
            needsRefetch = true
            await running.value
            return
        }
        let task = Task { await runFetch() }
        fetchTask = task
        await task.value
    }

    private func runFetch() async {
        isLoading = true
        defer { isLoading = false; fetchTask = nil }
        repeat {
            needsRefetch = false
            guard let hId = householdId else { return }
            let mark = acceptedChanges
            do {
                let fetched = try await backend.fetchItems(householdId: hId)
                guard hId == householdId, mark == acceptedChanges else {
                    needsRefetch = true
                    continue
                }
                serverItems = fetched
                isOffline = false
                rebuild()
            } catch {
                guard hId == householdId else { continue }
                print("[iList] fetchItems falhou: \(error)")
                isOffline = true
                scheduleRetry()
            }
        } while needsRefetch
    }

    /// Para os atalhos: com rede fraca, responde com o que está guardado.
    func fetchItems(upTo limit: Duration) async {
        var finished = false
        Task { await fetchItems(); finished = true }
        let deadline = ContinuousClock.now + limit
        while !finished, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    /// Junta vários avisos seguidos (alguém a marcar artigos na loja) numa só leitura.
    private func remoteItemsChanged() {
        remoteTask?.cancel()
        remoteTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await self?.fetchItems()
        }
    }

    // MARK: - Alterações
    /// Junta um artigo. Se já estiver por comprar, atualiza a quantidade em vez de o repetir.
    @discardableResult
    func add(_ fields: ItemFields, addedByName: String?) -> AddResult {
        guard let hId = householdId else { return .alreadyListed }
        if let existing = unchecked(named: [fields.name]) {
            if let quantity = fields.quantity {
                var updated = existing.fields
                updated.quantity = quantity
                updated.unit = fields.unit
                update(existing, to: updated)
            }
            return .alreadyListed
        }
        let item = ShoppingItem(id: UUID(), householdId: hId, name: fields.name, category: fields.category,
                                quantity: fields.quantity, unit: fields.unit, isChecked: false,
                                addedBy: userId, addedByName: addedByName, createdAt: Date())
        enqueue(.insert(item), item: item.id)
        return .added
    }

    /// Artigo por comprar com um destes nomes (sem ligar a maiúsculas nem acentos).
    func unchecked(named names: [String]) -> ShoppingItem? {
        let keys = Set(names.map(Restock.key))
        return items.first { !$0.isChecked && keys.contains(Restock.key($0.name)) }
    }

    func update(_ item: ShoppingItem, to fields: ItemFields) {
        guard fields != item.fields else { return }
        enqueue(.update(fields), item: item.id)
    }

    func setChecked(_ itemId: UUID, _ checked: Bool) {
        guard let item = items.first(where: { $0.id == itemId }), item.isChecked != checked else { return }
        enqueue(.setChecked(checked), item: itemId)
    }

    func delete(_ item: ShoppingItem) {
        guard items.contains(where: { $0.id == item.id }) else { return }
        enqueue(.delete, item: item.id)
        lastDeleted = item
    }

    func undoDelete() {
        guard var item = lastDeleted else { return }
        lastDeleted = nil
        item.addedBy = userId
        enqueue(.insert(item), item: item.id)
    }

    func dismissUndo() { lastDeleted = nil }

    private func enqueue(_ kind: PendingChange.Kind, item: UUID) {
        guard let hId = householdId else { return }
        pending.append(PendingChange(itemId: item, householdId: hId, kind: kind))
        savePending()
        rebuild()
        Task { await flush() }
    }

    // MARK: - Enviar
    /// Envia a fila pela ordem. Devolve `true` se não ficou nada por enviar.
    @discardableResult
    func flush() async -> Bool {
        while let running = flushTask { await running.value }
        guard !pending.isEmpty else { return true }
        let task = Task {
            await sendPending()
            flushTask = nil
        }
        flushTask = task
        await task.value
        return pending.isEmpty
    }

    /// Para os atalhos, que têm poucos segundos: o que não for a tempo fica na fila.
    func flush(upTo limit: Duration) async {
        Task { await flush() }
        let deadline = ContinuousClock.now + limit
        while !pending.isEmpty, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
            if flushTask == nil { break }
        }
    }

    private func sendPending() async {
        var sent = 0
        var rejected = false
        while let change = pending.first {
            do {
                try await backend.send(change)
                // A sessão pode ter terminado enquanto se esperava.
                guard pending.first?.id == change.id else { return }
                confirm(change)
                acceptedChanges += 1
                sent += 1
            } catch {
                guard pending.first?.id == change.id else { return }
                print("[iList] envio falhou: \(error)")
                guard SyncFailure.isPermanent(error) else {
                    isOffline = true
                    scheduleRetry()
                    break
                }
                rejected = true
            }
            pending.removeFirst()
            savePending()
            rebuild()
        }
        if rejected { errorMessage = L("error.rejected") }
        if sent > 0 { await realtime?.notifyItemsChanged() }
        // Voltou a haver rede: falta ver o que os outros fizeram entretanto.
        if rejected || (pending.isEmpty && isOffline) { await fetchItems() }
    }

    /// O servidor aceitou: passa a fazer parte do estado confirmado dessa lista, aberta ou não.
    private func confirm(_ change: PendingChange) {
        if change.householdId == householdId {
            serverItems = serverItems.applying([change])
        } else if let userId {
            let file = itemsFile(change.householdId)
            if let saved = cache.load([ShoppingItem].self, file, user: userId) {
                cache.save(saved.applying([change]), file, user: userId)
            }
        }
    }

    /// Avisa os outros de mudanças em lojas e compras, que não passam pela fila.
    func announceShopChange() async { await realtime?.notifyShopChanged() }

    /// `slow`: a lista funciona, só falta o tempo real. Não vale a pena insistir tanto.
    func scheduleRetry(slow: Bool = false) {
        guard userId != nil else { return }
        // Ao cair a rede, o tempo real é o primeiro a dar por isso: a espera longa dele não pode
        // atrasar o envio das alterações.
        if retryTask != nil {
            guard retryIsSlow, !slow else { return }
            retryTask?.cancel()
        }
        retryIsSlow = slow
        let delay = slow ? retryDelay * 4 : retryDelay
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.retryTask = nil
            await self?.refresh()
        }
    }

    /// Ao voltar a rede, envia e atualiza sem a pessoa ter de fazer nada.
    private func startPathMonitor() {
        guard pathMonitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let hasNetwork = path.status == .satisfied
            Task { @MainActor in
                guard let self else { return }
                let isBack = hasNetwork && (!self.hadNetwork || self.isOffline)
                self.hadNetwork = hasNetwork
                if isBack { await self.refresh() }
            }
        }
        monitor.start(queue: .global(qos: .utility))
        pathMonitor = monitor
    }

    // MARK: - Estado
    private static let pendingFile = "pending"

    private func itemsFile(_ householdId: UUID) -> String { "items-\(householdId.uuidString)" }

    private func savePending() {
        if let userId { cache.save(pending, Self.pendingFile, user: userId) }
    }

    private func rebuild() {
        let mine = pending.filter { $0.householdId == householdId }
        let updated = serverItems.applying(mine)
        if updated != items { items = updated }
        pendingCount = pending.count
        if let userId, let householdId { cache.save(serverItems, itemsFile(householdId), user: userId) }
        syncWidget()
    }

    /// Escreve os artigos por comprar no App Group e pede à WidgetKit para atualizar o widget.
    private func syncWidget() {
        guard householdId != nil else { return }
        let unchecked = items.filter { !$0.isChecked }
        let snapshot = WidgetSnapshot(
            items: unchecked.prefix(8).map { WidgetShoppingItem(id: $0.id, name: $0.name, icon: $0.category.icon) },
            totalCount: unchecked.count,
            language: AppLanguage.current
        )
        snapshot.saveIfChanged()
    }
}
