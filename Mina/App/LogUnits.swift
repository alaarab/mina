import CoreData
import Foundation

/// A new install starts in its region's units (`Prefs.startUnits`), and may then
/// turn out to be joining a log: Mina was deleted and installed again, it's the
/// same parent's iPad, or a partner opened the invite. The unit settings aren't
/// in the log, but the amounts show which units they were typed in. This phone
/// takes those, so a family that has always read ounces goes on reading ounces,
/// on every phone.
enum LogUnits {
    /// When a log first showed up here. iCloud delivers it in pieces, so the
    /// amounts can trail the baby; a day later the units are what this parent is
    /// used to, and stay.
    static let logSeenKey = "units.logSeen"
    private static let settlingTime: TimeInterval = 24 * 3600

    static func match(_ baby: Baby, in context: NSManagedObjectContext, now: Date = .now) {
        let defaults = Prefs.defaults
        guard var guess = defaults.dictionary(forKey: Prefs.guessedUnitsKey) as? [String: String] else { return }
        let seen = defaults.object(forKey: logSeenKey) as? Date ?? now
        defaults.set(seen, forKey: logSeenKey)
        guard now.timeIntervalSince(seen) < settlingTime else { return Prefs.keepUnits() }

        let request = LogEntry.request(for: baby, from: .distantPast)
        request.fetchLimit = 500
        let entries = (try? context.fetch(request)) ?? []
        let here = entries.filter { $0.deviceID == Prefs.deviceID }, elsewhere = entries.filter { $0.deviceID != Prefs.deviceID }
        // Chosen in Settings, or already typed in on this phone: never change units under someone using them.
        guess = guess.filter { defaults.string(forKey: $0.key) == $0.value }
        if volume(of: here) != nil { guess[Prefs.unitKey] = nil }
        if body(of: here) != nil { guess[Prefs.bodyUnitKey] = nil }

        func take(_ typed: String?, else implied: String?, for key: String) {
            guard let current = guess[key] else { return }
            let unit = typed ?? implied ?? current
            if unit != current { defaults.set(unit, forKey: key) }
            guess[key] = typed == nil ? unit : nil
        }
        // Ounces and pounds came together as the only defaults through 1.1.1, so
        // one says the other when a log has only bottles, or only weights.
        let typedVolume = volume(of: elsewhere), typedBody = body(of: elsewhere)
        take(typedVolume?.rawValue, else: typedBody == .imperial ? VolumeUnit.ounces.rawValue : nil, for: Prefs.unitKey)
        take(typedBody?.rawValue, else: typedVolume == .ounces ? BodyUnit.imperial.rawValue : nil, for: Prefs.bodyUnitKey)
        if guess.isEmpty { Prefs.keepUnits() } else { defaults.set(guess, forKey: Prefs.guessedUnitsKey) }
    }

    // MARK: Reading them back

    /// Milliliters are typed whole. An ounce is 29.5735 of them, so ounces never
    /// come out whole. Nil without amounts, or with as many of each.
    static func volume(of entries: [LogEntry]) -> VolumeUnit? {
        most(entries.filter { [.bottle, .pumping, .stash].contains($0.kind) && $0.amountML != 0 }
            .map { isWhole($0.amountML) ? .milliliters : .ounces })
    }

    /// Kilograms come out as whole grams and an ounce is 28.3495. For a
    /// temperature, the scale it is a round tenth in; 38 °C is also 100.4 °F, so
    /// that one says nothing.
    static func body(of entries: [LogEntry]) -> BodyUnit? {
        most(entries.compactMap { entry in
            if entry.kind == .growth, entry.weightGrams > 0 { return isWhole(entry.weightGrams) ? .metric : .imperial }
            guard entry.kind == .temperature, entry.temperatureC > 0 else { return nil }
            let celsius = isWhole(entry.temperatureC * 10), fahrenheit = isWhole((entry.temperatureC * 9 / 5 + 32) * 10)
            return celsius == fahrenheit ? nil : celsius ? .metric : .imperial
        })
    }

    private static func isWhole(_ value: Double) -> Bool { abs(value - value.rounded()) < 0.000_001 }

    private static func most<Unit: Hashable>(_ votes: [Unit]) -> Unit? {
        let counts = Dictionary(votes.map { ($0, 1) }, uniquingKeysWith: +).sorted { $0.value > $1.value }
        guard let first = counts.first, counts.count == 1 || first.value > counts[1].value else { return nil }
        return first.key
    }
}
