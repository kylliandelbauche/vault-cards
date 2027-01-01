#if os(macOS)
import SwiftUI
import VaultCardsCore

/// Réglages du Mac (⌘,) : la clé API Anthropic de l'utilisateur. L'iPhone a ses propres pages (`AIPages`).
struct SettingsView: View {
    @Environment(AISettings.self) private var aiKey
    @State private var keyInput = ""
    @State private var replacing = false
    @State private var confirmingDelete = false
    @State private var message: (saved: Bool, text: String)?

    var body: some View {
        Form {
            Section {
                if let hint = aiKey.hints[.claude], !replacing {
                    LabeledContent("Clé enregistrée", value: hint)
                    Button("Remplacer la clé") {
                        replacing = true
                        message = nil
                    }
                    Button("Supprimer la clé", role: .destructive) { confirmingDelete = true }
                } else {
                    SecureField("Clé API Anthropic", text: $keyInput, prompt: Text("sk-ant-…"))
                        .accessibilityLabel("Clé API Anthropic")
                        .textContentType(.password)
                        .autocorrectionDisabled()
                        .onSubmit(save)
                        .onChange(of: keyInput) { if !keyInput.isEmpty { message = nil } }
                    HStack {
                        Button(aiKey.checking ? "Vérification…" : "Enregistrer la clé", action: save)
                            .disabled(aiKey.checking)
                        if aiKey.checking {
                            Spacer()
                            ProgressView().controlSize(.small)
                        }
                    }
                    if replacing {
                        Button("Annuler") {
                            replacing = false
                            keyInput = ""
                            message = nil
                        }
                    }
                }
                if let message {
                    Label(message.text, systemImage: message.saved ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(message.saved ? AnyShapeStyle(.secondary) : AnyShapeStyle(Palette.error))
                }
            } header: {
                Text("Clé IA")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Elle sert à générer des cartes depuis une note, un texte ou une photo. Elle reste dans le "
                         + "trousseau de cet appareil, n'est jamais écrite dans le dossier de synchro et se saisit "
                         + "sur chaque appareil.")
                    Link("Créer une clé dans la console Anthropic",
                         destination: URL(string: "https://platform.claude.com/settings/keys")!)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Réglages")
        .confirmationDialog("Supprimer la clé de cet appareil ?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Supprimer la clé", role: .destructive) {
                aiKey.delete(.claude)
                message = nil
            }
        } message: {
            Text("La génération de cartes sera indisponible jusqu'à ce que tu en saisisses une autre.")
        }
    }

    private func save() {
        guard !aiKey.checking else { return }
        let input = keyInput
        Task {
            switch await aiKey.save(input, for: .claude) {
            case .failed(let problem): message = (false, problem)
            case .saved(let verified):
                message = (true, verified ? "Clé vérifiée et enregistrée."
                           : "Clé enregistrée, mais pas vérifiée : Anthropic n'a pas répondu.")
                keyInput = ""
                replacing = false
            }
        }
    }
}
#endif
