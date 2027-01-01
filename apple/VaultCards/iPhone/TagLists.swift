#if os(iOS)
import SwiftData
import SwiftUI
import VaultCardsCore

/// Une ligne de tag : icône, nom, détail et marque de choix.
struct TagLineRow: View {
    var style: TagStyle?
    let name: String
    let detail: String
    /// nil : la ligne agit tout de suite, sans case.
    var on: Bool?
    var query = ""
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Très grand texte : le détail passe sous le nom.
        let line = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: Space.s))
        HStack(spacing: Space.m) {
            if let style { TagBadge(style: style, size: 32) }
            line {
                Text(highlighted(name, query)).font(.body.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                if !typeSize.isAccessibilitySize { Spacer(minLength: Space.s) }
                Text(detail).font(.subheadline).foregroundStyle(Strata.muted)
            }
            if typeSize.isAccessibilitySize { Spacer(minLength: Space.s) }
            if let on {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 26, weight: .light))
                    .foregroundStyle(on ? AnyShapeStyle(Strata.ink) : AnyShapeStyle(.secondary))
            }
        }
        .padding(.vertical, Space.s)
        .frame(minHeight: 60)
        .padding(.horizontal, 20)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on == true ? .isSelected : [])
    }
}

/// Lignes posées sur un même fond.
struct RowGroup<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        LazyVStack(spacing: 0, content: content).buttonStyle(.plain)
            .clipShape(RoundedRectangle(cornerRadius: 28))
            .raised(RoundedRectangle(cornerRadius: 28))
    }
}

/// Une recherche sans résultat le dit, au lieu de laisser la page vide.
private struct NoTagFound: View {
    var body: some View {
        Text("Aucun tag trouvé").font(.headline).padding(20).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Tous les tags, A à Z : ceux des cartes et ceux réglés sans carte.
@MainActor private func allTags(_ cards: [StoredCard], _ book: TagBook) -> [TagChoice] {
    Tags.shelf(Tags.choices(cards.map(\.card)).map { TagCount(name: $0.name, total: $0.cards, today: 0) }, styles: book.styles)
        .map { TagChoice(name: $0.name, cards: $0.total) }.sorted { Tags.byName($0.name, $1.name) }
}

/// Choisir des tags existants : un seul, pris au toucher, ou plusieurs avec le bouton du bas.
struct TagPickSheet: View {
    let title: String
    let note: String?
    /// Texte du bouton. nil : un seul tag, pris au toucher.
    let action: String?
    /// Tag exclu de la liste.
    let except: String?
    let confirm: String?
    let done: ([String]) -> Void

    @Query private var cards: [StoredCard]
    @Environment(\.tagBook) private var book
    @Environment(\.dismiss) private var dismiss
    @State private var selection = TagSelection([])
    @State private var query = ""
    @State private var missing = false
    @State private var target: String?

    init(title: String, note: String? = nil, action: String? = nil, except: String? = nil, confirm: String? = nil,
         done: @escaping ([String]) -> Void) {
        (self.title, self.note, self.action, self.except, self.confirm, self.done) = (title, note, action, except, confirm, done)
    }

    var body: some View {
        let tags = allTags(cards, book).filter { tag in except.map { !Tags.same($0, tag.name) } ?? true }
        let rows = selection.rows(tags, query: query)
        StrataSheet(title: title, close: { dismiss() }) {
            SearchField(prompt: "Chercher un tag", query: $query)
            if let note { Text(note).font(.footnote).padding(.horizontal, 6) }
        } content: {
            RowGroup {
                if rows.isEmpty { NoTagFound() }
                ForEach(rows, id: \.name) { tag in
                    Button {
                        if action == nil { target = tag.name } else {
                            selection.toggle(tag.name)
                            missing = false
                        }
                    } label: {
                        TagLineRow(style: book.style(tag.name), name: tag.name, detail: cardCount(tag.cards),
                                   on: action == nil ? nil : selection.contains(tag.name), query: query)
                    }
                    Divider().padding(.leading, 20)
                }
            }
        } footer: {
            if let action {
                InkButton(title: action) {
                    if selection.selected.isEmpty { missing = true } else { finish(selection.ordered) }
                }
                .modifier(ErrorBubble(text: missing ? "Choisis un tag." : nil))
            }
        }
        .alert("Fusionner avec « \(target ?? "") » ?", isPresented: Binding(get: { target != nil }, set: { if !$0 { target = nil } }),
               presenting: target) { name in
            Button("Annuler", role: .cancel) {}
            Button("Fusionner", role: .destructive) { finish([name]) }
        } message: { _ in
            Text(confirm ?? "")
        }
    }

    private func finish(_ tags: [String]) {
        dismiss()
        done(tags)
    }
}

/// « Réviser par tag » : un ou plusieurs tags, ceux qui ont le plus de cartes à revoir d'abord. Une carte qui a plusieurs
/// tags n'est révisée qu'une fois.
struct ReviewTagsSheet: View {
    let apply: (ReviewScope) -> Void

    @Query private var cards: [StoredCard]
    @Query private var reviews: [StoredReview]
    @Environment(\.tagBook) private var book
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: ReviewScope
    @State private var query = ""

    init(current: ReviewScope, apply: @escaping (ReviewScope) -> Void) {
        self.apply = apply
        _chosen = State(initialValue: ReviewScope(tags: current.tags, untagged: current.untagged))
    }

    var body: some View {
        let all = cards.map(\.card), history = reviews.compactMap(\.review), now = Date.now.millis
        let counts = Tags.shelf(tagCounts(all, history, now: now), styles: []).filter { Tags.matches($0.name, query) }
        let today = { (scope: ReviewScope) in buildQueue(scope.cards(in: all), history, now: now).count }
        let due = today(chosen)
        StrataSheet(title: "Réviser par tag", close: { dismiss() }) {
            SearchField(prompt: "Chercher un tag", query: $query)
        } content: {
            if query.isEmpty {
                RowGroup {
                    Button { chosen = ReviewScope() } label: {
                        TagLineRow(name: "Tous les tags", detail: label(today(ReviewScope())), on: chosen.isAll)
                    }
                    if all.contains(where: { $0.isLive && $0.displayTags.isEmpty }) {
                        Divider().padding(.leading, 20)
                        Button { chosen.untagged.toggle() } label: {
                            TagLineRow(style: .untagged, name: TagStyle.untagged.name, detail: label(today(ReviewScope(untagged: true))),
                                       on: chosen.untagged)
                        }
                    }
                }
            }
            RowGroup {
                if counts.isEmpty && !query.isEmpty { NoTagFound() }
                ForEach(counts, id: \.name) { tag in
                    let on = chosen.tags.contains { Tags.same($0, tag.name) }
                    Button {
                        if on { chosen.tags.removeAll { Tags.same($0, tag.name) } } else { chosen.tags.append(tag.name) }
                    } label: {
                        TagLineRow(style: book.style(tag.name), name: tag.name, detail: label(tag.today), on: on, query: query)
                    }
                    Divider().padding(.leading, 20)
                }
            }
        } footer: {
            InkButton(title: due == 0 ? "Réviser quand même" : "Réviser \(cardCount(due))") {
                apply(ReviewScope(tags: chosen.tags, untagged: chosen.untagged, free: due == 0))
                dismiss()
            }
        }
    }

    private func label(_ due: Int) -> String { due > 0 ? "\(due) à réviser" : "À jour" }
}

/// Tags d'une carte : chercher, cocher, créer. Le choix revient au formulaire avec « Terminé ». Un appui long sur un tag
/// permet de le modifier sans quitter ce choix.
struct CardTagsSheet: View {
    @Binding var tags: [String]

    @Query private var cards: [StoredCard]
    @Environment(\.tagBook) private var book
    @Environment(\.dismiss) private var dismiss
    @State private var selection: TagSelection
    @State private var query = ""
    @State private var creating: NewTag?
    @State private var editing: TagStyle?

    private struct NewTag: Identifiable {
        let id: String
    }

    init(tags: Binding<[String]>) {
        _tags = tags
        _selection = State(initialValue: TagSelection(tags.wrappedValue))
    }

    var body: some View {
        let known = allTags(cards, book)
        let rows = selection.rows(known, query: query)
        let first = known.isEmpty && query.isEmpty
        StrataSheet(title: "Tags de la carte", close: { dismiss() }) {
            SearchField(prompt: "Chercher ou créer un tag", query: $query)
            chosen
        } content: {
            if first {
                StrataLabel("Idées pour commencer")
                RowGroup {
                    ForEach(Tags.ideas + selection.selected.filter { name in !Tags.ideas.contains { Tags.same($0, name) } }, id: \.self) {
                        row(TagChoice(name: $0, cards: 0), detail: "")
                    }
                }
            } else if !rows.isEmpty || !query.isEmpty {
                RowGroup {
                    ForEach(rows, id: \.name) { tag in
                        row(tag, detail: cardCount(tag.cards))
                            .contextMenu {
                                Button("Modifier le tag", systemImage: "pencil") { editing = book.style(tag.name) }
                            }
                        Divider().padding(.leading, 20)
                    }
                    if selection.canCreate(known, query: query) {
                        let name = String(Tags.normalize(query).prefix(Tags.nameMaxLength))
                        Button { creating = NewTag(id: name) } label: {
                            HStack(spacing: Space.m) {
                                TagBadge(style: book.style(name), size: 32)
                                Text("Créer « \(name) »").font(.body.weight(.semibold)).multilineTextAlignment(.leading)
                                Spacer(minLength: Space.s)
                                Image(systemName: "plus").font(.body.weight(.semibold))
                            }
                            .padding(.horizontal, 20).frame(minHeight: 60).contentShape(Rectangle())
                        }
                        .accessibilityLabel("Créer « \(name) »")
                    }
                }
            }
        } footer: {
            InkButton(title: "Terminé") {
                tags = selection.ordered
                dismiss()
            }
        }
        .sheet(item: $creating) { new in
            TagEditorSheet(name: new.id) { name in
                _ = selection.create(name)
                query = ""
            }
        }
        .sheet(item: $editing) { tag in
            TagEditorSheet(editing: tag) { outcome in
                // Le formulaire suit aussi : fermer cette liste sans « Terminé » ne doit pas y laisser un ancien nom.
                selection.replace(tag.name, with: outcome.names)
                let next = Tags.removing(tag.name, replacements: outcome.names, in: tags)
                if next != tags { tags = next }
            }
        }
    }

    /// Les tags choisis, le principal d'abord. La place est toujours réservée : cocher ne déplace pas la liste.
    private var chosen: some View {
        Group {
            if selection.selected.isEmpty {
                Text("Tu ne trouves pas ton tag ? Écris son nom pour le créer.").font(.subheadline).foregroundStyle(Strata.muted)
                    .padding(.horizontal, 6).frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Space.s) {
                        ForEach(Array(selection.ordered.enumerated()), id: \.element) { index, name in
                            TagBubble(style: book.style(name), look: index == 0 ? .main : .added, remove: {
                                withAnimation(.smooth) { selection.toggle(name) }
                            })
                        }
                    }
                    .padding(.vertical, 10)
                }
                .faded(.horizontal)
                .padding(.vertical, -10)
            }
        }
        .frame(minHeight: 44)
    }

    private func row(_ tag: TagChoice, detail: String) -> some View {
        Button { selection.toggle(tag.name) } label: {
            TagLineRow(style: book.style(tag.name), name: tag.name, detail: detail, on: selection.contains(tag.name), query: query)
        }
    }
}
#endif
