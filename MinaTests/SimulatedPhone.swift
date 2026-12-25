import CoreData
import UserNotifications
import XCTest
@testable import Mina

/// One parent's phone on a test night, with its own log, settings and alarms.
/// Mina's own code runs on it; only the clock, iOS and iCloud are made up.
///
/// On the main thread, where the log's context is: the app the tests run in
/// works through that context there as well.
@MainActor
final class SimulatedPhone {
    /// Some phones have only the reminder: no iOS 26, or the alarm is off.
    enum Kind { case alarm, reminder }

    let name: String
    var kind = Kind.alarm
    var deviceID: String
    let logbook = Logbook(persistence: PersistenceController(inMemory: true))
    let baby: Baby
    var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    /// What iOS holds, and what has gone off. A snoozed alarm is held too.
    private(set) var alarms: [UUID: Date] = [:]
    private(set) var snoozed: [UUID: Date] = [:]
    /// The reminder iOS holds. One that has come is no longer there.
    private(set) var reminder: Date?
    var rang: [Date] = []
    private(set) var rangAfterSnooze: [Date] = []

    /// When each feed, and who's on, last changed as far as this phone knows.
    private var changed: [UUID: Date] = [:]
    private(set) var shiftsChanged = Date.distantPast
    private var quietUntil: Date?

    init(_ name: String) throws {
        self.name = name
        deviceID = "\(name)s-phone"
        baby = try logbook.createBaby(name: "Mina", birthDate: Date(timeIntervalSince1970: 1_779_000_000), in: logbook.persistence.container.viewContext)
    }

    // MARK: Setting up

    /// Both phones know of a steady three hours up to the feed at `evening`. With
    /// a schedule, Ala is on from 9 PM to 2 AM and Kiley until 7.
    static func startTheNight(_ alas: SimulatedPhone, _ kileys: SimulatedPhone, kinds: [Kind], scheduled: Bool, evening: Date) throws {
        let shifts = String(data: try JSONEncoder().encode([
            ShiftBlock(name: "Ala", deviceID: alas.deviceID, startMinute: 21 * 60, endMinute: 2 * 60),
            ShiftBlock(name: "Kiley", deviceID: kileys.deviceID, startMinute: 2 * 60, endMinute: 7 * 60),
        ]), encoding: .utf8)
        let feeds = (0..<4).map { (id: UUID(), fed: evening.addingTimeInterval(Double(-3 * $0) * 3600)) }
        for (phone, kind) in zip([alas, kileys], kinds) {
            phone.forget()
            phone.kind = kind
            phone.baby.shiftsJSON = scheduled ? shifts : nil
            for (index, feed) in feeds.enumerated() {
                let entry = try phone.logbook.add(EntryDraft(kind: .bottle, startedAt: feed.fed), to: phone.baby, in: phone.context)
                (entry.id, entry.createdAt, entry.deviceID, entry.loggedBy) = (feed.id, feed.fed, index % 2 == 0 ? alas.deviceID : kileys.deviceID, nil)
                phone.changed[feed.id] = feed.fed
            }
            try phone.context.save()
        }
    }

    /// A store takes far longer to open than a night to play, so it is kept.
    private func forget() {
        for entry in (try? context.fetch(LogEntry.request())) ?? [] { context.delete(entry) }
        (baby.onDutyDeviceID, baby.onDutyName, baby.onDutySince) = (nil, nil, nil)
        (alarms, snoozed, reminder, rang, rangAfterSnooze) = ([:], [:], nil, [], [])
        (changed, shiftsChanged, quietUntil) = ([:], .distantPast, nil)
        for key in Self.records where key.hasSuffix(baby.id!.uuidString) { Prefs.defaults.removeObject(forKey: key) }
    }

    /// Mina's own record of what it set, which has the baby's id in its name.
    private static var records: [String] {
        Prefs.defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("feedAlarm") || $0.hasPrefix("feedReminder") }
    }
    private static let shared = [Prefs.nameKey, Prefs.deviceIDKey, Prefs.selectedBabyKey, Quiet.untilKey]

    static func settings() -> [String: Any] {
        Dictionary(uniqueKeysWithValues: shared.compactMap { key in Prefs.defaults.object(forKey: key).map { (key, $0) } })
    }

    static func restore(_ settings: [String: Any]) {
        for key in shared { Prefs.defaults.set(settings[key], forKey: key) }
        for key in records + [Reminders.feedKey] { Prefs.defaults.removeObject(forKey: key) }
    }

    /// Everything Mina does on this phone happens in here. Each phone's baby has
    /// an id of its own, so only the settings without one have to be changed.
    func use<Result>(_ work: () async throws -> Result) async rethrows -> Result {
        Prefs.defaults.set(name, forKey: Prefs.nameKey)
        Prefs.defaults.set(deviceID, forKey: Prefs.deviceIDKey)
        Prefs.defaults.removeObject(forKey: Prefs.selectedBabyKey)
        FeedAlarm.isOn = kind == .alarm
        FeedAlarm.gapMinutes = 180
        Reminders.feedRemindersOn = kind == .reminder
        Quiet.until = quietUntil
        return try await work()
    }

    // MARK: iOS

    private var system: AlarmSystem {
        AlarmSystem(held: { Array(self.alarms.keys) }, cancel: { (self.alarms[$0], self.snoozed[$0]) = (nil, nil) }, schedule: { id, date, _ in
            self.alarms[id] = date
            return true
        })
    }

    /// Time goes by. An alarm that goes off is held until it is stopped.
    func pass(_ now: Date) {
        for date in alarms.values where date <= now && !rang.contains(date) { rang.append(date) }
        for (id, date) in snoozed where date <= now {
            snoozed[id] = nil
            rangAfterSnooze.append(date)
        }
        if let date = reminder, date <= now {
            rang.append(date)
            reminder = nil
        }
    }

    var isRinging: Bool { alarms.contains { rang.contains($0.value) && snoozed[$0.key] == nil } }

    func stop(_ now: Date) async throws {
        pass(now)
        if kind == .alarm { await use { FeedAlarmSlot(babyID: baby.id!.uuidString).stop(with: system, now: now) } }
    }

    /// iOS does this by itself, and Mina isn't told.
    func snooze(_ now: Date) {
        for (id, date) in alarms where date <= now { snoozed[id] = now.addingTimeInterval(600) }
    }

    /// Mina runs: something was saved here, or iOS woke it, or it was opened.
    func refresh(_ now: Date, onScreen: Bool = false) async throws {
        pass(now)
        try await use {
            var babies = try XCTUnwrap(FeedAlerts.outlooks(logbook: logbook, in: context, now: now))
            if onScreen {
                for index in babies.indices {
                    babies[index].alarm.isAttended = true
                    babies[index].reminderNeed.isAttended = true
                }
            }
            if kind == .reminder {
                let trigger = Reminders.feedRequest(for: babies[0], alarmRings: false, now: now)?.trigger as? UNTimeIntervalNotificationTrigger
                reminder = trigger.map { now.addingTimeInterval($0.timeInterval) }
            } else {
                await FeedAlarmSlot.sync(babies, forgetting: [], with: system, settingsChanged: false, now: now)
            }
            FeedAlarmSlot.known = babies.map(\.babyID)
        }
    }

    // MARK: The parent

    @discardableResult
    func bottle(_ fed: Date, at now: Date) async throws -> UUID {
        let id: UUID = try await use {
            let entry = try logbook.add(EntryDraft(kind: .bottle, startedAt: fed), to: baby, in: context)
            entry.createdAt = now
            try context.save()
            return try XCTUnwrap(entry.id)
        }
        changed[id] = now
        try await refresh(now, onScreen: true)
        return id
    }

    /// When she was fed by that entry, if this phone has heard of it.
    func time(of id: UUID) throws -> Date? { try context.fetch(LogEntry.request()).first { $0.id == id }?.startedAt }

    func correct(_ id: UUID, to fed: Date, at now: Date) async throws {
        try context.fetch(LogEntry.request()).first { $0.id == id }?.startedAt = fed
        try context.save()
        changed[id] = now
        try await refresh(now, onScreen: true)
    }

    func takeOver(_ now: Date) async throws {
        try await use {
            try Shifts.takeOver(baby, in: context)
            baby.onDutySince = now
            try context.save()
        }
        shiftsChanged = now
        try await refresh(now, onScreen: true)
    }

    func handOff(_ now: Date) async throws {
        try await use { try Shifts.handOff(baby, in: context) }
        shiftsChanged = now
        try await refresh(now, onScreen: true)
    }

    func pause(until date: Date?, at now: Date) async throws {
        quietUntil = date
        try await refresh(now, onScreen: true)
    }

    // MARK: iCloud

    /// iCloud brings what `other` has, and wakes Mina for it. The last change to
    /// each feed, and to who's on, counts.
    func hears(from other: SimulatedPhone, at now: Date) async throws {
        let mine = try context.fetch(LogEntry.request())
        for entry in try other.context.fetch(LogEntry.request()) {
            guard let id = entry.id, let when = other.changed[id], when > changed[id] ?? .distantPast else { continue }
            let copy = try mine.first { $0.id == id } ?? logbook.add(EntryDraft(kind: .bottle, startedAt: entry.startedAt ?? now), to: baby, in: context)
            (copy.id, copy.startedAt, copy.createdAt, copy.deviceID, copy.loggedBy) = (id, entry.startedAt, entry.createdAt, entry.deviceID, entry.loggedBy)
            changed[id] = when
        }
        if other.shiftsChanged > shiftsChanged {
            baby.onDutyDeviceID = other.baby.onDutyDeviceID
            baby.onDutyName = other.baby.onDutyName
            baby.onDutySince = other.baby.onDutySince
            shiftsChanged = other.shiftsChanged
        }
        try context.save()
        try await refresh(now)
    }
}
