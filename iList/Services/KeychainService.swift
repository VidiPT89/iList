import Foundation
import Security

/// Bloqueio opcional da app (PIN + Face ID / Touch ID), guardado só neste dispositivo.
/// É uma camada extra: quem identifica a pessoa é a conta, não o PIN.
final class KeychainService {
    static let shared = KeychainService()
    private init() {}

    private let biometricKey = "app_lock_biometric_enabled"
    private let pinQuery: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.davidarsenio.iList",
        kSecAttrAccount as String: "ilist_app_lock_pin"
    ]

    // MARK: - PIN
    func savePIN(_ pin: String) {
        SecItemDelete(pinQuery as CFDictionary)
        var item = pinQuery
        item[kSecValueData as String] = Data(pin.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }

    private func readPIN() -> (status: OSStatus, pin: String?) {
        var query = pinQuery
        query[kSecReturnData as String] = true
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        return (status, (result as? Data).flatMap { String(data: $0, encoding: .utf8) })
    }

    func getPIN() -> String? { readPIN().pin }

    /// Vem do próprio PIN: ele sobrevive a desinstalar a app, as preferências não.
    var pinLength: Int { getPIN()?.count ?? 6 }

    /// Com o telemóvel bloqueado (a Siri pode abrir a app assim) o PIN existe mas não se consegue ler:
    /// tem de contar como bloqueio ligado, senão a app abria depois sem o pedir.
    var isLockEnabled: Bool { [errSecSuccess, errSecInteractionNotAllowed].contains(readPIN().status) }

    /// Desliga o bloqueio: apaga o PIN e a preferência de biometria.
    func deletePIN() {
        SecItemDelete(pinQuery as CFDictionary)
        setBiometricEnabled(false)
    }

    // MARK: - Biometria
    var isBiometricEnabled: Bool { UserDefaults.standard.bool(forKey: biometricKey) }

    func setBiometricEnabled(_ enabled: Bool) { UserDefaults.standard.set(enabled, forKey: biometricKey) }
}
