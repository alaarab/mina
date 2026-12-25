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
    @State private var opened = Date.now
    /// Nil until a time is picked.
    @State private var chosen: Date?
    @State private var note = ""
    @State private var amount: Double
    @State private var side: NursingSide = .both
    @State private var minutes = 5
    @State private var growth: GrowthInput
    @State private var temperature: Double
    @State private var medicine = ""
    /// The name filled in when the sheet opened.
    @State private var suggestedMedicine: String?
    /// What the log has of the medicine typed. In words, or a delete on the other phone would take it away underneath.
    @State private var logged: MedicineName.Notice?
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
        _amount = State(initialValue: unit == .ounces ? 3 : 90)
        _growth = State(initialValue: GrowthInput(unit: Prefs.bodyUnit))
        _temperature = State(initialValue: Prefs.bodyUnit.isImperial ? 98.6 : 37.0)
    }

    var body: some View {
        NavigationStack {
            Form {
                switch kind {
                case .pumping:
                    Section("Pumping") {
                        MeasureRow(title: "Amount", quantity: .milk(unit), value: $amount)
                        Picker("Side", selection: $side) { ForEach(NursingSide.allCases) { Text($0.title).tag($0) } }
                            .pickerStyle(.segmented)
                    }
                case .stash:
                    Section("Adjustment") {
                        Picker("Action", selection: $stashAdding) {
                            Text("Add").tag(true)
                            Text("Use").tag(false)
                        }
                        .pickerStyle(.segmented)
                        MeasureRow(title: "Amount", quantity: .stash(unit), value: $amount)
                    }
                case .solid:
                    Section("Food") {
                        TextField("Avocado, oatmeal, banana…", text: $food).accessibilityLabel("Food")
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
                    Section("Medicine") {
                        TextField("Name", text: $medicine)
                        // "acetaminophen" typed here, and the other parent's "Tylenol" is an hour old. Between the
                        // two fields, and the same whenever it was: a line that fades by the hour says when it's fine.
                        if let logged {
                            Label(logged.text, systemImage: "clock.arrow.circlepath")
                                .font(.mina(.subheadline, weight: logged.isVitamin ? .regular : .semibold))
                                .foregroundStyle(logged.isVitamin ? MinaTheme.textSecondary : MinaTheme.text)
                                .fixedSize(horizontal: false, vertical: true)
                                .saidAloud(Spoken.notice(logged, twice: Emergencies.twice(in: .current).title))
                        }
                        if let first = MedicineName.beforeSheIsSeen(medicine, birthDate: birthDate, on: start) { CallLine(text: first) }
                        FoodLines(notices: [FoodAdvice.honey(inMedicine: medicine, names: names, birthDate: birthDate, on: start)].compactMap { $0 })
                        TextField("Dose", text: $dose)
                    }
                    if logged?.mayBeTwice == true { TwiceSection() }
                case .tummyTime:
                    Section("Tummy time") {
                        MinuteStepper(minutes: $minutes, most: 60)
                    }
                case .temperature:
                    TemperatureFields(temperature: $temperature, unit: bodyUnit, birthDate: birthDate, date: start)
                default:
                    EmptyView()
                }
                Section {
                    DatePicker(kind == .tummyTime ? "Started" : "When", selection: Binding(get: { start }, set: { chosen = $0 }),
                               in: ...Date.now.addingTimeInterval(-length), displayedComponents: [.date, .hourAndMinute])
                    TextField("Note (optional)", text: $note, axis: .vertical).lineLimit(1...4)
                }
            }
            .sheetTitle(kind.title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.fontWeight(.semibold)
                        .disabled(!canSave)
                }
            }
            .keyboardDoneButton()
            .errorAlert($error)
        }
        .onAppear(perform: suggestMedicine)
        .onChange(of: medicine) { lookUpMedicine() }
        .onChange(of: chosen) { lookUpMedicine() }
        // The other parent's dose can arrive while this is open.
        .onReceive(NotificationCenter.default.publisher(for: .NSManagedObjectContextObjectsDidChange, object: context)) { _ in
            DispatchQueue.main.async { lookUpMedicine() }
        }
        .interactiveDismissDisabled(!note.isEmpty || !food.isEmpty || !growth.isEmpty || medicine != (suggestedMedicine ?? "") || !dose.isEmpty)
    }

    /// The baby on Today, chosen the way RootView chooses it.
    private var shownBaby: Baby? { PersistenceController.shared.preferredBaby(from: (try? context.fetch(Baby.request())) ?? []) }

    private var names: [String] { ((try? context.fetch(Baby.request())) ?? []).compactMap(\.name) }

    private func suggestMedicine() {
        guard kind == .medicine, suggestedMedicine == nil else { return }
        let name = MedicineName.suggested(for: shownBaby, in: context)
        suggestedMedicine = name
        medicine = name
    }

    private func lookUpMedicine() {
        guard kind == .medicine, !saved else { return }
        logged = MedicineName.notice(medicine, at: start, for: shownBaby, in: context)
    }

    /// Tummy time is logged once it's over, so it counts back from now; everything else just happened.
    private var length: TimeInterval { kind == .tummyTime ? Double(minutes) * 60 : 0 }
    private var start: Date { EntryInput.finishedStart(chosen, length: length, now: chosen == nil ? opened : .now) }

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

    private func save() {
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
            draft.label = [medicine, dose].map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " · ")
        case .tummyTime:
            draft.endedAt = start.addingTimeInterval(length)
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
            self.error = error.localizedDescription
        }
    }
}

// MARK: Medicine

/// What a new medicine entry starts with: the name of the last one given.
/// Never a dose. That is for the parent to read off the bottle each time.
enum MedicineName {
    static let first = "Vitamin D"

    static func suggested(for baby: Baby?, in context: NSManagedObjectContext) -> String {
        guard let baby else { return first }
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@", baby, EntryKind.medicine.rawValue)
        request.fetchLimit = 1
        guard let last = (try? context.fetch(request))?.first else { return first }
        return name(in: last.label ?? "")
    }

    /// The name in "Vitamin D · 400 IU". The editor has one field for name and
    /// dose, so "Tylenol 2.5 ml" is in the log too: the name stops at the first
    /// word that starts with a number.
    static func name(in label: String) -> String { parts(of: label).name }

    /// The rest: "400 IU". Empty when the label is only a name.
    static func dose(in label: String) -> String { parts(of: label).dose }

    private static func parts(of label: String) -> (name: String, dose: String) {
        let words = label.split(whereSeparator: \.isWhitespace)
        let end = words.firstIndex { word in word == "·" || word.first { $0.isLetter || $0.isNumber }?.isNumber == true } ?? words.endIndex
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
    }

    /// The entry within an hour of `start`, before or after, or else the newest one.
    ///
    /// The hour is `LikelyDuplicate.quiet`, where one dose logged twice and two doses
    /// look the same. It is no rule about how soon, and nothing on screen says it.
    static func notice(_ name: String, at start: Date, for baby: Baby?, in context: NSManagedObjectContext, now: Date = .now) -> Notice? {
        func distance(_ entry: LogEntry) -> TimeInterval { abs((entry.startedAt ?? .distantPast).timeIntervalSince(start)) }
        let entries = entries(of: name, for: baby, in: context), beside = entries.filter { distance($0) < LikelyDuplicate.quiet }.min { distance($0) < distance($1) }
        guard let entry = beside ?? entries.first, let at = entry.startedAt else { return nil }
        let day = Format.dayTitle(at, now: now), when = Calendar.current.isDate(at, inSameDayAs: now) || day == "Yesterday" ? day.lowercased() : day
        let label = entry.label ?? "", who = entry.loggedBy.flatMap { $0.isEmpty ? nil : " by \($0)" } ?? ""
        let logged = "\(label), \(when) at \(Format.time(at))\(who)", isVitamin = [name, label].allSatisfy(Medicines.isPlainlyAVitamin)
        guard beside != nil else { return Notice(text: "Last logged \(Format.spokenAgo(from: at, to: now)): \(logged).", isVitamin: isVitamin, mayBeTwice: false) }
        let apart = distance(entry) < 60 ? "at the same time as" : "\(Format.spokenDuration(distance(entry))) \(at < start ? "before" : "after")"
        return Notice(text: "Already logged: \(logged), \(apart) this one.", isVitamin: isVitamin, mayBeTwice: !isVitamin)
    }

    /// Before three months a fever comes first, and the two medicines Mina knows are for one.
    static func beforeSheIsSeen(_ name: String, birthDate: Date?, on date: Date) -> String? {
        !Medicines.named(in: name).isEmpty && TemperatureAdvice.isUnderThreeMonths(birthDate, on: date) ? Guidance.feverUnderThreeMonths : nil
    }

    /// The entries of a medicine, under any name Mina has for it, newest first, among the last hundred of any.
    static func entries(of name: String, for baby: Baby?, in context: NSManagedObjectContext) -> [LogEntry] {
        guard let baby else { return [] }
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@", baby, EntryKind.medicine.rawValue)
        request.fetchLimit = 100
        return ((try? context.fetch(request)) ?? []).filter { Medicines.isAbout(name, in: $0.label ?? "") }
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
            Text(numbers.note)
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
        Stepper(title, value: $value, in: quantity.steps(from: value), step: quantity.step).labelsHidden()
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
private struct CallLine: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "phone.fill")
            .font(.mina(.footnote)).foregroundStyle(MinaTheme.dangerText)
            .fixedSize(horizontal: false, vertical: true)
            .task(id: text) {
                // It comes up, and changes, while a number is typed, and VoiceOver said only the digits.
                do { try await Task.sleep(for: .seconds(0.5)) } catch { return }
                UIAccessibility.post(notification: .announcement, argument: text)
            }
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
        Section("Temperature") {
            MeasureRow(title: "Reading", quantity: .temperature(unit), value: $temperature, opened: opened)
            if let advice = TemperatureAdvice.text(typed: temperature, birthDate: birthDate, on: date) { CallLine(text: advice) }
        }
    }
}
