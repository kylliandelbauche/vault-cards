#if os(iOS)
import SwiftUI
import UIKit

/// Champ de plusieurs lignes qui grandit avec son texte jusqu'à `lines`, puis défile avec un fondu du côté où il reste du
/// texte. `TextField` ne donne pas la position de son défilement, d'où UITextView.
struct GrowingText: View {
    let label: String
    let prompt: String
    @Binding var text: String
    @Binding var active: Bool
    let style: UIFont.TextStyle
    var weight = UIFont.Weight.regular
    var lines = 1
    /// Prend toute la place donnée, à la place de `lines`.
    var fills = false
    /// L'autre champ est actif : une ligne, coupée par « … ».
    var reduced = false
    let tint: Color

    @State private var before = false
    @State private var after = false
    @Environment(\.dynamicTypeSize) private var typeSize

    private var font: UIFont {
        let base = UIFont.preferredFont(forTextStyle: style)
        return .systemFont(ofSize: base.pointSize, weight: weight)
    }

    var body: some View {
        TextArea(label: label, text: $text, active: $active, font: font, lines: reduced ? 1 : lines, fills: fills, yields: reduced, tint: UIColor(tint)) {
            if before != $0 { before = $0 }
            if after != $1 { after = $1 }
        }
        .mask { FadeMask(before: before, after: after) }
        // Presque invisible, mais toujours touchable : un toucher y ramène le clavier.
        .opacity(reduced && !text.isEmpty ? 0.02 : 1)
        .overlay(alignment: .topLeading) {
            if text.isEmpty {
                Text(prompt).font(Font(font)).foregroundStyle(Strata.muted).lineLimit(1).allowsHitTesting(false).accessibilityHidden(true)
            } else if reduced {
                Text(text.split(whereSeparator: \.isNewline).joined(separator: " ")).font(Font(font)).lineLimit(1)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .id(typeSize)
    }
}

private struct TextArea: UIViewRepresentable {
    let label: String
    @Binding var text: String
    @Binding var active: Bool
    let font: UIFont
    let lines: Int
    let fills: Bool
    /// Un autre champ prend le clavier : le lui laisser, sans le fermer puis le rouvrir.
    let yields: Bool
    let tint: UIColor
    let fade: (Bool, Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> Area {
        let view = Area()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.showsVerticalScrollIndicator = false
        view.keyboardDismissMode = .interactive
        view.font = font
        view.accessibilityLabel = label
        view.text = text
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateUIView(_ view: Area, context: Context) {
        context.coordinator.parent = self
        // Un accent en cours de saisie n'est pas interrompu.
        if view.text != text, view.markedTextRange == nil { view.text = text }
        view.tintColor = tint
        view.wantsFocus = active
        if active != view.isFirstResponder, active || !yields {
            Task { @MainActor in
                if view.wantsFocus { view.becomeFirstResponder() } else if view.isFirstResponder { view.resignFirstResponder() }
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: Area, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        if fills, let height = proposal.height, height.isFinite { return CGSize(width: width, height: height) }
        let full = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        return CGSize(width: width, height: min(full, (font.lineHeight * CGFloat(lines)).rounded(.up)))
    }

    final class Area: UITextView {
        var wantsFocus = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil && wantsFocus { becomeFirstResponder() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            delegate?.scrollViewDidScroll?(self)
        }
    }

    @MainActor final class Coordinator: NSObject, UITextViewDelegate {
        var parent: TextArea

        init(_ parent: TextArea) { self.parent = parent }

        func textViewDidChange(_ view: UITextView) { parent.text = view.text }
        func textViewDidBeginEditing(_ view: UITextView) { parent.active = true }
        func textViewDidEndEditing(_ view: UITextView) { parent.active = false }

        func scrollViewDidScroll(_ view: UIScrollView) {
            let before = view.contentOffset.y > 3
            let after = view.contentSize.height - view.contentOffset.y - view.bounds.height > 3
            let fade = parent.fade
            Task { @MainActor in fade(before, after) }
        }
    }
}
#endif
