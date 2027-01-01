import CoreData
import Foundation

/// The writes behind who's on; reading it is in Shifts.swift. Stored on the
/// shared baby, so a change here reaches the partner's phone, unless this one
/// may only view the log. Then it is refused: "I'm on" that only this phone
/// knows of leaves each parent expecting the other's to ring.
extension Shifts {
    typealias AccessCheck = (Baby) throws -> Void
    static let requireWriteAccess: AccessCheck = { try Logbook.shared.requireWriteAccess(to: $0) }

    static func save(_ blocks: [ShiftBlock], to baby: Baby, in context: NSManagedObjectContext, checking: AccessCheck = requireWriteAccess) throws {
        try checking(baby)
        // One clock for all of them, and a shift added on a trip is on the one the others are on.
        // Without one there it stays so: whoever types a schedule needn't be with her.
        let zone = Shifts.blocks(for: baby).lazy.compactMap(\.zone).first
        try store(blocks.map { withOwner($0, baby: baby, in: context).by(zone ?? $0.zone) }, to: baby, in: context)
        SharingEnded.planned(baby)
        baby.id.map(ShiftsFromBackup.forget)
    }

    private static func store(_ blocks: [ShiftBlock], to baby: Baby, in context: NSManagedObjectContext) throws {
        baby.shiftsJSON = String(data: try JSONEncoder().encode(blocks), encoding: .utf8)
        try Logbook.commit(context)
    }

    static func takeOver(_ baby: Baby, in context: NSManagedObjectContext, checking: AccessCheck = requireWriteAccess) throws {
        try checking(baby)
        baby.onDutyDeviceID = Prefs.deviceID
        baby.onDutyName = Prefs.yourName.isEmpty ? unnamed : Prefs.yourName
        baby.onDutySince = .now
        try Logbook.commit(context)
    }

    /// Back to "everyone" (or the schedule, if there is one).
    static func handOff(_ baby: Baby, in context: NSManagedObjectContext, checking: AccessCheck = requireWriteAccess) throws {
        try checking(baby)
        baby.onDutyDeviceID = nil
        baby.onDutyName = nil
        baby.onDutySince = nil
        try Logbook.commit(context)
    }

    // MARK: Whose clock

    /// Whoever has just fed or changed her is with her, so her shifts go by the clock of that
    /// phone from then on: home while only Kim is away, London once they are all there. The
    /// log has no place for a time zone, except in the schedule itself.
    static func follow(_ entry: LogEntry, in context: NSManagedObjectContext, now: Date = .now, calendar: Calendar = .current, checking: AccessCheck = requireWriteAccess) {
        guard let baby = entry.baby, entry.kind.isDoneWithHer, !entry.isFromCamera, isMine(entry),
              [entry.startedAt, entry.endedAt].contains(where: { $0.map { abs(now.timeIntervalSince($0)) < 3600 } ?? false }) else { return }
        let blocks = blocks(for: baby), here = calendar.timeZone
        guard blocks.contains(where: { block in
            guard let id = block.zone, let zone = TimeZone(identifier: id) else { return true }
            return zone != here && !sameClock(zone, here, from: now)
        }) else { return }
        do {
            try checking(baby)
            try store(blocks.map { $0.by(here.identifier) }, to: baby, in: context)
        } catch { NSLog("shifts: \(error)") }
    }

    // Compare offsets at each clock change over the coming year.
    private static func sameClock(_ a: TimeZone, _ b: TimeZone, from now: Date) -> Bool {
        let end = now.addingTimeInterval(366 * 86_400)
        var date = now
        while date < end {
            guard a.secondsFromGMT(for: date) == b.secondsFromGMT(for: date) else { return false }
            date = min(a.nextDaylightSavingTimeTransition(after: date) ?? end,
                       b.nextDaylightSavingTimeTransition(after: date) ?? end)
        }
        return true
    }

    // MARK: Whose block

    /// Every block starts out tied to the phone it was typed on. Typed for the
    /// partner, that rang the wrong parent all through the partner's shift. The
    /// log knows which phone goes by that name, so the block is tied to that
    /// one, which the partner's phone understands whatever version it runs.
    private static func withOwner(_ block: ShiftBlock, baby: Baby, in context: NSManagedObjectContext) -> ShiftBlock {
        guard !isUnnamed(block.name), let phone = isMyName(block.name) ? Prefs.deviceID : phone(goingBy: block.name, for: baby, in: context) else { return block }
        var owned = block
        owned.deviceID = phone
        return owned
    }

    /// The phone that last logged under this name. That can be this one, under
    /// the name it had before, but not one that has lost the log since.
    static func phone(goingBy name: String, for baby: Baby, in context: NSManagedObjectContext) -> String? {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return nil }
        let request = LogEntry.request()
        let match = NSPredicate(format: "baby == %@ AND deviceID != nil AND loggedBy ==[c] %@", baby, name)
        let exclusions = SharingEnded.phones(without: baby).map { NSPredicate(format: "deviceID != %@", $0) }
        request.fetchLimit = 1
        func newest(_ condition: NSPredicate, by key: String) -> LogEntry? {
            request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [match, condition] + exclusions)
            request.sortDescriptors = [NSSortDescriptor(key: key, ascending: false)]
            return (try? context.fetch(request))?.first
        }
        let dated = newest(NSPredicate(format: "createdAt != nil"), by: "createdAt")
        let legacy = newest(NSPredicate(format: "createdAt == nil"), by: "startedAt")
        if let created = dated?.createdAt, created >= (legacy?.startedAt ?? .distantPast) { return dated?.deviceID }
        return legacy?.deviceID
    }

    /// Whoever corrects the name of this phone corrects it on this phone's own
    /// shifts as well: both phones went on saying "Kylie is on". Not when another
    /// phone goes by the old name. Then it was typed here by mistake, and the
    /// shift is that phone's.
    static func renameOwn(from old: String, for baby: Baby, in context: NSManagedObjectContext, checking: AccessCheck = requireWriteAccess) throws {
        let new = Prefs.yourName, old = old.trimmingCharacters(in: .whitespaces)
        func isOld(_ name: String?) -> Bool {
            let name = (name ?? "").trimmingCharacters(in: .whitespaces)
            return isUnnamed(old) ? isUnnamed(name) : name.lowercased() == old.lowercased()
        }
        guard !new.isEmpty, new != old else { return }
        let saved = blocks(for: baby), tookOver = baby.onDutyDeviceID == Prefs.deviceID && isOld(baby.onDutyName)
        let renamed = saved.map { block -> ShiftBlock in
            guard block.deviceID == Prefs.deviceID, isOld(block.name) else { return block }
            var renamed = block
            renamed.name = new
            return renamed
        }
        guard tookOver || renamed != saved, isUnnamed(old) || [nil, Prefs.deviceID].contains(phone(goingBy: old, for: baby, in: context)) else { return }
        try checking(baby)
        if tookOver { baby.onDutyName = new }
        if renamed != saved { try store(renamed, to: baby, in: context) } else { try Logbook.commit(context) }
    }

    /// Schedules saved by 1.1.1 can hold a partner's block tied to this phone,
    /// and this phone's own block tied to the partner's.
    static func repairOwners(for baby: Baby, in context: NSManagedObjectContext, checking: AccessCheck = requireWriteAccess) throws {
        let saved = blocks(for: baby)
        let repaired = saved.map { block -> ShiftBlock in
            if block.deviceID == nil || block.deviceID == Prefs.deviceID { return withOwner(block, baby: baby, in: context) }
            // Two phones can go by one name. Only the one that logged under it
            // last claims the block, or each would take it back at every launch.
            guard !isUnnamed(block.name), isMyName(block.name), phone(goingBy: block.name, for: baby, in: context) == Prefs.deviceID else { return block }
            return withOwner(block, baby: baby, in: context)
        }
        guard repaired != saved else { return }
        try checking(baby)
        try store(repaired, to: baby, in: context)
    }
}

private extension ShiftBlock {
    func by(_ zone: String?) -> ShiftBlock {
        var block = self
        block.zone = zone
        return block
    }
}

private extension EntryKind {
    /// Not a note, and not milk that was pumped: a mother away from her pumps too.
    var isDoneWithHer: Bool { isCounted || [.tummyTime, .bath, .temperature, .medicine, .growth].contains(self) }
}
