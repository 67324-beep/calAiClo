import SwiftUI

// MARK: - Buttons

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(DS.Font.headline)
            .frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(DS.Colors.onAccent)
            .background(DS.Colors.accent.opacity(isEnabled ? 1 : 0.35), in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(DS.Motion.base, value: configuration.isPressed)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(DS.Font.headline)
            .frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(DS.Colors.text)
            .background(DS.Colors.surface, in: Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    static var secondary: SecondaryButtonStyle { SecondaryButtonStyle() }
}

// MARK: - Card

struct CardModifier: ViewModifier {
    var padding: CGFloat = DS.Space.lg
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(DS.Colors.bg, in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous).stroke(DS.Colors.border, lineWidth: 1))
            .shadow(color: .black.opacity(0.05), radius: 12, y: 2)
    }
}

extension View {
    func card(padding: CGFloat = DS.Space.lg) -> some View { modifier(CardModifier(padding: padding)) }
}

// MARK: - Ring

struct ProgressRing<Center: View>: View {
    var progress: Double
    var color: Color
    var lineWidth: CGFloat = 8
    @ViewBuilder var center: () -> Center

    var body: some View {
        ZStack {
            Circle().stroke(DS.Colors.ringTrack, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(DS.Motion.base, value: progress)
            center()
        }
    }
}

// MARK: - Option card (onboarding)

struct OptionCard: View {
    let title: String
    var subtitle: String? = nil
    var systemImage: String? = nil
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Space.md) {
                if let systemImage {
                    Image(systemName: systemImage).font(.title3).frame(width: 28)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(DS.Font.headline)
                    if let subtitle {
                        Text(subtitle).font(DS.Font.footnote)
                            .foregroundStyle(isSelected ? DS.Colors.onAccent.opacity(0.8) : DS.Colors.textMuted)
                    }
                }
                Spacer()
            }
            .padding(.horizontal, DS.Space.xl)
            .frame(minHeight: 64)
            .foregroundStyle(isSelected ? DS.Colors.onAccent : DS.Colors.text)
            .background(isSelected ? DS.Colors.accent : DS.Colors.surface,
                        in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Macro styling

enum Macro: String, CaseIterable, Identifiable {
    case protein, carbs, fat
    var id: String { rawValue }
    var label: String {
        switch self {
        case .protein: return "Protéines"
        case .carbs: return "Glucides"
        case .fat: return "Lipides"
        }
    }
    var short: String {
        switch self {
        case .protein: return "P"
        case .carbs: return "G"
        case .fat: return "L"
        }
    }
    var color: Color {
        switch self {
        case .protein: return DS.Colors.protein
        case .carbs: return DS.Colors.carbs
        case .fat: return DS.Colors.fat
        }
    }
    var icon: String {
        switch self {
        case .protein: return "fish"
        case .carbs: return "leaf"
        case .fat: return "drop"
        }
    }
}

/// Small "P 12 g" chip used in meal rows and the editor.
struct MacroChip: View {
    let macro: Macro
    let grams: Double
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: macro.icon).font(.caption2).foregroundStyle(macro.color)
            Text("\(Int(grams.rounded())) g").font(DS.Font.caption).foregroundStyle(DS.Colors.textMuted)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(macro.label) \(Int(grams.rounded())) grammes")
    }
}
