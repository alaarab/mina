import Foundation

/// What a number field on a sheet measures: how far it goes, and what to say
/// past that.
///
/// Nothing typed is cut off at the limit. 90 milliliters typed into a Mina set
/// to ounces became a 20 oz bottle, counted in the day's total and offered as
/// the next one-tap bottle. Now the number stays, Save is off, and `problem`
/// says why.
enum Quantity: Equatable {
    /// A bottle, or one pumping session.
    case milk(VolumeUnit)
    case stash(VolumeUnit)
    case pounds, kilograms
    /// With no pounds beside them, ounces are the whole weight: some scales show
    /// 118, not 7 lb 6. Beside pounds, 16 and more is a slip, like 7 lb 75.
    case ounces(alone: Bool)
    case length(BodyUnit), head(BodyUnit)
    case temperature(BodyUnit)

    var range: ClosedRange<Double> {
        switch self {
        case .milk(let unit): return 0...unit.maximum
        case .stash(let unit): return 0...unit.maximum * 5
        case .pounds: return 0...60
        case .kilograms: return 0...30
        case .ounces(let alone): return 0...(alone ? 60 * 16 : 15.9)
        case .length(let unit): return 0...(unit.isImperial ? 50 : 127)
        case .head(let unit): return 0...(unit.isImperial ? 25 : 60)
        // What a thermometer can show for a baby. No reading is on both scales.
        case .temperature(let unit): return unit.isImperial ? 90...110 : 32...43
        }
    }

    /// One tap on a stepper.
    var step: Double {
        switch self {
        case .milk(let unit), .stash(let unit): return unit.step
        case .pounds: return 1
        case .kilograms: return 0.05
        case .ounces: return 0.5
        case .length(let unit), .head(let unit): return unit.isImperial ? 0.25 : 0.5
        case .temperature: return 0.1
        }
    }

    /// As shown beside the number, and as it is said.
    var unit: (symbol: String, name: String) {
        switch self {
        case .milk(let unit), .stash(let unit): return (unit.symbol, unit.title.lowercased())
        case .pounds: return ("lb", "pounds")
        case .kilograms: return ("kg", "kilograms")
        case .ounces: return ("oz", "ounces")
        case .length(let unit), .head(let unit): return unit.isImperial ? ("in", "inches") : ("cm", "centimeters")
        case .temperature(let unit): return unit.isImperial ? ("°F", "degrees Fahrenheit") : ("°C", "degrees Celsius")
        }
    }

    // MARK: The limit

    /// Whether this can be saved. A number that is in the log already can stay,
    /// whatever it is: `opened` is what the editor showed at first.
    func takes(_ value: Double, opened: Double? = nil) -> Bool {
        range.contains(Self.shown(value)) || opened.map(Self.shown) == Self.shown(value)
    }

    /// To what a field shows: steps of 0.1 drift, and "20.29" is 20.2884.
    private static func shown(_ value: Double) -> Double { (value * 100).rounded() / 100 }

    /// Why Save is off. Nil too for a number that isn't finished, like the 9 of 98.6.
    func problem(_ value: Double, opened: Double? = nil) -> String? {
        guard !takes(value, opened: opened) else { return nil }
        if let misread = misread(value) { return misread }
        guard value > range.upperBound else { return nil }
        let most = self == .ounces(alone: false) ? "Beside pounds, the most" : "The most"
        return "That is too high. \(most) is \(VolumeUnit.trim(range.upperBound)) \(unit.symbol)."
    }

    /// The unit it was read off in, only where it can hardly be anything else:
    /// 45 may be 45 ml, or 4.5 oz without its point, and 250 oz fills a freezer.
    private func misread(_ value: Double) -> String? {
        let number = VolumeUnit.trim(value)
        switch self {
        case .milk(.ounces) where value <= VolumeUnit.milliliters.maximum && value.truncatingRemainder(dividingBy: 10) == 0:
            return "That looks like milliliters, and Mina is set to ounces: \(number) ml is \(VolumeUnit.ounces.format(ml: value))."
        case .length(.imperial) where Quantity.length(.metric).takes(value), .head(.imperial) where Quantity.head(.metric).takes(value):
            return Measure.length(cm: value, unit: .imperial, label: "").map { "That looks like centimeters, and Mina is set to inches: \(number) cm is \($0)." }
        // Birth weights are given in grams.
        case .kilograms where (1000...30_000).contains(value):
            return Measure.weight(grams: value, unit: .metric).map { "That looks like grams: \(number) g is \($0)." }
        case .pounds where (1000...30_000).contains(value), .ounces where (1000...30_000).contains(value):
            return Measure.weight(grams: value, unit: .imperial).map { "That looks like grams: \(number) g is \($0)." }
        case .temperature(let unit):
            let other: BodyUnit = unit.isImperial ? .metric : .imperial
            guard Quantity.temperature(other).takes(value) else { return nil }
            let (own, read) = (self.unit.symbol, Quantity.temperature(other).unit.symbol)
            return "That looks like \(read), and Mina is set to \(own): \(number) \(read) is \(Measure.temperature(celsius: Measure.celsius(fromDisplay: value, unit: other), unit: unit))."
        default:
            return nil
        }
    }

    // MARK: The other unit

    /// The number in both units, "48 in is 122 cm.", where it may have been read
    /// off in the other one.
    ///
    /// It only converts and never holds up Save: a girl born at 3 lb has it under
    /// every weight, so it says nothing about the number, or her. Nil past the
    /// limit, where `problem` speaks, and for a number that was there already.
    ///
    /// `milk` is a bottle here. What is pumped or stashed varies too much to tell.
    func inOtherUnit(_ value: Double, opened: Double? = nil, birthDate: Date?, on date: Date, calendar: Calendar = .current) -> String? {
        guard value > 0, takes(value), opened.map(Self.shown) != Self.shown(value) else { return nil }
        func fits(_ other: Double, butNot typed: Double, _ kind: GrowthStandards.MeasureKind) -> Bool {
            GrowthStandards.fits(other, butNot: typed, kind: kind, birthDate: birthDate, on: date, calendar: calendar)
        }
        let poundGrams = Measure.gramsPerOunce * 16
        let converted: String?
        switch self {
        case .milk(let unit):
            // Milliliters typed as ounces: 10 and 15, and in her first month 5.
            // Most others are past the limit. 6 to 8 oz are usual later on, and
            // nobody takes 180 ml for ounces.
            let isNewborn = birthDate.flatMap { ChildAge.months(birthDate: $0, on: date, calendar: calendar) }.map { $0 < 1 } ?? false
            guard unit == .ounces, value >= (isNewborn ? 5 : 10) else { return nil }
            converted = VolumeUnit.milliliters.format(ml: unit.milliliters(fromDisplay: value))
        case .pounds:
            guard fits(value, butNot: value * poundGrams / 1000, .weight) else { return nil }
            converted = Measure.weight(grams: value * poundGrams, unit: .metric)
        case .kilograms:
            guard fits(value * poundGrams / 1000, butNot: value, .weight) else { return nil }
            converted = Measure.weight(grams: value * 1000, unit: .imperial)
        case .length(let unit), .head(let unit):
            let kind: GrowthStandards.MeasureKind = self == .length(unit) ? .length : .head
            // Both in cm: what it is as inches, and as centimeters.
            let (asInches, asCM) = (value * Measure.cmPerInch, value)
            guard unit.isImperial ? fits(asCM, butNot: asInches, kind) : fits(asInches, butNot: asCM, kind) else { return nil }
            // Whole centimeters are enough to see it is the wrong unit.
            converted = unit.isImperial ? "\(VolumeUnit.trim(asInches.rounded())) cm" : Measure.length(cm: asCM, unit: .imperial, label: "")
        case .stash, .ounces, .temperature:
            return nil
        }
        return converted.map { "\(VolumeUnit.trim(value)) \(self.unit.symbol) is \($0)." }
    }

    // MARK: Steps

    /// Where a stepper may go. From a number past the limit only back towards it.
    func steps(from value: Double) -> ClosedRange<Double> { min(range.lowerBound, value)...max(range.upperBound, value) }

    /// Where a tap on a stepper goes `to`. From an empty thermometer field the first one
    /// is a usual reading: it is a long way up from 0.
    func nudged(from value: Double, to next: Double) -> Double {
        guard case .temperature(let unit) = self, value == 0 else { return next }
        return unit.isImperial ? 98.6 : 37
    }

    func stepped(_ value: Double, by steps: Double) -> Double {
        let range = self.steps(from: value)
        return min(max(value + steps * step, range.lowerBound), range.upperBound)
    }
}
