import CoreData
import XCTest
@testable import Mina

/// The minutes come from a shortcut, which may hand on seconds or a wrong number.
final class SiriNursingLengthTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let now = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: now, in: context)
    }
    override func tearDown() { (baby, logbook) = (nil, nil); Prefs.lastNursingSide = nil; SpokenStop.remember(at: .distantPast) }

    private func say(_ minutes: Int) throws { _ = try LogNursingIntent.record(side: .left, minutes: minutes, for: baby, in: context, logbook: logbook, now: now) }
    private var feeds: [LogEntry] { logbook.entries(for: baby, from: .distantPast, in: context) }

    /// "Logged nursing on the left for 1200 minutes", and the last feed was 20 hours ago.
    func testTwentyMinutesInSecondsAreNotLoggedAsTwentyHours() throws {
        XCTAssertThrowsError(try say(1200)) { XCTAssertEqual($0.localizedDescription, "1200 minutes is too long for one feed, so nothing was logged.") }
        XCTAssertTrue(feeds.isEmpty)
        try say(45)
        XCTAssertEqual(feeds.first?.duration(now: now), 45 * 60)
    }

    func testNorDoTheyMoveTheStartOfATimer() throws {
        let start = now.addingTimeInterval(-600)
        let timer = try logbook.startNursing(side: .left, for: baby, at: start, in: context)
        XCTAssertThrowsError(try say(1200))
        XCTAssertEqual(timer.startedAt, start)
        XCTAssertNil(timer.endedAt)
    }
}
