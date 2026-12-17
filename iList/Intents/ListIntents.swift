import AppIntents
import Foundation

/// "Juntar à iList": pergunta o quê e percebe quantidades e vários artigos de uma vez.
struct AddItemsIntent: AppIntent {
    static let title: LocalizedStringResource = "intent.add.title"
    static let description = IntentDescription("intent.add.description")

    @Parameter(title: "intent.add.items", requestValueDialog: "intent.add.question")
    var items: String

    static var parameterSummary: some ParameterSummary { Summary("intent.add.summary \(\.$items)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let list = ListViewModel.shared
        guard list.openLastUsed() else { return .result(dialog: dialog(L("intent.noList"))) }
        let parsed = QuickAdd.parse(items)
        guard !parsed.isEmpty else { return .result(dialog: dialog(L("intent.add.nothing"))) }

        let name = LocalCache().accountName(user: list.userId)
        for fields in parsed { list.add(fields, addedByName: name) }
        await list.flush(upTo: .seconds(8))
        return .result(dialog: dialog(String(format: L("intent.add.done"),
                                             parsed.map(\.name).joined(separator: ", "))))
    }
}

/// "O que falta na iList".
struct WhatsMissingIntent: AppIntent {
    static let title: LocalizedStringResource = "intent.missing.title"
    static let description = IntentDescription("intent.missing.description")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let list = ListViewModel.shared
        guard list.openLastUsed() else { return .result(dialog: dialog(L("intent.noList"))) }
        await list.fetchItems(upTo: .seconds(6))
        let missing = list.items.filter { !$0.isChecked }.map(\.name)
        guard !missing.isEmpty else { return .result(dialog: dialog(L("intent.missing.none"))) }
        return .result(dialog: dialog(String(format: L("intent.missing.some"),
                                             missing.joined(separator: ", "))))
    }
}

private func dialog(_ text: String) -> IntentDialog { IntentDialog(stringLiteral: text) }

/// Frases da Siri (traduzidas em AppShortcuts.strings) e atalhos no Spotlight.
struct ListShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddItemsIntent(),
                    phrases: ["Juntar ao \(.applicationName)", "Adicionar ao \(.applicationName)"],
                    shortTitle: "intent.add.title", systemImageName: "cart.badge.plus")
        AppShortcut(intent: WhatsMissingIntent(),
                    phrases: ["O que falta no \(.applicationName)", "Ler o \(.applicationName)"],
                    shortTitle: "intent.missing.title", systemImageName: "list.bullet")
    }
}
