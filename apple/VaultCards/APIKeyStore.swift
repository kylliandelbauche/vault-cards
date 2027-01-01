import Foundation
import Security
import VaultCardsCore

/// Clés API de l'utilisateur, une par service, gardées dans le Keychain de l'appareil (jamais dans un fichier, un log ou le
/// dossier synchronisé). Mot de passe générique du trousseau à protection de données, y compris sur macOS
/// (Apple TN3137), lisible seulement appareil déverrouillé et jamais synchronisé ni restauré sur un autre appareil
/// (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`). Keychain Services : SecItemCopyMatching, SecItemUpdate,
/// SecItemAdd, SecItemDelete.
@MainActor
enum APIKeyStore {
    #if DEBUG
    /// Les exemples n'approchent jamais les vraies clés : ils restent en mémoire.
    private static var demo: [AIService: String] = DemoData.showsKey ? [.openAI: "sk-exemple-openai-x7Qa", .claude: "sk-ant-exemple-k3Rd"] : [:]
    #endif

    private static func base(_ service: AIService) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            // Claude garde son premier nom : la clé déjà enregistrée reste lisible.
            kSecAttrService as String: "io.github.kylliandelbauche.vaultcards." + (service == .claude ? "anthropic" : service.rawValue),
            kSecAttrAccount as String: "api-key",
            kSecUseDataProtectionKeychain as String: true,
        ]
    }

    static func read(_ service: AIService) -> String? {
        #if DEBUG
        if DemoData.recorded { return demo[service] }
        #endif
        var query = base(service)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Remplace la clé si elle existe, l'ajoute sinon. Rend le statut du Keychain.
    static func save(_ key: String, for service: AIService) -> OSStatus {
        #if DEBUG
        if DemoData.recorded {
            demo[service] = key
            return errSecSuccess
        }
        #endif
        let data = Data(key.utf8)
        let update: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        let status = SecItemUpdate(base(service) as CFDictionary, update as CFDictionary)
        guard status == errSecItemNotFound else { return status }
        var item = base(service)
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        item[kSecAttrLabel as String] = "Vault Cards : clé API \(service.provider)"
        return SecItemAdd(item as CFDictionary, nil)
    }

    static func delete(_ service: AIService) {
        #if DEBUG
        if DemoData.recorded {
            demo[service] = nil
            return
        }
        #endif
        SecItemDelete(base(service) as CFDictionary)
    }
}
