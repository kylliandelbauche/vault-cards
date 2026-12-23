import PhotosUI
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import VaultCardsCore

/// « Générer » : choisir une source, la remplir, puis créer les brouillons avec la clé de l'utilisateur. Les
/// propositions se valident dans « Brouillons ».
struct GenerateView: View {
    enum Page: Hashable { case create, drafts }
    enum Source: Hashable { case text, photo, file }

    @Query(sort: \StoredCard.updatedAt, order: .reverse) private var cards: [StoredCard]
    @Environment(\.modelContext) private var context
    @Environment(SyncService.self) private var sync
    @Environment(AIKeySettings.self) private var aiKey
    /// Raccourci de l'accueil, consommé une seule fois à l'arrivée dans l'onglet.
    @Binding var request: NewCardSource?
    @Binding var page: Page
    /// iPhone : ouvre l'onglet Réglages (sur Mac, la fenêtre Réglages s'ouvre par SettingsLink).
    var openSettings: () -> Void = {}

    @State private var source = Source.text
    @State private var text = ""
    @State private var photo: Data?
    @State private var preview: CGImage?
    @State private var note: URL?
    @FocusState private var textFocused: Bool
    @State private var importing = false
    @State private var pickingPhoto = false
    @State private var photoItem: PhotosPickerItem?
    @State private var loadingPhoto = false
    @State private var voice = VoiceNote()
    @State private var startingVoice = false
    @State private var transcribing = false
    @State private var working = false
    @State private var message: (kind: Banner.Kind, text: String)?

    private var drafts: [StoredCard] {
        cards.filter { $0.deletedAt == nil && $0.status == CardStatus.draft.rawValue }
    }

    private var busy: Bool {
        working || loadingPhoto || startingVoice || voice.recording || transcribing
    }

    private var ready: Bool {
        switch source {
        case .text: !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .photo: photo != nil
        case .file: note != nil
        }
    }

    var body: some View {
        let drafts = self.drafts
        let shown = drafts.isEmpty ? .create : page
        NavigationStack {
            PageColumn {
                if !drafts.isEmpty {
                    Picker("Affichage", selection: $page) {
                        Text("Nouvelles cartes").tag(Page.create)
                        Text("Brouillons (\(drafts.count))").tag(Page.drafts)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .disabled(busy)
                }
                if let message { Banner(kind: message.kind, text: message.text) }
                if shown == .drafts {
                    DraftsList(drafts: drafts)
                } else if aiKey.hasKey {
                    composer
                } else {
                    keyNeeded
                }
            }
            .navigationTitle("Générer")
            #if os(iOS)
            .toolbar {
                if textFocused {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Terminé") { textFocused = false }
                    }
                }
            }
            #endif
            .fileImporter(isPresented: $importing,
                          allowedContentTypes: source == .photo ? [.image] : DocumentReader.noteTypes) { result in
                if case .success(let url) = result { use(url) }
            }
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                photoItem = nil
                loadingPhoto = true
                Task { await loadPhoto(item) }
            }
            .onChange(of: photo) { preview = photo.flatMap(DocumentReader.thumbnail) }
            .onChange(of: source) { message = nil }
            .onChange(of: drafts.isEmpty) { _, isEmpty in
                // Tout est traité : revenir à la saisie, que des brouillons reçus par la synchro n'interrompront pas.
                guard isEmpty else { return }
                page = .create
                message = nil
            }
        }
        // Les deux sélecteurs ont des hôtes distincts pour ne pas se masquer.
        .photosPicker(isPresented: $pickingPhoto, selection: $photoItem, matching: .images)
        .task(id: request) {
            guard let wanted = request else { return }
            await Task.yield()
            guard !Task.isCancelled, request == wanted else { return }
            request = nil
            start(wanted)
        }
        .task(id: startingVoice) {
            guard startingVoice else { return }
            defer { startingVoice = false }
            do {
                try await voice.start()
            } catch is CancellationError {
                // L'onglet a été quitté pendant la demande d'accès au micro.
            } catch {
                fail(error, "Vocal impossible.")
            }
        }
        .onDisappear {
            textFocused = false
            startingVoice = false
            if voice.recording { stopDictation() }
        }
    }

    // MARK: Écran

    private var keyNeeded: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Ajoute d'abord ta clé IA").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                Text("L'IA lit un texte, une photo ou une note, puis propose des cartes. Elle utilise ta clé API Anthropic, "
                     + "gardée sur cet appareil.")
                    .foregroundStyle(.secondary)
            }
            Group {
                #if os(macOS)
                SettingsLink { Text("Ouvrir Réglages") }
                #else
                Button("Ouvrir Réglages", action: openSettings)
                #endif
            }
            .controlSize(.large)
            .modifier(PrimaryStyle())
        }
        .cardSurface(padding: Space.xl)
    }

    @ViewBuilder private var composer: some View {
        FormField(title: "Source") {
            Picker("Source", selection: $source) {
                Text("Texte").tag(Source.text)
                Text("Photo").tag(Source.photo)
                Text("Fichier").tag(Source.file)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(busy)
        }
        switch source {
        case .text: textField
        case .photo: photoField
        case .file: fileField
        }
        VStack(alignment: .leading, spacing: Space.m) {
            Button {
                Task { await generate() }
            } label: {
                HStack(spacing: Space.s) {
                    if working { ProgressView().controlSize(.small) }
                    Text(working ? "Création en cours…" : "Créer les brouillons")
                }
                #if os(iOS)
                .frame(maxWidth: .infinity, minHeight: 34)
                #endif
            }
            .controlSize(.large)
            .modifier(PrimaryStyle())
            .disabled(busy || !ready)
            Text(footnote).font(.callout).foregroundStyle(.secondary)
        }
    }

    /// Sous le bouton : ce qui manque, sinon ce qui part chez Anthropic.
    private var footnote: String {
        switch source {
        case .text:
            ready ? "Anthropic recevra ce texte et tes tags." : "Écris ou dicte un texte pour continuer."
        case .photo:
            ready ? "Anthropic recevra cette photo et tes tags." : "Choisis une photo pour continuer."
        case .file:
            note.map { "Anthropic recevra le contenu de « \($0.lastPathComponent) », tes tags et les questions déjà créées pour cette note." }
                ?? "Choisis un fichier pour continuer."
        }
    }

    private var textField: some View {
        FormField(title: "Texte", hint: "Un cours, un article ou une idée. Le vocal est transcrit sur cet appareil.") {
            TextField("Texte à envoyer à l’IA", text: $text, prompt: Text("Colle ou écris ton texte ici"), axis: .vertical)
                .lineLimit(6...16)
                .accessibilityLabel("Texte à envoyer à l’IA")
                .focused($textFocused)
                .disabled(working)
                .fieldBox(focused: textFocused)
            Button(voice.recording ? "Arrêter" : transcribing ? "Transcription…" : "Dicter",
                   systemImage: voice.recording ? "stop.fill" : "mic") {
                if voice.recording { stopDictation() } else { start(.voice) }
            }
            .buttonStyle(.bordered)
            .tint(voice.recording ? .red : nil)
            .disabled(busy && !voice.recording)
        }
    }

    private var photoField: some View {
        FormField(title: "Photo", hint: "Une page, un schéma ou un tableau lisible.") {
            DropBox(accept: use) {
                if loadingPhoto {
                    ProgressView("Préparation de la photo…")
                } else if let preview {
                    Image(decorative: preview, scale: 1).resizable().scaledToFit().frame(maxHeight: 220)
                        .clipShape(.rect(cornerRadius: Radius.field))
                    Button("Retirer la photo", systemImage: "xmark", role: .destructive) { photo = nil }
                        .disabled(busy)
                } else {
                    Image(systemName: "photo").font(.largeTitle).foregroundStyle(.secondary).accessibilityHidden(true)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Space.s) { photoButtons }
                        VStack(spacing: Space.s) { photoButtons }
                    }
                }
            }
        }
    }

    @ViewBuilder private var photoButtons: some View {
        Button("Choisir une photo") { start(.photo) }
        Button("Choisir un fichier image") { importing = true }
    }

    private var fileField: some View {
        FormField(title: "Fichier", hint: "Une note Markdown ou un fichier texte.") {
            DropBox(accept: use) {
                Image(systemName: "doc.text").font(.largeTitle).foregroundStyle(.secondary).accessibilityHidden(true)
                if let note { Text(note.lastPathComponent).font(.headline).lineLimit(2) }
                Button(note == nil ? "Choisir une note" : "Changer de note") { start(.file) }.disabled(busy)
            }
        }
    }

    // MARK: Actions

    /// Sans clé, seule l'invitation à ouvrir Réglages s'affiche. Aucun accès aux fichiers, photos ou micro.
    private func start(_ wanted: NewCardSource) {
        page = .create
        guard aiKey.hasKey, !busy else { return }
        message = nil
        switch wanted {
        case .manual: break // L'éditeur s'ouvre directement sur l'accueil.
        case .file:
            source = .file
            importing = true
        case .photo:
            source = .photo
            pickingPhoto = true
        case .text:
            source = .text
            textFocused = true
        case .voice:
            source = .text
            startingVoice = true
        }
    }

    /// Fichier choisi ou déposé. Rien n'est envoyé avant « Créer les brouillons ».
    private func use(_ url: URL) {
        guard !busy else { return }
        message = nil
        if source == .photo {
            guard DocumentReader.isImage(url) else {
                message = (.error, "« \(url.lastPathComponent) » n'est pas une image.")
                return
            }
            loadingPhoto = true
            Task { await loadImageFile(url) }
        } else {
            guard DocumentReader.isNote(url) else {
                message = (.error, "« \(url.lastPathComponent) » n'est pas un fichier Markdown ou texte.")
                return
            }
            note = url
        }
    }

    private func fail(_ error: Error, _ fallback: String) {
        message = (.error, (error as? LocalizedError)?.errorDescription ?? fallback)
    }

    private var liveCards: [StoredCard] { cards.filter { $0.deletedAt == nil } }

    private var existingTags: [String] {
        var keys = Set<String>()
        return liveCards.filter { $0.status == CardStatus.active.rawValue }.flatMap(\.tags)
            .filter { keys.insert(Tags.key($0)).inserted }.sorted()
    }

    private func generate() async {
        guard !busy, ready else { return }
        textFocused = false
        switch source {
        case .file:
            guard let note else { return }
            if await generate(from: note) { self.note = nil }
        case .text:
            await generateInbox(.text(text))
        case .photo:
            guard let photo else { return }
            await generateInbox(.image(photo, mediaType: "image/jpeg"))
        }
    }

    private func generate(from url: URL) async -> Bool {
        let fileName = url.lastPathComponent
        let asked = liveCards.filter { $0.sourcePath == fileName }.map(\.front)
        return await run(existingQuestions: asked) {
            let note = try await Task.detached { try DocumentReader.note(url) }.value
            let title = SourceTitle.extract(markdown: note, fileName: fileName)
            return (.note(text: note, title: title), { proposals, now, _ in
                (CardGeneration.drafts(proposals, sourcePath: fileName, sourceTitle: title, now: now,
                                       newID: { UUID().uuidString.lowercased() }), title)
            })
        }
    }

    private func generateInbox(_ input: CardGeneration.Input) async {
        // Pas de note d'origine : aucune question n'est envoyée, les doublons exacts sont écartés ici.
        let ok = await run(existingQuestions: [], dropping: liveCards.map(\.front)) {
            (input, { proposals, now, title in
                (CardGeneration.inboxDrafts(proposals, title: title, now: now, newID: { UUID().uuidString.lowercased() }),
                 CardGeneration.inboxTitle(title))
            })
        }
        if ok { input.clearSentContent(text: &text, photo: &photo) }
    }

    typealias MakeDrafts = ([CardGeneration.Proposal], Millis, String) -> ([Card], String)

    /// Envoie un document à l'IA et range les propositions en brouillons. Rend `true` si la réponse est arrivée.
    private func run(existingQuestions: [String], dropping: [String] = [],
                     prepare: () async throws -> (CardGeneration.Input, MakeDrafts)) async -> Bool {
        guard let key = APIKeyStore.read() else {
            aiKey.refresh()
            message = (.error, "Clé IA introuvable. Ajoute-la à nouveau dans Réglages.")
            return false
        }
        working = true
        message = nil
        defer { working = false }
        do {
            let (input, makeDrafts) = try await prepare()
            let body = try CardGeneration.requestBody(input, existingTags: existingTags, existingQuestions: existingQuestions)
            let (data, response) = try await URLSession.shared.data(for: CardGeneration.request(apiKey: key, body: body))
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let generated = try CardGeneration.parseGenerated(status: status, body: data)
            let proposals = CardGeneration.clean(generated.cards, existingQuestions: existingQuestions + dropping)
            let now = Date.now
            let (drafts, title) = makeDrafts(proposals, now.millis, generated.title)
            for card in drafts { context.insert(StoredCard(card, updatedAt: now)) }
            try context.save()
            sync.soon(context)
            if proposals.isEmpty {
                message = (.info, "Rien à retenir dans « \(title) » selon l'IA.")
            } else {
                message = (.success, "\(proposals.count) brouillon\(proposals.count > 1 ? "s" : "") depuis « \(title) ».")
                page = .drafts
            }
            return true
        } catch is URLError {
            message = (.error, "Pas de connexion avec l'IA. Réessaie plus tard.")
        } catch {
            fail(error, "Génération impossible.")
        }
        return false
    }

    private func stopDictation() {
        guard let url = voice.stop() else { return }
        transcribing = true
        Task {
            defer { transcribing = false }
            do {
                let dictated = try await VoiceNote.transcribe(url)
                text = text.isEmpty ? dictated : text + "\n" + dictated
            } catch {
                fail(error, "Vocal impossible.")
            }
        }
    }

    private func loadPhoto(_ item: PhotosPickerItem) async {
        defer { loadingPhoto = false }
        guard let data = try? await item.loadTransferable(type: Data.self) else {
            message = (.error, "Photo illisible. Choisis-en une autre.")
            return
        }
        await usePhoto(data)
    }

    private func loadImageFile(_ url: URL) async {
        defer { loadingPhoto = false }
        guard let data = try? await Task.detached(operation: { try DocumentReader.data(url) }).value else {
            message = (.error, "Image illisible. Choisis-en une autre.")
            return
        }
        await usePhoto(data)
    }

    private func usePhoto(_ data: Data) async {
        guard let jpeg = await Task.detached(operation: { ImagePrep.jpeg(from: data) }).value else {
            message = (.error, "Format d'image non pris en charge.")
            return
        }
        message = nil
        photo = jpeg
    }
}

/// Zone de fichier : cadre en pointillés, boutons au centre. Sur Mac, un fichier s'y dépose aussi.
private struct DropBox<Content: View>: View {
    let accept: (URL) -> Void
    @ViewBuilder let content: () -> Content
    @State private var targeted = false

    var body: some View {
        VStack(spacing: Space.m) {
            content()
            #if os(macOS)
            Text("ou dépose un fichier ici").font(.callout).foregroundStyle(.secondary)
            #endif
        }
        .buttonStyle(.bordered)
        .padding(Space.xl)
        .frame(maxWidth: .infinity, minHeight: 160)
        .background(targeted ? Color.accentColor.opacity(0.1) : Palette.card, in: RoundedRectangle(cornerRadius: Radius.field))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.field)
                .strokeBorder(targeted ? Color.accentColor : .primary.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [6, 4]))
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            accept(url)
            return true
        } isTargeted: { targeted = $0 }
    }
}
