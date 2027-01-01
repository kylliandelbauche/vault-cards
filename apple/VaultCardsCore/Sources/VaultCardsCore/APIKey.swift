import Foundation

/// Clé API d'un service, collée par l'utilisateur : format vérifié sur l'appareil, puis test auprès du service (sans coût)
/// avant de la garder dans le Keychain. La clé n'est jamais écrite ailleurs.
public enum APIKey {
    public static let maxLength = 512

    public enum Invalid: Error, Equatable, LocalizedError {
        case empty, spaces, tooLong
        /// Clé d'un autre service : elle ne doit pas lui être envoyée.
        case wrongService(AIService)

        public var errorDescription: String? {
            switch self {
            case .empty: "Colle d'abord ta clé."
            case .spaces: "Une clé n'a pas d'espace."
            case .tooLong: "Cette clé est trop longue."
            case .wrongService(let service): "Ce n'est pas une clé \(service.provider)."
            }
        }
    }

    /// Clé nettoyée (espaces et retours à la ligne autour retirés, fréquents au copier-coller).
    public static func normalized(_ input: String, for service: AIService) throws -> String {
        let key = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw Invalid.empty }
        guard !key.contains(where: { $0.isWhitespace }) else { throw Invalid.spaces }
        guard key.count <= maxLength else { throw Invalid.tooLong }
        let owner: AIService? = key.hasPrefix("sk-ant-") ? .claude : key.hasPrefix("sk-or-") ? .openRouter : nil
        guard owner == service || (owner == nil && service != .claude) else { throw Invalid.wrongService(service) }
        return key
    }

    /// Ce qui est montré d'une clé enregistrée : ses 4 derniers caractères, jamais plus.
    public static func hint(_ key: String) -> String { "…" + key.suffix(4) }

    /// Clé collée, pas encore enregistrée : « sk-••••••••••••x7Qa ».
    public static func masked(_ key: String) -> String {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines), dots = String(repeating: "•", count: 12)
        return (key.hasPrefix("sk-") ? "sk-" : "") + dots + (key.count > 12 ? key.suffix(4) : "")
    }

    public enum Check: Equatable, Sendable {
        case valid
        /// Clé fausse ou révoquée : elle n'est pas enregistrée.
        case refused
        /// Réponse inattendue (surcharge, panne, droits partiels) : enregistrée sans être vérifiée.
        case unverified
    }

    public static func check(_ service: AIService, status: Int) -> Check {
        switch status {
        case 200..<300: .valid
        case 401: .refused
        // OpenAI : une clé limitée peut créer des cartes sans avoir le droit de lister les modèles.
        case 403: service == .openAI ? .unverified : .refused
        default: .unverified
        }
    }
}
