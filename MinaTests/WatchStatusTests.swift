import CoreData
import XCTest
@testable import Mina

/// What the phone tells the watch to show.
final class WatchStatusTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUp() { logbook = Logbook(persistence: PersistenceController(inMemory: true)) }
    override func tearDown() { logbook = nil }

    func testTheWatchIsToldWhenTheLogIsGone() {
        let status = logbook.watchStatus(for: nil, in: context)
        XCTAssertEqual(status["babyID"] as? String, "")
        XCTAssertEqual(status["babyName"] as? String, "Mina")
        XCTAssertNotNil(status["lastFeedTitle"], "the watch keeps the old one when this is missing")
        XCTAssertNil(status["lastFeed"])
        XCTAssertNil(status["sleepingSince"])
    }

    func testTheWatchHearsOfTheNapUntilItIsForgotten() throws {
        let baby = try logbook.createBaby(name: "Olivia", birthDate: .now, in: context)
        let start = Date(timeIntervalSince1970: 1_780_000_000)
        try logbook.add(EntryDraft(kind: .sleep, startedAt: start), to: baby, in: context)
        let status = logbook.watchStatus(for: baby, in: context, now: start.addingTimeInterval(3600))
        XCTAssertEqual(status["babyName"] as? String, "Olivia")
        XCTAssertEqual(status["sleepingSince"] as? Double, start.timeIntervalSince1970)
        XCTAssertEqual(status["lastFeedTitle"] as? String, "No feeds yet")
        XCTAssertNil(logbook.watchStatus(for: baby, in: context, now: start.addingTimeInterval(25 * 3600))["sleepingSince"])
    }

    func testTheWatchIsToldItMayOnlyLook() throws {
        let baby = try logbook.createBaby(name: "Olivia", birthDate: .now, in: context)
        let other = UUID()
        func tap(_ id: UUID?) -> [String: Any] {
            ["action": "pee", "babyID": id?.uuidString ?? "", "id": UUID().uuidString, "at": Date.now.timeIntervalSince1970]
        }
        XCTAssertNil(logbook.watchStatus(for: baby, in: context)["viewOnly"], "her own log")
        XCTAssertNil(logbook.watchStatus(for: baby, in: context, kept: [tap(baby.id)])["notSaved"], "this one is tried again")

        let looking = logbook.watchStatus(for: baby, in: context, viewOnly: true, kept: [tap(other)])
        XCTAssertEqual(looking["viewOnly"] as? Bool, true)
        XCTAssertNil(looking["notSaved"], "that tap was for another log")
        XCTAssertEqual(logbook.watchStatus(for: baby, in: context, viewOnly: true, kept: [tap(baby.id)])["notSaved"] as? Bool, true)
    }
}
