import Foundation

/// Silences this phone: no feed alarm, no feed reminder, no partner alerts.
/// Two ways in: a pause from Today ("quiet for 3 hours", "until 7 AM", "until
/// I turn it back on") and a nightly window in Settings. Per phone, so each
/// parent quiets their own; the Sunday digest is unaffected.
enum Quiet {
    static let untilKey = "quiet.until"
    static let pausedAtKey = "quiet.pausedAt"
    static let morningAfterKey = "quiet.morningAfter"
    static let hoursOnKey = "quiet.hours.on"
    static let hoursStartKey = "quiet.hours.start"
    static let hoursEndKey = "quiet.hours.end"
    static let hoursSkippedUntilKey = "quiet.hours.skippedUntil"
    static let morningHour = 7

    enum Pause: String, CaseIterable, Identifiable {
        case hour, threeHours, morning, indefinite
        var id: String { rawValue }
        var title: String {
            switch self {
            case .hour: return "1 hour"
            case .threeHours: return "3 hours"
            case .morning: return "Until \(Format.time(until(from: .now)))"
            case .indefinite: return "Until I turn it back on"
            }
        }
        func until(from now: Date, calendar: Calendar = .current) -> Date {
            switch self {
            case .hour: return now.addingTimeInterval(3600)
            case .threeHours: return now.addingTimeInterval(3 * 3600)
            case .morning: return calendar.nextDate(after: now, matching: DateComponents(hour: morningHour, minute: 0), matchingPolicy: .nextTime) ?? now.addingTimeInterval(8 * 3600)
            case .indefinite: return .distantFuture
            }
        }
    }

    /// End of a manual pause; `.distantFuture` means until resumed by hand.
    static var until: Date? {
        get { until() }
        set {
            Prefs.defaults.set(newValue, forKey: untilKey)
            Prefs.defaults.removeObject(forKey: morningAfterKey)
        }
    }

    /// "Until 7 AM", tapped at the gate in New York, was noon in London, and nothing rang
    /// there all morning. It ends at whichever 7 AM comes first.
    static func until(calendar: Calendar = .current) -> Date? {
        guard let until = Prefs.defaults.object(forKey: untilKey) as? Date else { return nil }
        return (Prefs.defaults.object(forKey: morningAfterKey) as? Date).map { min(until, Pause.morning.until(from: $0, calendar: calendar)) } ?? until
    }

    /// When it began.
    static var pausedAt: Date? {
        get { Prefs.defaults.object(forKey: pausedAtKey) as? Date }
        set { Prefs.defaults.set(newValue, forKey: pausedAtKey) }
    }
    static var hoursOn: Bool {
        get { Prefs.defaults.bool(forKey: hoursOnKey) }
        set { Prefs.defaults.set(newValue, forKey: hoursOnKey) }
    }
    /// Minutes after midnight; end may be before start (wraps past midnight).
    static var hoursStart: Int {
        get { Prefs.defaults.object(forKey: hoursStartKey) as? Int ?? 22 * 60 }
        set { Prefs.defaults.set(newValue, forKey: hoursStartKey) }
    }
    static var hoursEnd: Int {
        get { Prefs.defaults.object(forKey: hoursEndKey) as? Int ?? morningHour * 60 }
        set { Prefs.defaults.set(newValue, forKey: hoursEndKey) }
    }

    /// Set by turning alerts back on during quiet hours: the end of the night
    /// that was cut short. The next night is quiet again.
    static var hoursSkippedUntil: Date? {
        get { Prefs.defaults.object(forKey: hoursSkippedUntilKey) as? Date }
        set { Prefs.defaults.set(newValue, forKey: hoursSkippedUntilKey) }
    }

    static func inHours(_ date: Date, calendar: Calendar = .current) -> Bool {
        guard hoursOn, isInWindow(date, calendar: calendar) else { return false }
        guard let skipped = hoursSkippedUntil else { return true }
        // Flown west since, 7 AM there is 4 AM here, and the rest of this night is meant too.
        return date >= (isInWindow(skipped, calendar: calendar) ? hoursEnd(after: skipped, calendar: calendar) : skipped)
    }

    private static func isInWindow(_ date: Date, calendar: Calendar) -> Bool {
        let hours = ShiftBlock(name: "", deviceID: "", startMinute: hoursStart, endMinute: hoursEnd)
        return Shifts.block(among: [hours], at: date, by: calendar) != nil
    }

    /// True when nothing should ring or post at `date` on this phone.
    static func isQuiet(at date: Date = .now, calendar: Calendar = .current) -> Bool {
        if let until = until(calendar: calendar), until > date { return true }
        return inHours(date, calendar: calendar)
    }

    /// The banner text, or nil when this phone is not quiet right now.
    static func label(now: Date = .now, calendar: Calendar = .current) -> String? {
        guard let end = end(now: now, calendar: calendar) else { return nil }
        if end == .distantFuture { return "Quiet until you turn it back on" }
        return "\(end == until(calendar: calendar) ? "Quiet" : "Quiet hours") until \(Format.time(end))"
    }

    /// When the quiet there is now ends, or nil when there is none.
    static func end(now: Date = .now, calendar: Calendar = .current) -> Date? {
        if let until = until(calendar: calendar), until > now { return until }
        return inHours(now, calendar: calendar) ? hoursEnd(after: now, calendar: calendar) : nil
    }

    private static func hoursEnd(after now: Date, calendar: Calendar) -> Date {
        let end = calendar.date(bySettingHour: hoursEnd / 60, minute: hoursEnd % 60, second: 0, of: now) ?? now
        if end > now { return end }
        // In the night with 1:30 AM twice, there is the second one still.
        let again = end.addingTimeInterval(3600)
        if again > now, calendar.component(.hour, from: again) == hoursEnd / 60 { return again }
        return calendar.date(byAdding: .day, value: 1, to: end) ?? end
    }

    /// The same time, or when the quiet hours it falls into end. A pause by hand
    /// says nothing about a day weeks ahead.
    static func afterHours(_ date: Date, calendar: Calendar = .current) -> Date {
        inHours(date, calendar: calendar) ? hoursEnd(after: date, calendar: calendar) : date
    }

    static func pause(_ pause: Pause, now: Date = .now) {
        if until ?? .distantPast <= now { pausedAt = now }
        until = pause.until(from: now)
        if pause == .morning { Prefs.defaults.set(now, forKey: morningAfterKey) }
        // Not a plain cancel: an alarm due after the pause ends still has to ring.
        FeedAlerts.refresh()
    }

    /// The switch in Settings. On means tonight too, even if alerts were turned
    /// back on earlier in the night.
    static func hoursSwitched(on: Bool) {
        if on { Prefs.defaults.removeObject(forKey: hoursSkippedUntilKey) }
        FeedAlerts.refresh()
    }

    /// Visits keep out of the quiet hours as well, so they move with them.
    static func hoursChanged(switchedOn: Bool? = nil, refreshVisits: () -> Void) {
        if let switchedOn { hoursSwitched(on: switchedOn) } else { FeedAlerts.refresh() }
        refreshVisits()
    }

    static func resume(now: Date = .now, calendar: Calendar = .current) {
        until = nil
        if inHours(now, calendar: calendar) { hoursSkippedUntil = hoursEnd(after: now, calendar: calendar) }
        FeedAlerts.refresh()
    }
}
