#if os(iOS)
import SwiftUI
import VaultCardsCore

/// Bloc « Photo », « Fichier », « Dicter » ou « Ajouter… ».
struct SourceLabel: View {
    let title: String
    let icon: String
    var busy = false

    var body: some View {
        VStack(spacing: 2) {
            if busy { ProgressView().frame(height: 22) } else { Image(systemName: icon).font(.system(size: 18, weight: .medium)).frame(height: 22) }
            Text(title).sized(15, .semibold).lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.horizontal, Space.s)
        .frame(maxWidth: .infinity, minHeight: 60)
        .raised(RoundedRectangle(cornerRadius: 24))
    }
}

/// Image d'une photo, réduite et décodée une seule fois.
struct PhotoImage: View {
    let photo: PendingCreation.Photo
    var mode = ContentMode.fill
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            if let image { Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: mode) }
        }
        .task(id: photo.id) {
            let (jpeg, full) = (photo.jpeg, mode == .fit)
            image = await Task.detached { DocumentReader.thumbnail(jpeg, size: full ? ImagePrep.maxPixelSize : 400) }.value
        }
    }
}

/// Photos choisies : trois par ligne, six visibles, puis le bloc défile.
struct PhotoGrid: View {
    let photos: [PendingCreation.Photo]
    let open: (PendingCreation.Photo) -> Void
    let remove: (PendingCreation.Photo) -> Void

    var body: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(Array(photos.enumerated()), id: \.element.id) { index, photo in tile(photo, index + 1) }
            }
            .padding(12)
        }
        .scrollBounceBehavior(.basedOnSize)
        .faded()
    }

    private func tile(_ photo: PendingCreation.Photo, _ number: Int) -> some View {
        let bad = photo.state == .unreadable
        let shape = RoundedRectangle(cornerRadius: 16)
        return Button { open(photo) } label: {
            Color.clear.frame(height: 100)
                .overlay { PhotoImage(photo: photo).opacity(bad ? 0.45 : 1) }
                .background(Color.primary.opacity(0.06))
                .clipShape(shape)
                .overlay { shape.strokeBorder(bad ? Strata.error : Color.primary.opacity(0.1), lineWidth: bad ? 2.5 : 1) }
                .contentShape(shape)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("Photo \(number) sur \(photos.count)")
        .accessibilityValue(bad ? "Illisible" : "")
        .overlay(alignment: .topTrailing) {
            if bad {
                badge("exclamationmark", Strata.error).accessibilityHidden(true).allowsHitTesting(false)
            } else {
                Button { remove(photo) } label: { badge("xmark", .black) }
                    .buttonStyle(.plain).accessibilityLabel("Retirer la photo \(number)")
            }
        }
    }

    private func badge(_ icon: String, _ color: Color) -> some View {
        Image(systemName: icon).font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
            .frame(width: 26, height: 26).background(color, in: Circle())
            .padding(5).frame(width: 44, height: 44, alignment: .topTrailing).contentShape(Rectangle())
    }
}

/// Documents choisis, une ligne chacun.
struct DocumentList: View {
    let files: [CardGeneration.Document]
    let tint: Color
    let remove: (CardGeneration.Document) -> Void

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(files) { file in
                    HStack(spacing: Space.m) {
                        Image(systemName: "doc.text").font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
                            .frame(width: 28, height: 28).background(tint, in: RoundedRectangle(cornerRadius: 9)).accessibilityHidden(true)
                        Text(file.name).font(.headline).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                        Button { remove(file) } label: {
                            Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityLabel("Retirer \(file.name)")
                    }
                    .padding(.leading, 18).padding(.trailing, 4).frame(minHeight: 60)
                    .overlay(alignment: .bottom) { if file.id != files.last?.id { Divider() } }
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .faded()
    }
}

/// Photos en plein écran, pour les relire avant l'envoi.
struct PhotoViewer: View {
    let photos: [PendingCreation.Photo]
    @State var shown: String
    let remove: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    private var index: Int { photos.firstIndex { $0.id == shown } ?? 0 }

    var body: some View {
        VStack(spacing: Space.l) {
            HStack {
                round("Fermer", "xmark") { dismiss() }
                Spacer()
                Text("\(index + 1) sur \(photos.count)").font(.headline).monospacedDigit()
                Spacer()
                round("Supprimer la photo", "trash", delete)
            }
            .padding(.horizontal, Strata.gutter)
            TabView(selection: $shown) {
                ForEach(photos) { photo in
                    PhotoImage(photo: photo, mode: .fit).clipShape(.rect(cornerRadius: 20)).padding(.horizontal, Strata.gutter).tag(photo.id)
                        .accessibilityLabel("Photo")
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(photos.enumerated()), id: \.element.id) { number, photo in
                            let on = photo.id == shown
                            Button { withAnimation { shown = photo.id } } label: {
                                Color.clear.frame(width: 52, height: 68).overlay { PhotoImage(photo: photo) }
                                    .clipShape(.rect(cornerRadius: 10)).opacity(on ? 1 : 0.6)
                                    .overlay { if on { RoundedRectangle(cornerRadius: 12).strokeBorder(.white, lineWidth: 3).padding(-3) } }
                            }
                            .buttonStyle(.plain).id(photo.id)
                            .accessibilityLabel("Photo \(number + 1)").accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    .padding(.horizontal, 20).padding(.vertical, 4)
                }
                .onChange(of: shown, initial: true) { withAnimation { reader.scrollTo(shown, anchor: .center) } }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, Space.s)
        .foregroundStyle(.white)
        .background(Color.black.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .statusBarHidden(false)
    }

    private func round(_ label: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 18, weight: .medium)).frame(width: 44, height: 44)
                .background(Color(white: 0.2), in: Circle()).contentShape(Circle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }

    private func delete() {
        let (gone, place) = (shown, index)
        let rest = photos.filter { $0.id != gone }
        if rest.isEmpty { dismiss() } else { shown = rest[min(place, rest.count - 1)].id }
        remove(gone)
    }
}

/// Appareil photo d'Apple, avec « Reprendre » et « Utiliser la photo ».
struct CameraPicker: UIViewControllerRepresentable {
    let taken: (Data?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(taken: taken) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let taken: (Data?) -> Void

        init(taken: @escaping (Data?) -> Void) { self.taken = taken }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            taken((info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.95))
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { taken(nil) }
    }
}

/// « Je t'écoute » : durée, onde de la voix, « Terminer ».
struct DictationPanel: View {
    let voice: VoiceNote
    let finish: () async -> Void
    let cancel: () -> Void
    @State private var levels = [Double](repeating: 0, count: 24)
    @State private var seconds = 0
    @State private var writing = false

    var body: some View {
        BottomPanel(title: "Je t'écoute", subtitle: "\(seconds / 60):" + String(format: "%02d", seconds % 60)) {
            HStack(spacing: 5) {
                ForEach(levels.indices, id: \.self) { index in
                    Capsule().fill(.primary).frame(width: 5, height: 10 + 50 * levels[index])
                }
            }
            .frame(height: 64)
            .accessibilityHidden(true)
        } footer: {
            InkButton(title: "Terminer", busy: writing) {
                guard !writing else { return }
                writing = true
                Task { await finish() }
            }
            TextButton(title: "Annuler", action: cancel)
        }
        .interactiveDismissDisabled()
        .task {
            while !Task.isCancelled && !writing {
                withAnimation(.linear(duration: 0.1)) { levels = levels.dropFirst() + [voice.level] }
                seconds = Int(voice.duration)
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }
}

/// Ce qui n'a pas marché et deux boutons, à la place de la ligne de l'IA. Celui de droite règle le problème.
struct ProblemCard: View {
    let message: AIFailure.Message
    let act: (AIFailure.Fix) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let buttons = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Space.s)) : AnyLayout(HStackLayout(spacing: Space.s))
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Image(systemName: "exclamationmark.circle").sized(18, .medium).accessibilityHidden(true)
                    .foregroundStyle(message.isError ? Strata.error : .primary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(message.title).sized(16, .semibold).foregroundStyle(message.isError ? Strata.error : .primary)
                    Text(message.detail).sized(14).foregroundStyle(Strata.muted)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, 7)
            .accessibilityElement(children: .combine)
            buttons {
                button(message.left)
                button(message.right)
            }
        }
        .padding(.horizontal, 14).padding(.top, Space.l).padding(.bottom, 14)
        .frame(maxWidth: .infinity, minHeight: 128, alignment: .leading)
        .raised(RoundedRectangle(cornerRadius: 32))
        .onAppear { AccessibilityNotification.Announcement("\(message.title). \(message.detail)").post() }
    }

    private func button(_ fix: AIFailure.Fix) -> some View {
        Button { act(fix) } label: {
            Text(fix.title).sized(15, .semibold).multilineTextAlignment(.center).padding(.horizontal, Space.s)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Strata.inner, in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
    }
}

/// « Création de tes cartes… ». On peut réviser, quitter l'app ou annuler.
struct WaitingView: View {
    let strata: Strata
    let review: () -> Void
    @Environment(CardCreator.self) private var creator

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 0) {
                        WaitRing(size: 92, line: 9, color: strata.badge, track: Strata.top.opacity(0.55)).padding(.top, 108)
                        Text("Création de tes cartes…").font(.title.bold()).padding(.top, 26).accessibilityAddTraits(.isHeader)
                        Text(creator.notifies == false ? "Tu peux quitter l'app. Tes cartes t'attendront ici."
                            : "Tu peux quitter l'app, on te prévient quand c'est prêt.")
                            .font(.body).frame(maxWidth: 270).padding(.top, 10)
                    }
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.horizontal, Strata.gutter)
                }
                .scrollBounceBehavior(.basedOnSize)
                VStack(spacing: 17) {
                    InkButton(title: "Réviser en attendant", action: review)
                    TextButton(title: "Annuler") { creator.cancel() }
                }
                .padding(.horizontal, Strata.gutter).padding(.bottom, Space.s).column()
            }
            .background(strata.page.ignoresSafeArea())
            .navigationTitle("Nouvelle carte")
            .navigationBarTitleDisplayMode(.inline)
        }
        .task { await creator.askToNotify() }
        .onAppear { creator.watching = true }
        .onDisappear { creator.watching = false }
    }
}

struct WaitRing: View {
    let size: CGFloat
    let line: CGFloat
    let color: Color
    let track: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { time in
            let turn = reduceMotion ? 0 : time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.2) / 1.2
            Circle().stroke(track, lineWidth: line)
                .overlay { Circle().trim(from: 0, to: 0.24).stroke(color, style: .init(lineWidth: line, lineCap: .round)).rotationEffect(.degrees(360 * turn - 135)) }
                .padding(line / 2)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Messages en bas de la révision, 12 points au-dessus des boutons. Ils passent par-dessus la carte sans la bouger.
struct BottomMessages: View {
    @Environment(CardCreator.self) private var creator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            NoticeBubble()
            if let news = creator.news {
                CreationBubble(news: news).transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? .default : .snappy, value: creator.news)
    }
}

/// « 8 cartes prêtes » ou « Tes cartes n'ont pas été créées » : reste jusqu'à ce qu'on la touche ou qu'on la glisse de côté.
private struct CreationBubble: View {
    let news: CardCreator.News
    @Environment(CardCreator.self) private var creator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drag: CGFloat = 0

    private var text: (title: String, detail: String) {
        switch news {
        case .ready(1): ("1 carte prête", "Touche pour la trier.")
        case .ready(let count): ("\(count) cartes prêtes", "Touche pour les trier.")
        case .failed: ("Tes cartes n'ont pas été créées", "Touche pour voir pourquoi.")
        }
    }

    var body: some View {
        HStack(spacing: Space.m) {
            Image(systemName: "rectangle.portrait.on.rectangle.portrait").font(.system(size: 18, weight: .medium)).foregroundStyle(.white)
                .frame(width: 40, height: 40).background(AILook.Tone.online.color, in: RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 1) {
                Text(text.title).sized(15, .bold)
                Text(text.detail).sized(15)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: 68)
        .background { RoundedRectangle(cornerRadius: 26).fill(Strata.top).shadow(color: .black.opacity(0.22), radius: 12, y: 8) }
        .contentShape(RoundedRectangle(cornerRadius: 26))
        .padding(.horizontal, Strata.gutter).column()
        .offset(x: drag)
        .opacity(reduceMotion ? 1 : 1 - min(0.6, abs(drag) / 500))
        .onTapGesture { creator.openNews() }
        .gesture(DragGesture(minimumDistance: 10)
            .onChanged { drag = $0.translation.width }
            .onEnded { value in
                guard abs(value.predictedEndTranslation.width) > 140 else { return withAnimation(.bouncy) { drag = 0 } }
                withAnimation(.easeIn(duration: 0.18)) { drag = value.translation.width < 0 ? -700 : 700 } completion: { creator.news = nil }
            })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(text.title). \(text.detail)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { creator.openNews() }
        .accessibilityAction(named: "Fermer") { creator.news = nil }
        .onAppear { AccessibilityNotification.Announcement("\(text.title). \(text.detail)").post() }
    }
}
#endif
