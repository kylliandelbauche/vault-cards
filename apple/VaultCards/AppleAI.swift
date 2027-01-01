import Foundation
import VaultCardsCore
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
}
