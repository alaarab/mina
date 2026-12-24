import CoreData
import XCTest
@testable import Mina

/// One night on both parents' phones, each with its own log, settings and
/// alarms. iCloud carries nothing from one to the other unless the test says so:
/// iOS wakes Mina for it when it sees fit, and not at all after a force-quit.
/// However that goes, a feed that comes due has to ring on one of them, at the
/// latest `FeedAlarmPlan.backupDelay` afterwards.
///
/// Ala is on from 9 PM to 2 AM and Kiley until 7.
final class BothPhonesAlarmTests: XCTestCase {
    private final class Phone {
        let name: String
        var deviceID: String
        let logbook = Logbook(persistence: PersistenceController(inMemory: true))
        let baby: Baby
        var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
        /// What iOS holds, and what has rung.
        var alarms: [UUID: Date] = [:]
        var rang: [Date] = []
        /// Mina's own record of them, while the other phone is in use.
        private var stored: [String: Any] = [:]

        init(_ name: String) throws {
            self.name = name
            deviceID = "\(name)s-phone"
            baby = try logbook.createBaby(name: "Mina", birthDate: Date(timeIntervalSince1970: 1_779_000_000), in: logbook.persistence.container.viewContext)
        }

        private static var keys: [String] {
            Prefs.defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("feedAlarm") } + [Prefs.nameKey, Prefs.deviceIDKey, Prefs.selectedBabyKey]
        }

        /// Everything Mina does on this phone happens in here.
        func use<Result>(_ work: () async throws -> Result) async rethrows -> Result {
            Self.keys.forEach { Prefs.defaults.removeObject(forKey: $0) }
            for (key, value) in stored { Prefs.defaults.set(value, forKey: key) }
            Prefs.defaults.set(name, forKey: Prefs.nameKey)
            Prefs.defaults.set(deviceID, forKey: Prefs.deviceIDKey)
            FeedAlarm.isOn = true
            FeedAlarm.gapMinutes = 180
            defer {
                stored = Prefs.defaults.dictionaryRepresentation().filter { $0.key.hasPrefix("feedAlarm") }
                Self.keys.forEach { Prefs.defaults.removeObject(forKey: $0) }
            }
            return try await work()
        }

        /// Mina runs: something was saved here, or iOS woke it, or it was opened.
        func refresh(_ now: Date, onScreen: Bool = false) async throws {
            pass(now)
            try await use {
                var babies = try XCTUnwrap(FeedAlerts.outlooks(logbook: logbook, in: context, now: now))
                if onScreen { for index in babies.indices { babies[index].alarm.isAttended = true } }
                await FeedAlarmSlot.sync(babies, forgetting: [], with: system, settingsChanged: false, now: now)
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
        }

        func bottle(_ fed: Date, at now: Date) async throws {
            try await use { _ = try logbook.add(EntryDraft(kind: .bottle, startedAt: fed), to: baby, in: context) }
            try await refresh(now)
        }

        func stop(_ now: Date) async throws {
            pass(now)
            await use { FeedAlarmSlot(babyID: baby.id!.uuidString).stop(with: system, now: now) }
        }

        func takeOver(_ now: Date) async throws {
            try await use {
                try Shifts.takeOver(baby, in: context)
                baby.onDutySince = now
                try context.save()
            }
            try await refresh(now, onScreen: true)
        }

        func handOff(_ now: Date) async throws {
            try await use { try Shifts.handOff(baby, in: context) }
            try await refresh(now, onScreen: true)
        }

        /// iCloud brings what `other` has, and wakes Mina for it.
        func hears(from other: Phone, at now: Date) async throws {
            let mine = Set(logbook.recentFeedTimes(for: baby, in: context))
            for entry in try other.context.fetch(LogEntry.request()) {
                guard let fed = entry.startedAt, !mine.contains(fed) else { continue }
                try await use { try logbook.add(EntryDraft(kind: .bottle, startedAt: fed), to: baby, in: context).deviceID = entry.deviceID }
            }
            baby.shiftsJSON = other.baby.shiftsJSON
            baby.onDutyDeviceID = other.baby.onDutyDeviceID
            baby.onDutyName = other.baby.onDutyName
            baby.onDutySince = other.baby.onDutySince
            try context.save()
            try await refresh(now)
        }
    }

    private var alas: Phone!
    private var kileys: Phone!
    private var before: [String: Any] = [:]

    override func setUpWithError() throws {
        for key in [Prefs.nameKey, Prefs.deviceIDKey, Prefs.selectedBabyKey] { before[key] = Prefs.defaults.object(forKey: key) }
        try startTheNight()
    }

    private func startTheNight() throws {
        alas = try Phone("Ala")
        kileys = try Phone("Kiley")
        let shifts = String(data: try JSONEncoder().encode([
            ShiftBlock(name: "Ala", deviceID: alas.deviceID, startMinute: 21 * 60, endMinute: 2 * 60),
            ShiftBlock(name: "Kiley", deviceID: kileys.deviceID, startMinute: 2 * 60, endMinute: 7 * 60),
        ]), encoding: .utf8)
        for phone in [alas!, kileys!] {
            phone.baby.shiftsJSON = shifts
            try phone.context.save()
        }
    }

    override func tearDown() {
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
}
