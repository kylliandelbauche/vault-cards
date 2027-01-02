#if os(iOS)
import SwiftUI
import VaultCardsCore

/// Pages des réglages. « Nouvelle carte » en ouvre une directement, sans passer par la première.
enum AIRoute: Hashable, Identifiable {
    case settings, sync, ai, add, about, how
    case key(AIService)
    case service(AIService)
    case models(AIService)

    var id: Self { self }
}

/// Réglages de l'iPhone : synchro et IA.
struct SettingsSheet: View {
    var root = AIRoute.settings
    @Environment(\.dismiss) private var dismiss
    @State private var path: [AIRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            page(root)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Fermer", systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly)
                    }
                }
                .navigationDestination(for: AIRoute.self, destination: page)
        }
        .tint(.primary)
    }

    @ViewBuilder private func page(_ route: AIRoute) -> some View {
        switch route {
        case .settings: SettingsHome()
        case .sync: SyncPage()
        case .ai: AIPage(path: $path)
        case .add: AIAddPage()
        case .key(let service): AIKeyPage(service: service) { replaced in
            if path.isEmpty && replaced { dismiss() } else if replaced { path.removeLast() } else { path = Array(path.prefix { $0 == .ai || $0 == .add }) + [.service(service)] }
        }
        case .about: AIAboutPage()
        case .how: AIHowPage { path.removeAll { $0 == .about || $0 == .how } }
        case .service(let service): AIServicePage(service: service) { if path.isEmpty { dismiss() } else { path.removeLast() } }
        case .models(let service): AIModelsPage(service: service)
        }
    }
}

/// Page de réglages : contenu qui défile, bouton principal fixé en bas.
struct SettingsPage<Content: View, Footer: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    @ViewBuilder let footer: () -> Footer

    var body: some View {
        VStack(spacing: Space.m) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.m, content: content)
                    .padding(.horizontal, Strata.gutter).padding(.top, Space.l).padding(.bottom, Space.xl).column()
            }
            .scrollDismissesKeyboard(.interactively)
            .faded()
            if Footer.self != EmptyView.self {
                VStack(spacing: Space.s, content: footer).padding(.horizontal, Strata.gutter).padding(.bottom, Space.s).column()
            }
        }
        .background(Strata.shelf.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension SettingsPage where Footer == EmptyView {
    init(title: String, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, content: content, footer: { EmptyView() })
    }
}

/// Titre, lignes, puis une phrase d'aide.
struct SettingsGroup<Content: View>: View {
    var title: String?
    var note: String?
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let title { StrataLabel(title) }
            content()
            if let note { Text(note).sized(14).padding(.horizontal, 6).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(.bottom, Space.l)
    }
}

/// Ligne de 60 d'une liste groupée.
struct SettingsRow<Accessory: View>: View {
    let title: String
    var icon: String?
    var value: String?
    var valueColor = Strata.muted
    @ViewBuilder let accessory: () -> Accessory
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let line = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: Space.s))
        HStack(spacing: Space.m) {
            if let icon { Image(systemName: icon).font(.headline).frame(minWidth: 24).accessibilityHidden(true) }
            line {
                Text(title).font(.headline).multilineTextAlignment(.leading).layoutPriority(1)
                if !typeSize.isAccessibilitySize { Spacer(minLength: Space.s) }
                if let value { Text(value).font(.subheadline).foregroundStyle(valueColor).lineLimit(1).truncationMode(.middle) }
            }
            if typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            accessory()
        }
        .padding(.horizontal, 18).padding(.vertical, Space.s).frame(maxWidth: .infinity, minHeight: 60)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct RowDivider: View {
    var body: some View { Divider().padding(.leading, 18) }
}

private struct SettingsHome: View {
    @Environment(SyncService.self) private var sync
    @Environment(AISettings.self) private var ai

    var body: some View {
        SettingsPage(title: "Réglages") {
            RowGroup {
                NavigationLink(value: AIRoute.sync) {
                    SettingsRow(title: "Synchro", icon: "arrow.triangle.2.circlepath",
                                value: sync.needsAttention ? "À vérifier" : sync.folderName ?? "Aucun dossier") { Chevron() }
                }
                RowDivider()
                NavigationLink(value: AIRoute.ai) { SettingsRow(title: "IA", icon: "cpu", value: choice) { Chevron() } }
            }
        }
    }

    private var choice: String {
        switch ai.choice {
        case .apple: "IA d'Apple"
        case .online(let service): service.name
        case nil: "Aucune"
        }
    }
}

/// « IA » : la case choisit, le reste de la ligne d'une IA en ligne ouvre sa page.
private struct AIPage: View {
    @Binding var path: [AIRoute]
    @Environment(AISettings.self) private var ai
    @State private var explaining = false

    var body: some View {
        SettingsPage(title: "IA") {
            SettingsGroup(title: "Sur ton iPhone") {
                Button {
                    if ai.apple != .incompatible { ai.choose(.apple) }
                    if ai.apple != .ready { explaining = true }
                } label: {
                    AIRow(look: .apple(ai.apple)) {
                        if ai.apple == .ready { CheckCircle(on: ai.choice == .apple) } else { Chevron() }
                    }
                }
                .accessibilityAddTraits(ai.choice == .apple ? .isSelected : [])
            }
            SettingsGroup(title: "En ligne", note: ai.services.isEmpty && ai.apple != .ready ? nil : "Touche une IA pour l'utiliser.") {
                VStack(spacing: Space.m) {
                    ForEach(ai.services, id: \.self, content: line)
                    NavigationLink(value: AIRoute.add) { AIRow(look: .add) { Chevron() } }
                }
            }
        }
        .buttonStyle(PressStyle())
        .overlay(alignment: .bottom) { NoticeBubble() }
        .onAppear { ai.refresh() }
        .sheet(isPresented: $explaining) {
            AppleAIHelp {
                explaining = false
                if ai.services.isEmpty { path.append(.add) }
            }
        }
    }

    private func line(_ service: AIService) -> some View {
        let on = ai.choice == .online(service)
        return AIRow(look: .online(service)) { Color.clear.frame(width: 26, height: 26) }
            .accessibilityHidden(true)
            .overlay {
                HStack(spacing: 0) {
                    Button { path.append(.service(service)) } label: { Color.clear.contentShape(Rectangle()) }
                        .accessibilityLabel("Réglages de \(service.name)")
                    Button { ai.choose(.online(service)) } label: {
                        CheckCircle(on: on).frame(width: 64).frame(maxHeight: .infinity).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Utiliser \(service.name)")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
    }
}

/// « IA en ligne » : choisir un service. Déjà réglé, il ouvre sa page.
private struct AIAddPage: View {
    @Environment(AISettings.self) private var ai

    var body: some View {
        SettingsPage(title: "IA en ligne") {
            RowGroup {
                ForEach(AIService.allCases, id: \.self) { service in
                    NavigationLink(value: ai.hints[service] == nil ? AIRoute.key(service) : .service(service)) {
                        SettingsRow(title: service.provider, value: service == .openRouter ? "Beaucoup d'IA" : service.name) { Chevron() }
                    }
                    if service != AIService.allCases.last { RowDivider() }
                }
            }
        }
    }
}

/// Coller et vérifier la clé d'un service.
private struct AIKeyPage: View {
    let service: AIService
    /// `true` : la clé remplace celle qui était là.
    let saved: (Bool) -> Void

    @Environment(AISettings.self) private var ai
    @Environment(Notices.self) private var notices
    @State private var key = ""
    @State private var problem: String?
    @State private var checking: Task<Void, Never>?
    @FocusState private var typing: Bool

    var body: some View {
        SettingsPage(title: "\(service.name), par \(service.provider)") {
            SettingsGroup(title: "Ta clé", note: "Elle reste sur cet appareil. Le service te facture l'usage.") { field }
            NavigationLink(value: AIRoute.about) {
                AIRow(look: AILook(name: "C'est quoi une clé ?", detail: "Même avec un abonnement, lis ça.", icon: "questionmark", tone: .none)) { Chevron() }
            }
            .buttonStyle(PressStyle())
        } footer: {
            InkButton(title: "Vérifier la clé", busy: ai.checking, action: check).modifier(ErrorBubble(text: problem))
        }
        .onDisappear { checking?.cancel() }
    }

    private static let pasteFill = Color(uiColor: UIColor { UIColor(RGB($0.userInterfaceStyle == .dark ? 0x3A3C44 : 0xE9EAEE)) })

    private var field: some View {
        HStack(spacing: Space.s) {
            ZStack(alignment: .leading) {
                // Masquée dès que le clavier est fermé : on reconnaît sa clé à ses 4 derniers caractères.
                if !key.isEmpty && !typing {
                    Text(APIKey.masked(key)).lineLimit(1).truncationMode(.head).accessibilityLabel("Clé collée, finit par \(key.suffix(4))")
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()).onTapGesture { typing = true }
                }
                SecureField("Ta clé", text: $key, prompt: Text("Colle ta clé ici").foregroundStyle(Strata.muted))
                    .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.done)
                    .focused($typing).onSubmit(check)
                    .opacity(key.isEmpty || typing ? 1 : 0)
                    .accessibilityHidden(!key.isEmpty && !typing)
            }
            if key.isEmpty {
                // Bouton du système : iOS ne demande pas d'autorisation de coller.
                PasteButton(payloadType: String.self) { pasted in
                    typing = false
                    key = (pasted.first ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                }
                .labelStyle(.titleOnly).buttonBorderShape(.capsule).tint(Self.pasteFill)
            } else {
                Button {
                    key = ""
                } label: {
                    Text("Effacer").sized(15, .semibold).padding(.horizontal, Space.l).frame(minHeight: 44)
                        .background(Self.pasteFill, in: Capsule()).contentShape(Capsule())
                }
                .buttonStyle(PressStyle())
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .padding(.leading, 20).padding(.trailing, 6).frame(minHeight: 56)
        .raised(Capsule())
        .modifier(FieldOutline(color: problem != nil ? Strata.error : nil))
        .onChange(of: key) { problem = nil }
    }

    private func check() {
        guard !ai.checking else { return }
        typing = false
        problem = nil
        let replaced = ai.hints[service] != nil
        checking = Task {
            switch await ai.save(key, for: service) {
            case .failed(let text): if !text.isEmpty { problem = text }
            case .saved(let verified):
                key = ""
                if !replaced { ai.choose(.online(service)) }
                notices.show(verified ? "Clé vérifiée" : "Clé enregistrée, pas encore vérifiée")
                saved(replaced)
            }
        }
    }
}

private struct AIAboutPage: View {
    var body: some View {
        SettingsPage(title: "C'est quoi une clé ?") {
            InfoBlock(title: "Un code secret", text: "Il permet à Vault Cards d'utiliser une IA en ligne à ta place. Ne le donne à personne.")
            InfoBlock(title: "Tu as déjà un abonnement ?", text: "ChatGPT, Claude… Ton abonnement sert dans leur app. En général, il ne te donne pas de clé.")
            InfoBlock(title: "Une clé se paie à part",
                      text: "Pas chaque mois, mais selon ce que tu utilises. Certains services ont un essai gratuit, et certains abonnements un crédit.")
            InfoBlock(title: "Pas envie d'une clé ?", text: "L'IA d'Apple est gratuite, si ton iPhone est compatible. Tu peux aussi créer tes cartes à la main.")
        } footer: {
            NavigationLink(value: AIRoute.how) { InkLabel(title: "Comment avoir une clé") }.buttonStyle(PressStyle())
        }
    }
}

private struct AIHowPage: View {
    let ready: () -> Void

    var body: some View {
        SettingsPage(title: "Avoir une clé") {
            SettingsGroup(title: "Ce qu'il te faut") {
                VStack(spacing: Space.m) {
                    InfoBlock(title: "Un compte développeur", text: "Chez le service que tu choisis. Souvent, il est à part de ton compte habituel.")
                    InfoBlock(title: "Souvent, un moyen de paiement", text: "Et l'âge minimum demandé par le service.")
                }
            }
            SettingsGroup(title: "En général, ça se passe comme ça") {
                Steps(steps: [.init(text: "Va dans l'**espace développeur** du service."), .init(text: "Crée une **clé API**."),
                              .init(text: "Copie-la tout de suite.", detail: "Souvent, elle s'affiche une seule fois."),
                              .init(text: "Reviens ici et colle-la.")])
            }
        } footer: {
            InkButton(title: "J'ai ma clé", action: ready)
        }
    }
}

/// Modèle, accord et clé d'un service.
private struct AIServicePage: View {
    let service: AIService
    let deleted: () -> Void

    @Environment(AISettings.self) private var ai
    @Environment(Notices.self) private var notices
    @State private var deleting = false

    var body: some View {
        let model = ai.model(service), agrees = ai.agrees(to: service)
        SettingsPage(title: service.provider) {
            SettingsGroup(title: "Modèle") {
                RowGroup {
                    Button { ai.setModel(nil, for: service) } label: {
                        SettingsRow(title: "Conseillé par l'app") { CheckCircle(on: model == nil) }
                    }
                    .accessibilityAddTraits(model == nil ? .isSelected : [])
                    RowDivider()
                    NavigationLink(value: AIRoute.models(service)) {
                        SettingsRow(title: "Voir tous les modèles", value: model?.name) { Chevron() }
                    }
                }
            }
            SettingsGroup(title: "Ton accord", note: agrees ? "Éteins-le quand tu veux. On te redemandera."
                          : "Rien ne part sans ton oui. On te le demande au premier envoi.") {
                Toggle(isOn: Binding(get: { agrees }, set: { ai.setAgreement($0, to: service) })) {
                    Text("Envoyer mes textes et mes photos à \(service.provider)").font(.headline).fixedSize(horizontal: false, vertical: true)
                }
                .tint(AILook.Tone.apple.color)
                .padding(.horizontal, 18).padding(.vertical, Space.s).frame(minHeight: 60)
                .raised(RoundedRectangle(cornerRadius: 28))
            }
            SettingsGroup(title: "Clé") {
                RowGroup {
                    NavigationLink(value: AIRoute.key(service)) {
                        SettingsRow(title: "Remplacer la clé", icon: "key", value: ai.hints[service]) { EmptyView() }
                    }
                    RowDivider()
                    Button { deleting = true } label: {
                        SettingsRow(title: "Supprimer la clé", icon: "trash") { EmptyView() }.foregroundStyle(Strata.error)
                    }
                }
            }
        }
        .overlay(alignment: .bottom) { NoticeBubble() }
        .alert("Supprimer la clé de \(service.name) ?", isPresented: $deleting) {
            Button("Annuler", role: .cancel) {}
            Button("Supprimer la clé", role: .destructive) {
                ai.delete(service)
                deleted()
                notices.show("Clé de \(service.name) supprimée")
            }
        } message: {
            Text("\(service.name) ne créera plus de cartes. Celles que tu as déjà restent. Pour réutiliser \(service.name), tu devras recoller ta clé.")
        }
    }
}

/// Tous les modèles utilisables du service, avec ses vrais noms.
private struct AIModelsPage: View {
    let service: AIService

    @Environment(AISettings.self) private var ai
    @State private var models: [AIModel]?
    @State private var problem: String?
    @State private var query = ""
    @State private var attempt = 0

    var body: some View {
        let chosen = ai.model(service)
        let found = (models ?? []).filter { query.isEmpty || $0.name.localizedStandardContains(query) || $0.id.localizedStandardContains(query) }
        SettingsPage(title: "Modèle") {
            SearchField(prompt: "Chercher", query: $query).padding(.bottom, Space.l)
            if query.isEmpty {
                SettingsGroup(title: "Conseillé") {
                    RowGroup { row("Conseillé par l'app", on: chosen == nil) { ai.setModel(nil, for: service) } }
                }
            }
            SettingsGroup(title: "Tous les modèles") {
                RowGroup {
                    if let problem {
                        Button { attempt += 1 } label: {
                            SettingsRow(title: problem, value: "Réessayer") { Image(systemName: "arrow.clockwise") }.foregroundStyle(Strata.error)
                        }
                    } else if models == nil {
                        HStack { ProgressView() }.frame(maxWidth: .infinity, minHeight: 60).accessibilityLabel("Chargement des modèles")
                    } else if found.isEmpty {
                        Text("Aucun modèle trouvé").font(.headline).padding(18).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(found) { model in
                        row(model.name, on: chosen?.id == model.id) { ai.setModel(model, for: service) }
                        if model.id != found.last?.id { RowDivider() }
                    }
                }
            }
        }
        .task(id: attempt) {
            guard models == nil else { return }
            problem = nil
            do { models = try await ai.loadModels(service) } catch is CancellationError {} catch {
                problem = (error as? AIFailure ?? .impossible).message.title
            }
        }
    }

    private func row(_ name: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { SettingsRow(title: name) { if on { CheckCircle(on: true) } } }
            .accessibilityAddTraits(on ? .isSelected : [])
    }
}
#endif
