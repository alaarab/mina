import CoreData
import Foundation
import UserNotifications

/// Sunday evening: one notification with the week in numbers and how it
/// compares to the week before; with more than one baby, a line for each. Built
/// on the phone from the log; nothing is sent anywhere.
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
        /// The longest sleep in it that she can't well have slept, from `LongSleep`.
        var longSleep = 0.0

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

    /// "Mina this week: 52 feeds, 17 oz a day by bottle, 41 wet and 12 dirty diapers, 14h 20m of sleep a day, longest stretch 5h 10m. Versus last week: up 2 oz a day by bottle."
    ///
    /// What wasn't logged is left out, not counted as zero.
    static func text(this: Summary, last: Summary?, unit: VolumeUnit, babyName: String) -> String {
        var parts: [String] = []
        if this.feeds > 0 { parts.append(Format.count(this.feeds, "feed")) }
        if this.foods > 0 { parts.append(Format.count(this.foods, "food entry", "food entries")) }
        if this.bottleMLPerDay > 0 { parts.append("\(unit.format(ml: this.bottleMLPerDay)) a day by bottle") }
        if this.wet + this.dirty > 0 { parts.append("\(this.wet) wet and \(this.dirty) dirty diapers") }
        // One nap somebody timed in a week of feeds is not her sleep a day.
        let isTimed = this.sleepNights >= min(comparableNights, this.nights) || (parts.isEmpty && this.longestSleep == 0)
        let sleepPerDay = isTimed ? this.sleepPerDay : 0
        if sleepPerDay > 0 { parts.append("\(Format.duration(sleepPerDay)) of sleep a day") }
        // It is in the sleep a day as well, so it is said right after that.
        if this.longSleep > 0 { parts.append("one sleep of \(Format.duration(this.longSleep)), where a timer may have run on") }
        else if this.longestSleep > 0 { parts.append("longest stretch \(Format.duration(this.longestSleep))") }
        var text = "\(babyName) this week: " + parts.joined(separator: ", ") + "."
        if (1..<7).contains(this.nights), this.bottleMLPerDay > 0 || sleepPerDay > 0 {
            text += " Daily numbers are from \(Format.count(this.nights, "full day")) of logging."
        }
        if let last, min(this.nights, last.nights) >= comparableNights {
            var deltas: [String] = []
            let mlDelta = this.bottleMLPerDay - last.bottleMLPerDay
            if abs(mlDelta) >= 15 { deltas.append("\(mlDelta > 0 ? "up" : "down") \(unit.format(ml: abs(mlDelta))) a day by bottle") }
            let sleepDelta = this.sleepPerDay - last.sleepPerDay
            // The longest of a week needs those nights as much as the average does.
            // And one timer that ran on is no change in how she sleeps.
            let isComparable = min(this.sleepNights, last.sleepNights) >= comparableNights && max(this.longSleep, last.longSleep) == 0
            if isComparable, abs(sleepDelta) >= 30 * 60 { deltas.append("\(sleepDelta > 0 ? "up" : "down") \(Format.duration(abs(sleepDelta))) of sleep a day") }
            let stretchDelta = this.longestSleep - last.longestSleep
            if isComparable, min(this.longestSleep, last.longestSleep) > 0, abs(stretchDelta) >= 30 * 60 { deltas.append("longest stretch \(stretchDelta > 0 ? "up" : "down") \(Format.duration(abs(stretchDelta)))") }
            if !deltas.isEmpty { text += " Versus last week: " + deltas.joined(separator: ", ") + "." }
        }
        return text
    }

    // MARK: More than one baby

    struct Week {
        var name: String
        var this: Summary
        var last: Summary
    }

    /// The Lock Screen shows about four lines of a notification, some 36
    /// characters each on the smaller phones, and cuts the rest.
    static let bodyLines = 4, lineLength = 36

    static func lineCount(_ text: String) -> Int {
        text.components(separatedBy: "\n").reduce(0) { total, line in
            var count = 1, used = 0
            for word in line.split(separator: " ") {
                if used > 0, used + 1 + word.count > lineLength { count += 1; used = word.count } else { used += (used > 0 ? 1 : 0) + word.count }
            }
            return total + count
        }
    }

    /// The title and text for every baby on the phone, or nil if nothing was
    /// logged. A baby with an empty week says so; with two empty weeks she isn't
    /// being logged here, and a line about her every Sunday would only nag.
    static func message(for weeks: [Week], unit: VolumeUnit) -> (title: String, body: String)? {
        let active = weeks.filter { !$0.this.isEmpty || !$0.last.isEmpty }
        guard active.contains(where: { !$0.this.isEmpty }) else { return nil }
        if active.count == 1 {
            return ("\(active[0].name)'s week", text(this: active[0].this, last: active[0].last, unit: unit, babyName: active[0].name))
        }
        // The same numbers for each baby, and as many of them as fit.
        let babies = active.map { (name: $0.name, numbers: numbers($0.this, unit: unit)) }
        func body(_ count: Int, _ separator: String = "\n") -> String {
            babies.map { "\($0.name): \($0.numbers.prefix(count).joined(separator: ", "))" }.joined(separator: separator)
        }
        let most = babies.map(\.numbers.count).max() ?? 1
        let fitting = (1...most).last { lineCount(body($0)) <= bodyLines }
        return ("The week in numbers", fitting.map { body($0) } ?? body(1, "; "))
    }

    /// Her week, most telling first. What wasn't logged is left out rather than
    /// counted as zero, and so is a daily number from only a day or two.
    private static func numbers(_ week: Summary, unit: VolumeUnit) -> [String] {
        if week.isEmpty { return ["nothing logged"] }
        var parts: [String] = []
        if week.feeds > 0 { parts.append(Format.count(week.feeds, "feed")) }
        if week.foods > 0 { parts.append(Format.count(week.foods, "food entry", "food entries")) }
        if week.nights >= comparableNights, week.bottleML > 0 { parts.append("\(unit.format(ml: week.bottleMLPerDay)) a day") }
        let toCheck = week.longSleep > 0 ? "one sleep of \(Format.duration(week.longSleep)) to check" : nil
        if week.sleepNights >= comparableNights { parts.append(toCheck ?? "\(Format.duration(week.sleepPerDay)) sleep a day") }
        let diapers = [(week.wet, "wet"), (week.dirty, "dirty")].filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }
        if !diapers.isEmpty { parts.append(diapers.joined(separator: ", ")) }
        if parts.isEmpty { parts.append(toCheck ?? "longest sleep \(Format.duration(max(week.longestSleep, week.sleepPerDay)))") }
        return parts
    }

    // MARK: Scheduling

    /// Next Sunday at 7 PM (or today if it's Sunday before 7).
    static func nextFireDate(after now: Date = .now, calendar: Calendar = .current) -> Date {
        var components = DateComponents(); components.weekday = 1; components.hour = 19; components.minute = 0
        return calendar.nextDate(after: now, matching: components, matchingPolicy: .nextTime) ?? now.addingTimeInterval(7 * 86_400)
    }

    /// The week that ends at `fire`, and the one before it, for every baby on this
    /// phone. One who is in two logs counts once, with the log Today shows.
    static func weeks(until fire: Date, in context: NSManagedObjectContext, logbook: Logbook = .shared, now: Date = .now, calendar: Calendar = .current,
                      isShared: ((Baby) -> Bool)? = nil) -> [Week] {
        let weekStart = calendar.date(byAdding: .day, value: -7, to: calendar.startOfDay(for: fire)) ?? fire
        let lastStart = calendar.date(byAdding: .day, value: -7, to: weekStart) ?? weekStart
        let from = calendar.date(byAdding: .day, value: -1, to: lastStart) ?? lastStart
        let babies = (try? context.fetch(Baby.request())) ?? []
        guard let shown = logbook.persistence.preferredBaby(from: babies) else { return [] }
        let children = FeedAlerts.oneLogEach(babies, shown: shown, isShared: isShared ?? logbook.persistence.isShared)
        let answered = Prefs.defaults.string(forKey: LongSleep.answeredKey) ?? ""
        return babies.filter(children.contains).map { baby in
            let entries = logbook.entries(for: baby, from: from, in: context)
            func week(from start: Date) -> Summary {
                var week = summary(entries: entries, from: start, days: 7, now: now, calendar: calendar)
                let end = calendar.date(byAdding: .day, value: 7, to: start) ?? start
                week.longSleep = LongSleep.find(in: entries, birthDate: baby.birthDate, from: start, answered: answered, now: now, calendar: calendar).first { $0.start < end }?.length ?? 0
                return week
            }
            return Week(name: baby.displayName, this: week(from: weekStart), last: week(from: lastStart))
        }
    }

    /// Builds this week's digest from the log and schedules it as a local
    /// notification for Sunday evening. Called whenever the log changes, so the
    /// numbers are as fresh as the last entry before it fires.
    static func schedule(in context: NSManagedObjectContext, now: Date = .now) {
        UNUserNotificationCenter.current().set([request(in: context, now: now)].compactMap { $0 }, outOf: [identifier])
    }

    private static func request(in context: NSManagedObjectContext, now: Date) -> UNNotificationRequest? {
        guard isOn else { return nil }
        let calendar = Calendar.current
        let fire = nextFireDate(after: now, calendar: calendar)
        guard let digest = message(for: weeks(until: fire, in: context, now: now, calendar: calendar), unit: Prefs.unit) else { return nil }
        let content = UNMutableNotificationContent()
        content.title = digest.title
        content.body = digest.body
        content.sound = .default
        content.threadIdentifier = "digest"
        content.interruptionLevel = .passive
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
        return UNNotificationRequest(identifier: identifier, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false))
    }
}
