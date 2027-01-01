#if DEBUG
import Foundation
import VaultCardsCore

/// Réponses enregistrées des services, pour les exemples : rien ne part sur le réseau. Une clé qui contient « refus » est
/// refusée. `-demo-ai=…` choisit la réponse d'un envoi, `-demo-wait=…` sa durée en secondes.
enum DemoAI {
    static func reply(to request: URLRequest) async throws -> (status: Int, body: Data) {
        let key = request.value(forHTTPHeaderField: "x-api-key") ?? request.value(forHTTPHeaderField: "authorization") ?? ""
        if request.httpMethod == "GET" {
            try await Task.sleep(for: .seconds(0.6))
            if key.contains("refus") { return (401, Data()) }
            return (200, Data(models.utf8))
        }
        throw URLError(.notConnectedToInternet)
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
