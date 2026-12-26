import SwiftUI

/// Bulle de focus BLANCHE MOBILE haute-visibilité pour Apple TV (tvOS), iPadOS/macOS (clavier/VoiceOver) et iOS :
/// - Quand l'élément reçoit le curseur (`isFocused`) : fond BLANC PUR + texte/icône NOIR PUR + halo lumineux + zoom 1.07x.
/// - Quand sélectionné mais SANS le curseur : fond rouge Pinceflix + texte blanc (la bulle blanche suit EXCLUSIVEMENT le curseur !).
/// - Quand inactif et sans curseur : fond sombre subtil + texte blanc.
struct PinceflixFocusPillButtonStyle: ButtonStyle {
    var isSelected: Bool = false
    var accentColor: Color = Color(red: 0.90, green: 0.04, blue: 0.08)
    var unfocusedBackground: Color = Color.white.opacity(0.13)
    var cornerRadius: CGFloat = 999
    var horizontalPadding: CGFloat = 20
    var verticalPadding: CGFloat = 12

    func makeBody(configuration: Configuration) -> some View {
        PillBody(
            configuration: configuration,
            isSelected: isSelected,
            accentColor: accentColor,
            unfocusedBackground: unfocusedBackground,
            cornerRadius: cornerRadius,
            horizontalPadding: horizontalPadding,
            verticalPadding: verticalPadding
        )
    }

    private struct PillBody: View {
        @Environment(\.isFocused) private var isFocused
        let configuration: Configuration
        let isSelected: Bool
        let accentColor: Color
        let unfocusedBackground: Color
        let cornerRadius: CGFloat
        let horizontalPadding: CGFloat
        let verticalPadding: CGFloat

        var body: some View {
            let active = isFocused || configuration.isPressed
            let bg: Color = active ? .white : (isSelected ? accentColor : unfocusedBackground)
            let fg: Color = active ? .black : .white

            configuration.label
                .foregroundStyle(fg)
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, verticalPadding)
                .background(bg)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke(
                            active ? Color.white : (isSelected ? Color.white.opacity(0.45) : Color.white.opacity(0.18)),
                            lineWidth: active ? 3 : 1
                        )
                )
                .shadow(color: active ? Color.white.opacity(0.65) : .clear, radius: active ? 16 : 0)
                .scaleEffect(configuration.isPressed ? 0.97 : (isFocused ? 1.07 : 1.0))
                .zIndex(isFocused ? 10 : 0)
                .animation(.easeOut(duration: 0.12), value: isFocused)
                .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
        }
    }
}

/// Cadre de focus BLANC PUR haute-visibilité pour les affiches, vignettes d'épisodes et cartes profils.
struct PinceflixFocusCardButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = 12
    var scaleOnFocus: CGFloat = 1.07

    func makeBody(configuration: Configuration) -> some View {
        CardBody(configuration: configuration, cornerRadius: cornerRadius, scaleOnFocus: scaleOnFocus)
    }

    private struct CardBody: View {
        @Environment(\.isFocused) private var isFocused
        let configuration: Configuration
        let cornerRadius: CGFloat
        let scaleOnFocus: CGFloat

        var body: some View {
            let active = isFocused || configuration.isPressed
            // Padding constant pour éviter tout recalcul de layout de la grille / rangée en défilement rapide !
            configuration.label
                .padding(4)
                .background(active ? Color.white.opacity(0.16) : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius + 4, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius + 4, style: .continuous)
                        .stroke(active ? Color.white : Color.clear, lineWidth: active ? 4 : 0)
                )
                .scaleEffect(configuration.isPressed ? 0.97 : (isFocused ? scaleOnFocus : 1.0))
                .zIndex(isFocused ? 10 : 0)
                .animation(.easeOut(duration: 0.08), value: isFocused)
        }
    }
}

/// Ligne/catégorie cliquable avec bulle BLANCHE MOBILE au focus (Réglages, listes de choix).
struct PinceflixFocusRowButtonStyle: ButtonStyle {
    var isSelected: Bool = false
    var accentColor: Color = Color(red: 0.90, green: 0.04, blue: 0.08)
    var cornerRadius: CGFloat = 14

    func makeBody(configuration: Configuration) -> some View {
        RowBody(configuration: configuration, isSelected: isSelected, accentColor: accentColor, cornerRadius: cornerRadius)
    }

    private struct RowBody: View {
        @Environment(\.isFocused) private var isFocused
        let configuration: Configuration
        let isSelected: Bool
        let accentColor: Color
        let cornerRadius: CGFloat

        var body: some View {
            let active = isFocused || configuration.isPressed
            let bg: Color = active ? .white : (isSelected ? accentColor : Color.white.opacity(0.08))
            let fg: Color = active ? .black : .white

            configuration.label
                .foregroundStyle(fg)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(bg)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke(active ? Color.white : (isSelected ? Color.white.opacity(0.45) : Color.white.opacity(0.12)), lineWidth: active ? 3 : 1)
                )
                .shadow(color: active ? Color.white.opacity(0.6) : .clear, radius: active ? 14 : 0)
                .scaleEffect(configuration.isPressed ? 0.98 : (isFocused ? 1.04 : 1.0))
                .zIndex(isFocused ? 10 : 0)
                .animation(.easeOut(duration: 0.12), value: isFocused)
        }
    }
}

/// Bouton profil en haut à droite avec bulle BLANCHE MOBILE au focus.
struct PinceflixFocusProfileChipStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ChipBody(configuration: configuration)
    }

    private struct ChipBody: View {
        @Environment(\.isFocused) private var isFocused
        let configuration: Configuration

        var body: some View {
            let active = isFocused || configuration.isPressed
            configuration.label
                .foregroundStyle(active ? .black : .white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(active ? Color.white : Color.white.opacity(0.12))
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .stroke(active ? Color.white : Color.white.opacity(0.24), lineWidth: active ? 3 : 1)
                )
                .shadow(color: active ? Color.white.opacity(0.65) : .clear, radius: active ? 16 : 0)
                .scaleEffect(configuration.isPressed ? 0.97 : (isFocused ? 1.08 : 1.0))
                .zIndex(isFocused ? 10 : 0)
                .animation(.easeOut(duration: 0.12), value: isFocused)
        }
    }
}
