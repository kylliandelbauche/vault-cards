import SwiftData
import SwiftUI
import VaultCardsCore

/// Accueil : bloc du jour, brouillons à valider, création de cartes et tags.
/// L'action principale est fixée en bas sur iPhone et reste dans le bloc du jour sur Mac (Entrée).
struct HomeView: View {
    let showDrafts: () -> Void
    let openSync: () -> Void
    let generate: (NewCardSource) -> Void

    @Query private var storedCards: [StoredCard]
    @Query private var storedReviews: [StoredReview]
    @State private var session: Session?
    @State private var creating = false
    @State private var now = Date.now.millis
    @Environment(\.scenePhase) private var phase
    @Environment(\.timeZone) private var timeZone
    @Environment(\.modelContext) private var context
    @Environment(SyncService.self) private var sync

    struct Session: Identifiable {
        let id = UUID()
        let items: [SessionItem]
        let reviews: [Review]
        let free: Bool
        var tag: String?
    }

    var body: some View {
        // Recalculé à chaque affichage : une révision ou une carte ajoutée met l'accueil à jour.
        let cards = storedCards.map(\.card)
        let reviews = storedReviews.compactMap(\.review)
        let day = dayCounts(cards, reviews, now: now)
        let refreshAt = phase == .active ? day.nextRefresh(after: now) : nil
        let allTags = tagCounts(cards, reviews, now: now)
        let drafts = storedCards.filter { $0.deletedAt == nil && $0.status == CardStatus.draft.rawValue }.count
        let study: (String?) -> Void = { tag in
            // Une carte peut arriver à échéance entre le dernier affichage et le toucher.
            let now = Date.now.millis
            let due = buildQueue(cards, reviews, now: now, tag: tag)
            session = due.isEmpty
                ? Session(items: freeQueue(cards, reviews, now: now, tag: tag), reviews: reviews, free: true, tag: tag)
                : Session(items: due, reviews: reviews, free: false, tag: tag)
        }
        let start = { study(nil) }
        return NavigationStack {
            PageColumn {
                if day.total == 0 && drafts == 0 {
                    GettingStarted(create: { creating = true }, openSync: sync.folderName == nil ? openSync : nil)
                }
                if day.total > 0 {
                    TodayCard(day: day, now: now) {
                        #if os(macOS)
                        StartButton(today: day.today, action: start)
                        #endif
                    }
                }
                if drafts > 0 {
                    DraftsRow(count: drafts, action: showDrafts)
                }
                NewCardsBlock(create: create)
                let shortcuts = Tags.shortcuts(allTags)
                if !shortcuts.isEmpty {
                    TagGrid(tags: shortcuts, study: study) {
                        TagsView(tags: allTags, today: day.today, study: study)
                    }
                }
            }
            #if os(iOS)
            .modifier(BottomBar(visible: day.total > 0) {
                StartButton(today: day.today, action: start)
                    .padding(.horizontal)
                    .padding(.bottom, 8)
            })
            #endif
            .refreshable { await sync.sync(context) }
            .navigationTitle("Vault Cards")
            .toolbar {
                #if os(macOS)
                ToolbarItem {
                    Button {
                        sync.soon(context)
                    } label: {
                        Label("Synchroniser", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .keyboardShortcut("r")
                    .disabled(sync.isSyncing || sync.folderName == nil)
                    .help(sync.folderName == nil ? "Choisis un dossier dans « Synchro »." : "Synchroniser maintenant")
                }
                #endif
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        sourceButton(.manual)
                        Section("Générer avec l'IA") {
                            ForEach(NewCardSource.ai) { sourceButton($0) }
                        }
                    } label: {
                        Label("Nouvelles cartes", systemImage: "plus")
                    }
                    .help("Nouvelles cartes")
                }
            }
            .sheet(item: $session, onDismiss: { sync.soon(context) }) { s in
                ReviewSessionView(items: s.items, reviews: s.reviews, free: s.free, tag: s.tag)
            }
            .sheet(isPresented: $creating) { CardEditor(card: nil) }
        }
        .onAppear { now = Date.now.millis }
        .onChange(of: phase) { if phase == .active { now = Date.now.millis } }
        .onChange(of: timeZone) { now = Date.now.millis }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemClockDidChange)) { _ in
            now = Date.now.millis
        }
        // Un changement d'heure peut modifier le délai sans déplacer l'échéance.
        .task(id: [now, refreshAt]) {
            guard let refreshAt else { return }
            do {
                try await Task.sleep(for: .milliseconds(max(0, refreshAt - Date.now.millis)))
            } catch { return }
            now = Date.now.millis
        }
    }

    private func create(_ source: NewCardSource) {
        if source == .manual { creating = true } else { generate(source) }
    }

    private func sourceButton(_ source: NewCardSource) -> some View {
        Button { create(source) } label: { Label(source.title, systemImage: source.systemImage) }
    }
}

/// Brouillons proposés par l'IA en attente : un lien vers « Générer », où ils s'acceptent.
private struct DraftsRow: View {
    let count: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.m) {
                Image(systemName: "sparkles").font(.title3).foregroundStyle(.secondary).frame(width: 28)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(count > 1 ? "\(count) brouillons à valider" : "1 brouillon à valider").font(.headline)
                    Text("Propositions de l'IA, pas encore en révision").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
        }
        .buttonStyle(CardButtonStyle())
    }
}

#if os(iOS)
/// Barre du bas de l'accueil (action principale). iOS 26 : `safeAreaBar`, qui ajoute l'effet de bord de défilement
/// (le contenu s'estompe sous le bouton au lieu de passer net derrière), comme sous la barre de navigation.
private struct BottomBar<Bar: View>: ViewModifier {
    let visible: Bool
    @ViewBuilder let bar: () -> Bar

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            content.safeAreaBar(edge: .bottom) { if visible { bar() } }
        } else {
            content.safeAreaInset(edge: .bottom) { if visible { bar() } }
        }
        #else
        content.safeAreaInset(edge: .bottom) { if visible { bar() } }
        #endif
    }
}
#endif
