#if os(iOS)
import PhotosUI
import SwiftData
import SwiftUI
import VaultCardsCore

/// Question, réponse et tags d'une carte, en couches.
struct CardFields: View {
    @Binding var front: String
    @Binding var back: String
    @Binding var tags: [String]
    let strata: Strata

    /// Champs déjà quittés : une erreur n'apparaît pas avant.
    @State private var visited: Set<CardField> = []
    @State private var choosingTags = false
    @FocusState private var focus: CardField?

    var body: some View {
        let missing = CardForm.missing(front: front, back: back, tags: tags)
        VStack(alignment: .leading, spacing: Space.l) {
            StrataStack {
                field("Question", $front, .front, "Quelle est la capitale du Japon ?", lines: 2...8, missing)
                    .font(.title3.bold())
                    .stratum(0, fill: Strata.top)
                field("Réponse", $back, .back, "Tokyo. Saute une ligne pour ajouter une partie.", lines: 5...20, missing)
                    .stratum(1, fill: strata.layer(0))
            }
            VStack(alignment: .leading, spacing: Space.s) {
                StrataLabel(text: "Tags")
                TagChips(tags: tags) { name in
                    tags.removeAll { $0 == name }
                    visited.insert(.tags)
                } add: { choosingTags = true }
                if visited.contains(.tags) && missing.contains(.tags) { problem(.tags) }
            }
        }
        .onChange(of: focus) { left, _ in
            if let left { visited.insert(left) }
        }
        .sheet(isPresented: $choosingTags, onDismiss: { visited.insert(.tags) }) {
            CardTagsSheet(tags: tags) { tags = $0 }
        }
    }

    private func field(_ title: String, _ text: Binding<String>, _ id: CardField, _ example: String,
                       lines: ClosedRange<Int>, _ missing: [CardField]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(title, text: text, prompt: Text(example), axis: .vertical)
                .lineLimit(lines)
                .focused($focus, equals: id)
                .accessibilityLabel(title)
            if visited.contains(id) && missing.contains(id) { problem(id) }
        }
        .padding(.horizontal, 24).padding(.vertical, 20)
        .contentShape(Rectangle())
        .onTapGesture { focus = id }
    }

    private func problem(_ field: CardField) -> some View {
        Label(CardForm.message(field), systemImage: "exclamationmark.circle.fill")
            .font(.callout.weight(.semibold)).foregroundStyle(Palette.error)
    }
}

/// Phrase sous le formulaire : ce qui manque.
private struct MissingNote: View {
    let front: String, back: String, tags: [String]

    var body: some View {
        if let summary = CardForm.summary(CardForm.missing(front: front, back: back, tags: tags)) {
            Text(summary).font(.subheadline).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// « Modifier la carte ».
struct EditCardSheet: View {
    let card: StoredCard

    @Environment(\.modelContext) private var context
    @Environment(SyncService.self) private var sync
    @Environment(Notices.self) private var notices
    @Environment(\.dismiss) private var dismiss
    @Environment(\.tagBook) private var book
    @State private var front: String
    @State private var back: String
    @State private var tags: [String]
    @State private var failure: String?
    @State private var confirmingCancel = false

    init(card: StoredCard) {
        self.card = card
        _front = State(initialValue: card.front)
        _back = State(initialValue: card.back)
        _tags = State(initialValue: card.tags)
    }

    private var changed: Bool { front != card.front || back != card.back || tags != card.tags }

    var body: some View {
        let strata = tags.first.map { book.style($0).strata } ?? Strata(color: .gray)
        StrataSheet(title: "Modifier la carte", page: strata.page, close: close) {
            CardFields(front: $front, back: $back, tags: $tags, strata: strata)
            if let failure { Banner(kind: .error, text: failure) }
            Button {
                dismiss()
                CardActions.delete(card, as: "Carte supprimée", context, sync, notices)
            } label: {
                Text("Supprimer la carte").font(.headline).foregroundStyle(Palette.error)
                    .padding(.horizontal, 20).frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                    .background(Strata.top, in: RoundedRectangle(cornerRadius: 24))
            }
            .buttonStyle(PressStyle())
        } footer: {
            MissingNote(front: front, back: back, tags: tags)
            InkButton(title: "Enregistrer", action: save)
                .disabled(!changed || !CardForm.missing(front: front, back: back, tags: tags).isEmpty)
        }
        .interactiveDismissDisabled(changed)
        .modifier(AbandonDialog(isPresented: $confirmingCancel) { dismiss() })
    }

    private func close() { if changed { confirmingCancel = true } else { dismiss() } }

    private func save() {
        do {
            card.tags = try validateTags(tags)
            card.front = front.trimmingCharacters(in: .whitespacesAndNewlines)
            card.back = back.trimmingCharacters(in: .whitespacesAndNewlines)
            card.touch()
            try context.save()
            sync.soon(context)
            notices.show("Carte modifiée")
            dismiss()
        } catch {
            failure = error.localizedDescription
        }
    }
}

private struct AbandonDialog: ViewModifier {
    @Binding var isPresented: Bool
    let leave: () -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog("Abandonner ce que tu as écrit ?", isPresented: $isPresented, titleVisibility: .visible) {
            Button("Abandonner", role: .destructive, action: leave)
            Button("Continuer", role: .cancel) {}
        }
    }
}

/// « Nouvelle carte » : à la main, ou avec l'IA depuis un texte, une photo, un fichier ou la voix.
struct ComposerSheet: View {
    /// L'IA a proposé des cartes : ouvrir le tri.
    let sort: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(SyncService.self) private var sync
    @Environment(AIKeySettings.self) private var aiKey
    @Environment(Notices.self) private var notices
    @Environment(\.dismiss) private var dismiss
    @Environment(\.tagBook) private var book
    @AppStorage("composerUsesAI") private var usesAI = false
    @State private var front = ""
    @State private var back = ""
    @State private var tags: [String] = []
    @State private var gen = CardGenerator()
    @State private var failure: String?
    @State private var confirmingCancel = false
    @State private var choosingTags = false
    @State private var showingSettings = false
    @State private var importing = false
    @State private var pickingPhoto = false
    @State private var photoItem: PhotosPickerItem?
    @FocusState private var writing: Bool

    private var changed: Bool {
        !front.isEmpty || !back.isEmpty || !gen.text.isEmpty || gen.photo != nil || gen.note != nil || gen.busy
    }

    var body: some View {
        let strata = tags.first.map { book.style($0).strata } ?? Strata(color: .gray)
        StrataSheet(title: "Nouvelle carte", page: strata.page, close: close) {
            PillPicker(title: "Façon de créer", options: [(true, "Avec l'IA"), (false, "À la main")], selection: $usesAI)
                .disabled(gen.busy)
            if !usesAI {
                CardFields(front: $front, back: $back, tags: $tags, strata: strata)
                if let failure { Banner(kind: .error, text: failure) }
            } else if aiKey.hasKey {
                ai(strata)
            } else {
                keyNeeded
            }
        } footer: {
            if !usesAI {
                MissingNote(front: front, back: back, tags: tags)
                InkButton(title: "Ajouter la carte", action: add)
                    .disabled(!CardForm.missing(front: front, back: back, tags: tags).isEmpty)
            } else if aiKey.hasKey {
                Text(footnote).font(.subheadline).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                InkButton(title: gen.working ? "Création en cours…" : "Créer les cartes", busy: gen.working, action: generate)
                    .disabled(gen.busy || !gen.ready)
            }
        }
        .interactiveDismissDisabled(changed)
        .modifier(AbandonDialog(isPresented: $confirmingCancel) { dismiss() })
        .sheet(isPresented: $showingSettings) { SettingsSheet() }
        .fileImporter(isPresented: $importing, allowedContentTypes: DocumentReader.noteTypes) { result in
            guard case .success(let url) = result else { return }
            gen.source = .file
            gen.use(url)
            if gen.note == nil { gen.source = .text }
        }
        .task(id: gen.startingVoice) { await gen.startDictation() }
        .onDisappear { gen.leave() }
    }

    private var keyNeeded: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Text("Ajoute d'abord ta clé IA").font(.title2.bold())
            Text("L'IA lit un texte, une photo ou une note, puis propose des cartes. Elle utilise ta clé API Anthropic, "
                 + "gardée sur cet appareil.")
            InkButton(title: "Ouvrir Réglages") { showingSettings = true }
        }
        .padding(24)
        .stratum(0, fill: Strata.top)
    }

    @ViewBuilder private func ai(_ strata: Strata) -> some View {
        if let message = gen.message { Banner(kind: message.kind, text: message.text) }
        VStack(alignment: .leading, spacing: Space.l) {
            switch gen.source {
            case .text:
                TextField("Texte à envoyer à l’IA", text: $gen.text, prompt: Text("Colle ou écris ton cours, un article, une idée…"),
                          axis: .vertical)
                    .lineLimit(8...18)
                    .focused($writing)
                    .disabled(gen.working)
                    .accessibilityLabel("Texte à envoyer à l’IA")
            case .photo:
                if let preview = gen.preview {
                    Image(decorative: preview, scale: 1).resizable().scaledToFit().frame(maxHeight: 280)
                        .clipShape(.rect(cornerRadius: 16)).frame(maxWidth: .infinity)
                } else {
                    ProgressView("Préparation de la photo…").frame(maxWidth: .infinity, minHeight: 160)
                }
                backToText("Retirer la photo") { gen.photo = nil }
            case .file:
                Label(gen.note?.lastPathComponent ?? "", systemImage: "doc.text").font(.headline).lineLimit(3)
                backToText("Retirer le fichier") { gen.note = nil }
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: 200, alignment: .topLeading)
        .stratum(0, fill: Strata.top)
        HStack(spacing: Space.s) {
            source("Photo", "photo") { pickingPhoto = true }
            source("Fichier", "doc") { importing = true }
            if gen.voice.recording {
                source("Arrêter", "stop.fill", action: gen.stopDictation)
            } else {
                source(gen.transcribing ? "Écriture…" : "Dicter", "mic") {
                    gen.source = .text
                    writing = false
                    gen.message = nil
                    gen.startingVoice = true
                }
            }
        }
        // Un hôte à part : deux sélecteurs sur la même vue se masquent.
        .photosPicker(isPresented: $pickingPhoto, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            photoItem = nil
            gen.source = .photo
            Task {
                await gen.loadPhoto(item)
                if gen.photo == nil { gen.source = .text }
            }
        }
        VStack(alignment: .leading, spacing: Space.s) {
            StrataLabel(text: "Tags ajoutés à toutes les cartes")
            TagChips(tags: tags) { name in tags.removeAll { $0 == name } } add: { choosingTags = true }
        }
        .sheet(isPresented: $choosingTags) { CardTagsSheet(tags: tags) { tags = $0 } }
    }

    private func backToText(_ title: String, _ clear: @escaping () -> Void) -> some View {
        Button(title, systemImage: "xmark") {
            clear()
            gen.source = .text
        }
        .font(.subheadline.weight(.semibold))
        .frame(minHeight: 44)
        .disabled(gen.busy)
    }

    private func source(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: icon).font(.headline)
                Text(title).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 58)
            .floating(RoundedRectangle(cornerRadius: 22))
        }
        .buttonStyle(.plain)
        .disabled(gen.busy && !gen.voice.recording)
    }

    private var footnote: String {
        guard gen.ready else { return "Écris un texte, ou choisis une photo ou un fichier." }
        return switch gen.source {
        case .text: "Anthropic recevra ce texte et tes tags. Tu tries les cartes avant de les ajouter."
        case .photo: "Anthropic recevra cette photo et tes tags. Tu tries les cartes avant de les ajouter."
        case .file: "Anthropic recevra ce fichier, tes tags et les questions déjà créées pour lui."
        }
    }

    private func close() { if changed { confirmingCancel = true } else { dismiss() } }

    private func add() {
        do {
            let now = Date.now
            let card = Card(id: UUID().uuidString.lowercased(), source: .manual,
                            front: front.trimmingCharacters(in: .whitespacesAndNewlines),
                            back: back.trimmingCharacters(in: .whitespacesAndNewlines),
                            tags: try validateTags(tags), createdAt: now.millis)
            context.insert(StoredCard(card, updatedAt: now))
            try context.save()
            sync.soon(context)
            notices.show("Carte ajoutée")
            dismiss()
        } catch {
            failure = error.localizedDescription
        }
    }

    private func generate() {
        writing = false
        Task {
            let count = await gen.generate(context, sync, tags: tags)
            aiKey.refresh()
            if let count, count > 0 { sort() }
        }
    }
}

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
    @State private var choosingTags = false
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
        let strata = drafts.first?.tags.first.map { book.style($0).strata } ?? Strata(color: .gray)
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
            .padding(.horizontal, Strata.gutter + 4).padding(.top, Space.s).column()
            if let draft = drafts.first { proposal(draft, strata) } else { Spacer() }
        }
        .background(strata.page.ignoresSafeArea())
        .animation(.smooth, value: strata)
        .modifier(NoticeOverlay())
        .onChange(of: drafts.isEmpty) { _, empty in if empty { dismiss() } }
        .sheet(item: $editing) { EditCardSheet(card: $0) }
        .sheet(isPresented: $choosingTags) {
            if let draft = drafts.first { CardTagsSheet(tags: draft.tags) { set($0, on: draft) } }
        }
        .confirmationDialog("Garder les \(drafts.count) cartes ?", isPresented: $confirmingAll, titleVisibility: .visible) {
            Button("Tout garder") {
                let kept = drafts.filter { !$0.card.displayTags.isEmpty }
                CardActions.accept(kept, context, sync)
                notices.show("\(kept.count) cartes ajoutées")
            }
        } message: {
            Text("Elles entrent dans tes révisions sans être relues.")
        }
    }

    private func proposal(_ draft: StoredCard, _ strata: Strata) -> some View {
        let layers = AnswerLayers.split(draft.back)
        return ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                StrataStack {
                    VStack(alignment: .leading, spacing: Space.m) {
                        Text(draft.card.displayTitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        Text(draft.front).font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(24)
                    .stratum(0, fill: Strata.top)
                    ForEach(Array(layers.enumerated()), id: \.offset) { index, text in
                        Text(text).lineSpacing(5).fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 24).padding(.vertical, 18)
                            .stratum(index + 1, fill: strata.layer(index))
                    }
                }
                TagChips(tags: draft.card.displayTags) { name in
                    set(draft.tags.filter { !Tags.same($0, name) }, on: draft)
                } add: { choosingTags = true }
                if draft.card.displayTags.isEmpty { Text("Ajoute un tag pour garder cette carte.").font(.subheadline) }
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
                    if drag > 100, !draft.card.displayTags.isEmpty { decide(draft, keep: true) }
                    else if drag < -100 { decide(draft, keep: false) }
                    else { withAnimation(.bouncy) { drag = 0 } }
                    horizontal = nil
                })
        }
        .id(draft.id)
        .scrollDisabled(horizontal == true)
        .scrollBounceBehavior(.basedOnSize)
        .scrollClipDisabled(drag != 0)
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: Space.s) {
                action("Jeter", "trash", active: drag < -100) { decide(draft, keep: false) }
                action("Modifier", "pencil", active: false) { editing = draft }
                action("Garder", "checkmark", active: drag > 100) { decide(draft, keep: true) }
                    .disabled(draft.card.displayTags.isEmpty)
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

    private func set(_ tags: [String], on draft: StoredCard) {
        draft.tags = tags
        draft.touch()
        try? context.save()
        sync.soon(context)
    }
}

/// Réglages de l'iPhone : synchro et clé IA.
struct SettingsSheet: View {
    @Environment(SyncService.self) private var sync
    @Environment(AIKeySettings.self) private var aiKey
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                NavigationLink { SyncView() } label: {
                    row("Synchro", "arrow.triangle.2.circlepath",
                        sync.error != nil || sync.needsUpdate ? "À vérifier" : sync.folderName ?? "Aucun dossier")
                }
                NavigationLink { SettingsView(title: "Clé IA") } label: {
                    row("Clé IA", "key", aiKey.hasKey ? "Enregistrée" : "Aucune")
                }
            }
            .navigationTitle("Réglages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer", systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly)
                }
            }
        }
        .tint(.primary)
    }

    private func row(_ title: String, _ icon: String, _ value: String) -> some View {
        LabeledContent { Text(value).lineLimit(1) } label: { Label(title, systemImage: icon) }.frame(minHeight: 44)
    }
}
#endif
