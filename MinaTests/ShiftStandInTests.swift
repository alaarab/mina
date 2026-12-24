import CoreData
import XCTest
@testable import Mina

/// The Shifts screen says when this phone rings in somebody else's name.
final class ShiftStandInTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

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

    /// As typed in Settings: every new block starts out tied to this phone.
    private func block(_ name: String, on phone: String = Prefs.deviceID) -> ShiftBlock {
        ShiftBlock(name: name, deviceID: phone, startMinute: 2 * 60, endMinute: 7 * 60)
    }

    private func save(_ blocks: ShiftBlock...) throws { try Shifts.save(blocks, to: baby, in: context) }

    private var ringsAtThree: Bool {
        Shifts.thisPhoneIsOn(for: baby, at: Calendar.current.date(bySettingHour: 3, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!)
    }

    private func kileyLogs() throws {
        var draft = EntryDraft(kind: .diaper)
        draft.loggedBy = "Kiley"
        try logbook.add(draft, to: baby, in: context).deviceID = "kileys-phone"
        try context.save()
    }

    func testABlockForAPartnerNoPhoneKnowsSaysThisPhoneRings() throws {
        let kileys = block("Kiley")
        try save(kileys)
        XCTAssertEqual(Shifts.standIns(for: baby), [kileys.id])
        XCTAssertTrue(ringsAtThree, "what the notice says")

        // What it asks for, and then opening the screen again.
        try kileyLogs()
        try Shifts.repairOwners(for: baby, in: context)
        XCTAssertTrue(Shifts.standIns(for: baby).isEmpty)
        XCTAssertTrue(Shifts.tiedToThisPhone(for: baby).isEmpty, "the phone icon says so too")
        XCTAssertFalse(ringsAtThree)
    }

    func testAPartnerWhoHasLoggedNeedsNoNotice() throws {
        try kileyLogs()
        try save(block("Kiley"))
        XCTAssertTrue(Shifts.standIns(for: baby).isEmpty)
    }

    func testMyOwnBlocksNeedNoNotice() throws {
        try save(block("Ala"), block(" ala "), block(""))
        XCTAssertTrue(Shifts.standIns(for: baby).isEmpty)
        Prefs.defaults.removeObject(forKey: Prefs.nameKey)
        try save(block(Shifts.unnamed))
        XCTAssertTrue(Shifts.standIns(for: baby).isEmpty, "added on a phone without a name")
    }

    func testABlockThatRingsOnTheOtherPhoneIsNotThisPhonesToExplain() throws {
        try save(block("Grandma", on: "kileys-phone"))
        XCTAssertFalse(ringsAtThree)
        XCTAssertTrue(Shifts.standIns(for: baby).isEmpty)
    }
}
