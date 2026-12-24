import CoreData
import XCTest
@testable import Mina

/// When a phone is asked for a name, and when the name it gives is no use.
final class YourNameTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUpWithError() throws {
        clear()
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: .now, in: context)
    }

    override func tearDown() {
        clear()
        baby = nil
        logbook = nil
    }

    private func clear() {
        for key in [Prefs.nameKey, YourName.askedKey] { Prefs.defaults.removeObject(forKey: key) }
    }

    private func logs(_ name: String?, on phone: String, daysAgo: Double = 0) throws {
        var draft = EntryDraft(kind: .diaper)
        draft.loggedBy = name ?? ""
        let entry = try logbook.add(draft, to: baby, in: context)
        entry.deviceID = phone
        entry.createdAt = .now.addingTimeInterval(-daysAgo * 86_400)
        try context.save()
    }

    private func isTaken(_ name: String) -> Bool { YourName.isTaken(name, in: baby, context: context) }

    func testAPhoneIsAskedOnceAndNotAtAllWithAName() {
        XCTAssertTrue(YourName.shouldAsk())
        YourName.save("  ")
        XCTAssertFalse(YourName.shouldAsk(), "skipped")
        XCTAssertEqual(Prefs.yourName, "")
        clear()
        YourName.save(" Sam ")
        XCTAssertEqual(Prefs.yourName, "Sam")
        XCTAssertFalse(YourName.shouldAsk())
        clear()
        Prefs.defaults.set("Kiley", forKey: Prefs.nameKey)   // from Settings, before there was a question
        XCTAssertFalse(YourName.shouldAsk())
        YourName.save("")
        XCTAssertEqual(Prefs.yourName, "Kiley", "closing the question takes no name away")
    }

    func testAPartnerWithTheSameNameIsNoticed() throws {
        try logs("Sam", on: "partners-phone")
        XCTAssertTrue(isTaken("Sam"))
        XCTAssertTrue(isTaken(" sam "), "shifts don't tell these apart either")
        XCTAssertFalse(isTaken("Sam K"))
        XCTAssertFalse(isTaken(" "))

        // What the notice says: this phone rings in the partner's shift.
        let block = ShiftBlock(name: "Sam", deviceID: "partners-phone", startMinute: 0, endMinute: 24 * 60)
        XCTAssertFalse(rings(in: block))
        YourName.save("sam")
        XCTAssertTrue(rings(in: block))
    }

    private func rings(in block: ShiftBlock) -> Bool {
        baby.shiftsJSON = (try? JSONEncoder().encode([block])).flatMap { String(data: $0, encoding: .utf8) }
        return Shifts.thisPhoneIsOn(for: baby)
    }

    func testMyOwnEntriesAndNamelessOnesDontCount() throws {
        try logs("Sam", on: Prefs.deviceID)
        try logs(nil, on: "partners-phone")
        XCTAssertFalse(isTaken("Sam"))
    }

    func testTheNoticeGoesOnceThePartnerChangesTheirName() throws {
        try logs("Sam", on: "partners-phone", daysAgo: 2)
        XCTAssertTrue(isTaken("Sam"))
        try logs("Dad", on: "partners-phone")
        XCTAssertFalse(isTaken("Sam"))
        XCTAssertTrue(isTaken("Dad"))
    }

    func testAPhoneThatWasReplacedWeeksAgoDoesntCount() throws {
        try logs("Sam", on: "my-old-phone", daysAgo: 20)
        XCTAssertFalse(isTaken("Sam"))
    }
}
