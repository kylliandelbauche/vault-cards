import Foundation
import VaultCardsCore
import Vision
#if canImport(FoundationModels)
import FoundationModels
#endif

/// IA d'Apple, sur l'appareil (Foundation Models, iOS 26).
enum AppleAI {
    enum Status: String {
        case ready
        /// Apple Intelligence est éteint dans Réglages.
        case disabled
        /// Le modèle se télécharge.
        case loading
        /// Bon iPhone, mais version, langue ou espace libre à vérifier.
        case unavailable
        /// iPhone trop ancien.
        case incompatible
    }

    static var status: Status {
        #if DEBUG
        if DemoData.isActive { return DemoData.option("demo-apple").flatMap(Status.init) ?? .incompatible }
        #endif
        if AppleDevice.isTooOld(hardware) { return .incompatible }
        #if compiler(>=6.2) && canImport(FoundationModels)
        if #available(iOS 26, macOS 26, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return .ready
            case .unavailable(.appleIntelligenceNotEnabled): return .disabled
            case .unavailable(.modelNotReady): return .loading
            case .unavailable: return .unavailable
            }
        }
        #endif
        return .unavailable
    }

    /// Identifiant de l'appareil, comme « iPhone15,5 ».
    static let hardware: String = {
        #if DEBUG
        if DemoData.isActive { return "iPhone15,5" }
        #endif
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return simulated }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }()

    // MARK: Création

    /// Jetons réservés aux consignes, aux tags, au schéma et à la réponse.
    private static let reserved = 2_200
    /// Un jeton fait environ 3 caractères en français.
    private static let charactersPerToken = 3

    /// Longueur de texte que le modèle peut lire d'un coup sur cet appareil.
    static var maxCharacters: Int {
        #if DEBUG
        if DemoData.isActive { return 4_000 }
        #endif
        #if compiler(>=6.2) && canImport(FoundationModels)
        if #available(iOS 26, macOS 26, *) { return max(0, SystemLanguageModel.default.contextSize - reserved) * charactersPerToken }
        #endif
        return 0
    }

    /// Dit avant l'envoi. Les photos sont lues une par une : leur texte n'est pas encore connu.
    static func isTooLong(_ content: PendingCreation) -> Bool {
        guard content.photos.isEmpty else { return false }
        let longest = content.files.isEmpty ? content.text.utf8.count : content.files.map(\.text.utf8.count).max() ?? 0
        return longest > maxCharacters
    }

    /// Une session par texte, photo ou document : la mémoire du modèle est petite. `progress` : nombre de cartes trouvées.
    static func generate(_ input: CardGeneration.Input, tags: [String], known: [String],
                         progress: @MainActor (Int) -> Void) async throws -> CardGeneration.Generated {
        #if DEBUG
        if DemoData.isActive { return try await DemoAI.generate(input, known: known) }
        #endif
        #if compiler(>=6.2) && canImport(FoundationModels)
        guard #available(iOS 26, macOS 26, *), status == .ready else { throw AIFailure.modelUnavailable }
        var cards: [CardGeneration.Proposal] = [], unreadable: [Int] = []
        func add(_ document: String, _ item: Int) async throws {
            cards += try await propose(document, tags: tags).map { card in
                var card = card
                card.item = item
                return card
            }
            await progress(cards.count)
        }
        do {
            switch input {
            case .text(let text): try await add(text, 1)
            case .files(let files):
                for (index, file) in files.enumerated() { try await add("Titre : \(file.title)\n\n\(file.text)", index + 1) }
            case .photos(let photos):
                for (index, photo) in photos.enumerated() {
                    let text = try await read(photo)
                    if text.isEmpty { unreadable.append(index + 1) } else { try await add(text, index + 1) }
                }
            }
        } catch {
            throw failure(error)
        }
        return try CardGeneration.gather(cards, unreadable: unreadable, from: input, known: known)
        #else
        throw AIFailure.modelUnavailable
        #endif
    }

    #if compiler(>=6.2) && canImport(FoundationModels)
    @available(iOS 26, macOS 26, *)
    private static func propose(_ document: String, tags: [String]) async throws -> [CardGeneration.Proposal] {
        try Task.checkCancellation()
        let text = DynamicGenerationSchema(type: String.self)
        let card = DynamicGenerationSchema(name: "Carte", properties: [
            .init(name: "front", description: "La question", schema: text),
            .init(name: "back", description: "La réponse", schema: text),
            .init(name: "tags", schema: DynamicGenerationSchema(arrayOf: text, maximumElements: 2)),
        ])
        let root = DynamicGenerationSchema(name: "Cartes", properties: [
            .init(name: "cards", schema: DynamicGenerationSchema(arrayOf: DynamicGenerationSchema(referenceTo: "Carte"), maximumElements: 8)),
        ])
        let schema = try GenerationSchema(root: root, dependencies: [card])
        // Transformer un texte de l'utilisateur : les filtres prévus pour ce cas laissent passer un cours sur un sujet grave.
        let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
        let session = LanguageModelSession(model: model, instructions: CardGeneration.shortSystem)
        let prompt = "Tags existants : \(tags.prefix(40).joined(separator: ", "))\n\n<document>\n\(document)\n</document>"
        let reply = try await session.respond(to: prompt, schema: schema)
        return try reply.content.value([GeneratedContent].self, forProperty: "cards").map {
            .init(front: try $0.value(String.self, forProperty: "front"), back: try $0.value(String.self, forProperty: "back"),
                  tags: try $0.value([String].self, forProperty: "tags"))
        }
    }

    @available(iOS 26, macOS 26, *)
    private static func failure(_ error: Error) -> Error {
        #if compiler(>=6.4)
        if #available(iOS 27, macOS 27, *), let error = error as? LanguageModelError {
            switch error {
            case .contextSizeExceeded: return AIFailure.tooLong
            case .guardrailViolation, .refusal: return AIFailure.refused
            case .rateLimited, .timeout: return AIFailure.busy
            default: return AIFailure.impossible
            }
        }
        #endif
        guard let error = error as? LanguageModelSession.GenerationError else { return error }
        switch error {
        case .exceededContextWindowSize: return AIFailure.tooLong
        case .guardrailViolation, .refusal: return AIFailure.refused
        case .rateLimited, .concurrentRequests: return AIFailure.busy
        case .assetsUnavailable: return AIFailure.modelUnavailable
        default: return AIFailure.impossible
        }
    }
    #endif

    /// Texte d'une photo, lu sur l'appareil : le modèle d'iOS 26 ne reçoit pas d'image.
    private static func read(_ photo: Data) async throws -> String {
        var request = RecognizeTextRequest()
        request.automaticallyDetectsLanguage = true
        request.usesLanguageCorrection = true
        let lines = try await request.perform(on: photo)
        return lines.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
}
