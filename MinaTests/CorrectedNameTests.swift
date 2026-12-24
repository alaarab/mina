import CoreData
import XCTest
@testable import Mina

/// "Your name" corrected after shifts were set up with it.
final class CorrectedNameTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUpWithError() throws {
        Prefs.defaults.set("Kylie", forKey: Prefs.nameKey)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: .now, in: context)
    }

    override func tearDown() {
        Prefs.defaults.removeObject(forKey: Prefs.nameKey)
        baby = nil
        logbook = nil
    }

    private func block(_ name: String, on phone: String = Prefs.deviceID, from hour: Int = 0) -> ShiftBlock {
        ShiftBlock(name: name, deviceID: phone, startMinute: hour * 60, endMinute: (hour + 2) * 60)
    }

    private func logs(_ name: String, on phone: String) throws {
        var draft = EntryDraft(kind: .diaper)
        draft.loggedBy = name
        try logbook.add(draft, to: baby, in: context).deviceID = phone
        try context.save()
    }

    private func correct(to name: String) {
        let before = Prefs.yourName
        Prefs.defaults.set(name, forKey: Prefs.nameKey)
        YourName.changed(from: before, in: context)
    }

    private var names: [String] { Shifts.blocks(for: baby).map(\.name) }

    /// Both phones said "Kylie is on" every night, and this one's Shifts screen
    /// that no phone goes by that name.
    func testThisPhonesShiftsTakeTheNewNameAndNoOthers() throws {
        try Shifts.save([block("Kylie"), block("Ala", on: "alas-phone", from: 2), block("Grandma", from: 4), block("kylie ", from: 6)], to: baby, in: context)
        XCTAssertEqual(names, ["Kylie", "Ala", "Grandma", "kylie "])
        correct(to: " Kiley ")
        XCTAssertEqual(names, ["Kiley", "Ala", "Grandma", "Kiley"])
        XCTAssertEqual(Shifts.blocks(for: baby).map(\.deviceID), [Prefs.deviceID, "alas-phone", Prefs.deviceID, Prefs.deviceID])
        XCTAssertEqual(Shifts.standIns(for: baby).count, 1, "only Grandma's")
    }

    func testIAmOnTakesTheNewNameToo() throws {
        try Shifts.takeOver(baby, in: context)
        let since = baby.onDutySince
        correct(to: "Kiley")
        XCTAssertEqual(baby.onDutyName, "Kiley")
        XCTAssertEqual(baby.onDutySince, since)

        baby.onDutyDeviceID = "alas-phone"
        baby.onDutyName = "Kiley"
        correct(to: "Kay")
        XCTAssertEqual(baby.onDutyName, "Kiley", "tapped on the other phone")
    }

    func testAShiftSetUpBeforeThePhoneHadANameGetsIt() throws {
        Prefs.defaults.removeObject(forKey: Prefs.nameKey)
        try Shifts.save([block(Shifts.unnamed), block(Shifts.unnamed, on: "alas-phone", from: 2)], to: baby, in: context)
        correct(to: "Kiley")
        XCTAssertEqual(names, ["Kiley", "Me"])
    }

    /// The partner's name typed as this phone's own by mistake: the shift is the
    /// partner's, and finds their phone by that name.
    func testAShiftOfAnotherPhoneThatGoesByTheOldNameIsLeftToIt() throws {
        try Shifts.save([block("Kylie")], to: baby, in: context)
        try logs("Kylie", on: "kylies-phone")
        correct(to: "Ala")
        XCTAssertEqual(names, ["Kylie"])
        try Shifts.repairOwners(for: baby, in: context)
        XCTAssertEqual(Shifts.blocks(for: baby).map(\.deviceID), ["kylies-phone"])
    }

    func testClearingTheNameLeavesTheShiftsAlone() throws {
        try Shifts.save([block("Kylie")], to: baby, in: context)
        correct(to: "")
        XCTAssertEqual(names, ["Kylie"])
    }
}
