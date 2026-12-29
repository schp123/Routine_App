import SwiftUI

/// Beschreibung eines Produktsymbols. Die KI liest Form, Farben und Kürzel vom Foto,
/// gezeichnet wird immer im gleichen reduzierten Stil.
struct SymbolSpec: Codable, Equatable {
    var shape: PackShape = .bottle
    var mark: String = ""
    var cap: String = "#111111"
    var body: String = "#FFFFFF"
    var label: String = "#FFFFFF"
}

struct PackSymbol: View {
    let spec: SymbolSpec

    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width / 72, size.height / 80)
            ctx.translateBy(x: (size.width - 72 * s) / 2, y: size.height - 80 * s)
            ctx.scaleBy(x: s, y: s)
            ctx.drawLayer { layer in
                draw(&layer)
                layer.shade(CGRect(x: 0, y: 0, width: 72, height: 80), from: 14, to: 60)
            }
        }
        .aspectRatio(72 / 80, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat = 0) -> Path {
        Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r)
    }

    private func draw(_ c: inout GraphicsContext) {
        let cap = GraphicsContext.Shading.color(Color(hex: spec.cap))
        let main = GraphicsContext.Shading.color(Color(hex: spec.body))
        let label = GraphicsContext.Shading.color(Color(hex: spec.label))
        let grey = GraphicsContext.Shading.color(Color(hex: "#C9C9C5"))

        switch spec.shape {
        case .tube:
            var p = Path()
            p.move(to: CGPoint(x: 18, y: 6)); p.addLine(to: CGPoint(x: 54, y: 6))
            p.addLine(to: CGPoint(x: 49.5, y: 68)); p.addLine(to: CGPoint(x: 22.5, y: 68)); p.closeSubpath()
            c.fill(p, with: main)
            c.fill(box(18, 6, 36, 5), with: grey)
            c.fill(box(24, 68, 24, 12), with: cap)
            text(&c, x: 25, y: 25, on: spec.body)
        case .dropper:
            c.fill(box(32, 2, 8, 14, 4), with: grey)
            c.fill(box(28.5, 13, 15, 12), with: cap)
            var p = Path()
            p.addRoundedRect(in: CGRect(x: 19, y: 25, width: 34, height: 55), cornerSize: CGSize(width: 9, height: 9))
            c.fill(p, with: main)
            c.fill(box(19, 40, 34, 29), with: label)
            text(&c, x: 23, y: 48, on: spec.label)
        case .pump:
            c.fill(box(33, 6, 6, 14), with: grey)
            c.fill(box(18, 2, 24, 7, 2), with: cap)
            c.fill(box(27, 15, 18, 9), with: cap)
            c.fill(box(18, 24, 36, 56, 5), with: main)
            c.fill(box(18, 38, 36, 30), with: label)
            text(&c, x: 23, y: 47, on: spec.label)
        case .jar:
            c.fill(box(8, 36, 56, 15, 1), with: cap)
            c.fill(box(10, 51, 52, 29, 5), with: main)
            text(&c, x: 17, y: 61, on: spec.body)
        case .bottle:
            c.fill(box(21, 12, 30, 13, 1), with: cap)
            c.fill(box(16, 25, 40, 55, 4), with: main)
            c.fill(box(16, 35, 40, 34), with: label)
            text(&c, x: 21, y: 45, on: spec.label)
        case .tub:
            c.fill(box(7, 12, 58, 14, 2), with: cap)
            c.fill(box(10, 26, 52, 54, 4), with: main)
            c.fill(box(10, 36, 52, 34), with: label)
            text(&c, x: 17, y: 46, on: spec.label)
        case .sachet:
            c.fill(box(14, 14, 44, 66, 1), with: main)
            c.fill(box(14, 14, 44, 6), with: grey)
            c.fill(box(14, 74, 44, 6), with: grey)
            text(&c, x: 20, y: 37, on: spec.body)
        case .stick:
            c.fill(box(25, 10, 22, 26, 3), with: cap)
            c.fill(box(23, 36, 26, 44, 3), with: main)
            text(&c, x: 27, y: 50, on: spec.body)
        }
    }

    private func text(_ c: inout GraphicsContext, x: CGFloat, y: CGFloat, on hex: String) {
        let dark = (RGB(hex: hex)?.luminance ?? 1) > 0.55
        let ink = dark ? Color(hex: "#111111") : .white
        let size: CGFloat = spec.mark.count > 2 ? 9.5 : 12
        c.draw(Text(spec.mark).font(.custom("HankenGrotesk-SemiBold", fixedSize: size)).foregroundColor(ink),
               at: CGPoint(x: x, y: y), anchor: .leading)
        var lines = Path()
        lines.move(to: CGPoint(x: x, y: y + 11)); lines.addLine(to: CGPoint(x: x + 19, y: y + 11))
        lines.move(to: CGPoint(x: x, y: y + 15)); lines.addLine(to: CGPoint(x: x + 12, y: y + 15))
        c.stroke(lines, with: .color(dark ? Color(hex: "#9A9A96") : .white.opacity(0.7)), lineWidth: 1)
    }
}

extension GraphicsContext {
    /// Legt Licht (links) und Schatten (rechts) nur auf das bereits Gezeichnete.
    mutating func shade(_ r: CGRect, from: CGFloat, to: CGFloat) {
        blendMode = .sourceAtop
        fill(Path(r), with: .linearGradient(Gradient(stops: [
            .init(color: .white.opacity(0.04), location: 0), .init(color: .white.opacity(0.1), location: 0.18),
            .init(color: .black.opacity(0), location: 0.45), .init(color: .black.opacity(0.2), location: 1)]),
            startPoint: CGPoint(x: from, y: 0), endPoint: CGPoint(x: to, y: 0)))
    }
}

/// Symbole für alles, was kein Produkt ist.
struct ActivitySymbol: View {
    let kind: Kind

    var body: some View {
        Canvas { c, size in
            let s = min(size.width / 72, size.height / 80)
            c.translateBy(x: (size.width - 72 * s) / 2, y: size.height - 80 * s)
            c.scaleBy(x: s, y: s)
            let ink = GraphicsContext.Shading.color(T.ink)
            let grey = GraphicsContext.Shading.color(Color(hex: "#C9C9C5"))
            let white = GraphicsContext.Shading.color(.white)
            func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Path { Path(CGRect(x: x, y: y, width: w, height: h)) }
            c.drawLayer { c in
            switch kind {
            case .meal:
                c.fill(Path(ellipseIn: CGRect(x: 14, y: 38, width: 22, height: 20)), with: .color(Color(hex: "#9AA58B")))
                c.fill(Path(ellipseIn: CGRect(x: 32, y: 34, width: 26, height: 24)), with: .color(Color(hex: "#7F8C6E")))
                var p = Path()
                p.move(to: CGPoint(x: 6, y: 48)); p.addLine(to: CGPoint(x: 66, y: 48))
                p.addCurve(to: CGPoint(x: 46, y: 74), control1: CGPoint(x: 66, y: 63), control2: CGPoint(x: 57, y: 72))
                p.addLine(to: CGPoint(x: 26, y: 74))
                p.addCurve(to: CGPoint(x: 6, y: 48), control1: CGPoint(x: 15, y: 72), control2: CGPoint(x: 6, y: 63))
                c.fill(p, with: white)
                c.fill(box(25, 74, 22, 4), with: white)
            case .training:
                c.fill(box(18, 56, 36, 5), with: .color(Color(hex: "#9A9A96")))
                c.fill(box(5, 48, 7, 21), with: grey); c.fill(box(60, 48, 7, 21), with: grey)
                c.fill(box(12, 39, 11, 39), with: ink); c.fill(box(49, 39, 11, 39), with: ink)
            default:
                var f = Path()
                for (x, y, dx, dy) in [(14.0, 18.0, 1.0, 1.0), (58, 18, -1, 1), (14, 78, 1, -1), (58, 78, -1, -1)] {
                    f.move(to: CGPoint(x: x + 11 * dx, y: y)); f.addLine(to: CGPoint(x: x, y: y)); f.addLine(to: CGPoint(x: x, y: y + 11 * dy))
                }
                c.stroke(f, with: ink, lineWidth: 2)
                c.fill(Path(ellipseIn: CGRect(x: 30, y: 24, width: 12, height: 13)), with: white)
                c.fill(Path(roundedRect: CGRect(x: 25, y: 39, width: 22, height: 33), cornerSize: CGSize(width: 9, height: 9)), with: white)
            }
            c.shade(CGRect(x: 0, y: 0, width: 72, height: 80), from: 6, to: 66)
            }
        }
        .aspectRatio(72 / 80, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

struct ItemSymbol: View {
    let item: Item
    var body: some View {
        switch item.kind {
        case .supplement, .medication, .care: PackSymbol(spec: item.symbol)
        default: ActivitySymbol(kind: item.kind)
        }
    }
}
