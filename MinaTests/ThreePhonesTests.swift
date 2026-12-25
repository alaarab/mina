import CoreData
import XCTest
@testable import Mina

/// Both parents and a grandparent, or a sitter. "Both phones" leaves one out,
/// and whoever has no name needn't be the partner.
@MainActor
final class ThreePhonesTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let now = Date(timeIntervalSince1970: 1_780_000_000)
    private var before: [String: Any] = [:]

    override func setUp() async throws {
        before = SimulatedPhone.settings()
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: now, in: context)
    }

    override func tearDown() async throws {
        SimulatedPhone.restore(before)
        for key in SharingEnded.keys + [Prefs.manyPhonesKey, FeedAlarm.onKey, FeedAlarm.gapKey, Reminders.feedKey] { Prefs.defaults.removeObject(forKey: key) }
        baby = nil
        logbook = nil
    }

    @discardableResult
    private func log(on phone: String, by name: String? = nil, daysAgo: Double = 0) throws -> LogEntry {
        let entry = try logbook.add(EntryDraft(kind: .diaper, startedAt: now.addingTimeInterval(-daysAgo * 86_400)), to: baby, in: context)
        (entry.deviceID, entry.loggedBy) = (phone, name)
        try context.save()
        return entry
    }

    private func areMany(people: Int = 2) -> Bool { Shifts.areManyPhones(for: baby, people: people, in: context, now: now) }

    // MARK: How many

    func testTwoPhonesAreNotMany() async throws {
        XCTAssertFalse(areMany(people: 1))
        try log(on: Prefs.deviceID)
        for _ in 0..<3 { try log(on: "moms-phone", by: "Mom") }
        XCTAssertFalse(areMany())
        try log(on: "an-old-phone", daysAgo: 15)
        XCTAssertFalse(areMany(), "nobody has logged on that one for two weeks")
        try log(on: "dads-ipad", by: "Dad")
        XCTAssertTrue(areMany())
    }

    func testAGrandparentWhoOnlyLooksCounts() async throws {
        XCTAssertTrue(areMany(people: 3))
    }

    // MARK: What it is called

    func testWithTwoPhonesNothingReadsDifferently() async throws {
        (baby.onDutyDeviceID, baby.onDutyName) = ("other", "Me")
        XCTAssertEqual(Shifts.onDutyLabel(for: baby), "Your partner")
        let entry = try log(on: "other")
        XCTAssertEqual(entry.subtitle, "by your partner")
        XCTAssertEqual(PartnerAlerts.message(for: entry, unit: .ounces).title, "Your partner changed Mina")
        XCTAssertEqual(PartnerAlerts.summary(for: [entry, entry], unit: .ounces).title, "Your partner logged 2 things for Mina")
    }

    func testAPhoneWithoutANameIsSomeoneElses() async throws {
        Prefs.manyPhones = [baby.id!.uuidString]
        (baby.onDutyDeviceID, baby.onDutyName) = ("other", "Me")
        XCTAssertEqual(Shifts.onDutyLabel(for: baby), "Someone else")
        let entry = try log(on: "other")
        XCTAssertEqual(entry.subtitle, "by someone else")
        XCTAssertEqual(PartnerAlerts.message(for: entry, unit: .ounces).title, "Someone else changed Mina")
        XCTAssertEqual(PartnerAlerts.summary(for: [entry, entry], unit: .ounces).title, "Someone else logged 2 things for Mina")
        var draft = EntryDraft(kind: .sleep, startedAt: now.addingTimeInterval(-3600))
        draft.endedAt = now
        let nap = try logbook.add(draft, to: baby, in: context)
        nap.loggedBy = nil
        XCTAssertEqual(PartnerAlerts.message(for: nap, unit: .ounces, now: now).body, "Logged by someone else")

        let bea = try logbook.createBaby(name: "Bea", birthDate: now, in: context)
        XCTAssertFalse(bea.hasManyPhones, "each baby's log is shared on its own")
    }

    func testTheBackupSaysWhoseShiftItIs() async throws {
        Prefs.manyPhones = [baby.id!.uuidString]
        (FeedAlarm.isOn, FeedAlarm.gapMinutes) = (true, 180)
        try logbook.add(EntryDraft(kind: .bottle, startedAt: now), to: baby, in: context)
        (baby.onDutyDeviceID, baby.onDutyName) = ("other", "Me")
        let need = try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, for: baby, now: now)).alarm
        XCTAssertEqual(FeedAlarmPlan.title(babyName: "Mina", backupFor: need.partner), "Backup for someone else's shift · Mina's feed")
        baby.onDutyName = "Mom"
        XCTAssertEqual(try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, for: baby, now: now)).alarm.partner, "Mom")
    }

    func testNobodyOnIsEveryPhone() async throws {
        XCTAssertEqual(ShiftAlarmGap.nobodyOn(isSupported: true, isOn: true, isBlocked: false, remindersOn: false, isRefused: false, hasManyPhones: true), "Alarms and alerts go to every phone")
        XCTAssertEqual(ShiftAlarmGap.off.detail(hasManyPhones: true), "Nobody else's alarm rings on time during your shift.")
    }

    /// The sitter went home without "Hand off".
    func testSomebodyOnSinceTheDayBeforeIsSaidWithTheDay() async throws {
        let six = at(18)
        XCTAssertEqual(Shifts.since(six, now: at(1)), "since \(Format.time(six))", "one evening, though past midnight")
        XCTAssertEqual(Shifts.since(six, now: six.addingTimeInterval(23 * 3600)), "since yesterday, \(Format.time(six))")
        XCTAssertEqual(Shifts.since(six, now: six.addingTimeInterval(3 * 86_400)), "since \(Format.dayTitle(six, now: six.addingTimeInterval(3 * 86_400))), \(Format.time(six))")
    }

    // MARK: A night with three alarms

    private let calendar = Calendar.current
    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        let evening = calendar.date(from: DateComponents(year: 2026, month: 5, day: 28, hour: 21))!
        let time = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: evening)!
        return hour < 12 ? calendar.date(byAdding: .day, value: 1, to: time)! : time
    }

    /// Dad is on until 2 and Mom after that. Grandma sleeps in the next room,
    /// with an alarm too, and no shift.
    private func night(scheduled: Bool = true) async throws -> (SimulatedPhone, SimulatedPhone, SimulatedPhone) {
        let dads = try SimulatedPhone("Dad"), moms = try SimulatedPhone("Mom"), grandmas = try SimulatedPhone("Grandma")
        try SimulatedPhone.startTheNight(dads, moms, kinds: [.alarm, .alarm], scheduled: scheduled, evening: at(21))
        let shifts = try JSONEncoder().encode([ShiftBlock(name: "Dad", deviceID: dads.deviceID, startMinute: 21 * 60, endMinute: 2 * 60),
                                               ShiftBlock(name: "Mom", deviceID: moms.deviceID, startMinute: 2 * 60, endMinute: 7 * 60)])
        for phone in [dads, moms, grandmas] { phone.baby.shiftsJSON = scheduled ? String(data: shifts, encoding: .utf8) : nil }
        try await grandmas.hears(from: dads, at: at(21, 1))
        return (dads, moms, grandmas)
    }

    func testOneParentIsOnAndTheThirdPhoneStaysQuiet() async throws {
        let (dads, moms, grandmas) = try await night()
        try await dads.bottle(at(0, 10), at: at(0, 15))
        for phone in [moms, grandmas] { try await phone.hears(from: dads, at: at(0, 16)) }
        for phone in [dads, moms, grandmas] { phone.pass(at(3, 11)) }
        XCTAssertEqual([dads.rang, moms.rang, grandmas.rang], [[], [at(3, 10)], []])

        // Nobody answers. The phone it was logged on backs up, and only that one.
        for phone in [dads, moms, grandmas] { phone.pass(at(4)) }
        XCTAssertEqual([dads.rang, moms.rang, grandmas.rang], [[at(3, 40)], [at(3, 10)], []])
    }

    func testWithNobodyOnAllThreeRingAndOneFeedMovesThemAll() async throws {
        let (dads, moms, grandmas) = try await night(scheduled: false)
        let phones = [dads, moms, grandmas]
        for phone in phones { try await phone.refresh(at(21, 2)) }
        try await grandmas.bottle(at(23, 30), at: at(23, 35))
        for phone in [dads, moms] { try await phone.hears(from: grandmas, at: at(23, 36)) }
        for phone in phones { phone.pass(at(2, 45)) }
        XCTAssertEqual(phones.map(\.rang), Array(repeating: [at(2, 30)], count: 3))
    }

    /// Two can't be on at once: the last tap counts, and the third phone says so too.
    func testTheLastImOnCountsOnAllThree() async throws {
        let (dads, moms, grandmas) = try await night()
        try await dads.takeOver(at(21, 30))
        try await moms.hears(from: dads, at: at(21, 31))
        try await moms.takeOver(at(22))
        for phone in [dads, grandmas] { try await phone.hears(from: moms, at: at(22, 1)) }
        for phone in [dads, moms, grandmas] {
            let (isOn, label) = await phone.use { (Shifts.thisPhoneIsOn(for: phone.baby, at: at(23)), Shifts.onDutyLabel(for: phone.baby, at: at(23))) }
            XCTAssertEqual(isOn, phone === moms, phone.name)
            XCTAssertEqual(label, "Mom", phone.name)
        }
    }
}
