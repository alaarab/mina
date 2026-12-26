import CoreData
import SwiftUI
import UIKit

/// One sheet for the less frequent kinds: pumping, growth, medicine, tummy
/// time and temperature. Bath needs no sheet; it logs on tap.
struct ExtraSheet: View {
    let kind: EntryKind
    let unit: VolumeUnit
    let birthDate: Date?
    let onSave: (EntryDraft) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @State private var opened = Date.now
    @State private var session: EntryInput.FinishedSession
    @State private var note = ""
    // Empty, both of them. With 3 oz and 98.6 °F filled in, Save alone put a number in the
    // log that nobody had measured, and a normal temperature is what a doctor goes by.
    @State private var amount = 0.0
    @State private var temperature = 0.0
    @State private var side: NursingSide = .both
    @State private var growth: GrowthInput
    @State private var medicine = ""
    /// What she was given lately, to pick from.
    @State private var given: [MedicineName.Given] = []
    /// When the log was last asked, which "2h ago" goes by.
    @State private var lookedUp = Date.now
    /// The name filled in when the sheet opened.
    @State private var suggestedMedicine: String?
    /// What the log has of the medicine typed. In words, or a delete on the other phone would take it away underneath.
    @StateObject private var lookup = MedicineName.Lookup()
    @State private var dose = ""
    @State private var stashAdding = true
    @State private var food = ""
    @State private var allergens: Set<String> = []
    @State private var saved = false
    @State private var error: String?

    private static let commonAllergens = ["Milk", "Egg", "Peanut", "Tree nut", "Soy", "Wheat", "Sesame", "Fish", "Shellfish"]

    private let bodyUnit = Prefs.bodyUnit

    init(kind: EntryKind, unit: VolumeUnit, birthDate: Date? = nil, onSave: @escaping (EntryDraft) throws -> Void) {
        self.kind = kind
        self.unit = unit
        self.birthDate = birthDate
        self.onSave = onSave
        _session = State(initialValue: EntryInput.FinishedSession(minutes: kind == .tummyTime ? 5 : 0))
        _growth = State(initialValue: GrowthInput(unit: Prefs.bodyUnit))
    }

    var body: some View {
        let logged = lookup.notice
        NavigationStack {
            // No heading over a section that would only say the title of the sheet again.
            Form {
                switch kind {
                case .pumping:
                    Section {
                        MeasureRow(title: "Amount", quantity: .milk(unit), value: $amount)
                        Picker("Side", selection: $side) { ForEach(NursingSide.allCases) { Text($0.title).tag($0) } }
                            .pickerStyle(.segmented)
                    }
                case .stash:
                    Section {
                        Picker("Action", selection: $stashAdding) {
                            Text("Add").tag(true)
                            Text("Use").tag(false)
                        }
                        .pickerStyle(.segmented)
                        MeasureRow(title: "Amount", quantity: .stash(unit), value: $amount)
                    } footer: {
                        if let shownBaby {
                            let line = EntryInput.stash(ml: Logbook.shared.stashBalance(for: shownBaby, in: context), unit: unit)
                            Text(line).accessibilityLabel(Spoken.text(line))
                        }
                    }
                case .solid:
                    Section {
                        TextField("Avocado, oatmeal, banana…", text: $food).accessibilityLabel("Food")
                        LimitNotice(text: allergens.isEmpty || canSave ? nil : "Type the food as well, to save it.")
                        FoodLines(notices: FoodAdvice.notices(for: food, names: names, birthDate: birthDate, on: start))
                    }
                    Section("Common allergens") {
                        ForEach(Self.commonAllergens, id: \.self) { allergen in
                            Toggle(allergen, isOn: Binding(get: { allergens.contains(allergen) }, set: { on in
                                if on { allergens.insert(allergen) } else { allergens.remove(allergen) }
                            }))
                        }
                    }
                case .growth:
                    GrowthFields(growth: $growth, birthDate: birthDate, baby: shownBaby, date: start)
                case .medicine:
                    Section {
                        if !given.isEmpty { GivenChips(given: given, now: lookedUp, name: $medicine) }
                        // A name put right by the keyboard on the way to Save is another medicine.
                        TextField("Name", text: $medicine).autocorrectionDisabled()
                        // "acetaminophen" typed here, and the other parent's "Tylenol" is an hour old. Between the
                        // two fields, and the same whenever it was: a line that fades by the hour says when it's fine.
                        if let logged {
                            let twice = Emergencies.twice(in: .current).title
                            Label(logged.words(twice: twice), systemImage: "clock.arrow.circlepath")
                                .font(.mina(.subheadline, weight: logged.isVitamin ? .regular : .semibold))
                                .foregroundStyle(logged.isVitamin ? MinaTheme.textSecondary : MinaTheme.text)
                                .fixedSize(horizontal: false, vertical: true)
                                .saidAloud(Spoken.notice(logged, twice: twice))
                        }
                        if let first = MedicineName.beforeSheIsSeen(medicine, birthDate: birthDate, on: start) { CallLine(text: first) }
                        FoodLines(notices: [FoodAdvice.honey(inMedicine: medicine, names: names, birthDate: birthDate, on: start)].compactMap { $0 })
                        TextField("Dose", text: $dose).autocorrectionDisabled()
                        LimitNotice(text: dose.isEmpty || canSave ? nil : "Type the name as well, to save it.")
                    } header: {
                        if !given.isEmpty { Text("Which medicine?") }
                    }
                    if logged?.mayBeTwice == true { TwiceSection() }
                case .tummyTime:
                    Section {
                        MinuteStepper(minutes: Binding(get: { session.minutes }, set: { session.setMinutes($0, now: .now) }), most: 60)
                    }
                case .temperature:
                    TemperatureFields(temperature: $temperature, unit: bodyUnit, birthDate: birthDate, date: start)
                default:
                    EmptyView()
                }
                Section {
                    let started = Binding(get: { start }, set: { session.chosen = $0 }), latest = Date.now.addingTimeInterval(-session.length)
                    DatePicker(kind == .tummyTime ? "Started" : "When", selection: started, in: ...latest, displayedComponents: [.date, .hourAndMinute])
                    TimeChips(date: started, range: .distantPast ... latest)
                    TextField("Note (optional)", text: $note, axis: .vertical).lineLimit(1...4)
                    StoolLines(note: note, date: start)
                }
            }
            .showsNewLines()
            .safeAreaInset(edge: .bottom) { SaveButton(kind: kind) { save(showing: logged) }.disabled(!canSave).background(.bar) }
            .sheetTitle(kind.title)
            .cancelButton(asksIf: isTyped) { dismiss() }
            .keyboardDoneButton()
            .errorAlert($error)
            .milkStorageButton(for: kind, birthDate: birthDate)
        }
        .onAppear(perform: suggestMedicine)
        .onDisappear { lookup.cancel() }
        .onChange(of: medicine) { lookUpMedicine() }
        .onChange(of: session.chosen) { lookUpMedicine() }
        // Left open when the phone was put down, "2h ago" is no longer true.
        .onChange(of: scenePhase) { if scenePhase == .active { lookUpMedicine() } }
        // The other parent's dose can arrive while this is open.
        .onReceive(NotificationCenter.default.publisher(for: .NSManagedObjectContextObjectsDidChange, object: context)) { _ in
            DispatchQueue.main.async { lookUpMedicine() }
        }
        .interactiveDismissDisabled(isTyped)
    }

    private var isTyped: Bool { !note.isEmpty || !food.isEmpty || !growth.isEmpty || amount > 0 || temperature > 0 || medicine != (suggestedMedicine ?? "") || !dose.isEmpty }

    /// The baby on Today, chosen the way RootView chooses it.
    private var shownBaby: Baby? { PersistenceController.shared.preferredBaby(from: (try? context.fetch(Baby.request())) ?? []) }

    private var names: [String] { ((try? context.fetch(Baby.request())) ?? []).compactMap(\.name) }

    private func suggestMedicine() {
        guard kind == .medicine, suggestedMedicine == nil else { return }
        let opening = MedicineName.opening(for: shownBaby, in: context)
        given = opening.given
        suggestedMedicine = opening.name
        medicine = opening.name
    }

    private func lookUpMedicine() {
        guard kind == .medicine, !saved else { return }
        let baby = shownBaby
        lookup.update(medicine, at: start, for: baby, in: context)
        if !given.isEmpty { given = MedicineName.updated(given, for: baby, in: context) }
        lookedUp = .now
    }

    /// Tummy time is logged once it's over, so it counts back from now; everything else just happened.
    private var start: Date { session.start(opened: opened, now: .now) }

    private var canSave: Bool {
        switch kind {
        case .solid: return !food.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .medicine: return !medicine.trimmingCharacters(in: .whitespaces).isEmpty
        case .growth: return !growth.isEmpty && growth.isWithinLimits
        case .pumping: return Quantity.milk(unit).takes(amount)
        case .stash: return amount > 0 && Quantity.stash(unit).takes(amount)
        case .temperature: return Quantity.temperature(bodyUnit).takes(temperature)
        default: return true
        }
    }

    private func save(showing logged: MedicineName.Notice?) {
        guard !saved else { return }
        var draft = EntryDraft(kind: kind, startedAt: start)
        draft.note = note
        switch kind {
        case .pumping:
            draft.amountML = unit.milliliters(fromDisplay: amount)
            draft.side = side
        case .stash:
            draft.amountML = unit.milliliters(fromDisplay: amount) * (stashAdding ? 1 : -1)
        case .solid:
            draft.label = SolidMetadata.encode(food: food, allergens: Array(allergens))
        case .growth:
            draft.weightGrams = growth.grams
            draft.lengthCM = growth.lengthCM
            draft.headCM = growth.headCM
        case .medicine:
            guard lookup.canSave(medicine, at: draft.startedAt, for: shownBaby, in: context, showing: logged) else { return }
            draft.label = [medicine, dose].map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " · ")
        case .tummyTime:
            draft.endedAt = draft.startedAt.addingTimeInterval(session.length)
        case .temperature:
            draft.temperatureC = Measure.celsius(fromDisplay: EntryInput.tenths(temperature), unit: bodyUnit)
        default:
            break
        }
        do {
            saved = true // Before the save, or this dose is found beside itself while the sheet closes.
            try onSave(draft)
            dismiss()
        } catch {
            saved = false
            self.error = SaveTrouble.words(for: error)
        }
    }
}

// MARK: Medicine

/// What a new medicine entry starts with: the name of the one she gets, or a choice of
/// those she was given lately. Never a dose. That is for the parent to read off the
/// bottle each time.
enum MedicineName {
    static let first = "Vitamin D"

    /// How the sheet opens. With more than one medicine there is no name in it: the last
    /// one was filled in, and the day after a fever a quick Save for the vitamin D was a
    /// dose of Tylenol that she never had, on both phones.
    struct Opening {
        let name: String
        let given: [Given]
    }

    /// A medicine in the log, under the name it was last typed with.
    struct Given: Equatable, Identifiable {
        let id: String
        let name: String
        let at: Date

        /// By the hour as long as it is about today or last night, then by the day.
        func ago(now: Date = .now, calendar: Calendar = .current) -> String {
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: at), to: calendar.startOfDay(for: now)).day ?? 0
            if days < 1 || now.timeIntervalSince(at) < 12 * 3600 { return Format.ago(from: at, to: now) }
            return days == 1 ? "yesterday" : "\(days) days ago"
        }
    }

    static func suggested(for baby: Baby?, in context: NSManagedObjectContext) -> String { opening(for: baby, in: context).name }

    static func opening(for baby: Baby?, in context: NSManagedObjectContext, now: Date = .now) -> Opening {
        let entries = entries(for: baby, in: context), lately = entries.filter { now.timeIntervalSince($0.startedAt ?? .distantPast) < 28 * 86_400 }
        // After weeks without any it goes by all there were: the last can be for that fever.
        let given = medicines(in: lately.isEmpty ? entries : lately, of: entries)
        guard given.count > 1 else { return Opening(name: given.first?.name ?? first, given: []) }
        // "2.5 ml Tylenol" is one more medicine, and no name to fill in.
        return Opening(name: "", given: Array(given.filter { !$0.name.isEmpty }.prefix(6)))
    }

    /// The same ones in the same places, with what was logged since: a chip that moves
    /// while a finger is on its way is another medicine.
    static func updated(_ given: [Given], for baby: Baby?, in context: NSManagedObjectContext, now: Date = .now) -> [Given] {
        let entries = entries(for: baby, in: context)
        return given.map { Given(id: $0.id, name: $0.name, at: newest($0.name, in: entries) ?? $0.at) }
    }

    /// Each once, the last one given first. How long ago goes by every name Mina has for
    /// it, like the line under the name: acetaminophen is Tylenol as well.
    private static func medicines(in lately: [LogEntry], of entries: [LogEntry]) -> [Given] {
        var given: [Given] = []
        for entry in lately {
            let label = entry.label ?? "", id = Medicines.key(of: label) ?? label.lowercased(), name = name(in: label)
            guard let at = entry.startedAt, !given.contains(where: { $0.id == id || isOneVitamin($0.name, name) }) else { continue }
            given.append(Given(id: id, name: name, at: newest(name, in: entries) ?? at))
        }
        return given
    }

    /// "Vitamin D" is Dad's, and "Vitamin D drops" Mom's. That is no choice to make every day.
    private static func isOneVitamin(_ one: String, _ other: String) -> Bool {
        [one, other].allSatisfy(Medicines.isPlainlyAVitamin) && (Medicines.isAbout(one, in: other) || Medicines.isAbout(other, in: one))
    }

    private static func newest(_ name: String, in entries: [LogEntry]) -> Date? {
        entries.first { Medicines.isAbout(name, in: $0.label ?? "") }?.startedAt
    }

    /// The name in "Vitamin D · 400 IU". The editor has one field for name and
    /// dose, so "Tylenol 2.5 ml" is in the log too: the name stops at the first
    /// word that starts with a number, or is one, as in "Tylenol half a syringe".
    static func name(in label: String) -> String { parts(of: label).name }

    /// The rest: "400 IU". Empty when the label is only a name.
    static func dose(in label: String) -> String { parts(of: label).dose }

    private static func parts(of label: String) -> (name: String, dose: String) {
        let words = label.split(whereSeparator: \.isWhitespace)
        let end = words.indices.first { index in
            let word = words[index]
            return word == "·" || word.first { $0.isLetter || $0.isNumber }?.isNumber == true
                || index > 0 && ["half", "quarter", "one", "two", "three", "four", "five"].contains(word.lowercased())
        } ?? words.endIndex
        return (words[..<end].joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ,;:·-–—(")),
                words[end...].joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ,;:·-–—")))
    }

    // MARK: What was given before

    /// What the log has of a medicine, to read where its next dose is typed. Only what
    /// is in the log: whether she may have it again is for the bottle and her pediatrician.
    struct Notice: Equatable {
        let text: String
        let isVitamin: Bool
        /// So near another dose that it may be the same one, or her second.
        let mayBeTwice: Bool

        /// The numbers to call are under the dose, where the keyboard can be.
        func words(twice title: String) -> String { mayBeTwice ? "\(text) \(title): whom to call is below." : text }
    }

    @MainActor
    final class Lookup: ObservableObject {
        @Published private(set) var notice: Notice? = nil
        private(set) var history: Task<Void, Never>?

        func cancel() {
            history?.cancel()
            history = nil
        }

        func update(_ name: String, at start: Date, for baby: Baby?, in context: NSManagedObjectContext, now: Date = .now) {
            cancel()
            notice = nearby(name, at: start, for: baby, in: context, now: now)
            guard notice == nil, !name.isEmpty, let id = baby?.objectID, !id.isTemporaryID else { return }
            let worker = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
            worker.persistentStoreCoordinator = context.persistentStoreCoordinator
            history = Task { [weak self] in
                guard !Task.isCancelled, let job = self?.history else { return }
                let result = await worker.perform { () -> Notice? in
                    guard let child = try? worker.existingObject(with: id) as? Baby else { return nil }
                    return last(name, for: child, in: worker, now: now, job: job)
                }
                guard !Task.isCancelled else { return }
                self?.notice = result
            }
        }

        func canSave(_ name: String, at start: Date, for baby: Baby?, in context: NSManagedObjectContext, showing shown: Notice?, now: Date = .now) -> Bool {
            cancel()
            guard let current = nearby(name, at: start, for: baby, in: context, now: now),
                  current.mayBeTwice, current != shown else { return true }
            notice = current
            return false
        }
    }

    /// The entry within an hour of `start`, before or after, or else the newest one.
    ///
    /// The hour is `LikelyDuplicate.quiet`, where one dose logged twice and two doses
    /// look the same. It is no rule about how soon, and nothing on screen says it.
    static func notice(_ name: String, at start: Date, for baby: Baby?, in context: NSManagedObjectContext, now: Date = .now) -> Notice? {
        nearby(name, at: start, for: baby, in: context, now: now) ?? last(name, for: baby, in: context, now: now)
    }

    private static func nearby(_ name: String, at start: Date, for baby: Baby?, in context: NSManagedObjectContext, now: Date) -> Notice? {
        func distance(_ entry: LogEntry) -> TimeInterval { abs((entry.startedAt ?? .distantPast).timeIntervalSince(start)) }
        guard let baby, !name.isEmpty else { return nil }
        let near = LogEntry.request()
        near.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@ AND startedAt > %@ AND startedAt < %@", baby, EntryKind.medicine.rawValue,
                                     start.addingTimeInterval(-LikelyDuplicate.quiet) as NSDate, start.addingTimeInterval(LikelyDuplicate.quiet) as NSDate)
        let beside = (try? context.fetch(near))?.filter { Medicines.isAbout(name, in: $0.label ?? "") }.min { distance($0) < distance($1) }
        guard let beside else { return nil }
        return describe(beside, name: name, near: start, now: now)
    }

    private static func last(_ name: String, for baby: Baby?, in context: NSManagedObjectContext, now: Date, job: Task<Void, Never>? = nil) -> Notice? {
        guard !name.isEmpty, let entry = entries(of: name, for: baby, in: context, job: job).first else { return nil }
        return describe(entry, name: name, near: nil, now: now)
    }

    private static func describe(_ entry: LogEntry, name: String, near start: Date?, now: Date) -> Notice? {
        guard let at = entry.startedAt else { return nil }
        let day = Format.dayTitle(at, now: now), when = Calendar.current.isDate(at, inSameDayAs: now) || day == "Yesterday" ? day.lowercased() : day
        let label = entry.label ?? "", who = entry.loggedBy.flatMap { $0.isEmpty ? nil : " by \($0)" } ?? ""
        let logged = "\(label), \(when) at \(Format.time(at))\(who)", isVitamin = [name, label].allSatisfy(Medicines.isPlainlyAVitamin)
        guard let start else { return Notice(text: "Last logged \(Format.spokenAgo(from: at, to: now)): \(logged).", isVitamin: isVitamin, mayBeTwice: false) }
        let distance = abs(at.timeIntervalSince(start))
        let apart = distance < 60 ? "at the same time as" : "\(Format.spokenDuration(distance)) \(at < start ? "before" : "after")"
        return Notice(text: "Already logged: \(logged), \(apart) this one.", isVitamin: isVitamin, mayBeTwice: !isVitamin)
    }

    /// Before three months a fever comes first, and the two medicines Mina knows are for one.
    static func beforeSheIsSeen(_ name: String, birthDate: Date?, on date: Date) -> String? {
        !Medicines.named(in: name).isEmpty && TemperatureAdvice.isUnderThreeMonths(birthDate, on: date) ? Guidance.feverUnderThreeMonths : nil
    }

    /// Suggestions use the first page. A named medicine can be further back.
    static func entries(of name: String? = nil, for baby: Baby?, in context: NSManagedObjectContext, job: Task<Void, Never>? = nil) -> [LogEntry] {
        guard let baby, job?.isCancelled != true else { return [] }
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@", baby, EntryKind.medicine.rawValue)
        let pageSize = 100
        request.fetchLimit = pageSize
        let recent = (try? context.fetch(request)) ?? []
        guard let name else { return recent }
        func matches(_ entry: LogEntry) -> Bool { Medicines.isAbout(name, in: entry.label ?? "") }
        let found = recent.filter(matches)
        guard found.isEmpty, recent.count == pageSize, job?.isCancelled != true else { return found }
        request.fetchLimit = 0
        let count = (try? context.count(for: request)) ?? 0
        request.fetchLimit = pageSize
        for offset in stride(from: pageSize, to: count, by: pageSize) {
            request.fetchOffset = offset
            guard job?.isCancelled != true, let page = try? context.fetch(request), !page.isEmpty else { return [] }
            let older = page.filter(matches)
            if !older.isEmpty { return older }
        }
        return []
    }
}

/// "Tylenol · 5h ago", "Vitamin D · yesterday": a tap is the name. How much is typed.
private struct GivenChips: View {
    let given: [MedicineName.Given]
    let now: Date
    @Binding var name: String

    var body: some View {
        // Each on a line of its own. Side by side, a shorter "6m ago" could bring one up
        // to where the other was.
        VStack(alignment: .leading, spacing: 8) {
            ForEach(given) { medicine in
                let isChosen = medicine.name == name, ago = medicine.ago(now: now)
                Button { name = medicine.name } label: {
                    Text("\(medicine.name) · \(ago)").multilineTextAlignment(.leading).frame(minHeight: 30)
                }
                .buttonStyle(.bordered)
                .tint(isChosen ? MinaTheme.warningText : MinaTheme.textMuted)
                .font(.mina(.subheadline, weight: .semibold))
                .accessibilityLabel("\(medicine.name), logged \(Spoken.text(ago))")
                .accessibilityInputLabels([medicine.name])
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
    }
}

/// Whom to call if this dose is her second. A form takes a tap on a row for
/// everything in it to tap, so each number has a row of its own.
private struct TwiceSection: View {
    var body: some View {
        let region = HelpRegion.current, numbers = region.numbers(poison: true)
        Section {
            EmergencyLines(topic: Emergencies.twice(in: region))
            ForEach(numbers.calls, id: \.url) { call in
                if let url = URL(string: call.url) {
                    Link(destination: url) { Label(call.title, systemImage: "phone.fill").font(.mina(.headline)).foregroundStyle(MinaTheme.text) }
                }
            }
        } footer: {
            Text(numbers.note(onPad: UIDevice.current.userInterfaceIdiom == .pad))
        }
    }
}

// MARK: Measurements

/// A measurement to type, with a stepper for the last nudge. Nobody should have
/// to step up to a 40 oz freezer stash, and 2.25 oz falls between the steps.
struct MeasureRow: View {
    let title: String
    let quantity: Quantity
    @Binding var value: Double
    /// What it was in the log, in the editor.
    var opened: Double?
    /// The number in the other unit, where it may be that one.
    var converted: String?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).accessibilityHidden(true)
                HStack { input }
            }
        } else {
            HStack { Text(title).accessibilityHidden(true); input }
        }
        LimitNotice(text: quantity.problem(value, opened: opened) ?? converted)
    }

    @ViewBuilder
    private var input: some View {
        NumberField(title: Spoken.field(title, quantity), value: $value)
            .font(.mina(.title3, weight: .semibold))
            .multilineTextAlignment(.trailing)
        Text(quantity.unit.symbol).foregroundStyle(MinaTheme.textMuted).accessibilityHidden(true)
        Stepper(title, value: Binding(get: { value }, set: { value = quantity.nudged(from: value, to: $0) }), in: quantity.steps(from: value), step: quantity.step).labelsHidden()
            .accessibilityValue(Spoken.amount(value, quantity))
    }
}

/// Weight, length and head, for a new growth entry and for fixing one.
struct GrowthFields: View {
    @Binding var growth: GrowthInput
    let birthDate: Date?
    let baby: Baby?
    /// The entry these fields are of, unless it is a new one.
    var edited: LogEntry?
    /// When she was measured.
    let date: Date
    @Environment(\.managedObjectContext) private var context
    /// The fields are drawn at every key, and what she was born with stays the same.
    @StateObject private var lookups = TodayLookups()
    @State private var opened = Date.now
    /// The fields once nobody is typing: on the way to 3.4 kg she weighs 3, and has lost far too much.
    @State private var settled: GrowthInput.Fields?

    var body: some View {
        Section("Weight") {
            if growth.unit.isImperial {
                MeasureRow(title: "Pounds", quantity: .pounds, value: $growth.fields.pounds, opened: growth.shown.pounds,
                           converted: growth.poundsInKilograms(birthDate: birthDate, on: date))
                MeasureRow(title: "Ounces", quantity: growth.ounces, value: $growth.fields.ounces, opened: growth.shown.ounces)
                LimitNotice(text: growth.ouncesInPounds)
            } else {
                row("Weight", .kilograms, $growth.fields.kilograms, opened: growth.shown.kilograms)
            }
            if settled == growth.fields, let advice {
                if advice.isCall { CallLine(text: advice.text) } else { LimitNotice(text: advice.text) }
            }
        }
        .task(id: growth.fields) {
            if growth.fields != growth.shown {
                // Pounds alone can still be waiting for their ounces.
                do { try await Task.sleep(for: .seconds(growth.unit.isImperial && growth.fields.ounces == 0 ? 3 : 1)) } catch { return }
            }
            settled = growth.fields
        }
        Section("Length and head") {
            row("Length", .length(growth.unit), $growth.fields.length, opened: growth.shown.length)
            row("Head", .head(growth.unit), $growth.fields.head, opened: growth.shown.head)
        }
    }

    private var advice: WeightAdvice? {
        // What may be the other unit, or a slip, says so already.
        guard growth.isWithinLimits, growth.poundsInKilograms(birthDate: birthDate, on: date) == nil,
              Quantity.kilograms.inOtherUnit(growth.fields.kilograms, opened: growth.shown.kilograms, birthDate: birthDate, on: date) == nil else { return nil }
        let birth = baby.flatMap { lookups.facts(for: $0, now: opened, in: context).birthWeight(apartFrom: edited) }
        return WeightAdvice(grams: growth.grams, on: date, birth: birth, birthDate: birthDate, unit: growth.unit)
    }

    private func row(_ title: String, _ quantity: Quantity, _ value: Binding<Double>, opened: Double) -> MeasureRow {
        MeasureRow(title: title, quantity: quantity, value: value, opened: opened,
                   converted: quantity.inOtherUnit(value.wrappedValue, opened: opened, birthDate: birthDate, on: date))
    }
}

/// Whom to call about what was just typed, in the Guide's words.
struct CallLine: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "phone.fill")
            .font(.mina(.footnote)).foregroundStyle(MinaTheme.dangerText)
            .fixedSize(horizontal: false, vertical: true)
            // It comes up, and changes, while a number is typed, and VoiceOver said only the digits.
            .saidAloud(text)
    }
}

/// What to keep from her for now, under the food that was typed. Save stays as it is.
struct FoodLines: View {
    let notices: [FoodAdvice.Notice]

    var body: some View {
        ForEach(notices, id: \.text) { notice in
            VStack(alignment: .leading, spacing: 6) {
                Label(notice.text, systemImage: "hand.raised.fill").foregroundStyle(MinaTheme.warningText)
                // Not in red: it begins with "don't panic".
                if let call = notice.ifSheHad { Label(call, systemImage: "phone.fill").foregroundStyle(MinaTheme.textSecondary) }
            }
            .font(.mina(.footnote))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .saidAloud([notice.text, notice.ifSheHad].compactMap { $0 }.joined(separator: " "))
        }
    }
}

/// A temperature and, where the Guide has one, what to do about it.
struct TemperatureFields: View {
    @Binding var temperature: Double
    let unit: BodyUnit
    var opened: Double?
    let birthDate: Date?
    /// When it was read.
    let date: Date

    var body: some View {
        Section {
            MeasureRow(title: "Reading", quantity: .temperature(unit), value: $temperature, opened: opened)
            if let advice = TemperatureAdvice.text(typed: temperature, birthDate: birthDate, on: date) { CallLine(text: advice) }
        }
    }
}
