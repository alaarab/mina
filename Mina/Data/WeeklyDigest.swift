import CoreData
import Foundation
import UserNotifications

/// Sunday evening: one notification with the week in numbers and how it
/// compares to the week before. Built on the phone from the log; nothing is
/// sent anywhere.
enum WeeklyDigest {
    static let onKey = "weeklyDigestOn"
    static let identifier = "weekly-digest"

    static var isOn: Bool {
        get { Prefs.defaults.object(forKey: onKey) == nil ? true : Prefs.defaults.bool(forKey: onKey) }
        set { Prefs.defaults.set(newValue, forKey: onKey) }
    }

    struct Summary: Equatable {
        // The whole week.
        var foods = 0
        var feeds = 0
        var wet = 0
        var dirty = 0
        var longestSleep = 0.0
        // Quoted per day, so these add up the full days only: a log begun on
        // Thursday evening is not a week of tiny bottles.
        var bottleML = 0.0
        var nights = 0
        var sleepSeconds = 0.0
        var sleepNights = 0

        var bottleMLPerDay: Double { nights > 0 ? bottleML / Double(nights) : 0 }
        var sleepPerDay: Double { sleepNights > 0 ? sleepSeconds / Double(sleepNights) : 0 }
        var isEmpty: Bool { foods + feeds + wet + dirty == 0 && longestSleep == 0 && sleepSeconds == 0 }
    }

    /// Pass entries from at least a day before `start`; without them the first day looks like the start of the log.
    static func summary(entries: [LogEntry], from start: Date, days: Int, now: Date = .now, calendar: Calendar = .current) -> Summary {
        var s = Summary()
        for stat in TrendMath.stats(entries: entries, from: start, days: days, now: now, calendar: calendar) {
            let d = stat.summary
            s.foods += d.foods; s.feeds += d.feeds; s.wet += d.wet; s.dirty += d.dirty
            s.longestSleep = max(s.longestSleep, stat.longestSleep)
            guard stat.isFull else { continue }
            s.bottleML += d.bottleML; s.nights += 1
            if d.sleepSeconds > 0 { s.sleepSeconds += d.sleepSeconds; s.sleepNights += 1 }
        }
        return s
    }

    /// Fewer full days than this say more about the logging than about her week.
    private static let comparableNights = 3

    /// "Mina this week: 52 feeds, 17 oz a day by bottle, 41 wet and 12 dirty diapers, 14h 20m of sleep a day, longest stretch 5h 10m. Versus last week: up 2 oz a day."
    static func text(this: Summary, last: Summary?, unit: VolumeUnit, babyName: String) -> String {
        var parts: [String] = []
        if this.feeds > 0 || this.foods == 0 { parts.append(Format.count(this.feeds, "feed")) }
        if this.foods > 0 { parts.append(Format.count(this.foods, "food entry", "food entries")) }
        if this.bottleMLPerDay > 0 { parts.append("\(unit.format(ml: this.bottleMLPerDay)) a day by bottle") }
        if this.wet + this.dirty > 0 || this.foods == 0 { parts.append("\(this.wet) wet and \(this.dirty) dirty diapers") }
        if this.sleepPerDay > 0 { parts.append("\(Format.duration(this.sleepPerDay)) of sleep a day") }
        if this.longestSleep > 0 { parts.append("longest stretch \(Format.duration(this.longestSleep))") }
        var text = "\(babyName) this week: " + parts.joined(separator: ", ") + "."
        if (1..<7).contains(this.nights), this.bottleMLPerDay > 0 || this.sleepPerDay > 0 {
            text += " Daily numbers are from \(Format.count(this.nights, "full day")) of logging."
        }
        if let last, min(this.nights, last.nights) >= comparableNights {
            var deltas: [String] = []
            let mlDelta = this.bottleMLPerDay - last.bottleMLPerDay
            if abs(mlDelta) >= 15 { deltas.append("\(mlDelta > 0 ? "up" : "down") \(unit.format(ml: abs(mlDelta))) a day") }
            let sleepDelta = this.sleepPerDay - last.sleepPerDay
            if min(this.sleepNights, last.sleepNights) >= comparableNights, abs(sleepDelta) >= 30 * 60 { deltas.append("\(sleepDelta > 0 ? "up" : "down") \(Format.duration(abs(sleepDelta))) of sleep a day") }
            let stretchDelta = this.longestSleep - last.longestSleep
            if min(this.longestSleep, last.longestSleep) > 0, abs(stretchDelta) >= 30 * 60 { deltas.append("longest stretch \(stretchDelta > 0 ? "up" : "down") \(Format.duration(abs(stretchDelta)))") }
            if !deltas.isEmpty { text += " Versus last week: " + deltas.joined(separator: ", ") + "." }
        }
        return text
    }

    /// Next Sunday at 7 PM (or today if it's Sunday before 7).
    static func nextFireDate(after now: Date = .now, calendar: Calendar = .current) -> Date {
        var components = DateComponents(); components.weekday = 1; components.hour = 19; components.minute = 0
        return calendar.nextDate(after: now, matching: components, matchingPolicy: .nextTime) ?? now.addingTimeInterval(7 * 86_400)
    }

    /// Builds this week's digest from the log and schedules it as a local
    /// notification for Sunday evening. Called whenever the log changes, so the
    /// numbers are as fresh as the last entry before it fires.
    static func schedule(for baby: Baby, in context: NSManagedObjectContext, now: Date = .now) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        guard isOn else { return }
        let calendar = Calendar.current
        let fire = nextFireDate(after: now, calendar: calendar)
        let weekStart = calendar.date(byAdding: .day, value: -7, to: calendar.startOfDay(for: fire)) ?? fire
        let lastStart = calendar.date(byAdding: .day, value: -7, to: weekStart) ?? weekStart
        let entries = Logbook.shared.entries(for: baby, from: calendar.date(byAdding: .day, value: -1, to: lastStart) ?? lastStart, in: context)
        let this = summary(entries: entries, from: weekStart, days: 7, now: now, calendar: calendar)
        let last = summary(entries: entries, from: lastStart, days: 7, now: now, calendar: calendar)
        guard !this.isEmpty else { return }
        let content = UNMutableNotificationContent()
        content.title = "\(baby.displayName)'s week"
        content.body = text(this: this, last: last, unit: Prefs.unit, babyName: baby.displayName)
        content.sound = .default
        content.threadIdentifier = "digest"
        content.interruptionLevel = .passive
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
        center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)))
    }
}
