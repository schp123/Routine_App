import SwiftUI
import SwiftData

struct MealStart: Identifiable {
    let id = UUID()
    var title: String
    var day: Date
    var due: String?
    var meal: Meal?
    enum Mode { case scan, search }
    /// Öffnet direkt Barcode oder Suche.
    var mode: Mode?
}

struct FoodView: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Meal.date) private var meals: [Meal]
    @Query private var feels: [Feel]
    @State private var day = Date()
    @State private var editor: MealStart?
    @State private var feelFor: Meal?

    var body: some View {
        let list = meals.filter { Calendar.app.isDate($0.date, inSameDayAs: day) }
        let sum = list.reduce(Macros()) { $0 + Macros($1.foods) }
        let photo = list.last { $0.photoFile != nil && PhotoStore.load($0.photoFile) != nil }?.photoFile
        HeroPage {
            hero(sum, count: list.count, onPhoto: photo != nil)
        } backdrop: {
            if let photo, let img = PhotoStore.load(photo) {
                Color.clear.overlay { Image(uiImage: img).resizable().scaledToFill() }.clipped()
                    .overlay(alignment: .top) { LinearGradient(colors: [.white.opacity(0.72), .white.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 296) }
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0.86), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                    .accessibilityHidden(true)
            } else { Room(ground: 192) }
        } content: {
            Card { MacroRow(macros: sum, showKcal: false) }
            QuickFood(day: day, meals: meals, suggestion: suggestion) { editor = $0 }
            NutrientCard(day: day, meals: meals)
            if list.isEmpty { Card { Text("Noch nichts erfasst. Mach ein Foto vom Teller oder sag einfach, was du gegessen hast.").font(T.font(16)) } }
            ForEach(list.reversed()) { m in Card { row(m) } }
            CoachCard(area: .food)
        }
        .sheet(item: $editor) { MealEditor(start: $0) }
        .onAppear {
            if ProcessInfo.processInfo.arguments.contains("-neu") { editor = MealStart(title: "Abendessen", day: .now) }
            if ProcessInfo.processInfo.arguments.contains("-suche") { editor = MealStart(title: "Abendessen", day: .now, mode: .search) }
            if ProcessInfo.processInfo.arguments.contains("-barcode") { editor = MealStart(title: "Abendessen", day: .now, mode: .scan) }
            if ProcessInfo.processInfo.arguments.contains("-meal"), let m = meals.first { editor = MealStart(title: m.title, day: m.date, meal: m) }
        }
        .sheet(item: $feelFor) { FeelEditor(day: $0.date, preselected: $0.id) }
    }

    private func hero(_ sum: Macros, count: Int, onPhoto: Bool) -> some View {
        let today = Calendar.app.isDateInToday(day)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(today ? "Essen, heute" : "Essen, \(Fmt.long(day))").font(T.font(16)).lineLimit(1).minimumScaleFactor(0.8)
                    .modifier(PhotoLabel(on: onPhoto))
                Spacer()
                GlassIcon(symbol: "chevron.left", label: "Vorheriger Tag") { day = day.adding(days: -1) }
                if !today { GlassIcon(symbol: "chevron.right", label: "Nächster Tag") { day = day.adding(days: 1) } }
            }
            .padding(.bottom, 24)
            if onPhoto { Spacer(minLength: 16) }
            VStack(alignment: .leading, spacing: onPhoto ? 16 : 0) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(Fmt.int(sum.kcal)).font(T.font(56, .medium)).tracking(-2).contentTransition(.numericText())
                    Text("kcal").font(T.font(20))
                }
                .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                if !onPhoto { Text(count == 1 ? "1 Mahlzeit" : "\(count) Mahlzeiten").font(T.font(16)) }
                if onPhoto { Button("Mahlzeit erfassen") { editor = MealStart(title: suggestion, day: day) }.buttonStyle(PrimaryButton()) }
            }
            .modifier(PhotoPanel(on: onPhoto))
            if !onPhoto {
                Spacer(minLength: 16)
                HStack(alignment: .bottom) {
                    Button("Mahlzeit erfassen") { editor = MealStart(title: suggestion, day: day) }.buttonStyle(PrimaryButton(wide: false)).fixedSize()
                    Spacer(minLength: 0)
                    Standing(height: 184, foot: 0.025) { ActivitySymbol(kind: .meal) }.padding(.bottom, 24)
                }
            }
        }
    }

    private var suggestion: String {
        switch Calendar.app.component(.hour, from: .now) {
        case 4..<11: "Frühstück"
        case 11..<15: "Mittagessen"
        case 17..<23: "Abendessen"
        default: "Snack"
        }
    }

    private func row(_ m: Meal) -> some View {
        let x = Macros(m.foods)
        let states = feels.filter { $0.mealID == m.id }
        return VStack(alignment: .leading, spacing: 8) {
            Button { editor = MealStart(title: m.title, day: m.date, meal: m) } label: {
                HStack(alignment: .top, spacing: 16) {
                    if m.photoFile != nil { PhotoBox(file: m.photoFile).frame(width: 80, height: 80) }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(m.title).font(T.font(20, .medium)).tracking(-0.2)
                        Text(m.foods.map(\.name).joined(separator: ", ")).font(T.font(14)).foregroundStyle(T.muted).lineLimit(2)
                        Text("\(Fmt.int(x.kcal)) kcal, \(Fmt.int(x.protein)) g Eiweiß").font(T.font(14))
                        if let r = m.foods.rating { GradeLabel(rating: r).padding(.top, 4) }
                    }
                    Spacer(minLength: 0)
                }
                .multilineTextAlignment(.leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            HStack {
                Button { m.favorite.toggle(); try? ctx.save() } label: { Image(systemName: m.favorite ? "star.fill" : "star").font(.system(size: 16)).frame(width: 32, height: 48, alignment: .leading).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel(m.favorite ? "Favorit entfernen" : "Als Favorit merken")
                if !states.isEmpty {
                    Text("Danach: " + states.map { ([$0.levelTitle] + $0.states).joined(separator: ", ") }.joined(separator: "; ")).font(T.font(14)).foregroundStyle(T.muted)
                    Spacer()
                }
                Button(states.isEmpty ? "Wie ging es dir danach?" : "Ergänzen") { feelFor = m }.font(T.font(14)).underline().frame(minHeight: 48)
            }
        }
    }
}

/// Über einem Foto braucht der Text eine Glasfläche, im hellen Raum nicht.
private struct PhotoPanel: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View { if on { content.padding(16).frame(maxWidth: .infinity, alignment: .leading).glass() } else { content } }
}

private struct PhotoLabel: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View { if on { content.padding(.horizontal, 16).frame(minHeight: 48).glassCapsule() } else { content } }
}

struct MacroRow: View {
    let macros: Macros
    var showKcal = true
    var body: some View {
        HStack(alignment: .top) {
            if showKcal { cell(Fmt.int(macros.kcal), "kcal") }
            cell("\(Fmt.int(macros.protein)) g", "Eiweiß")
            cell("\(Fmt.int(macros.carbs)) g", showKcal ? "Kohlenhydr." : "Kohlenhydrate")
            cell("\(Fmt.int(macros.fat)) g", "Fett")
        }
    }
    private func cell(_ a: String, _ b: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(a).font(T.font(24, .medium)).lineLimit(1).minimumScaleFactor(0.7)
            Text(b).font(T.font(12)).foregroundStyle(T.muted).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct MealEditor: View {
    let start: MealStart
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var photo: UIImage?
    @State private var words = ""
    @State private var foods: [Food] = []
    @State private var busy = false
    @State private var error: String?
    @State private var loaded = false
    @State private var confirmDelete = false
    @State private var speaking = false
    @State private var scanning = false
    @State private var searching = false
    @State private var remap: Food?
    @State private var bls: BLS?

    var body: some View {
        SheetFrame(title: start.meal == nil ? "Mahlzeit" : "Bearbeiten") {
            LineField(label: "Name", text: $title)
            if let photo {
                T.photo.frame(height: 208).overlay { Image(uiImage: photo).resizable().scaledToFill() }.rounded()
            }
            PhotoSource(cameraTitle: photo == nil ? "Teller fotografieren" : "Neu fotografieren") { img in
                photo = img
                let w = trimmed
                run { try await Recognize.meal(img, words: w) }
            }
            .disabled(busy || speaking)
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(photo == nil ? "Oder beschreiben" : "Etwas dazu sagen")
                VoiceButton(title: "Einsprechen", onText: { t in
                    words = trimmed.isEmpty ? t : trimmed + " " + t
                    describe()
                }, error: $error, active: $speaking)
                .disabled(busy)
                TextField("z. B. 2 Eier und eine Scheibe Toast mit Butter", text: $words, axis: .vertical)
                    .lineLimit(2...6).padding(16).well()
                    .accessibilityLabel("Beschreibung")
                Button("Aus Text berechnen", action: describe)
                    .buttonStyle(OutlineButton()).disabled(busy || speaking || trimmed.isEmpty)
            }
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("Oder einzeln hinzufügen")
                HStack(spacing: 8) {
                    Button("Barcode scannen") { scanning = true }.buttonStyle(OutlineButton())
                    Button("Suchen") { searching = true }.buttonStyle(OutlineButton())
                }
                .disabled(busy || speaking)
            }
            if busy { HStack(spacing: 8) { ProgressView(); Text("KI schätzt die Mengen").foregroundStyle(T.muted) } }
            if let error { ErrorNote(text: error) }
            if !foods.isEmpty {
                MacroRow(macros: Macros(foods))
                if let r = foods.rating {
                    VStack(alignment: .leading, spacing: 8) {
                        GradeLabel(rating: r)
                        Text("Nitrosamine und Acrolein sieht man auf keinem Foto. Bewertet wird, ob sie bei dieser Zubereitung typisch sind. Stimmt etwas nicht, tippe auf das Ampelsymbol beim Lebensmittel.")
                            .font(T.font(12)).foregroundStyle(T.muted)
                    }
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading).well()
                }
                VStack(alignment: .leading, spacing: 0) {
                    SectionTitle("Lebensmittel")
                    Text("Mengen vom Foto sind geschätzt. Tippe auf die Zahl, um sie zu ändern.").font(T.font(14)).foregroundStyle(T.muted).padding(.bottom, 8)
                    ForEach($foods) { $f in foodRow($f) }
                }
            }
            if start.meal != nil {
                Button("Mahlzeit löschen", role: .destructive) { confirmDelete = true }.font(T.font(14)).foregroundStyle(T.danger).frame(minHeight: 48)
            }
        } footer: {
            Button("Mahlzeit speichern", action: save).buttonStyle(PrimaryButton())
                .disabled(busy || speaking || title.trimmingCharacters(in: .whitespaces).isEmpty || (foods.isEmpty && photo == nil))
        }
        .interactiveDismissDisabled(busy || speaking)
        .onAppear(perform: load)
        .task { bls = await BLS.ready() }
        .sheet(isPresented: $scanning) { BarcodeSheet { foods.append($0) } }
        .sheet(isPresented: $searching) { FoodSearch { foods.append($0.food()) } }
        .sheet(item: $remap) { f in
            FoodSearch(title: "Anders zuordnen", query: f.name) { hit in
                guard let i = foods.firstIndex(where: { $0.id == f.id }) else { return }
                let new = hit.food(grams: f.grams)
                foods[i].kcal = new.kcal; foods[i].protein = new.protein; foods[i].carbs = new.carbs; foods[i].fat = new.fat
                foods[i].micros = new.micros; foods[i].microName = foods[i].name; foods[i].source = new.source
            }
        }
        .confirmationDialog("Mahlzeit löschen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) {
                guard let m = start.meal else { return }
                dismiss()
                PhotoStore.delete(m.photoFile)
                ctx.delete(m)
                try? ctx.save()
            }
        }
    }

    private var trimmed: String { words.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func describe() {
        let t = trimmed, img = photo
        guard !t.isEmpty else { return }
        run { if let img { try await Recognize.meal(img, words: t) } else { try await Recognize.meal(text: t) } }
    }

    private func foodRow(_ f: Binding<Food>) -> some View {
        VStack(spacing: 0) {
            Hairline()
            HStack(spacing: 0) {
                Menu {
                    Toggle("Nitrosamine möglich", isOn: flag(f.nitrosamines))
                    Toggle("Acrolein möglich", isOn: flag(f.acrolein))
                    Toggle("Stark verarbeitet", isOn: flag(f.processed))
                    Button("Anders zuordnen") { remap = f.wrappedValue }
                } label: {
                    Image(systemName: f.wrappedValue.rating?.grade.symbol ?? "circle").font(.system(size: 15))
                        .foregroundStyle(f.wrappedValue.rating?.grade.color ?? T.muted).frame(width: 32, height: 48, alignment: .leading)
                }
                .accessibilityLabel("Bewertung \(f.wrappedValue.name): \(f.wrappedValue.rating?.grade.title ?? "keine")")
                VStack(alignment: .leading, spacing: 0) {
                    TextField("Lebensmittel", text: f.name).font(T.font(16))
                    if let o = origin(f.wrappedValue) { Text(o).font(T.font(12)).foregroundStyle(T.muted).lineLimit(1) }
                }
                .frame(minHeight: 56)
                Button { f.wrappedValue.grams = max(0, f.wrappedValue.grams - 10) } label: { Image(systemName: "minus").frame(width: 48, height: 48) }
                    .accessibilityLabel("\(f.wrappedValue.name): weniger")
                GramField(grams: f.grams, name: f.wrappedValue.name)
                Button { f.wrappedValue.grams += 10 } label: { Image(systemName: "plus").frame(width: 48, height: 48) }
                    .accessibilityLabel("\(f.wrappedValue.name): mehr")
                Button { let id = f.wrappedValue.id; foods.removeAll { $0.id == id } } label: { Image(systemName: "xmark").font(.system(size: 12)).foregroundStyle(T.muted).frame(width: 40, height: 48) }
                    .accessibilityLabel("\(f.wrappedValue.name) entfernen")
            }
            .buttonStyle(.plain)
        }
    }

    private func origin(_ f: Food) -> String? {
        if f.source?.hasPrefix("off:") == true { return "Vom Barcode" }
        if let c = f.blsCode { return bls?.food(code: c).map { $0.name == f.name ? "Datenbank" : "Datenbank: \($0.name)" } }
        return f.source == "ki" ? "Geschätzt" : nil
    }

    private func flag(_ b: Binding<Bool?>) -> Binding<Bool> {
        Binding(get: { b.wrappedValue ?? false }, set: { b.wrappedValue = $0 })
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        title = start.title
        if let m = start.meal { foods = m.foods; photo = PhotoStore.load(m.photoFile) }
        scanning = start.mode == .scan; searching = start.mode == .search
    }

    private func run(_ job: @escaping () async throws -> [Food]) {
        busy = true; error = nil
        Task {
            defer { busy = false }
            do {
                let new = try await job()
                foods = foods.filter(\.picked) + (await MicroAI.shared.grounded(new))
            } catch { self.error = error.localizedDescription }
        }
    }

    private func save() {
        do {
            if let m = start.meal {
                m.title = title; m.foods = foods
                if let photo, photo !== PhotoStore.load(m.photoFile) {
                    let file = try PhotoStore.save(photo)
                    PhotoStore.delete(m.photoFile)
                    m.photoFile = file
                }
                try ctx.save()
            } else {
                let file = try photo.map { try PhotoStore.save($0) }
                let today = Calendar.app.isDateInToday(start.day)
                let when = today ? Date() : Calendar.app.date(bySettingHour: 12, minute: 0, second: 0, of: start.day) ?? start.day
                ctx.insert(Meal(date: when, title: title, photoFile: file, foods: foods))
                try ctx.save()
                if let due = start.due { RoutineLogic.completeFirst(.meal, preferred: due, day: start.day, in: ctx) }
                else { RoutineLogic.completeMeal(title, day: start.day, in: ctx) }
                if today { Reminders.askAfterMeal(title) }
            }
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

/// Menge in Gramm, direkt eintippbar.
private struct GramField: View {
    @Binding var grams: Double
    let name: String
    @State private var text = ""
    @FocusState private var on: Bool
    var body: some View {
        HStack(spacing: 4) {
            TextField("0", text: $text).keyboardType(.numberPad).multilineTextAlignment(.trailing).focused($on).font(T.font(16, .medium)).accessibilityLabel("\(name), Menge in Gramm")
            Text("g").font(T.font(16, .medium))
        }
        .frame(width: 64, height: 48)
        .onAppear { text = "\(Int(grams))" }
        .onChange(of: text) { _, t in if on { grams = min(Double(t.filter(\.isNumber)) ?? 0, 3000) } }
        .onChange(of: grams) { _, g in if !on { text = "\(Int(g))" } }
        .onChange(of: on) { _, f in if !f { text = "\(Int(grams))" } }
    }
}
