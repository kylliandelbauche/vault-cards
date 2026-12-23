import Observation
import SwiftUI

/// Confirmation brève après une action réussie, avec « Annuler » quand l'action se défait. Une erreur ne passe jamais
/// par ici : elle reste à côté de ce qu'il faut corriger.
@MainActor @Observable
final class Notices {
    struct Notice: Identifiable {
        let id = UUID()
        let text: String
        let undo: (() -> Void)?
    }

    private(set) var current: Notice?

    func show(_ text: String, undo: (() -> Void)? = nil) {
        current = Notice(text: text, undo: undo)
        AccessibilityNotification.Announcement(text).post()
    }

    func dismiss() { current = nil }
}

/// Affiche la confirmation en haut de l'écran, au-dessus du contenu.
struct NoticeOverlay: ViewModifier {
    @Environment(Notices.self) private var notices
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if let notice = notices.current {
                    HStack(spacing: Space.m) {
                        Label(notice.text, systemImage: "checkmark.circle.fill").font(.callout.bold())
                        if let undo = notice.undo {
                            Button("Annuler") {
                                undo()
                                notices.dismiss()
                            }
                            .buttonStyle(.borderless)
                            .font(.callout.bold())
                            .accessibilityLabel("Annuler : \(notice.text)")
                        }
                    }
                    .padding(.horizontal, Space.l)
                    .frame(minHeight: 44)
                    .background(.regularMaterial, in: Capsule())
                    .overlay { Capsule().strokeBorder(.primary.opacity(0.14)) }
                    .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
                    .padding(Space.s)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                    .id(notice.id)
                }
            }
            .animation(.snappy, value: notices.current?.id)
            .task(id: notices.current?.id) {
                guard let notice = notices.current else { return }
                // Une action à annuler reste plus longtemps, et davantage encore avec VoiceOver.
                let seconds = voiceOver ? 20.0 : notice.undo == nil ? 3 : 7
                try? await Task.sleep(for: .seconds(seconds))
                if !Task.isCancelled { notices.dismiss() }
            }
    }
}
