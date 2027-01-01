import Foundation

/// Modèle d'iPhone, pour dire si l'IA d'Apple peut y marcher : Apple répond la même chose pour un iPhone trop ancien et
/// pour un réglage à changer.
public enum AppleDevice {
    /// `hardware` : identifiant comme « iPhone15,5 ». Compatibles : iPhone 15 Pro et Pro Max, puis iPhone 16 et plus récents.
    /// Un autre appareil n'est pas jugé ici.
    public static func isTooOld(_ hardware: String) -> Bool {
        guard hardware.hasPrefix("iPhone"), let major = Int(hardware.dropFirst(6).prefix { $0.isNumber }) else { return false }
        return major < 16
    }

    /// Nom vendu des iPhone trop anciens. nil : inconnu.
    public static func name(_ hardware: String) -> String? { names[hardware] }

    private static let names = [
        "iPhone11,2": "iPhone XS", "iPhone11,4": "iPhone XS Max", "iPhone11,6": "iPhone XS Max", "iPhone11,8": "iPhone XR",
        "iPhone12,1": "iPhone 11", "iPhone12,3": "iPhone 11 Pro", "iPhone12,5": "iPhone 11 Pro Max", "iPhone12,8": "iPhone SE",
        "iPhone13,1": "iPhone 12 mini", "iPhone13,2": "iPhone 12", "iPhone13,3": "iPhone 12 Pro", "iPhone13,4": "iPhone 12 Pro Max",
        "iPhone14,2": "iPhone 13 Pro", "iPhone14,3": "iPhone 13 Pro Max", "iPhone14,4": "iPhone 13 mini", "iPhone14,5": "iPhone 13",
        "iPhone14,6": "iPhone SE", "iPhone14,7": "iPhone 14", "iPhone14,8": "iPhone 14 Plus",
        "iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max", "iPhone15,4": "iPhone 15", "iPhone15,5": "iPhone 15 Plus",
    ]
}
