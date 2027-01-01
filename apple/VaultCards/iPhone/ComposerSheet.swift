#if os(iOS)
import AVFoundation
import PhotosUI
import SwiftData
import SwiftUI
import VaultCardsCore

/// « Nouvelle carte » : à la main, ou avec l'IA depuis un texte, des photos ou des documents. Pendant une création, la
/// feuille montre l'attente.
struct ComposerSheet: View {
    /// Clavier ouvert sur la question, à la main.
    let writing: Bool
    /// Ouvrir « Avec l'IA ».
    let ai: Bool
    /// Reçoit les tags de la carte ajoutée.
    let added: ([String]) -> Void
    /// L'IA a proposé des cartes : ouvrir le tri.
    let sort: () -> Void
    /// « Réviser en attendant ».
    let review: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(SyncService.self) private var sync
    @Environment(AISettings.self) private var settings
    @Environment(CardCreator.self) private var creator
    @Environment(\.dismiss) private var dismiss
    @Environment(\.tagBook) private var book
    @AppStorage("composerUsesAI") private var usesAI = false
    @State private var started = false
    @State private var focus: CardField?
    @State private var error: CardField?
    @State private var front = ""
    @State private var back = ""
    @State private var tags: [String]
    @State private var failure: String?
    @State private var confirmingCancel = false

    // Avec l'IA
    @State private var pasting = false
    /// Contenu à l'ouverture : gardé d'une fois à l'autre, il ne se perd pas en fermant.
    @State private var kept = PendingCreation()
    /// Erreur courte, dite au toucher d'un bouton.
    @State private var bubble: String?
    @State private var panel: Panel?
    @State private var ask: Ask?
    @State private var asking = false
    @State private var pickingPhotos = false
    @State private var picked: [PhotosPickerItem] = []
    /// Les prochaines photos remplacent les illisibles.
    @State private var replacing = false
    @State private var loading = false
    @State private var takingPhoto = false
    @State private var importing = false
    @State private var viewed: PendingCreation.Photo?
    @State private var voice = VoiceNote()
    @State private var dictating: Task<Void, Never>?

    private enum Panel: Identifiable {
        case picker, appleHelp, dictation, settings(AIRoute)

        var id: String {
            switch self {
            case .picker: "picker"
            case .appleHelp: "help"
            case .dictation: "dictation"
            case .settings(let route): "settings \(route)"
            }
        }
    }

    private enum Ask {
        case consent(AIService), tooLong(AIService?), camera, microphone, speech
    }

    init(writing: Bool, ai: Bool, tags: [String], added: @escaping ([String]) -> Void, sort: @escaping () -> Void, review: @escaping () -> Void) {
        (self.writing, self.ai, self.added, self.sort, self.review) = (writing, ai, added, sort, review)
        _tags = State(initialValue: tags)
    }

    private var changed: Bool { !front.isEmpty || !back.isEmpty || loading || creator.content.text != kept.text
        || creator.content.photos != kept.photos || creator.content.files != kept.files }

    var body: some View {
        let strata = book.strata(tags)
        Group {
            if creator.working {
                WaitingView(strata: strata, review: review)
            } else {
                form(strata)
            }
        }
        .onAppear(perform: start)
        .onChange(of: creator.working) { _, working in if !working { kept = creator.content } }
        .interactiveDismissDisabled(!creator.working && changed)
        .modifier(AbandonAlert(isPresented: $confirmingCancel) {
            creator.clear()
            dismiss()
        })
    }

    private func form(_ strata: Strata) -> some View {
        StrataSheet(title: "Nouvelle carte", page: strata.page, isForm: !usesAI, close: close) {
            if focus == nil && !pasting {
                SegmentPicker(title: "Façon de créer", options: [(true, "Avec l'IA"), (false, "À la main")], selection: $usesAI)
            }
            if usesAI {
                content(strata)
                TagBlock(title: pasting ? "" : "Tags ajoutés à toutes les cartes", tags: $tags)
                    .modifier(ErrorBubble(text: pasting ? bubble : nil))
                    .padding(.top, pasting ? 0 : 4)
            } else {
                CardFields(front: $front, back: $back, focus: $focus, error: $error, strata: strata)
            }
        } footer: {
            if usesAI {
                VStack(spacing: Space.m) {
                    if pasting {
                    } else if let problem = creator.problem {
                        ProblemCard(message: problem, act: fix)
                    } else {
                        Button { panel = .picker } label: { AIRow(look: look, height: 68) { Chevron(icon: "chevron.down") } }
                            .buttonStyle(PressStyle())
                            .accessibilityHint("Changer d'IA")
                    }
                    InkButton(title: sendTitle, busy: loading, action: send)
                }
                .modifier(ErrorBubble(text: pasting ? nil : bubble))
            } else {
                VStack(spacing: Space.m) {
                    TagBlock(tags: $tags)
                    // En écrivant la question, le bouton passe à la réponse ; ensuite il ajoute la carte.
                    InkButton(title: focus == .front ? "Suivant" : "Ajouter la carte", action: focus == .front ? next : add)
                }
                .modifier(ErrorBubble(text: failure ?? error.map(CardForm.message)))
            }
        }
        .onChange(of: creator.content) { bubble = nil }
        .onChange(of: tags) { creator.content.tags = tags }
        .onDisappear(perform: stopDictating)
        .sheet(item: $panel, content: show)
        .alert(alertTitle, isPresented: $asking, presenting: ask, actions: answers) { Text(alertText($0)) }
    }

    // MARK: Contenu pour l'IA

    @ViewBuilder private func content(_ strata: Strata) -> some View {
        @Bindable var creator = creator
        let shape = RoundedRectangle(cornerRadius: 27)
        Group {
            if !creator.content.photos.isEmpty {
                PhotoGrid(photos: creator.content.photos) { viewed = $0 } remove: { remove($0.id) }.clipShape(shape)
            } else if !creator.content.files.isEmpty {
                DocumentList(files: creator.content.files, tint: strata.badge) { file in
                    withAnimation(.smooth) { creator.content.files.removeAll { $0.id == file.id } }
                }
                .clipShape(shape)
            } else {
                GrowingText(label: "Texte pour l'IA", prompt: "Colle ou écris ton texte", text: $creator.content.text, active: $pasting,
                            style: .body, fills: true, tint: strata.accent)
                    .padding(20)
            }
        }
        .frame(maxWidth: .infinity)
        // Clavier ouvert : ce que laissent les tags, 12 lignes au plus.
        .containerRelativeFrame(.vertical) { room, _ in pasting ? min(286, max(110, room - 68)) : 250 }
        .raised(shape)
        .modifier(FieldOutline(color: bubble != nil ? Strata.error : pasting ? strata.accent : nil, radius: 27))
        .fullScreenCover(item: $viewed) { photo in PhotoViewer(photos: creator.content.photos, shown: photo.id, remove: remove) }
        if !pasting { sources }
    }

    /// La place ne change pas : trois blocs, ou un seul quand il y a déjà des photos ou des documents.
    @ViewBuilder private var sources: some View {
        HStack(spacing: 9) {
            if !creator.content.files.isEmpty {
                Button { importing = true } label: { SourceLabel(title: "Ajouter un document", icon: "plus") }
            } else {
                Menu {
                    Button("Choisir des photos", systemImage: "photo") { pick(replacing: false) }
                    Button("Prendre une photo", systemImage: "camera", action: takePhoto)
                } label: {
                    creator.content.photos.isEmpty ? SourceLabel(title: "Photo", icon: "photo", busy: loading)
                        : SourceLabel(title: "Ajouter une photo", icon: "plus", busy: loading)
                }
                if creator.content.photos.isEmpty {
                    Button { importing = true } label: { SourceLabel(title: "Fichier", icon: "doc.text") }
                    Button(action: dictate) { SourceLabel(title: "Dicter", icon: "mic") }
                }
            }
        }
        .buttonStyle(PressStyle())
        // Hôtes à part : deux sélecteurs sur la même vue se masquent.
        .background {
            Color.clear
                .photosPicker(isPresented: $pickingPhotos, selection: $picked, maxSelectionCount: room, matching: .images)
                .onChange(of: picked) { _, items in load(items) }
        }
        .background {
            Color.clear.fileImporter(isPresented: $importing, allowedContentTypes: DocumentReader.noteTypes, allowsMultipleSelection: true) { result in
                if case .success(let urls) = result { read(urls) }
            }
        }
        .background {
            Color.clear.fullScreenCover(isPresented: $takingPhoto) {
                CameraPicker { data in
                    takingPhoto = false
                    if let data { Task { await add([data]) } }
                }
                .ignoresSafeArea()
            }
        }
    }

    /// Photos qu'on peut encore choisir ; une remplacée libère sa place.
    private var room: Int {
        max(1, CardGeneration.maxPhotos - creator.content.photos.filter { $0.state == .new || $0.state == .unreadable && !replacing }.count)
    }

    private func remove(_ id: String) {
        withAnimation(.smooth) { creator.content.removePhoto(id) }
        if !creator.content.photos.contains(where: { $0.state == .unreadable }), creator.problem?.right == .changePhoto { creator.problem = nil }
    }

    private func pick(replacing: Bool) {
        self.replacing = replacing
        pickingPhotos = true
    }

    private func load(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        picked = []
        loading = true
        Task {
            var photos: [Data] = []
            for item in items { photos.append((try? await item.loadTransferable(type: Data.self)) ?? Data()) }
            await add(photos)
        }
    }

    /// Les nouvelles photos vont au début, ou à la place des illisibles.
    private func add(_ photos: [Data]) async {
        loading = true
        defer { loading = false }
        var ready: [PendingCreation.Photo] = []
        for data in photos {
            if let jpeg = await Task.detached(operation: { ImagePrep.jpeg(from: data) }).value { ready.append(.init(jpeg: jpeg)) }
        }
        withAnimation(.smooth) {
            if replacing { creator.content.replaceUnreadable(with: ready) } else { creator.content.photos.insert(contentsOf: ready, at: 0) }
        }
        if !ready.isEmpty { creator.problem = nil }
        if ready.count < photos.count { creator.problem = AIFailure.unreadablePhoto.message }
        replacing = false
    }

    private func takePhoto() {
        replacing = false
        Task {
            let allowed = await AVCaptureDevice.requestAccess(for: .video)
            if allowed && UIImagePickerController.isSourceTypeAvailable(.camera) { takingPhoto = true } else { present(.camera) }
        }
    }

    private func read(_ urls: [URL]) {
        var files: [CardGeneration.Document] = []
        for url in urls {
            guard let text = try? DocumentReader.note(url) else {
                bubble = "Document illisible."
                continue
            }
            files.append(.init(name: url.lastPathComponent, text: text))
        }
        let error = bubble
        withAnimation(.smooth) { creator.content.files += files }
        if !files.isEmpty { creator.problem = nil }
        // Le changement de contenu efface la bulle : la remettre après.
        if let error { Task { bubble = error } }
    }

    // MARK: Dictée

    private func dictate() {
        guard dictating == nil else { return }
        bubble = nil
        dictating = Task {
            defer { dictating = nil }
            do {
                #if DEBUG
                if DemoData.isActive { return present(.microphone) }
                #endif
                try await voice.start()
                do { try await VoiceNote.allowSpeech() } catch {
                    voice.cancel()
                    throw error
                }
                guard !Task.isCancelled else { return voice.cancel() }
                panel = .dictation
            } catch VoiceNote.Failure.microphoneDenied {
                present(.microphone)
            } catch VoiceNote.Failure.speechDenied {
                present(.speech)
            } catch {
                bubble = "Enregistrement impossible."
            }
        }
    }

    private func finishDictation() async {
        defer { panel = nil }
        guard let url = voice.stop() else { return }
        do {
            let said = try await VoiceNote.transcribe(url)
            creator.content.text += (creator.content.text.isEmpty ? "" : "\n") + said
        } catch VoiceNote.Failure.noOnDeviceRecognition {
            bubble = "Dictée en français indisponible ici."
        } catch {
            bubble = "Aucune parole reconnue."
        }
    }

    private func stopDictating() {
        dictating?.cancel()
        voice.cancel()
    }

    // MARK: IA et envoi

    private var look: AILook {
        switch settings.choice {
        case nil: .missing
        case .online(let service): .online(service)
        case .apple: settings.apple == .ready && AppleAI.isTooLong(creator.content) ? .tooLong : .apple(settings.apple)
        }
    }

    private var sendTitle: String {
        switch settings.choice {
        case nil: "Choisir une IA"
        case .apple where settings.apple == .disabled: "Voir comment l'activer"
        case .apple where settings.apple == .unavailable: "Voir pourquoi"
        default: "Créer les cartes"
        }
    }

    private func send() {
        guard !loading else { return }
        switch settings.choice {
        case nil: panel = .picker
        case .apple where settings.apple != .ready: panel = .appleHelp
        case .apple:
            guard isReady() else { return }
            if AppleAI.isTooLong(creator.content) { present(.tooLong(settings.services.first)) } else { create(.apple) }
        case .online(let service):
            if isReady() { create(with: service) }
        }
    }

    private func isReady() -> Bool {
        bubble = creator.content.problem
        return bubble == nil
    }

    /// Au premier envoi vers un service, demander l'accord.
    private func create(with service: AIService) {
        if settings.agrees(to: service) { create(.online(service)) } else { present(.consent(service)) }
    }

    private func create(_ choice: AIChoice) {
        closeKeyboard()
        pasting = false
        creator.content.tags = tags
        creator.start(choice, settings, context, sync)
    }

    private func fix(_ fix: AIFailure.Fix) {
        let service: AIService? = if case .online(let service) = creator.used ?? settings.choice { service } else { nil }
        switch fix {
        case .retry, .resume: send()
        case .later: dismiss()
        case .seeCards: sort()
        case .changePhoto: pick(replacing: true)
        case .edit:
            creator.problem = nil
            pasting = creator.content.photos.isEmpty && creator.content.files.isEmpty
        case .changeAI:
            creator.problem = nil
            panel = .picker
        case .editKey:
            creator.problem = nil
            panel = .settings(service.map(AIRoute.key) ?? .ai)
        case .changeModel:
            creator.problem = nil
            panel = .settings(service.map(AIRoute.models) ?? .ai)
        }
    }

    @ViewBuilder private func show(_ panel: Panel) -> some View {
        switch panel {
        case .picker: AIPicker { self.panel = .appleHelp } open: { self.panel = .settings($0) }
        case .appleHelp: AppleAIHelp { self.panel = settings.services.isEmpty ? .settings(.add) : .picker }
        case .settings(let route): SettingsSheet(root: route)
        case .dictation:
            DictationPanel(voice: voice, finish: finishDictation) {
                voice.cancel()
                self.panel = nil
            }
        }
    }

    // MARK: Alertes

    private func present(_ ask: Ask) {
        self.ask = ask
        asking = true
    }

    private var alertTitle: String {
        switch ask {
        case .consent(let service): "Envoyer à \(service.provider) ?"
        case .tooLong(let service?): "Utiliser \(service.name) pour ce texte ?"
        case .tooLong: "Texte trop long pour ton iPhone"
        case .camera: "L'appareil photo est bloqué"
        case .microphone: "Le micro est bloqué"
        case .speech: "La reconnaissance vocale est bloquée"
        case nil: ""
        }
    }

    private func alertText(_ ask: Ask) -> String {
        switch ask {
        case .consent(let service):
            "\(service.provider) recevra tes textes, tes photos et tes tags pour créer tes cartes. L'usage est payé avec ta clé. "
                + "On ne te le redemandera plus."
        case .tooLong(let service?): "Il est trop long pour ton iPhone. \(service.provider) recevra ton texte et tes tags. L'usage est payé avec ta clé."
        case .tooLong: "Raccourcis-le, ou ajoute une IA en ligne pour les longs textes."
        case .camera: "Autorise-le dans les réglages de l'iPhone. Tes photos sont gardées."
        case .microphone: "Autorise-le dans les réglages de ton iPhone pour dicter."
        case .speech: "Autorise-la dans les réglages de ton iPhone pour dicter."
        }
    }

    @ViewBuilder private func answers(_ ask: Ask) -> some View {
        switch ask {
        case .consent(let service):
            Button("Envoyer") {
                settings.setAgreement(true, to: service)
                create(.online(service))
            }
        case .tooLong(let service):
            if let service {
                // Sans accord, l'autre alerte prend la suite.
                Button("Utiliser \(service.name)") { Task { create(with: service) } }
            }
            Button("Raccourcir le texte") { pasting = creator.content.files.isEmpty }
            if service == nil { Button("Ajouter une IA en ligne") { panel = .settings(.add) } }
        case .camera, .microphone, .speech:
            Button("Ouvrir les réglages") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
        }
        Button("Annuler", role: .cancel) {}
    }

    // MARK: À la main

    private func close() { if changed { confirmingCancel = true } else { dismiss() } }

    private func start() {
        guard !started else { return }
        started = true
        if !creator.content.isEmpty && tags.isEmpty { tags = creator.content.tags }
        creator.content.tags = tags
        kept = creator.content
        if writing {
            usesAI = false
            focus = .front
        } else if ai {
            usesAI = true
        }
        settings.refresh()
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
            added(card.displayTags)
        } catch {
            failure = error.localizedDescription
        }
    }
}
#endif
