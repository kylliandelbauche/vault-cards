import SwiftData
import SwiftUI

@main
struct VaultCardsApp: App {
    /// Base locale de l'appareil (SwiftData, stockée en SQLite), jamais synchronisée par iCloud : la synchro passe par
    /// le dossier choisi par l'utilisateur (SyncService, spec docs/specs/2026-11-25-app-apple-native.md).
    let container: ModelContainer = {
        let schema = Schema([StoredCard.self, StoredReview.self])
        #if DEBUG
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: DemoData.isActive, cloudKitDatabase: .none)
        #else
        let config = ModelConfiguration(schema: schema, cloudKitDatabase: .none)
        #endif
        do {
            let container = try ModelContainer(for: schema, configurations: [config])
            #if DEBUG
            DemoData.fill(container.mainContext)
            #endif
            return container
        } catch {
            fatalError("Base locale illisible : \(error)")
        }
    }()
    #if DEBUG
    @State private var sync = SyncService(defaults: DemoData.isActive ? DemoData.defaults() : .standard)
    #else
    @State private var sync = SyncService()
    #endif
    @State private var aiKey = AIKeySettings()
    @State private var notices = Notices()

    var body: some Scene {
        WindowGroup {
            RootView()
                #if os(macOS)
                .frame(minWidth: 720, minHeight: 520)
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 1040, height: 760)
        .windowResizability(.contentMinSize)
        #endif
        .modelContainer(container)
        .environment(sync)
        .environment(aiKey)
        .environment(notices)
        #if os(macOS)
        // Mac : réglages dans leur propre fenêtre, menu Vault Cards › Réglages… (⌘,).
        Settings {
            SettingsView()
                .environment(aiKey)
        }
        #endif
    }
}

struct RootView: View {
    @Environment(SyncService.self) private var sync
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase

    @State private var tab = AppTab.home
    @State private var generateRequest: NewCardSource?
    @State private var generatePage = GenerateView.Page.create

    enum AppTab: Hashable { case home, cards, generate, sync, settings }

    var body: some View {
        // iPhone : barre d'onglets. Mac (et iPad en largeur) : barre latérale, la navigation attendue par les HIG.
        TabView(selection: $tab) {
            Tab("Accueil", systemImage: "rectangle.stack", value: .home) {
                HomeView(showDrafts: {
                    generatePage = .drafts
                    tab = .generate
                }, openSync: { tab = .sync }) { source in
                    generateRequest = source
                    tab = .generate
                }
            }
            Tab("Mes cartes", systemImage: "list.bullet", value: .cards) {
                CardsView()
            }
            Tab("Générer", systemImage: "sparkles", value: .generate) {
                GenerateView(request: $generateRequest, page: $generatePage) { tab = .settings }
            }
            Tab("Synchro", systemImage: "arrow.triangle.2.circlepath", value: .sync) {
                SyncView()
            }
            #if os(iOS)
            Tab("Réglages", systemImage: "gear", value: .settings) {
                SettingsView()
            }
            #endif
        }
        .tabViewStyle(.sidebarAdaptable)
        .modifier(NoticeOverlay())
        // Une action quittée avant son lancement ne doit pas se rejouer à la prochaine visite.
        .onChange(of: tab) { _, selected in
            if selected != .generate { generateRequest = nil }
        }
        // Au retour dans l'app, les changements des autres appareils sont lus.
        // Au premier plan, le dossier est surveillé : les changements arrivent en quelques secondes.
        .onChange(of: phase, initial: true) { _, now in
            switch now {
            case .active:
                sync.watch(context)
                sync.soon(context)
            case .background: sync.unwatch()
            default: break
            }
        }
        // En secours (fournisseur qui ne prévient pas), tant que l'app est active : une synchro par minute.
        .task(id: phase) {
            guard phase == .active else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                if Task.isCancelled { break }
                await sync.sync(context)
            }
        }
    }
}
