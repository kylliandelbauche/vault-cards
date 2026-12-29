#if os(iOS)
import SwiftData
import SwiftUI
import VaultCardsCore

/// Créer ou modifier un tag : nom, couleur, icône. Un tag existant peut aussi être fusionné ou supprimé.
struct TagEditorSheet: View {
    private let original: TagStyle?
    private let saved: (String) -> Void
    /// Le tag n'existe plus sous ce nom.
    private let gone: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(SyncService.self) private var sync
    @Environment(Notices.self) private var notices
    @Environment(\.dismiss) private var dismiss
    @Query private var cards: [StoredCard]
    @Environment(\.tagBook) private var book
    @State private var name: String
    @State private var color: TagColor
    @State private var icon: String?
    @State private var query = ""
    @State private var theme = TagIcons.Theme.all
    @State private var choosing: Choice?
    @State private var merging: TagStyle?
    @State private var deleting = false
    @State private var replacement: String?
    @FocusState private var naming: Bool

    /// Pourquoi un autre tag est demandé.
    private enum Choice: String, Identifiable {
        case merge, replacement
        var id: Self { self }
    }

    /// Nouveau tag. `saved` reçoit son nom.
    init(name: String = "", saved: @escaping (String) -> Void = { _ in }) {
        original = nil
        self.saved = saved
        gone = {}
        _name = State(initialValue: name)
        _color = State(initialValue: name.isEmpty ? .blue : .automatic(for: name))
        _icon = State(initialValue: nil)
    }

    init(editing: TagStyle, gone: @escaping () -> Void) {
        original = editing
        saved = { _ in }
        self.gone = gone
        _name = State(initialValue: editing.name)
        _color = State(initialValue: editing.tagColor)
        _icon = State(initialValue: editing.icon)
    }

    private var draft: TagStyle { TagStyle(name: Tags.normalize(name), icon: icon, color: color.rawValue) }

    private var others: [String] {
        let live = cards.map(\.card)
        let known = Tags.shelf(Tags.choices(live).map { TagCount(name: $0.name, total: $0.cards, today: 0) }, styles: book.styles)
        return known.map(\.name).filter { name in original.map { !Tags.same($0.name, name) } ?? true }.sorted(by: Tags.byName)
    }

    private var problem: String? {
        if draft.name.isEmpty { return nil }
        if draft.name.count > Tags.nameMaxLength { return "\(Tags.nameMaxLength) caractères au maximum." }
        if Tags.error(draft.name) != nil { return "Ce nom n'est pas possible." }
        if others.contains(where: { Tags.same($0, draft.name) }) {
            return original == nil ? "Ce tag existe déjà." : "Ce tag existe déjà. Utilise « Fusionner avec un autre tag »."
        }
        return nil
    }

    /// Cartes qui portent le tag, et celles qui n'ont que lui.
    private var holders: [StoredCard] {
        guard let original else { return [] }
        return cards.filter { $0.deletedAt == nil && $0.card.hasTag(original.name) }
    }

    private var orphans: Int { holders.filter { $0.card.displayTags.count == 1 }.count }

    var body: some View {
        let strata = Strata(color: color)
        StrataSheet(title: original == nil ? "Nouveau tag" : "Modifier le tag", page: strata.page, close: { dismiss() }) {
            HStack(spacing: Space.m) {
                TagBadge(style: draft, size: 58)
                TextField("Nom du tag", text: $name, prompt: Text("Nom du tag"))
                    .font(.headline)
                    .focused($naming)
                    .submitLabel(.done)
                    .padding(.horizontal, 20).frame(minHeight: 58)
                    .background(Strata.top, in: Capsule())
            }
            if let problem {
                Label(problem, systemImage: "exclamationmark.circle.fill").font(.callout.weight(.semibold))
            }
            colors
            icons(strata)
            if original != nil { management }
        } footer: {
            InkButton(title: original == nil ? "Créer le tag" : "Enregistrer", action: save)
                .disabled(draft.name.isEmpty || problem != nil || draft == original)
        }
        .onAppear { if original == nil && name.isEmpty { naming = true } }
        .sheet(item: $choosing) { choice in
            TagChoiceSheet(title: choice == .merge ? "Fusionner avec" : "Tag de remplacement", names: others) { chosen in
                switch choice {
                case .merge: merging = book.style(chosen)
                case .replacement:
                    replacement = chosen
                    deleting = true
                }
            }
        }
        .confirmationDialog("Fusionner avec « \(merging?.name ?? "") » ?",
                            isPresented: Binding(get: { merging != nil }, set: { if !$0 { merging = nil } }),
                            titleVisibility: .visible, presenting: merging) { target in
            Button("Fusionner") {
                if let original { TagActions.replace(original, with: target, notice: "Tags fusionnés", context, sync, notices) }
                leave()
            }
        } message: { target in
            Text("\(countLabel(holders.count)) auront le tag « \(target.name) » à la place de « \(original?.name ?? "") ».")
        }
        .confirmationDialog("Supprimer ce tag ?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                if let original { TagActions.delete(original, replacement: replacement, context, sync, notices) }
                leave()
            }
        } message: {
            Text(replacement.map { "Les cartes sont gardées. Celles qui n'avaient que ce tag auront « \($0) »." }
                 ?? "Les cartes sont gardées avec leurs autres tags.")
        }
    }

    private var colors: some View {
        HStack(spacing: 0) {
            ForEach(TagColor.allCases, id: \.self) { option in
                Button { color = option } label: {
                    Circle().fill(Strata(color: option).band)
                        .overlay { Circle().strokeBorder(Strata.top, lineWidth: 3) }
                        .overlay {
                            if option == color {
                                Circle().strokeBorder(Strata.ink, lineWidth: 3).padding(-5)
                            }
                        }
                        .frame(width: 38, height: 38)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.label)
                .accessibilityAddTraits(option == color ? .isSelected : [])
            }
        }
    }

    @ViewBuilder private func icons(_ strata: Strata) -> some View {
        let found = TagIcons.search(query, in: theme)
        HStack(spacing: Space.s) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Chercher une icône", text: $query, prompt: Text("Chercher : cuisine, droit, sport…"))
                .autocorrectionDisabled()
                .submitLabel(.search)
        }
        .padding(.horizontal, 20).frame(minHeight: 48)
        .background(Strata.top, in: Capsule())
        PillPicker(title: "Thème des icônes", options: TagIcons.Theme.allCases.map { ($0, $0.rawValue) }, selection: $theme)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.s), count: 5), spacing: Space.s) {
            ForEach(found) { option in
                let on = icon == option.id
                Button { icon = on ? nil : option.id } label: {
                    Image(systemName: option.id).font(.system(size: 22, weight: .medium))
                        .foregroundStyle(on ? .white : .primary)
                        .frame(maxWidth: .infinity, minHeight: 60)
                        .background(on ? strata.badge : strata.layer(0), in: RoundedRectangle(cornerRadius: 20))
                        .contentShape(RoundedRectangle(cornerRadius: 20))
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(option.label)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        Text(found.isEmpty ? "Aucune icône pour cette recherche. Sans icône, le tag affiche sa première lettre."
             : "Sans icône choisie, le tag affiche sa première lettre.")
            .font(.subheadline)
    }

    private var management: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            VStack(spacing: 0) {
                Button { choosing = .merge } label: {
                    HStack {
                        Text("Fusionner avec un autre tag")
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).opacity(0.5)
                    }
                    .frame(minHeight: 54).contentShape(Rectangle())
                }
                .disabled(others.isEmpty)
                Divider()
                Button {
                    // Une carte garde toujours un tag : en choisir un autre d'abord.
                    replacement = nil
                    if orphans > 0 { choosing = .replacement } else { deleting = true }
                } label: {
                    Text("Supprimer le tag").foregroundStyle(Palette.error)
                        .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading).contentShape(Rectangle())
                }
                .disabled(orphans > 0 && others.isEmpty)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 20)
            .background(Strata.top, in: RoundedRectangle(cornerRadius: 24))
            Text(orphans == 0 ? "Les cartes sont gardées."
                 : others.isEmpty ? "Crée un autre tag avant de supprimer celui-ci : \(countLabel(orphans)) n'ont que lui."
                 : "Les cartes sont gardées. \(countLabel(orphans)) n'ont que ce tag : tu choisiras un remplacement.")
                .font(.subheadline)
        }
    }

    private func countLabel(_ count: Int) -> String { "\(count) carte\(count > 1 ? "s" : "")" }

    private func save() {
        if let original, original.name != draft.name {
            let same = Tags.same(original.name, draft.name)
            TagActions.replace(original, with: draft, notice: "Tag renommé", context, sync, notices)
            if same { dismiss() } else { leave() }
        } else {
            TagActions.save(draft, context, sync)
            saved(draft.name)
            dismiss()
        }
    }

    private func leave() {
        dismiss()
        gone()
    }
}

extension TagColor {
    var label: String {
        switch self {
        case .blue: "Bleu"
        case .pink: "Rose"
        case .green: "Vert"
        case .orange: "Orange"
        case .purple: "Violet"
        case .gray: "Gris"
        }
    }
}

/// Une ligne de tag : icône, nom, détail et marque de choix.
private struct TagLineRow: View {
    let style: TagStyle?
    let name: String
    let detail: String
    /// nil : la ligne agit tout de suite, sans case.
    var on: Bool?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Très grand texte : le détail passe sous le nom.
        let line = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: Space.s))
        HStack(spacing: Space.m) {
            if let style { TagBadge(style: style, size: 36) }
            line {
                Text(name).font(.headline).multilineTextAlignment(.leading)
                if !typeSize.isAccessibilitySize { Spacer(minLength: Space.s) }
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            if typeSize.isAccessibilitySize { Spacer(minLength: Space.s) }
            if let on {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title3)
                    .foregroundStyle(on ? AnyShapeStyle(Strata.ink) : AnyShapeStyle(.tertiary))
            }
        }
        .padding(.horizontal, Space.l).padding(.vertical, 10)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on == true ? .isSelected : [])
    }
}

private struct RowGroup<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        LazyVStack(spacing: 0, content: content).buttonStyle(.plain)
            .background(Strata.top, in: RoundedRectangle(cornerRadius: 28))
    }
}

/// Choisir un seul tag existant.
private struct TagChoiceSheet: View {
    let title: String
    let names: [String]
    let choose: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.tagBook) private var book

    var body: some View {
        StrataSheet(title: title, close: { dismiss() }) {
            RowGroup {
                ForEach(names, id: \.self) { name in
                    Button {
                        dismiss()
                        choose(name)
                    } label: {
                        TagLineRow(style: book.style(name), name: name, detail: "")
                    }
                }
            }
        } footer: { EmptyView() }
    }
}

/// « Réviser par tag » : un ou plusieurs tags. Une carte qui en a plusieurs n'est révisée qu'une fois.
struct ReviewTagsSheet: View {
    let apply: (ReviewScope) -> Void

    @Query private var cards: [StoredCard]
    @Query private var reviews: [StoredReview]
    @Environment(\.tagBook) private var book
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: [String]

    init(current: [String], apply: @escaping (ReviewScope) -> Void) {
        self.apply = apply
        _chosen = State(initialValue: current)
    }

    var body: some View {
        let all = cards.map(\.card), history = reviews.compactMap(\.review), now = Date.now.millis
        let counts = Tags.shelf(tagCounts(all, history, now: now), styles: [])
        let due = buildQueue(inScope(all, tags: chosen), history, now: now).count
        StrataSheet(title: "Réviser par tag", close: { dismiss() }) {
            RowGroup {
                Button { chosen = [] } label: {
                    TagLineRow(style: nil, name: "Tous les tags", detail: "\(buildQueue(all, history, now: now).count) à revoir",
                               on: chosen.isEmpty)
                }
            }
            RowGroup {
                ForEach(counts, id: \.name) { tag in
                    let on = chosen.contains { Tags.same($0, tag.name) }
                    Button {
                        if on { chosen.removeAll { Tags.same($0, tag.name) } } else { chosen.append(tag.name) }
                    } label: {
                        TagLineRow(style: book.style(tag.name), name: tag.name,
                                   detail: tag.today > 0 ? "\(tag.today) à revoir" : "À jour", on: on)
                    }
                }
            }
            Text("Une carte qui a plusieurs tags n'est révisée qu'une fois.").font(.subheadline).foregroundStyle(.secondary)
                .padding(.horizontal, Space.s)
        } footer: {
            InkButton(title: due == 0 ? "Tout est à jour, réviser quand même"
                      : due > 1 ? "Réviser \(due) cartes" : "Réviser 1 carte") {
                apply(ReviewScope(tags: chosen, free: due == 0))
                dismiss()
            }
        }
    }
}

/// Tags d'une carte : chercher, cocher, créer. Le choix revient au formulaire avec « Terminé ».
struct CardTagsSheet: View {
    let done: ([String]) -> Void

    @Query private var cards: [StoredCard]
    @Environment(\.tagBook) private var book
    @Environment(\.dismiss) private var dismiss
    @State private var selection: TagSelection
    @State private var query = ""
    @State private var warning: String?
    @State private var creating = false

    init(tags: [String], done: @escaping ([String]) -> Void) {
        self.done = done
        _selection = State(initialValue: TagSelection(tags))
    }

    var body: some View {
        let live = cards.map(\.card)
        let known = Tags.shelf(Tags.choices(live).map { TagCount(name: $0.name, total: $0.cards, today: 0) }, styles: book.styles)
            .map { TagChoice(name: $0.name, cards: $0.total) }
        let typed = Tags.normalize(query)
        StrataSheet(title: "Tags de la carte", close: { dismiss() }) {
            HStack(spacing: Space.s) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Chercher ou créer un tag", text: $query, prompt: Text("Chercher ou créer un tag"))
                    .submitLabel(.done)
            }
            .padding(.horizontal, 20).frame(minHeight: 48)
            .background(Strata.top, in: Capsule())
            if !selection.selected.isEmpty {
                FlowLayout(spacing: Space.s) {
                    ForEach(selection.selected, id: \.self) { name in
                        Button { toggle(name) } label: {
                            HStack(spacing: Space.s) {
                                Text(name).lineLimit(1)
                                Image(systemName: "xmark").font(.caption.weight(.bold))
                            }
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, Space.l).frame(minHeight: 44)
                            .background(book.style(name).strata.band, in: Capsule())
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityLabel("Retirer \(name)")
                    }
                }
            }
            if let warning { Label(warning, systemImage: "exclamationmark.circle.fill").font(.callout.weight(.semibold)) }
            RowGroup {
                if typed.isEmpty || selection.canCreate(known, query: typed) {
                    Button {
                        if selection.isFull { warning = TagSelection.fullMessage } else { creating = true }
                    } label: {
                        Label(typed.isEmpty ? "Nouveau tag" : "Créer « \(typed) »", systemImage: "plus").font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                            .padding(.horizontal, Space.l).contentShape(Rectangle())
                    }
                }
                ForEach(selection.rows(known, query: typed), id: \.name) { tag in
                    Button { toggle(tag.name) } label: {
                        TagLineRow(style: book.style(tag.name), name: tag.name, detail: tag.cards > 0 ? "\(tag.cards)" : "",
                                   on: selection.contains(tag.name))
                    }
                }
            }
        } footer: {
            InkButton(title: "Terminé") {
                done(selection.selected)
                dismiss()
            }
        }
        .sheet(isPresented: $creating) {
            TagEditorSheet(name: typed) { name in
                warning = selection.create(name)
                query = ""
            }
        }
    }

    private func toggle(_ name: String) { warning = selection.toggle(name) }
}
#endif
