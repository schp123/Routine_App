import SwiftUI
import UIKit

/// Gestaltungssystem.
/// Raster: alle Abstände und Höhen sind Vielfache von 8, innerhalb von Textblöcken 4.
/// Schrift: genau acht Stufen (12, 14, 16, 20, 24, 32, 40, 56).
/// Ebenen: 1 Raum mit Licht, 2 Glaskarte, 3 helle Mulde in der Karte, 4 schwarze Hauptaktion.
enum T {
    static let ink = Color(hex: "#111111")
    static let muted = Color(hex: "#4B4B49")
    static let line = Color(hex: "#111111").opacity(0.12)
    /// Dritte Ebene: helle Mulde auf Glas.
    static let tile = Color.white.opacity(0.48)
    static let photo = Color(hex: "#DEE0E0")
    static let amber = Color(hex: "#B98A5A")
    static let danger = Color(hex: "#9A2B1E")

    static let card: CGFloat = 24
    static let inner: CGFloat = 16
    static let small: CGFloat = 8

    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular, relativeTo style: Font.TextStyle? = nil) -> Font {
        let name: String
        switch weight {
        case .semibold, .bold: name = "HankenGrotesk-SemiBold"
        case .medium: name = "HankenGrotesk-Medium"
        default: name = "HankenGrotesk-Regular"
        }
        let auto: Font.TextStyle = size >= 32 ? .largeTitle : size >= 24 ? .title2 : size >= 20 ? .title3 : size >= 16 ? .body : .footnote
        return .custom(name, size: size, relativeTo: style ?? auto)
    }

    static func shape(_ r: CGFloat) -> RoundedRectangle { RoundedRectangle(cornerRadius: r, style: .continuous) }
}

extension Color {
    init(hex: String) {
        let c = RGB(hex: hex) ?? RGB(r: 0.8, g: 0.8, b: 0.8)
        self.init(red: c.r, green: c.g, blue: c.b)
    }
}

struct RGB {
    var r: Double, g: Double, b: Double

    init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }

    init?(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard s.count == 6, let v = Int(s, radix: 16) else { return nil }
        r = Double((v >> 16) & 255) / 255
        g = Double((v >> 8) & 255) / 255
        b = Double(v & 255) / 255
    }

    var luminance: Double { 0.299 * r + 0.587 * g + 0.114 * b }
}

// MARK: Glas

private struct Glass<S: InsettableShape>: ViewModifier {
    let shape: S
    let lift: Bool
    @Environment(\.accessibilityReduceTransparency) private var solid

    func body(content: Content) -> some View {
        content
            .background {
                if solid { shape.fill(Color.white.opacity(0.94)) }
                else {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(LinearGradient(colors: [.white.opacity(0.42), .white.opacity(0.16)], startPoint: .topLeading, endPoint: .bottomTrailing))
                }
            }
            // Lichtkante: oben links hell, zur Schattenseite hin fast weg.
            .overlay {
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.95), .white.opacity(0.2), .white.opacity(0.5)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .background {
                // Schatten nur außerhalb der Karte, sonst würde er durch das Glas scheinen.
                if lift {
                    shape.fill(T.ink.opacity(0.16)).blur(radius: 16).offset(y: 8)
                        .mask { ZStack { Rectangle().padding(-64); shape.blendMode(.destinationOut) }.compositingGroup() }
                        .allowsHitTesting(false)
                }
            }
    }
}

extension View {
    /// Zweite Ebene: schwebendes Glas.
    func glass(_ radius: CGFloat = T.card, lift: Bool = true) -> some View { modifier(Glass(shape: T.shape(radius), lift: lift)) }
    func glassCapsule() -> some View { modifier(Glass(shape: Capsule(), lift: true)) }
    /// Dritte Ebene: Mulde für Eingaben und Gruppen innerhalb einer Karte.
    func well(_ radius: CGFloat = T.inner) -> some View {
        background(T.shape(radius).fill(T.tile)).overlay(T.shape(radius).strokeBorder(Color.white.opacity(0.7), lineWidth: 1).allowsHitTesting(false))
    }
    func rounded(_ radius: CGFloat = T.inner) -> some View { clipShape(T.shape(radius)) }
}

/// Glaskarte mit 16er-Innenabstand, Grundbaustein aller Übersichten.
struct Card<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 16) { content }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading).glass()
    }
}

// MARK: Text

struct Headline: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(T.font(32, .medium)).tracking(-0.8)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Titel einer Karte, mit optionaler Angabe rechts.
struct CardTitle: View {
    let text: String
    var trailing: String = ""
    init(_ text: String, trailing: String = "") { self.text = text; self.trailing = trailing }
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text).font(T.font(20, .medium)).tracking(-0.2).accessibilityAddTraits(.isHeader)
            Spacer()
            if !trailing.isEmpty { Text(trailing).font(T.font(14)).foregroundStyle(T.muted) }
        }
    }
}

struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(T.font(16, .semibold)).frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

struct Hairline: View {
    var body: some View { Rectangle().fill(T.line).frame(height: 1) }
}

// MARK: Knöpfe

/// Vierte Ebene: die eine Hauptaktion eines Screens.
struct PrimaryButton: ButtonStyle {
    var wide = true
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(T.font(16, .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 24)
            .frame(maxWidth: wide ? .infinity : nil, minHeight: 56)
            .background(Capsule().fill(enabled ? T.ink : Color(hex: "#73736F")))
            .shadow(color: T.ink.opacity(enabled ? 0.24 : 0), radius: 16, y: 8)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .contentShape(Capsule())
    }
}

struct SmallButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(T.font(14, .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(minHeight: 48)
            .background(Capsule().fill(T.ink))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Capsule())
    }
}

/// Nebenaktion: heller Knopf auf Glas.
struct OutlineButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(T.font(14, .medium))
            .foregroundStyle(enabled ? T.ink : T.muted)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(Capsule().fill(Color.white.opacity(enabled ? 0.64 : 0.32)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.9), lineWidth: 1))
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Capsule())
    }
}

/// Runder Glasknopf für Symbole.
struct GlassIcon: View {
    let symbol: String
    let label: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 16, weight: .medium)).frame(width: 48, height: 48).glassCapsule().contentShape(Circle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }
}

/// Auswahlfeld: gefüllt = gewählt.
struct ChoiceChip: View {
    let title: String
    let on: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(T.font(14, on ? .medium : .regular))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(on ? Color.white : T.ink)
                .background(T.shape(T.inner).fill(on ? T.ink : Color.white.opacity(0.56)))
                .overlay(T.shape(T.inner).strokeBorder(Color.white.opacity(on ? 0 : 0.9), lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Beschriftetes Textfeld.
struct LineField: View {
    let label: String
    @Binding var text: String
    var hint: String = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(T.font(16, .semibold))
            TextField(hint, text: $text)
                .font(T.font(16))
                .padding(.horizontal, 16)
                .frame(minHeight: 56)
                .well()
                .accessibilityLabel(label)
        }
    }
}

struct ErrorNote: View {
    let text: String
    var body: some View {
        Text(text)
            .font(T.font(14))
            .foregroundStyle(T.danger)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}
