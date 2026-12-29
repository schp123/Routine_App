import Foundation

/// Arzneistoffgruppen, die mit NEMs in Konflikt geraten können. Erkannt am Wirkstoff oder gängigen Handelsnamen.
struct DrugClass: Identifiable {
    let id: String
    let name: String
    let words: [String]

    func isIn(_ i: Item) -> Bool {
        let t = " " + (i.name + " " + i.detail).lowercased() + " "
        return words.contains { w in w.count <= 4 ? t.split { !$0.isLetter && !$0.isNumber }.contains(Substring(w)) : t.contains(w) }
    }

    static let all: [DrugClass] = [
        .init(id: "thyroxin", name: "Schilddrüsenhormon", words: ["thyroxin", "euthyrox", "berlthyrox", "eferox", "thyronajod", "novothyral", "liothyronin"]),
        .init(id: "chinolon", name: "Antibiotikum (Chinolon)", words: ["floxacin", "ciprobay", "tavanic", "avalox"]),
        .init(id: "tetra", name: "Antibiotikum (Tetracyclin)", words: ["cyclin", "zyklin", "doxy"]),
        .init(id: "bisphos", name: "Osteoporosemittel", words: ["dronsäure", "dronat", "fosamax", "actonel", "bonviva"]),
        .init(id: "vka", name: "Gerinnungshemmer (Marcumar)", words: ["phenprocoumon", "marcumar", "falithrom", "warfarin", "coumadin"]),
        .init(id: "doak", name: "Gerinnungshemmer", words: ["apixaban", "eliquis", "rivaroxaban", "xarelto", "edoxaban", "lixiana", "dabigatran", "pradaxa"]),
        .init(id: "platelet", name: "Plättchenhemmer", words: ["ass", "acetylsalicyl", "aspirin", "clopidogrel", "plavix", "prasugrel", "ticagrelor", "brilique"]),
        .init(id: "raas", name: "Blutdruckmittel", words: ["ramipril", "enalapril", "lisinopril", "captopril", "perindopril", "benazepril", "sartan", "entresto", "aliskiren"]),
        .init(id: "ksparing", name: "Kaliumsparendes Mittel", words: ["spironolacton", "eplerenon", "amilorid", "triamteren", "finerenon"]),
        .init(id: "thiazid", name: "Entwässerungsmittel (Thiazid)", words: ["hydrochlorothiazid", "hct", "chlortalidon", "indapamid", "xipamid"]),
        .init(id: "metformin", name: "Metformin", words: ["metformin", "glucophage", "janumet"]),
        .init(id: "ppi", name: "Magensäureblocker", words: ["omeprazol", "pantoprazol", "lansoprazol", "rabeprazol", "pantozol", "nexium", "antramups"]),
        .init(id: "serotonin", name: "Antidepressivum oder Triptan", words: ["citalopram", "cipralex", "sertralin", "zoloft", "fluoxetin", "paroxetin", "fluvoxamin", "venlafaxin", "duloxetin", "cymbalta", "vortioxetin", "moclobemid", "tranylcypromin", "clomipramin", "amitriptylin", "tramadol", "triptan"]),
        .init(id: "pill", name: "Hormonelle Verhütung", words: ["ethinylestradiol", "levonorgestrel", "desogestrel", "dienogest", "drospirenon", "antibabypille", "die pille", "nuvaring", "maxim", "slinda", "cerazette"]),
        .init(id: "statin", name: "Cholesterinsenker (Statin)", words: ["simvastatin", "atorvastatin", "rosuvastatin", "pravastatin", "fluvastatin", "lovastatin", "pitavastatin", "sortis"]),
        .init(id: "immun", name: "Immunsuppressivum", words: ["ciclosporin", "sandimmun", "tacrolimus", "prograf", "sirolimus", "everolimus", "azathioprin", "mycophenol"]),
        .init(id: "digitalis", name: "Herzglykosid", words: ["digoxin", "digitoxin", "digimerck"]),
        .init(id: "hiv", name: "HIV- oder Hepatitis-C-Mittel", words: ["navir", "tegravir", "biktarvy", "epclusa", "maviret"]),
        .init(id: "retinoid", name: "Retinoid", words: ["isotretinoin", "acitretin", "alitretinoin"]),
        .init(id: "levodopa", name: "Levodopa", words: ["levodopa", "madopar", "nacom", "stalevo"]),
        .init(id: "epilepsie", name: "Epilepsiemittel", words: ["carbamazepin", "phenytoin", "phenobarbital", "valpro", "lamotrigin"]),
        .init(id: "sedativ", name: "Beruhigungs- oder Schlafmittel", words: ["zepam", "zolam", "zopiclon", "zolpidem", "tavor", "pregabalin", "lyrica"])]
}

enum DrugCheck {
    private struct Rule {
        let drugs: [String], subs: [String]
        /// Nur ein Problem, wenn beides zur gleichen Tageszeit genommen wird
        var together = false
        let level: Notice.Level
        let text: String
    }

    /// Quellen: Fachinformationen, aponet.de, Pharmazeutische Zeitung, MSD Manual (Stand Dezember 2026). Zur fachlichen Durchsicht gedacht.
    private static let rules: [Rule] = [
        .init(drugs: ["thyroxin"], subs: ["ca", "fe", "mg", "zn"], together: true, level: .warn, text: "Mineralstoffe können das Hormon binden, dann wirkt es schwächer. Am besten 4 Stunden Abstand."),
        .init(drugs: ["thyroxin"], subs: ["ashwagandha"], level: .warn, text: "Ashwagandha kann die Schilddrüsenwerte verändern. Nur nach ärztlicher Rücksprache."),
        .init(drugs: ["thyroxin"], subs: ["i"], level: .info, text: "Ob zusätzliches Jod sinnvoll ist, hängt von der Schilddrüsenerkrankung ab. Bei Hashimoto oder Überfunktion vorher abklären."),
        .init(drugs: ["thyroxin"], subs: ["b7"], level: .warn, text: "Hoch dosiertes Biotin kann TSH und Schilddrüsenwerte verfälschen. Vor der Blutabnahme pausieren und Bescheid sagen."),
        .init(drugs: ["chinolon", "tetra"], subs: ["ca", "fe", "mg", "zn"], together: true, level: .alert, text: "Mineralstoffe binden das Antibiotikum, es kann unwirksam werden. Mindestens 3 Stunden Abstand, am einfachsten während der Behandlung pausieren."),
        .init(drugs: ["bisphos"], subs: ["ca", "fe", "mg", "zn"], together: true, level: .alert, text: "Mineralstoffe verhindern die Aufnahme. Das Osteoporosemittel nüchtern nur mit Leitungswasser nehmen, Mineralstoffe zu einer anderen Tageszeit."),
        .init(drugs: ["levodopa"], subs: ["fe"], together: true, level: .warn, text: "Eisen kann die Aufnahme von Levodopa vermindern. Mindestens 2 Stunden Abstand."),
        .init(drugs: ["vka"], subs: ["k"], level: .alert, text: "Vitamin K hebt die Wirkung auf und verändert den INR. Nur nach ärztlicher Rücksprache."),
        .init(drugs: ["vka", "doak", "platelet"], subs: ["epadha", "e", "curcumin", "ginkgo"], level: .warn, text: "In höherer Dosis kann das die Blutungsneigung verstärken. Mit Arztpraxis oder Apotheke abklären, vor Operationen angeben."),
        .init(drugs: ["vka", "doak", "immun", "digitalis", "hiv", "pill", "statin", "epilepsie", "sedativ"], subs: ["johanniskraut"], level: .alert, text: "Johanniskraut beschleunigt den Abbau vieler Arzneimittel, die Wirkung kann ausbleiben. Nicht zusammen anwenden, ohne das ärztlich abzuklären."),
        .init(drugs: ["serotonin"], subs: ["johanniskraut", "htp"], level: .alert, text: "Zusammen kann zu viel Serotonin entstehen, ein Serotoninsyndrom ist gefährlich. Nicht kombinieren."),
        .init(drugs: ["raas", "ksparing"], subs: ["ka"], level: .alert, text: "Beides erhöht das Kalium im Blut, das kann Herzrhythmusstörungen auslösen. Kalium nur auf ärztliche Anweisung."),
        .init(drugs: ["thiazid"], subs: ["ca", "d"], level: .warn, text: "Thiazide halten Calcium im Körper. Zusammen mit Calcium oder Vitamin D kann der Calciumwert zu hoch werden, kontrollieren lassen."),
        .init(drugs: ["digitalis"], subs: ["ca"], level: .warn, text: "Ein hoher Calciumspiegel verstärkt Nebenwirkungen am Herzen. Calcium nur nach Rücksprache."),
        .init(drugs: ["statin"], subs: ["redrice"], level: .alert, text: "Roter Reis enthält Monacolin K, das wirkt wie ein weiteres Statin. Das Risiko für Muskelschäden steigt."),
        .init(drugs: ["retinoid"], subs: ["a"], level: .alert, text: "Retinoide sind mit Vitamin A verwandt, zusammen droht eine Überdosierung. Nicht kombinieren."),
        .init(drugs: ["immun"], subs: ["ashwagandha"], level: .warn, text: "Ashwagandha kann das Immunsystem beeinflussen. Nicht ohne ärztliche Rücksprache."),
        .init(drugs: ["sedativ"], subs: ["melatonin", "ashwagandha"], level: .warn, text: "Beides macht müde, die Wirkung kann sich verstärken. Danach nicht Auto fahren."),
        .init(drugs: ["chinolon"], subs: ["caf"], level: .info, text: "Ciprofloxacin verlangsamt den Abbau von Koffein. Unruhe und Schlafprobleme sind möglich.")]

    static func active(_ items: [Item]) -> [Item] { items.filter { $0.kind == .medication && $0.endDate == nil } }

    static func run(_ all: [Item]) -> [Notice] {
        let meds = active(all), sups = SupplementCheck.active(all)
        var out: [Notice] = []
        for m in meds {
            let ids = Set(DrugClass.all.filter { $0.isIn(m) }.map(\.id))
            if ids.isEmpty {
                out.append(Notice(id: "rx-unknown-\(m.id)", level: .info, title: "\(m.name): keine Regeln hinterlegt", text: "Zu diesem Medikament kenne ich keine Wechselwirkungen mit NEMs. Das heißt nicht, dass es keine gibt. Trag am besten auch den Wirkstoff ein oder frag in der Apotheke."))
            }
            for r in rules where !ids.isDisjoint(with: r.drugs) {
                for s in sups {
                    guard let sub = r.subs.compactMap({ Substance.byID[$0] }).first(where: { $0.isIn(s) }) else { continue }
                    let shared = m.slots.filter(s.slots.contains)
                    if r.together, shared.isEmpty { continue }
                    let when = r.together ? "Beides ist \(shared[0].title.lowercased()) eingeplant. " : ""
                    out.append(Notice(id: "rx-\(m.id)-\(s.id)-\(sub.id)", level: r.level, title: r.together ? "\(m.name) und \(s.name) trennen" : "\(m.name) und \(s.name)", text: (s.name.localizedCaseInsensitiveContains(sub.name) ? "" : "\(s.name) enthält \(sub.name). ") + "\(when)\(r.text)"))
                }
            }
            if ids.contains("thyroxin") { out.append(Notice(id: "rx-empty-\(m.id)", level: .info, title: "\(m.name) nüchtern", text: "Mindestens 30 Minuten vor dem Frühstück, nur mit Leitungswasser. Kaffee und Milch stören die Aufnahme.")) }
            if ids.contains("metformin") || ids.contains("ppi") {
                out.append(Notice(id: "rx-b12-\(m.id)", level: .info, title: "\(m.name) und Vitamin B12", text: "Bei Einnahme über Jahre kann der B12-Spiegel sinken" + (ids.contains("ppi") ? ", ebenso Magnesium" : "") + ". Lass den Wert gelegentlich mitbestimmen."))
            }
        }
        return out
    }

    /// Gibt es Medikamente, die keiner Gruppe zugeordnet sind?
    static func hasUnknown(_ all: [Item]) -> Bool { active(all).contains { m in !DrugClass.all.contains { $0.isIn(m) } } }

    static func selfTest() {
        func i(_ n: String, _ k: Kind, _ s: [Slot], _ mic: [String: Double] = [:]) -> Item { let x = Item(name: n, kind: k, slots: s); x.micros = mic; return x }
        func has(_ l: [Item], _ level: Notice.Level, _ part: String) -> Bool { SupplementCheck.run(l).contains { $0.level == level && ($0.title + $0.text).contains(part) } }
        let lt = i("L-Thyroxin 75", .medication, [.morning]), mg = i("Magnesium", .supplement, [.morning]), late = i("Magnesium", .supplement, [.evening])
        let checks = [
            has([lt, mg], .warn, "4 Stunden"), !has([lt, late], .warn, "4 Stunden"),
            has([i("Marcumar", .medication, [.evening]), i("Vitamin K2", .supplement, [.morning])], .alert, "INR"),
            !has([i("Eliquis 5 mg", .medication, [.evening]), i("Vitamin K2", .supplement, [.morning])], .alert, "INR"),
            has([i("Escitalopram", .medication, [.morning]), i("5-HTP", .supplement, [.evening])], .alert, "Serotonin"),
            has([i("Ramipril 5", .medication, [.morning]), i("Mineralmix", .supplement, [.evening], ["ka": 500])], .alert, "Kalium"),
            has([i("Atorvastatin", .medication, [.evening]), i("Roter Reis", .supplement, [.evening])], .alert, "Monacolin"),
            has([i("Doxycyclin", .medication, [.morning]), i("Zink", .supplement, [.morning], ["zn": 15])], .alert, "Antibiotikum"),
            has([i("Fantasiol", .medication, [.morning])], .info, "keine Regeln"),
            DrugClass.all.filter { $0.isIn(i("Nystatin", .medication, [.day])) }.isEmpty, DrugClass.all.filter { $0.isIn(i("Aripiprazol", .medication, [.day])) }.isEmpty]
        print("SELBSTTEST Medikamente: \(checks.allSatisfy { $0 } ? "ok" : "FEHLER \(checks.enumerated().filter { !$0.element }.map(\.offset))")")
    }
}
