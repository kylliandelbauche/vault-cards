import Foundation

/// Réponse affichée d'un seul bloc : retours à la ligne gardés, bords nettoyés.
public enum AnswerText {
    public static func display(_ answer: String) -> String {
        answer.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n").map(bullet).joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// « - point » ou « * point » s'affiche avec une puce.
    private static func bullet(_ line: String) -> String {
        line.replacingOccurrences(of: #"^(\s*)[-*]\s+"#, with: "$1• ", options: .regularExpression)
    }
}
