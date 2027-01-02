#if os(iOS)
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import VaultCardsCore

/// « Synchro » : choisir le dossier une fois, puis tout se fait seul. Un blocage s'affiche dans la bulle d'erreur.
struct SyncPage: View {
    @Environment(SyncService.self) private var sync
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var choosing = false
    @State private var reading = false
    /// Synchro demandée ici. Celles qui partent seules ne changent pas le bouton.
    @State private var forcing = false

    var body: some View {
        SettingsPage(title: "Synchro") {
            if sync.hasFolder { folder } else { invitation }
            // Très grand texte : la page défile, et sa fin doit pouvoir passer au-dessus de la bulle.
            if typeSize.isAccessibilitySize, problem != nil { Color.clear.frame(height: 130) }
        } footer: {
            button.modifier(ErrorBubble(text: forcing ? nil : problem, open: readable ? { reading = true } : nil))
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder]) { result in
            guard case .success(let url) = result else { return }
            sync.choose(url, context: context)
            if sync.trouble == nil { force() }
        }
        .sheet(isPresented: $reading) { UnreadChanges(lines: sync.problems) { sync.forgetSkipped() } }
    }

    private var invitation: some View {
        let strata = Strata(TagTint(.blue))
        return StrataStack {
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: "arrow.triangle.2.circlepath").font(.headline).foregroundStyle(.white).frame(width: 42, height: 42)
                    .background(strata.badge, in: RoundedRectangle(cornerRadius: 14)).accessibilityHidden(true)
                Text("Retrouve tes cartes sur tous tes appareils").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            }
            .padding(.horizontal, 24).padding(.vertical, 20)
            .stratum(0, fill: Strata.top)
            Text("Choisis le même dossier sur ton iPhone et ton Mac, par exemple dans iCloud Drive.")
                .padding(.horizontal, 24).padding(.vertical, Space.l).stratum(1, fill: strata.layer(0))
            Text("Sans dossier, tes cartes restent sur cet iPhone.")
                .padding(.horizontal, 24).padding(.vertical, Space.l).stratum(2, fill: strata.layer(1))
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var folder: some View {
        let missing = sync.trouble == .missing
        return VStack(alignment: .leading, spacing: Space.m - Space.l) {
            SettingsGroup(note: "Tout se fait tout seul. Choisis ce même dossier sur ton Mac.") {
                RowGroup {
                    SettingsRow(title: "Dossier", value: missing ? "Introuvable" : sync.folderName,
                                valueColor: missing ? Strata.error : Strata.muted) { EmptyView() }
                    RowDivider()
                    // « À l'instant » ne reste pas affiché quand la synchro ne passe plus.
                    TimelineView(.periodic(from: .now, by: 20)) { time in
                        SettingsRow(title: "Dernière synchro", value: sync.lastSync.map { syncDateLabel($0, now: time.date) } ?? "Pas encore faite") { EmptyView() }
                    }
                }
            }
            RowGroup {
                Button { choosing = true } label: { SettingsRow(title: "Changer de dossier", icon: "folder") { EmptyView() } }
            }
        }
    }

    @ViewBuilder private var button: some View {
        if !sync.hasFolder {
            InkButton(title: "Choisir un dossier", icon: "folder") { choosing = true }
        } else if sync.trouble?.needsFolder == true {
            InkButton(title: "Choisir le dossier", icon: "folder") { choosing = true }
        } else {
            InkButton(title: forcing ? "Synchro en cours…" : sync.trouble == nil ? "Synchroniser maintenant" : "Réessayer", busy: forcing, action: force)
        }
    }

    private var readable: Bool { sync.trouble == nil && !sync.needsUpdate && !sync.problems.isEmpty }

    private var problem: String? {
        switch sync.trouble {
        case .missing: return "Dossier introuvable. Tes cartes restent sur cet iPhone."
        case .storage: return "Synchro impossible. Vérifie l'espace libre de ton iPhone."
        case .some(let trouble): return trouble.message
        case nil: break
        }
        if sync.needsUpdate { return "Mets l'app à jour pour recevoir tous les changements." }
        let count = sync.problems.count
        return count == 0 ? nil : count == 1 ? "1 changement n'a pas pu être lu." : "\(count) changements n'ont pas pu être lus."
    }

    private func force() {
        guard !forcing else { return }
        forcing = true
        Task {
            // Une synchro dure souvent moins d'un dixième de seconde : sans ce délai, le bouton ne ferait que clignoter.
            async let shown: Void? = try? Task.sleep(for: .seconds(0.6))
            await sync.sync(context)
            while sync.isSyncing { try? await Task.sleep(for: .seconds(0.1)) }
            _ = await shown
            forcing = false
        }
    }
}

/// Changements pas lus, avec l'appareil et la ligne. Les avoir vus suffit : la bulle disparaît ensuite.
private struct UnreadChanges: View {
    let seen: () -> Void
    @State private var lines: [String]
    @Environment(\.dismiss) private var dismiss

    init(lines: [String], seen: @escaping () -> Void) {
        _lines = State(initialValue: lines)
        self.seen = seen
    }

    var body: some View {
        BottomPanel(title: "Changements pas lus", subtitle: "Le reste est bien synchronisé.") {
            VStack(alignment: .leading, spacing: Space.m) {
                ForEach(lines, id: \.self) { Text($0).sized(15).fixedSize(horizontal: false, vertical: true) }
            }
            .padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .raised(RoundedRectangle(cornerRadius: 27))
        } footer: {
            InkButton(title: "J'ai compris") {
                seen()
                dismiss()
            }
        }
    }
}
#endif
