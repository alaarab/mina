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
    static func start(birthDate: Date?, babyID: UUID? = nil, last: Double? = nil, now: Date = .now, in defaults: UserDefaults = Prefs.defaults) {
        guard isOpen(in: defaults), let ml = last ?? birthDate.flatMap({ milliliters(birthDate: $0, unit: Prefs.unit, now: now) }),
              ml != defaults.object(forKey: Prefs.lastBottleKey) as? Double || defaults.string(forKey: Prefs.lastBottleBabyKey) != babyID?.uuidString else { return }
        defaults.set(babyID?.uuidString, forKey: Prefs.lastBottleBabyKey)
        defaults.set(ml, forKey: Prefs.guessedBottleKey)
        defaults.set(ml, forKey: Prefs.lastBottleKey)
    }

    static func last(for baby: Baby? = nil, local: Bool, now: Date, in context: NSManagedObjectContext) -> LogEntry? {
        let request = LogEntry.request()
        var parts = [NSPredicate(format: "kindRaw == %@ AND amountML > 0 AND startedAt <= %@", EntryKind.bottle.rawValue, Logbook.latestFeedStart(now: now) as NSDate)]
        if let baby { parts.append(NSPredicate(format: "baby == %@", baby)) }
        if local { parts.append(NSPredicate(format: "deviceID == %@", Prefs.deviceID)) }
        request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: parts)
        request.fetchLimit = 1
        return (try? context.fetch(request))?.first
    }

    static func remembered(in context: NSManagedObjectContext) -> LogEntry? {
        guard let ml = Prefs.defaults.object(forKey: Prefs.lastBottleKey) as? Double, ml > 0 else { return nil }
        let request = LogEntry.request()
        let amount = NSPredicate(format: "kindRaw == %@ AND amountML == %@", EntryKind.bottle.rawValue, NSNumber(value: ml))
        request.predicate = isOpen(in: Prefs.defaults) ? amount : NSCompoundPredicate(andPredicateWithSubpredicates: [amount, NSPredicate(format: "deviceID == %@", Prefs.deviceID)])
        request.fetchLimit = 1
        return (try? context.fetch(request))?.first
    }

    static func isAhead(now: Date, in context: NSManagedObjectContext) -> Bool {
        guard let at = remembered(in: context)?.startedAt else { return false }
        return at > Logbook.latestFeedStart(now: now)
    }

    /// After every change to the log, from either phone. An 8 oz typed for 1 and
    /// put right since, here or by the other parent, was still what one tap on
    /// the widget logged next.
    static func match(_ baby: Baby, in context: NSManagedObjectContext, now: Date = .now) {
        if let ours = last(local: true, now: now, in: context) {
            if ours.amountML != Prefs.defaults.object(forKey: Prefs.lastBottleKey) as? Double || ours.baby?.id != Prefs.lastBottleBabyID || isOpen(in: Prefs.defaults) {
                Prefs.rememberBottle(ml: ours.amountML, for: ours.baby?.id)
            }
        } else {
            if isAhead(now: now, in: context) { Prefs.defaults.removeObject(forKey: Prefs.lastBottleKey) }
            guard isOpen(in: Prefs.defaults) else { return }
            start(birthDate: baby.birthDate, babyID: baby.id, last: last(for: baby, local: false, now: now, in: context)?.amountML, now: now)
        }
    }

    private static func isOpen(in defaults: UserDefaults) -> Bool {
        guard let stored = defaults.object(forKey: Prefs.lastBottleKey) as? Double else { return true }
        return stored == defaults.object(forKey: Prefs.guessedBottleKey) as? Double
    }
}
