import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Item.order) private var items: [Item]
    @Query private var shots: [Shot]
    @State private var confirmFaces = false
    @ObservedObject private var health = Health.shared
    @AppStorage("healthOn") private var healthOn = false
    @AppStorage("vitalsOn") private var vitalsOn = false
    @AppStorage("coachOK") private var coachOK = false
    @ObservedObject private var vitals = VitalsStore.shared
    @ObservedObject private var google = GoogleHealth.shared
    @State private var fitbit = false
    @State private var sportNote: String?
    @AppStorage("workoutsToHealth") private var toHealth = false
    @AppStorage("medsVisible") private var medsVisible = false
    @AppStorage("coachLabs") private var coachLabs = false
    @AppStorage("remindersOn") private var remindersOn = false
    @AppStorage("askAfterMeal") private var askAfterMeal = false
    @AppStorage("visionModel") private var vision = ""
    @AppStorage("textModel") private var textModel = ""
    @State private var key = ""
    @State private var status: String?
    @State private var testing = false
    @State private var denied = false
    @State private var editing: Item?

    var body: some View {
        SheetFrame(title: "Einstellungen") {
            ai
            Hairline()
            reminders
            Hairline()
            VStack(alignment: .leading, spacing: 16) { SectionTitle("Über dich"); ProfileFields() }
            Hairline()
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("Gesundheitsdaten")
                Text(healthOn ? "Die Waage ist über Apple Health verbunden." : "Die Renpho-App gibt Gewicht und Körperfett an Apple Health weiter, Routine liest sie dort aus.").font(T.font(14)).foregroundStyle(T.muted)
                Button(healthOn ? "Waage jetzt abgleichen" : "Waage verbinden") { Task { await health.connect(ctx) } }.buttonStyle(OutlineButton())
                if let m = health.message { Text(m).font(T.font(14)) }
                Text(vitalsOn ? "Schritte, Energie, Schlaf und Puls kommen aus Apple Health." : "Schritte, Energie, Schlaf und Puls sind noch nicht freigegeben.").font(T.font(14)).foregroundStyle(T.muted).padding(.top, 8)
                Button(vitalsOn ? "Jetzt abgleichen" : "Schritte und Schlaf freigeben") { Task { await vitals.connectHealth() } }.buttonStyle(OutlineButton())
                Toggle(isOn: Binding(get: { toHealth }, set: { v in
                    if v { Task { sportNote = await WorkoutHealth.shared.enable(ctx) } } else { WorkoutHealth.shared.disable(); sportNote = nil }
                })) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Trainings an Apple Health geben").font(T.font(14, .semibold))
                        Text("Ab heute, mit Dauer und geschätzten Kalorien").font(T.font(14)).foregroundStyle(T.muted)
                    }
                }
                .padding(.vertical, 8)
                if let sportNote { Text(sportNote).font(T.font(14)) }
                Button(google.connected ? "Fitbit-Verbindung verwalten" : "Fitbit direkt verbinden (HRV)") { fitbit = true }.buttonStyle(OutlineButton())
                if let m = vitals.message { Text(m).font(T.font(14)) }
            }
            Hairline()
            Toggle(isOn: $medsVisible) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Medikamente mit Namen zeigen").font(T.font(14, .semibold))
                    Text("Gilt für Widget und Erinnerungen. Sonst steht dort nur „Medikament“.").font(T.font(14)).foregroundStyle(T.muted)
                }
            }
            Toggle(isOn: $coachLabs) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Coach darf Blutwerte und Medikamente nutzen").font(T.font(14, .semibold))
                    Text("Nur dann gehen sie bei einer Frage an Groq").font(T.font(14)).foregroundStyle(T.muted)
                }
            }
            Hairline()
            VStack(alignment: .leading, spacing: 0) {
                SectionTitle("Alle Einträge").padding(.bottom, 8)
                ForEach(items) { i in
                    Button { editing = i } label: {
                        HStack(spacing: 16) {
                            ItemSymbol(item: i).frame(width: 32, height: 32).padding(4).well()
                            Text(i.name)
                            Spacer()
                            Text(i.endDate == nil ? i.slots.map(\.title).joined(separator: ", ") : "Pausiert").font(T.font(14)).foregroundStyle(T.muted)
                        }
                        .frame(minHeight: 48).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            Hairline()
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("Deine Daten")
                Text("Fotos und Einträge liegen nur auf diesem iPhone und, falls eingeschaltet, in deinem iCloud-Backup. An Groq geht nur das Foto, der Text oder die Sprachaufnahme, die du gerade auswerten lässt, außerdem die Namen deiner Lebensmittel für die Mikronährstoffe und deine Werte, wenn du den Coach fragst. Beim Scannen geht nur die Barcode-Nummer an Open Food Facts. Laborbefunde liest das iPhone selbst, sie werden nicht verschickt. Wenn du die App löschst, sind die Daten weg.").font(T.font(14)).foregroundStyle(T.muted)
                if !faces.isEmpty {
                    Button("\(faces.count) alte Gesichtsfotos löschen", role: .destructive) { confirmFaces = true }
                        .font(T.font(14)).foregroundStyle(T.danger).frame(minHeight: 48)
                        .confirmationDialog("Alte Gesichtsfotos endgültig löschen?", isPresented: $confirmFaces, titleVisibility: .visible) {
                            Button("Löschen", role: .destructive) {
                                faces.forEach { PhotoStore.delete($0.file); ctx.delete($0) }
                                try? ctx.save()
                            }
                        }
                }
                Text("Nährwerte: Max Rubner-Institut (2025): Bundeslebensmittelschlüssel (BLS), Version 4.0, Karlsruhe, DOI 10.25826/Data20251217-134202-0, CC BY 4.0, gekürzt und umgerechnet. Produkte: Open Food Facts, ODbL.").font(T.font(12)).foregroundStyle(T.muted)
                Text("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "–")").font(T.font(12)).foregroundStyle(T.muted)
            }
        }
        .onAppear { key = AIConfig.key }
        .onDisappear { Reminders.reschedule(ctx) }
        .sheet(isPresented: $fitbit) { FitbitSetup() }
        .sheet(item: $editing) { ProductEditor(item: $0) }
    }

    private var faces: [Shot] { shots.filter { $0.kindRaw == ShotKind.face.rawValue } }

    private var ai: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionTitle("KI (Groq)")
            SecureField("gsk_…", text: $key).font(T.font(16)).textInputAutocapitalization(.never).autocorrectionDisabled()
                .padding(.horizontal, 16).frame(minHeight: 56).well()
                .accessibilityLabel("Groq-Key")
            Button { Task { await test() } } label: { if testing { ProgressView() } else { Text("Speichern und testen") } }
                .buttonStyle(OutlineButton()).disabled(testing)
            if let status { Text(status).font(T.font(14)) }
            Link("Kostenlosen Key anlegen", destination: URL(string: "https://console.groq.com/keys")!).font(T.font(14)).underline()
            Toggle(isOn: $coachOK) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Coach darf meine Werte nutzen").font(T.font(14, .semibold))
                    Text("Bei jeder Frage geht eine Zusammenfassung an Groq").font(T.font(14)).foregroundStyle(T.muted)
                }
            }
            DisclosureGroup("Modelle") {
                VStack(spacing: 16) {
                    LineField(label: "Für Fotos", text: $vision, hint: AIConfig.defaultVision)
                    LineField(label: "Für Text", text: $textModel, hint: AIConfig.defaultText)
                }
                .textInputAutocapitalization(.never).autocorrectionDisabled().padding(.top, 8)
            }
            .font(T.font(14))
        }
    }

    private var reminders: some View {
        VStack(alignment: .leading, spacing: 16) {
            Toggle(isOn: Binding(get: { remindersOn }, set: { on in
                if on { Task { denied = !(await Reminders.enable()) } } else { Reminders.disable() }
            })) { Text("Erinnerungen").font(T.font(14, .semibold)) }
            if denied { ErrorNote(text: "Mitteilungen sind für Routine ausgeschaltet. Erlaube sie in den iPhone-Einstellungen.") }
            if remindersOn {
                ForEach(Slot.allCases) { s in
                    DatePicker(s.title, selection: time(s), displayedComponents: .hourAndMinute).font(T.font(14)).environment(\.locale, Fmt.de)
                }
                Text("Du wirst nur an das erinnert, was noch offen ist.").font(T.font(14)).foregroundStyle(T.muted)
            }
            Toggle(isOn: Binding(get: { askAfterMeal }, set: { on in
                askAfterMeal = on
                if on { Task { let ok = await Reminders.allow(); denied = !ok; askAfterMeal = ok } }
            })) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Nach dem Essen nachfragen").font(T.font(14, .semibold))
                    Text("Eine Stunde nach jeder Mahlzeit: Wie geht es dir?").font(T.font(14)).foregroundStyle(T.muted)
                }
            }
        }
    }

    private func time(_ s: Slot) -> Binding<Date> {
        Binding(get: {
            let m = Reminders.minutes(s)
            return Calendar.app.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: .now) ?? .now
        }, set: { d in
            let c = Calendar.app.dateComponents([.hour, .minute], from: d)
            Reminders.setMinutes((c.hour ?? 0) * 60 + (c.minute ?? 0), s)
        })
    }

    private func test() async {
        testing = true; status = nil
        defer { testing = false }
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Keychain.set(k, for: "groq") else { status = "Der Key konnte nicht gespeichert werden."; return }
        guard !k.isEmpty else { status = "Key entfernt."; return }
        do {
            _ = try await Groq.text(system: "Antworte nur mit OK.", prompt: "Test")
            status = "Gespeichert, die Verbindung funktioniert."
        } catch { status = "Gespeichert, aber: \(error.localizedDescription)" }
    }
}
