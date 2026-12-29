import Foundation

/// Réponse découpée en couches, une par paragraphe. Le texte n'est jamais coupé au milieu d'un paragraphe.
public enum AnswerLayers {
    /// Une réponse d'un ou quelques mots s'affiche en très grand.
    static let shortLength = 24

    public static func split(_ answer: String) -> [String] {
        let lines = answer.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        let blank = { (s: String) in s.allSatisfy(\.isWhitespace) }
        // Des lignes vides séparent les paragraphes. Sans elles, chaque ligne en est un.
        let trimmed = lines.drop(while: blank).reversed().drop(while: blank).reversed()
        let spaced = trimmed.contains(where: blank)
        var parts: [[String]] = []
        var open = false
        for line in trimmed {
            if blank(line) {
                open = false
                continue
            }
            // Une liste reste avec la phrase qui l'introduit.
            if !parts.isEmpty && (open && (spaced || isListItem(line))) {
                parts[parts.count - 1].append(bullet(line))
            } else {
                parts.append([bullet(line)])
            }
            open = true
        }
        return parts.map { $0.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    public static func isShort(_ layers: [String]) -> Bool {
        layers.count == 1 && layers[0].count <= shortLength && !layers[0].contains("\n")
    }

    /// « - point » ou « * point » s'affiche avec une puce.
    static func bullet(_ line: String) -> String {
        line.replacingOccurrences(of: #"^(\s*)[-*]\s+"#, with: "$1• ", options: .regularExpression)
    }

    static func isListItem(_ line: String) -> Bool {
        line.range(of: #"^\s*([-*•–]|\d{1,2}[.)])\s+"#, options: .regularExpression) != nil
    }
}
