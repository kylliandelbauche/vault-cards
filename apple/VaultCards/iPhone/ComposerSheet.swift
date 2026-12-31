#if os(iOS)
import PhotosUI
import SwiftData
import SwiftUI
import VaultCardsCore

/// « Nouvelle carte » : à la main, ou avec l'IA depuis un texte, une photo, un fichier ou la voix.
struct ComposerSheet: View {
    /// Clavier ouvert sur la question, à la main.
    let writing: Bool
    /// Tags déjà mis. nil : le tag principal de la dernière carte créée.
    let preset: [String]?
    let added: () -> Void
    /// L'IA a proposé des cartes : ouvrir le tri.
    let sort: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(SyncService.self) private var sync
    @Environment(AIKeySettings.self) private var aiKey
    @Environment(\.dismiss) private var dismiss
    @Environment(\.tagBook) private var book
    @Query private var cards: [StoredCard]
    @AppStorage("composerUsesAI") private var usesAI = false
    @State private var started = false
    @State private var focus: CardField?
    @State private var error: CardField?
    @State private var front = ""
    @State private var back = ""
    @State private var tags: [String] = []
    @State private var gen = CardGenerator()
    @State private var failure: String?
    @State private var nothingToSend = false
    @State private var confirmingCancel = false
    @State private var showingSettings = false
    @State private var importing = false
    @State private var pickingPhoto = false
    @State private var photoItem: PhotosPickerItem?
    @FocusState private var pasting: Bool

    init(writing: Bool, preset: [String]?, added: @escaping () -> Void, sort: @escaping () -> Void) {
        (self.writing, self.preset, self.added, self.sort) = (writing, preset, added, sort)
        // Dès le départ : ces tags sont en tête de la ligne.
        _tags = State(initialValue: preset ?? [])
    }

    private var changed: Bool {
        !front.isEmpty || !back.isEmpty || !gen.text.isEmpty || gen.photo != nil || gen.note != nil || gen.busy
    }

    var body: some View {
        let strata = book.strata(tags)
        StrataSheet(title: "Nouvelle carte", page: strata.page, isForm: true, close: close) {
            if focus == nil && !pasting {
                SegmentPicker(title: "Façon de créer", options: [(true, "Avec l'IA"), (false, "À la main")], selection: $usesAI)
                    .disabled(gen.busy)
            }
            if !usesAI {
                CardFields(front: $front, back: $back, focus: $focus, error: $error, strata: strata)
            } else if aiKey.hasKey {
                ai
            } else {
                keyNeeded
            }
        } footer: {
            if !usesAI {
                TagBlock(tags: $tags)
                // En écrivant la question, le bouton passe à la réponse ; ensuite il ajoute la carte.
                InkButton(title: focus == .front ? "Suivant" : "Ajouter la carte", action: focus == .front ? next : add)
                    .modifier(ErrorBubble(text: failure ?? error.map(CardForm.message)))
            } else if aiKey.hasKey {
                Text(footnote).font(.footnote).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                InkButton(title: gen.working ? "Création en cours…" : "Créer les cartes", busy: gen.working, action: generate)
                    .disabled(gen.busy)
                    .modifier(ErrorBubble(text: nothingToSend ? "Ajoute un texte." : nil))
            }
        }
        .onAppear(perform: start)
        .onChange(of: gen.ready) { nothingToSend = false }
        .interactiveDismissDisabled(changed)
        .modifier(AbandonAlert(isPresented: $confirmingCancel) { dismiss() })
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

    @ViewBuilder private var ai: some View {
        if let message = gen.message { Banner(kind: message.kind, text: message.text) }
        VStack(alignment: .leading, spacing: Space.l) {
            switch gen.source {
            case .text:
                TextField("Texte à envoyer à l’IA", text: $gen.text, prompt: Text("Colle ou écris ton cours, un article, une idée…"),
                          axis: .vertical)
                    .lineLimit(8...18)
                    .focused($pasting)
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
                    pasting = false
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
        TagBlock(title: "Tags ajoutés à toutes les cartes", tags: $tags)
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
        switch gen.source {
        case .text: "Anthropic recevra ce texte et tes tags. Tu tries les cartes avant de les ajouter."
        case .photo: "Anthropic recevra cette photo et tes tags. Tu tries les cartes avant de les ajouter."
        case .file: "Anthropic recevra ce fichier, tes tags et les questions déjà créées pour lui."
        }
    }

    private func close() { if changed { confirmingCancel = true } else { dismiss() } }

    private func start() {
        guard !started else { return }
        started = true
        if preset == nil {
            let last = cards.map(\.card).filter { $0.isLive && $0.source == .manual }.max { ($0.createdAt ?? 0) < ($1.createdAt ?? 0) }
            tags = last?.displayTags.first.map { [$0] } ?? []
        }
        if writing {
            usesAI = false
            focus = .front
        }
    }

    private func next() {
        error = CardForm.missing(front: front, back: "x").first
        if error == nil { focus = .back }
    }

    private func add() {
        error = CardForm.missing(front: front, back: back).first
        if let error {
            focus = error
            return
        }
        do {
            let now = Date.now
            let card = Card(id: UUID().uuidString.lowercased(), source: .manual,
                            front: front.trimmingCharacters(in: .whitespacesAndNewlines),
                            back: back.trimmingCharacters(in: .whitespacesAndNewlines),
                            tags: try validateTags(tags), createdAt: now.millis)
            context.insert(StoredCard(card, updatedAt: now))
            try context.save()
            sync.soon(context)
            dismiss()
            added()
        } catch {
            failure = error.localizedDescription
        }
    }

    private func generate() {
        guard gen.ready else {
            nothingToSend = true
            return
        }
        pasting = false
        Task {
            let count = await gen.generate(context, sync, tags: tags)
            aiKey.refresh()
            if let count, count > 0 { sort() }
        }
    }
}
#endif
