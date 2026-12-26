import SwiftUI
import SwiftData

struct MealStart: Identifiable {
    let id = UUID()
    var title: String
    var day: Date
    var due: String?
    var meal: Meal?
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
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Headline("Essen")
                    Spacer()
                    Button("Mahlzeit erfassen") { editor = MealStart(title: suggestion, day: day) }.buttonStyle(SmallButton())
                }
                HStack {
                    Button { day = day.adding(days: -1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }.accessibilityLabel("Vorheriger Tag")
                    Spacer()
                    Text(Calendar.app.isDateInToday(day) ? "Heute" : Fmt.day(day)).font(T.font(14))
                    Spacer()
                    Button { day = day.adding(days: 1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                        .accessibilityLabel("Nächster Tag").disabled(Calendar.app.isDateInToday(day)).opacity(Calendar.app.isDateInToday(day) ? 0.3 : 1)
                }
                MacroRow(macros: sum)
                if list.isEmpty { Text("Noch nichts erfasst. Mach ein Foto vom Teller oder sag einfach, was du gegessen hast.").foregroundStyle(T.muted) }
                ForEach(list) { m in row(m) }
            }
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 24)
        }
        .sheet(item: $editor) { MealEditor(start: $0) }
        .onAppear {
            if ProcessInfo.processInfo.arguments.contains("-neu") { editor = MealStart(title: "Abendessen", day: .now) }
            if ProcessInfo.processInfo.arguments.contains("-meal"), let m = meals.first { editor = MealStart(title: m.title, day: m.date, meal: m) }
        }
        .sheet(item: $feelFor) { FeelEditor(day: $0.date, preselected: $0.id) }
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
        return VStack(alignment: .leading, spacing: 10) {
            Hairline()
            Button { editor = MealStart(title: m.title, day: m.date, meal: m) } label: {
                HStack(alignment: .top, spacing: 14) {
                    if m.photoFile != nil { PhotoBox(file: m.photoFile).frame(width: 76, height: 76) }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(m.title).font(T.font(16, .medium))
                        Text(m.foods.map(\.name).joined(separator: ", ")).font(T.font(13)).foregroundStyle(T.muted).lineLimit(2)
                        Text("\(Fmt.int(x.kcal)) kcal, \(Fmt.int(x.protein)) g Eiweiß").font(T.font(13))
                        if let r = m.foods.rating { GradeLabel(rating: r).padding(.top, 3) }
                    }
                    Spacer(minLength: 0)
                }
                .multilineTextAlignment(.leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            HStack {
                if !states.isEmpty {
                    Text("Danach: " + states.map { ([$0.levelTitle] + $0.states).joined(separator: ", ") }.joined(separator: "; ")).font(T.font(13)).foregroundStyle(T.muted)
                    Spacer()
                }
                Button(states.isEmpty ? "Wie ging es dir danach?" : "Ergänzen") { feelFor = m }.font(T.font(13)).underline().frame(minHeight: 44)
            }
        }
    }
}

struct MacroRow: View {
    let macros: Macros
    var body: some View {
        HStack(alignment: .top) {
            cell(Fmt.int(macros.kcal), "kcal")
            cell("\(Fmt.int(macros.protein)) g", "Eiweiß")
            cell("\(Fmt.int(macros.carbs)) g", "Kohlenhydr.")
            cell("\(Fmt.int(macros.fat)) g", "Fett")
        }
    }
    private func cell(_ a: String, _ b: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(a).font(T.font(22, .medium)).lineLimit(1).minimumScaleFactor(0.7)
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

    var body: some View {
        SheetFrame(title: start.meal == nil ? "Mahlzeit" : "Bearbeiten") {
            LineField(label: "Name", text: $title)
            if let photo {
                T.photo.frame(height: 210).overlay { Image(uiImage: photo).resizable().scaledToFill() }.clipped()
            }
            PhotoSource(cameraTitle: photo == nil ? "Teller fotografieren" : "Neu fotografieren") { img in
                photo = img
                let w = trimmed
                run { try await Recognize.meal(img, words: w) }
            }
            .disabled(busy || speaking)
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(photo == nil ? "Oder beschreiben" : "Etwas dazu sagen")
                VoiceButton(title: "Einsprechen", onText: { t in
                    words = trimmed.isEmpty ? t : trimmed + " " + t
                    describe()
                }, error: $error, active: $speaking)
                .disabled(busy)
                TextField("z. B. 2 Eier und eine Scheibe Toast mit Butter", text: $words, axis: .vertical)
                    .lineLimit(2...6).padding(12).overlay(Rectangle().stroke(Color(hex: "#7A7A76"), lineWidth: 1))
                    .accessibilityLabel("Beschreibung")
                Button("Aus Text berechnen", action: describe)
                    .buttonStyle(OutlineButton()).disabled(busy || speaking || trimmed.isEmpty)
            }
            if busy { HStack(spacing: 10) { ProgressView(); Text("KI schätzt die Mengen").foregroundStyle(T.muted) } }
            if let error { ErrorNote(text: error) }
            if !foods.isEmpty {
                MacroRow(macros: Macros(foods))
                if let r = foods.rating {
                    VStack(alignment: .leading, spacing: 8) {
                        GradeLabel(rating: r)
                        Text("Nitrosamine und Acrolein sieht man auf keinem Foto. Bewertet wird, ob sie bei dieser Zubereitung typisch sind. Stimmt etwas nicht, tippe auf das Ampelsymbol beim Lebensmittel.")
                            .font(T.font(12)).foregroundStyle(T.muted)
                    }
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading).background(T.tile)
                }
                VStack(alignment: .leading, spacing: 0) {
                    SectionTitle("Erkannt")
                    Text("Die Mengen sind geschätzt. Passe sie an, wenn etwas nicht stimmt.").font(T.font(13)).foregroundStyle(T.muted).padding(.bottom, 10)
                    ForEach($foods) { $f in foodRow($f) }
                }
            }
            if start.meal != nil {
                Button("Mahlzeit löschen", role: .destructive) { confirmDelete = true }.font(T.font(14)).foregroundStyle(Color(hex: "#9A2B1E")).frame(minHeight: 44)
            }
        } footer: {
            Button("Mahlzeit speichern", action: save).buttonStyle(PrimaryButton())
                .disabled(busy || speaking || title.trimmingCharacters(in: .whitespaces).isEmpty || (foods.isEmpty && photo == nil))
        }
        .interactiveDismissDisabled(busy || speaking)
        .onAppear(perform: load)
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
                } label: {
                    Image(systemName: f.wrappedValue.rating?.grade.symbol ?? "circle").font(.system(size: 15))
                        .foregroundStyle(f.wrappedValue.rating?.grade.color ?? T.muted).frame(width: 34, height: 48, alignment: .leading)
                }
                .accessibilityLabel("Bewertung \(f.wrappedValue.name): \(f.wrappedValue.rating?.grade.title ?? "keine")")
                TextField("Lebensmittel", text: f.name).font(T.font(15))
                Button { f.wrappedValue.grams = max(0, f.wrappedValue.grams - 10) } label: { Image(systemName: "minus").frame(width: 44, height: 48) }
                    .accessibilityLabel("\(f.wrappedValue.name): weniger")
                Text("\(Fmt.int(f.wrappedValue.grams)) g").font(T.font(15, .medium)).frame(width: 62)
                Button { f.wrappedValue.grams += 10 } label: { Image(systemName: "plus").frame(width: 44, height: 48) }
                    .accessibilityLabel("\(f.wrappedValue.name): mehr")
                Button { let id = f.wrappedValue.id; foods.removeAll { $0.id == id } } label: { Image(systemName: "xmark").font(.system(size: 12)).foregroundStyle(T.muted).frame(width: 36, height: 48) }
                    .accessibilityLabel("\(f.wrappedValue.name) entfernen")
            }
            .buttonStyle(.plain)
        }
    }

    private func flag(_ b: Binding<Bool?>) -> Binding<Bool> {
        Binding(get: { b.wrappedValue ?? false }, set: { b.wrappedValue = $0 })
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        title = start.title
        if let m = start.meal { foods = m.foods; photo = PhotoStore.load(m.photoFile) }
    }

    private func run(_ job: @escaping () async throws -> [Food]) {
        busy = true; error = nil
        Task {
            defer { busy = false }
            do { foods = try await job() } catch { self.error = error.localizedDescription }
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
                else { completeByName() }
                if today { Reminders.askAfterMeal(title) }
            }
            dismiss()
        } catch { self.error = error.localizedDescription }
    }

    /// Vom Reiter „Essen“ aus: hakt den gleichnamigen Eintrag der Routine mit ab.
    private func completeByName() {
        let items = (try? ctx.fetch(FetchDescriptor<Item>())) ?? []
        guard let d = RoutineLogic.due(items, on: start.day).first(where: { $0.item.kind == .meal && $0.item.name == title }) else { return }
        RoutineLogic.completeFirst(.meal, preferred: d.id, day: start.day, in: ctx)
    }
}
