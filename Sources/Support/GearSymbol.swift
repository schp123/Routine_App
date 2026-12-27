import SwiftUI

/// Bauformen für Geräte und Hanteln. Jede Form besteht aus einfachen Strichen und Flächen auf einem 100er-Raster:
/// l = Linienzug, r = Rechteck, c = Kreis, o = Ring. Farben: f = Gestell, p = Polster, w = schwarz, g = grau.
enum GearShape: String, CaseIterable, Identifiable, Codable {
    case barbell, dumbbell, kettlebell, bench, rack, smith, cable, latPulldown, row, chestPress, shoulderPress
    case legPress, legExtension, legCurl, hipThrust, abductor, kickback, calfRaise, pullUp, mat, treadmill, bike
    var id: String { rawValue }

    var title: String {
        switch self {
        case .barbell: "Langhantel"
        case .dumbbell: "Kurzhantel"
        case .kettlebell: "Kettlebell"
        case .bench: "Bank"
        case .rack: "Rack"
        case .smith: "Multipresse"
        case .cable: "Kabelzug"
        case .latPulldown: "Latzug"
        case .row: "Rudern"
        case .chestPress: "Brustpresse"
        case .shoulderPress: "Schulterpresse"
        case .legPress: "Beinpresse"
        case .legExtension: "Beinstrecker"
        case .legCurl: "Beinbeuger"
        case .hipThrust: "Hip Thrust"
        case .abductor: "Abduktor"
        case .kickback: "Kickback"
        case .calfRaise: "Waden"
        case .pullUp: "Klimmzug, Dip"
        case .mat: "Matte"
        case .treadmill: "Laufband"
        case .bike: "Fahrrad"
        }
    }

    var drawing: String {
        switch self {
        case .barbell: "l g 4 3 50 97 50;r w 14 24 9 52 2;r w 25 33 6 34 2;r w 77 24 9 52 2;r w 69 33 6 34 2"
        case .dumbbell: "l g 8 32 50 68 50;r w 21 28 13 44 3;r w 10 37 9 26 3;r w 66 28 13 44 3;r w 81 37 9 26 3"
        case .kettlebell: "o w 9 50 32 16;c w 50 63 27;r w 32 82 36 8 2"
        case .bench: "l f 5 24 58 24 90;l f 5 76 58 76 90;l f 5 14 90 34 90;l f 5 66 90 86 90;r p 8 46 84 12 4"
        case .rack: "l f 6 28 8 28 91;l f 6 72 8 72 91;l f 6 28 10 72 10;l f 6 15 91 41 91;l f 6 59 91 85 91;l g 4 3 40 97 40;r w 8 23 8 34 2;r w 84 23 8 34 2"
        case .smith: "l f 6 24 8 24 91;l f 6 76 8 76 91;l f 6 21 8 79 8;l f 6 14 91 86 91;l g 3 33 10 33 90;l g 3 67 10 67 90;l w 5 6 46 94 46;r w 6 30 8 32 2;r w 86 30 8 32 2"
        case .cable: "l f 6 24 8 24 91;l f 6 21 8 74 8;l f 6 10 91 60 91;r w 31 46 20 40 1;l g 2 31 56 51 56;l g 2 31 66 51 66;l g 2 31 76 51 76;l g 2 41 10 41 46;l g 2 72 10 72 50;l w 6 61 53 83 53"
        case .latPulldown: "l f 6 76 8 76 91;l f 6 38 8 79 8;l f 6 24 91 94 91;l g 2 40 10 40 22;l w 5 10 31 20 23 60 23 70 31;r p 24 66 34 9 3;l f 5 41 75 41 91;r p 30 49 22 9 4;l f 4 52 54 76 54;r w 82 44 13 42 1"
        case .row: "l f 6 16 10 16 91;l f 6 8 91 92 91;r w 4 46 9 40 1;l f 6 34 56 26 88;l g 2 17 42 56 42;l w 6 58 33 58 51;r p 46 64 42 9 3;l f 5 68 73 68 91"
        case .chestPress: "l f 6 76 10 76 91;l f 6 24 91 94 91;l f 5 76 13 36 13 32 32;l w 6 26 33 40 33;l w 6 30 33 30 46;l p 11 62 24 66 60;r p 32 62 38 10 3;l f 5 50 72 50 91;r w 83 44 12 42 1"
        case .shoulderPress: "l f 6 76 10 76 91;l f 6 24 91 94 91;l f 5 76 13 54 13 44 22;l w 6 28 22 48 22;l p 11 62 32 66 60;r p 32 62 38 10 3;l f 5 50 72 50 91;r w 83 44 12 42 1"
        case .legPress: "l f 6 8 91 94 91;l f 5 38 90 88 26;l p 11 12 46 28 76;l p 11 28 76 46 80;l f 5 30 80 30 91;l w 8 52 32 78 54;c w 80 34 14;c g 80 34 4"
        case .legExtension: "l f 6 8 91 88 91;l f 5 48 60 48 91;l p 11 30 18 34 48;r p 30 50 38 11 3;l f 5 66 58 82 76;c p 84 79 8;r w 10 46 13 40 1;l f 4 23 56 48 64"
        case .legCurl: "l f 6 10 91 90 91;l f 5 34 54 34 91;l f 5 64 54 64 91;l p 11 12 52 46 44 78 52;l f 5 76 56 88 36;c p 88 30 8;r w 42 60 14 28 1"
        case .hipThrust: "l f 6 8 91 94 91;l f 5 20 58 20 91;r p 8 46 26 12 4;l f 5 56 44 90 66;l f 6 82 91 92 62;c w 56 42 18;c g 56 42 5"
        case .abductor: "l f 6 26 91 74 91;l f 6 50 66 50 91;l f 5 20 76 80 76;r p 34 10 32 40 6;r p 30 54 40 11 3;l p 11 16 54 22 78;l p 11 84 54 78 78"
        case .kickback: "l f 6 24 10 24 91;l f 6 10 91 84 91;l f 5 24 38 34 38;r p 32 33 26 10 4;l f 5 24 60 60 60 82 44;l w 8 76 32 90 54;r w 6 48 12 38 1"
        case .calfRaise: "l f 6 26 8 26 91;l f 6 12 91 86 91;l f 5 26 24 46 24;r p 42 18 32 11 4;r w 44 78 34 13 2;r w 8 46 12 40 1"
        case .pullUp: "l f 6 24 10 24 91;l f 6 76 10 76 91;l f 6 12 91 36 91;l f 6 64 91 88 91;l w 6 8 12 92 12;l w 6 26 54 42 54;l w 6 58 54 74 54"
        case .mat: "c g 50 52 25;r p 6 78 88 10 4"
        case .treadmill: "l f 6 78 80 86 22;l w 7 66 28 92 20;l w 11 12 85 84 79;c g 14 85 3"
        case .bike: "l f 6 12 91 88 91;l f 5 26 68 50 76 64 34;l f 5 50 76 42 40;l f 5 50 76 50 91;r p 30 33 25 8 4;l w 6 56 30 74 34;o w 7 27 68 18;c w 27 68 5"
        }
    }
}

struct GearSpec: Codable, Equatable {
    var shape: GearShape = .dumbbell
    var frame: String = "#8D8D88"
    var pad: String = "#111111"
}

struct GearSymbol: View {
    let spec: GearSpec

    var body: some View {
        Canvas { c, size in
            let s = min(size.width, size.height) / 100
            c.translateBy(x: (size.width - 100 * s) / 2, y: (size.height - 100 * s) / 2)
            c.scaleBy(x: s, y: s)
            c.drawLayer { c in
            for part in spec.shape.drawing.split(separator: ";") {
                let t = part.split(separator: " ")
                guard t.count > 2 else { continue }
                let n = t.dropFirst(2).compactMap { Double($0) }
                let paint = GraphicsContext.Shading.color(color(t[1]))
                switch t[0] {
                case "l" where n.count >= 5:
                    var p = Path()
                    p.move(to: CGPoint(x: n[1], y: n[2]))
                    for i in stride(from: 3, to: n.count - 1, by: 2) { p.addLine(to: CGPoint(x: n[i], y: n[i + 1])) }
                    // Polster haben runde Enden, Metall gerade.
                    c.stroke(p, with: paint, style: StrokeStyle(lineWidth: n[0], lineCap: t[1] == "p" ? .round : .butt, lineJoin: .round))
                case "r" where n.count == 5:
                    c.fill(Path(roundedRect: CGRect(x: n[0], y: n[1], width: n[2], height: n[3]), cornerRadius: n[4]), with: paint)
                case "c" where n.count == 3:
                    c.fill(Path(ellipseIn: CGRect(x: n[0] - n[2], y: n[1] - n[2], width: 2 * n[2], height: 2 * n[2])), with: paint)
                case "o" where n.count == 4:
                    c.stroke(Path(ellipseIn: CGRect(x: n[1] - n[3], y: n[2] - n[3], width: 2 * n[3], height: 2 * n[3])), with: paint, lineWidth: n[0])
                default: break
                }
            }
            c.shade(CGRect(x: 0, y: 0, width: 100, height: 100), from: 4, to: 96)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func color(_ role: Substring) -> Color {
        switch role {
        case "f": visible(spec.frame)
        case "p": visible(spec.pad)
        case "g": Color(hex: "#B9B9B4")
        default: T.ink
        }
    }

    /// Fast weiße Teile würden auf der hellen Kachel verschwinden.
    private func visible(_ hex: String) -> Color {
        (RGB(hex: hex)?.luminance ?? 0) > 0.82 ? Color(hex: "#C9C9C5") : Color(hex: hex)
    }
}

struct GearTile: View {
    let spec: GearSpec
    var side: CGFloat = 56
    var body: some View { GearSymbol(spec: spec).padding(side * 0.12).frame(width: side, height: side).background(T.tile).rounded(T.inner) }
}
