import Observation
import PhotosUI
import SwiftData
import SwiftUI
import VaultCardsCore

/// Création de cartes avec l'IA : source choisie, dictée, envoi et brouillons. Commun au Mac et à l'iPhone, qui n'ont
/// que l'affichage en propre.
@MainActor @Observable
final class CardGenerator {
    enum Source: Hashable { case text, photo, file }

    var source = Source.text
    var text = ""
    var photo: Data? { didSet { preview = photo.flatMap(DocumentReader.thumbnail) } }
    private(set) var preview: CGImage?
    var note: URL?
    private(set) var loadingPhoto = false
    let voice = VoiceNote()
    /// Le micro a été demandé, l'enregistrement n'a pas commencé.
    var startingVoice = false
    private(set) var transcribing = false
    private(set) var working = false
    var message: (kind: Banner.Kind, text: String)?

    var busy: Bool { working || loadingPhoto || startingVoice || voice.recording || transcribing }

    var ready: Bool {
        switch source {
        case .text: !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .photo: photo != nil
        case .file: note != nil
        }
    }

    /// Ce qu'il faut de l'app pendant un envoi.
    private struct Job {
        let context: ModelContext
        let sync: SyncService
        let tags: [String]
        let liveCards: [StoredCard]

        var existingTags: [String] {
            var keys = Set<String>()
            return liveCards.filter { $0.status == CardStatus.active.rawValue }.flatMap(\.tags)
                .filter { keys.insert(Tags.key($0)).inserted }.sorted()
        }
    }

    /// À lancer dans une tâche liée à l'écran : quitter l'écran annule la demande de micro.
    func startDictation() async {
        guard startingVoice else { return }
        defer { startingVoice = false }
        do {
            try await voice.start()
        } catch is CancellationError {
        } catch {
            fail(error, "Vocal impossible.")
        }
    }

    /// L'écran disparaît : l'enregistrement en cours est transcrit, jamais laissé ouvert.
    func leave() {
        startingVoice = false
        if voice.recording { stopDictation() }
    }

    /// Fichier choisi ou déposé. Rien n'est envoyé avant « Créer les brouillons ».
    func use(_ url: URL) {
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

    func fail(_ error: Error, _ fallback: String) {
        message = (.error, (error as? LocalizedError)?.errorDescription ?? fallback)
    }

    /// Envoie la source choisie à l'IA. Rend le nombre de brouillons créés, ou nil si rien n'est arrivé.
    /// `tags` : ajoutés en tête de chaque carte proposée.
    @discardableResult
    func generate(_ context: ModelContext, _ sync: SyncService, tags: [String] = []) async -> Int? {
        guard !busy, ready else { return nil }
        let live = ((try? context.fetch(FetchDescriptor<StoredCard>())) ?? []).filter { $0.deletedAt == nil }
        let job = Job(context: context, sync: sync, tags: tags, liveCards: live)
        switch source {
        case .file:
            guard let note else { return nil }
            let count = await generate(from: note, job)
            if count != nil { self.note = nil }
            return count
        case .text:
            return await generateInbox(.text(text), job)
        case .photo:
            guard let photo else { return nil }
            return await generateInbox(.image(photo, mediaType: "image/jpeg"), job)
        }
    }

    private func generate(from url: URL, _ job: Job) async -> Int? {
        let fileName = url.lastPathComponent
        let asked = job.liveCards.filter { $0.sourcePath == fileName }.map(\.front)
        return await run(job, existingQuestions: asked) {
            let note = try await Task.detached { try DocumentReader.note(url) }.value
            let title = SourceTitle.extract(markdown: note, fileName: fileName)
            return (.note(text: note, title: title), { proposals, now, _ in
                (CardGeneration.drafts(proposals, sourcePath: fileName, sourceTitle: title, now: now,
                                       newID: { UUID().uuidString.lowercased() }), title)
            })
        }
    }

    private func generateInbox(_ input: CardGeneration.Input, _ job: Job) async -> Int? {
        // Pas de note d'origine : aucune question n'est envoyée, les doublons exacts sont écartés ici.
        let count = await run(job, existingQuestions: [], dropping: job.liveCards.map(\.front)) {
            (input, { proposals, now, title in
                (CardGeneration.inboxDrafts(proposals, title: title, now: now, newID: { UUID().uuidString.lowercased() }),
                 CardGeneration.inboxTitle(title))
            })
        }
        if count != nil { input.clearSentContent(text: &text, photo: &photo) }
        return count
    }

    private typealias MakeDrafts = ([CardGeneration.Proposal], Millis, String) -> ([Card], String)

    /// Envoie un document à l'IA et range les propositions en brouillons. Rend nil si la réponse n'est pas arrivée.
    private func run(_ job: Job, existingQuestions: [String], dropping: [String] = [],
                     prepare: () async throws -> (CardGeneration.Input, MakeDrafts)) async -> Int? {
        guard let key = APIKeyStore.read() else {
            message = (.error, "Clé IA introuvable. Ajoute-la à nouveau dans Réglages.")
            return nil
        }
        working = true
        message = nil
        defer { working = false }
        do {
            let (input, makeDrafts) = try await prepare()
            let body = try CardGeneration.requestBody(input, existingTags: job.existingTags, existingQuestions: existingQuestions)
            let (data, response) = try await URLSession.shared.data(for: CardGeneration.request(apiKey: key, body: body))
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let generated = try CardGeneration.parseGenerated(status: status, body: data)
            let proposals = CardGeneration.clean(generated.cards, existingQuestions: existingQuestions + dropping)
            let now = Date.now
            let (drafts, title) = makeDrafts(proposals, now.millis, generated.title)
            for var card in drafts {
                card.tags = Tags.adding(job.tags, to: card.tags)
                job.context.insert(StoredCard(card, updatedAt: now))
            }
            try job.context.save()
            job.sync.soon(job.context)
            if proposals.isEmpty {
                message = (.info, "Rien à retenir dans « \(title) » selon l'IA.")
            } else {
                message = (.success, "\(proposals.count) brouillon\(proposals.count > 1 ? "s" : "") depuis « \(title) ».")
            }
            return proposals.count
        } catch is URLError {
            message = (.error, "Pas de connexion avec l'IA. Réessaie plus tard.")
        } catch {
            fail(error, "Génération impossible.")
        }
        return nil
    }

    func stopDictation() {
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

    func loadPhoto(_ item: PhotosPickerItem) async {
        loadingPhoto = true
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
