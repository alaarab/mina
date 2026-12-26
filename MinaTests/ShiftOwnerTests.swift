import CoreData
import XCTest
@testable import Mina

/// Whose phone rings during a block, and whether that phone can.
final class ShiftOwnerTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let calendar = Calendar.current

    override func setUpWithError() throws {
        Prefs.defaults.set("Sam", forKey: Prefs.nameKey)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: .now, in: context)
    }

    override func tearDown() {
        Prefs.defaults.removeObject(forKey: Prefs.nameKey)
        baby = nil
        logbook = nil
    }

    private func at(_ hour: Int, _ minute: Int = 30) -> Date {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!
    }

    private func partnerHasLogged() throws {
        var draft = EntryDraft(kind: .diaper)
        draft.loggedBy = "Kim"
        let entry = try logbook.add(draft, to: baby, in: context)
        entry.deviceID = "kims-phone"
        try context.save()
    }

    /// What Settings makes of "Add a block" with the name changed: every new
    /// block starts out tied to the phone it is typed on.
    private var typedForKim: ShiftBlock { ShiftBlock(name: "Kim", deviceID: Prefs.deviceID, startMinute: 2 * 60, endMinute: 7 * 60) }
    private var mine: ShiftBlock { ShiftBlock(name: "Sam", deviceID: Prefs.deviceID, startMinute: 21 * 60, endMinute: 2 * 60) }

    func testABlockTypedForThePartnerRingsThePartnersPhone() throws {
        try partnerHasLogged()
        try Shifts.save([mine, typedForKim], to: baby, in: context)
        XCTAssertTrue(Shifts.thisPhoneIsOn(for: baby, at: at(23)))
        XCTAssertFalse(Shifts.thisPhoneIsOn(for: baby, at: at(3)), "Kim's shift must not wake Sam")
        XCTAssertEqual(Shifts.blocks(for: baby).map(\.deviceID), [Prefs.deviceID, "kims-phone"], "1.1.1 on Kim's phone goes by the id")

        Prefs.defaults.set("Kim", forKey: Prefs.nameKey)
        XCTAssertTrue(Shifts.thisPhoneIsOn(for: baby, at: at(3)), "on a phone called Kim, whatever its id")
    }

    func testThePhoneThatLastLoggedAsKimOwnsTheShiftEvenWhenBackdating() throws {
        func log(_ hour: Int, created: Int?, phone: String) throws -> LogEntry {
            var draft = EntryDraft(kind: .diaper, startedAt: at(hour, 0))
            draft.loggedBy = "Kim"
            let entry = try logbook.add(draft, to: baby, in: context, save: false)
            entry.createdAt = created.map { at($0, 0) }
            entry.deviceID = phone
            return entry
        }
        _ = try log(10, created: 10, phone: Prefs.deviceID)
        _ = try log(9, created: 12, phone: "kims-phone")
        try context.save()
        try Shifts.save([typedForKim], to: baby, in: context)
        XCTAssertEqual(Shifts.blocks(for: baby).first?.deviceID, "kims-phone")
        XCTAssertFalse(Shifts.thisPhoneIsOn(for: baby, at: at(3)))
        let legacy = try log(11, created: nil, phone: "old-phone")
        try context.save()
        baby.shiftsJSON = String(decoding: try JSONEncoder().encode([typedForKim]), as: UTF8.self)
        try Shifts.repairOwners(for: baby, in: context)
        XCTAssertEqual(Shifts.blocks(for: baby).first?.deviceID, "kims-phone")
        legacy.startedAt = at(13, 0)
        try context.save()
        XCTAssertEqual(Shifts.phone(goingBy: "Kim", for: baby, in: context), "old-phone")
    }

    func testFiftyNewerEntriesByDanaDoNotHideDansPhone() throws {
        Prefs.defaults.set("Dana", forKey: Prefs.nameKey)
        var draft = EntryDraft(kind: .diaper, startedAt: at(1))
        draft.loggedBy = "DAN"
        try logbook.add(draft, to: baby, in: context, save: false).deviceID = "dans-phone"
        for minute in 0..<50 {
            try logbook.add(EntryDraft(kind: .diaper, startedAt: at(2, minute)), to: baby, in: context, save: false)
        }
        try context.save()
        let block = ShiftBlock(name: "Dan", deviceID: Prefs.deviceID, startMinute: 120, endMinute: 420)
        try Shifts.save([block], to: baby, in: context)
        XCTAssertEqual(Shifts.blocks(for: baby).first?.deviceID, "dans-phone")
        XCTAssertFalse(Shifts.thisPhoneIsOn(for: baby, at: at(3, 0)))
    }

    func testABlockForSomebodyNoPhoneKnowsStillRingsHere() throws {
        try Shifts.save([mine, typedForKim], to: baby, in: context)
        XCTAssertTrue(Shifts.thisPhoneIsOn(for: baby, at: at(3)), "the wrong parent beats nobody")
    }

    func testAScheduleSavedByAnOlderVersionIsRepaired() throws {
        baby.shiftsJSON = String(data: try JSONEncoder().encode([typedForKim]), encoding: .utf8)
        try context.save()
        try Shifts.repairOwners(for: baby, in: context)
        XCTAssertTrue(Shifts.thisPhoneIsOn(for: baby, at: at(3)))
        try partnerHasLogged()
        try Shifts.repairOwners(for: baby, in: context)
        XCTAssertFalse(Shifts.thisPhoneIsOn(for: baby, at: at(3)))
    }

    func testMyBlockStaysMineAfterIRenameMyself() throws {
        try partnerHasLogged()
        try Shifts.save([mine], to: baby, in: context)
        Prefs.defaults.set("Dad", forKey: Prefs.nameKey)
        try Shifts.repairOwners(for: baby, in: context)
        XCTAssertTrue(Shifts.thisPhoneIsOn(for: baby, at: at(23)))
    }

    /// An old phone logged under the old name; this one did so last.
    func testMyOldPhoneDoesNotTakeMyBlockAfterIRenameMyself() throws {
        let old = try logbook.add(EntryDraft(kind: .diaper, startedAt: .now.addingTimeInterval(-86_400)), to: baby, in: context)
        old.deviceID = "my-old-phone"
        try logbook.add(EntryDraft(kind: .diaper), to: baby, in: context)
        try Shifts.save([mine], to: baby, in: context)
        Prefs.defaults.set("Dad", forKey: Prefs.nameKey)
        try Shifts.repairOwners(for: baby, in: context)
        XCTAssertTrue(Shifts.thisPhoneIsOn(for: baby, at: at(23)))
    }

    func testABlockHandedBackToMeRingsHere() throws {
        try partnerHasLogged()
        try Shifts.save([typedForKim], to: baby, in: context)
        var block = try XCTUnwrap(Shifts.blocks(for: baby).first)
        block.name = "Sam"
        try Shifts.save([block], to: baby, in: context)
        XCTAssertEqual(Shifts.blocks(for: baby).first?.deviceID, Prefs.deviceID, "or Kim's phone would ring too")
    }

    /// Kim typed both blocks on 1.1.1, which ties both to Kim's phone.
    func testMyBlockTypedOnThePartners111PhoneIsTiedToMine() throws {
        try logbook.add(EntryDraft(kind: .diaper), to: baby, in: context)   // Sam logs on this phone
        baby.shiftsJSON = String(data: try JSONEncoder().encode([ShiftBlock(name: "Sam", deviceID: "kims-phone", startMinute: 21 * 60, endMinute: 2 * 60)]), encoding: .utf8)
        try context.save()
        try Shifts.repairOwners(for: baby, in: context)
        XCTAssertTrue(Shifts.thisPhoneIsOn(for: baby, at: at(23, 0)))
        XCTAssertEqual(Shifts.blocks(for: baby).first?.deviceID, Prefs.deviceID, "1.1.1 goes by the id, so Kim's phone rings in Sam's shift too")
    }

    /// Sam's iPad goes by "Sam" as well. It keeps ringing in Sam's shift, by the
    /// owner's decision, and the two don't take the block from each other.
    func testASecondDeviceWithTheSameNameRingsTooAndLeavesTheBlockAlone() throws {
        try logbook.add(EntryDraft(kind: .diaper), to: baby, in: context).deviceID = "sams-other-device"
        baby.shiftsJSON = String(data: try JSONEncoder().encode([ShiftBlock(name: "Sam", deviceID: "sams-other-device", startMinute: 21 * 60, endMinute: 2 * 60)]), encoding: .utf8)
        try context.save()
        try Shifts.repairOwners(for: baby, in: context)
        XCTAssertEqual(Shifts.blocks(for: baby).first?.deviceID, "sams-other-device")
        XCTAssertTrue(Shifts.thisPhoneIsOn(for: baby, at: at(23, 0)))
    }

    func testNextTurn() throws {
        XCTAssertNil(Shifts.nextTurn(for: baby, from: at(20)), "everyone is on: no turn of its own")
        try partnerHasLogged()
        try Shifts.save([mine, typedForKim], to: baby, in: context)
        XCTAssertEqual(Shifts.nextTurn(for: baby, from: at(20), calendar: calendar), at(21, 0))
        XCTAssertEqual(Shifts.nextTurn(for: baby, from: at(23), calendar: calendar), at(23), "on now")
        XCTAssertEqual(Shifts.nextTurn(for: baby, from: at(3), calendar: calendar), at(21, 0))
        baby.onDutyDeviceID = "kims-phone"
        XCTAssertNil(Shifts.nextTurn(for: baby, from: at(20), calendar: calendar), "until Kim hands off")
        baby.onDutyDeviceID = Prefs.deviceID
        XCTAssertEqual(Shifts.nextTurn(for: baby, from: at(3), calendar: calendar), at(3))
    }

    func testOnlyAPhoneThatWouldStaySilentIsToldSo() {
        func gap(supported: Bool = true, on: Bool = true, blocked: Bool = false, reminders: Bool = false, quiet: Bool = false) -> ShiftAlarmGap? {
            ShiftAlarmGap.find(isSupported: supported, isOn: on, isBlocked: blocked, remindersOn: reminders, isQuiet: quiet)
        }
        XCTAssertNil(gap())
        XCTAssertEqual(gap(on: false, reminders: true), .off)
        XCTAssertEqual(gap(blocked: true), .blocked)
        XCTAssertEqual(gap(quiet: true), .quiet)
        XCTAssertEqual(gap(supported: false, on: false), .unsupported)
        XCTAssertNil(gap(supported: false, on: false, reminders: true), "a notification is all it can do")
        XCTAssertEqual(ShiftAlarmGap.off.title(turn: at(21, 0), now: at(20)), "You're on from \(Format.time(at(21, 0))), and your feed alarm is off")
        XCTAssertEqual(ShiftAlarmGap.quiet.title(turn: at(20), now: at(20)), "This phone is quiet", "You're on is the row above")
    }

    func testAFailedSaveDoesNotLeaveTheShiftHalfChanged() throws {
        final class FullDisk: NSManagedObjectContext, @unchecked Sendable {
            struct DiskFull: Error {}
            var failing = false
            override func save() throws {
                if failing { throw DiskFull() }
                try super.save()
            }
        }
        let flaky = FullDisk(concurrencyType: .mainQueueConcurrencyType)
        flaky.persistentStoreCoordinator = logbook.persistence.container.persistentStoreCoordinator
        let baby = try logbook.createBaby(name: "Olivia", birthDate: .now, in: flaky)
        flaky.failing = true
        XCTAssertThrowsError(try Shifts.takeOver(baby, in: flaky))
        XCTAssertNil(baby.onDutyDeviceID)
        XCTAssertThrowsError(try Shifts.save([mine], to: baby, in: flaky))
        XCTAssertTrue(Shifts.blocks(for: baby).isEmpty)
        XCTAssertFalse(flaky.hasChanges, "or the next bottle would save it along")
    }
}
