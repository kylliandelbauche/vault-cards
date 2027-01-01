import Observation
import SwiftUI

/// Confirmation brève après une action réussie, avec au plus une suite : « Annuler », « Créer une autre ». Une erreur ne
/// passe jamais par ici : elle reste à côté de ce qu'il faut corriger.
@MainActor @Observable
final class Notices {
    struct Notice: Identifiable {
        let id = UUID()
        let text: String
        let action: (title: String, run: () -> Void)?
    }

    private(set) var current: Notice?
    @ObservationIgnored private var timer: Task<Void, Never>?

    func show(_ text: String, undo: (() -> Void)? = nil) {
        show(text, action: undo.map { ("Annuler", $0) })
    }

    func show(_ text: String, action: (title: String, run: () -> Void)?) {
        current = Notice(text: text, action: action)
        AccessibilityNotification.Announcement(text).post()
        timer?.cancel()
        timer = Task {
            // Une action possible reste plus longtemps, et davantage encore avec VoiceOver.
            #if os(iOS)
            let voiceOver = UIAccessibility.isVoiceOverRunning
            #else
            let voiceOver = NSWorkspace.shared.isVoiceOverEnabled
            #endif
            try? await Task.sleep(for: .seconds(voiceOver ? 20 : action == nil ? 3 : 7))
            if !Task.isCancelled { current = nil }
        }
    }

    func dismiss() {
        timer?.cancel()
        current = nil
    }
}

/// La confirmation en cours. Chaque écran la pose là où elle ne cache aucun bouton.
struct NoticeBubble: View {
    @Environment(Notices.self) private var notices
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ZStack {
            if let notice = notices.current {
                // Très grand texte : l'action passe sous le message.
                let large = typeSize.isAccessibilitySize
                let line = large ? AnyLayout(VStackLayout(spacing: Space.xs)) : AnyLayout(HStackLayout(spacing: Space.m))
                line {
                    Label(notice.text, systemImage: "checkmark").font(.subheadline.weight(.semibold))
                    if let action = notice.action {
                        Button {
                            notices.dismiss()
                            action.run()
                        } label: {
                            Text(action.title).font(.subheadline.weight(.semibold))
                                .padding(.horizontal, Space.l).frame(minHeight: 44)
                                .background(.primary.opacity(0.1), in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(action.title) : \(notice.text)")
                    }
                }
                .padding(.leading, 20).padding(.trailing, notice.action == nil || large ? 20 : 4).padding(.vertical, large ? Space.s : 0)
                .frame(minHeight: 52)
                .background(Palette.card, in: RoundedRectangle(cornerRadius: 26))
                .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
                .padding(Space.s)
                #if os(iOS)
                .modifier(Flick { notices.dismiss() })
                // De derrière le bouton du bas.
                .transition(reduceMotion ? .opacity : .offset(y: 130).combined(with: .opacity))
                #else
                .transition(reduceMotion ? .opacity : .scale(scale: 0.9).combined(with: .opacity))
                #endif
                .id(notice.id)
            }
        }
        #if os(iOS)
        .animation(reduceMotion ? .default : .rising, value: notices.current?.id)
        #else
        .animation(.snappy, value: notices.current?.id)
        #endif
    }
}

#if os(iOS)
extension Animation {
    /// Message qui monte de derrière le bouton.
    static let rising = Animation.spring(duration: 0.65, bounce: 0.55)
}

/// Message qu'on lance de côté : il suit le doigt, puis part avec son élan ou revient.
struct Flick: ViewModifier {
    let gone: () -> Void
    @State private var drag: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .offset(x: drag)
            .rotationEffect(reduceMotion ? .zero : .degrees(Double(drag / 16)))
            .opacity(reduceMotion ? 1 : 1 - min(0.6, abs(drag) / 500))
            .gesture(DragGesture(minimumDistance: 10)
                .onChanged { drag = $0.translation.width }
                .onEnded { value in
                    let speed = value.velocity.width, reached = drag + speed * 0.15
                    let target: CGFloat = abs(reached) > 120 ? (reached < 0 ? -700 : 700) : 0
                    let left = target - drag
                    let spring = Animation.interpolatingSpring(duration: 0.6, bounce: target == 0 ? 0.5 : 0,
                                                               initialVelocity: abs(left) < 1 ? 0 : min(20, max(-20, speed / left)))
                    withAnimation(reduceMotion ? nil : spring) { drag = target }
                    guard target != 0 else { return }
                    Task {
                        // Hors de l'écran, sans attendre la fin du ressort.
                        if !reduceMotion { try? await Task.sleep(for: .seconds(0.35)) }
                        gone()
                    }
                })
    }
}
#endif
