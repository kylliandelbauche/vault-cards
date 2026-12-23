import SwiftUI
import VaultCardsCore

/// Bloc du jour : file du jour ou prochaine échéance, puis 3 compteurs.
struct TodayCard<Footer: View>: View {
    let day: DayCounts
    let now: Millis
    @ViewBuilder let footer: () -> Footer
    /// Le grand chiffre suit la taille de texte choisie dans Réglages (Dynamic Type), comme le reste de l'écran.
    @ScaledMetric(relativeTo: .largeTitle) private var bigSize: CGFloat = 52
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            if day.today > 0 {
                // Grandes tailles d'accessibilité : le libellé passe sous le chiffre au lieu de se couper.
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Space.s))
                layout {
                    Text("\(day.today)").font(.system(size: bigSize, weight: .bold, design: .rounded)).monospacedDigit()
                    Text("\(day.today > 1 ? "cartes" : "carte") à revoir aujourd'hui").font(.title3.weight(.semibold))
                }
                .accessibilityElement(children: .combine)
            } else {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Aucune carte à revoir aujourd'hui").font(.title2.weight(.semibold))
                    if let due = day.nextDueAt {
                        // Seul le texte du délai change chaque minute. Les files restent intactes.
                        TimelineView(.periodic(from: Date(millis: now), by: 60)) { tick in
                            Text("Prochaine révision dans \(delayLabel(from: tick.date.millis, to: due)).")
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text("Tout est à jour.").foregroundStyle(.secondary)
                    }
                }
            }
            Divider()
            if typeSize.isAccessibilitySize {
                // Trois colonnes ne tiennent plus : une ligne par compteur, libellé à gauche et chiffre à droite.
                VStack(spacing: Space.m) { counters(stacked: true) }
            } else {
                HStack(spacing: 0) { counters(stacked: false) }
            }
            footer()
        }
        .cardSurface(padding: Space.xl)
    }

    @ViewBuilder private func counters(stacked: Bool) -> some View {
        Counter(value: day.due, label: "À revoir", color: .orange, stacked: stacked)
        Counter(value: day.fresh, label: "Nouvelles", color: .blue, stacked: stacked)
        Counter(value: day.mastered, label: "Maîtrisées", color: .green, stacked: stacked)
    }
}

/// Compteur du bloc du jour : chiffre neutre, pastille de couleur décorative devant le libellé.
private struct Counter: View {
    let value: Int
    let label: String
    let color: Color
    let stacked: Bool

    var body: some View {
        let dot = Circle().fill(color).frame(width: 7, height: 7).accessibilityHidden(true)
        let name = Text(label).foregroundStyle(.secondary)
        Group {
            if stacked {
                HStack(spacing: Space.s) {
                    dot
                    name
                    Spacer(minLength: Space.s)
                    Text("\(value)").bold().monospacedDigit()
                }
                .font(.title3)
            } else {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("\(value)").font(.title2.bold()).monospacedDigit()
                    HStack(spacing: Space.s) {
                        dot
                        name.font(.subheadline).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// « Commencer à étudier » (file du jour), sinon « Réviser à nouveau » (révision libre). Seule couleur forte de l'écran.
struct StartButton: View {
    let today: Int
    let action: () -> Void

    var body: some View {
        let icon = today > 0 ? "play.fill" : "arrow.counterclockwise"
        let label = Label(today > 0 ? "Commencer à étudier" : "Réviser à nouveau", systemImage: icon)
        Button(action: action) {
            #if os(iOS)
            // Toujours sur une ligne : aux grandes tailles de texte, un libellé court remplace le long, plutôt
            // qu'un bouton sur deux lignes qui mange l'écran.
            ViewThatFits(in: .horizontal) {
                label.lineLimit(1)
                Label(today > 0 ? "Étudier" : "Réviser", systemImage: icon).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 34)
            .accessibilityLabel(today > 0 ? "Commencer à étudier" : "Réviser à nouveau")
            #else
            label.padding(.horizontal, Space.s)
            #endif
        }
        .controlSize(.large)
        .keyboardShortcut(.defaultAction)
        .modifier(PrimaryStyle(prominent: today > 0))
    }
}
