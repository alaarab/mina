import CoreData
import XCTest
@testable import Mina

/// Widgets, controls, the watch, Siri and partner alerts all have to agree on
/// whether she is asleep or nursing right now: only the newest timer runs, and
/// one left on for more than a day was forgotten.
final class SleepTotalWordingTests: XCTestCase {
    private func spoken(sleep: TimeInterval) -> DaySummaryEntity {
        var summary = DaySummary()
        summary.feeds = 5; summary.wet = 4; summary.dirty = 2; summary.diapers = 6
        summary.sleepSeconds = sleep
        return DaySummaryEntity(day: Date(timeIntervalSince1970: 1_780_000_000), summary: summary, unit: .ounces, babyName: "Mina")
    }

    func testADayWithoutLoggedSleepSaysSo() {
        XCTAssertEqual(spoken(sleep: 0).spoken, "Mina had 5 feeds, 4 wet and 2 dirty diapers. No sleep was logged.")
        XCTAssertEqual(spoken(sleep: 0).sleepText, "none logged")
        XCTAssertEqual(spoken(sleep: 4 * 3600).spoken, "Mina had 5 feeds, 4 wet and 2 dirty diapers, 4 hours of sleep.")
        XCTAssertEqual(Format.sleepTotal(0), "no sleep logged")
        XCTAssertEqual(Format.sleepTotal(20), "<1m sleep", "she has only just dropped off")
        XCTAssertEqual(Format.sleepProgress(0) + "/15h", "0h/15h")
    }
}

final class SurfaceTimerTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    /// Never the hour of the run: after midnight, five hours ago is "yesterday" in an alert.
    private let now = Calendar.current.date(bySettingHour: 15, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: now, in: context)
    }

    override func tearDown() {
        baby = nil
        logbook = nil
        Prefs.lastNursingSide = nil
    }

    private func ago(_ hours: Double) -> Date { now.addingTimeInterval(-hours * 3600) }

    @discardableResult
    private func sleep(from start: Date, to end: Date? = nil, by name: String = "Kim") throws -> LogEntry {
        var draft = EntryDraft(kind: .sleep, startedAt: start)
        draft.endedAt = end
        draft.loggedBy = name
        return try logbook.add(draft, to: baby, in: context)
    }

    private func sleeps() -> [LogEntry] {
        logbook.entries(for: baby, from: .distantPast, in: context).filter { $0.kind == .sleep }
    }

    // MARK: Forgotten

    func testASleepNobodyEndedDaysAgoIsShownNowhere() throws {
        let forgotten = try sleep(from: ago(60))
        XCTAssertFalse(ControlState.load(logbook: logbook, context: context, now: now).isSleeping)
        XCTAssertFalse(forgotten.isRunning(at: now))
        XCTAssertTrue(ControlState.load(logbook: logbook, context: context, now: ago(40)).isSleeping, "it was running then")

        setSleepFromWidget(true, logbook: logbook)
        XCTAssertEqual(sleeps().count, 2, "the button says Sleep, so it starts one")
        XCTAssertEqual(try XCTUnwrap(forgotten.duration()), 0, accuracy: 1, "and the old one stops counting")
        XCTAssertTrue(ControlState.load(logbook: logbook, context: context).isSleeping)
    }

    func testSiriDoesNotMakeUpALengthForAForgottenSleep() throws {
        try sleep(from: ago(60))
        let forgotten = try EndSleepIntent.wake(baby, in: context, logbook: logbook, now: now)
        XCTAssertTrue(forgotten.contains("I can't say how long"), forgotten)
        XCTAssertEqual(try EndSleepIntent.wake(baby, in: context, logbook: logbook, now: now), "Mina wasn't marked as asleep, so nothing was saved. You can add the sleep in Mina.")
        try sleep(from: ago(1.5))
        XCTAssertEqual(try EndSleepIntent.wake(baby, in: context, logbook: logbook, now: now), "Mina is up. She slept 1 hour 30 minutes.")
    }

    func testMinaNursedInTheMorningClosesLastNightsTimer() throws {
        let lastNight = try logbook.startNursing(side: .left, for: baby, at: ago(10), in: context)
        let (spoken, stoppedTimer) = try LogNursingIntent.record(side: .right, minutes: nil, for: baby, in: context, logbook: logbook, now: now)
        XCTAssertFalse(stoppedTimer)
        XCTAssertEqual(spoken.startedAt, now)
        XCTAssertEqual(try XCTUnwrap(lastNight.duration()), 0, accuracy: 1, "not ten hours of nursing")
        XCTAssertFalse(ControlState.load(logbook: logbook, context: context, now: now).isNursing)
        XCTAssertEqual(Prefs.suggestedNursingSide, .left)
    }

    // MARK: Left over

    /// Dad's phone was offline when he put her down; Mom logged the same nap
    /// and ended it.
    func testALeftoverOpenNapIsNotReportedAsAsleep() throws {
        let dad = try sleep(from: ago(5), by: "Dad")
        try sleep(from: ago(4.9), to: ago(3.5))
        XCTAssertFalse(ControlState.load(logbook: logbook, context: context, now: now).isSleeping)

        let alert = PartnerAlerts.message(for: dad, unit: .ounces, now: now)
        XCTAssertEqual(alert.title, "Mina's sleep was logged", "she isn't asleep")
        XCTAssertEqual(alert.body, "Dad put her down at \(Format.time(ago(5)))")
        XCTAssertFalse(PartnerAlerts.summary(for: [dad, dad], unit: .ounces, now: now).body.contains("sleeping"))
    }

    func testARunningNapIsReportedAsAsleep() throws {
        XCTAssertEqual(PartnerAlerts.message(for: try sleep(from: ago(0.1)), unit: .ounces, now: now).title, "Mina is asleep")
    }

    /// What "Mina nursed on the left" left behind on a partner's 1.1.1.
    func testNursingWithNoEndFromAnOlderPhoneIsAFeedNotATimer() throws {
        var draft = EntryDraft(kind: .nursing, startedAt: ago(1))
        draft.side = .left
        draft.loggedBy = "Kim"
        let entry = try logbook.add(draft, to: baby, in: context)
        entry.endedAt = nil
        try context.save()
        let alert = PartnerAlerts.message(for: entry, unit: .ounces, now: now)
        XCTAssertEqual(alert.title, "Kim fed Mina")
        XCTAssertEqual(alert.body, "Nursed on the left at \(Format.time(ago(1)))")
        XCTAssertEqual(entry.surfaceTitle(unit: .ounces, now: now), "Nursed · left", "the widget's last feed")
        XCTAssertFalse(ControlState.load(logbook: logbook, context: context, now: now).isNursing)
    }

    // MARK: Sides

    func testTheControlSaysSinceWhenSheHasBeenOnThisSide() throws {
        let entry = try logbook.startNursing(side: .left, for: baby, at: ago(0.5), in: context)
        try logbook.switchNursingSide(entry, at: ago(0.2), in: context)
        let state = ControlState.load(logbook: logbook, context: context, now: now)
        XCTAssertEqual(state.nursingSince, ago(0.5))
        XCTAssertEqual(state.nursingValue, "Right · \(Format.time(ago(0.2)))")
        XCTAssertEqual(entry.surfaceTitle(unit: .ounces, now: now), "Nursing · both · 30m")
        XCTAssertEqual(entry.surfaceTitle(unit: .ounces, now: now, timed: false), "Nursing · both", "the watch would go on showing 30m")
    }

    /// A widget's timeline has twelve dates, and looks a feed's title up for only one or two.
    func testATimelineHasTheTitleOfEachOfItsDates() throws {
        let dates = WidgetTimeline.dates(from: now, also: now.addingTimeInterval(1000))
        let nursing = try logbook.startNursing(side: .left, for: baby, at: ago(22.21), in: context)
        try logbook.switchNursingSide(nursing, at: ago(22), in: context)
        func check(_ entry: LogEntry, _ expected: Set<String>, line: UInt = #line) {
            let titles = entry.surfaceTitles(unit: .ounces, at: dates)
            XCTAssertEqual(titles, dates.map { entry.surfaceTitle(unit: .ounces, now: $0, timed: false) }, line: line)
            XCTAssertEqual(Set(titles), expected, line: line)
        }
        check(nursing, ["Nursing · both", "Nursed · both · 12m"])
        var draft = EntryDraft(kind: .nursing, startedAt: ago(0.5))
        draft.side = .left
        draft.label = "left:\(ago(0.5).timeIntervalSince1970)"
        let partners = try logbook.add(draft, to: baby, in: context)
        partners.endedAt = nil
        try context.save()
        check(partners, ["Nursing · left"])
        check(nursing, ["Nursed · both · 12m"])
        try logbook.endNursing(partners, at: now, in: context)
        check(partners, ["Nursed · left · 30m"])
        var bottle = EntryDraft(kind: .bottle, startedAt: ago(0.1))
        bottle.amountML = 120
        check(try logbook.add(bottle, to: baby, in: context), [VolumeUnit.ounces.format(ml: 120)].reduce(into: []) { $0.insert("Bottle · \($1)") })
    }
}

@MainActor
final class WatchTimerTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let now = Date.now

    override func setUp() async throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: now, in: context)
    }

    override func tearDown() async throws {
        baby = nil
        logbook = nil
    }

    private func sleep(from hours: Double, to end: Double? = nil) throws {
        var draft = EntryDraft(kind: .sleep, startedAt: now.addingTimeInterval(-hours * 3600))
        draft.endedAt = end.map { now.addingTimeInterval(-$0 * 3600) }
        try logbook.add(draft, to: baby, in: context)
    }

    private func tap(_ action: String) async throws -> String {
        try await WatchBridge.shared.perform(action, babyID: try XCTUnwrap(baby.id), at: now, logbook: logbook)
    }

    func testANapStartsAfterAForgottenOne() async throws {
        try sleep(from: 60)
        let reply = try await tap("asleep")
        XCTAssertEqual(reply, "Started sleep")
        context.refreshAllObjects()
        let open = logbook.entries(for: baby, from: .distantPast, in: context).filter(\.isOngoingSleep)
        XCTAssertEqual(open.count, 1, "and the forgotten one is closed")
    }

    func testTheOldWatchAppsButtonStartsANapAfterAForgottenOne() async throws {
        try sleep(from: 60)
        let reply = try await tap("sleep")
        XCTAssertEqual(reply, "Started sleep", "the watch showed her awake")
    }

    func testANapStartsAfterOneLeftOpenBehindIt() async throws {
        try sleep(from: 5)
        try sleep(from: 4.9, to: 3.5)
        let reply = try await tap("asleep")
        XCTAssertEqual(reply, "Started sleep")
    }
}
