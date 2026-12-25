import Foundation

/// When this phone was last left out: quiet, or with somebody else on. Nothing
/// is announced on it then, a dose included, and nothing is afterwards. Today
/// says what others logged once it is over, see `Missed`.
///
/// The hours and the schedule tell when that was, even if Mina never ran in
/// between. "I'm on" and a pause don't: each tap takes the place of the one
/// before it. So it is noted here whenever the alarm is looked at.
struct WhileOff: Codable, Equatable {
    struct Stretch: Codable, Equatable {
        var from: Date
        /// Nil for as long as it goes on.
        var to: Date?
    }

    struct Note: Codable, Equatable {
        var last: Stretch?
        /// When that was noted, and the hours and shifts there were.
        var at: Date
        var plan: String
        /// The time zones the hours and the shifts went by then. After a flight last night's
        /// quiet hours were still those of the evening before.
        var zone: String?
        var herZone: String?
    }

    /// Each twin has her own shifts. By her id.
    private(set) var notes: [String: Note] = [:]
    /// Mina was open after the last one was over. Until then the next one goes on from it.
    private(set) var openedAt: Date?
    /// When the block on Today first came up, and when it was closed.
    private(set) var shownAt: Date?
    private(set) var closedAt: Date?

    /// No further back than Today reads, and Ask counts doses.
    static let reach: TimeInterval = 86_400
    /// From when it was first seen.
    static let stays: TimeInterval = 4 * 3600

    // MARK: Noting it

    static let key = "whileOff"
    private static let lock = NSLock()

    static func read(_ saved: String?) -> WhileOff {
        saved.flatMap { try? JSONDecoder().decode(WhileOff.self, from: Data($0.utf8)) } ?? WhileOff()
    }

    private static func change(_ work: (inout WhileOff) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        let old = read(Prefs.defaults.string(forKey: key))
        var new = old
        work(&new)
        guard new != old, let data = try? JSONEncoder().encode(new) else { return }
        Prefs.defaults.set(String(decoding: data, as: UTF8.self), forKey: key)
    }

    static func look(at babies: [Baby], isViewOnly: (Baby) -> Bool, now: Date = .now) {
        change { noted in babies.forEach { noted.look(at: $0, isViewOnly: isViewOnly($0), now: now) } }
    }

    static func opened(at now: Date = .now) {
        change { noted in if noted.isOver(after: noted.openedAt) { noted.openedAt = now } }
    }

    /// The block is on screen.
    static func shown(for babies: [Baby], isViewOnly: (Baby) -> Bool, at now: Date = .now) {
        change { noted in
            babies.forEach { noted.look(at: $0, isViewOnly: isViewOnly($0), now: now) }
            if noted.isOver(after: noted.shownAt) || Self.joined > noted.shownAt ?? .distantPast { noted.shownAt = now }
        }
    }

    static func close(for babies: [Baby], isViewOnly: (Baby) -> Bool, at now: Date = .now) {
        change { noted in
            babies.forEach { noted.look(at: $0, isViewOnly: isViewOnly($0), now: now) }
            noted.closedAt = now
        }
    }

    /// When a log last came to this phone with an invite.
    private static var joined: Date { Date(timeIntervalSince1970: Prefs.defaults.double(forKey: Invite.joinedKey)) }

    private func isOver(after date: Date?) -> Bool { notes.values.contains { $0.last?.to.map { $0 > date ?? .distantPast } ?? false } }

    // MARK: When it was

    /// A phone that can only look has no "I'm on". What the others tap says nothing about it
    /// then, or it would be off for good.
    mutating func look(at baby: Baby, isViewOnly: Bool = false, now: Date, calendar: Calendar = .current) {
        guard let id = baby.id?.uuidString else { return }
        let old = notes[id], plan = Self.plan(for: baby, isViewOnly: isViewOnly), blocks = Shifts.blocks(for: baby)
        func clock(_ zone: String?, else other: Calendar) -> Calendar {
            guard let zone = zone.flatMap({ TimeZone(identifier: $0) }) else { return other }
            var clock = calendar
            clock.timeZone = zone
            return clock
        }
        let here = clock(old?.zone, else: calendar), hers = clock(old?.herZone, else: Shifts.clock(for: blocks, else: here))
        // Hours that were changed since say nothing about last night, nor does a clock that was set back.
        let isSamePlan = old.map { $0.plan == plan && $0.at <= now.addingTimeInterval(120) } ?? false
        var last = isSamePlan ? old?.last : nil
        // Twice as far as is told, for one that began before that.
        let earliest = now.addingTimeInterval(-2 * Self.reach), start = isSamePlan ? min(now, max(old?.at ?? now, earliest)) : earliest
        var at = start
        for edge in Self.turns(for: baby, from: start, to: now, here: here, hers: hers) + [now] where edge > at {
            if Self.wasOff(baby, at: at.addingTimeInterval(edge.timeIntervalSince(at) / 2), isViewOnly: isViewOnly, here: here, hers: hers) {
                if !Self.goesOn(last) { last = isSamePlan ? next(from: at, after: last) : Stretch(from: at) }
            } else if Self.goesOn(last) {
                // Ended by a tap that is gone, some time since the last look.
                last?.to = at == start ? edge : at
            }
            at = edge
        }
        if !isSamePlan {
            let known = last
            last = old?.last
            if Self.goesOn(known), !Self.goesOn(last) { last = next(from: known?.from ?? now, after: last) }
        }
        // Whatever led to it, this is what is true now.
        let isOff = Quiet.isQuiet(at: now, calendar: calendar) || (isViewOnly ? Shifts.scheduled(for: baby, at: now, calendar: calendar).map { !Shifts.isMine($0) } ?? false : !Shifts.thisPhoneIsOn(for: baby, at: now, calendar: calendar))
        if isOff, !Self.goesOn(last) { last = next(from: now, after: last) }
        if !isOff, Self.goesOn(last) { last?.to = now }
        // Not at every look: whatever shows it would be drawn again.
        let zones: (String?, String?) = (calendar.timeZone.identifier, Shifts.clock(for: blocks, else: calendar).timeZone.identifier)
        if let old, isSamePlan, old.last == last, now.timeIntervalSince(old.at) < 3600, (old.zone, old.herZone) == zones { return }
        notes[id] = Note(last: last, at: now, plan: plan, zone: zones.0, herZone: zones.1)
    }

    private static func goesOn(_ stretch: Stretch?) -> Bool { stretch.map { $0.to == nil } ?? false }

    /// Quiet until 6 and then Kim's until 9: to whoever opens Mina at 9 that was one.
    private func next(from: Date, after last: Stretch?) -> Stretch {
        let known = [openedAt, shownAt, closedAt].compactMap { $0 }.max() ?? .distantPast
        guard let last, let to = last.to, to > known, to > from.addingTimeInterval(-Self.reach) else { return Stretch(from: from) }
        return Stretch(from: last.from)
    }

    /// What was true at a time since the last look. Who had tapped "I'm on" before the one
    /// who did last isn't known any more; then it's the schedule.
    private static func wasOff(_ baby: Baby, at date: Date, isViewOnly: Bool, here: Calendar, hers: Calendar) -> Bool {
        if let from = Quiet.pausedAt, let until = Quiet.until(calendar: here), from <= date, date < until { return true }
        if Quiet.inHours(date, calendar: here) { return true }
        if !isViewOnly, baby.onDutyDeviceID != nil, date >= baby.onDutySince ?? .distantPast { return !Shifts.tookOver(baby) }
        return Shifts.block(among: Shifts.blocks(for: baby), at: date, by: hers).map { !Shifts.isMine($0) } ?? false
    }

    /// Every time in between when that can have changed.
    private static func turns(for baby: Baby, from start: Date, to now: Date, here: Calendar, hers: Calendar) -> [Date] {
        var turns: [Date?] = [Quiet.pausedAt, Quiet.until(calendar: here), Quiet.hoursSkippedUntil, baby.onDutySince]
        for (clock, minutes) in [(hers, Shifts.blocks(for: baby).flatMap { [$0.startMinute, $0.endMinute] }), (here, Quiet.hoursOn ? [Quiet.hoursStart, Quiet.hoursEnd] : [])] {
            // Her date can be the next one already.
            for back in -1...2 {
                guard let day = clock.date(byAdding: .day, value: -back, to: now) else { continue }
                turns += Set(minutes).map { clock.date(bySettingHour: $0 / 60 % 24, minute: $0 % 60, second: 0, of: day) }
            }
        }
        return Set(turns.compactMap { $0 }).filter { $0 > start && $0 < now }.sorted()
    }

    private static func plan(for baby: Baby, isViewOnly: Bool) -> String {
        let blocks = Shifts.blocks(for: baby).map { "\($0.startMinute)-\($0.endMinute) \(Shifts.isMine($0))" }
        return ([isViewOnly ? "looks" : "logs", Quiet.hoursOn ? "\(Quiet.hoursStart)-\(Quiet.hoursEnd)" : "none"] + blocks).joined(separator: ", ")
    }

    // MARK: Whether it is told

    struct Due: Equatable {
        /// For which children it is over, and when it was.
        var ended: [UUID: Date] = [:]
        var since: Date
        /// Nil before it was.
        var shown: Date?
        /// When the last one before it was there, if there was.
        var before: [UUID: Date] = [:]
    }

    /// Nil while this phone is off, and once that was told. Whoever has just come into a log,
    /// a sitter say, was never off, but knows nothing of the day before either.
    func due(for babies: [Baby], isShared: (Baby) -> Bool = { _ in false }, isViewOnly: (Baby) -> Bool = { _ in false }, now: Date) -> Due? {
        // "I'm on" was tapped just now, and the alarm hasn't been looked at since.
        var noted = self
        babies.forEach { noted.look(at: $0, isViewOnly: isViewOnly($0), now: now) }
        let joined = Self.joined, isNew = joined <= now && now < joined.addingTimeInterval(Self.reach)
        var due = Due(since: now)
        for baby in babies {
            guard let id = baby.id else { continue }
            var last = noted.notes[id.uuidString]?.last
            if isNew, isShared(baby) {
                let dayBefore = joined.addingTimeInterval(-Self.reach)
                if last == nil || last?.to ?? .distantPast < joined { last = Stretch(from: dayBefore, to: joined) } else { last?.from = dayBefore }
            }
            guard let from = last?.from, let to = last?.to, to > closedAt ?? .distantPast else { continue }
            let shown = shownAt.flatMap { $0 >= to ? $0 : nil }
            if let shown, now > shown.addingTimeInterval(Self.stays) { continue }
            due.ended[id] = to
            due.shown = [due.shown, shown].compactMap { $0 }.min()
            let before = [shownAt, closedAt].compactMap { $0 }.filter { $0 < to }.max()
            due.before[id] = before
            due.since = min(due.since, max(from, before ?? .distantPast, (shown ?? now).addingTimeInterval(-Self.reach)))
        }
        return due.ended.isEmpty ? nil : due
    }
}
