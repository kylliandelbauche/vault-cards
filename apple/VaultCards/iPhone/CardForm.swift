#if os(iOS)
import SwiftData
import SwiftUI
import VaultCardsCore

/// Question et réponse d'une carte. Le champ actif grandit ; l'autre se réduit à une ligne. Rien n'est grisé : ce qui manque
/// se dit au toucher du bouton.
struct CardFields: View {
    @Binding var front: String
    @Binding var back: String
    @Binding var focus: CardField?
    @Binding var error: CardField?
    let strata: Strata
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            field(.front, "Question", "Ta question", $front, style: .title3, weight: .semibold, lines: focus == nil ? 7 : 5)
            field(.back, "Réponse", "Ta réponse", $back, style: .body, weight: .regular, lines: focus == nil ? 9 : 6)
        }
        .onChange(of: front) { if error == .front { error = nil } }
        .onChange(of: back) { if error == .back { error = nil } }
    }

    private func field(_ id: CardField, _ title: String, _ prompt: String, _ text: Binding<String>, style: UIFont.TextStyle,
                       weight: UIFont.Weight, lines: Int) -> some View {
        let active = Binding(get: { focus == id }, set: { now in
            if now { focus = id } else if focus == id { focus = nil }
        })
        return VStack(alignment: .leading, spacing: 7) {
            StrataLabel(title).accessibilityHidden(true)
            GrowingText(label: title, prompt: prompt, text: text, active: active, style: style, weight: weight,
                        lines: typeSize.isAccessibilitySize ? 3 : lines, reduced: focus != nil && focus != id, tint: strata.accent)
                .padding(.horizontal, 20).padding(.vertical, 15)
                .raised(RoundedRectangle(cornerRadius: 28), fill: id == .front ? Strata.top : strata.layer(0))
                .modifier(FieldOutline(color: error == id ? Strata.error : focus == id ? strata.accent : nil))
                .onTapGesture { focus = id }
        }
    }
}

/// « Modifier la carte ».
struct EditCardSheet: View {
    let card: StoredCard

    @Environment(\.modelContext) private var context
    @Environment(SyncService.self) private var sync
    @Environment(Notices.self) private var notices
    @Environment(\.dismiss) private var dismiss
    @Environment(\.tagBook) private var book
    @State private var front: String
    @State private var back: String
    @State private var tags: [String]
    @State private var focus: CardField?
    @State private var error: CardField?
    @State private var failure: String?
    @State private var leaving = false

    init(card: StoredCard) {
        self.card = card
        _front = State(initialValue: card.front)
        _back = State(initialValue: card.back)
        _tags = State(initialValue: card.card.displayTags)
    }

    private var changed: Bool { front != card.front || back != card.back || tags != card.card.displayTags }

    var body: some View {
        let strata = book.strata(tags)
        StrataSheet(title: "Modifier la carte", page: strata.page, isForm: true, close: { if changed { leaving = true } else { dismiss() } },
                    delete: remove) {
            CardFields(front: $front, back: $back, focus: $focus, error: $error, strata: strata)
        } footer: {
            VStack(spacing: Space.m) {
                TagBlock(tags: $tags)
                InkButton(title: "Enregistrer", action: save)
            }
            .modifier(ErrorBubble(text: failure ?? error.map(CardForm.message)))
        }
        .interactiveDismissDisabled(changed)
        .modifier(AbandonAlert(isPresented: $leaving) { dismiss() })
    }

    /// Sans question : « Annuler » rend la carte.
    private func remove() {
        CardActions.delete(card, as: "Carte supprimée", context, sync, notices)
        dismiss()
    }

    private func save() {
        error = CardForm.missing(front: front, back: back).first
        if let error {
            focus = error
            return
        }
        guard changed else { return dismiss() }
        do {
            card.tags = try validateTags(tags)
            card.front = front.trimmingCharacters(in: .whitespacesAndNewlines)
            card.back = back.trimmingCharacters(in: .whitespacesAndNewlines)
            card.touch()
            try context.save()
            sync.soon(context)
            notices.show("Carte modifiée")
            dismiss()
        } catch {
            failure = error.localizedDescription
        }
    }
}

struct AbandonAlert: ViewModifier {
    var title = "Abandonner ce que tu as écrit ?"
    var message: String?
    var stay = "Continuer à écrire"
    @Binding var isPresented: Bool
    let leave: () -> Void

    func body(content: Content) -> some View {
        content.alert(title, isPresented: $isPresented) {
            Button("Abandonner", role: .destructive, action: leave)
            Button(stay, role: .cancel) {}
        } message: {
            if let message { Text(message) }
        }
    }
}

/// Prévient quand on tente de fermer, en la glissant, une feuille retenue par `interactiveDismissDisabled`. SwiftUI ne le
/// signale pas : on écoute UIKit, en laissant passer tout le reste vers SwiftUI.
struct DismissAttempt: UIViewControllerRepresentable {
    let action: () -> Void

    func makeUIViewController(context: Context) -> Listener { Listener() }

    func updateUIViewController(_ listener: Listener, context: Context) { listener.relay.action = action }

    final class Listener: UIViewController {
        let relay = Relay()

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            var top: UIViewController = self
            while let parent = top.parent { top = parent }
            guard let sheet = top.presentationController, sheet.delegate !== relay else { return }
            relay.next = sheet.delegate
            sheet.delegate = relay
        }
    }

    final class Relay: NSObject, UIAdaptivePresentationControllerDelegate {
        var action: () -> Void = {}
        weak var next: UIAdaptivePresentationControllerDelegate?

        func presentationControllerDidAttemptToDismiss(_ controller: UIPresentationController) {
            next?.presentationControllerDidAttemptToDismiss?(controller)
            action()
        }

        override func responds(to selector: Selector!) -> Bool { super.responds(to: selector) || next?.responds(to: selector) == true }

        override func forwardingTarget(for selector: Selector!) -> Any? { next }
    }
}
#endif
