import Foundation

/// Mots trouvés par une recherche, à surligner, et extrait de texte qui les montre.
public enum Found {
    /// Passages de `text` égaux à un mot de `query`, sans accents ni casse, sans chevauchement.
    public static func ranges(of query: String, in text: String) -> [Range<String.Index>] {
        var found: [Range<String.Index>] = []
        for word in query.split(whereSeparator: \.isWhitespace) {
            var start = text.startIndex
            while let range = text.range(of: word, options: [.caseInsensitive, .diacriticInsensitive],
                                         range: start..<text.endIndex, locale: Locale(identifier: "fr")), !range.isEmpty {
                if !found.contains(where: { $0.overlaps(range) }) { found.append(range) }
                start = range.upperBound
            }
        }
        return found.sorted { $0.lowerBound < $1.lowerBound }
    }

    /// Une ligne autour du premier mot trouvé, coupée entre deux mots. Sans mot trouvé, le début du texte.
    public static func excerpt(_ text: String, query: String, before: Int = 18) -> String {
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard let first = ranges(of: query, in: line).first,
              line.distance(from: line.startIndex, to: first.lowerBound) > before else { return line }
        let cut = line.index(first.lowerBound, offsetBy: -before)
        let start = line[cut..<first.lowerBound].firstIndex(of: " ").map { line.index(after: $0) } ?? first.lowerBound
        return "… " + line[start...]
    }
}
