import SwiftData
import SwiftUI

@main
struct VaultCardsApp: App {
    /// Base locale de l'appareil (SwiftData, stockée en SQLite), jamais synchronisée par iCloud : la synchro passe par
    /// le dossier choisi par l'utilisateur (SyncService, spec docs/specs/2026-11-25-app-apple-native.md).
    let container: ModelContainer = {
        let schema = LocalStore.schema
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
    @State private var sync = SyncService(defaults: DemoData.isActive ? DemoData.defaults : .standard)
    @State private var aiKey = AISettings(defaults: DemoData.isActive ? DemoData.defaults : .standard)
    #else
    @State private var sync = SyncService()
    @State private var aiKey = AISettings()
    #endif
    @State private var notices = Notices()
    #if os(iOS)
    @State private var creator = CardCreator()
    #endif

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
        #if os(iOS)
        .environment(creator)
        #endif
        #if os(macOS)
        // Mac : réglages dans leur propre fenêtre, menu Vault Cards › Réglages… (⌘,).
        Settings {
            SettingsView()
                .frame(width: 480)
                .fixedSize(horizontal: false, vertical: true)
                .environment(aiKey)
        }
        #endif
    }
}

/// Mac : barre latérale, la navigation attendue par les HIG. iPhone : `PhoneRoot`.
struct RootView: View {
    #if os(iOS)
    var body: some View {
        PhoneRoot().modifier(SyncLifecycle())
    }
    #else
    @State private var tab = AppTab.home
    @State private var generateRequest: NewCardSource?
    @State private var generatePage = GenerateView.Page.create

    enum AppTab: Hashable { case home, cards, generate, sync }

    var body: some View {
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
                GenerateView(request: $generateRequest, page: $generatePage)
            }
            Tab("Synchro", systemImage: "arrow.triangle.2.circlepath", value: .sync) {
                NavigationStack { SyncView() }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .overlay(alignment: .top) { NoticeBubble() }
        // Une action quittée avant son lancement ne doit pas se rejouer à la prochaine visite.
        .onChange(of: tab) { _, selected in
            if selected != .generate { generateRequest = nil }
        }
        .modifier(SyncLifecycle())
    }
    #endif
}

/// Au retour dans l'app, les changements des autres appareils sont lus. Au premier plan, le dossier est surveillé :
/// les changements arrivent en quelques secondes. En secours, pour un fournisseur qui ne prévient pas, une synchro
/// par minute.
private struct SyncLifecycle: ViewModifier {
    @Environment(SyncService.self) private var sync
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        content
            .onChange(of: phase, initial: true) { _, now in
                switch now {
                case .active:
                    sync.watch(context)
                    sync.soon(context)
                case .background: sync.unwatch()
                default: break
                }
            }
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
