import CoreData
import XCTest
@testable import Mina

/// "Ten minutes of tummy time", a bottle, "no, fifteen". That made the first entry longer
/// and none new, and "undo" right after it took out the bottle.
final class SiriUndoTummyTimeTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Ada", birthDate: .now, in: context)
        SpokenStop.remember(at: .distantPast)
    }
    override func tearDown() {
        (baby, logbook) = (nil, nil)
        SpokenStop.remember(at: .distantPast)
    }

    private func say(_ minutes: Int) throws { _ = try LogTummyTimeIntent.record(minutes: minutes, for: baby, in: context, logbook: logbook) }

    func testALongerTimeIsNotAnEntryToUndo() throws {
        try say(10)
        XCTAssertFalse(SpokenStop.wasLast(in: context), "the ten minutes can be undone")
        try logbook.add(EntryDraft(kind: .bottle), to: baby, in: context)
        try say(10)
        XCTAssertFalse(SpokenStop.wasLast(in: context), "nothing was changed")
        try say(15)
        XCTAssertTrue(SpokenStop.wasLast(in: context))
        XCTAssertEqual(logbook.entries(for: baby, from: .distantPast, in: context).count, 2)
    }
}
