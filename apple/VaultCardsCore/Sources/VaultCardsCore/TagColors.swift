import Foundation

/// Couleur sRVB, composantes de 0 à 1.
public struct RGB: Equatable, Hashable, Sendable {
    public var r, g, b: Double

    public init(r: Double, g: Double, b: Double) { (self.r, self.g, self.b) = (r, g, b) }

    public init(_ hex: UInt32) {
        self.init(r: Double((hex >> 16) & 0xFF) / 255, g: Double((hex >> 8) & 0xFF) / 255, b: Double(hex & 0xFF) / 255)
    }

    /// « #RRVVBB », la forme du journal. nil pour tout autre texte.
    public init?(hex: String) {
        guard hex.count == 7, hex.first == "#", hex.dropFirst().allSatisfy(\.isHexDigit),
              let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        self.init(value)
    }

    public var hex: String {
        let byte = { (v: Double) in Int((min(1, max(0, v)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(r), byte(g), byte(b))
    }

    public func mix(_ other: RGB, _ share: Double) -> RGB {
        RGB(r: r + (other.r - r) * share, g: g + (other.g - g) * share, b: b + (other.b - b) * share)
    }

    /// Contraste WCAG entre deux couleurs, de 1 à 21.
    public func contrast(with other: RGB) -> Double {
        let (a, b) = (luminance, other.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    private var luminance: Double { 0.2126 * Self.linear(r) + 0.7152 * Self.linear(g) + 0.0722 * Self.linear(b) }
    private static func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
    private static func gamma(_ v: Double) -> Double { v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055 }

    /// Même teinte, clarté et saturation OKLCH bornées. La saturation baisse encore si la couleur sort de l'écran.
    /// Formules : https://bottosson.github.io/posts/oklab/
    func bounded(lightness: ClosedRange<Double>, chroma: Double) -> RGB {
        let (lr, lg, lb) = (Self.linear(r), Self.linear(g), Self.linear(b))
        let l = cbrt(0.4122214708 * lr + 0.5363325363 * lg + 0.0514459929 * lb)
        let m = cbrt(0.2119034982 * lr + 0.6806995451 * lg + 0.1073969566 * lb)
        let s = cbrt(0.0883024619 * lr + 0.2817188376 * lg + 0.6299787005 * lb)
        let light = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        let a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let bb = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        let target = min(lightness.upperBound, max(lightness.lowerBound, light)), hue = atan2(bb, a)
        var c = min(chroma, hypot(a, bb))
        while true {
            let color = Self.oklab(target, c * cos(hue), c * sin(hue))
            if c < 0.002 || [color.r, color.g, color.b].allSatisfy({ (-0.0005...1.0005).contains($0) }) {
                return RGB(r: min(1, max(0, color.r)), g: min(1, max(0, color.g)), b: min(1, max(0, color.b)))
            }
            c *= 0.95
        }
    }

    private static func oklab(_ light: Double, _ a: Double, _ b: Double) -> RGB {
        let l = pow(light + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m = pow(light - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s = pow(light - 0.0894841775 * a - 1.2914855480 * b, 3)
        return RGB(r: gamma(max(0, 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s)),
                   g: gamma(max(0, -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s)),
                   b: gamma(max(0, -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)))
    }
}

/// Les deux couleurs d'un tag : `base` pour les fonds, avec du texte noir ; `deep` pour l'icône, avec du blanc.
public struct TagTint: Equatable, Hashable, Sendable {
    public let base, deep: RGB

    public init(_ color: TagColor) {
        switch color {
        case .blue: (base, deep) = (RGB(0x7FA2FF), RGB(0x2F55D4))
        case .pink: (base, deep) = (RGB(0xFF9DB0), RGB(0xC2274B))
        case .green: (base, deep) = (RGB(0x6FD6B4), RGB(0x0F7A5A))
        case .orange: (base, deep) = (RGB(0xFFC27A), RGB(0xA85800))
        case .purple: (base, deep) = (RGB(0xC6A6FF), RGB(0x7440CC))
        case .gray: (base, deep) = (RGB(0xD3D7DF), RGB(0x565D6B))
        }
    }

    /// Couleur libre : éclaircie pour les fonds, foncée pour l'icône.
    public init(custom: RGB) {
        base = custom.bounded(lightness: 0.76...0.90, chroma: 0.14)
        deep = custom.bounded(lightness: 0.30...0.50, chroma: 0.2)
    }
}
