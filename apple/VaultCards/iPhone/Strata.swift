#if os(iOS)
import SwiftUI
import VaultCardsCore

/// Couleurs de la direction « Strates » : chaque tag donne sa couleur au fond, et ses teintes aux couches.
struct Strata: Equatable {
    let color: TagColor

    private struct RGB {
        let r, g, b: Double

        init(_ hex: UInt32) {
            r = Double((hex >> 16) & 0xFF) / 255
            g = Double((hex >> 8) & 0xFF) / 255
            b = Double(hex & 0xFF) / 255
        }

        private init(r: Double, g: Double, b: Double) { (self.r, self.g, self.b) = (r, g, b) }

        func mix(_ o: RGB, _ t: Double) -> RGB {
            RGB(r: r + (o.r - r) * t, g: g + (o.g - g) * t, b: b + (o.b - b) * t)
        }

        var ui: UIColor { UIColor(red: r, green: g, blue: b, alpha: 1) }
    }

    private static let white = RGB(0xFFFFFF), night = RGB(0x101114), sheet = RGB(0x222328)

    private static func dynamic(_ light: RGB, _ dark: RGB) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark.ui : light.ui })
    }

    private var base: RGB {
        switch color {
        case .blue: RGB(0x7FA2FF)
        case .pink: RGB(0xFF9DB0)
        case .green: RGB(0x6FD6B4)
        case .orange: RGB(0xFFC27A)
        case .purple: RGB(0xC6A6FF)
        case .gray: RGB(0xD3D7DF)
        }
    }

    /// Fond d'écran. En sombre, la même couleur très assombrie.
    var page: Color { Self.dynamic(base, Self.night.mix(base, 0.24)) }

    /// Bande d'un tag dans « Cartes ».
    var band: Color { Self.dynamic(base, Self.night.mix(base, 0.42)) }

    /// Pastille d'icône foncée : l'icône blanche s'y lit dans les deux apparences.
    var badge: Color {
        let deep = switch color {
        case .blue: RGB(0x2F55D4)
        case .pink: RGB(0xC2274B)
        case .green: RGB(0x0F7A5A)
        case .orange: RGB(0xA85800)
        case .purple: RGB(0x7440CC)
        case .gray: RGB(0x565D6B)
        }
        return Color(uiColor: deep.ui)
    }

    /// Teinte de la couche `index` de la réponse. Au-delà de trois, les deux dernières alternent.
    func layer(_ index: Int) -> Color {
        let steps = [0.2, 0.41, 0.66]
        let i = index < 3 ? index : 1 + (index - 1) % 2
        return Self.dynamic(Self.white.mix(base, steps[i]), Self.sheet.mix(base, [0.12, 0.2, 0.28][i]))
    }

    /// Couche posée au-dessus : question, champ, ligne de carte.
    static let top = dynamic(white, sheet)
    /// Page de l'onglet « Cartes ».
    static let shelf = dynamic(RGB(0xECEEF2), night)
    /// Bouton d'action et choix actif, avec `onInk` dessus.
    static let ink = dynamic(RGB(0x0D0D0F), white)
    static let onInk = dynamic(white, RGB(0x0D0D0F))

    static let radius: CGFloat = 32
    /// Une couche glisse sous la précédente.
    static let overlap: CGFloat = 26
    static let gutter: CGFloat = 14
    static let maxWidth: CGFloat = 560
}

extension TagStyle {
    var strata: Strata { Strata(color: tagColor) }

    /// nil si aucune icône n'est choisie, ou si elle vient d'une version d'iOS plus récente.
    var symbol: String? { icon.flatMap { UIImage(systemName: $0) == nil ? nil : $0 } }

    var initial: String { String(name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased() }
}

/// Icône d'un tag, ou sa première lettre.
struct TagBadge: View {
    let style: TagStyle
    var size: CGFloat = 42
    /// Sur une bande colorée : pastille claire, icône foncée.
    var onBand = false
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    var body: some View {
        let side = size * min(scale, 1.4)
        Group {
            if let symbol = style.symbol {
                Image(systemName: symbol).font(.system(size: side * 0.42, weight: .medium))
            } else {
                Text(style.initial).font(.system(size: side * 0.44, weight: .bold))
            }
        }
        .foregroundStyle(onBand ? Color.primary : .white)
        .frame(width: side, height: side)
        .background(onBand ? AnyShapeStyle(Strata.top.opacity(0.75)) : AnyShapeStyle(style.strata.badge),
                    in: RoundedRectangle(cornerRadius: side * 0.36))
        .accessibilityHidden(true)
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
    /// Couche d'une pile. `depth` 0 : au-dessus, coins ronds partout.
    func stratum(_ depth: Int, fill: Color) -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: depth == 0 ? Strata.radius : 0,
                                           bottomLeadingRadius: Strata.radius, bottomTrailingRadius: Strata.radius,
                                           topTrailingRadius: depth == 0 ? Strata.radius : 0)
        return self
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, depth == 0 ? 0 : Strata.overlap)
            .background { shape.fill(fill).shadow(color: .black.opacity(0.22), radius: 7, y: 8) }
            .contentShape(shape)
            .zIndex(-Double(depth))
    }

    /// Commande flottante : verre teinté, ou couche opaque avant iOS 26.
    @ViewBuilder func floating<S: Shape>(_ shape: S, active: Bool = false) -> some View {
        let fill = active ? Strata.ink : Strata.top
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            self.contentShape(shape).glassEffect(.regular.tint(fill.opacity(active ? 1 : 0.8)).interactive(), in: shape)
        } else {
            self.contentShape(shape).background { shape.fill(fill).shadow(color: .black.opacity(0.14), radius: 6, y: 3) }
        }
        #else
        self.contentShape(shape).background { shape.fill(fill).shadow(color: .black.opacity(0.14), radius: 6, y: 3) }
        #endif
    }

    /// Colonne lisible sur grand écran.
    func column() -> some View {
        frame(maxWidth: Strata.maxWidth).frame(maxWidth: .infinity)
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

/// Bouton principal, un seul par écran.
struct InkButton: View {
    let title: String
    var busy = false
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.s) {
                if busy { ProgressView().tint(Strata.onInk) }
                Text(title).font(.headline).multilineTextAlignment(.center)
            }
            .foregroundStyle(enabled ? Strata.onInk : Color.primary.opacity(0.55))
            .padding(.horizontal, Space.l)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(enabled ? AnyShapeStyle(Strata.ink) : AnyShapeStyle(Strata.top.opacity(0.6)), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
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

/// Choix unique en pastilles.
struct PillPicker<Value: Hashable>: View {
    let title: String
    let options: [(Value, String)]
    @Binding var selection: Value

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.s) {
                ForEach(options, id: \.0) { value, name in
                    let on = value == selection
                    Button { selection = value } label: {
                        Text(name).font(.subheadline.weight(.semibold))
                            .foregroundStyle(on ? Strata.onInk : Color.primary)
                            .padding(.horizontal, Space.l)
                            .frame(minHeight: 44)
                            .background(on ? AnyShapeStyle(Strata.ink) : AnyShapeStyle(Strata.top.opacity(0.6)), in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(title)
        }
        .scrollClipDisabled()
    }
}

/// Tags d'une carte, retirables, et « + Ajouter ».
struct TagChips: View {
    let tags: [String]
    let remove: (String) -> Void
    let add: () -> Void
    @Environment(\.tagBook) private var book

    var body: some View {
        FlowLayout(spacing: Space.s) {
            ForEach(tags, id: \.self) { name in
                Button { remove(name) } label: {
                    HStack(spacing: Space.s) {
                        TagBadge(style: book.style(name), size: 26)
                        Text(name).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Image(systemName: "xmark").font(.caption.weight(.bold)).opacity(0.6)
                    }
                    .padding(.leading, 9).padding(.trailing, Space.m)
                    .frame(minHeight: 44)
                    .background(Strata.top, in: Capsule())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("Retirer \(name)")
            }
            if tags.count < Tags.maxPerCard {
                Button(action: add) {
                    Label("Ajouter", systemImage: "plus").font(.subheadline.weight(.semibold))
                        .padding(.horizontal, Space.l).frame(minHeight: 44)
                        .background(Strata.top, in: Capsule())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("Ajouter un tag")
            }
        }
    }
}

/// Rangées successives : un élément qui ne tient plus passe à la ligne.
struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let frames = place(subviews, width)
        return CGSize(width: proposal.width ?? frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, place(subviews, bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       proposal: ProposedViewSize(frame.size))
        }
    }

    private func place(_ subviews: Subviews, _ width: CGFloat) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        return subviews.map { view in
            var size = view.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            if x > 0 && x + size.width > width {
                (x, y, row) = (0, y + row + spacing, 0)
            }
            defer {
                x += size.width + spacing
                row = max(row, size.height)
            }
            return CGRect(origin: CGPoint(x: x, y: y), size: size)
        }
    }
}

/// Titre de champ sur fond coloré.
struct StrataLabel: View {
    let text: String

    var body: some View {
        Text(text).font(.subheadline.weight(.semibold)).padding(.leading, Space.s).accessibilityAddTraits(.isHeader)
    }
}

/// Feuille : titre centré, fermeture à gauche, fond coloré, bouton principal fixé en bas.
struct StrataSheet<Content: View, Footer: View>: View {
    let title: String
    var page = Strata.shelf
    let close: () -> Void
    @ViewBuilder let content: () -> Content
    @ViewBuilder let footer: () -> Footer

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l, content: content)
                    .padding(.horizontal, Strata.gutter).padding(.vertical, Space.m)
                    .column()
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: Space.s, content: footer)
                    .padding(.horizontal, Strata.gutter).padding(.vertical, Space.s)
                    .column()
                    // Le contenu qui défile s'efface sous le bouton.
                    .background {
                        LinearGradient(stops: [.init(color: page.opacity(0), location: 0), .init(color: page, location: 0.25)],
                                       startPoint: .top, endPoint: .bottom)
                            .padding(.top, -Space.l).ignoresSafeArea()
                    }
            }
            .background(page.ignoresSafeArea())
            .animation(.smooth, value: page)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer", systemImage: "xmark", action: close).labelStyle(.iconOnly)
                }
            }
        }
        .tint(.primary)
    }
}
#endif
