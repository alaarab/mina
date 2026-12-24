import CoreData
import XCTest
@testable import Mina

/// A phone without a name signs as "Me", in "I'm on" and on a new block. Its
/// partner's phone read "Me is on" and "Backup for Me's shift".
final class UnnamedPhoneTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUpWithError() throws {
        clear()
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: at(0, 0), in: context)
    }

    override func tearDown() {
        clear()
        baby = nil
        logbook = nil
    }

    private func clear() { for key in [Prefs.nameKey, FeedAlarm.onKey, FeedAlarm.gapKey] { Prefs.defaults.removeObject(forKey: key) } }

    private func at(_ hour: Int, _ minute: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!
    }

    private func imOn(_ name: String?, on device: String) {
        baby.onDutyName = name
        baby.onDutyDeviceID = device
        baby.onDutySince = at(0, 0)
    }

    private func block(_ name: String, on device: String) throws {
        baby.shiftsJSON = String(data: try JSONEncoder().encode([ShiftBlock(name: name, deviceID: device, startMinute: 0, endMinute: 6 * 60)]), encoding: .utf8)
    }

    func testAnotherPhoneWithoutANameIsYourPartner() throws {
        for name in ["Me", "", " me ", nil] {
            baby.shiftsJSON = nil
            imOn(name, on: "partners-phone")
            XCTAssertEqual(Shifts.onDutyLabel(for: baby, at: at(3, 0)), "Your partner", "I'm on, \(name ?? "nil")")
            baby.onDutyDeviceID = nil
            try block(name ?? "", on: "partners-phone")
            XCTAssertEqual(Shifts.onDutyLabel(for: baby, at: at(3, 0)), "Your partner", "a block, \(name ?? "nil")")
            XCTAssertNil(Shifts.onDutyLabel(for: baby, at: at(7, 0)))
        }
        imOn("Kiley", on: "partners-phone")
        XCTAssertEqual(Shifts.onDutyLabel(for: baby, at: at(3, 0)), "Kiley")
    }

    func testTheBackupSaysYourPartner() throws {
        FeedAlarm.isOn = true
        FeedAlarm.gapMinutes = 180
        try block("Me", on: "partners-phone")
        try logbook.add(EntryDraft(kind: .bottle, startedAt: at(0, 30)), to: baby, in: context)
        let need = try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, now: at(0, 31))).alarm
        XCTAssertEqual(FeedAlarmPlan.title(babyName: "Mina", backupFor: need.partner), "Backup for your partner's shift · Mina's feed")
    }

    /// 1.1.1 shows the name as it is, and goes by the phone.
    func testWhatIsStoredStaysAsItWas() throws {
        try Shifts.takeOver(baby, in: context, checking: { _ in })
        XCTAssertEqual(baby.onDutyName, "Me")
        XCTAssertEqual(baby.onDutyDeviceID, Prefs.deviceID)
        XCTAssertTrue(Shifts.thisPhoneIsOn(for: baby, at: at(3, 0)))
    }

    /// Kiley typed "Me" as their name, and Ala's phone has none.
    func testAParentWhoTypedMeIsNotOnInTheOthersPlace() throws {
        Prefs.defaults.set("Me", forKey: Prefs.nameKey)
        try logbook.add(EntryDraft(kind: .bottle, startedAt: at(0, 30)), to: baby, in: context)
        imOn("Me", on: "alas-phone")
        XCTAssertFalse(Shifts.tookOver(baby))
        XCTAssertFalse(Shifts.thisPhoneIsOn(for: baby, at: at(3, 0)))
        XCTAssertEqual(Shifts.onDutyLabel(for: baby, at: at(3, 0)), "Your partner")

        baby.onDutyDeviceID = nil
        try block("Me", on: "alas-phone")
        XCTAssertFalse(Shifts.thisPhoneIsOn(for: baby, at: at(3, 0)))
        // Opening the schedule, or saving it, doesn't take the block over.
        try Shifts.repairOwners(for: baby, in: context, checking: { _ in })
        try Shifts.save(Shifts.blocks(for: baby), to: baby, in: context, checking: { _ in })
        XCTAssertEqual(Shifts.blocks(for: baby).first?.deviceID, "alas-phone")

        imOn("Me", on: Prefs.deviceID)
        XCTAssertTrue(Shifts.tookOver(baby), "their own phone still goes by its id")
    }

    /// The other way round: on Ala's phone, "Me" is the phone Kiley logs from.
    func testAnUnnamedPhoneKeepsItsOwnBlock() throws {
        try logbook.add(EntryDraft(kind: .bottle, startedAt: at(0, 30)), to: baby, in: context).deviceID = "kileys-phone"
        logbook.lastFeed(for: baby, in: context)?.loggedBy = "Me"
        let mine = ShiftBlock(name: "Me", deviceID: Prefs.deviceID, startMinute: 0, endMinute: 6 * 60)
        try Shifts.save([mine], to: baby, in: context, checking: { _ in })
        XCTAssertEqual(Shifts.blocks(for: baby), [mine])
        XCTAssertTrue(Shifts.thisPhoneIsOn(for: baby, at: at(3, 0)))
    }
}
