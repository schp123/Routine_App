import SwiftUI

/// Das Licht in der App folgt der Tageszeit: Farbe, Winkel und Schatten.
enum Daylight: String, CaseIterable {
    case morning, day, evening, night

    static var current: Daylight {
        let a = ProcessInfo.processInfo.arguments
        if let i = a.firstIndex(of: "-licht"), i + 1 < a.count, let l = Daylight(rawValue: a[i + 1]) { return l }
        switch Calendar.app.component(.hour, from: .now) {
        case 5..<11: return .morning
        case 11..<17: return .day
        case 17..<22: return .evening
        default: return .night
        }
    }

    /// Wand oben, Wand am Boden, Boden, Seite
    private var hex: (top: String, wall: String, floor: String, page: String) {
        switch self {
        case .morning: ("#B9D3E4", "#F3E0D6", "#E3D3CB", "#E4E6E8")
        case .day: ("#A9CBE0", "#DCE9EC", "#CBDADD", "#DDE7EA")
        case .evening: ("#A9B2C6", "#EFCDB8", "#D8B7A6", "#E6D9D3")
        case .night: ("#9AA9CC", "#C6C6DE", "#A9ACCB", "#CDD0E1")
        }
    }
    var top: Color { Color(hex: hex.top) }
    var wall: Color { Color(hex: hex.wall) }
    var floor: Color { Color(hex: hex.floor) }
    var page: Color { Color(hex: hex.page) }
    var beam: Color {
        switch self {
        case .morning: Color(hex: "#FFF3DE")
        case .day: .white
        case .evening: Color(hex: "#FFE2BC")
        case .night: Color(hex: "#E4EAFF")
        }
    }
    /// Schräge des Lichts. Morgens von links, abends von rechts, mittags steil.
    var slant: CGFloat {
        switch self {
        case .morning: 0.72
        case .day: 0.28
        case .evening: -0.8
        case .night: -0.4
        }
    }
}

private struct DaylightKey: EnvironmentKey { static var defaultValue: Daylight { .current } }
extension EnvironmentValues {
    var daylight: Daylight { get { self[DaylightKey.self] } set { self[DaylightKey.self] = newValue } }
}

/// Erste Ebene: ruhiger Seitengrund mit zwei weichen Lichtquellen.
struct AmbientPage: View {
    @Environment(\.daylight) private var light
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack {
                light.page
                RadialGradient(colors: [light.beam.opacity(0.9), light.beam.opacity(0)], center: UnitPoint(x: light.slant > 0 ? 0.1 : 0.9, y: 0.25), startRadius: 0, endRadius: w)
                RadialGradient(colors: [light.top.opacity(0.7), light.top.opacity(0)], center: UnitPoint(x: light.slant > 0 ? 1 : 0, y: 0.75), startRadius: 0, endRadius: w * 1.1)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// Raum hinter dem Kopfbereich: Wand, Fensterlicht und Boden, randlos bis unter die Statusleiste.
struct Room: View {
    /// Höhe des Bodens von unten
    var ground: CGFloat
    @Environment(\.daylight) private var light

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height, edge = h - ground
            ZStack(alignment: .top) {
                LinearGradient(colors: [light.top, light.wall], startPoint: .top, endPoint: .bottom).frame(height: edge)
                window(w, edge).fill(light.beam).opacity(0.72).blur(radius: 8)
                    .frame(height: edge).clipped()
                VStack(spacing: 0) {
                    Color.clear.frame(height: edge)
                    ZStack(alignment: .top) {
                        LinearGradient(colors: [light.floor, light.page], startPoint: .top, endPoint: .bottom)
                        // Das Fensterlicht läuft auf dem Boden weiter.
                        Ellipse().fill(light.beam).frame(width: w * 0.8, height: ground * 0.7).blur(radius: 24).opacity(0.7)
                            .offset(x: light.slant * w * 0.16, y: 8)
                        Rectangle().fill(Color.white.opacity(0.7)).frame(height: 1)
                    }
                    .clipped()
                }
            }
        }
        .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.86), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
        .accessibilityHidden(true)
    }

    /// Vier Scheiben, je nach Tageszeit schräg an die Wand geworfen.
    private func window(_ w: CGFloat, _ h: CGFloat) -> Path {
        var p = Path()
        let k = light.slant
        let left: CGFloat = w * 0.28 - k * w * 0.12, top = h * 0.3, pane = w * 0.27, tall = h * 0.27, gap: CGFloat = 16
        for c in 0..<2 {
            for r in 0..<2 {
                let x = left + CGFloat(c) * (pane + gap), y = top + CGFloat(r) * (tall + gap)
                func pt(_ px: CGFloat, _ py: CGFloat) -> CGPoint { CGPoint(x: px + (py - top) * k * 0.6, y: py + (px - left) * k * 0.16) }
                p.move(to: pt(x, y)); p.addLine(to: pt(x + pane, y)); p.addLine(to: pt(x + pane, y + tall)); p.addLine(to: pt(x, y + tall)); p.closeSubpath()
            }
        }
        return p
    }
}

/// Stellt einen Gegenstand auf den Boden: mit Kontaktschatten und einem Schlagschatten in Lichtrichtung.
struct Standing<Content: View>: View {
    let height: CGFloat
    /// Leerraum unter dem Gegenstand, als Anteil der Höhe
    var foot: CGFloat = 0
    @ViewBuilder let content: Content
    @Environment(\.daylight) private var light

    var body: some View {
        content.frame(height: height)
            .background {
                GeometryReader { g in
                    let h = g.size.height * (1 - foot), k = light.slant
                    content.frame(height: height)
                        .brightness(-1).opacity(0.2)
                        // spiegelt nach vorn auf den Boden, gestaucht und schräg
                        .transformEffect(CGAffineTransform(a: 1, b: 0, c: -k * 0.6, d: -0.32, tx: k * 0.6 * h, ty: h * 1.32))
                        .blur(radius: 8)
                    Ellipse().fill(T.ink.opacity(0.3)).frame(width: g.size.width * 0.72, height: 16).blur(radius: 8)
                        .position(x: g.size.width / 2, y: h)
                }
                .allowsHitTesting(false)
            }
            .accessibilityHidden(true)
    }
}

/// Weicher Auslauf hinter schwebenden Leisten, damit darunter kein Text stört.
struct BottomFade: View {
    @Environment(\.daylight) private var light
    var body: some View {
        LinearGradient(stops: [.init(color: light.page.opacity(0), location: 0), .init(color: light.page.opacity(0.88), location: 0.56), .init(color: light.page, location: 1)], startPoint: .top, endPoint: .bottom)
            .padding(.top, -24).ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Seitenaufbau: randloser Kopfbereich, darunter überlappend die Glaskarten.
struct HeroPage<Hero: View, Backdrop: View, Content: View>: View {
    static var heroHeight: CGFloat { 456 }
    @ViewBuilder let hero: Hero
    @ViewBuilder let backdrop: Backdrop
    @ViewBuilder let content: Content
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                hero
                    .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 32)
                    .frame(maxWidth: .infinity, minHeight: Self.heroHeight, alignment: .topLeading)
                    .background(alignment: .bottom) {
                        backdrop
                            // nach oben unter die Statusleiste, nach unten hinter die erste Karte
                            .padding(.top, -160).padding(.bottom, -72)
                            .visualEffect { [still] v, g in
                                let y = g.frame(in: .scrollView).minY + 160
                                return v.offset(y: still || y > 0 ? 0 : -y * 0.24)
                            }
                    }
                VStack(alignment: .leading, spacing: 16) { content }
                    .padding(.horizontal, 16).padding(.bottom, 32)
            }
        }
        .defaultScrollAnchor(demoAnchor)
        .scrollIndicators(.hidden)
        .background { AmbientPage() }
    }
}

/// Nur für Testbilder: -unten springt ans Ende, -mitte in die Mitte.
var demoAnchor: UnitPoint? {
    let a = ProcessInfo.processInfo.arguments
    return a.contains("-unten") ? .bottom : a.contains("-mitte") ? .center : nil
}
