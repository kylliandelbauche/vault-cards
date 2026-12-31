#if os(iOS)
import SwiftData
import SwiftUI
import VaultCardsCore

extension TagStyle: @retroactive Identifiable {
    public var id: String { Tags.key(name) }
}

extension TagStyle {
    var strata: Strata { Strata(tint) }

    /// Cartes sans tag : une bande et une page, mais pas un vrai tag.
    static let untagged = TagStyle(name: "Sans tag", icon: "rectangle.portrait.on.rectangle.portrait", color: TagColor.gray.rawValue)
}

extension TagBook {
    func strata(_ tags: [String]) -> Strata { tags.first.map { style($0).strata } ?? .neutral }
}

/// Pastille d'un tag : icône, emoji, texte court ou première lettre.
struct TagBadge: View {
    enum Look { case deep, onBand, onMain }

    let style: TagStyle
    var size: CGFloat = 42
    var look = Look.deep
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    var body: some View {
        let side = size * min(scale, 1.4)
        mark(side)
            .foregroundStyle(look == .onBand ? Color.primary : .white)
            .frame(width: side, height: side)
            .background(fill, in: RoundedRectangle(cornerRadius: side * (size < 30 ? 0.5 : 0.36)))
            .accessibilityHidden(true)
    }

    private var fill: Color {
        switch look {
        case .deep: style.strata.badge
        case .onBand: Strata.top.opacity(0.75)
        case .onMain: .white.opacity(0.22)
        }
    }

    @ViewBuilder private func mark(_ side: CGFloat) -> some View {
        switch style.mark {
        // Une icône d'une version d'iOS plus récente n'existe pas ici : la première lettre la remplace.
        case .symbol(let name) where UIImage(systemName: name) != nil:
            Image(systemName: name).font(.system(size: side * 0.42, weight: .medium))
        case .emoji(let emoji):
            Text(emoji).font(.system(size: side * 0.5))
        case .text(let text):
            Text(text).font(.system(size: side * (text.count > 2 ? 0.32 : 0.4), weight: .bold)).lineLimit(1)
        case .letter, .symbol:
            Text(style.name.trimmingCharacters(in: .whitespaces).prefix(1).uppercased())
                .font(.system(size: side * 0.44, weight: .bold))
        }
    }
}

/// Bulle d'un tag. Foncée : principal. Contour : ajouté. Pâle : le reste.
struct TagBubble: View {
    enum Look { case main, added, plain }

    let style: TagStyle
    let look: Look
    var fill = Strata.top
    var raised = true
    var tap: (() -> Void)?
    var remove: (() -> Void)?

    var body: some View {
        HStack(spacing: 0) {
            if let tap { Button(action: tap) { label } } else { label }
            if let remove {
                Button(action: remove) {
                    Image(systemName: "xmark").font(.caption.weight(.bold)).opacity(0.75)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Retirer \(style.name)")
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(look == .main ? Color.white : .primary)
        .background {
            Capsule().fill(look == .main ? style.strata.badge : fill)
                .shadow(color: raised ? Strata.shadow : .clear, radius: 5, y: 4)
        }
        .overlay {
            if look == .added { Capsule().strokeBorder(style.strata.accent, lineWidth: 2.5).allowsHitTesting(false) }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private var label: some View {
        HStack(spacing: Space.s) {
            TagBadge(style: style, size: 28, look: look == .main ? .onMain : .deep)
            Text(style.name).font(.subheadline.weight(.semibold)).lineLimit(1).frame(maxWidth: 190).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.leading, 7).padding(.trailing, remove == nil ? 14 : 0)
        .frame(minHeight: 44)
        .contentShape(Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(style.name)
        .accessibilityValue(look == .main ? "Tag principal" : look == .added ? "Ajouté" : "")
        .accessibilityAddTraits(look == .plain ? [] : .isSelected)
    }
}

/// Tags d'une carte dans un formulaire : ceux de la carte et les derniers utilisés, sur une ligne qui glisse. « + » ouvre
/// la liste. Toucher un tag l'ajoute, toucher un tag ajouté le rend principal ; rien ne change de place.
struct TagBlock: View {
    var title = "Tag"
    @Binding var tags: [String]

    @Query private var cards: [StoredCard]
    @Environment(\.tagBook) private var book
    @State private var line: [String] = []
    @State private var choosing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            StrataLabel(title)
            if line.isEmpty {
                Button { choosing = true } label: {
                    Label("Ajouter un tag", systemImage: "plus").font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 48).raised(Capsule())
                }
                .buttonStyle(PressStyle())
            } else {
                HStack(spacing: Space.s) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Space.s) {
                            ForEach(line, id: \.self, content: bubble)
                        }
                        .padding(.vertical, 10)
                    }
                    .faded(.horizontal)
                    .padding(.vertical, -10)
                    RoundButton("Ajouter un tag", "plus") { choosing = true }
                }
            }
        }
        .onAppear { if line.isEmpty { fill() } }
        .onChange(of: tags) { fill() }
        .sheet(isPresented: $choosing) { CardTagsSheet(tags: $tags) }
    }

    private func bubble(_ name: String) -> some View {
        let index = tags.firstIndex { Tags.same($0, name) }
        return TagBubble(style: book.style(name), look: index == nil ? .plain : index == 0 ? .main : .added) {
            withAnimation(.smooth) { tags = Tags.touching(name, in: tags) }
        } remove: {
            withAnimation(.smooth) { tags.removeAll { Tags.same($0, name) } }
        }
        .showingRemove(index != nil)
    }

    /// Un tag encore absent de la ligne arrive en tête ; les autres gardent leur place.
    private func fill() {
        let known = line.isEmpty ? Tags.recent(cards.map(\.card)) + book.known.sorted(by: Tags.byName) : line
        var seen = Set<String>()
        line = (tags.filter { tag in !line.contains { Tags.same($0, tag) } } + known).filter { seen.insert(Tags.key($0)).inserted }
    }
}

private extension TagBubble {
    func showingRemove(_ shown: Bool) -> TagBubble {
        var copy = self
        if !shown { copy.remove = nil }
        return copy
    }
}
#endif
