import Foundation

/// Modèle d'un service, avec le nom que le service lui donne.
public struct AIModel: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String

    public init(id: String, name: String) { (self.id, self.name) = (id, name) }
}

public extension AIService {
    /// Entreprise qui reçoit le contenu et facture l'usage.
    var provider: String {
        switch self {
        case .claude: "Anthropic"
        case .openAI: "OpenAI"
        case .mistral: "Mistral"
        case .openRouter: "OpenRouter"
        }
    }

    /// Nom de l'IA, celui que les gens connaissent.
    var name: String {
        switch self {
        case .claude: "Claude"
        case .openAI: "GPT"
        case .mistral: "Mistral"
        case .openRouter: "OpenRouter"
        }
    }

    /// Modèle conseillé par l'app : il lit les photos et respecte le schéma des cartes. Vérifié dans la documentation de
    /// chaque service le 2027-01-01.
    var recommendedModel: String {
        switch self {
        case .claude: "claude-opus-5-5"
        case .openAI: "gpt-6.2-sol"
        case .mistral: "mistral-large-4-0"
        case .openRouter: "openai/gpt-6.2-sol"
        }
    }

    /// Liste des modèles du service. Ne coûte rien.
    func modelsRequest(apiKey: String) -> URLRequest {
        switch self {
        case .claude: get("https://api.anthropic.com/v1/models?limit=1000", apiKey)
        case .openAI: get("https://api.openai.com/v1/models", apiKey)
        case .mistral: get("https://api.mistral.ai/v1/models", apiKey)
        case .openRouter:
            get("https://openrouter.ai/api/v1/models?supported_parameters=structured_outputs&input_modalities=image", apiKey)
        }
    }

    /// Dit si la clé est acceptée. La liste des modèles d'OpenRouter est publique : sa clé se vérifie à part.
    func keyCheckRequest(apiKey: String) -> URLRequest {
        self == .openRouter ? get("https://openrouter.ai/api/v1/key", apiKey) : modelsRequest(apiKey: apiKey)
    }

    private func get(_ url: String, _ apiKey: String) -> URLRequest {
        var r = URLRequest(url: URL(string: url)!, timeoutInterval: 20)
        authorize(&r, apiKey)
        return r
    }

    /// Modèles utilisables ici : ils lisent les photos et respectent un schéma. Jamais Gemini.
    func models(status: Int, body: Data) throws -> [AIModel] {
        guard status == 200 else { throw failure(status: status, body: body) }
        guard let root = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any],
              let list = root["data"] as? [[String: Any]] else { throw AIFailure.impossible }
        var seen = Set<String>()
        return list.compactMap(model).filter { seen.insert($0.name).inserted }
    }

    private func model(_ item: [String: Any]) -> AIModel? {
        guard let id = item["id"] as? String, !id.isEmpty else { return nil }
        let capabilities = item["capabilities"] as? [String: Any] ?? [:]
        switch self {
        case .claude:
            for needed in ["structured_outputs", "image_input"] {
                guard (capabilities[needed] as? [String: Any])?["supported"] as? Bool == true else { return nil }
            }
            return AIModel(id: id, name: item["display_name"] as? String ?? id)
        case .openAI:
            // Le service ne donne que des identifiants.
            return Self.isOpenAIChat(id) ? AIModel(id: id, name: id) : nil
        case .mistral:
            guard capabilities["completion_chat"] as? Bool == true, capabilities["vision"] as? Bool == true,
                  item["deprecation"] as? String == nil else { return nil }
            // `name` est le même pour tous les alias d'un modèle.
            return AIModel(id: id, name: item["name"] as? String ?? id)
        case .openRouter:
            let inputs = (item["architecture"] as? [String: Any])?["input_modalities"] as? [String] ?? []
            let options = item["supported_parameters"] as? [String] ?? []
            // `openrouter/…` choisit lui-même un modèle, donc peut-être Gemini.
            guard inputs.contains("image"), options.contains("structured_outputs"), !id.lowercased().contains("gemini"),
                  !id.hasPrefix("openrouter/"), !id.contains(":batch") else { return nil }
            return AIModel(id: id, name: item["name"] as? String ?? id)
        }
    }

    /// Modèles de texte d'OpenAI, sans les versions datées ni ceux qui font autre chose.
    private static func isOpenAIChat(_ id: String) -> Bool {
        guard id.hasPrefix("gpt-"), !id.hasPrefix("gpt-3"), id != "gpt-4", !id.hasPrefix("gpt-4-") else { return false }
        let others = ["image", "audio", "realtime", "transcribe", "tts", "search", "instruct", "cyber", "codex", "live", "translate",
                      "chat-latest"]
        return !others.contains(where: id.contains) && id.range(of: #"-\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) == nil
    }
}
