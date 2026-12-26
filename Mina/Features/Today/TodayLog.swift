import CoreData
import Foundation

/// What Today works out from its entries, apart from the views so it can be
/// tested.
enum TodayLog {
    /// Yesterday and today, with the sleep that ran in from the evening before:
    /// without it, yesterday's total would start when she woke up.
    static func request(for baby: Baby, now: Date, calendar: Calendar = .current) -> NSFetchRequest<LogEntry> {
        let yesterday = firstDay(now: now, calendar: calendar)
        let dayBefore = calendar.date(byAdding: .day, value: -1, to: yesterday) ?? yesterday
        let shown = NSPredicate(format: "startedAt >= %@", yesterday as NSDate)
        // All of that day's, not only those that reach yesterday: one nobody
        // ended counts up to the next, and the next may have been over by then.
        let overnight = NSPredicate(format: "kindRaw == %@ AND startedAt >= %@", EntryKind.sleep.rawValue, dayBefore as NSDate)
        var included = [shown, overnight]
        let dayAgo = now.addingTimeInterval(-86_400)
        if yesterday > dayAgo, (1...6).contains(baby.ageDays(on: now, calendar: calendar) ?? 0) {
            included.append(NSPredicate(format: "kindRaw == %@ AND startedAt >= %@", EntryKind.diaper.rawValue, dayAgo as NSDate))
        }
        let request = LogEntry.request()
        request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            NSPredicate(format: "baby == %@", baby),
            NSCompoundPredicate(orPredicateWithSubpredicates: included),
        ])
        return request
    }

    /// The timeline, newest day first. A night's sleep is a row on the day it
    /// began and counts toward both, as in Calendar and the tiles above.
    static func days(_ entries: [LogEntry], now: Date, calendar: Calendar = .current) -> [(day: Date, entries: [LogEntry], summary: DaySummary)] {
        let first = firstDay(now: now, calendar: calendar)
        return DayGrouping.days(entries, missing: now, calendar: calendar)
            .filter { $0.day >= first }
            .map { ($0.day, $0.entries, DaySummary(entries: entries, day: $0.day, now: now, calendar: calendar)) }
    }

    /// When she'll want feeding next, from the feeds the alarm and the reminder
    /// go by. The two days on Today can hold too few to tell her rhythm.
    static func nextFeed(for baby: Baby, now: Date, logbook: Logbook = .shared, in context: NSManagedObjectContext) -> FeedPrediction? {
        Predictor.nextFeed(feedTimes: logbook.recentFeedTimes(for: baby, now: now, in: context), stage: baby.guideStage(on: now), isUnderBirthWeight: logbook.isUnderBirthWeight(baby, now: now, in: context), now: now)
    }

    /// What Today says without a feed in its two days. "No feeds logged yet",
    /// after a weekend nobody logged, read as if the log was gone.
    ///
    /// "Last feed logged 5 months ago" was the first line about a child who eats at the table.
    /// From her first birthday it is the last meal of any kind, and if nobody writes those
    /// down the last thing somebody did.
    static func noFeedTitle(for baby: Baby, now: Date, layout: TodayLayout? = nil, logbook: Logbook = .shared, in context: NSManagedObjectContext) -> String {
        guard let layout, layout.isToddler else {
            return feedTitle(last: logbook.lastFeed(for: baby, now: now, in: context)?.startedAt, now: now)
        }
        let meals: Set<EntryKind> = [.solid, .bottle, .nursing], eats = !layout.lately.isDisjoint(with: meals), hers = NSPredicate(format: "baby == %@", baby)
        let request = LogEntry.request()
        request.predicate = eats ? NSCompoundPredicate(andPredicateWithSubpredicates: [hers, NSPredicate(format: "kindRaw IN %@", meals.map(\.rawValue))]) : hers
        request.fetchLimit = 1
        guard let last = (try? context.fetch(request))?.first, let at = last.startedAt else { return "Nothing logged yet" }
        return "Last \(!eats ? "" : last.kind == .solid ? "meal " : "feed ")logged \(Format.spokenAgo(from: at, to: now))"
    }

    static func feedTitle(last: Date?, now: Date) -> String {
        guard let last else { return "No feeds logged yet" }
        return "Last feed logged \(Format.spokenAgo(from: last, to: now))"
    }

    /// Under "Feed alarm went off". Whoever can only view the log has no way to answer.
    static func afterTheAlarm(canLog: Bool) -> String { canLog ? "Did she eat?" : "No feed has been logged since." }

    /// What the first line of Today is about: her last feed, and from her first birthday the
    /// last meal, too. After lunch it still said "Fed 7h ago", of a bottle at breakfast.
    static func lastMeal(among entries: [LogEntry], lastFeed: LogEntry?, isToddler: Bool) -> LogEntry? {
        guard isToddler, let food = entries.first(where: { $0.kind == .solid }) else { return lastFeed }
        return (food.startedAt ?? .distantPast) > (lastFeed?.startedAt ?? .distantPast) ? food : lastFeed
    }

    /// The same for the timeline: the first entry ever, or only none lately.
    static func isNew(_ baby: Baby, in context: NSManagedObjectContext) -> Bool {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@", baby)
        request.fetchLimit = 1
        return (try? context.fetch(request))?.isEmpty ?? false
    }

    /// What "Did she eat?" can be answered with after the feed alarm, the way she was fed
    /// last first. "Log it" had the bottle behind it, whoever nursed her.
    static func answers(lastFeed: EntryKind?) -> [EntryKind] { lastFeed == .nursing ? [.nursing, .bottle] : [.bottle, .nursing] }

    // MARK: What it leaves out

    /// The goals that have something to say. The time since her last feed is the first
    /// thing on the screen already, until the limit is near. And there is no goal in ounces
    /// for a day of nursing alone: it said "0 oz by bottle" and could never be met. What
    /// her parents set themselves, `custom`, always shows.
    static func shown(_ goals: [Goal], for summary: DaySummary, custom: [Goal.Kind: Double], layout: TodayLayout? = nil) -> [Goal] {
        goals.filter { goal in
            if custom[goal.kind] != nil { return true }
            switch goal.kind {
            case .sleep: return layout?.hasSleep ?? true
            case .feedGap: return goal.status != .onTrack || goal.guideShortOf != nil
            case .volume: return summary.nursingCount == 0 || summary.bottleML > 0
            default: return true
            }
        }
    }

    /// Under "Pump", each on its own line: in one, "4 oz today · 4" stood over "oz stashed".
    static func pumped(_ ml: Double, stash: Double, unit: VolumeUnit) -> String? {
        let lines = [ml > 0 ? "\(unit.format(ml: ml)) today" : nil, ml > 0 || stash != 0 ? "\(unit.format(ml: stash)) stashed" : nil].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// How many lines a row has for what was logged, and for the note under it. A milestone is
    /// a memory and has all it needs: "By 2 months: reacts to loud soun…".
    static func rowLines(_ kind: EntryKind, isLarge: Bool) -> (title: Int?, under: Int?) {
        kind == .milestone ? (nil, nil) : isLarge ? (3, 2) : (2, 1)
    }

    /// Beside the title of a day. Today's own numbers are in the tiles, all but what was pumped.
    static func recap(_ summary: DaySummary, isToday: Bool, unit: VolumeUnit) -> String {
        var parts: [String] = []
        if !isToday {
            if summary.feeds > 0 {
                parts.append(Format.count(summary.feeds, "feed") + (summary.bottleML > 0 ? " · \(unit.format(ml: summary.bottleML))" : ""))
            }
            if summary.foods > 0 { parts.append(Format.count(summary.foods, "food entry", "food entries")) }
            if summary.diapers > 0 { parts.append(Format.count(summary.diapers, "diaper")) }
            if summary.sleepSeconds > 0 { parts.append("\(Format.duration(summary.sleepSeconds)) sleep") }
        }
        if summary.pumpedML > 0 { parts.append("\(unit.format(ml: summary.pumpedML)) pumped") }
        return parts.joined(separator: " · ")
    }

    /// Under "Next feed in 1h 30m".
    static func line(under prediction: FeedPrediction) -> String {
        let basis = prediction.basis
        return "around \(Format.time(prediction.expectedAt)), \(basis.hasPrefix("typical") ? basis : "by \(basis)")"
    }

    static func firstDay(now: Date, calendar: Calendar) -> Date {
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: -1, to: today).map { calendar.startOfDay(for: $0) } ?? today
    }

    /// The timer of this kind going right now. One nobody has stopped for a day
    /// was forgotten: the widgets, the Watch and Siri don't call that asleep,
    /// and Today shouldn't either.
    static func running(_ kind: EntryKind, in entries: [LogEntry], now: Date) -> LogEntry? {
        guard let timer = OpenTimers.running(kind, in: entries), let start = timer.startedAt else { return nil }
        return now.timeIntervalSince(start) > OpenTimers.forgottenAfter ? nil : timer
    }

    /// Whether to say who's on. With one phone there is nobody to hand off to.
    /// A second one doesn't need a share: both can use the same iCloud account.
    /// Somebody on, or on the plan, always shows, or nobody could change it.
    ///
    /// `isOver` is a toddler's log whose parents have stopped taking turns: "Alerts go to
    /// both phones" and "I'm on" stood over her lunch until she was three.
    static func showsWhoIsOn(for baby: Baby, entries: [LogEntry], isShared: Bool, isOver: Bool = false) -> Bool {
        baby.onDutyDeviceID != nil || !Shifts.blocks(for: baby).isEmpty || !isOver && (isShared || entries.contains(where: \.isFromPartner))
    }

    /// When this phone last showed somebody who was on.
    static let lastShiftKey = "shifts.lastSeen"

    /// `rings` is whether this phone's alarm or reminder is on for her: then who is on matters
    /// at any age.
    static func areShiftsOver(isToddler: Bool, rings: Bool, now: Date, in defaults: UserDefaults = Prefs.defaults) -> Bool {
        let last = defaults.double(forKey: lastShiftKey)
        if last == 0, defaults.bool(forKey: ShiftAlarmGap.hadShiftsKey) { return false }
        return isToddler && !rings && now.timeIntervalSince1970 - last > Double(TodayLayout.days) * 86_400
    }

    /// With each minute of Today. A phone that has had shifts and doesn't know when counts from now.
    static func noteShift(isSomebodyOn: Bool, now: Date, in defaults: UserDefaults = Prefs.defaults) {
        let last = defaults.double(forKey: lastShiftKey)
        guard isSomebodyOn ? now.timeIntervalSince1970 - last > 3600 : last == 0 && defaults.bool(forKey: ShiftAlarmGap.hadShiftsKey) else { return }
        defaults.set(now.timeIntervalSince1970, forKey: lastShiftKey)
    }
}

extension Logbook {
    /// Whether a sleep could still be going on: it started within a day, and
    /// she hasn't slept since. Taking the end off any other would not put her
    /// back to sleep, only lose how long that sleep was.
    func canStillBeAsleep(_ entry: LogEntry, now: Date = .now) -> Bool {
        guard entry.kind == .sleep, let start = entry.startedAt, let baby = entry.baby, let context = entry.managedObjectContext else { return false }
        guard entry.endedAt != nil else { return entry.isRunning(at: now) }
        guard now.timeIntervalSince(start) < Self.forgottenAfter else { return false }
        return !entries(for: baby, from: start, in: context).contains { $0.kind == .sleep && $0 != entry }
    }
}

extension EntryDraft {
    /// What the editor shows, and whether it is the timer going right now. No
    /// end alone doesn't make it one: "Mina nursed" said to 1.1.1 has none, nor
    /// does a timer the other phone left open. Those get the end their row and
    /// the totals go by. Save writes what differs from this draft, so a note
    /// leaves the entry's own end as it was.
    static func opening(_ entry: LogEntry, now: Date = .now) -> (draft: EntryDraft, isRunning: Bool) {
        var draft = EntryDraft(entry: entry)
        let isRunning = entry.isRunning(at: now)
        if draft.endedAt == nil, !isRunning, draft.kind == .sleep || draft.kind == .nursing {
            draft.endedAt = draft.startedAt.addingTimeInterval(entry.duration(now: now) ?? 0)
            draft.inferredWake = draft.kind == .sleep
        }
        return (draft, isRunning)
    }

    /// Ticked in the Guide or on Visits & vaccines. Those lists know it by these
    /// words alone: with others in the editor, a vaccine she had goes back to
    /// not done, and the next tap there logs it again with that day's date.
    var isTick: Bool {
        switch kind {
        case .vaccine, .checkup: return CareSchedule.items.contains { $0.kind == kind && $0.title == label }
        case .milestone:
            return Guidance.stages.contains { $0.milestones.contains(label) }
                || Development.checklists.contains { list in list.milestones.contains { $0.items.contains { list.label($0) == label } } }
        default: return false
        }
    }
}
