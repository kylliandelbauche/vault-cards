#if os(macOS)
import PhotosUI
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import VaultCardsCore

/// « Générer » : choisir une source, la remplir, puis créer les brouillons avec la clé de l'utilisateur. Les
/// propositions se valident dans « Brouillons ».
struct GenerateView: View {
    enum Page: Hashable { case create, drafts }

    @Query(sort: \StoredCard.updatedAt, order: .reverse) private var cards: [StoredCard]
    @Environment(\.modelContext) private var context
    @Environment(SyncService.self) private var sync
    @Environment(AISettings.self) private var aiKey
    /// Raccourci de l'accueil, consommé une seule fois à l'arrivée dans l'onglet.
    @Binding var request: NewCardSource?
    @Binding var page: Page

    @State private var gen = CardGenerator()
    @FocusState private var textFocused: Bool
    @State private var importing = false
    @State private var pickingPhoto = false
    @State private var photoItem: PhotosPickerItem?

    private var drafts: [StoredCard] {
        cards.filter { $0.deletedAt == nil && $0.status == CardStatus.draft.rawValue }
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
                    .disabled(gen.busy)
                }
                if let message = gen.message { Banner(kind: message.kind, text: message.text) }
                if shown == .drafts {
                    DraftsList(drafts: drafts)
                } else if aiKey.hints[.claude] != nil {
                    composer
                } else {
                    keyNeeded
                }
            }
            .navigationTitle("Générer")
            .fileImporter(isPresented: $importing,
                          allowedContentTypes: gen.source == .photo ? [.image] : DocumentReader.noteTypes) { result in
                if case .success(let url) = result { gen.use(url) }
            }
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                photoItem = nil
                Task { await gen.loadPhoto(item) }
            }
            .onChange(of: gen.source) { gen.message = nil }
            .onChange(of: drafts.isEmpty) { _, isEmpty in
                // Tout est traité : revenir à la saisie, que des brouillons reçus par la synchro n'interrompront pas.
                guard isEmpty else { return }
                page = .create
                gen.message = nil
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
        .task(id: gen.startingVoice) { await gen.startDictation() }
        .onDisappear {
            textFocused = false
            gen.leave()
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
                SettingsLink { Text("Ouvrir Réglages") }
            }
            .controlSize(.large)
            .modifier(PrimaryStyle())
        }
        .cardSurface(padding: Space.xl)
    }

    @ViewBuilder private var composer: some View {
        FormField(title: "Source") {
            Picker("Source", selection: $gen.source) {
                Text("Texte").tag(CardGenerator.Source.text)
                Text("Photo").tag(CardGenerator.Source.photo)
                Text("Fichier").tag(CardGenerator.Source.file)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(gen.busy)
        }
        switch gen.source {
        case .text: textField
        case .photo: photoField
        case .file: fileField
        }
        VStack(alignment: .leading, spacing: Space.m) {
            Button {
                Task { await generate() }
            } label: {
                HStack(spacing: Space.s) {
                    if gen.working { ProgressView().controlSize(.small) }
                    Text(gen.working ? "Création en cours…" : "Créer les brouillons")
                }
            }
            .controlSize(.large)
            .modifier(PrimaryStyle())
            .disabled(gen.busy || !gen.ready)
            Text(footnote).font(.callout).foregroundStyle(.secondary)
        }
    }

    /// Sous le bouton : ce qui manque, sinon ce qui part chez Anthropic.
    private var footnote: String {
        switch gen.source {
        case .text:
            gen.ready ? "Anthropic recevra ce texte et tes tags." : "Écris ou dicte un texte pour continuer."
        case .photo:
            gen.ready ? "Anthropic recevra cette photo et tes tags." : "Choisis une photo pour continuer."
        case .file:
            gen.note.map { "Anthropic recevra le contenu de « \($0.lastPathComponent) », tes tags et les questions déjà créées pour cette note." }
                ?? "Choisis un fichier pour continuer."
        }
    }

    private var textField: some View {
        FormField(title: "Texte", hint: "Un cours, un article ou une idée. Le vocal est transcrit sur cet appareil.") {
            TextField("Texte à envoyer à l’IA", text: $gen.text, prompt: Text("Colle ou écris ton texte ici"), axis: .vertical)
                .lineLimit(6...16)
                .accessibilityLabel("Texte à envoyer à l’IA")
                .focused($textFocused)
                .disabled(gen.working)
                .fieldBox(focused: textFocused)
            Button(gen.voice.recording ? "Arrêter" : gen.transcribing ? "Transcription…" : "Dicter",
                   systemImage: gen.voice.recording ? "stop.fill" : "mic") {
                if gen.voice.recording { gen.stopDictation() } else { start(.voice) }
            }
            .buttonStyle(.bordered)
            .tint(gen.voice.recording ? .red : nil)
            .disabled(gen.busy && !gen.voice.recording)
        }
    }

    private var photoField: some View {
        FormField(title: "Photo", hint: "Une page, un schéma ou un tableau lisible.") {
            DropBox(accept: gen.use) {
                if gen.loadingPhoto {
                    ProgressView("Préparation de la photo…")
                } else if let preview = gen.preview {
                    Image(decorative: preview, scale: 1).resizable().scaledToFit().frame(maxHeight: 220)
                        .clipShape(.rect(cornerRadius: Radius.field))
                    Button("Retirer la photo", systemImage: "xmark", role: .destructive) { gen.photo = nil }
                        .disabled(gen.busy)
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
            DropBox(accept: gen.use) {
                Image(systemName: "doc.text").font(.largeTitle).foregroundStyle(.secondary).accessibilityHidden(true)
                if let note = gen.note { Text(note.lastPathComponent).font(.headline).lineLimit(2) }
                Button(gen.note == nil ? "Choisir une note" : "Changer de note") { start(.file) }.disabled(gen.busy)
            }
        }
    }

    // MARK: Actions

    /// Sans clé, seule l'invitation à ouvrir Réglages s'affiche. Aucun accès aux fichiers, photos ou micro.
    private func start(_ wanted: NewCardSource) {
        page = .create
        guard aiKey.hints[.claude] != nil, !gen.busy else { return }
        gen.message = nil
        switch wanted {
        case .manual: break // L'éditeur s'ouvre directement sur l'accueil.
        case .file:
            gen.source = .file
            importing = true
        case .photo:
            gen.source = .photo
            pickingPhoto = true
        case .text:
            gen.source = .text
            textFocused = true
        case .voice:
            gen.source = .text
            gen.startingVoice = true
        }
    }

    private func generate() async {
        textFocused = false
        if let count = await gen.generate(context, sync), count > 0 { page = .drafts }
        aiKey.refresh()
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
            Text("ou dépose un fichier ici").font(.callout).foregroundStyle(.secondary)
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
#endif
