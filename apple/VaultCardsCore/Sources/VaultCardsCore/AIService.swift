import Foundation

/// Services d'IA utilisables avec la clé de l'utilisateur. Chacun a son format de requête et de réponse ; le schéma des
/// cartes, les règles et les messages d'erreur sont les mêmes pour tous (`CardGeneration`, `AIFailure`).
///
/// - Claude : https://platform.claude.com/docs/en/api/messages
/// - OpenAI : https://developers.openai.com/api/docs/guides/structured-outputs (API Responses)
/// - Mistral : https://docs.mistral.ai/api/endpoint/chat
/// - OpenRouter : https://openrouter.ai/docs/guides/features/structured-outputs
public enum AIService: String, CaseIterable, Codable, Sendable {
    case claude, openAI = "openai", mistral, openRouter = "openrouter"

    static let claudeVersion = "2026-10-21"
    /// Repli côté serveur si le modèle décline la demande (`fallbacks: "default"`).
    static let claudeFallbackBeta = "server-side-fallback-2026-07-01"
    static let maxOutputTokens = 16000

    var endpoint: URL {
        switch self {
        case .claude: URL(string: "https://api.anthropic.com/v1/messages")!
        case .openAI: URL(string: "https://api.openai.com/v1/responses")!
        case .mistral: URL(string: "https://api.mistral.ai/v1/chat/completions")!
        case .openRouter: URL(string: "https://openrouter.ai/api/v1/chat/completions")!
        }
    }

    // MARK: Requête

    /// Morceau du message envoyé. Les photos sont en JPEG (`ImagePrep`).
    enum Part {
        case text(String)
        case jpeg(Data)
    }

    func request(apiKey: String, model: String, system: String, parts: [Part], schema: [String: Any]) throws -> URLRequest {
        var r = URLRequest(url: endpoint, timeoutInterval: 300)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "content-type")
        authorize(&r, apiKey)
        if self == .claude, Self.claudeHasFallback(model) { r.setValue(Self.claudeFallbackBeta, forHTTPHeaderField: "anthropic-beta") }
        r.httpBody = try JSONSerialization.data(withJSONObject: body(model: model, system: system, parts: parts, schema: schema),
                                                options: [.sortedKeys])
        return r
    }

    func authorize(_ r: inout URLRequest, _ apiKey: String) {
        if self == .claude {
            r.setValue(apiKey, forHTTPHeaderField: "x-api-key")
            r.setValue(Self.claudeVersion, forHTTPHeaderField: "anthropic-version")
        } else {
            r.setValue("Bearer \(apiKey)", forHTTPHeaderField: "authorization")
        }
    }

    private func body(model: String, system: String, parts: [Part], schema: [String: Any]) -> [String: Any] {
        let content = parts.map(json)
        switch self {
        case .claude:
            var output: [String: Any] = ["format": ["type": "json_schema", "schema": schema]]
            if Self.claudeHasEffort(model) { output["effort"] = "medium" }
            var body: [String: Any] = ["model": model, "max_tokens": Self.maxOutputTokens, "system": system,
                                       "output_config": output, "messages": [["role": "user", "content": content]]]
            if Self.claudeHasFallback(model) { body["fallbacks"] = "default" }
            return body
        case .openAI:
            // `store: false` : OpenAI ne garde pas la réponse pour la resservir.
            return ["model": model, "max_output_tokens": Self.maxOutputTokens, "store": false, "instructions": system,
                    "input": [["role": "user", "content": content]],
                    "text": ["format": ["type": "json_schema", "name": "cartes", "strict": true, "schema": schema]]]
        case .mistral, .openRouter:
            var body: [String: Any] = ["model": model, "max_tokens": Self.maxOutputTokens,
                                       "messages": [["role": "system", "content": system], ["role": "user", "content": content]],
                                       "response_format": ["type": "json_schema",
                                                           "json_schema": ["name": "cartes", "strict": true, "schema": schema]]]
            // Seulement les hébergeurs qui respectent le schéma.
            if self == .openRouter { body["provider"] = ["require_parameters": true] }
            return body
        }
    }

    private func json(_ part: Part) -> [String: Any] {
        switch (self, part) {
        case (.openAI, .text(let text)): return ["type": "input_text", "text": text]
        case (_, .text(let text)): return ["type": "text", "text": text]
        case (.claude, .jpeg(let data)):
            return ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": data.base64EncodedString()]]
        case (.openAI, .jpeg(let data)): return ["type": "input_image", "image_url": Self.dataURL(data)]
        case (_, .jpeg(let data)): return ["type": "image_url", "image_url": ["url": Self.dataURL(data)]]
        }
    }

    private static func dataURL(_ jpeg: Data) -> String { "data:image/jpeg;base64," + jpeg.base64EncodedString() }

    /// Le repli et l'effort sont refusés (400) par les modèles qui ne les connaissent pas.
    private static func claudeHasFallback(_ model: String) -> Bool {
        ["claude-opus-5", "claude-fable-5", "claude-sonnet-5-5", "claude-sonnet-5-6"].contains { model.hasPrefix($0) }
    }

    private static func claudeHasEffort(_ model: String) -> Bool {
        !["claude-haiku-4", "claude-sonnet-4-5"].contains { model.hasPrefix($0) }
    }

    // MARK: Réponse

    /// Texte JSON écrit par l'IA, lu seulement si elle s'est arrêtée normalement.
    func output(status: Int, body: Data) throws -> String {
        let root = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
        guard status == 200 else { throw failure(status: status, root) }
        let text: String?
        switch self {
        case .claude: text = try claudeText(root)
        case .openAI: text = try openAIText(root)
        case .mistral, .openRouter: text = try chatText(root)
        }
        guard let text else { throw AIFailure.impossible }
        return text
    }

    private func claudeText(_ root: [String: Any]) throws -> String? {
        switch root["stop_reason"] as? String {
        case "end_turn": break
        case "refusal": throw AIFailure.refused
        case "max_tokens", "model_context_window_exceeded": throw AIFailure.tooLong
        case "schema_enforcement_failed": throw CardGeneration.InvalidOutput()
        default: throw AIFailure.impossible
        }
        let blocks = root["content"] as? [[String: Any]] ?? []
        // Le dernier : avant un repli, le premier modèle a pu commencer une réponse.
        return blocks.last { $0["type"] as? String == "text" }?["text"] as? String
    }

    private func openAIText(_ root: [String: Any]) throws -> String? {
        let items = (root["output"] as? [[String: Any]] ?? []).filter { $0["type"] as? String == "message" }
            .flatMap { $0["content"] as? [[String: Any]] ?? [] }
        if items.contains(where: { $0["type"] as? String == "refusal" }) { throw AIFailure.refused }
        switch root["status"] as? String {
        case "completed": break
        case "incomplete":
            switch (root["incomplete_details"] as? [String: Any])?["reason"] as? String {
            case "max_output_tokens": throw AIFailure.tooLong
            case "content_filter": throw AIFailure.refused
            default: throw AIFailure.impossible
            }
        default: throw failure(status: 200, root)
        }
        let texts = items.filter { $0["type"] as? String == "output_text" }.compactMap { $0["text"] as? String }
        return texts.isEmpty ? nil : texts.joined()
    }

    private func chatText(_ root: [String: Any]) throws -> String? {
        let choice = (root["choices"] as? [[String: Any]])?.first
        // OpenRouter : une erreur peut arriver avec un statut 200, à la racine ou dans le choix.
        for holder in [root, choice ?? [:]] {
            if let error = holder["error"] as? [String: Any] { throw failure(status: error["code"] as? Int ?? 200, holder) }
        }
        let message = choice?["message"] as? [String: Any]
        if let refusal = message?["refusal"] as? String, !refusal.isEmpty { throw AIFailure.refused }
        switch choice?["finish_reason"] as? String {
        case "stop": break
        case "length", "model_length": throw AIFailure.tooLong
        case "content_filter": throw AIFailure.refused
        default: throw AIFailure.impossible
        }
        if let text = message?["content"] as? String { return text }
        // Mistral : un modèle qui raisonne répond en plusieurs morceaux.
        let texts = (message?["content"] as? [[String: Any]] ?? []).filter { $0["type"] as? String == "text" }
            .compactMap { $0["text"] as? String }
        return texts.isEmpty ? nil : texts.joined()
    }

    func failure(status: Int, body: Data) -> AIFailure {
        failure(status: status, (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:])
    }

    /// Message à montrer pour une erreur du service, d'après son statut et ses codes stables (jamais son texte).
    private func failure(status: Int, _ root: [String: Any]) -> AIFailure {
        // Mistral met les champs à la racine, les autres dans `error`.
        let error = root["error"] as? [String: Any] ?? root
        let metadata = error["metadata"] as? [String: Any]
        let codes = [error["code"], error["type"], (error["details"] as? [String: Any])?["error_code"], metadata?["error_type"]]
            .compactMap { $0 as? String }
        func has(_ wanted: String...) -> Bool { codes.contains(where: wanted.contains) }

        if has("context_length_exceeded") || (self == .mistral && has("3059")) { return .tooLong }
        if has("model_not_found") || (self == .mistral && has("1500")) { return .modelUnavailable }
        switch status {
        case 401: return .badKey
        case 402: return .noCredit
        case 403:
            if metadata?["limit_source"] != nil { return .noCredit }
            return has("content_policy_violation", "misalignment_policy_violation") ? .refused : .modelUnavailable
        case 404: return .modelUnavailable
        case 413: return .tooLong
        case 429: return codes.contains(where: isSpendingLimit) ? .noCredit : .busy
        case 408, 500...599: return .busy
        default: return has("rate_limit_exceeded", "server_error", "server_is_overloaded") ? .busy : .impossible
        }
    }

    /// Un 429 qui ne passera pas en réessayant : le compte n'a plus de crédit ou a atteint son plafond.
    private func isSpendingLimit(_ code: String) -> Bool {
        switch self {
        case .claude: code.hasSuffix("spend_limit_reached")
        case .openAI: code == "credit_balance_exhausted" || code == "insufficient_quota"
            || (code.hasSuffix("_limit_exceeded") && code != "rate_limit_exceeded")
        case .mistral, .openRouter: false
        }
    }
}
