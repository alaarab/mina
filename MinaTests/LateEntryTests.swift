import CoreData
import XCTest
@testable import Mina

/// What is logged 40 minutes late, with taps on "-30m" and not the wheels of the date picker.
final class LateEntryTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_780_000_000)
    private func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }

    func testThreeTapsAreFortyMinutes() {
        XCTAssertEqual([-30, -5, -5].reduce(now) { EntryInput.moved($0, by: $1, in: .distantPast ... now) }, ago(40))
    }

    /// A tap too many the other way is now, and not in ten minutes.
    func testATimeStaysWithinWhatItCanBe() {
        XCTAssertEqual(EntryInput.moved(ago(5), by: 15, in: .distantPast ... now), now)
        XCTAssertEqual(EntryInput.moved(ago(5), by: -15, in: ago(10) ... now), ago(10), "she can't wake up before she fell asleep")
    }

    /// "+5m" on a time that is now would be a button that does nothing.
    func testAButtonThatWouldDoNothingIsOff() {
        let past = Date.distantPast ... now
        XCTAssertTrue(EntryInput.canMove(now, by: -30, in: past))
        XCTAssertFalse(EntryInput.canMove(now, by: 5, in: past))
        XCTAssertFalse(EntryInput.canMove(ago(0.5), by: 5, in: past), "the sheet has been open for half a minute")
        XCTAssertTrue(EntryInput.canMove(ago(2), by: 5, in: past))
        XCTAssertFalse(EntryInput.canMove(ago(10), by: -5, in: ago(10) ... now))
        XCTAssertFalse(EntryInput.canMove(now.addingTimeInterval(60), by: 5, in: past), "the picker takes one a minute ahead")
    }

    // MARK: From the bar that offers Undo

    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUp() { logbook = Logbook(persistence: PersistenceController(inMemory: true)) }

    func testTheBarKnowsWhatItWasAbout() throws {
        let baby = try logbook.createBaby(name: "Test", birthDate: ago(60 * 24 * 20), in: context)
        let entry = try logbook.add(EntryDraft(kind: .diaper, startedAt: now), to: baby, in: context)
        struct DiskFull: Error {}
        let offer = UndoOffer(message: "Wet diaper logged", entry: entry) { throw DiskFull() }
        XCTAssertEqual(offer.entryToEdit, entry)
        XCTAssertEqual(offer.run()?.again?.entryToEdit, entry, "after an Undo that failed")
        XCTAssertEqual(offer.spoken, "Wet diaper logged. Edit and Undo are at the bottom of the screen.")

        // The partner deleted it in those seconds.
        try logbook.delete(entry, in: context)
        XCTAssertNil(offer.entryToEdit)
    }

    func testWhatIsGoneCanOnlyBeUndone() {
        let offer = UndoOffer(message: "Bath deleted") {}
        XCTAssertNil(offer.entryToEdit)
        XCTAssertEqual(offer.spoken, "Bath deleted. Undo is at the bottom of the screen.")
    }
}
