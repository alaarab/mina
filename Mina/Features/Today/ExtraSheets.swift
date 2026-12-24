import CoreData
import SwiftUI

/// One sheet for the less frequent kinds: pumping, growth, medicine, tummy
/// time and temperature. Bath needs no sheet; it logs on tap.
struct ExtraSheet: View {
    let kind: EntryKind
    let unit: VolumeUnit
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
    @State private var dose = ""
    @State private var stashAdding = true
    @State private var food = ""
    @State private var allergens: Set<String> = []
    @State private var saved = false
    @State private var error: String?

    private static let commonAllergens = ["Milk", "Egg", "Peanut", "Tree nut", "Soy", "Wheat", "Sesame", "Fish", "Shellfish"]

    private let bodyUnit = Prefs.bodyUnit

    init(kind: EntryKind, unit: VolumeUnit, onSave: @escaping (EntryDraft) throws -> Void) {
        self.kind = kind
        self.unit = unit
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
                        VolumeRow(value: $amount, unit: unit)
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
                        VolumeRow(value: $amount, unit: unit, maximum: unit.maximum * 5)
                    }
                case .solid:
                    Section("Food") {
                        TextField("Avocado, oatmeal, banana…", text: $food)
                    }
                    Section("Common allergens") {
                        ForEach(Self.commonAllergens, id: \.self) { allergen in
                            Toggle(allergen, isOn: Binding(get: { allergens.contains(allergen) }, set: { on in
                                if on { allergens.insert(allergen) } else { allergens.remove(allergen) }
                            }))
                        }
                    }
                case .growth:
                    GrowthFields(growth: $growth)
                case .medicine:
                    Section("Medicine") {
                        TextField("Name", text: $medicine)
                        TextField("Dose", text: $dose)
                    }
                case .tummyTime:
                    Section("Tummy time") {
                        Stepper("\(minutes) min", value: $minutes, in: 1...60)
                    }
                case .temperature:
                    TemperatureFields(temperature: $temperature, unit: bodyUnit)
                default:
                    EmptyView()
                }
                Section {
                    DatePicker(kind == .tummyTime ? "Started" : "When", selection: Binding(get: { start }, set: { chosen = $0 }),
                               in: ...Date.now.addingTimeInterval(-length), displayedComponents: [.date, .hourAndMinute])
                    TextField("Note (optional)", text: $note, axis: .vertical).lineLimit(1...4)
                }
            }
            .navigationTitle(kind.title)
            .navigationBarTitleDisplayMode(.inline)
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
        .interactiveDismissDisabled(!note.isEmpty || !food.isEmpty || !growth.isEmpty || medicine != (suggestedMedicine ?? "") || !dose.isEmpty)
    }

    private func suggestMedicine() {
        guard kind == .medicine, suggestedMedicine == nil else { return }
        // The baby on Today, chosen the way RootView chooses it.
        let baby = PersistenceController.shared.preferredBaby(from: (try? context.fetch(Baby.request())) ?? [])
        let name = MedicineName.suggested(for: baby, in: context)
        suggestedMedicine = name
        medicine = name
    }

    /// Tummy time is logged once it's over, so it counts back from now; everything else just happened.
    private var length: TimeInterval { kind == .tummyTime ? Double(minutes) * 60 : 0 }
    private var start: Date { EntryInput.finishedStart(chosen, length: length, now: chosen == nil ? opened : .now) }

    private var canSave: Bool {
        switch kind {
        case .solid: return !food.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .medicine: return !medicine.trimmingCharacters(in: .whitespaces).isEmpty
        case .growth: return !growth.isEmpty && growth.problem == nil
        case .stash: return amount > 0
        case .temperature: return TemperatureFields.range(bodyUnit).contains(EntryInput.tenths(temperature))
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
            try onSave(draft)
            saved = true
            dismiss()
        } catch { self.error = error.localizedDescription }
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
    static func name(in label: String) -> String {
        (label.components(separatedBy: " · ").first ?? "")
            .split(whereSeparator: \.isWhitespace)
            .prefix { word in word.first { $0.isLetter || $0.isNumber }?.isNumber != true }
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,;:·-–—("))
    }
}

// MARK: Measurements

/// A measurement to type, with a stepper for the last nudge.
struct MeasureRow: View {
    let title: String
    let symbol: String
    let unitName: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    /// The most that can be typed, where that isn't the top of the range.
    var longest: Double?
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
    }

    @ViewBuilder
    private var input: some View {
        NumberField(title: "\(title) in \(unitName)", value: $value, maximum: longest ?? range.upperBound)
            .font(.mina(.title3, weight: .semibold))
            .multilineTextAlignment(.trailing)
        Text(symbol).foregroundStyle(MinaTheme.textMuted).accessibilityHidden(true)
        Stepper(title, value: $value, in: range, step: step).labelsHidden()
    }
}

/// Pumped or stashed milk. Nobody should have to step up to a 40 oz freezer
/// stash, and 2.25 oz falls between the steps.
struct VolumeRow: View {
    @Binding var value: Double
    let unit: VolumeUnit
    var maximum: Double?

    var body: some View {
        MeasureRow(title: "Amount", symbol: unit.symbol, unitName: unit.title.lowercased(), value: $value, range: 0...(maximum ?? unit.maximum), step: unit.step)
    }
}

/// Weight, length and head, for a new growth entry and for fixing one.
struct GrowthFields: View {
    @Binding var growth: GrowthInput
    private var imperial: Bool { growth.unit.isImperial }

    var body: some View {
        Section("Weight") {
            if imperial {
                MeasureRow(title: "Pounds", symbol: "lb", unitName: "pounds", value: $growth.fields.pounds, range: 0...60, step: 1)
                MeasureRow(title: "Ounces", symbol: "oz", unitName: "ounces", value: $growth.fields.ounces, range: 0...15.9, step: 0.5)
            } else {
                MeasureRow(title: "Weight", symbol: "kg", unitName: "kilograms", value: $growth.fields.kilograms, range: 0...GrowthInput.mostKilograms, step: 0.05, longest: EntryInput.anyMeasurement)
                if let problem = growth.problem {
                    Text(problem).font(.mina(.footnote)).foregroundStyle(MinaTheme.textSecondary)
                }
            }
        }
        Section("Length and head") {
            lengthRow("Length", $growth.fields.length, longest: imperial ? 50 : 127)
            lengthRow("Head", $growth.fields.head, longest: imperial ? 25 : 60)
        }
    }

    private func lengthRow(_ title: String, _ value: Binding<Double>, longest: Double) -> some View {
        MeasureRow(title: title, symbol: imperial ? "in" : "cm", unitName: imperial ? "inches" : "centimeters",
                   value: value, range: 0...longest, step: imperial ? 0.25 : 0.5)
    }
}

/// A temperature and, at the guide's line, what to do about it.
struct TemperatureFields: View {
    @Binding var temperature: Double
    let unit: BodyUnit

    static func range(_ unit: BodyUnit) -> ClosedRange<Double> { EntryInput.temperatures(imperial: unit.isImperial) }

    var body: some View {
        Section("Temperature") {
            MeasureRow(title: "Reading", symbol: unit.isImperial ? "°F" : "°C", unitName: unit.isImperial ? "degrees Fahrenheit" : "degrees Celsius",
                       value: $temperature, range: Self.range(unit), step: 0.1, longest: EntryInput.anyMeasurement)
            if let problem = EntryInput.temperatureProblem(temperature, imperial: unit.isImperial) {
                Text(problem).font(.mina(.footnote)).foregroundStyle(MinaTheme.textSecondary)
            }
            if EntryInput.isFever(typed: temperature) {
                Label("100.4 °F / 38 °C or higher under 3 months old is a call to the doctor, day or night.", systemImage: "phone.fill")
                    .font(.mina(.footnote)).foregroundStyle(MinaTheme.dangerText)
            }
        }
    }
}
