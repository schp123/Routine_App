import SwiftUI
import SwiftData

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
