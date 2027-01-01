import Foundation
import Observation
import VaultCardsCore

/// IA qui crée les cartes.
enum AIChoice: Hashable {
    case apple, online(AIService)

    var key: String {
        switch self {
        case .apple: "apple"
        case .online(let service): service.rawValue
        }
    }

    init?(key: String) {
        if key == "apple" { self = .apple } else if let service = AIService(rawValue: key) { self = .online(service) } else { return nil }
    }
}

/// Réglages de l'IA sur cet appareil : IA choisie, modèles et accords dans `UserDefaults`, jamais synchronisés ; clés dans le
/// Keychain, dont seuls les 4 derniers caractères sont gardés en mémoire.
@MainActor @Observable
final class AISettings {
    enum Saved { case saved(verified: Bool), failed(String) }

    private(set) var hints: [AIService: String] = [:]
    private(set) var apple = AppleAI.status
    private(set) var checking = false
    private var picked: AIChoice? { didSet { defaults.set(picked?.key, forKey: "ai.choice") } }
    private var models: [AIService: AIModel] = [:]
    /// Services auxquels l'utilisateur accepte d'envoyer son contenu.
    private var agreed: Set<AIService> = []
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        picked = defaults.string(forKey: "ai.choice").flatMap(AIChoice.init(key:))
        agreed = Set((defaults.stringArray(forKey: "ai.agreed") ?? []).compactMap(AIService.init(rawValue:)))
        for service in AIService.allCases {
            if let data = defaults.data(forKey: "ai.model.\(service.rawValue)") {
                models[service] = try? JSONDecoder().decode(AIModel.self, from: data)
            }
        }
        refresh()
    }

    /// À relire au retour dans l'app : l'IA d'Apple peut avoir été activée dans Réglages.
    func refresh() {
        for service in AIService.allCases { hints[service] = APIKeyStore.read(service).map(APIKey.hint) }
        apple = AppleAI.status
    }

    /// Services dont la clé est enregistrée.
    var services: [AIService] { AIService.allCases.filter { hints[$0] != nil } }

    /// Sans choix : une clé déjà enregistrée, sinon l'IA d'Apple si cet appareil peut l'avoir.
    var choice: AIChoice? {
        switch picked {
        case .online(let service) where hints[service] != nil: picked
        case .apple where apple != .incompatible: picked
        default: services.first.map(AIChoice.online) ?? (apple == .incompatible ? nil : .apple)
        }
    }

    func choose(_ choice: AIChoice) { picked = choice }

    // MARK: Modèle

    /// nil : le modèle conseillé par l'app.
    func model(_ service: AIService) -> AIModel? { models[service] }

    func setModel(_ model: AIModel?, for service: AIService) {
        models[service] = model
        defaults.set(model.flatMap { try? JSONEncoder().encode($0) }, forKey: "ai.model.\(service.rawValue)")
    }

    func modelID(_ service: AIService) -> String { models[service]?.id ?? service.recommendedModel }

    func loadModels(_ service: AIService) async throws -> [AIModel] {
        guard let key = APIKeyStore.read(service) else { throw AIFailure.badKey }
        do {
            let reply = try await AINetwork.send(service.modelsRequest(apiKey: key))
            return try service.models(status: reply.status, body: reply.body)
        } catch let error as URLError {
            throw error.code == .cancelled ? CancellationError() : AIFailure(error)
        }
    }

    // MARK: Accord

    func agrees(to service: AIService) -> Bool { agreed.contains(service) }

    func setAgreement(_ on: Bool, to service: AIService) {
        if on { agreed.insert(service) } else { agreed.remove(service) }
        defaults.set(agreed.map(\.rawValue).sorted(), forKey: "ai.agreed")
    }

    // MARK: Clé

    /// Vérifie le format puis la clé auprès du service, et l'enregistre si elle n'est pas refusée.
    func save(_ input: String, for service: AIService) async -> Saved {
        let key: String
        do {
            key = try APIKey.normalized(input, for: service)
        } catch {
            return .failed((error as? LocalizedError)?.errorDescription ?? "Clé invalide.")
        }
        checking = true
        defer { checking = false }
        var check = APIKey.Check.unverified
        if let reply = try? await AINetwork.send(service.keyCheckRequest(apiKey: key)) { check = APIKey.check(service, status: reply.status) }
        // Écran quitté pendant la vérification : rien n'est enregistré.
        if Task.isCancelled { return .failed("") }
        guard check != .refused else { return .failed("\(service.provider) refuse cette clé.") }
        let status = APIKeyStore.save(key, for: service)
        refresh()
        guard status == errSecSuccess else { return .failed("Clé pas enregistrée (erreur \(status)).") }
        return .saved(verified: check == .valid)
    }

    func delete(_ service: AIService) {
        APIKeyStore.delete(service)
        refresh()
    }
}

/// Envoi vers un service d'IA. Aucun contenu ni aucune clé n'est écrit dans un log ou un cache.
enum AINetwork {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 300
        return URLSession(configuration: config)
    }()

    static func send(_ request: URLRequest) async throws -> (status: Int, body: Data) {
        #if DEBUG
        if DemoData.recorded { return try await DemoAI.reply(to: request) }
        #endif
        let (data, response) = try await session.data(for: request)
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
    }
}
