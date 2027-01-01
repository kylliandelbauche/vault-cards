#if os(iOS)
import SwiftUI
import VaultCardsCore

/// Taille du dessin, qui suit la taille de texte choisie par l'utilisateur.
private struct SizedText: ViewModifier {
    @ScaledMetric private var size: CGFloat
    let weight: Font.Weight

    init(_ size: CGFloat, _ weight: Font.Weight) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: .subheadline)
        self.weight = weight
    }

    func body(content: Content) -> some View { content.font(.system(size: size, weight: weight)) }
}

extension View {
    func sized(_ size: CGFloat, _ weight: Font.Weight = .regular) -> some View { modifier(SizedText(size, weight)) }
}

/// Nom, détail et icône d'une IA, les mêmes partout.
struct AILook {
    enum Tone {
        case apple, online, none, old

        var color: Color {
            switch self {
            case .apple: Color(red: 0x0F / 255, green: 0x7A / 255, blue: 0x5A / 255)
            case .online: Color(red: 0x2F / 255, green: 0x55 / 255, blue: 0xD4 / 255)
            case .none: Color(red: 0x4B / 255, green: 0x52 / 255, blue: 0x62 / 255)
            case .old: Color(red: 0x6B / 255, green: 0x72 / 255, blue: 0x80 / 255)
            }
        }
    }

    let name: String
    let detail: String
    let icon: String
    let tone: Tone

    static let add = AILook(name: "Ajouter une IA en ligne", detail: "GPT, Claude, Mistral… avec ta clé.", icon: "plus", tone: .online)
    static let missing = AILook(name: "Aucune IA choisie", detail: "Touche pour choisir.", icon: "cpu", tone: .none)
    static let tooLong = AILook(name: "Texte trop long", detail: "Pour l'IA d'Apple.", icon: "exclamationmark.circle", tone: .none)

    static func apple(_ status: AppleAI.Status) -> AILook {
        let detail = switch status {
        case .ready: "Gratuit. Rien n'est envoyé."
        case .disabled: "Désactivée."
        case .loading: "En téléchargement."
        case .unavailable: "Pas disponible pour l'instant."
        case .incompatible: "Pas compatible avec cet iPhone."
        }
        return AILook(name: "IA d'Apple", detail: detail, icon: "iphone", tone: status == .ready ? .apple : status == .incompatible ? .old : .none)
    }

    static func online(_ service: AIService) -> AILook {
        AILook(name: "\(service.name), en ligne", detail: "\(service.provider). Ta clé paie.", icon: "cloud", tone: .online)
    }
}

/// Ligne d'une IA : icône, nom, détail, puis une case ou une flèche.
struct AIRow<Accessory: View>: View {
    let look: AILook
    var height: CGFloat = 70
    @ViewBuilder let accessory: () -> Accessory

    var body: some View {
        HStack(spacing: Space.m) {
            Image(systemName: look.icon).font(.system(size: 22, weight: .medium)).foregroundStyle(.white)
                .frame(width: 42, height: 42).background(look.tone.color, in: RoundedRectangle(cornerRadius: 15))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(look.name).sized(16, .semibold).lineLimit(2)
                Text(look.detail).sized(14).foregroundStyle(Strata.muted).lineLimit(2)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: Space.s)
            accessory()
        }
        .padding(.leading, 13).padding(.trailing, Space.l).padding(.vertical, Space.s)
        .frame(minHeight: height)
        .raised(RoundedRectangle(cornerRadius: 27))
        .accessibilityElement(children: .combine)
    }
}

struct Chevron: View {
    var icon = "chevron.right"

    var body: some View { Image(systemName: icon).font(.system(size: 13, weight: .semibold)).accessibilityHidden(true) }
}

struct CheckCircle: View {
    let on: Bool

    var body: some View {
        Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 26, weight: .light))
            .foregroundStyle(on ? AnyShapeStyle(Strata.ink) : AnyShapeStyle(.secondary)).accessibilityHidden(true)
    }
}

/// Un titre et une explication, sur une couche.
struct InfoBlock: View {
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).sized(16, .semibold)
            Text(text).sized(15).foregroundStyle(Strata.muted)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 18).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .raised(RoundedRectangle(cornerRadius: 27))
        .accessibilityElement(children: .combine)
    }
}

/// Étapes numérotées. Le gras est écrit en Markdown.
struct Steps: View {
    struct Step {
        let text: LocalizedStringKey
        var detail: String?
    }

    let steps: [Step]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(steps.indices, id: \.self) { index in
                HStack(alignment: .top, spacing: Space.m) {
                    Text("\(index + 1)").sized(15, .bold).foregroundStyle(Strata.onInk)
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                        .frame(width: 28, height: 28).background(Strata.ink, in: Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text(steps[index].text).sized(16)
                        if let detail = steps[index].detail { Text(detail).sized(14).foregroundStyle(Strata.muted) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                }
                .padding(.vertical, Space.m)
                .accessibilityElement(children: .combine)
                if index < steps.count - 1 { Divider() }
            }
        }
        .padding(.horizontal, 18)
        .raised(RoundedRectangle(cornerRadius: 27))
    }
}

/// Panneau du bas : sa hauteur suit son contenu, qui défile seulement s'il dépasse l'écran. Le pied reste visible.
struct BottomPanel<Content: View, Footer: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder let content: () -> Content
    @ViewBuilder let footer: () -> Footer
    @State private var bodyHeight: CGFloat = 200
    @State private var footerHeight: CGFloat = 100
    @State private var headHeight: CGFloat = 60

    static var fill: Color { Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(RGB(0x17181C)) : UIColor(RGB(0xF7F7FA)) }) }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: Space.s) {
                Text(title).font(.headline.bold()).accessibilityAddTraits(.isHeader)
                if let subtitle { Text(subtitle).sized(15).foregroundStyle(Strata.muted) }
            }
            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Space.l).padding(.top, 26).padding(.bottom, Space.l)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headHeight = $0 }
            ScrollView {
                VStack(spacing: Space.m, content: content)
                    .padding(.horizontal, Space.l).padding(.bottom, Space.l)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bodyHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .faded()
            VStack(spacing: Space.xs, content: footer)
                .padding(.horizontal, Space.l).padding(.bottom, Space.m)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { footerHeight = $0 }
        }
        .presentationDetents([.height(headHeight + bodyHeight + footerHeight)])
        .presentationDragIndicator(.hidden)
        .presentationBackground(Self.fill)
        .presentationCornerRadius(40)
        .tint(.primary)
    }
}

/// Bouton écrit en texte, sous le bouton principal.
struct TextButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { Text(title).font(.headline).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle()) }
            .buttonStyle(PressStyle())
    }
}

/// « Qui crée les cartes ? » : choisir une IA ferme le panneau.
struct AIPicker: View {
    /// L'IA d'Apple ne peut pas servir maintenant : dire pourquoi.
    let explain: () -> Void
    let open: (AIRoute) -> Void

    @Environment(AISettings.self) private var ai
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        BottomPanel(title: "Qui crée les cartes ?") {
            Button {
                if ai.apple != .incompatible { ai.choose(.apple) }
                if ai.apple == .ready { dismiss() } else { explain() }
            } label: {
                AIRow(look: .apple(ai.apple)) {
                    if ai.apple == .ready { CheckCircle(on: ai.choice == .apple) } else { Chevron() }
                }
            }
            .accessibilityAddTraits(ai.choice == .apple ? .isSelected : [])
            ForEach(ai.services, id: \.self) { service in
                let on = ai.choice == .online(service)
                Button {
                    ai.choose(.online(service))
                    dismiss()
                } label: {
                    AIRow(look: .online(service)) { CheckCircle(on: on) }
                }
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            if ai.services.isEmpty {
                Button { open(.add) } label: { AIRow(look: .add) { Chevron() } }
            }
        } footer: {
            Button { open(.ai) } label: {
                Label("Réglages de l'IA", systemImage: "gearshape").font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(Color.primary.opacity(0.1), in: Capsule()).contentShape(Capsule())
            }
        }
        .buttonStyle(PressStyle())
        .onAppear { ai.refresh() }
    }
}

/// Pourquoi l'IA d'Apple ne peut pas servir maintenant, et quoi faire.
struct AppleAIHelp: View {
    /// « Choisir une IA en ligne » ou « Changer d'IA ».
    let change: () -> Void

    @Environment(AISettings.self) private var ai
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        switch ai.apple {
        case .incompatible:
            BottomPanel(title: "Ton iPhone n'est pas compatible") {
                InfoBlock(title: "L'IA d'Apple, c'est quoi ?",
                          text: "Une IA installée dans l'iPhone. Elle crée tes cartes gratuitement, sans Internet, et rien n'est envoyé.")
                InfoBlock(title: "Pourquoi pas ici ?",
                          text: (AppleDevice.name(AppleAI.hardware).map { "Tu as un \($0). " } ?? "")
                              + "Il faut un iPhone 15 Pro, un iPhone 16 ou un modèle plus récent.")
                InfoBlock(title: "Que faire maintenant ?",
                          text: "Une IA en ligne crée aussi tes cartes, avec ta clé. Tu peux aussi les écrire à la main.")
            } footer: {
                InkButton(title: "Choisir une IA en ligne", action: change)
                TextButton(title: "J'ai compris") { dismiss() }
            }
        case .disabled, .ready:
            steps("Activer l'IA d'Apple", "Ça se passe dans l'app Réglages de ton iPhone.",
                  [.init(text: "Ouvre l'app **Réglages**."), .init(text: "Touche **Apple Intelligence et Siri**."),
                   .init(text: "Active **Apple Intelligence**."), .init(text: "Reviens ici.", detail: "Ton texte t'attend.")])
        case .loading:
            steps("L'IA d'Apple arrive", "Ton iPhone la prépare. Ça peut prendre un moment.",
                  [.init(text: "Tu n'as rien à faire."), .init(text: "Reviens plus tard.", detail: "La ligne change dès que c'est prêt.")])
        case .unavailable:
            steps("IA d'Apple pas disponible", "Ton iPhone est compatible. Vérifie ces 3 points.",
                  [.init(text: "**Ta version**", detail: "iOS 26 ou plus récent."),
                   .init(text: "**La langue**", detail: "Siri et l'iPhone dans la même langue."),
                   .init(text: "**L'espace libre**", detail: "De 8 à 14 Go selon le modèle.")])
        }
    }

    private func steps(_ title: String, _ subtitle: String, _ steps: [Steps.Step]) -> some View {
        BottomPanel(title: title, subtitle: subtitle) { Steps(steps: steps) } footer: {
            InkButton(title: "J'ai compris") { dismiss() }
            TextButton(title: "Changer d'IA", action: change)
        }
    }
}
#endif
