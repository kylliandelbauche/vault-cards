import SwiftUI

/// Règles visuelles communes. Apple ne publie pas d'échelle d'espacement : celle-ci est celle de l'app.
enum Space {
    /// Entre un titre de champ, son contenu et son aide.
    static let xs: CGFloat = 4
    /// Entre deux éléments d'un même groupe.
    static let s: CGFloat = 8
    /// Marge intérieure d'un champ, écart entre deux blocs voisins.
    static let m: CGFloat = 12
    /// Marge intérieure d'un bloc, marge de l'écran sur iPhone.
    static let l: CGFloat = 16
    /// Entre deux champs ou deux sections, marge de l'écran sur Mac.
    static let xl: CGFloat = 24
    /// Autour d'un contenu isolé.
    static let xxl: CGFloat = 32
}

enum Radius {
    /// Bloc posé sur la page.
    static let card: CGFloat = 20
    /// Champ, bandeau ou vignette. Dans un bloc, `inner(margin:)` garde les coins concentriques.
    static let field: CGFloat = 10

    /// Coins concentriques : rayon intérieur = rayon extérieur − marge.
    static func inner(margin: CGFloat) -> CGFloat { max(4, card - margin) }
}

/// Couleurs de fond : blocs clairs sur page plus sombre, dans les deux apparences. Le verre reste réservé aux commandes
/// (barres, bouton principal), comme le demandent les HIG.
enum Palette {
    #if os(iOS)
    static let page = Color(uiColor: .systemGroupedBackground)
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
    #else
    static let page = Color(nsColor: .windowBackgroundColor).mix(with: .black, by: 0.04)
    static let card = Color(nsColor: .windowBackgroundColor).mix(with: .white, by: 0.06)
    #endif
    /// Rouge assombri en clair, éclairci en sombre : un petit texte d'erreur reste lisible.
    static let error = Color.red.mix(with: .primary, by: 0.25)
}

/// Bordure fine d'un bloc ou d'un champ, plus marquée si « Augmenter le contraste » est actif.
private struct Outline: ViewModifier {
    let radius: CGFloat
    var color: Color?
    var width: CGFloat = 1
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content.overlay {
            RoundedRectangle(cornerRadius: radius)
                .strokeBorder(color ?? .primary.opacity(contrast == .increased ? 0.5 : 0.14), lineWidth: width)
                .allowsHitTesting(false)
        }
    }
}

extension View {
    /// Bloc : marge, fond, bordure.
    func cardSurface(padding: CGFloat = Space.l, radius: CGFloat = Radius.card) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: radius))
            .modifier(Outline(radius: radius))
    }

    /// Cadre d'un champ de saisie : bordure neutre, bleue quand il est actif, rouge en cas d'erreur.
    func fieldBox(focused: Bool = false, invalid: Bool = false) -> some View {
        self.textFieldStyle(.plain)
            .padding(Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.field))
            .modifier(Outline(radius: Radius.field, color: invalid ? Palette.error : focused ? .accentColor : nil,
                              width: focused || invalid ? 2 : 1))
    }
}

/// Page défilante : une colonne lisible, centrée dans une grande fenêtre.
struct PageColumn<Content: View>: View {
    var width: CGFloat = 720
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) { content() }
                #if os(macOS)
                .padding(Space.xl)
                #else
                .padding(Space.l)
                #endif
                .frame(maxWidth: width)
                .frame(maxWidth: .infinity)
        }
        .background(Palette.page)
    }
}

/// Champ de formulaire : titre toujours visible, contenu, puis l'erreur ou l'aide juste dessous.
struct FormField<Content: View>: View {
    let title: String
    var hint: String?
    var error: String?
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            content()
            if let error {
                Label(error, systemImage: "exclamationmark.circle.fill")
                    .font(.callout)
                    .foregroundStyle(Palette.error)
            } else if let hint {
                Text(hint).font(.callout).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Bandeau placé près de l'action concernée. Il reste affiché tant que l'information est utile.
struct Banner: View {
    enum Kind { case info, success, warning, error }

    let kind: Kind
    let text: String

    var body: some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: icon).foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.m)
        .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: Radius.field))
        .modifier(Outline(radius: Radius.field, color: color.opacity(0.35)))
        .accessibilityElement(children: .combine)
        .onAppear { announce(text) }
        .onChange(of: text) { announce(text) }
    }

    private var icon: String {
        switch kind {
        case .info: "info.circle.fill"
        case .success: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .error: "exclamationmark.circle.fill"
        }
    }

    private var color: Color {
        switch kind {
        case .info: .accentColor
        case .success: .green
        case .warning: .orange
        case .error: Palette.error
        }
    }
}

/// Lu par VoiceOver, puisque le message apparaît loin du curseur.
private func announce(_ text: String) {
    AccessibilityNotification.Announcement(text).post()
}

/// Bouton en forme de bloc : bordure, survol sur Mac, retour visuel à l'appui.
struct CardButtonStyle: ButtonStyle {
    var padding: CGFloat = Space.l
    var radius: CGFloat = Radius.card

    func makeBody(configuration: Configuration) -> some View {
        Surface(configuration: configuration, padding: padding, radius: radius)
    }

    private struct Surface: View {
        let configuration: Configuration
        let padding: CGFloat
        let radius: CGFloat
        @State private var hovering = false

        var body: some View {
            configuration.label
                .cardSurface(padding: padding, radius: radius)
                .overlay {
                    RoundedRectangle(cornerRadius: radius)
                        .fill(.primary.opacity(configuration.isPressed ? 0.1 : hovering ? 0.05 : 0))
                        .allowsHitTesting(false)
                }
                .contentShape(RoundedRectangle(cornerRadius: radius))
                .onHover { hovering = $0 }
        }
    }
}

/// Style du bouton principal : une seule couleur forte par écran.
struct PrimaryStyle: ViewModifier {
    var prominent = true

    func body(content: Content) -> some View {
        // Le verre n'existe qu'avec le SDK 26 (Swift 6.2). Xcode 16 garde les styles classiques.
        #if compiler(>=6.2)
        if #available(iOS 26, macOS 26, *) {
            if prominent { content.buttonStyle(.glassProminent) } else { content.buttonStyle(.glass) }
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    @ViewBuilder private func fallback(_ content: Content) -> some View {
        if prominent { content.buttonStyle(.borderedProminent) } else { content.buttonStyle(.bordered) }
    }
}

/// Liste de tags en lecture seule.
struct TagRow: View {
    let tags: [String]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.s) {
                ForEach(tags, id: \.self) { name in
                    Text(name).font(.callout)
                        .padding(.horizontal, Space.m).padding(.vertical, Space.xs)
                        .background(.quaternary, in: Capsule())
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tags : \(tags.joined(separator: ", "))")
    }
}
