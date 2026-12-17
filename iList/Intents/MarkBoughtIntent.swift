import AppIntents
import Foundation

/// Botão do widget: põe um artigo no carrinho.
/// `LiveActivityIntent` faz o sistema correr isto no processo da app, onde há sessão e fila de envio.
/// Diz o estado final (comprado) em vez de alternar: dois toques seguidos não o desmarcam.
struct MarkBoughtIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "intent.bought.title"
    static let isDiscoverable = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "intent.bought.item") var itemId: String

    init() {}
    init(itemId: UUID) { self.itemId = itemId.uuidString }

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await Self.markBought(itemId)
        #endif
        return .result()
    }

    #if !WIDGET_EXTENSION
    @MainActor
    private static func markBought(_ rawId: String) async {
        let list = ListViewModel.shared
        guard let id = UUID(uuidString: rawId), list.openLastUsed() else { return }
        list.setChecked(id, true)
        await list.flush(upTo: .seconds(8))
    }
    #endif
}
