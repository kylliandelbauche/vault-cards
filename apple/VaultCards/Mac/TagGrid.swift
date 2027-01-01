#if os(macOS)
import SwiftUI
import VaultCardsCore

/// « Mes tags » : les tags les plus fournis en grille (6 au plus, taille fixe : rien ne bouge en dessous). Un tap
/// lance la session du tag ; « Tout voir » ouvre la page de tous les tags.
struct TagGrid<Destination: View>: View {
    let tags: [TagCount]
    let study: (String) -> Void
    @ViewBuilder let destination: () -> Destination
    @Environment(\.dynamicTypeSize) private var typeSize

    private static var limit: Int { 6 }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            NavigationLink {
                destination()
            } label: {
                HStack(alignment: .firstTextBaseline) {
                    Text("Mes tags").font(.title3.bold()).foregroundStyle(.primary)
                    Spacer()
                    Text(tags.count > Self.limit && !typeSize.isAccessibilitySize ? "Tout voir (\(tags.count))" : "Tout voir")
                        .lineLimit(1)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                }
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Tous les tags")
            .accessibilityValue("\(tags.count)")
            // Grandes tailles de texte : une tuile par ligne, pour lire le nom du tag en entier.
            let columns = typeSize.isAccessibilitySize
                ? [GridItem(.flexible())]
                : [GridItem(.adaptive(minimum: 150), spacing: Space.m)]
            LazyVGrid(columns: columns, spacing: Space.m) {
                ForEach(tags.prefix(Self.limit), id: \.name) { tag in
                    Button { study(tag.name) } label: { TagTile(tag: tag) }
                        .buttonStyle(CardButtonStyle())
                        .accessibilityLabel(tag.today > 0
                            ? "\(tag.name), \(tag.today) à revoir"
                            : "\(tag.name), à jour")
                }
            }
        }
    }
}

private struct TagTile: View {
    let tag: TagCount

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(tag.name).font(.headline).lineLimit(1)
                Spacer(minLength: 4)
                Text("\(tag.total)").font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                    .accessibilityLabel("\(tag.total) carte\(tag.total > 1 ? "s" : "")")
            }
            Group {
                if tag.today > 0 {
                    Text("\(tag.today) à revoir").monospacedDigit()
                } else {
                    Label("À jour", systemImage: "checkmark")
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }
}
#endif
