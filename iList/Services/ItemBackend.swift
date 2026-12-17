import Foundation
import Supabase

/// Servidor dos artigos. Separado do `ListViewModel` para se poder testar a sincronização sem rede.
protocol ItemBackend: Sendable {
    func fetchItems(householdId: UUID) async throws -> [ShoppingItem]
    func send(_ change: PendingChange) async throws
}

struct SupabaseItemBackend: ItemBackend {
    private var client: SupabaseClient { SupabaseService.shared.client }

    /// Sem isto, se a sessão não se conseguir renovar, o SDK faz o pedido como anónimo: o servidor
    /// responde "sem permissão" e a alteração seria deitada fora em vez de esperar pela rede.
    private func requireSession() async throws { _ = try await client.auth.session }

    func fetchItems(householdId: UUID) async throws -> [ShoppingItem] {
        try await requireSession()
        return try await client.from("shopping_items").select()
            .eq("household_id", value: householdId.uuidString)
            .order("created_at", ascending: false)
            .execute().value
    }

    func send(_ change: PendingChange) async throws {
        try await requireSession()
        let table = client.from("shopping_items")
        let id = change.itemId.uuidString
        switch change.kind {
        case .insert(let item):
            do {
                try await table.insert(ItemInsert(item)).execute()
            } catch let error as PostgrestError where error.code == "23505" {
                // O id já existe: a tentativa anterior chegou ao servidor, só a resposta se perdeu.
            }
        case .update(let fields):
            try await table.update(fields).eq("id", value: id).execute()
        case .setChecked(let checked):
            try await table.update(["is_checked": checked]).eq("id", value: id).execute()
        case .delete:
            try await table.delete().eq("id", value: id).execute()
        }
    }
}

enum SyncFailure {
    /// O servidor recusou a alteração em si (dados inválidos, sem permissão): repetir não resolve.
    /// Tudo o resto (sem rede, sessão por renovar, servidor em baixo) fica na fila.
    static func isPermanent(_ error: Error) -> Bool {
        guard let code = (error as? PostgrestError)?.code else { return false }
        return ["22", "23", "42", "P0"].contains { code.hasPrefix($0) }
    }
}
