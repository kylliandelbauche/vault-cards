#if os(iOS)
import SwiftData
import SwiftUI
import VaultCardsCore

/// « À trier » : les cartes proposées par l'IA, une par une. À gauche jeter, à droite garder.
struct SortView: View {
    @Query private var cards: [StoredCard]

    @Environment(\.modelContext) private var context
    @Environment(SyncService.self) private var sync
    @Environment(Notices.self) private var notices
    @Environment(\.dismiss) private var dismiss
    @Environment(\.tagBook) private var book
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var editing: StoredCard?
    @State private var confirmingAll = false
    @State private var drag: CGFloat = 0
    @State private var horizontal: Bool?
    @State private var leaving = false

    private var drafts: [StoredCard] {
        cards.filter { $0.deletedAt == nil && $0.status == CardStatus.draft.rawValue }
            .sorted { ($0.createdAt ?? .distantPast, $0.id) < ($1.createdAt ?? .distantPast, $1.id) }
    }

    var body: some View {
        let drafts = self.drafts
        let strata = book.strata(drafts.first?.card.displayTags ?? [])
        VStack(spacing: Space.m) {
            HStack(spacing: Space.s) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("À trier").font(.title.bold()).accessibilityAddTraits(.isHeader)
                    Text(drafts.count > 1 ? "\(drafts.count) cartes proposées par l'IA" : "1 carte proposée par l'IA")
                        .font(.subheadline).contentTransition(.numericText())
                }
                Spacer()
                if drafts.count > 1 {
                    Button { confirmingAll = true } label: {
                        Text("Tout garder").font(.subheadline.weight(.semibold)).padding(.horizontal, Space.l)
                            .frame(minHeight: 44).floating(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                RoundButton("Fermer", "xmark") { dismiss() }
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .padding(.horizontal, 20).padding(.top, Space.s).column()
            if let draft = drafts.first { proposal(draft, strata) } else { Spacer() }
        }
        .background(strata.page.ignoresSafeArea())
        .animation(.smooth, value: strata)
        .onChange(of: drafts.isEmpty) { _, empty in if empty { dismiss() } }
        .sheet(item: $editing) { EditCardSheet(card: $0) }
        .alert("Garder les \(drafts.count) cartes ?", isPresented: $confirmingAll) {
            Button("Annuler", role: .cancel) {}
            Button("Tout garder") {
                CardActions.accept(drafts, context, sync)
                notices.show("\(cardCount(drafts.count)) ajoutées")
            }
        } message: {
            Text("Elles entrent dans tes révisions sans être relues.")
        }
    }

    private func proposal(_ draft: StoredCard, _ strata: Strata) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                StrataStack {
                    VStack(alignment: .leading, spacing: Space.m) {
                        Text(draft.card.displayTitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        Text(draft.front).font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(24)
                    .stratum(0, fill: Strata.top)
                    Text(AnswerText.display(draft.back)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 24).padding(.vertical, 18)
                        .stratum(1, fill: strata.layer(0))
                }
                TagBlock(tags: Binding(get: { draft.card.displayTags }, set: { CardActions.set($0, on: [draft], context, sync) }))
            }
            .padding(.horizontal, Strata.gutter).padding(.bottom, Space.xl).column()
            .offset(x: drag)
            .rotationEffect(reduceMotion ? .zero : .degrees(Double(drag / 28)), anchor: .bottom)
            .simultaneousGesture(DragGesture(minimumDistance: 14)
                .onChanged { value in
                    guard !leaving else { return }
                    if horizontal == nil { horizontal = abs(value.translation.width) > abs(value.translation.height) }
                    if horizontal == true { drag = value.translation.width }
                }
                .onEnded { _ in
                    if drag > 100 { decide(draft, keep: true) }
                    else if drag < -100 { decide(draft, keep: false) }
                    else { withAnimation(.bouncy) { drag = 0 } }
                    horizontal = nil
                })
        }
        .id(draft.id)
        .scrollDisabled(horizontal == true)
        .scrollBounceBehavior(.basedOnSize)
        .scrollClipDisabled(drag != 0)
        .overlay(alignment: .bottom) { NoticeBubble() }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: Space.s) {
                action("Jeter", "trash", active: drag < -100) { decide(draft, keep: false) }
                action("Modifier", "pencil", active: false) { editing = draft }
                action("Garder", "checkmark", active: drag > 100) { decide(draft, keep: true) }
            }
            .disabled(leaving)
            .padding(.horizontal, Strata.gutter).padding(.vertical, Space.s).column()
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
    }

    private func action(_ title: String, _ icon: String, active: Bool, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.headline)
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
            }
            .foregroundStyle(active ? Strata.onInk : Color.primary)
            .frame(maxWidth: .infinity, minHeight: 62)
            .floating(RoundedRectangle(cornerRadius: 24), active: active)
        }
        .buttonStyle(.plain)
    }

    private func decide(_ draft: StoredCard, keep: Bool) {
        guard !leaving else { return }
        leaving = true
        withAnimation(reduceMotion ? .default : .easeIn(duration: 0.18)) {
            if !reduceMotion { drag = keep ? 700 : -700 }
        } completion: {
            drag = 0
            leaving = false
            if keep {
                CardActions.accept([draft], context, sync)
            } else {
                CardActions.delete(draft, as: "Carte jetée", context, sync, notices)
            }
        }
    }
}
#endif
