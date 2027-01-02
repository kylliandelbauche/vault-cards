import Foundation

/// Libellé d'une carte sans note source (carte manuelle), comme `MANUAL_CARD_LABEL` de la PWA.
public let manualCardLabel = "Carte perso"

public extension Card {
    /// Ligne de titre en révision (CardView.tsx) : titre de la source, sinon nom de fichier humanisé, sinon
    /// « Carte perso ». Jamais le chemin local.
    var displayTitle: String {
        let title = SourceTitle.trim(sourceTitle ?? "")
        if !title.isEmpty { return title }
        if let path = sourcePath, !path.isEmpty { return SourceTitle.fromFileName(path) }
        return manualCardLabel
    }

    /// Tags affichés : noms tels quels, sans vide ni doublon (casse ignorée), dans l'ordre de la carte.
    var displayTags: [String] {
        var seen = Set<String>()
        return tags.filter { !SourceTitle.trim($0).isEmpty && seen.insert(Tags.key($0)).inserted }
    }
}

/// Bilan d'une session : nombre de chaque note donnée (DoneScreen.tsx).
public struct SessionTally: Equatable, Sendable {
    public var again = 0, hard = 0, good = 0

    public init() {}

    public var total: Int { again + hard + good }

    public mutating func add(_ rating: Rating) {
        switch rating {
        case .again: again += 1
        case .hard: hard += 1
        case .good: good += 1
        }
    }
}

/// Date de la dernière synchro : « À l'instant », « Aujourd'hui, 9:38 », « Hier, 21:12 », « 12 décembre, 21:12 ».
public func syncDateLabel(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
    if now.timeIntervalSince(date) < 60 { return "À l'instant" }
    let time = calendar.dateComponents([.hour, .minute], from: date)
    let clock = String(format: "%d:%02d", time.hour ?? 0, time.minute ?? 0)
    let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
    if days == 0 { return "Aujourd'hui, \(clock)" }
    if days == 1 { return "Hier, \(clock)" }
    let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
    let style = Date.FormatStyle(locale: Locale(identifier: "fr_FR"), calendar: calendar, timeZone: calendar.timeZone).day().month(.wide)
    return "\(date.formatted(sameYear ? style : style.year())), \(clock)"
}
