import CoreData
import XCTest
@testable import Mina

/// A feed logged before a handover and due after it: 0:30, for 3:30. Ala is on
/// from 9 PM to 2 AM and Kiley until 7. Whatever iCloud does or doesn't deliver
/// that night, somebody's alarm has to ring.
final class HandoverAlarmTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let calendar = Calendar.current

    override func setUpWithError() throws {
        clear()
        FeedAlarm.isOn = true
        FeedAlarm.gapMinutes = 180
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: Date(timeIntervalSince1970: 1_779_000_000), in: context)
    }

    override func tearDown() {
        clear()
        baby = nil
        logbook = nil
    }

    private func clear() {
        for key in [Prefs.nameKey, FeedAlarm.onKey, FeedAlarm.gapKey, Quiet.hoursOnKey, Quiet.hoursStartKey, Quiet.hoursEndKey] { Prefs.defaults.removeObject(forKey: key) }
    }

    private func at(_ hour: Int, _ minute: Int) -> Date {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!
    }

    /// Whose phone this test is standing in for.
    private enum Phone { case alas, kileys }

    private func tonight(on phone: Phone) throws {
        Prefs.defaults.set(phone == .alas ? "Ala" : "Kiley", forKey: Prefs.nameKey)
        try Shifts.save([
            ShiftBlock(name: "Ala", deviceID: phone == .alas ? Prefs.deviceID : "alas-phone", startMinute: 21 * 60, endMinute: 2 * 60),
            ShiftBlock(name: "Kiley", deviceID: phone == .kileys ? Prefs.deviceID : "kileys-phone", startMinute: 2 * 60, endMinute: 7 * 60),
        ], to: baby, in: context)
    }

    private func fed(_ date: Date, on device: String = Prefs.deviceID) throws {
        var draft = EntryDraft(kind: .bottle, startedAt: date)
        draft.amountML = 90
        try logbook.add(draft, to: baby, in: context).deviceID = device
        try context.save()
    }

    private func need(_ now: Date) throws -> FeedAlarmPlan.Need {
        try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, now: now)).alarm
    }

    private func step(_ now: Date, armed: FeedAlarmPlan.Armed = .init()) throws -> FeedAlarmPlan.Step {
        FeedAlarmPlan.step(for: try need(now), armed: armed, now: now)
    }

    private var backup: FeedAlarmPlan.Armed { .init(feed: at(0, 30), ringsAt: at(4, 0), isScheduled: true, isBackup: true) }

    // MARK: The phone that knows of the feed

    /// 1.1.1 (4fbace4, MinaApp.swift) arms only while its own block is running
    /// and cancels otherwise, so Kiley's phone does nothing at 0:31.
    func testAFeedBeforeTheHandoverRingsSomewhereWithThePartnerOn111() throws {
        try tonight(on: .alas)
        try fed(at(0, 30))
        let ringsHere = try step(at(0, 31)) != .clear
        let ringsOn111 = Shifts.scheduled(for: baby, at: at(0, 31))?.deviceID == "kileys-phone"
        XCTAssertTrue(ringsHere || ringsOn111, "nobody's alarm rings at 3:30")
    }

    func testThePhoneGoingOffDutyBacksUpTheOneComingOn() throws {
        try tonight(on: .alas)
        try fed(at(0, 30))
        XCTAssertEqual(try step(at(0, 31)), .arm(at(4, 0)), "half an hour after Kiley's")
        for now in [at(1, 0), at(2, 5), at(3, 45), at(3, 59), at(4, 5)] {
            XCTAssertEqual(try step(now, armed: backup), .keep, "\(now): through the handover, ringing, and a snooze")
        }
        XCTAssertEqual(FeedAlarmPlan.title(babyName: "Mina", backupFor: try need(at(0, 31)).partner), "Backup for Kiley's shift · Mina's feed")
        XCTAssertEqual(FeedAlarmPlan.title(babyName: "Mina", backupFor: ""), "Backup for your partner's shift · Mina's feed")
        XCTAssertEqual(FeedAlarmPlan.title(babyName: "Mina", backupFor: nil), "Mina's feed")
    }

    func testKileysFeedTakesTheBackupAway() throws {
        try tonight(on: .alas)
        try fed(at(0, 30))
        try fed(at(3, 35), on: "kileys-phone")
        XCTAssertEqual(try step(at(3, 56), armed: backup), .clear, "6:35 is Kiley's, and so was this feed")
    }

    func testABottleLoggedJustAfterTheHandoverIsBackedUpToo() throws {
        try tonight(on: .alas)
        try fed(at(1, 50))
        XCTAssertEqual(try step(at(2, 10)), .arm(at(5, 20)))
    }

    func testABackupRespectsThisPhonesOwnSettings() throws {
        try tonight(on: .alas)
        try fed(at(0, 30))
        Quiet.hoursOn = true
        Quiet.hoursStart = 3 * 60 + 45
        Quiet.hoursEnd = 6 * 60
        XCTAssertEqual(try step(at(0, 31), armed: backup), .clear, "4:00 is quiet, though 3:30 isn't")
        Quiet.hoursOn = false
        FeedAlarm.isOn = false
        XCTAssertEqual(try step(at(0, 31), armed: backup), .clear)
    }

    // MARK: The phone that has to hear of it

    func testThePartnerWhoIsOnRingsOnTime() throws {
        try tonight(on: .kileys)
        try fed(at(0, 30), on: "alas-phone")
        XCTAssertEqual(try step(at(0, 45)), .arm(at(3, 30)))
        XCTAssertEqual(try step(at(3, 20)), .arm(at(3, 30)))
    }

    func testAFeedHeardOfLateRingsSoon() throws {
        try tonight(on: .kileys)
        try fed(at(0, 30), on: "alas-phone")
        let before = FeedAlarmPlan.Armed(feed: at(0, 30).addingTimeInterval(-3 * 3600))
        XCTAssertEqual(try step(at(3, 31), armed: before), .arm(at(3, 33)))
        XCTAssertEqual(try step(at(4, 29), armed: before), .arm(at(4, 31)))
        XCTAssertEqual(try step(at(4, 31), armed: before), .clear, "an old catch-up wakes nobody")

        let ringing = FeedAlarmPlan.Armed(feed: at(0, 30), ringsAt: at(3, 33), isScheduled: true)
        XCTAssertEqual(try step(at(3, 32), armed: ringing), .keep, "a refresh doesn't put it off")
        XCTAssertEqual(try step(at(3, 40), armed: ringing), .keep)
        XCTAssertEqual(try step(at(3, 40), armed: .init(feed: at(0, 30))), .clear, "and once is enough")
    }

    func testALateRingNeedsASleepingParentWhoIsOn() throws {
        try tonight(on: .kileys)
        try fed(at(0, 30), on: "alas-phone")
        var late = try need(at(3, 40))
        XCTAssertFalse(late.isAttended)
        late.isAttended = true
        XCTAssertEqual(FeedAlarmPlan.step(for: late, armed: .init(), now: at(3, 40)), .clear, "Mina is open: Today says so")

        try fed(at(0, 35))   // written down at 3:45 by the parent who is up
        XCTAssertEqual(try step(at(3, 45)), .clear)

        try fed(at(3, 50), on: "alas-phone")
        XCTAssertEqual(try step(at(7, 10)), .arm(at(7, 12)), "7:10 is nobody's block, so everyone is on")
        baby.onDutyDeviceID = "alas-phone"
        XCTAssertEqual(try step(at(7, 10)), .clear)
    }

    /// The state the reviewer found: heard of a minute after it was due.
    func testAFeedLearnedLateStillRingsForTheParentWhoIsOn() {
        let need = FeedAlarmPlan.Need(feed: at(0, 30), due: at(3, 30))
        let old = FeedAlarmPlan.Armed(feed: at(21, 30).addingTimeInterval(-86_400), ringsAt: nil, isScheduled: false)
        XCTAssertNotEqual(FeedAlarmPlan.step(for: need, armed: old, now: at(3, 31)), .clear)
    }

    // MARK: "I'm on"

    func testTakingOverByHandRingsOnTimeAndHandingOffLeavesABackup() throws {
        try tonight(on: .alas)
        try fed(at(0, 30))
        try Shifts.takeOver(baby, in: context)
        XCTAssertEqual(try step(at(0, 40), armed: backup), .arm(at(3, 30)), "Ala stays on: hers is the alarm, not the backup")

        let onTime = FeedAlarmPlan.Armed(feed: at(0, 30), ringsAt: at(3, 30), isScheduled: true)
        try Shifts.handOff(baby, in: context)
        XCTAssertEqual(try step(at(3, 0), armed: onTime), .arm(at(4, 0)))
        XCTAssertEqual(try step(at(3, 32), armed: onTime), .arm(at(4, 0)), "even while hers is snoozed")
    }

    func testHandingOffAFeedFromThePartnersOwnShiftLeavesABackup() throws {
        try tonight(on: .alas)
        try Shifts.takeOver(baby, in: context)
        try fed(at(2, 30))
        let onTime = FeedAlarmPlan.Armed(feed: at(2, 30), ringsAt: at(5, 30), isScheduled: true)
        XCTAssertEqual(try step(at(2, 31), armed: onTime), .keep)
        try Shifts.handOff(baby, in: context)
        XCTAssertEqual(try step(at(2, 45), armed: onTime), .arm(at(6, 0)), "Kiley is asleep, and her phone may not have heard")
    }

    func testThePartnerTakingOverByHandNeedsNoBackup() throws {
        try tonight(on: .alas)
        try fed(at(0, 30))
        baby.onDutyDeviceID = "kileys-phone"
        baby.onDutyName = "Kiley"
        XCTAssertEqual(try step(at(1, 0), armed: backup), .clear, "Kiley tapped it with Mina open")
    }
}
