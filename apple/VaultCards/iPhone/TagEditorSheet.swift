#if os(iOS)
import SwiftData
import SwiftUI
import VaultCardsCore

/// Créer ou modifier un tag : nom, couleur, puis icône, emoji ou texte court. Un tag existant peut aussi être fusionné ou
/// supprimé, toujours après une question.
struct TagEditorSheet: View {
    enum Outcome {
        case saved(String), merged(String), deleted([String])

        /// Tags qui prennent la place de celui qui a été modifié.
        var names: [String] {
            switch self {
            case .saved(let name), .merged(let name): [name]
            case .deleted(let names): names
            }
        }
    }

    private enum Kind: Hashable { case icon, emoji, text }
    private enum Field { case name, mark }
    private enum Choice: Identifiable {
        case merge, replace
        var id: Self { self }
    }

    private let original: TagStyle?
    private let done: (Outcome) -> Void

    @Environment(\.modelContext) private var context
    @Environment(SyncService.self) private var sync
    @Environment(Notices.self) private var notices
    @Environment(\.tagBook) private var book
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Query private var cards: [StoredCard]
    @State private var name: String
    @State private var color: String
    @State private var mark: TagMark
    @State private var kind: Kind
    /// Couleurs libres déjà utilisées par des tags, celle qu'on vient de choisir en tête.
    @State private var customs: [String] = []
    @State private var picked: String?
    @State private var picking = false
    @State private var problem: String?
    @State private var choosing: Choice?
    @State private var deleting = false
    @State private var leaving = false
    @FocusState private var typing: Field?

    /// Nouveau tag, depuis le nom cherché. `saved` reçoit son nom définitif.
    init(name: String, saved: @escaping (String) -> Void) {
        original = nil
        done = { if case .saved(let name) = $0 { saved(name) } }
        _name = State(initialValue: name)
        _color = State(initialValue: TagColor.automatic(for: name).rawValue)
        _mark = State(initialValue: .letter)
        _kind = State(initialValue: .icon)
    }

    init(editing: TagStyle, done: @escaping (Outcome) -> Void) {
        original = editing
        self.done = done
        _name = State(initialValue: editing.name)
        _color = State(initialValue: editing.color)
        _mark = State(initialValue: editing.mark)
        let kind: Kind = switch editing.mark {
        case .letter, .symbol: .icon
        case .emoji: .emoji
        case .text: .text
        }
        _kind = State(initialValue: kind)
    }

    private var draft: TagStyle { TagStyle(name: Tags.normalize(name), icon: mark.icon, color: color) }

    /// Un tag existant a un réglage pas encore enregistré.
    private var changed: Bool {
        guard let original else { return false }
        return (draft.name, draft.icon, draft.color) != (original.name, original.mark.icon, original.color)
    }

    private var holders: Int {
        guard let original else { return 0 }
        return cards.filter { $0.deletedAt == nil && $0.card.hasTag(original.name) }.count
    }

    var body: some View {
        let strata = Strata(draft.tint)
        StrataSheet(title: original == nil ? "Nouveau tag" : "Modifier le tag", page: strata.page,
                    fixed: !typeSize.isAccessibilitySize, close: { if changed { leaving = true } else { dismiss() } }) {
            HStack(spacing: Space.m) {
                preview
                nameField(strata)
            }
            colors
            if typing != .name { marks(strata) }
            if original != nil && typing == nil {
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                management
            }
        } footer: {
            InkButton(title: original == nil ? "Créer le tag" : "Enregistrer", action: save)
                .modifier(ErrorBubble(text: problem))
        }
        .onAppear(perform: fillColors)
        .interactiveDismissDisabled(changed)
        .background(DismissAttempt { leaving = true })
        .modifier(AbandonAlert(title: "Abandonner tes changements ?", message: "Ils ne sont pas enregistrés.",
                               stay: "Continuer à modifier", isPresented: $leaving) { dismiss() })
        .onChange(of: name) { _, now in
            problem = nil
            let line = now.replacingOccurrences(of: "\n", with: "")
            if line != now { typing = nil }
            if line.count > Tags.nameMaxLength || line != now { name = String(line.prefix(Tags.nameMaxLength)) }
        }
        .sheet(isPresented: $picking) {
            ColorPickerSheet(color: draft.tint.base) { pick($0.hex) }.presentationDetents([.medium, .large])
        }
        .sheet(item: $choosing) { choice in
            switch choice {
            case .merge:
                TagPickSheet(title: "Fusionner avec", note: holders > 0 ? "\(holders > 1 ? "Les \(holders) cartes" : "La carte") de « \(original?.name ?? "") » \(holders > 1 ? "prendront" : "prendra") ce tag." : nil,
                             except: original?.name,
                             confirm: "\(holders > 0 ? "\(cardCount(holders)) \(holders > 1 ? "changeront" : "changera") de tag. " : "")« \(original?.name ?? "") » disparaîtra.") { chosen in
                    guard let original, let target = chosen.first else { return }
                    TagActions.replace(original, with: book.style(target), notice: "Tags fusionnés", context, sync, notices)
                    finish(.merged(target))
                }
            case .replace:
                TagPickSheet(title: "Tags de remplacement", action: "Remplacer et supprimer", except: original?.name, done: delete)
            }
        }
        .alert("Supprimer « \(original?.name ?? "") » ?", isPresented: $deleting) {
            if holders > 0 {
                Button("Choisir des tags") { choosing = .replace }
                Button("Supprimer sans remplacer", role: .destructive) { delete([]) }
            } else {
                Button("Supprimer", role: .destructive) { delete([]) }
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text(holders > 0 ? "\(cardCount(holders)) \(holders > 1 ? "ont" : "a") ce tag. Le remplacer par un ou plusieurs autres ?"
                 : "Aucune carte n'a ce tag.")
        }
    }

    // MARK: Nom et aperçu

    private var preview: some View {
        Button { withAnimation(.snappy) { mark = .letter } } label: {
            TagBadge(style: draft, size: 66)
                .overlay(alignment: .topTrailing) {
                    if mark != .letter {
                        Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).frame(width: 24, height: 24)
                            .raised(Circle()).offset(x: 7, y: -7)
                    }
                }
        }
        .buttonStyle(PressStyle())
        .allowsHitTesting(mark != .letter)
        .accessibilityLabel("Remettre la première lettre")
        .accessibilityHidden(mark == .letter)
    }

    private func nameField(_ strata: Strata) -> some View {
        TextField("Nom du tag", text: $name, prompt: Text("Nom du tag").foregroundStyle(Strata.muted), axis: .vertical)
            .lineLimit(1...2)
            .font(.headline)
            .focused($typing, equals: .name)
            .submitLabel(.done)
            .tint(strata.accent)
            .padding(.horizontal, 20).padding(.vertical, Space.m).frame(minHeight: 54)
            .raised(RoundedRectangle(cornerRadius: 28))
            .modifier(FieldOutline(color: problem != nil ? Strata.error : typing == .name ? strata.accent : nil))
            .accessibilityLabel("Nom du tag")
            // À cheval sur le bord du champ : rien ne se décale.
            .overlay(alignment: .bottomTrailing) {
                if name.count >= Tags.nameMaxLength {
                    Text("\(Tags.nameMaxLength) sur \(Tags.nameMaxLength)").font(.caption.weight(.semibold)).monospacedDigit()
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .padding(.horizontal, Space.s).padding(.vertical, 2)
                        .raised(Capsule())
                        .offset(x: -20, y: 10)
                        .allowsHitTesting(false)
                }
            }
    }

    // MARK: Couleurs

    private var colors: some View {
        HStack(spacing: Space.s) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.m) {
                    ForEach(customs, id: \.self) { circle($0, "Couleur \($0)") }
                    ForEach(TagColor.allCases, id: \.self) { circle($0.rawValue, $0.label) }
                }
                .padding(6)
            }
            .faded(.horizontal)
            RoundButton("Autre couleur", "plus") { picking = true }
        }
    }

    private func circle(_ value: String, _ label: String) -> some View {
        let on = value == color || TagColor(rawValue: color) == nil && RGB(hex: color) == nil && draft.tint == TagTint(TagColor(rawValue: value) ?? .gray)
        return Button { color = value } label: {
            Circle().fill(Strata(TagStyle(name: "", color: value).tint).band)
                .overlay { Circle().strokeBorder(Color.white, lineWidth: 3) }
                .frame(width: 42, height: 42)
                .overlay { if on { Circle().strokeBorder(Strata.ink, lineWidth: 3).padding(-5) } }
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// La couleur du tag d'abord, puis les plus utilisées.
    private func fillColors() {
        guard customs.isEmpty else { return }
        let used = Dictionary(grouping: book.styles.filter { $0.deletedAt == nil && RGB(hex: $0.color) != nil }, by: \.color)
        customs = used.keys.sorted {
            ($0 == color ? 1 : 0, used[$0]!.count, $0) > ($1 == color ? 1 : 0, used[$1]!.count, $1)
        }
    }

    private func pick(_ hex: String) {
        customs.removeAll { $0 == picked || $0 == hex }
        customs.insert(hex, at: 0)
        (picked, color) = (hex, hex)
    }

    // MARK: Icône, emoji ou texte

    @ViewBuilder private func marks(_ strata: Strata) -> some View {
        SegmentPicker(title: "Apparence", options: [(Kind.icon, "Icône"), (.emoji, "Emoji"), (.text, "Texte")], selection: $kind)
        switch kind {
        case .icon:
            grid(TagIcons.all.map { (TagMark.symbol($0.id), $0.label) }, strata)
        case .emoji:
            markField("Un emoji", strata, text: Binding(get: { if case .emoji(let e) = mark { e } else { "" } }, set: { typed in
                // Le dernier emoji tapé remplace le précédent.
                mark = typed.last(where: \.isEmoji).map { .emoji(String($0)) } ?? .letter
            }))
            grid(TagIcons.emojis.map { (TagMark.emoji($0), $0) }, strata)
        case .text:
            markField("1 à \(TagMark.textMaxLength) caractères", strata,
                      text: Binding(get: { if case .text(let t) = mark { t } else { "" } }, set: { mark = .typed($0) }))
        }
    }

    private func markField(_ prompt: String, _ strata: Strata, text: Binding<String>) -> some View {
        TextField(prompt, text: text, prompt: Text(prompt).foregroundStyle(Strata.muted))
            .font(.headline).autocorrectionDisabled()
            .focused($typing, equals: .mark)
            .submitLabel(.done)
            .tint(strata.accent)
            .padding(.horizontal, 20).frame(minHeight: 54)
            .raised(Capsule())
            .modifier(FieldOutline(color: typing == .mark ? strata.accent : nil))
    }

    /// Quatre rangées visibles ; la cinquième, effacée, montre que la grille défile.
    private func grid(_ options: [(TagMark, String)], _ strata: Strata) -> some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5), spacing: 10) {
                ForEach(options, id: \.1) { option, label in
                    let on = option == mark
                    Button { mark = on ? .letter : option } label: {
                        Group {
                            if case .symbol(let name) = option {
                                Image(systemName: name).font(.system(size: 24, weight: .medium))
                            } else {
                                Text(label).font(.system(size: 26))
                            }
                        }
                        .foregroundStyle(on ? .white : .primary)
                        .frame(maxWidth: .infinity).frame(height: 58)
                        .background(on ? strata.badge : strata.layer(0), in: RoundedRectangle(cornerRadius: 21))
                        .contentShape(RoundedRectangle(cornerRadius: 21))
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(label)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        .faded()
        .frame(minHeight: typeSize.isAccessibilitySize ? 300 : 0, maxHeight: 300)
        .layoutPriority(1)
    }

    // MARK: Fusionner, supprimer, enregistrer

    private var management: some View {
        RowGroup {
            Button { choosing = .merge } label: { action("Fusionner avec un autre tag") }
            Divider().padding(.leading, 20)
            Button { deleting = true } label: { action("Supprimer le tag").foregroundStyle(Strata.error) }
        }
    }

    private func action(_ title: String) -> some View {
        Text(title).font(.headline).padding(.horizontal, 20).frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
            .contentShape(Rectangle())
    }

    private func save() {
        let draft = self.draft
        let known = Tags.choices(cards.map(\.card)).map(\.name) + book.known
        let taken = known.contains { Tags.same($0, draft.name) } && !(original.map { Tags.same($0.name, draft.name) } ?? false)
        problem = draft.name.isEmpty ? "Écris le nom du tag." : Tags.error(draft.name) != nil ? "Ce nom n'est pas possible."
            : taken ? "Ce tag existe déjà." : nil
        guard problem == nil else {
            typing = .name
            return
        }
        if let original, original.name != draft.name {
            TagActions.replace(original, with: draft, notice: "Tag renommé", context, sync, notices)
        } else {
            TagActions.save(draft, context, sync)
        }
        finish(.saved(draft.name))
    }

    private func delete(_ replacements: [String]) {
        guard let original else { return }
        TagActions.delete(original, replacements: replacements, context, sync, notices)
        finish(.deleted(replacements))
    }

    private func finish(_ outcome: Outcome) {
        dismiss()
        done(outcome)
    }
}

/// Contour d'un champ actif ou en erreur.
struct FieldOutline: ViewModifier {
    let color: Color?
    var radius: CGFloat = 28
    var style = RoundedCornerStyle.continuous

    func body(content: Content) -> some View {
        content.overlay {
            if let color { RoundedRectangle(cornerRadius: radius, style: style).strokeBorder(color, lineWidth: 2.5).allowsHitTesting(false) }
        }
    }
}

private extension Character {
    /// Les chiffres et « # » sont aussi des emojis pour Unicode : ils ne comptent que dans une séquence.
    var isEmoji: Bool {
        guard let first = unicodeScalars.first?.properties, first.isEmoji else { return false }
        return first.isEmojiPresentation || unicodeScalars.count > 1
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

/// Le sélecteur de couleur d'Apple.
private struct ColorPickerSheet: UIViewControllerRepresentable {
    let color: RGB
    let pick: (RGB) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(pick) }

    func makeUIViewController(context: Context) -> UIColorPickerViewController {
        let picker = UIColorPickerViewController()
        picker.supportsAlpha = false
        picker.selectedColor = UIColor(color)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIColorPickerViewController, context: Context) { context.coordinator.pick = pick }

    final class Coordinator: NSObject, UIColorPickerViewControllerDelegate {
        var pick: (RGB) -> Void

        init(_ pick: @escaping (RGB) -> Void) { self.pick = pick }

        func colorPickerViewController(_ picker: UIColorPickerViewController, didSelect color: UIColor, continuously: Bool) {
            pick(RGB(color))
        }
    }
}
#endif
