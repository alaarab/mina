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
        Prefs.defaults.set("Ala", forKey: Prefs.nameKey)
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
        draft.loggedBy = "Kiley"
        let entry = try logbook.add(draft, to: baby, in: context)
        entry.deviceID = "kileys-phone"
        try context.save()
    }

    /// What Settings makes of "Add a block" with the name changed: every new
    /// block starts out tied to the phone it is typed on.
    private var typedForKiley: ShiftBlock { ShiftBlock(name: "Kiley", deviceID: Prefs.deviceID, startMinute: 2 * 60, endMinute: 7 * 60) }
    private var mine: ShiftBlock { ShiftBlock(name: "Ala", deviceID: Prefs.deviceID, startMinute: 21 * 60, endMinute: 2 * 60) }

    func testABlockTypedForThePartnerRingsThePartnersPhone() throws {
        try partnerHasLogged()
        try Shifts.save([mine, typedForKiley], to: baby, in: context)
        XCTAssertTrue(Shifts.thisPhoneIsOn(for: baby, at: at(23)))
        XCTAssertFalse(Shifts.thisPhoneIsOn(for: baby, at: at(3)), "Kiley's shift must not wake Ala")
        XCTAssertEqual(Shifts.blocks(for: baby).map(\.deviceID), [Prefs.deviceID, "kileys-phone"], "1.1.1 on Kiley's phone goes by the id")

        Prefs.defaults.set("Kiley", forKey: Prefs.nameKey)
        XCTAssertTrue(Shifts.thisPhoneIsOn(for: baby, at: at(3)), "on a phone called Kiley, whatever its id")
    }

    func testABlockForSomebodyNoPhoneKnowsStillRingsHere() throws {
        try Shifts.save([mine, typedForKiley], to: baby, in: context)
        XCTAssertTrue(Shifts.thisPhoneIsOn(for: baby, at: at(3)), "the wrong parent beats nobody")
    }

    func testAScheduleSavedByAnOlderVersionIsRepaired() throws {
        baby.shiftsJSON = String(data: try JSONEncoder().encode([typedForKiley]), encoding: .utf8)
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
        try Shifts.save([typedForKiley], to: baby, in: context)
        var block = try XCTUnwrap(Shifts.blocks(for: baby).first)
        block.name = "Ala"
        try Shifts.save([block], to: baby, in: context)
        XCTAssertEqual(Shifts.blocks(for: baby).first?.deviceID, Prefs.deviceID, "or Kiley's phone would ring too")
    }

    /// Kiley typed both blocks on 1.1.1, which ties both to Kiley's phone.
    func testMyBlockTypedOnThePartners111PhoneIsTiedToMine() throws {
        try logbook.add(EntryDraft(kind: .diaper), to: baby, in: context)   // Ala logs on this phone
        baby.shiftsJSON = String(data: try JSONEncoder().encode([ShiftBlock(name: "Ala", deviceID: "kileys-phone", startMinute: 21 * 60, endMinute: 2 * 60)]), encoding: .utf8)
        try context.save()
        try Shifts.repairOwners(for: baby, in: context)
        XCTAssertTrue(Shifts.thisPhoneIsOn(for: baby, at: at(23, 0)))
        XCTAssertEqual(Shifts.blocks(for: baby).first?.deviceID, Prefs.deviceID, "1.1.1 goes by the id, so Kiley's phone rings in Ala's shift too")
    }

    /// Ala's iPad goes by "Ala" as well. It keeps ringing in Ala's shift, by the
    /// owner's decision, and the two don't take the block from each other.
    func testASecondDeviceWithTheSameNameRingsTooAndLeavesTheBlockAlone() throws {
        try logbook.add(EntryDraft(kind: .diaper), to: baby, in: context).deviceID = "alas-other-device"
        baby.shiftsJSON = String(data: try JSONEncoder().encode([ShiftBlock(name: "Ala", deviceID: "alas-other-device", startMinute: 21 * 60, endMinute: 2 * 60)]), encoding: .utf8)
        try context.save()
        try Shifts.repairOwners(for: baby, in: context)
        XCTAssertEqual(Shifts.blocks(for: baby).first?.deviceID, "alas-other-device")
        XCTAssertTrue(Shifts.thisPhoneIsOn(for: baby, at: at(23, 0)))
    }

    func testNextTurn() throws {
        XCTAssertNil(Shifts.nextTurn(for: baby, from: at(20)), "everyone is on: no turn of its own")
        try partnerHasLogged()
        try Shifts.save([mine, typedForKiley], to: baby, in: context)
        XCTAssertEqual(Shifts.nextTurn(for: baby, from: at(20), calendar: calendar), at(21, 0))
        XCTAssertEqual(Shifts.nextTurn(for: baby, from: at(23), calendar: calendar), at(23), "on now")
        XCTAssertEqual(Shifts.nextTurn(for: baby, from: at(3), calendar: calendar), at(21, 0))
        baby.onDutyDeviceID = "kileys-phone"
        XCTAssertNil(Shifts.nextTurn(for: baby, from: at(20), calendar: calendar), "until Kiley hands off")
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
        final class FullDisk: NSManagedObjectContext {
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
