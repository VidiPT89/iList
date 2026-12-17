import Foundation

/// Cópia local dos dados da conta, para a app abrir e funcionar sem rede.
/// Uma pasta por utilizador; apagada ao terminar sessão.
struct LocalCache {
    private let root: URL

    init(root: URL = URL.applicationSupportDirectory.appending(path: "iListCache")) {
        self.root = root
    }

    private func url(_ name: String, user: UUID) -> URL {
        root.appending(path: user.uuidString).appending(path: name + ".json")
    }

    func load<T: Decodable>(_ type: T.Type, _ name: String, user: UUID) -> T? {
        guard let data = try? Data(contentsOf: url(name, user: user)) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    func save<T: Encodable>(_ value: T, _ name: String, user: UUID) {
        let file = url(name, user: user)
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try JSONEncoder().encode(value)
                .write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            print("[iList] cache \(name) falhou: \(error)")
        }
    }

    /// Apaga os dados de um utilizador, menos um ficheiro.
    func clear(user: UUID, keeping kept: String) {
        let folder = root.appending(path: user.uuidString)
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent != kept + ".json" {
            try? FileManager.default.removeItem(at: file)
        }
    }

    func clear() { try? FileManager.default.removeItem(at: root) }
}

/// Conta e lista ativas, guardadas para os atalhos e o widget funcionarem sem a app aberta.
enum ActiveAccount {
    private static let userKey = "activeUserId"
    private static let householdKey = "currentHouseholdId"

    static var userId: UUID? {
        get { uuid(userKey) }
        set { UserDefaults.standard.set(newValue?.uuidString, forKey: userKey) }
    }

    static var householdId: UUID? {
        get { uuid(householdKey) }
        set { UserDefaults.standard.set(newValue?.uuidString, forKey: householdKey) }
    }

    private static func uuid(_ key: String) -> UUID? {
        UserDefaults.standard.string(forKey: key).flatMap(UUID.init(uuidString:))
    }
}

/// O que é preciso guardar da conta para abrir a app sem rede.
struct CachedAccount: Codable {
    var displayName = ""
    var households: [Household] = []
    var members: [String: [HouseholdMember]] = [:]
}

extension LocalCache {
    func account(user: UUID) -> CachedAccount? { load(CachedAccount.self, "account", user: user) }
    func accountName(user: UUID?) -> String? { user.flatMap { account(user: $0)?.displayName } }
}
