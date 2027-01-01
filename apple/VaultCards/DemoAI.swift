#if DEBUG
import Foundation
import VaultCardsCore

/// Réponses enregistrées des services, pour les exemples : rien ne part sur le réseau. Une clé qui contient « refus » est
/// refusée. `-demo-ai=…` choisit la réponse d'un envoi : `one`, `empty`, `invalid`, `refused`, `cut`, `unreadable` (la 2e photo),
/// `blurred` (toutes), `offline` ou un statut HTTP. `-demo-wait=…` : sa durée en secondes.
enum DemoAI {
    static func reply(to request: URLRequest) async throws -> (status: Int, body: Data) {
        let key = request.value(forHTTPHeaderField: "x-api-key") ?? request.value(forHTTPHeaderField: "authorization") ?? ""
        if request.httpMethod == "GET" {
            try await Task.sleep(for: .seconds(0.6))
            if key.contains("refus") { return (401, Data()) }
            return (200, Data(models.utf8))
        }
        try await wait()
        let choice = DemoData.option("demo-ai") ?? ""
        if choice == "offline" { throw URLError(.notConnectedToInternet) }
        if let status = Int(choice) { return (status, Data()) }
        return (200, envelope(request.url?.host() ?? "", text(choice), choice))
    }

    /// À la place de l'IA d'Apple, absente du simulateur.
    static func generate(_ input: CardGeneration.Input, known: [String]) async throws -> CardGeneration.Generated {
        try await wait()
        let reply = try JSONDecoder().decode(Reply.self, from: Data(text(DemoData.option("demo-ai") ?? "").utf8))
        return try CardGeneration.gather(reply.cards, unreadable: reply.unreadable, from: input, known: known)
    }

    private struct Reply: Decodable {
        let cards: [CardGeneration.Proposal]
        let unreadable: [Int]
    }

    private static func wait() async throws {
        try await Task.sleep(for: .seconds(DemoData.option("demo-wait").flatMap(Double.init) ?? 1.5))
    }

    private static func text(_ choice: String) -> String {
        if choice == "invalid" { return "{" }
        let pairs = [("Que se passe-t-il quand les taux montent ?", "Emprunter coûte plus cher, donc les ménages et les entreprises achètent moins."),
                     ("Pourquoi l'épargne augmente ?", "Quand les taux montent, elle rapporte plus."),
                     ("Qu'est-ce que l'inflation ?", "La hausse générale et durable des prix."),
                     ("Qui fixe les taux directeurs ?", "La banque centrale."),
                     ("Pourquoi la demande baisse ?", "Le crédit plus cher freine les achats."),
                     ("Que font alors les vendeurs ?", "Ils augmentent moins leurs prix."),
                     ("Quel est le risque de taux trop hauts ?", "Un ralentissement de l'activité et de l'emploi."),
                     ("Qu'est-ce qu'un taux réel ?", "Le taux affiché moins l'inflation.")]
        let count = choice == "empty" || choice == "blurred" ? 0 : choice == "one" ? 1 : 8
        let cards = pairs.prefix(count).enumerated().map { ["front": $0.element.0, "back": $0.element.1, "tags": ["Économie"], "item": $0.offset % 2 + 1] as [String: Any] }
        let object: [String: Any] = ["title": "Taux d'intérêt", "cards": cards,
                                     "unreadable": choice == "unreadable" ? [2] : choice == "blurred" ? Array(1...10) : []]
        return String(decoding: try! JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    private static func envelope(_ host: String, _ text: String, _ choice: String) -> Data {
        let object: [String: Any]
        if host.contains("anthropic") {
            object = ["stop_reason": choice == "refused" ? "refusal" : choice == "cut" ? "max_tokens" : "end_turn", "content": [["type": "text", "text": text]]]
        } else if host.contains("openai") {
            let part = choice == "refused" ? ["type": "refusal", "refusal": "non"] : ["type": "output_text", "text": text]
            object = ["status": choice == "cut" ? "incomplete" : "completed", "incomplete_details": ["reason": "max_output_tokens"],
                      "output": [["type": "message", "content": [part]]]]
        } else {
            object = ["choices": [["finish_reason": choice == "cut" ? "length" : "stop", "message": ["role": "assistant", "content": text]]]]
        }
        return try! JSONSerialization.data(withJSONObject: object)
    }

    private static let models: String = {
        let gpt = ["gpt-6.3-astra", "gpt-6.2-sol", "gpt-6.1-terra", "gpt-6-luna"] + (1...30).map { "gpt-5.\($0)-exemple-au-nom-vraiment-long" }
        let claude = ["opus-5-6", "sonnet-5-6", "haiku-5-5"].map {
            #"{"id":"claude-\#($0)","display_name":"Claude \#($0)","capabilities":{"structured_outputs":{"supported":true},"image_input":{"supported":true}}}"#
        }
        return #"{"data":[\#((gpt.map { #"{"id":"\#($0)"}"# } + claude).joined(separator: ","))]}"#
    }()
}
#endif
