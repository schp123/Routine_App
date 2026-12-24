import SwiftUI
import SwiftData

struct FaceView: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Shot.date) private var allShots: [Shot]
    @Query(sort: \Item.startDate) private var items: [Item]
    @Query private var checks: [Check]
    @Query(sort: \Review.date, order: .reverse) private var reviews: [Review]

    @State private var camera: CameraTarget?
    @State private var beforeID: String?
    @State private var afterID: String?
    @State private var productID: String?
    @State private var busy = false
    @State private var error: String?

    private var shots: [Shot] { allShots.filter { $0.kindRaw == ShotKind.face.rawValue } }
    private var products: [Item] { items.filter { $0.kind == .care && $0.trackFace } }
    private var product: Item? {
        products.first { $0.id == productID }
            ?? products.first { $0.id == reviews.first?.itemID && $0.endDate == nil }
            ?? products.last { $0.endDate == nil } ?? products.last
    }

    private var after: Shot? { shots.first { $0.id == afterID } ?? shots.last }
    private var before: Shot? {
        if let s = shots.first(where: { $0.id == beforeID }) { return s }
        // Bestes Vorher-Bild: das letzte, das spätestens am Starttag entstand.
        if let p = product, let s = shots.last(where: { $0.date < p.startDate.adding(days: 1) }) { return s }
        return shots.first
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    Headline("Gesicht")
                    Spacer()
                    Button("Foto aufnehmen") { camera = .face(due: nil) }.buttonStyle(SmallButton())
                }
                if shots.isEmpty {
                    empty
                } else {
                    ShotCompare(shots: shots, before: before, after: after, beforeID: $beforeID, afterID: $afterID)
                    review
                }
                timeline
                if !shots.isEmpty {
                    ShotStrip(shots: shots)
                    Text("Die Auswertung beschreibt nur, was auf den Fotos zu sehen ist. Sie ist keine Diagnose. Bei Brennen, Schwellung oder Ausschlag das Produkt absetzen und ärztlich abklären lassen.")
                        .font(T.font(12)).foregroundStyle(T.muted)
                }
            }
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 24)
        }
        .fullScreenCover(item: $camera) { ShotCamera(target: $0) }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Noch kein Gesichtsfoto").font(T.font(20, .medium))
            Text("Nimm am besten einmal pro Woche ein Foto auf: gleicher Ort, gleiches Licht, frisch gewaschen. Dann lässt sich vergleichen.").foregroundStyle(T.muted)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).background(T.tile)
    }

    @ViewBuilder private var review: some View {
        if let p = product {
            let hit = reviews.first { $0.itemID == p.id && $0.beforeID == before?.id && $0.afterID == after?.id }
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("KI-Auswertung").foregroundStyle(T.muted)
                    Spacer()
                    if products.count > 1 {
                        Picker("Produkt", selection: Binding(get: { p.id }, set: { productID = $0; beforeID = nil; error = nil })) {
                            ForEach(products) { Text($0.name).tag($0.id) }
                        }
                        .pickerStyle(.menu)
                    } else { Text(p.name) }
                }
                .font(T.font(14))
                if let r = hit?.result { ReviewCard(result: r) }
                else {
                    Text(shots.count < 2 ? "Ab dem zweiten Foto kann die KI vergleichen." : "Hilft \(p.name)?").font(T.font(24, .medium))
                    if shots.count < 2 { Text("Das nächste Foto lohnt sich in etwa einer Woche, ein Urteil nach 4 Wochen.").foregroundStyle(T.muted) }
                }
                if let error { ErrorNote(text: error) }
                if shots.count >= 2 {
                    Button { Task { await run(p, replacing: hit) } } label: {
                        if busy { ProgressView().tint(.white) } else { Text(hit == nil ? "Fotos vergleichen" : "Neu auswerten") }
                    }
                    .buttonStyle(PrimaryButton())
                    .disabled(busy || before?.id == after?.id)
                    Text("Beide Fotos werden dafür an Groq geschickt.").font(T.font(12)).foregroundStyle(T.muted)
                }
            }
            .padding(16).background(T.tile)
        } else {
            Text("Damit die KI eine Creme auswertet, schalte beim Produkt „Wirkung im Gesicht verfolgen“ ein. Halte dafür auf „Heute“ die Creme gedrückt und tippe auf „Bearbeiten“.")
                .font(T.font(14)).foregroundStyle(T.muted)
                .padding(16).frame(maxWidth: .infinity, alignment: .leading).background(T.tile)
        }
    }

    @ViewBuilder private var timeline: some View {
        let running = products.filter { $0.endDate == nil }
        if !running.isEmpty {
            let from = min(running.map(\.startDate).min() ?? .now, Date().adding(days: -14)).startOfDay
            let span = max(1, Double(from.days(to: .now)))
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle("Seit wann du was nutzt")
                ForEach(running) { i in
                    HStack(spacing: 10) {
                        Text(i.name).font(T.font(13)).lineLimit(1).frame(width: 96, alignment: .leading)
                        GeometryReader { g in
                            let x = g.size.width * Double(from.days(to: i.startDate)) / span
                            Rectangle().fill(i.id == product?.id ? T.ink : Color(hex: "#B9B9B4"))
                                .frame(width: max(4, g.size.width - x)).offset(x: min(x, g.size.width - 4))
                        }
                        .frame(height: 12)
                        Text(Fmt.short(i.startDate)).font(T.font(12)).foregroundStyle(T.muted).frame(width: 58, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func run(_ p: Item, replacing old: Review?) async {
        guard let b = before, let a = after else { return }
        guard b.date < a.date else { error = "Das Vorher-Foto muss älter sein als das Nachher-Foto."; return }
        busy = true; error = nil
        defer { busy = false }
        do {
            let r = try await FaceReview.run(product: p, before: b, after: a, items: items, checks: checks)
            if let old { ctx.delete(old) }
            ctx.insert(Review(itemID: p.id, beforeID: b.id, afterID: a.id, result: r))
            try ctx.save()
        } catch { self.error = error.localizedDescription }
    }
}

struct ReviewCard: View {
    let result: ReviewResult

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(result.headline).font(T.font(24, .medium)).tracking(-0.3)
            Text(result.text).font(T.font(14)).padding(.top, 6).padding(.bottom, 14)
            if result.comparable {
                row("Rötung", word(result.rednessTrend))
                row("Unreinheiten", "\(Int(result.before.blemishes)) → \(Int(result.after.blemishes))")
                row("Trockenheit", word(result.drynessTrend))
                row("Glanz", word(result.shineTrend))
            }
            if result.due > 0 { row("Angewendet", "\(result.done) von \(result.due) Mal") }
            Rectangle().fill(Color(hex: "#CFCFCA")).frame(height: 1)
            VStack(alignment: .leading, spacing: 6) {
                Text("Sicherheit: \(result.certainty)").font(T.font(14, .semibold))
                ForEach(result.caveats, id: \.self) { Text($0).font(T.font(14)) }
                if result.caveats.isEmpty { Text("Zwei Fotos bleiben ein Hinweis, kein Beweis.").font(T.font(14)) }
            }
            .padding(.top, 12)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func word(_ t: ReviewResult.Trend) -> String { t == .better ? "Weniger" : t == .worse ? "Mehr" : "Unverändert" }

    private func row(_ a: String, _ b: String) -> some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color(hex: "#CFCFCA")).frame(height: 1)
            HStack { Text(a); Spacer(); Text(b).font(T.font(14, .semibold)) }.font(T.font(14)).padding(.vertical, 10)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Zwei Fotos nebeneinander, Datum darunter umschaltbar.
struct ShotCompare: View {
    let shots: [Shot]
    let before: Shot?
    let after: Shot?
    @Binding var beforeID: String?
    @Binding var afterID: String?
    var caption: (Shot) -> String = { _ in "" }

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            side(before, $beforeID)
            side(after, $afterID)
        }
    }

    private func side(_ s: Shot?, _ id: Binding<String?>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            PhotoBox(file: s?.file).aspectRatio(3 / 4, contentMode: .fit)
                .accessibilityLabel(s.map { "Foto vom \(Fmt.long($0.date))" } ?? "Kein Foto")
            Menu {
                ForEach(shots.reversed()) { x in Button(Fmt.long(x.date)) { id.wrappedValue = x.id } }
            } label: {
                HStack(spacing: 5) {
                    Text(s.map { Fmt.long($0.date) } ?? "–").font(T.font(13, .semibold))
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                }
                .foregroundStyle(T.ink).frame(minHeight: 36)
            }
            if let s, !caption(s).isEmpty { Text(caption(s)).font(T.font(12)).foregroundStyle(T.muted) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ShotStrip: View {
    let shots: [Shot]
    @Environment(\.modelContext) private var ctx
    @State private var doomed: Shot?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Alle Fotos")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(shots.reversed()) { s in
                        VStack(alignment: .leading, spacing: 4) {
                            PhotoBox(file: s.file).frame(width: 72, height: 96)
                            Text(Fmt.short(s.date)).font(T.font(11)).foregroundStyle(T.muted)
                        }
                        .contextMenu { Button("Löschen", systemImage: "trash", role: .destructive) { doomed = s } }
                        .accessibilityElement(children: .combine)
                        .accessibilityAction(named: "Löschen") { doomed = s }
                    }
                }
            }
        }
        .confirmationDialog("Foto endgültig löschen?", isPresented: Binding(get: { doomed != nil }, set: { if !$0 { doomed = nil } }), titleVisibility: .visible) {
            Button("Löschen", role: .destructive) {
                guard let s = doomed else { return }
                PhotoStore.delete(s.file)
                ctx.delete(s)
                try? ctx.save()
                doomed = nil
            }
        }
    }
}
