#if os(iOS)
import SwiftUI

/// Réglages de l'iPhone : synchro et clé IA.
struct SettingsSheet: View {
    @Environment(SyncService.self) private var sync
    @Environment(AIKeySettings.self) private var aiKey
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                NavigationLink { SyncView() } label: {
                    row("Synchro", "arrow.triangle.2.circlepath",
                        sync.error != nil || sync.needsUpdate ? "À vérifier" : sync.folderName ?? "Aucun dossier")
                }
                NavigationLink { SettingsView(title: "Clé IA") } label: {
                    row("Clé IA", "key", aiKey.hasKey ? "Enregistrée" : "Aucune")
                }
            }
            .navigationTitle("Réglages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer", systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly)
                }
            }
        }
        .tint(.primary)
    }

    private func row(_ title: String, _ icon: String, _ value: String) -> some View {
        LabeledContent { Text(value).lineLimit(1) } label: { Label(title, systemImage: icon) }.frame(minHeight: 44)
    }
}
#endif
