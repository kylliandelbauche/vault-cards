#if os(iOS)
import Combine
import SwiftUI
import VaultCardsCore

/// Couleurs de la direction « Strates » : le tag principal donne sa couleur au fond, et ses teintes aux couches.
struct Strata: Equatable {
    private let tint: TagTint
    private let isNeutral: Bool

    init(_ tint: TagTint) { (self.tint, isNeutral) = (tint, false) }

    private init() { (tint, isNeutral) = (TagTint(.gray), true) }

    /// Sans tag : fond gris clair, celui de l'onglet « Cartes ».
    static let neutral = Strata()

    private static let white = RGB(0xFFFFFF), night = PageTone.night, sheet = RGB(0x222328)

    private static func dynamic(_ light: RGB, _ dark: RGB) -> Color {
        Color(uiColor: UIColor { UIColor($0.userInterfaceStyle == .dark ? dark : light) })
    }

    /// Fond d'écran. En sombre, la même couleur très assombrie.
    var page: Color { Self.dynamic(tone.light, tone.dark) }
    var tone: PageTone { isNeutral ? PageTone(neutral: RGB(0xECEEF2)) : PageTone(tag: tint.base) }

    /// Bande d'un tag dans « Cartes ».
    var band: Color { Self.dynamic(tint.base, Self.night.mix(tint.base, 0.42)) }

    /// Pastille d'icône et tag principal : le blanc s'y lit dans les deux apparences.
    var badge: Color { Color(uiColor: UIColor(tint.deep)) }

    /// Contour du champ actif et curseur.
    var accent: Color { Self.dynamic(tint.deep, tint.base) }

    /// Teinte de la couche `index` sous la première : réponse, tiroirs, étapes.
    func layer(_ index: Int) -> Color {
        let i = min(index, 2)
        return Self.dynamic(Self.white.mix(tint.base, [0.2, 0.41, 0.66][i]), Self.sheet.mix(tint.base, [0.24, 0.33, 0.42][i]))
    }

    /// Couche posée au-dessus : question, champ, ligne de carte.
    static let top = dynamic(white, sheet)
    /// Page de l'onglet « Cartes ».
    static let shelf = dynamic(RGB(0xECEEF2), night)
    /// Bouton d'action et choix actif, avec `onInk` dessus.
    static let ink = dynamic(RGB(0x0D0D0F), white)
    static let onInk = dynamic(white, RGB(0x0D0D0F))
    /// Bouton posé dans une bulle ou un champ.
    static let inner = dynamic(RGB(0xE9EAEE), RGB(0x3A3C44))
    static let muted = dynamic(RGB(0x55555C), RGB(0xA9ABB4))
    static let error = dynamic(RGB(0xB3122E), RGB(0xFF8A8A))
    static let shadow = dynamic(RGB(0x0F1432), RGB(0x000000)).opacity(0.2)

    static let radius: CGFloat = 32
    /// Coins du haut d'une couche glissée sous une autre : cachés, même sous un tiroir fermé, plus bas que deux rayons.
    static let tucked: CGFloat = 11
    /// Une couche glisse sous la précédente, jusqu'au-dessus de ses coins ronds.
    static let overlap: CGFloat = AnswerSlide.tuck
    static let gutter: CGFloat = 16
    static let maxWidth: CGFloat = 560
}

extension UIColor {
    convenience init(_ color: RGB) { self.init(red: color.r, green: color.g, blue: color.b, alpha: 1) }
}

extension RGB {
    init(_ color: UIColor) {
        var (r, g, b, a) = (CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0))
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        self.init(r: r, g: g, b: b)
    }
}

/// Pile de couches : la première entière, les suivantes glissées dessous.
struct StrataStack<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: -Strata.overlap, content: content)
    }
}

extension View {
    /// Couche d'une pile. `depth` 0 : au-dessus, coins ronds partout. Arcs simples : un coin continu courberait au-delà
    /// de `overlap`, et la couche du dessous dépasserait.
    func stratum(_ depth: Int, fill: Color) -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: depth == 0 ? Strata.radius : Strata.tucked,
                                           bottomLeadingRadius: Strata.radius, bottomTrailingRadius: Strata.radius,
                                           topTrailingRadius: depth == 0 ? Strata.radius : Strata.tucked, style: .circular)
        return self
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, depth == 0 ? 0 : Strata.overlap)
            .background {
                shape.fill(fill).shadow(color: Strata.shadow, radius: 7, y: 8)
            }
            .contentShape(shape)
            .zIndex(-Double(depth))
    }

    /// Fond posé d'un champ, d'une bulle ou d'un groupe de lignes.
    func raised<S: Shape>(_ shape: S, fill: Color = Strata.top) -> some View {
        background { shape.fill(fill).shadow(color: Strata.shadow, radius: 5, y: 4) }.contentShape(shape)
    }

    /// Commande flottante : verre teinté, ou couche opaque avant iOS 26.
    @ViewBuilder func floating<S: Shape>(_ shape: S, active: Bool = false) -> some View {
        let fill = active ? Strata.ink : Strata.top
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            self.contentShape(shape).glassEffect(.regular.tint(fill.opacity(active ? 1 : 0.6)).interactive(), in: shape)
        } else {
            raised(shape, fill: fill)
        }
        #else
        raised(shape, fill: fill)
        #endif
    }

    /// Colonne lisible sur grand écran.
    func column() -> some View {
        frame(maxWidth: Strata.maxWidth).frame(maxWidth: .infinity)
    }

    /// Un défilement s'efface du côté où il reste du contenu, au lieu d'être coupé net.
    func faded(_ axis: Axis = .vertical, start: CGFloat = 36) -> some View { modifier(ScrollFade(axis: axis, start: start)) }
}

private struct ScrollFade: ViewModifier {
    let axis: Axis
    /// Longueur du fondu du haut.
    let start: CGFloat
    @State private var hidden = Hidden()

    private struct Hidden: Equatable {
        var before = false, after = false
    }

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Hidden.self) { g in
                let (offset, size, room) = axis == .vertical
                    ? (g.contentOffset.y + g.contentInsets.top, g.contentSize.height,
                       g.containerSize.height - g.contentInsets.top - g.contentInsets.bottom)
                    : (g.contentOffset.x + g.contentInsets.leading, g.contentSize.width,
                       g.containerSize.width - g.contentInsets.leading - g.contentInsets.trailing)
                return Hidden(before: offset > 2, after: size - offset - room > 2)
            } action: { _, now in hidden = now }
            .mask { FadeMask(axis: axis, before: hidden.before, after: hidden.after, start: start) }
    }
}

struct FadeMask: View {
    var axis = Axis.vertical
    let before: Bool
    let after: Bool
    var start: CGFloat = 36

    var body: some View {
        let layout = axis == .vertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        let (from, to): (UnitPoint, UnitPoint) = axis == .vertical ? (.top, .bottom) : (.leading, .trailing)
        layout {
            edge([before ? .clear : .black, .black], from, to, start)
            Color.black
            edge([.black, after ? .clear : .black], from, to, 36)
        }
        // Les ombres dépassent sur les côtés du défilement.
        .padding(axis == .vertical ? .horizontal : .vertical, -40)
    }

    private func edge(_ colors: [Color], _ from: UnitPoint, _ to: UnitPoint, _ length: CGFloat) -> some View {
        LinearGradient(colors: colors, startPoint: from, endPoint: to)
            .frame(maxWidth: axis == .horizontal ? 32 : nil, maxHeight: axis == .vertical ? length : nil)
    }
}

/// Bouton rond de l'en-tête.
struct RoundButton: View {
    let label: String
    let icon: String
    let action: () -> Void

    init(_ label: String, _ icon: String, action: @escaping () -> Void) {
        (self.label, self.icon, self.action) = (label, icon, action)
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 18, weight: .semibold)).frame(width: 44, height: 44)
                .floating(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Bouton principal, un seul par écran. Jamais grisé : s'il manque quelque chose, l'écran le dit au toucher (`ErrorBubble`).
struct InkButton: View {
    let title: String
    var icon: String?
    var busy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) { InkLabel(title: title, icon: icon, busy: busy) }.buttonStyle(PressStyle())
    }
}

/// Aspect du bouton principal, aussi pour un lien vers une autre page.
struct InkLabel: View {
    let title: String
    var icon: String?
    var busy = false

    var body: some View {
        HStack(spacing: Space.s) {
            if busy { ProgressView().tint(Strata.onInk) } else if let icon { Image(systemName: icon).font(.headline).accessibilityHidden(true) }
            Text(title).font(.headline).multilineTextAlignment(.center)
        }
        // Un nouveau texte remplace l'ancien d'un coup : en fondu, les deux se superposent.
        .animation(nil, value: title)
        .foregroundStyle(Strata.onInk)
        .padding(.horizontal, Space.l)
        .frame(maxWidth: .infinity, minHeight: 54)
        .background(Strata.ink, in: Capsule())
        .contentShape(Capsule())
    }
}

/// Bouton secondaire, sous le bouton principal.
struct GlassButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(.headline).frame(maxWidth: .infinity, minHeight: 54).floating(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Retour visuel à l'appui, sans changer les couleurs.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.75 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}

/// Choix unique, une part égale par option.
struct SegmentPicker<Value: Hashable>: View {
    let title: String
    let options: [(Value, String)]
    @Binding var selection: Value
    @Namespace private var space

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { value, name in
                let on = value == selection
                Button { withAnimation(.snappy(duration: 0.25)) { selection = value } } label: {
                    Text(name).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background {
                            if on { Capsule().fill(Strata.top).matchedGeometryEffect(id: "choice", in: space) }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Color.primary.opacity(0.12), in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

/// Titre d'un champ ou d'un bloc.
struct StrataLabel: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.subheadline.weight(.semibold)).padding(.leading, 6).accessibilityAddTraits(.isHeader)
    }
}

/// Champ de recherche posé sur la page.
struct SearchField: View {
    let prompt: String
    @Binding var query: String
    var focus: FocusState<Bool>.Binding?

    var body: some View {
        HStack(spacing: Space.s) {
            Image(systemName: "magnifyingglass").font(.body.weight(.medium)).accessibilityHidden(true)
            field.submitLabel(.search).autocorrectionDisabled()
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark").font(.footnote.weight(.bold)).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Effacer la recherche")
            }
        }
        .padding(.leading, Space.l).padding(.trailing, query.isEmpty ? Space.l : 0)
        .frame(minHeight: 48)
        .raised(Capsule())
    }

    @ViewBuilder private var field: some View {
        let text = TextField(prompt, text: $query, prompt: Text(prompt).foregroundStyle(Strata.muted))
        if let focus { text.focused(focus) } else { text }
    }
}

/// Message d'erreur flottant, 12 points au-dessus du bouton et de ce qui y est collé : rien ne se décale ni ne se cache.
struct ErrorBubble: ViewModifier {
    let text: String?
    /// La bulle se touche pour en savoir plus.
    var open: (() -> Void)?

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if let text {
                bubble(text)
                    // Un long message passe à la ligne au lieu de sortir de l'écran.
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(height: 0, alignment: .bottom)
                    .offset(y: -12)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                    .onAppear { AccessibilityNotification.Announcement(text).post() }
            }
        }
        .animation(.snappy, value: text)
    }

    @ViewBuilder private func bubble(_ text: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: 26)
        let label = HStack(spacing: Space.m) {
            Label(text, systemImage: "exclamationmark.circle").multilineTextAlignment(.leading)
            if open != nil { Chevron() }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Strata.error)
        .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: 44)
        .raised(shape)
        // Au-delà, la bulle cacherait la page.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        if let open { Button(action: open) { label }.buttonStyle(PressStyle()) } else { label }
    }
}

@MainActor func closeKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

/// Feuille : titre centré, fermeture à gauche, bouton principal fixé en bas. Quand le clavier est ouvert, ✓ le ferme sans
/// rien enregistrer ; glisser vers le bas ou toucher à côté aussi.
struct StrataSheet<Pinned: View, Content: View, Footer: View>: View {
    let title: String
    var page = Strata.shelf
    /// Le contenu tient dans l'écran et place lui-même ses défilements.
    var fixed = false
    /// Formulaire : pendant la saisie, la ligne écrite reste au-dessus du bouton.
    var isForm = false
    let close: () -> Void
    /// Corbeille en haut à droite, remplacée par ✓ quand le clavier est ouvert.
    var delete: (() -> Void)?
    @ViewBuilder var pinned: () -> Pinned
    @ViewBuilder let content: () -> Content
    @ViewBuilder let footer: () -> Footer
    @State private var typing = false
    @State private var position = ScrollPosition(edge: .top)

    private static var began: some Publisher<Notification, Never> {
        NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)
            .merge(with: NotificationCenter.default.publisher(for: UITextView.textDidBeginEditingNotification))
    }

    private static var ended: some Publisher<Notification, Never> {
        NotificationCenter.default.publisher(for: UITextField.textDidEndEditingNotification)
            .merge(with: NotificationCenter.default.publisher(for: UITextView.textDidEndEditingNotification))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: Space.m) {
                if Pinned.self != EmptyView.self {
                    VStack(alignment: .leading, spacing: Space.m, content: pinned)
                        .padding(.horizontal, Strata.gutter).column()
                }
                if fixed {
                    VStack(alignment: .leading, spacing: Space.m, content: content)
                        .padding(.horizontal, Strata.gutter).column()
                        .frame(maxHeight: .infinity, alignment: .top)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: Space.m, content: content)
                            .padding(.horizontal, Strata.gutter).padding(.bottom, Space.m)
                            .column()
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .scrollPosition($position)
                    .onScrollGeometryChange(for: [CGFloat].self) { [$0.contentSize.height, $0.visibleRect.height] } action: { _, _ in
                        if isForm && typing { position.scrollTo(edge: .bottom) }
                    }
                    .faded()
                }
                VStack(spacing: Space.m, content: footer)
                    .padding(.horizontal, Strata.gutter).padding(.bottom, Space.s)
                    .column()
            }
            .padding(.top, typing ? 6 : Space.l)
            .contentShape(Rectangle())
            .onTapGesture(perform: closeKeyboard)
            .background(page.ignoresSafeArea())
            .animation(.smooth, value: page)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer", systemImage: "xmark", action: close).labelStyle(.iconOnly)
                }
                if typing {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Fermer le clavier", systemImage: "checkmark", action: closeKeyboard).labelStyle(.iconOnly)
                    }
                } else if let delete {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Supprimer la carte", systemImage: "trash", action: delete).labelStyle(.iconOnly)
                    }
                }
            }
        }
        .tint(.primary)
        // Suit la saisie et non le clavier à l'écran : ✓ existe aussi avec un clavier externe.
        .onReceive(Self.began) { _ in typing = true }
        .onReceive(Self.ended) { _ in typing = false }
    }
}

extension StrataSheet where Pinned == EmptyView {
    init(title: String, page: Color = Strata.shelf, fixed: Bool = false, isForm: Bool = false, close: @escaping () -> Void,
         delete: (() -> Void)? = nil, @ViewBuilder content: @escaping () -> Content, @ViewBuilder footer: @escaping () -> Footer) {
        self.init(title: title, page: page, fixed: fixed, isForm: isForm, close: close, delete: delete, pinned: { EmptyView() }, content: content, footer: footer)
    }
}

/// Texte avec les mots cherchés surlignés.
func highlighted(_ text: String, _ query: String) -> AttributedString {
    var out = AttributedString(), last = text.startIndex
    for range in Found.ranges(of: query, in: text) {
        out += AttributedString(text[last..<range.lowerBound])
        var word = AttributedString(text[range])
        word.backgroundColor = .blue.opacity(0.25)
        out += word
        last = range.upperBound
    }
    return out + AttributedString(text[last...])
}

func cardCount(_ count: Int) -> String { "\(count) carte\(count > 1 ? "s" : "")" }
/// Fond qui change de couleur « par la roue ». SwiftUI mélange deux `Color` en ligne droite, avec un milieu grisâtre :
/// ici c'est un avancement qui s'anime, et la couleur est calculée à chaque image.
struct WheelPage: View {
    let strata: Strata
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var from: PageTone
    @State private var to: PageTone
    /// Avancement au départ du passage en cours, et à son arrivée. Il ne fait qu'augmenter.
    @State private var start = 0.0
    @State private var end = 1.0
    @State private var screen = Screen()

    init(strata: Strata) {
        self.strata = strata
        _from = State(initialValue: strata.tone)
        _to = State(initialValue: strata.tone)
    }

    var body: some View {
        Fill(from: from, to: to, start: start, end: end, at: end, screen: screen)
            .animation(reduceMotion ? nil : .smooth(duration: 0.4), value: end)
            .onChange(of: strata) { _, new in
                // Une carte arrive avant la fin : on repart de la couleur affichée.
                (from, start, to, end) = (screen.tone ?? to, screen.at, new.tone, end + 1)
            }
    }

    /// Ce qui est affiché en ce moment.
    private final class Screen {
        var tone: PageTone?
        var at = 1.0
    }

    private struct Fill: View, Animatable {
        let from, to: PageTone
        let start, end: Double
        var at: Double
        let screen: Screen
        var animatableData: Double {
            get { at }
            set { at = newValue }
        }

        var body: some View {
            let tone = from.toward(to, end > start ? (at - start) / (end - start) : 1)
            let _ = (screen.tone, screen.at) = (tone, at)
            Color(uiColor: UIColor { UIColor($0.userInterfaceStyle == .dark ? tone.dark : tone.light) })
        }
    }
}
#endif
