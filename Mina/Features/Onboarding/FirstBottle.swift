import CoreData
import Foundation

/// What the first bottle starts at, on the sheet, the widget and the Watch:
/// her last one, if this phone joined a log that has any, else the middle of
/// the guide's range for her age. Without it they start at 3 oz, more than the
/// guide gives a two-day-old. After that it is the last bottle logged here.
enum FirstBottle {
    static func milliliters(birthDate: Date, unit: VolumeUnit, now: Date = .now, calendar: Calendar = .current) -> Double? {
        guard let range = Guidance.stage(birthDate: birthDate, on: now, calendar: calendar).expectation.mlPerFeed else { return nil }
        let step: Double = unit == .ounces ? 0.5 : 10
        let middle = unit.display(ml: (range.lowerBound + range.upperBound) / 2)
        return unit.milliliters(fromDisplay: (middle / step).rounded() * step)
    }

    /// Leaves an amount logged on this phone alone.
    static func start(birthDate: Date?, last: Double? = nil, now: Date = .now, in defaults: UserDefaults = Prefs.defaults) {
        guard isOpen(in: defaults), let ml = last ?? birthDate.flatMap({ milliliters(birthDate: $0, unit: Prefs.unit, now: now) }),
              ml != defaults.object(forKey: Prefs.lastBottleKey) as? Double else { return }
        defaults.set(ml, forKey: Prefs.guessedBottleKey)
        defaults.set(ml, forKey: Prefs.lastBottleKey)
    }

    /// After every change to the log, from either phone. An 8 oz typed for 1 and
    /// put right since, here or by the other parent, was still what one tap on
    /// the widget logged next.
    static func match(_ baby: Baby, in context: NSManagedObjectContext, now: Date = .now) {
        func last(_ which: NSPredicate) -> Double? {
            let request = LogEntry.request()
            request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [NSPredicate(format: "kindRaw == %@ AND amountML > 0", EntryKind.bottle.rawValue), which])
            request.fetchLimit = 1
            return (try? context.fetch(request))?.first?.amountML
        }
        if let ours = last(NSPredicate(format: "deviceID == %@", Prefs.deviceID)) {
            if ours != Prefs.defaults.object(forKey: Prefs.lastBottleKey) as? Double { Prefs.rememberBottle(ml: ours) }
        } else if isOpen(in: Prefs.defaults) {
            start(birthDate: baby.birthDate, last: last(NSPredicate(format: "baby == %@", baby)), now: now)
        }
    }

    private static func isOpen(in defaults: UserDefaults) -> Bool {
        guard let stored = defaults.object(forKey: Prefs.lastBottleKey) as? Double else { return true }
        return stored == defaults.object(forKey: Prefs.guessedBottleKey) as? Double
    }
}
