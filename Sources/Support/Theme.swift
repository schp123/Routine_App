import SwiftUI
import UIKit

enum T {
    static let ink = Color(hex: "#111111")
    static let muted = Color(hex: "#5F5F5C")
    static let line = Color(hex: "#DADAD6")
    static let tile = Color(hex: "#F3F3F1")
    static let photo = Color(hex: "#E9E9E5")
    static let amber = Color(hex: "#B98A5A")

    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        let name: String
        switch weight {
        case .semibold, .bold: name = "HankenGrotesk-SemiBold"
        case .medium: name = "HankenGrotesk-Medium"
        default: name = "HankenGrotesk-Regular"
        }
        return .custom(name, size: size, relativeTo: style)
    }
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

struct Headline: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(T.font(30, .medium, relativeTo: .largeTitle)).tracking(-0.6)
            .accessibilityAddTraits(.isHeader)
    }
}

struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(T.font(14, .semibold)).frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

struct Hairline: View {
    var body: some View { Rectangle().fill(T.line).frame(height: 1) }
}

/// Vollflächiger schwarzer Hauptknopf.
struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(T.font(16, .medium))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(enabled ? T.ink : Color(hex: "#8A8A85"))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Rectangle())
    }
}

struct SmallButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(T.font(14, .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(T.ink)
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

struct OutlineButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(T.font(14, .medium))
            .foregroundStyle(T.ink)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 46)
            .overlay(Rectangle().stroke(Color(hex: "#B9B9B4"), lineWidth: 1))
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
    }
}

/// Auswahlfeld wie im Entwurf: gefüllt = gewählt.
struct ChoiceChip: View {
    let title: String
    let on: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(T.font(14))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(on ? Color.white : T.ink)
                .background(on ? T.ink : Color.white)
                .overlay(Rectangle().stroke(on ? T.ink : Color(hex: "#B9B9B4"), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Textfeld mit Unterstrich.
struct LineField: View {
    let label: String
    @Binding var text: String
    var hint: String = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(T.font(14, .semibold))
            TextField(hint, text: $text)
                .font(T.font(18))
                .frame(minHeight: 44)
                .accessibilityLabel(label)
            Rectangle().fill(Color(hex: "#7A7A76")).frame(height: 1)
        }
    }
}

struct ErrorNote: View {
    let text: String
    var body: some View {
        Text(text)
            .font(T.font(14))
            .foregroundStyle(Color(hex: "#9A2B1E"))
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}
