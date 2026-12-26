import Foundation

/// The rules behind the logging sheets and the editor, kept free of SwiftUI
/// and Core Data so they can be tested on their own.
enum EntryInput {
    // MARK: Numbers

    struct Volume {
        let unit: VolumeUnit
        let stored: Double
        var shown: Double { unit.display(ml: stored) }

        init(ml: Double, unit: VolumeUnit = Prefs.unit) {
            self.unit = unit
            stored = abs(ml)
        }

        func milliliters(_ value: Double) -> Double {
            value == shown ? stored : unit.milliliters(fromDisplay: value)
        }
    }

    /// Reads what the decimal pad types in any region: "4.5", "4,5", "٤٫٥".
    /// Nil when it isn't one plain number, zero for a lone separator on the
    /// way to ".5".
    static func number(_ text: String) -> Double? {
        var plain = ""
        for character in text.trimmingCharacters(in: .whitespaces) {
            if let digit = character.wholeNumberValue, (0...9).contains(digit) {
                plain += String(digit)
            } else if ".,٫".contains(character), !plain.contains(".") {
                plain += "."
            } else {
                return nil
            }
        }
        return plain == "." ? 0 : Double(plain)
    }

    /// How a number field shows a value; zero is left to the placeholder.
    static func text(_ value: Double) -> String { value == 0 ? "" : VolumeUnit.trim(value) }

    /// One keystroke in a number field: what it should show, and the value it
    /// now stands for. An emptied field is zero, not the number that was there
    /// before; a keystroke that makes no number, or one no field could mean, is
    /// taken back. Whether the number can be saved is for `Quantity` to say.
    static func typed(_ text: String, replacing old: String) -> (text: String, value: Double) {
        if text.trimmingCharacters(in: .whitespaces).isEmpty { return ("", 0) }
        guard let value = number(text), value < 100_000 else {
            return number(old).map { (old, $0) } ?? ("", 0)
        }
        return (text, value)
    }

    /// What there is, and what counts already. Milk logged under Pump and then added here
    /// again was in the stash twice, and nothing in the sheet said so.
    static func stash(ml: Double, unit: VolumeUnit) -> String {
        (ml == 0 ? "The stash is empty." : "In the stash now: \(unit.format(ml: ml)).")
            + " What you log under Pump goes in by itself. Bottles don't take any out, so log what you use here."
    }

    // MARK: Temperature

    /// The tenth of a degree on screen. Stepping by 0.1 drifts, so 98.6 stepped
    /// up to "100.4" is really 100.3999….
    static func tenths(_ value: Double) -> Double { (value * 10).rounded() / 10 }

    /// A stored temperature the way a thermometer showed it; zero when there is none.
    static func reading(celsius: Double, imperial: Bool) -> Double {
        celsius > 0 ? Measure.temperatureValue(celsius: celsius, imperial: imperial) : 0
    }

    private static let feverC = 38.0

    static func isFever(celsius: Double, unit: BodyUnit = Prefs.bodyUnit) -> Bool {
        isFever(reading(celsius: celsius, imperial: unit.isImperial), imperial: unit.isImperial)
    }

    /// First stored Double that displays as a fever, including rounding in the conversion to °F.
    static var minimumFeverC: Double {
        let unit = Prefs.bodyUnit
        var low = feverC - 1, high = feverC
        for _ in 0..<Double.significandBitCount {
            let middle = (low + high) / 2
            if isFever(celsius: middle, unit: unit) { high = middle } else { low = middle }
        }
        return high
    }

    /// Whether the reading on screen is at the guide's line for a call to the
    /// doctor: 100.4 °F or 38 °C, as in `Guidance`.
    static func isFever(_ displayed: Double, imperial: Bool) -> Bool {
        tenths(displayed) >= (imperial ? 100.4 : feverC)
    }

    /// Whether what was typed is a fever on the scale it was read from. 38.5
    /// typed into a Mina set to °F is one as well.
    static func isFever(typed displayed: Double) -> Bool {
        BodyUnit.allCases.contains { Quantity.temperature($0).takes(displayed) && isFever(displayed, imperial: $0.isImperial) }
    }

    // MARK: Times

    struct FinishedSession {
        var chosen: Date?
        private(set) var minutes: Int
        var length: TimeInterval { Double(minutes) * 60 }

        mutating func setMinutes(_ value: Int, now: Date) {
            minutes = value
            if let chosen { self.chosen = finishedStart(chosen, length: length, now: now) }
        }

        func start(opened: Date, now: Date) -> Date {
            finishedStart(chosen, length: length, now: chosen == nil ? opened : now)
        }
    }

    /// When a session of this length started, given that it is already over.
    /// No chosen start means "she just finished", so it counts back from now.
    static func finishedStart(_ chosen: Date?, length: TimeInterval, now: Date) -> Date {
        let latest = now.addingTimeInterval(-length)
        return min(chosen ?? latest, latest)
    }

    /// The time after a tap on "-15m" or "+5m", as far as it goes: nothing is logged
    /// for a time still to come, and she can't wake up before she fell asleep.
    static func moved(_ date: Date, by minutes: Int, in range: ClosedRange<Date>) -> Date {
        min(max(date.addingTimeInterval(Double(minutes) * 60), range.lowerBound), range.upperBound)
    }

    /// Whether such a tap has a minute to move it by.
    static func canMove(_ date: Date, by minutes: Int, in range: ClosedRange<Date>) -> Bool {
        (minutes < 0 ? date.timeIntervalSince(range.lowerBound) : range.upperBound.timeIntervalSince(date)) >= 60
    }

    /// What the stepper shows for a session, and its exact length.
    static func session(from start: Date, to end: Date) -> (minutes: Int, length: TimeInterval) {
        let length = max(0, end.timeIntervalSince(start))
        return (max(1, Int((length / 60).rounded())), length)
    }

    /// How late the editor lets a time be: now, or where the entry was when it
    /// `opened`, which can be ahead. Now moves on while the editor is open.
    static func latest(_ opened: Date, now: Date) -> Date { max(opened, now) }

    /// A running nursing timer's side log ("left:1000|right:1600") after its
    /// start, or the side it started on, was corrected. The first stamp has to
    /// follow the start, or the split at the end wouldn't add up.
    static func sideLog(_ log: String, start: Date, side: String?) -> String {
        var segments = log.split(separator: "|").map(String.init)
        guard let first = segments.first?.split(separator: ":").first else { return log }
        segments[0] = "\(side ?? String(first)):\(Int(start.timeIntervalSince1970))"
        return segments.joined(separator: "|")
    }
}

// MARK: A picture on its way

enum PhotoPreparation {
    static func remove(_ job: Task<Void, Never>?, photo: inout EntryPhoto?, preparing: inout Bool) {
        job?.cancel()
        preparing = false
        photo = nil
    }

    static func load(_ prepare: @MainActor () async -> EntryPhoto?, apply: (EntryPhoto?) -> Void) async {
        let prepared = await prepare()
        guard !Task.isCancelled else { return }
        apply(prepared)
    }
}

// MARK: Two phones, one entry

extension EntryDraft {
    /// The picker can show a later wake time just because bedtime moved.
    /// Leave an untouched end for the merge to put in order.
    mutating func editSleep(ongoing: Bool, wake: Date?, latest: Date) {
        if ongoing { endedAt = nil }
        else if let wake { endedAt = min(wake, latest) }
    }

    /// A picture added or replaced since the editor opened. One taken with the
    /// camera is nowhere else yet, not even in Photos.
    func hasNewPhoto(since opened: EntryDraft) -> Bool { photo != nil && photo?.thumb != opened.photo?.thumb }

    /// What the parent changed since the editor `opened`, on the entry as it is
    /// `now`. The other phone may have corrected the amount or stopped the timer
    /// in between, and saving a time must not put the old amount back. When both
    /// changed the same thing, this draft wins.
    func changes(since opened: EntryDraft, on now: EntryDraft) -> EntryDraft {
        var result = now
        func take<Value: Equatable>(_ field: WritableKeyPath<EntryDraft, Value>) {
            if self[keyPath: field] != opened[keyPath: field] { result[keyPath: field] = self[keyPath: field] }
        }
        // Counting back from now and forth again can miss by a microsecond,
        // which nobody typed.
        let moved = abs(startedAt.timeIntervalSince(opened.startedAt)) >= 0.001
        if moved { result.startedAt = startedAt }
        take(\.amountML)
        take(\.side)
        take(\.diaper)
        take(\.note)
        take(\.weightGrams)
        take(\.lengthCM)
        take(\.headCM)
        take(\.temperatureC)
        take(\.photo)
        if kind == .solid {
            // One column, two things on screen.
            let mine = SolidMetadata.decode(label), before = SolidMetadata.decode(opened.label), theirs = SolidMetadata.decode(now.label)
            let food = mine.food == before.food ? theirs.food : mine.food
            let allergens = mine.allergens == before.allergens ? theirs.allergens : mine.allergens
            if food != theirs.food || allergens != theirs.allergens { result.label = SolidMetadata.encode(food: food, allergens: allergens) }
        } else {
            take(\.label)
        }

        if kind == .nursing || kind == .tummyTime, let end = endedAt {
            // These are a start and a length: moving the start moves the end.
            let length = end.timeIntervalSince(startedAt)
            let kept = opened.endedAt.map { abs($0.timeIntervalSince(opened.startedAt) - length) < 0.001 } ?? false
            if !kept {
                result.endedAt = result.startedAt.addingTimeInterval(length)
            } else if let theirs = now.endedAt, result.startedAt != now.startedAt {
                result.endedAt = result.startedAt.addingTimeInterval(theirs.timeIntervalSince(now.startedAt))
            }
        } else {
            take(\.endedAt)
        }
        if let end = result.endedAt { result.endedAt = max(end, result.startedAt) }

        // A timer keeps its side log in the label while it runs, and may have
        // switched, stopped or been set running again since.
        // Going by the entry as it is `now`: the second tap of a double tap on
        // Save corrects nothing, and the split of the first stays.
        let corrected = side != opened.side && side != now.side, isEdited = corrected || result.startedAt != now.startedAt
        // While it ran the editor asked only for the side she started on. One
        // it opened as "both" was corrected on purpose.
        if kind == .nursing, now.side == .both, opened.side != .both, opened.endedAt == nil || now.endedAt == nil { result.side = .both }
        if kind == .nursing, now.endedAt == nil, result.endedAt == nil, isEdited {
            result.label = EntryInput.sideLog(now.label, start: result.startedAt, side: corrected && side != .both ? side?.rawValue : nil)
        } else if kind == .nursing, now.endedAt == nil && result.endedAt != nil || opened.endedAt == nil && now.endedAt != nil && isEdited {
            result.label = "" // The log, or the split, no longer describes the session.
        }
        return result
    }
}

/// Weight, length and head in the family's units, as the fields show them. A
/// measurement nobody touched gives back exactly what was stored, so opening an
/// entry to fix one never rounds the others.
struct GrowthInput: Equatable {
    struct Fields: Equatable {
        var pounds = 0.0
        var ounces = 0.0
        var kilograms = 0.0
        var length = 0.0
        var head = 0.0
    }

    let unit: BodyUnit
    var fields: Fields
    /// The fields when the sheet opened.
    let shown: Fields
    private let stored: (grams: Double, length: Double, head: Double)

    init(grams: Double = 0, lengthCM: Double = 0, headCM: Double = 0, unit: BodyUnit) {
        var fields = Fields()
        if unit.isImperial {
            // Round before splitting, or 15.96 oz would show as "7 lb 16 oz".
            let ounces = EntryInput.tenths(grams / Measure.gramsPerOunce)
            fields.pounds = (ounces / 16).rounded(.down)
            fields.ounces = EntryInput.tenths(ounces - fields.pounds * 16)
            fields.length = (lengthCM / Measure.cmPerInch * 4).rounded() / 4
            fields.head = (headCM / Measure.cmPerInch * 4).rounded() / 4
        } else {
            fields.kilograms = (grams / 10).rounded() / 100
            fields.length = EntryInput.tenths(lengthCM)
            fields.head = EntryInput.tenths(headCM)
        }
        self.unit = unit
        self.fields = fields
        shown = fields
        stored = (grams, lengthCM, headCM)
    }

    var grams: Double {
        if fields.pounds == shown.pounds, fields.ounces == shown.ounces, fields.kilograms == shown.kilograms { return stored.grams }
        return unit.isImperial ? (fields.pounds * 16 + fields.ounces) * Measure.gramsPerOunce : fields.kilograms * 1000
    }
    var lengthCM: Double { fields.length == shown.length ? stored.length : Measure.cm(fromDisplay: fields.length, unit: unit) }
    var headCM: Double { fields.head == shown.head ? stored.head : Measure.cm(fromDisplay: fields.head, unit: unit) }

    var ounces: Quantity { .ounces(alone: fields.pounds == 0) }

    /// Whether every field can be saved: each is within its limit, or as it was.
    var isWithinLimits: Bool {
        let weight = unit.isImperial
            ? Quantity.pounds.takes(fields.pounds, opened: shown.pounds) && ounces.takes(fields.ounces, opened: shown.ounces)
            : Quantity.kilograms.takes(fields.kilograms, opened: shown.kilograms)
        return weight && Quantity.length(unit).takes(fields.length, opened: shown.length) && Quantity.head(unit).takes(fields.head, opened: shown.head)
    }

    /// A weight typed in ounces only, the way the log will show it: "118 oz is 7 lb 6 oz."
    var ouncesInPounds: String? {
        guard unit.isImperial, fields.pounds == 0, fields.ounces >= 16, ounces.takes(fields.ounces) else { return nil }
        return Measure.weight(grams: grams, unit: unit).map { "\(VolumeUnit.trim(fields.ounces)) oz is \($0)." }
    }

    /// Pounds that may be kilograms: "3.25 lb is 1.47 kg." Nobody types
    /// kilograms into both fields.
    func poundsInKilograms(birthDate: Date?, on date: Date, calendar: Calendar = .current) -> String? {
        guard fields.ounces == 0 else { return nil }
        return Quantity.pounds.inOtherUnit(fields.pounds, opened: shown.pounds, birthDate: birthDate, on: date, calendar: calendar)
    }

    /// Nothing measured: not an entry yet.
    var isEmpty: Bool { grams <= 0 && lengthCM <= 0 && headCM <= 0 }

    static func == (a: GrowthInput, b: GrowthInput) -> Bool { a.unit == b.unit && a.fields == b.fields && a.stored == b.stored }
}
