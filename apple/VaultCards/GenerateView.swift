import PhotosUI
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import VaultCardsCore

/// « Générer » : clé API, cartes proposées par l'IA depuis une note Markdown ou depuis la boîte de réception (texte
/// saisi ou dicté, photo), en brouillons à accepter, modifier ou rejeter. Un brouillon n'entre en révision qu'une fois
/// accepté.
struct GenerateView: View {
    @Query(sort: \StoredCard.updatedAt, order: .reverse) private var cards: [StoredCard]
    @Environment(\.modelContext) private var context
    @Environment(SyncService.self) private var sync
    @Environment(AIKeySettings.self) private var aiKey
    /// Raccourci de l'accueil, consommé une seule fois à l'arrivée dans l'onglet.
    @Binding var request: NewCardSource?
    /// iPhone : ouvre l'onglet Réglages (sur Mac, la fenêtre Réglages s'ouvre par SettingsLink).
    var openSettings: () -> Void = {}
    @State private var pickingPhoto = false
    @FocusState private var textFocused: Bool
    @State private var importing = false
    @State private var importKind = Importing.note
    @State private var selectedNote: URL?
    @State private var confirmingNote = false
    @State private var inboxText = ""
    @State private var photo: Data?
    @State private var photoItem: PhotosPickerItem?
    @State private var loadingPhoto = false
    @State private var voice = VoiceNote()
    @State private var startingVoice = false
    @State private var transcribing = false
    @State private var working = false
    @State private var message: String?
    @State private var editing: StoredCard?

    private var drafts: [StoredCard] {
        cards.filter { $0.deletedAt == nil && $0.status == CardStatus.draft.rawValue }
    }

    private var busy: Bool {
        working || loadingPhoto || startingVoice || voice.recording || transcribing
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if aiKey.hasKey {
                        Button(working ? "Génération en cours…" : "Choisir une note") { start(.file) }
                            .disabled(busy)
                    } else {
                        Text("Ajoute ta clé API Anthropic dans Réglages pour générer des cartes.")
                        #if os(macOS)
                        SettingsLink { Text("Ouvrir Réglages") }
                        #else
                        Button("Ouvrir Réglages", action: openSettings)
                        #endif
                    }
                } header: {
                    Text(aiKey.hasKey ? "Depuis une note" : "Générer avec l’IA")
                } footer: {
                    if aiKey.hasKey {
                        Text("Choisis un fichier Markdown ou texte. Les cartes proposées arrivent ici en brouillons.")
                    }
                }
                if aiKey.hasKey {
                    inboxSection
                }
                if working {
                    Section { ProgressView("L'IA lit le document…") }
                }
                if let message {
                    Section { Text(message) }
                }
                if !drafts.isEmpty {
                    Section {
                        ForEach(drafts) { draft in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(draft.front).font(.headline)
                                Text(draft.back).foregroundStyle(.secondary)
                                Text(([draft.sourceTitle].compactMap { $0 } + draft.tags).joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                                HStack {
                                    Button("Accepter") { accept(draft) }.buttonStyle(.borderedProminent)
                                    Button("Modifier") { editing = draft }.buttonStyle(.bordered)
                                    Button("Rejeter", role: .destructive) { reject(draft) }.buttonStyle(.bordered)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    } header: {
                        HStack {
                            Text("Brouillons (\(drafts.count))")
                            Spacer()
                            Button("Tout accepter") { drafts.forEach(accept) }.font(.caption)
                        }
                    }
                }
            }
            .formStyle(.grouped)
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
                          allowedContentTypes: importKind == .image ? [.image] : Self.noteTypes) { result in
                guard case .success(let url) = result else { return }
                switch importKind {
                case .note:
                    selectedNote = url
                    confirmingNote = true
                case .image:
                    loadingPhoto = true
                    Task { await loadImageFile(url) }
                }
            }
            // Le raccourci Fichier ouvre le sélecteur avant que l'utilisateur ait pu lire l'écran.
            .alert("Envoyer cette note à l’IA ?", isPresented: $confirmingNote, presenting: selectedNote) { url in
                Button("Envoyer") { Task { await generate(from: url) } }
                Button("Annuler", role: .cancel) {}
            } message: { url in
                Text("Anthropic recevra le contenu de « \(url.lastPathComponent) », tes tags et les questions déjà créées pour cette note.")
            }
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                photoItem = nil
                loadingPhoto = true
                Task { await loadPhoto(item) }
            }
            .sheet(item: $editing) { CardEditor(card: $0) }
        }
        // Les deux sélecteurs ont des hôtes distincts pour ne pas se masquer.
        .photosPicker(isPresented: $pickingPhoto, selection: $photoItem, matching: .images)
        .task(id: request) {
            guard let source = request else { return }
            await Task.yield()
            guard !Task.isCancelled, request == source else { return }
            request = nil
            start(source)
        }
        .task(id: startingVoice) {
            guard startingVoice else { return }
            defer { startingVoice = false }
            do {
                try await voice.start()
            } catch is CancellationError {
                // L'onglet a été quitté pendant la demande d'accès au micro.
            } catch {
                message = (error as? LocalizedError)?.errorDescription ?? "Vocal impossible."
            }
        }
        .onDisappear {
            textFocused = false
            startingVoice = false
            if voice.recording { stopDictation() }
        }
    }

    /// Sans clé, seule l'invitation à ouvrir Réglages s'affiche. Aucun accès aux fichiers, photos ou micro.
    private func start(_ source: NewCardSource) {
        guard aiKey.hasKey, !busy else { return }
        if photo != nil && (source == .text || source == .voice) {
            message = "Retire la photo jointe pour saisir ou dicter du texte."
            return
        }
        message = nil
        switch source {
        case .manual: break // L'éditeur s'ouvre directement sur l'accueil.
        case .file:
            importKind = .note
            importing = true
        case .photo: pickingPhoto = true
        case .text: textFocused = true
        case .voice: startingVoice = true
        }
    }

    static let noteTypes: [UTType] = [UTType(filenameExtension: "md"), .plainText].compactMap { $0 }

    enum Importing { case note, image }

    /// Boîte de réception : un texte (saisi, collé ou dicté) ou une photo.
    @ViewBuilder private var inboxSection: some View {
        Section {
            if loadingPhoto {
                ProgressView("Préparation de la photo…")
            } else if photo != nil {
                LabeledContent("Photo jointe", value: "prête")
                Button("Retirer la photo", role: .destructive) { photo = nil; message = nil }
                    .disabled(busy)
            } else {
                TextEditor(text: $inboxText)
                    .frame(minHeight: 120)
                    .focused($textFocused)
                    .accessibilityLabel("Texte à envoyer à l’IA")
                    .disabled(working)
                HStack {
                    Button(voice.recording ? "Arrêter" : (transcribing ? "Transcription…" : "Dicter")) {
                        if voice.recording { stopDictation() } else { start(.voice) }
                    }
                    .disabled(busy && !voice.recording)
                    Spacer()
                    Button("Photo") { start(.photo) }.disabled(busy)
                    Button("Image…") { importKind = .image; importing = true }
                        .disabled(busy)
                }
                .buttonStyle(.bordered)
            }
            Button("Envoyer à l'IA") { Task { await generateInbox() } }
                .disabled(busy || (photo == nil && inboxText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
        } header: {
            Text("Boîte de réception")
        } footer: {
            Text("Texte ou photo envoyés à l'IA avec ta clé. Le vocal est transcrit sur cet appareil ; seul le texte, "
                 + "que tu peux relire, part vers l'IA.")
        }
    }

    private func accept(_ draft: StoredCard) {
        draft.status = CardStatus.active.rawValue
        draft.touch()
        try? context.save()
        sync.soon(context)
    }

    private func reject(_ draft: StoredCard) {
        draft.deletedAt = .now
        draft.touch()
        try? context.save()
        sync.soon(context)
    }

    private var liveCards: [StoredCard] { cards.filter { $0.deletedAt == nil } }

    private var existingTags: [String] {
        var keys = Set<String>()
        return liveCards.filter { $0.status == CardStatus.active.rawValue }.flatMap(\.tags)
            .filter { keys.insert(Tags.key($0)).inserted }.sorted()
    }

    private func generate(from url: URL) async {
        let fileName = url.lastPathComponent
        let asked = liveCards.filter { $0.sourcePath == fileName }.map(\.front)
        await run(existingQuestions: asked) {
            let note = try await Task.detached { try Self.readNote(url) }.value
            let title = SourceTitle.extract(markdown: note, fileName: fileName)
            return (.note(text: note, title: title), { proposals, now, _ in
                (CardGeneration.drafts(proposals, sourcePath: fileName, sourceTitle: title, now: now,
                                       newID: { UUID().uuidString.lowercased() }), title)
            })
        }
    }

    private func generateInbox() async {
        let input: CardGeneration.Input = photo.map { CardGeneration.Input.image($0, mediaType: "image/jpeg") } ?? .text(inboxText)
        // Pas de note d'origine : aucune question n'est envoyée, les doublons exacts sont écartés ici.
        let ok = await run(existingQuestions: [], dropping: liveCards.map(\.front)) {
            (input, { proposals, now, title in
                (CardGeneration.inboxDrafts(proposals, title: title, now: now, newID: { UUID().uuidString.lowercased() }),
                 CardGeneration.inboxTitle(title))
            })
        }
        if ok {
            input.clearSentContent(text: &inboxText, photo: &photo)
        }
    }

    typealias MakeDrafts = ([CardGeneration.Proposal], Millis, String) -> ([Card], String)

    /// Envoie un document à l'IA et range les propositions en brouillons. Rend `true` si la réponse est arrivée.
    @discardableResult
    private func run(existingQuestions: [String], dropping: [String] = [],
                     prepare: () async throws -> (CardGeneration.Input, MakeDrafts)) async -> Bool {
        guard let key = APIKeyStore.read() else {
            aiKey.refresh()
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
            message = proposals.isEmpty
                ? "Rien à retenir dans « \(title) » selon l'IA."
                : "\(proposals.count) brouillon\(proposals.count > 1 ? "s" : "") depuis « \(title) »."
            return true
        } catch is URLError {
            message = "Pas de connexion avec l'IA. Réessaie plus tard."
        } catch {
            message = (error as? LocalizedError)?.errorDescription ?? "Génération impossible."
        }
        return false
    }

    private func stopDictation() {
        guard let url = voice.stop() else { return }
        transcribing = true
        Task {
            defer { transcribing = false }
            do {
                let text = try await VoiceNote.transcribe(url)
                inboxText = inboxText.isEmpty ? text : inboxText + "\n" + text
            } catch {
                message = (error as? LocalizedError)?.errorDescription ?? "Vocal impossible."
            }
        }
    }

    private func loadPhoto(_ item: PhotosPickerItem) async {
        defer { loadingPhoto = false }
        guard let data = try? await item.loadTransferable(type: Data.self) else {
            message = "Photo illisible."
            return
        }
        await usePhoto(data)
    }

    private func loadImageFile(_ url: URL) async {
        defer { loadingPhoto = false }
        guard let data = try? await Task.detached(operation: { try Self.readData(url) }).value else {
            message = "Image illisible."
            return
        }
        await usePhoto(data)
    }

    private func usePhoto(_ data: Data) async {
        guard let jpeg = await Task.detached(operation: { ImagePrep.jpeg(from: data) }).value else {
            message = "Format d'image non pris en charge."
            return
        }
        message = nil
        photo = jpeg
    }

    /// Lecture coordonnée (la note peut être dans iCloud Drive, pas encore téléchargée).
    nonisolated static func readNote(_ url: URL) throws -> String {
        guard let text = String(data: try readData(url), encoding: .utf8) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        return text
    }

    nonisolated static func readData(_ url: URL) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var data: Data?
        var failure: Error?
        var coordination: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordination) { u in
            do { data = try Data(contentsOf: u) } catch { failure = error }
        }
        if let error = coordination ?? failure { throw error }
        guard let data else { throw CocoaError(.fileReadUnknown) }
        return data
    }
}
