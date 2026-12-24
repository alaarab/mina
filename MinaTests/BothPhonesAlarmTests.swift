import CoreData
import UserNotifications
import XCTest
@testable import Mina

/// One night on both parents' phones, each with its own log, settings and
/// alarms. iCloud carries nothing from one to the other unless the test says so:
/// iOS wakes Mina for it when it sees fit, and not at all after a force-quit.
/// However that goes, a feed that comes due has to ring on one of them, at the
/// latest `FeedAlarmPlan.backupDelay` afterwards.
///
/// Ala is on from 9 PM to 2 AM and Kiley until 7, or there is no schedule.
@MainActor
final class BothPhonesAlarmTests: XCTestCase {
    @MainActor
    private final class Phone {
        /// Some phones have only the reminder: no iOS 26, or the alarm is off.
        enum Kind { case alarm, reminder }

        let name: String
        let kind: Kind
        var deviceID: String
        let logbook = Logbook(persistence: PersistenceController(inMemory: true))
        let baby: Baby
        var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
        /// What iOS holds, and what has rung.
        var alarms: [UUID: Date] = [:]
        var rang: [Date] = []
        /// The reminder iOS holds. One that has come is no longer there.
        var reminder: Date?
        /// When who's on last changed, as far as this phone knows.
        var shiftsChanged = Date.distantPast
        /// Mina's own record of them, while the other phone is in use.
        private var stored: [String: Any] = [:]

        init(_ name: String, _ kind: Kind = .alarm) throws {
            self.name = name
            self.kind = kind
            deviceID = "\(name)s-phone"
            baby = try logbook.createBaby(name: "Mina", birthDate: Date(timeIntervalSince1970: 1_779_000_000), in: logbook.persistence.container.viewContext)
        }

        private nonisolated static func isRecord(_ key: String) -> Bool { key.hasPrefix("feedAlarm") || key.hasPrefix("feedReminder") }
        private static var keys: [String] {
            Prefs.defaults.dictionaryRepresentation().keys.filter(isRecord) + [Prefs.nameKey, Prefs.deviceIDKey, Prefs.selectedBabyKey, Reminders.feedKey]
        }

        /// Everything Mina does on this phone happens in here.
        func use<Result>(_ work: () async throws -> Result) async rethrows -> Result {
            Self.keys.forEach { Prefs.defaults.removeObject(forKey: $0) }
            for (key, value) in stored { Prefs.defaults.set(value, forKey: key) }
            Prefs.defaults.set(name, forKey: Prefs.nameKey)
            Prefs.defaults.set(deviceID, forKey: Prefs.deviceIDKey)
            FeedAlarm.isOn = kind == .alarm
            FeedAlarm.gapMinutes = 180
            Reminders.feedRemindersOn = kind == .reminder
            defer {
                stored = Prefs.defaults.dictionaryRepresentation().filter { Self.isRecord($0.key) }
                Self.keys.forEach { Prefs.defaults.removeObject(forKey: $0) }
            }
            return try await work()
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

        var system: AlarmSystem {
            AlarmSystem(held: { Array(self.alarms.keys) }, cancel: { self.alarms[$0] = nil }, schedule: { id, date, _ in
                self.alarms[id] = date
                return true
            })
        }

        /// Time goes by. An alarm that goes off is held until it is stopped.
        func pass(_ now: Date) {
            for date in alarms.values where date <= now && !rang.contains(date) { rang.append(date) }
            if let date = reminder, date <= now {
                rang.append(date)
                reminder = nil
            }
        }

        @discardableResult
        func bottle(_ fed: Date, at now: Date) async throws -> UUID {
            let id: UUID = try await use {
                let entry = try logbook.add(EntryDraft(kind: .bottle, startedAt: fed), to: baby, in: context)
                entry.createdAt = now
                try context.save()
                return try XCTUnwrap(entry.id)
            }
            try await refresh(now, onScreen: true)
            return id
        }

        func correct(_ id: UUID, to fed: Date, at now: Date) async throws {
            try context.fetch(LogEntry.request()).first { $0.id == id }?.startedAt = fed
            try context.save()
            try await refresh(now, onScreen: true)
        }

        func stop(_ now: Date) async throws {
            pass(now)
            if kind == .alarm { await use { FeedAlarmSlot(babyID: baby.id!.uuidString).stop(with: system, now: now) } }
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

        /// iCloud brings what `other` has, and wakes Mina for it.
        func hears(from other: Phone, at now: Date) async throws {
            let mine = try context.fetch(LogEntry.request())
            for entry in try other.context.fetch(LogEntry.request()) {
                let copy = try mine.first { $0.id == entry.id } ?? logbook.add(EntryDraft(kind: .bottle, startedAt: entry.startedAt ?? now), to: baby, in: context)
                (copy.id, copy.startedAt, copy.createdAt, copy.deviceID, copy.loggedBy) = (entry.id, entry.startedAt, entry.createdAt, entry.deviceID, entry.loggedBy)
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

    private var alas: Phone!
    private var kileys: Phone!
    private var before: [String: Any] = [:]

    override func setUp() async throws {
        for key in [Prefs.nameKey, Prefs.deviceIDKey, Prefs.selectedBabyKey] { before[key] = Prefs.defaults.object(forKey: key) }
        try startTheNight()
    }

    private func startTheNight(_ kind: Phone.Kind = .alarm, scheduled: Bool = true) throws {
        alas = try Phone("Ala", kind)
        kileys = try Phone("Kiley", kind)
        let shifts = String(data: try JSONEncoder().encode([
            ShiftBlock(name: "Ala", deviceID: alas.deviceID, startMinute: 21 * 60, endMinute: 2 * 60),
            ShiftBlock(name: "Kiley", deviceID: kileys.deviceID, startMinute: 2 * 60, endMinute: 7 * 60),
        ]), encoding: .utf8)
        // A steady three hours, which both phones know of.
        let evening = (1...4).map { (id: UUID(), fed: at(0, 30).addingTimeInterval(Double(-3 * $0) * 3600)) }
        for phone in [alas!, kileys!] {
            if scheduled { phone.baby.shiftsJSON = shifts }
            for (index, feed) in evening.enumerated() {
                let entry = try phone.logbook.add(EntryDraft(kind: .bottle, startedAt: feed.fed), to: phone.baby, in: phone.context)
                (entry.id, entry.createdAt, entry.deviceID) = (feed.id, feed.fed, index % 2 == 0 ? alas.deviceID : kileys.deviceID)
            }
            try phone.context.save()
        }
    }

    override func tearDown() async throws {
        for key in [Prefs.nameKey, Prefs.deviceIDKey, Prefs.selectedBabyKey] { Prefs.defaults.set(before[key], forKey: key) }
        alas = nil
        kileys = nil
    }

    private func at(_ hour: Int, _ minute: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!
    }

    private func assertRings(for due: Date, _ message: String, line: UInt = #line) {
        let latest = due.addingTimeInterval(FeedAlarmPlan.backupDelay)
        for phone in [alas!, kileys!] { phone.pass(latest) }
        XCTAssertTrue((alas.rang + kileys.rang).contains { $0 >= due && $0 <= latest }, message, line: line)
    }

    // MARK: Around the handover

    func testAFeedOnEitherSideOfTheHandoverRingsOnThePhoneThatKnowsOfIt() async throws {
        for (hour, minute) in [(1, 55), (2, 0), (2, 5)] {
            try startTheNight()
            try await alas.bottle(at(hour, minute), at: at(2, 15))
            assertRings(for: at(hour + 3, minute), "Ala's bottle at \(Format.time(at(hour, minute))), and Kiley's phone was never told")
        }
    }

    // MARK: "I'm on" and "Hand off"

    func testImOnTappedBeforeTheFeedDoesNotMeanThePartnersPhoneKnowsOfIt() async throws {
        try await kileys.takeOver(at(0, 0))
        try await alas.hears(from: kileys, at: at(0, 1))
        try await alas.bottle(at(0, 30), at: at(0, 40))
        assertRings(for: at(3, 30), "Kiley's phone was never told")
    }

    /// Ala got up for it, saw that it's Kiley's turn, and went back to bed.
    func testHandingOffAnAlarmThatWasJustStopped() async throws {
        try await alas.takeOver(at(0, 0))
        try await alas.bottle(at(0, 30), at: at(0, 40))
        try await kileys.hears(from: alas, at: at(0, 41))
        try await alas.stop(at(3, 31))
        alas.rang = []   // that one woke Ala, not Kiley
        try await alas.handOff(at(3, 32))
        try await kileys.hears(from: alas, at: at(3, 33))
        assertRings(for: at(3, 30), "Kiley is on, her phone knows of the feed and of the handover")
    }

    /// Her blocks do, by name. Today says "Kiley is on" on the new phone too.
    func testImOnFollowsAParentToANewPhone() async throws {
        try await kileys.takeOver(at(0, 0))
        try await alas.hears(from: kileys, at: at(0, 1))
        kileys.deviceID = "kileys-new-phone"
        try await alas.bottle(at(0, 30), at: at(0, 40))
        try await kileys.hears(from: alas, at: at(0, 41))
        assertRings(for: at(3, 30), "both phones know everything")
    }

    // MARK: Without a schedule

    private func minutes(_ phone: Phone, until now: Date) -> [String] {
        phone.pass(now)
        return phone.rang.filter { $0 >= at(3, 0) }.sorted().map(Format.time)
    }

    private func rings(_ times: (Int, Int)...) -> [String] { times.map { Format.time(at($0.0, $0.1)) } }

    /// Ala is on from 1:00, was woken at 3:30, and hands off at `off`.
    private func alaHandsOff(_ kind: Phone.Kind, scheduled: Bool, off: Date) async throws {
        try startTheNight(kind, scheduled: scheduled)
        try await alas.bottle(at(0, 30), at: at(0, 40))
        try await alas.takeOver(at(1, 0))
        try await kileys.hears(from: alas, at: at(1, 1))
        try await alas.stop(at(3, 31))
        try await alas.handOff(off)
    }

    func testHandingOffAfterItRangLeavesABackupWithOrWithoutASchedule() async throws {
        for kind in [Phone.Kind.alarm, .reminder] {
            for scheduled in [true, false] {
                let night = "\(kind), \(scheduled ? "a schedule" : "no schedule")"
                try await alaHandsOff(kind, scheduled: scheduled, off: at(3, 32))
                try await alas.refresh(at(3, 45))
                XCTAssertEqual(minutes(alas, until: at(4, 1)), rings((3, 30), (4, 0)), "\(night): Kiley's phone was never told")
                try await alas.stop(at(4, 1))
                for now in [at(4, 2), at(4, 20)] { try await alas.refresh(now) }
                XCTAssertEqual(minutes(alas, until: at(5, 30)), rings((3, 30), (4, 0)), "\(night): stopped for good")

                try await alaHandsOff(kind, scheduled: scheduled, off: at(4, 5))
                try await alas.refresh(at(4, 20))
                XCTAssertEqual(minutes(alas, until: at(5, 30)), rings((3, 30), (4, 35)), "\(night): half an hour from the hand-off")

                try await alaHandsOff(kind, scheduled: scheduled, off: at(4, 31))
                XCTAssertEqual(minutes(alas, until: at(5, 30)), rings((3, 30)), "\(night): an hour later nobody is rung for it")

                try await alaHandsOff(kind, scheduled: scheduled, off: at(3, 32))
                try await kileys.hears(from: alas, at: at(3, 33))
                XCTAssertEqual(minutes(kileys, until: at(3, 40)), rings((3, 35)), "\(night): she was told")
                try await kileys.bottle(at(3, 38), at: at(3, 50))
                try await alas.hears(from: kileys, at: at(3, 51))
                XCTAssertEqual(minutes(alas, until: at(5, 30)), rings((3, 30)), "\(night): and fed her")
            }
        }
    }

    func testHandingOffASnoozedAlarmTakesTheSnoozeAway() async throws {
        try startTheNight(scheduled: false)
        try await alas.bottle(at(0, 30), at: at(0, 40))
        try await alas.takeOver(at(1, 0))
        try await alas.handOff(at(3, 33))
        XCTAssertEqual(Array(alas.alarms.values), [at(4, 0)])
    }

    func testHandingOffBeforeSheIsDueRingsBothOnce() async throws {
        for kind in [Phone.Kind.alarm, .reminder] {
            try startTheNight(kind, scheduled: false)
            try await alas.bottle(at(0, 30), at: at(0, 40))
            try await alas.takeOver(at(1, 0))
            try await kileys.hears(from: alas, at: at(1, 1))
            try await alas.handOff(at(2, 0))
            try await kileys.hears(from: alas, at: at(2, 1))
            for phone in [alas!, kileys!] {
                try await phone.stop(at(3, 31))
                for now in [at(3, 32), at(4, 5)] { try await phone.refresh(now) }
                XCTAssertEqual(minutes(phone, until: at(5, 30)), rings((3, 30)), "\(kind), \(phone.name)")
            }
        }
    }

    /// Ala's new phone, with the log and "I'm on" from the old one.
    func testAnOldPhoneOfTheSameParentIsNobodyToBackUp() async throws {
        for kind in [Phone.Kind.alarm, .reminder] {
            try startTheNight(kind, scheduled: false)
            for entry in try alas.context.fetch(LogEntry.request()) { (entry.deviceID, entry.loggedBy) = ("alas-old-phone", "Ala") }
            try await alas.bottle(at(0, 30), at: at(0, 40))
            try await alas.takeOver(at(1, 0))
            try await alas.stop(at(3, 31))
            try await alas.handOff(at(3, 32))
            XCTAssertEqual(minutes(alas, until: at(5, 30)), rings((3, 30)))
        }
    }

    // MARK: Twice for one feed

    func testABackupThatWokeKileyIsHersToAnswer() async throws {
        for kind in [Phone.Kind.alarm, .reminder] {
            try startTheNight(kind, scheduled: false)
            try await alas.takeOver(at(0, 0))
            try await kileys.hears(from: alas, at: at(0, 1))
            try await kileys.bottle(at(0, 30), at: at(0, 40))
            try await kileys.stop(at(4, 1))
            try await kileys.refresh(at(4, 2))
            try await alas.handOff(at(4, 5))
            try await kileys.hears(from: alas, at: at(4, 6))
            XCTAssertEqual(minutes(kileys, until: at(5, 30)), rings((4, 0)), "\(kind): not again at 4:08")
        }
    }

    /// Ala corrects the time of a feed that has already rung on Kiley's phone.
    func testACorrectedTimeDoesNotRingAgainForAFeedAlreadyDue() async throws {
        for kind in [Phone.Kind.alarm, .reminder] {
            for (corrected, again) in [(at(0, 25), []), (at(0, 35), []), (at(0, 5), []), (at(1, 30), [(4, 30)])] as [(Date, [(Int, Int)])] {
                try startTheNight(kind, scheduled: false)
                let feed = try await alas.bottle(at(0, 30), at: at(0, 40))
                try await kileys.hears(from: alas, at: at(0, 41))
                try await kileys.stop(at(3, 31))
                try await alas.correct(feed, to: corrected, at: at(3, 39))
                for now in [at(3, 40), at(3, 41)] { try await kileys.hears(from: alas, at: now) }
                XCTAssertEqual(minutes(kileys, until: at(5, 30)), rings((3, 30)) + again.map { Format.time(at($0.0, $0.1)) }, "\(kind): fed at \(Format.time(corrected))")
            }
        }
    }

    /// Corrected before it rang, to a time that has already gone by.
    func testACorrectedTimeThatHasPassedRingsSoon() async throws {
        try startTheNight(scheduled: false)
        let feed = try await alas.bottle(at(0, 30), at: at(0, 40))
        try await kileys.hears(from: alas, at: at(0, 41))
        try await alas.correct(feed, to: at(0, 0), at: at(3, 5))
        try await kileys.hears(from: alas, at: at(3, 6))
        XCTAssertEqual(minutes(kileys, until: at(5, 30)), rings((3, 8)))
    }

    func testAFeedBothParentsLoggedRingsOnce() async throws {
        for kind in [Phone.Kind.alarm, .reminder] {
            try startTheNight(kind, scheduled: false)
            try await alas.bottle(at(0, 30), at: at(0, 40))
            try await kileys.bottle(at(0, 33), at: at(0, 45))
            try await alas.stop(at(3, 31))
            try await alas.hears(from: kileys, at: at(3, 35))
            XCTAssertEqual(minutes(alas, until: at(5, 30)), rings((3, 30)))
        }
    }

    func testCorrectingTheTimeAfterHandingOffKeepsTheBackup() async throws {
        for scheduled in [true, false] {
            try startTheNight(scheduled: scheduled)
            let feed = try await alas.bottle(at(0, 30), at: at(0, 40))
            try await alas.takeOver(at(1, 0))
            try await alas.stop(at(3, 31))
            try await alas.handOff(at(3, 32))
            try await alas.correct(feed, to: at(0, 5), at: at(3, 39))
            XCTAssertEqual(minutes(alas, until: at(5, 30)), rings((3, 30), (4, 0)))
        }
    }
}
