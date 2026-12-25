import CoreData
import XCTest
@testable import Mina

/// What the watch, the widgets and Control Center say once they are behind the
/// log: a watch a day away from its phone, a widget iOS hasn't redrawn since
/// yesterday, and a parent who may only look.
final class OldNumbersTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    /// 2:15 in the afternoon, a Wednesday.
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 6, day: 10, hour: 14, minute: 15))!

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Olivia", birthDate: now, in: context)
    }
    override func tearDown() {
        ViewOnlyLog.remember(nil)
        (logbook, baby) = (nil, nil)
    }

    // MARK: The watch

    /// A day out with the watch, the phone at home with the other parent: "Fed 22
    /// hr ago", with eight feeds since, and nothing to say that it can't know.
    func testTheWatchSaysWhenItLastHeard() {
        let phone = WatchPhone(status: logbook.watchStatus(for: baby, in: context, now: now))
        func said(_ hours: Double) -> String? { phone.asOf(at: now.addingTimeInterval(hours * 3600)) }
        XCTAssertNil(said(0))
        XCTAssertNil(said(-1), "the phone's clock is ahead")
        XCTAssertNil(said(0.1), "nothing to say while it is current")
        XCTAssertEqual(said(5), "As of \(Format.time(now))")
        XCTAssertEqual(said(22), "As of yesterday, \(Format.time(now))")
        XCTAssertEqual(said(50), "As of Wednesday, \(Format.time(now))")
        XCTAssertEqual(said(24 * 9), "As of \(now.formatted(.dateTime.month(.abbreviated).day())), \(Format.time(now))")
    }

    func testAPhoneThatDoesNotSayWhenIsNotGuessedAt() {
        for status in [[:], ["babyID": UUID().uuidString, "bottleTitle": "4 oz"], logbook.watchStatus(for: nil, in: context, now: now)] as [[String: Any]] {
            XCTAssertNil(WatchPhone(status: status).asOf(at: now.addingTimeInterval(86_400)))
        }
    }

    /// Every save and every setting sends the status. The same one twice isn't sent.
    func testTheTimeDoesNotMakeEveryStatusANewOne() {
        func status(_ seconds: TimeInterval) -> NSDictionary { logbook.watchStatus(for: baby, in: context, now: now.addingTimeInterval(seconds)) as NSDictionary }
        XCTAssertEqual(status(1), status(50))
        XCTAssertNotEqual(status(1), status(70))
    }

    /// The watch asks when it is opened, and that is no tap.
    @MainActor
    func testAskingIsNotATap() async throws {
        let reply = await WatchBridge.shared.receive(["action": "status"], logbook: logbook)
        XCTAssertEqual(reply["ok"] as? Bool, true)
        XCTAssertTrue(logbook.entries(for: baby, from: .distantPast, in: context).isEmpty)
    }

    // MARK: A widget that wasn't redrawn

    /// Drawn at 6 PM, seen at 7 the next morning: yesterday's "8 feeds" stood there as today's.
    func testAWidgetThatIsBehindSaysSinceWhen() {
        let dates = WidgetTimeline.dates(from: now) + [WidgetTimeline.late(from: now)]
        XCTAssertEqual(dates, dates.sorted())
        XCTAssertGreaterThan(WidgetTimeline.late(from: now), now.addingTimeInterval(WidgetTimeline.length), "iOS gets some time to redraw it")
        for date in dates.dropLast() { XCTAssertNil(WidgetTimeline.notSince(now, at: date)) }
        // Not "yesterday": this stands there until it's redrawn, however long that takes.
        XCTAssertEqual(WidgetTimeline.notSince(now, at: dates.last!), "Not updated since Wed \(Format.time(now))")
    }

    // MARK: Names

    /// One line, cut off at the end, and the end is what a parent looks for.
    func testALongNameLeavesRoomForWhatItIsAbout() {
        XCTAssertEqual(ControlState.named("Asleep since 2:15 PM", "Maximiliana-Theodora Alexandra"), "Maximilian… · Asleep since 2:15 PM")
        XCTAssertEqual(ControlState.named("Awake", "Anne Marie Jo"), "Anne Marie… · Awake", "no space before the dots")
        for name in ["Olivia", "Maximilianus"] { XCTAssertEqual(ControlState.named("Awake", name), "\(name) · Awake") }
        XCTAssertEqual(ControlState.named("Awake", nil), "Awake")
    }

    // MARK: A parent who may only look

    func testControlsDoNotOfferWhatCannotBeSaved() throws {
        ViewOnlyLog.remember(baby)
        var state = ControlState.load(logbook: logbook, context: context, now: now)
        XCTAssertEqual(state.bottleValue, "View only")
        XCTAssertEqual(state.nursingValue, "View only")
        XCTAssertEqual(state.sleepValue, "Awake", "that is something to look at")
        try logbook.startNursing(side: .left, for: baby, in: context)
        state = ControlState.load(logbook: logbook, context: context)
        XCTAssertTrue(state.nursingValue.hasPrefix("Left · "), state.nursingValue)

        ViewOnlyLog.remember(nil)
        XCTAssertNotEqual(ControlState.load(logbook: logbook, context: context, now: now).bottleValue, "View only", "her partner let everyone make changes")
    }

    func testOneLogToLookAtSaysNothingAboutTheOther() throws {
        let other = try logbook.createBaby(name: "Emma", birthDate: now, in: context)
        ViewOnlyLog.remember(other)
        XCTAssertFalse(ViewOnlyLog.isShown(baby))
        XCTAssertTrue(ViewOnlyLog.isShown(other))
    }
}
