import XCTest
@testable import iList

final class ShopTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let a = HouseholdMember(userId: UUID(), name: "A", role: "owner")
    private let b = HouseholdMember(userId: UUID(), name: "B", role: "member")
    private let c = HouseholdMember(userId: UUID(), name: "C", role: "member")

    private func bought(_ name: String, daysAgo: [Double]) -> [Purchase] {
        daysAgo.map { Purchase(name: name, category: "Laticínios", purchasedAt: now.addingTimeInterval(-$0 * 86_400)) }
    }
    private func trip(_ cents: Int?, _ payer: UUID?, settled: Bool = false) -> Trip {
        Trip(id: UUID(), totalCents: cents, paidBy: payer, itemCount: 1, settled: settled, finishedAt: now)
    }

    /// O servidor só encontra `finish_trip` com os quatro parâmetros, mesmo vazios.
    func testFinishTripSendsEmptyFieldsAsNull() throws {
        let params = FinishTripParams(householdId: UUID(), storeName: nil, totalCents: nil, paidBy: nil)
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(params)) as? [String: Any]
        XCTAssertEqual(json?.count, 4)
        XCTAssertTrue(json?["p_store_name"] is NSNull)
    }

    func testRestock() {
        let due = Restock.suggestions(from: bought("Leite", daysAgo: [7, 14, 21]), excluding: [], now: now)
        XCTAssertEqual(due.map(\.name), ["Leite"])
        XCTAssertEqual(due.first?.everyDays, 7)
        XCTAssertTrue(Restock.suggestions(from: bought("Leite", daysAgo: [1, 8, 15]), excluding: [], now: now).isEmpty)
        XCTAssertTrue(Restock.suggestions(from: bought("Leite", daysAgo: [7, 14]), excluding: [], now: now).isEmpty)
    }

    func testRestockForgetsWhatIsNoLongerBought() {
        XCTAssertTrue(Restock.suggestions(from: bought("Fraldas", daysAgo: [100, 107, 114]), excluding: [], now: now).isEmpty)
    }

    func testRestockSkipsWhatIsListed() {
        let listed = ShoppingItem(id: UUID(), householdId: UUID(), name: "LEITE", category: .laticinios, isChecked: false)
        XCTAssertTrue(Restock.suggestions(from: bought("Leite", daysAgo: [7, 14, 21]), excluding: [listed], now: now).isEmpty)
    }

    func testSettlements() {
        let result = Expenses.settlements(trips: [trip(3000, a.userId), trip(1000, b.userId),
                                                  trip(9999, a.userId, settled: true), trip(nil, a.userId)],
                                          members: [a, b])
        XCTAssertEqual(result.map(\.cents), [1000])
        XCTAssertEqual(result.first?.from, b)
        XCTAssertEqual(result.first?.to, a)
    }

    func testPayerWhoLeftDoesNotDistortBalances() {
        let result = Expenses.settlements(trips: [trip(9000, c.userId), trip(3000, a.userId)], members: [a, b])
        XCTAssertEqual(result.map(\.cents), [1500])
        XCTAssertEqual(result.first?.to, a)
    }

    func testBalancesAddUpForThree() {
        let balances = Expenses.balances(trips: [trip(1000, a.userId)], members: [a, b, c])
        XCTAssertLessThanOrEqual(abs(balances.values.reduce(0, +)), 2)
    }

    func testCents() {
        XCTAssertEqual(Expenses.cents(from: "23,45"), 2345)
        XCTAssertEqual(Expenses.cents(from: "23.45"), 2345)
        XCTAssertEqual(Expenses.cents(from: "23"), 2300)
        XCTAssertEqual(Expenses.cents(from: "1.234,56 €"), 123_456)
        XCTAssertEqual(Expenses.cents(from: "1,234.56"), 123_456)
        XCTAssertNil(Expenses.cents(from: "abc"))
        XCTAssertNil(Expenses.cents(from: "1.2.3"))
    }

    func testAisleOrder() {
        let store = Store(id: UUID(), householdId: UUID(), name: "X", categoryOrder: ["Padaria", "???", "Bebidas"])
        XCTAssertEqual(store.orderedCategories.count, ItemCategory.allCases.count)
        let items = [ItemCategory.bebidas, .carnePeixe, .padaria].map {
            ShoppingItem(id: UUID(), householdId: UUID(), name: "x", category: $0, isChecked: false)
        }
        XCTAssertEqual(items.byAisle(store).map(\.category), [.padaria, .bebidas, .carnePeixe])
    }

    func testLanguageOnFirstLaunchAndUpgrade() {
        let suite = "test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        AppLanguage.configure(defaults: defaults, preferred: ["en-US"])
        XCTAssertEqual(defaults.string(forKey: AppLanguage.key), "en")

        defaults.removeObject(forKey: AppLanguage.key)
        defaults.set(UUID().uuidString, forKey: "currentHouseholdId")
        AppLanguage.configure(defaults: defaults, preferred: ["en-US"])
        XCTAssertEqual(defaults.string(forKey: AppLanguage.key), "pt-PT")
    }

    func testWidgetReadsDataFromVersion10() throws {
        let old = #"{"items":[{"name":"Leite","icon":"cup.and.saucer"}],"totalCount":1,"language":"pt-PT"}"#
        let snapshot = try JSONDecoder().decode(WidgetSnapshot.self, from: Data(old.utf8))
        XCTAssertNil(snapshot.items[0].id)
    }

    func testBothLanguagesHaveTheSameTexts() throws {
        func keys(_ lang: String) throws -> Set<String> {
            let url = try XCTUnwrap(Bundle.main.url(forResource: "Localizable", withExtension: "strings",
                                                    subdirectory: nil, localization: lang))
            return Set(try XCTUnwrap(NSDictionary(contentsOf: url) as? [String: String]).keys)
        }
        XCTAssertEqual(try keys("en").symmetricDifference(try keys("pt-PT")), [])
    }
}
