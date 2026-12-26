import CoreData
import XCTest
@testable import Mina

/// The Log nursing shortcut with Minutes filled in, while the timer runs.
final class NursingMinutesTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let now = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: now, in: context)
    }

    override func tearDown() { baby = nil; logbook = nil; Prefs.lastNursingSide = nil }

    private func nursed(minutes: Int, timerStarted ago: Double) throws -> EntrySnapshot {
        try logbook.startNursing(side: .left, for: baby, at: now.addingTimeInterval(-ago * 60), in: context)
        return try LogNursingIntent.record(side: .left, minutes: minutes, for: baby, in: context, logbook: logbook, now: now).0
    }

    private var feeds: [LogEntry] { logbook.entries(for: baby, from: .distantPast, in: context) }

    func testNursedForTwelveMinutesDuringTheTimerIsOneFeed() throws {
        let feed = try nursed(minutes: 12, timerStarted: 12)
        XCTAssertEqual(feeds.count, 1)
        XCTAssertNil(logbook.ongoingNursing(for: baby, in: context))
        XCTAssertEqual(feed.startedAt, now.addingTimeInterval(-12 * 60))
        XCTAssertEqual(feed.endedAt, now)
    }

    func testTheMinutesSaidBeatATimerLeftOn() throws {
        let feed = try nursed(minutes: 15, timerStarted: 90)
        XCTAssertEqual(feeds.count, 1)
        XCTAssertEqual(feed.startedAt, now.addingTimeInterval(-90 * 60), "she started eating when it was tapped")
        XCTAssertEqual(feed.endedAt, now.addingTimeInterval(-75 * 60))
    }

    func testTheMinutesSaidBeatATimerStartedLate() throws {
        let feed = try nursed(minutes: 20, timerStarted: 5)
        XCTAssertEqual(feeds.count, 1)
        XCTAssertEqual(feed.startedAt, now.addingTimeInterval(-20 * 60))
        XCTAssertEqual(feed.endedAt, now)
    }

    func testSpokenMinutesCoverTheOtherPhonesTimerOnlyOnce() throws {
        let before = (FeedAlarm.isOn, FeedAlarm.gapMinutes)
        defer { (FeedAlarm.isOn, FeedAlarm.gapMinutes) = before }
        (FeedAlarm.isOn, FeedAlarm.gapMinutes) = (true, 180)
        let other = try logbook.startNursing(side: .right, for: baby, at: now.addingTimeInterval(-10 * 60), in: context)
        other.deviceID = "other-phone"
        other.note = "Burped"
        try logbook.switchNursingSide(other, at: now.addingTimeInterval(-7 * 60), in: context)
        var draft = EntryDraft(kind: .nursing, startedAt: now.addingTimeInterval(-5 * 60))
        draft.side = .left
        draft.label = "left:\(Int(draft.startedAt.timeIntervalSince1970))"
        let timer = try logbook.add(draft, to: baby, in: context)

        let result = try LogNursingIntent.record(side: .right, minutes: 20, for: baby, in: context, logbook: logbook, now: now)
        XCTAssertTrue(result.stoppedTimer)
        XCTAssertEqual(timer.label, "right 13m · left 7m")
        XCTAssertEqual(timer.note, "Burped")
        XCTAssertEqual(feeds, [timer])
        let start = now.addingTimeInterval(-20 * 60)
        XCTAssertEqual(logbook.lastFeed(for: baby, now: now, in: context)?.startedAt, start)
        XCTAssertEqual(DaySummary(entries: feeds, day: start, now: now).feeds, 1)
        XCTAssertEqual(FeedAlerts.outlook(logbook: logbook, in: context, now: now)?.alarm.due, start.addingTimeInterval(3 * 3600))
        XCTAssertNil(logbook.ongoingNursing(for: baby, in: context))
        XCTAssertEqual(feeds.compactMap { $0.duration(now: now) }.reduce(0, +), 20 * 60)
    }

    func testATimerLeftOnSinceLastNightIsAnotherFeed() throws {
        let feed = try nursed(minutes: 12, timerStarted: 10 * 60)
        XCTAssertEqual(feed.startedAt, now.addingTimeInterval(-12 * 60))
        XCTAssertEqual(feeds.count, 2)
        XCTAssertNil(logbook.ongoingNursing(for: baby, in: context), "and it no longer runs behind this one")
        XCTAssertTrue(feeds.allSatisfy { $0.endedAt != nil })
    }
}
