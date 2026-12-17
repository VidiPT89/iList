import Supabase
import XCTest
@testable import iList

/// Sincronização: o que se faz sem rede não se perde e chega ao servidor pela ordem certa.
@MainActor
final class SyncTests: XCTestCase {
    private let user = UUID()
    private let household = UUID()
    private var root: URL!
    private let offline = URLError(.notConnectedToInternet)

    override func setUp() async throws {
        root = .temporaryDirectory.appending(path: UUID().uuidString)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: root) }

    private func item(_ name: String, checked: Bool = false) -> ShoppingItem {
        ShoppingItem(id: UUID(), householdId: household, name: name, category: .outros, isChecked: checked)
    }

    private func makeVM(_ backend: MemoryItemBackend, retry: Duration = .seconds(60)) -> ListViewModel {
        ListViewModel(backend: backend, cache: LocalCache(root: root), retryDelay: retry)
    }

    private func open(_ vm: ListViewModel) async {
        vm.open(householdId: household, userId: user)
        await vm.refresh()
    }

    func testAddReachesServerWithSameId() async {
        let backend = MemoryItemBackend()
        let vm = makeVM(backend)
        await open(vm)
        XCTAssertEqual(vm.add(ItemFields(name: "Leite", category: .laticinios, quantity: "2"), addedByName: "Rita"), .added)
        let sent = await vm.flush()
        XCTAssertTrue(sent)
        let remote = await backend.items
        XCTAssertEqual(remote.map(\.id), vm.items.map(\.id))
        XCTAssertEqual(remote.first?.quantity, "2")
    }

    func testOfflineChangesStayVisibleAndAreSentInOrder() async {
        let milk = item("Leite"), bread = item("Pão")
        let backend = MemoryItemBackend(items: [milk, bread])
        let vm = makeVM(backend)
        await open(vm)

        await backend.fail(with: offline)
        vm.add(ItemFields(name: "Ovos", category: .laticinios), addedByName: nil)
        let eggs = vm.items[0]
        vm.setChecked(eggs.id, true)
        vm.setChecked(milk.id, true)
        vm.delete(bread)
        let sent = await vm.flush()
        XCTAssertFalse(sent)
        await vm.fetchItems()

        XCTAssertTrue(vm.isOffline)
        XCTAssertEqual(vm.pendingCount, 4)
        XCTAssertEqual(vm.items.map(\.name), ["Ovos", "Leite"])
        XCTAssertTrue(vm.items.allSatisfy(\.isChecked))

        await backend.fail(with: nil)
        await vm.refresh()
        XCTAssertEqual(vm.pendingCount, 0)
        XCTAssertFalse(vm.isOffline)
        let remote = await backend.items
        XCTAssertEqual(remote.map(\.name), ["Ovos", "Leite"])
        XCTAssertTrue(remote.allSatisfy(\.isChecked))
    }

    func testPendingChangesSurviveRelaunch() async {
        let milk = item("Leite")
        let backend = MemoryItemBackend(items: [milk])
        let first = makeVM(backend)
        await open(first)
        await backend.fail(with: offline)
        first.setChecked(milk.id, true)
        first.add(ItemFields(name: "Pão", category: .padaria), addedByName: nil)
        await first.flush()

        // Arranque sem rede: mostra logo o que havia.
        let second = makeVM(backend)
        second.open(householdId: household, userId: user)
        XCTAssertEqual(second.items.map(\.name), ["Pão", "Leite"])
        XCTAssertEqual(second.items.last?.isChecked, true)

        await backend.fail(with: nil)
        await second.refresh()
        let remote = await backend.items
        XCTAssertEqual(remote.count, 2)
    }

    func testRetriesByItself() async throws {
        let backend = MemoryItemBackend()
        let vm = makeVM(backend, retry: .milliseconds(100))
        await open(vm)
        await backend.fail(with: offline)
        vm.add(ItemFields(name: "Pão", category: .padaria), addedByName: nil)
        await vm.flush()
        await backend.fail(with: nil)
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(vm.pendingCount, 0)
        XCTAssertFalse(vm.isOffline)
    }

    func testRejectedChangeIsUndoneAndDoesNotBlockTheQueue() async {
        let backend = MemoryItemBackend()
        let vm = makeVM(backend)
        await open(vm)
        await backend.fail(with: PostgrestError(code: "42501", message: "row-level security"))
        vm.add(ItemFields(name: "Pão", category: .padaria), addedByName: nil)
        await vm.flush()
        XCTAssertEqual(vm.pendingCount, 0)
        XCTAssertTrue(vm.items.isEmpty)
        XCTAssertNotNil(vm.errorMessage)
    }

    func testFailureKinds() {
        XCTAssertFalse(SyncFailure.isPermanent(offline))
        XCTAssertFalse(SyncFailure.isPermanent(PostgrestError(code: "PGRST301", message: "JWT expired")))
        XCTAssertFalse(SyncFailure.isPermanent(PostgrestError(code: "57014", message: "timeout")))
        XCTAssertTrue(SyncFailure.isPermanent(PostgrestError(code: "23514", message: "check")))
    }

    func testSameItemIsNotRepeated() async {
        let backend = MemoryItemBackend(items: [item("Pão saloio")])
        let vm = makeVM(backend)
        await open(vm)
        XCTAssertEqual(vm.add(ItemFields(name: "pao saloio", category: .padaria, quantity: "3"), addedByName: nil), .alreadyListed)
        XCTAssertEqual(vm.items.count, 1)
        XCTAssertEqual(vm.items[0].quantity, "3")
        XCTAssertEqual(vm.items[0].category, .outros)
    }

    func testItemAlreadyInCartCanBeAddedAgain() async {
        let backend = MemoryItemBackend(items: [item("Leite", checked: true)])
        let vm = makeVM(backend)
        await open(vm)
        XCTAssertEqual(vm.add(ItemFields(name: "Leite", category: .laticinios), addedByName: nil), .added)
    }

    func testUndoDelete() async {
        let milk = item("Leite")
        let backend = MemoryItemBackend(items: [milk])
        let vm = makeVM(backend)
        await open(vm)
        vm.delete(milk)
        XCTAssertTrue(vm.items.isEmpty)
        vm.undoDelete()
        await vm.flush()
        XCTAssertEqual(vm.items.map(\.id), [milk.id])
        let remote = await backend.items
        XCTAssertEqual(remote.map(\.id), [milk.id])
    }

    func testSwitchingListKeepsPendingOfTheOther() async {
        let milk = item("Leite")
        let backend = MemoryItemBackend(items: [milk])
        let vm = makeVM(backend)
        await open(vm)
        await backend.fail(with: offline)
        vm.setChecked(milk.id, true)
        await vm.flush()
        vm.open(householdId: UUID(), userId: user)
        XCTAssertTrue(vm.items.isEmpty)
        await backend.fail(with: nil)
        await vm.refresh()
        let remote = await backend.items
        XCTAssertEqual(remote.first?.isChecked, true)
        XCTAssertTrue(vm.items.isEmpty)
    }

    func testResetForgetsEverything() async {
        let backend = MemoryItemBackend(items: [item("Leite")])
        let vm = makeVM(backend)
        await open(vm)
        vm.reset()
        XCTAssertTrue(vm.items.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path()))
    }

    /// Sessão terminada sem a pessoa pedir: ao voltar a entrar, o que faltava ainda segue.
    func testForcedSignOutKeepsQueue() async {
        let backend = MemoryItemBackend()
        let vm = makeVM(backend)
        await open(vm)
        await backend.fail(with: offline)
        vm.add(ItemFields(name: "Pão", category: .padaria), addedByName: nil)
        await vm.flush()
        vm.reset(keepingPending: true)
        XCTAssertTrue(vm.items.isEmpty)
        await backend.fail(with: nil)
        await open(vm)
        let remote = await backend.items
        XCTAssertEqual(remote.map(\.name), ["Pão"])
    }

    /// O que se envia com outra lista aberta fica na cópia local da lista a que pertence.
    func testSentChangeUpdatesCacheOfClosedList() async {
        let milk = item("Leite")
        let backend = MemoryItemBackend(items: [milk])
        let vm = makeVM(backend)
        await open(vm)
        await backend.fail(with: offline)
        vm.setChecked(milk.id, true)
        await vm.flush()
        vm.open(householdId: UUID(), userId: user)
        await backend.fail(with: nil)
        await vm.refresh()
        await backend.fail(with: offline)
        vm.open(householdId: household, userId: user)
        XCTAssertEqual(vm.items.first?.isChecked, true)
    }

    /// Trocar de lista cancela a tarefa do ecrã a meio de uma leitura; a lista nova carrega na mesma.
    func testSwitchingDuringFetchLoadsTheNewList() async {
        let second = UUID()
        var bread = item("Pão")
        bread.householdId = second
        let backend = SlowBackend(items: [item("Leite"), bread])
        let vm = ListViewModel(backend: backend, cache: LocalCache(root: root), retryDelay: .seconds(60))
        vm.open(householdId: household, userId: user)
        let first = Task { await vm.fetchItems() }
        try? await Task.sleep(for: .milliseconds(50))
        first.cancel()
        vm.open(householdId: second, userId: user)
        await vm.fetchItems()
        XCTAssertEqual(vm.items.map(\.name), ["Pão"])
        XCTAssertFalse(vm.isOffline)
    }

    func testRecoversAfterFailedRead() async throws {
        let backend = MemoryItemBackend()
        let vm = makeVM(backend, retry: .milliseconds(100))
        await backend.fail(with: offline)
        await open(vm)
        XCTAssertTrue(vm.isOffline)
        await backend.replaceItems([item("Leite")])
        await backend.fail(with: nil)
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertFalse(vm.isOffline)
        XCTAssertEqual(vm.items.map(\.name), ["Leite"])
    }

    /// A queda do tempo real marca uma tentativa demorada; uma alteração por enviar não espera por ela.
    func testSlowRetryDoesNotDelayPendingChanges() async throws {
        let backend = MemoryItemBackend()
        let vm = makeVM(backend, retry: .milliseconds(300))
        await open(vm)
        vm.scheduleRetry(slow: true)
        await backend.fail(with: offline)
        vm.add(ItemFields(name: "Pão", category: .padaria), addedByName: nil)
        await vm.flush()
        await backend.fail(with: nil)
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(vm.pendingCount, 0)
    }

    func testCloseForgetsListSoShortcutsDoNotUseIt() async {
        let vm = makeVM(MemoryItemBackend(items: [item("Leite")]))
        await open(vm)
        vm.close()
        XCTAssertNil(vm.householdId)
        XCTAssertTrue(vm.items.isEmpty)
    }

    func testClearingQuantitySendsNull() throws {
        let data = try JSONEncoder().encode(ItemFields(name: "Leite", category: .laticinios))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertTrue(json["quantity"] is NSNull)
        XCTAssertTrue(json["unit"] is NSNull)
        XCTAssertEqual(json["category"] as? String, "Laticínios")
    }

    func testInsertPayloadMatchesTableColumns() throws {
        let data = try JSONEncoder().encode(ItemInsert(item("Leite")))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertTrue(Set(json.keys).isSubset(of: ["id", "household_id", "name", "category", "quantity", "unit",
                                                   "is_checked", "added_by_name"]))
        XCTAssertNotNil(json["id"])
    }
}

/// Servidor lento que, como o URLSession, falha se a tarefa for cancelada.
private struct SlowBackend: ItemBackend {
    let items: [ShoppingItem]
    func fetchItems(householdId: UUID) async throws -> [ShoppingItem] {
        try await Task.sleep(for: .milliseconds(200))
        return items.filter { $0.householdId == householdId }
    }
    func send(_ change: PendingChange) async throws {}
}
