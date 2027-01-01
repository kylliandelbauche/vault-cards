import XCTest
@testable import VaultCardsCore

/// Listes enregistrées d'après la documentation de chaque service : aucun appel réel.
final class AIModelsTests: XCTestCase {
    func ids(_ service: AIService, _ json: String) throws -> [String] { try service.models(status: 200, body: Data(json.utf8)).map(\.id) }

    func testRequestsCarryTheKeyInAHeaderOnly() {
        for service in AIService.allCases {
            for r in [service.modelsRequest(apiKey: "secret"), service.keyCheckRequest(apiKey: "secret")] {
                XCTAssertEqual(r.httpMethod, "GET")
                XCTAssertEqual(r.url?.scheme, "https")
                XCTAssertEqual(r.url?.host, service.endpoint.host)
                XCTAssertFalse(r.url!.absoluteString.contains("secret"))
                XCTAssertEqual(r.value(forHTTPHeaderField: service == .claude ? "x-api-key" : "authorization"),
                               service == .claude ? "secret" : "Bearer secret")
            }
        }
        // La liste d'OpenRouter est publique : elle ne dit rien de la clé.
        XCTAssertEqual(AIService.openRouter.keyCheckRequest(apiKey: "k").url?.path, "/api/v1/key")
    }

    func testClaudeKeepsModelsThatReadPhotosAndFollowASchema() throws {
        func model(_ id: String, _ schema: Bool, _ image: Bool) -> String {
            #"{"id":"\#(id)","display_name":"Nom \#(id)","capabilities":{"structured_outputs":{"supported":\#(schema)},"image_input":{"supported":\#(image)}}}"#
        }
        let json = #"{"data":[\#(model("a", true, true)),\#(model("b", false, true)),\#(model("c", true, false)),{"id":"d"}]}"#
        XCTAssertEqual(try AIService.claude.models(status: 200, body: Data(json.utf8)), [AIModel(id: "a", name: "Nom a")])
    }

    func testOpenAIKeepsTextModels() throws {
        let all = ["gpt-6.2-sol", "gpt-6.2-sol-2026-11-02", "gpt-6-luna", "gpt-image-3", "gpt-realtime-2", "gpt-4o-transcribe", "gpt-3.5-turbo",
                   "gpt-4", "gpt-4-turbo", "text-embedding-3-small", "whisper-1", "gpt-6-cyber", "sora-2"]
        let json = #"{"data":[\#(all.map { #"{"id":"\#($0)"}"# }.joined(separator: ","))]}"#
        XCTAssertEqual(try ids(.openAI, json), ["gpt-6.2-sol", "gpt-6-luna"])
    }

    func testMistralShowsEachModelOnce() throws {
        func model(_ id: String, _ name: String, vision: Bool = true, end: String = "null") -> String {
            #"{"id":"\#(id)","name":"\#(name)","deprecation":\#(end),"capabilities":{"completion_chat":true,"vision":\#(vision)}}"#
        }
        let json = #"{"data":[\#([model("mistral-large-latest", "mistral-large-4-0"), model("mistral-large-4-0", "mistral-large-4-0"), model("old", "old", end: #""2026-10-31T00:00:00Z""#), model("code", "code", vision: false)].joined(separator: ","))]}"#
        XCTAssertEqual(try AIService.mistral.models(status: 200, body: Data(json.utf8)),
                       [AIModel(id: "mistral-large-latest", name: "mistral-large-4-0")])
    }

    func testOpenRouterNeverOffersGemini() throws {
        func model(_ id: String, input: String = "image", option: String = "structured_outputs") -> String {
            #"{"id":"\#(id)","name":"\#(id)","architecture":{"input_modalities":["text","\#(input)"]},"supported_parameters":["\#(option)"]}"#
        }
        let all = [model("openai/gpt-6.2-sol"), model("google/gemini-3-pro"), model("~google/gemini-flash-latest"), model("openrouter/auto"),
                   model("openai/gpt-6.2-sol:batch"), model("a/text", input: "text"), model("a/free", option: "tools")]
        XCTAssertEqual(try ids(.openRouter, #"{"data":[\#(all.joined(separator: ","))]}"#), ["openai/gpt-6.2-sol"])
    }

    func testListErrorsUseTheSameMessages() {
        for service in AIService.allCases {
            XCTAssertThrowsError(try service.models(status: 401, body: Data())) { XCTAssertEqual($0 as? AIFailure, .badKey) }
            XCTAssertThrowsError(try service.models(status: 200, body: Data("x".utf8))) { XCTAssertEqual($0 as? AIFailure, .impossible) }
        }
    }
}
