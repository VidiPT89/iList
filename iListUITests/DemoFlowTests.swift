import XCTest

/// Percorre a app com dados de exemplo em memória (`-demo`): sem conta e sem servidor.
final class DemoFlowTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(language: String = "pt-PT") {
        app.launchArguments = ["-demo", "-languagePreference", language]
        app.launch()
        XCTAssertTrue(app.textFields["quickadd.field"].waitForExistence(timeout: 15))
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func row(_ text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func type(_ text: String) {
        let field = app.textFields["quickadd.field"]
        field.tap()
        field.typeText(text)
        app.buttons["quickadd.add"].tap()
    }

    func testQuickAddSwipeDeleteAndUndo() {
        launch()
        shot("1-lista")
        type("2 kg peras, iogurte grego")
        XCTAssertTrue(row("Peras").waitForExistence(timeout: 5))
        XCTAssertTrue(row("Peras").label.contains("2 kg"))
        XCTAssertTrue(row("Iogurte grego").exists)
        shot("2-adicionar")

        app.swipeDown()
        let bread = row("Pão saloio")
        XCTAssertTrue(bread.waitForExistence(timeout: 5))
        bread.swipeLeft()
        let delete = app.buttons["Apagar"].firstMatch
        if delete.waitForExistence(timeout: 2) { shot("3-deslizar"); delete.tap() }
        XCTAssertTrue(bread.waitForNonExistence(timeout: 5))
        shot("4-anular")
        app.buttons["undo"].tap()
        XCTAssertTrue(row("Pão saloio").waitForExistence(timeout: 5))
    }

    func testEditItem() {
        launch()
        let banana = row("Banana")
        banana.swipeRight()
        app.buttons["Editar"].firstMatch.tap()
        let quantity = app.textFields["editor.quantity"]
        XCTAssertTrue(quantity.waitForExistence(timeout: 5))
        quantity.tap()
        quantity.typeText("5")
        shot("5-editar")
        app.buttons["Guardar"].tap()
        XCTAssertTrue(row("15 kg").waitForExistence(timeout: 5))
    }

    func testCatalogSearchShowsResults() {
        launch()
        app.buttons["catalog.open"].tap()
        let search = app.textFields.element(boundBy: app.textFields.count - 1)
        XCTAssertTrue(app.staticTexts["Carne & Peixe"].waitForExistence(timeout: 5))
        search.tap()
        search.typeText("salmao")
        XCTAssertTrue(row("Salmão").waitForExistence(timeout: 5))
        shot("6-catalogo")
        row("Salmão").tap()
        app.buttons["Adicionar à lista"].tap()
        app.buttons["Fechar"].tap()
        XCTAssertTrue(row("Salmão").waitForExistence(timeout: 5))
    }

    func testStoreModeAndFinishTrip() {
        launch()
        app.buttons["shopping.open"].tap()
        XCTAssertTrue(app.staticTexts["1 de 6 no carrinho"].waitForExistence(timeout: 5))
        // A lista por baixo continua na árvore: a linha do modo loja é a última.
        let tomatoes = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Tomate'"))
        tomatoes.element(boundBy: tomatoes.count - 1).tap()
        XCTAssertTrue(app.staticTexts["2 de 6 no carrinho"].waitForExistence(timeout: 5))
        shot("7-modo-loja")
        app.buttons["Terminar"].tap()
        let total = app.textFields.matching(NSPredicate(format: "placeholderValue CONTAINS '23,45'")).firstMatch
        XCTAssertTrue(total.waitForExistence(timeout: 5))
        total.tap()
        total.typeText("12,30")
        shot("8-terminar")
        app.navigationBars["Terminar compra"].buttons["Terminar"].tap()
        XCTAssertTrue(app.textFields["quickadd.field"].waitForExistence(timeout: 5))
        XCTAssertTrue(row("Tomate").waitForNonExistence(timeout: 5))
        XCTAssertTrue(row("Banana").exists)

        app.buttons["Despesas"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '12,30' OR label CONTAINS '12.30'"))
            .firstMatch.waitForExistence(timeout: 5))
        shot("9-despesas")
    }

    /// Aspeto em condições menos habituais (tema escuro, texto grande, iPad): só capturas.
    func testScreens() {
        launch()
        shot("20-lista")
        app.buttons["shopping.open"].tap()
        XCTAssertTrue(app.staticTexts["1 de 6 no carrinho"].waitForExistence(timeout: 5))
        shot("21-modo-loja")
        app.buttons["Fechar"].firstMatch.tap()
        app.buttons["catalog.open"].tap()
        XCTAssertTrue(app.staticTexts["Carne & Peixe"].waitForExistence(timeout: 5))
        shot("22-catalogo")
    }

    /// Um erro dentro das Definições (que são uma folha) tem de se ver.
    func testErrorIsVisibleInsideSettings() {
        launch()
        app.buttons["settings.open"].tap()
        app.buttons["Entrar noutra lista"].tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("ABC")
        app.alerts.buttons["Entrar"].tap()
        XCTAssertTrue(app.staticTexts["Código de convite inválido."].waitForExistence(timeout: 5))
        app.alerts.buttons["OK"].tap()
        XCTAssertTrue(app.staticTexts["Código de convite inválido."].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Entrar noutra lista"].isHittable, "O aviso não pode fechar as Definições")
    }

    /// O bloqueio tem de tapar tudo, também as folhas abertas, e não as pode fechar.
    func testLockCoversOpenSheets() {
        func enterPIN() { for digit in ["1", "2", "3", "4"] { app.buttons[digit].firstMatch.tap() } }
        launch()
        app.buttons["settings.open"].tap()
        let lock = app.switches["Bloquear app com código"]
        XCTAssertTrue(lock.waitForExistence(timeout: 5))
        // O código fica no Keychain: uma execução interrompida pode tê-lo deixado ligado.
        if lock.value as? String == "1" { lock.switches.firstMatch.tap() }
        lock.switches.firstMatch.tap()
        let length = app.buttons.matching(NSPredicate(format: "label CONTAINS '4' AND label CONTAINS 'dígitos'")).firstMatch
        XCTAssertTrue(length.waitForExistence(timeout: 5))
        length.tap()
        XCTAssertTrue(app.staticTexts["Criar código"].waitForExistence(timeout: 5))
        enterPIN()
        XCTAssertTrue(app.staticTexts["Confirmar código"].waitForExistence(timeout: 5))
        enterPIN()
        app.buttons["Entrar"].tap()
        app.buttons["Fechar"].firstMatch.tap()

        app.buttons["shopping.open"].tap()
        let progress = app.staticTexts["1 de 6 no carrinho"]
        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
        app.activate()
        let forgot = app.buttons["Esqueci-me do código"]
        XCTAssertTrue(forgot.waitForExistence(timeout: 5))
        shot("14-bloqueio")
        XCTAssertTrue(forgot.isHittable)
        enterPIN()
        XCTAssertTrue(forgot.waitForNonExistence(timeout: 5))
        XCTAssertTrue(progress.isHittable)

        app.buttons["Fechar"].firstMatch.tap()
        app.buttons["settings.open"].tap()
        XCTAssertTrue(lock.waitForExistence(timeout: 5))
        lock.switches.firstMatch.tap()
    }

    func testStoreOrder() {
        launch()
        app.buttons["Loja"].firstMatch.tap()
        app.buttons["Mercado"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Padaria"].waitForExistence(timeout: 5))
        XCTAssertLessThan(row("Tomate").frame.minY, row("Pão saloio").frame.minY)
        XCTAssertLessThan(row("Pão saloio").frame.minY, row("Leite").frame.minY)
        shot("13-corredores")
    }

    func testEnglish() {
        launch(language: "en")
        shot("10-ingles")
        type("2 packs whole milk")
        XCTAssertTrue(row("Whole milk").waitForExistence(timeout: 5))
        app.buttons["catalog.open"].tap()
        XCTAssertTrue(app.staticTexts["Meat & Fish"].waitForExistence(timeout: 5))
        app.staticTexts["Meat & Fish"].tap()
        XCTAssertTrue(row("Whole chicken").waitForExistence(timeout: 5))
        shot("11-catalogo-ingles")
        app.buttons["Close"].tap()
        app.buttons["settings.open"].tap()
        XCTAssertTrue(app.staticTexts["Rita"].firstMatch.waitForExistence(timeout: 5))
        shot("12-definicoes-ingles")
    }
}
