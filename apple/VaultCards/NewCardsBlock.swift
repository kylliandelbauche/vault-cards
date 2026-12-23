import SwiftUI

/// Les façons de créer des cartes. Une rangée si les cinq choix tiennent, une liste sinon.
struct NewCardsBlock: View {
    let create: (NewCardSource) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Nouvelles cartes").font(.title3.bold()).accessibilityAddTraits(.isHeader)
            #if os(macOS)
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
            #else
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.xs) { buttons(inRow: true) }.padding(.horizontal, Space.s)
                VStack(spacing: 0) { buttons(inRow: false) }
            }
            .buttonStyle(.plain)
            .cardSurface(padding: 0)
            #endif
        }
    }

    #if os(iOS)
    private func buttons(inRow: Bool) -> some View {
        ForEach(NewCardSource.allCases) { source in
            if !inRow && source != .manual { Divider().padding(.leading) }
            Button { create(source) } label: {
                Group {
                    if inRow {
                        VStack(spacing: Space.s) {
                            Image(systemName: source.systemImage).font(.title2).foregroundStyle(.tint)
                                .frame(minHeight: 26)
                            Text(source.title).font(.footnote.weight(.medium))
                        }
                        .fixedSize()
                        .padding(.horizontal, Space.xs)
                        .frame(minWidth: 44, maxWidth: .infinity, minHeight: 76)
                    } else {
                        Label(source.title, systemImage: source.systemImage)
                            .multilineTextAlignment(.leading)
                            .padding(.horizontal)
                            .padding(.vertical, Space.s)
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    }
                }
                .contentShape(Rectangle())
            }
            .accessibilityLabel(source.accessibilityLabel)
        }
    }
    #endif
}
