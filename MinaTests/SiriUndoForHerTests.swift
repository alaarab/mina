import CoreData
import XCTest
@testable import Mina

/// "Undo the last entry" in a shortcut that names the child, and after something Siri
/// changed rather than added.
final class SiriUndoForHerTests: XCTestCase {
    private var logbook: Logbook!
    private var ada: Baby!
    private var ben: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        ada = try logbook.createBaby(name: "Ada", birthDate: .now, in: context)
        ben = try logbook.createBaby(name: "Ben", birthDate: .now, in: context)
        SpokenStop.remember(at: .distantPast)
    }
    override func tearDown() {
        (ada, ben, logbook) = (nil, nil, nil)
        SpokenStop.remember(at: .distantPast)
    }

    private func bottle(for baby: Baby) throws { try logbook.add(EntryDraft(kind: .bottle), to: baby, in: context) }
    private func wake(_ baby: Baby) throws {
        try logbook.startSleep(for: baby, at: .now.addingTimeInterval(-3600), in: context)
        _ = try EndSleepIntent.wake(baby, in: context, logbook: logbook)
    }

    /// It took out Ada's bottle from before she slept.
    func testWhatEndedLastIsHers() throws {
        try bottle(for: ada)
        try bottle(for: ben)
        try wake(ada)
        XCTAssertTrue(SpokenStop.wasLast(for: ada.id, in: context))
        XCTAssertFalse(SpokenStop.wasLast(for: ben.id, in: context), "his bottle can be undone")
        XCTAssertTrue(SpokenStop.wasLast(in: context), "nobody named")
    }

    func testABottleForHimSinceDoesNotChangeWhatWasLastForHer() throws {
        try bottle(for: ada)
        try wake(ada)
        try bottle(for: ben)
        XCTAssertTrue(SpokenStop.wasLast(for: ada.id, in: context))
        XCTAssertFalse(SpokenStop.wasLast(in: context))
        try bottle(for: ada)
        XCTAssertFalse(SpokenStop.wasLast(for: ada.id, in: context))
    }

    func testWakingBothChildrenKeepsBothStops() throws {
        try bottle(for: ada)
        try wake(ada)
        try bottle(for: ben)
        try wake(ben)
        XCTAssertTrue(SpokenStop.wasLast(for: ada.id, in: context))
        XCTAssertTrue(SpokenStop.wasLast(for: ben.id, in: context))
        XCTAssertTrue(SpokenStop.wasLast(in: context), "his wake came after his bottle")
        try bottle(for: ada)
        XCTAssertFalse(SpokenStop.wasLast(in: context))
        XCTAssertTrue(SpokenStop.wasLast(for: ben.id, in: context))
    }

    func testAStopFromThePreviousVersionSurvivesTheNextOne() throws {
        Prefs.defaults.set(Date.now - 60, forKey: "siri.stoppedTimer")
        Prefs.defaults.set(ada.id?.uuidString, forKey: "siri.stoppedTimerBaby")
        XCTAssertTrue(SpokenStop.wasLast(for: ada.id, in: context))
        XCTAssertFalse(SpokenStop.wasLast(for: ben.id, in: context))
        try wake(ben)
        XCTAssertTrue(SpokenStop.wasLast(for: ada.id, in: context))
    }
}
