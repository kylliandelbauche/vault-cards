#if os(macOS)
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// « Synchro » : dossier choisi (iCloud Drive, Google Drive…), état de la dernière synchro et lignes ignorées.
struct SyncView: View {
    @Environment(SyncService.self) private var sync
    @Environment(\.modelContext) private var context
    @State private var choosing = false

    var body: some View {
        PageColumn {
            if let error = sync.error { Banner(kind: .error, text: error) }
            if sync.needsUpdate {
                Banner(kind: .warning, text: "Mets l'app à jour : une partie du dossier vient d'une version plus récente.")
            }
            if let name = sync.folderName {
                connected(name)
            } else {
                invitation
            }
            if !sync.problems.isEmpty {
                VStack(alignment: .leading, spacing: Space.m) {
                    Text("Lignes ignorées").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    VStack(alignment: .leading, spacing: Space.s) {
                        ForEach(Array(sync.problems.enumerated()), id: \.offset) { _, problem in
                            Text(problem).font(.callout)
                        }
                    }
                    .cardSurface()
                }
            }
        }
        .navigationTitle("Synchro")
        // Lignes vues : elles ne reviennent pas à la prochaine ouverture.
        .onDisappear { sync.forgetSkipped() }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { sync.choose(url, context: context) }
        }
    }

    private var invitation: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Retrouve tes cartes sur tous tes appareils").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                Text("Choisis le même dossier sur ton Mac et ton iPhone, par exemple dans iCloud Drive ou Google Drive. "
                     + "Sans dossier, tes cartes restent sur cet appareil.")
                    .foregroundStyle(.secondary)
            }
            Button("Choisir un dossier", systemImage: "folder") { choosing = true }
                .controlSize(.large)
                .modifier(PrimaryStyle())
        }
        .cardSurface(padding: Space.xl)
    }

    private func connected(_ folder: String) -> some View {
        VStack(alignment: .leading, spacing: Space.l) {
            LabeledContent("Dossier", value: folder)
            Divider()
            LabeledContent("Dernière synchro",
                           value: sync.lastSync?.formatted(date: .abbreviated, time: .shortened) ?? "Pas encore faite")
            Divider()
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.m) { actions }
                VStack(alignment: .leading, spacing: Space.m) { actions }
            }
            .controlSize(.large)
            Text("Vault Cards range ses fichiers dans un sous-dossier VaultCards.").font(.callout).foregroundStyle(.secondary)
        }
        .cardSurface(padding: Space.xl)
    }

    @ViewBuilder private var actions: some View {
        Button {
            Task { await sync.sync(context) }
        } label: {
            HStack(spacing: Space.s) {
                if sync.isSyncing { ProgressView().controlSize(.small) }
                Text(sync.isSyncing ? "Synchro en cours…" : "Synchroniser maintenant")
            }
        }
        .modifier(PrimaryStyle())
        .disabled(sync.isSyncing)
        Button("Changer de dossier") { choosing = true }
            .modifier(PrimaryStyle(prominent: false))
    }
}
#endif
