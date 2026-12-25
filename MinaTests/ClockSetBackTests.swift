import CoreData
import XCTest
@testable import Mina

/// A parent who sets the clock by hand in another time zone, and goes back to the
/// automatic one days later. What was logged in between is hours ahead of now.
final class ClockSetBackTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let now = Date.now

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Ada", birthDate: now, in: context)
        SpokenStop.remember(at: .distantPast)
    }
    override func tearDown() {
        (baby, logbook) = (nil, nil)
        SpokenStop.remember(at: .distantPast)
    }

    private func wet(_ hours: Double) throws -> LogEntry {
        var draft = EntryDraft(kind: .diaper, startedAt: now.addingTimeInterval(hours * 3600))
        draft.diaper = .wet
        let entry = try logbook.add(draft, to: baby, in: context)
        entry.createdAt = draft.startedAt
        try context.save()
        return entry
    }

    /// It took the diaper of three hours ahead for the first half of a double tap.
    func testATapOnTheWidgetIsLogged() throws {
        _ = try wet(3)
        var draft = EntryDraft(kind: .diaper)
        draft.diaper = .wet
        logFromWidget(draft, logbook: logbook)
        XCTAssertEqual(logbook.entries(for: baby, from: .distantPast, in: context).count, 2)
        draft.startedAt = .now
        logFromWidget(draft, logbook: logbook)
        XCTAssertEqual(logbook.entries(for: baby, from: .distantPast, in: context).count, 2, "a double tap still is one")
    }
}
