#if os(macOS)
import SwiftUI

/// Les façons de créer des cartes. Une rangée si les cinq choix tiennent, une liste sinon.
struct NewCardsBlock: View {
    let create: (NewCardSource) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Nouvelles cartes").font(.title3.bold()).accessibilityAddTraits(.isHeader)
            // Des blocs séparés : chacun dit ce qu'il attend.
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: Space.m, alignment: .top)], spacing: Space.m) {
                ForEach(NewCardSource.allCases) { source in
                    Button { create(source) } label: {
                        HStack(spacing: Space.m) {
                            Image(systemName: source.systemImage).font(.title2).foregroundStyle(.tint).frame(width: 28)
                            VStack(alignment: .leading, spacing: Space.xs) {
                                Text(source.title).font(.headline)
                                Text(source.detail).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .buttonStyle(CardButtonStyle(padding: Space.m, radius: Radius.field))
                    .accessibilityLabel(source.accessibilityLabel)
                }
            }
        }
    }

}
#endif
