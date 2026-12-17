import XCTest
@testable import iList

final class QuickAddTests: XCTestCase {
    private var savedLanguage: String?

    override func setUp() {
        savedLanguage = UserDefaults.standard.string(forKey: AppLanguage.key)
        UserDefaults.standard.set(AppLanguage.portuguese, forKey: AppLanguage.key)
    }
    override func tearDown() { UserDefaults.standard.set(savedLanguage, forKey: AppLanguage.key) }

    private func check(_ text: String, _ name: String, _ quantity: String?, _ unit: ItemUnit?,
                       _ category: ItemCategory, line: UInt = #line) {
        XCTAssertEqual(QuickAdd.item(text),
                       ItemFields(name: name, category: category, quantity: quantity, unit: unit?.rawValue), line: line)
    }

    func testQuantities() {
        check("leite", "Leite", nil, nil, .laticinios)
        check("2 leite", "Leite", "2", nil, .laticinios)
        check("2 pão saloio", "Pão saloio", "2", nil, .padaria)
        check("2x leite magro", "Leite magro", "2", nil, .laticinios)
        check("2 kg batatas", "Batatas", "2", .kg, .vegetaisFruta)
        check("2 kg de batatas", "Batatas", "2", .kg, .vegetaisFruta)
        check("500g arroz", "Arroz", "500", .g, .conservasSecos)
        check("arroz 500 g", "Arroz", "500", .g, .conservasSecos)
        check("1,5 L leite", "Leite", "1,5", .liter, .laticinios)
        check("12 ovos", "Ovos", "12", nil, .laticinios)
        check("ovos 12", "Ovos", "12", nil, .laticinios)
        check("2 pacotes massa", "Massa", "2", .pack, .conservasSecos)
        check("massa folhada redonda", "Massa folhada redonda", nil, nil, .padaria)
        check("uma dúzia", "Uma dúzia", nil, nil, .outros)
    }

    func testNamesWithNumbersAreKept() {
        check("Água mineral 1,5L", "Água mineral 1,5L", nil, nil, .bebidas)
        check("7up lata", "7up lata", nil, nil, .outros)
        check("vinho 2020", "Vinho 2020", nil, nil, .bebidas)
        check("pilhas aa", "Pilhas AA", nil, nil, .casa)
        check("2 L", "2 L", nil, nil, .outros)
    }

    func testSeveralItems() {
        let parsed = QuickAdd.parse("leite, 1,5 L sumo de laranja; pão saloio\n2 kg bananas, ")
        XCTAssertEqual(parsed.map(\.name), ["Leite", "Sumo de laranja", "Pão saloio", "Banana"])
        XCTAssertEqual(parsed[1].quantity, "1,5")
        XCTAssertTrue(QuickAdd.parse("  , ;\n").isEmpty)
    }

    func testHistoryWinsOverCatalog() {
        let fields = QuickAdd.item("Banana", history: [:])
        XCTAssertEqual(fields?.category, .vegetaisFruta)
        XCTAssertEqual(QuickAdd.item("coisa do João", history: ["coisa do joao": .casa])?.category, .casa)
    }

    func testEnglish() {
        UserDefaults.standard.set(AppLanguage.english, forKey: AppLanguage.key)
        check("2 packs of whole milk", "Whole milk", "2", .pack, .laticinios)
        check("toilet paper", "Toilet paper", nil, nil, .limpeza)
        XCTAssertEqual(ItemUnit.label(for: "pct."), "pack")
    }

    func testUnitsFromOlderVersions() {
        XCTAssertEqual(ItemUnit.label(for: "ml"), "mL")
        XCTAssertEqual(ItemUnit.label(for: "cx"), "cx.")
        XCTAssertNil(ItemUnit.label(for: "un"))
        XCTAssertEqual(ItemUnit.label(for: "frascos"), "frascos")
    }

    func testEveryCatalogProductHasEnglishName() {
        let missing = CatalogData.all.map(\.name).filter { CatalogEnglish.names[$0] == nil }
        XCTAssertEqual(missing, [])
        XCTAssertEqual(Set(CatalogData.all.map(\.name)).count, CatalogData.all.count)
        XCTAssertEqual(Set(CatalogData.all.map { $0.englishName.lowercased() }).count, CatalogData.all.count)
    }

    func testCatalogSearch() {
        XCTAssertTrue(CatalogData.search("limao").contains { $0.name == "Limão" })
        XCTAssertTrue(CatalogData.search("milk").contains { $0.name == "Leite gordo" })
        XCTAssertEqual(CatalogData.suggestions("ban").first?.name, "Banana")
        XCTAssertTrue(CatalogData.suggestions("b").isEmpty)
    }
}
