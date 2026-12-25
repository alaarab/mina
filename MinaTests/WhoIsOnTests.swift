import CoreData
import XCTest
@testable import Mina

/// Today's "who's on" card is for two phones. Alone, "Alarms and alerts go to
/// both phones" names one that isn't there.
final class WhoIsOnTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var baby: Baby!
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        context = logbook.persistence.container.viewContext
        baby = try logbook.createBaby(name: "Test", birthDate: start, in: context)
    }

    private func shows(isShared: Bool = false) -> Bool {
        TodayLog.showsWhoIsOn(for: baby, entries: logbook.entries(for: baby, from: .distantPast, in: context), isShared: isShared)
    }

    func testOnePhoneIsNotToldAboutTwo() throws {
        XCTAssertFalse(shows())
        try logbook.add(EntryDraft(kind: .bath, startedAt: start), to: baby, in: context)
        XCTAssertFalse(shows(), "logged on this phone")
        XCTAssertTrue(shows(isShared: true), "shared, though the partner has logged nothing yet")
    }

    func testAnotherPhoneOnTheSameAccountCounts() throws {
        try logbook.add(EntryDraft(kind: .bath, startedAt: start), to: baby, in: context).deviceID = "other phone"
        XCTAssertTrue(shows())
    }

    /// Sharing was stopped while the partner was on. Hidden, nobody could take over.
    func testSomebodyOnOrPlannedAlwaysShows() throws {
        baby.onDutyDeviceID = "other phone"
        XCTAssertTrue(shows())
        baby.onDutyDeviceID = nil
        baby.shiftsJSON = String(data: try JSONEncoder().encode([ShiftBlock(name: "Sam", startMinute: 0, endMinute: 300)]), encoding: .utf8)
        XCTAssertTrue(shows())
    }
}
