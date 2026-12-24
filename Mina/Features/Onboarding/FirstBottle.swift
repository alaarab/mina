import Foundation

/// What the first bottle starts at, on the sheet, the widget and the Watch:
/// the middle of the guide's range for her age. Without it they start at 3 oz,
/// more than the guide gives a two-day-old. After that it is the last amount.
enum FirstBottle {
    static func milliliters(birthDate: Date, unit: VolumeUnit, now: Date = .now, calendar: Calendar = .current) -> Double? {
        guard let range = Guidance.stage(birthDate: birthDate, on: now, calendar: calendar).expectation.mlPerFeed else { return nil }
        let step: Double = unit == .ounces ? 0.5 : 10
        let middle = unit.display(ml: (range.lowerBound + range.upperBound) / 2)
        return unit.milliliters(fromDisplay: (middle / step).rounded() * step)
    }

    /// Leaves an amount this phone already has alone.
    static func start(birthDate: Date, now: Date = .now, in defaults: UserDefaults = Prefs.defaults) {
        guard defaults.object(forKey: Prefs.lastBottleKey) == nil, let ml = milliliters(birthDate: birthDate, unit: Prefs.unit, now: now) else { return }
        defaults.set(ml, forKey: Prefs.lastBottleKey)
    }
}
