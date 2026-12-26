import CoreData
import XCTest
@testable import Mina

/// Today keeps what it looked up from one redraw to the next. A number that is a
/// tap, a sync or a day behind would be worse than a slow one.
final class TodayFactsTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private var baby: Baby!
    private var lookups: TodayLookups!
    private var bottle: Any?
    private let calendar = Calendar.current
    private var now: Date { calendar.date(bySettingHour: 23, minute: 58, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))! }

    override func setUpWithError() throws {
        bottle = Prefs.defaults.object(forKey: Prefs.lastBottleKey)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        lookups = TodayLookups()
        baby = try logbook.createBaby(name: "Mina", birthDate: now.addingTimeInterval(-200 * 86_400), in: context)
    }

    override func tearDown() {
        Prefs.defaults.set(bottle, forKey: Prefs.lastBottleKey)
        (baby, lookups, logbook) = (nil, nil, nil)
    }

    /// Everything Today shows from the facts, in words.
    private func words(_ facts: TodayFacts) -> [String] {
        ["\(facts.weight?.grams ?? 0) g at \(facts.weight?.at ?? .distantPast), born with \(facts.weight?.birth?.grams ?? 0)", "diapers \(facts.logsDiapers)", "sleep \(facts.sleepBefore ?? [])",
         "next \(facts.nextFeed?.expectedAt ?? .distantPast)", "bottle \(facts.bottleML)", "stash \(facts.stashML)", facts.noFeedTitle, "new \(facts.isNew)",
         "view only \(facts.isViewOnly)", "layout \(facts.layout.buttons) \(facts.layout.lately.map(\.rawValue).sorted())", "children \(facts.children.map(\.displayName))"]
    }

    private func shown(_ now: Date) -> [String] { words(lookups.facts(for: baby, now: now, logbook: logbook, in: context)) }
    private func fresh(_ now: Date) -> [String] { words(TodayFacts(baby: baby, now: now, logbook: logbook, in: context)) }

    private func draft(_ kind: EntryKind, hours: Double, _ configure: (inout EntryDraft) -> Void = { _ in }) -> EntryDraft {
        var draft = EntryDraft(kind: kind, startedAt: now.addingTimeInterval(-hours * 3600))
        configure(&draft)
        return draft
    }

    func testARedrawAsksForNothingUntilSomethingChanges() throws {
        let first = lookups.facts(for: baby, now: now, logbook: logbook, in: context)
        _ = words(first)
        XCTAssertTrue(lookups.facts(for: baby, now: now, logbook: logbook, in: context) === first)
        try logbook.add(draft(.diaper, hours: 1), to: baby, in: context)
        let second = lookups.facts(for: baby, now: now, logbook: logbook, in: context)
        XCTAssertFalse(second === first, "a tap")
        _ = words(second)
        XCTAssertTrue(lookups.facts(for: baby, now: now, logbook: logbook, in: context) === second)
        XCTAssertFalse(lookups.facts(for: baby, now: now.addingTimeInterval(60), logbook: logbook, in: context) === second, "the next minute")
        let twin = try logbook.createBaby(name: "Ada", birthDate: now, in: context)
        XCTAssertTrue(lookups.facts(for: twin, now: now, logbook: logbook, in: context).baby === twin)
    }

    func testAfterEveryChangeItIsWhatTheLogSays() throws {
        var before = shown(now)
        func changes(_ what: String, line: UInt = #line, _ change: () throws -> Void) rethrows {
            try change()
            let after = shown(now)
            XCTAssertEqual(after, fresh(now), what, line: line)
            XCTAssertNotEqual(after, before, "\(what) should have changed something", line: line)
            before = after
        }
        var fed: LogEntry!, weighed: LogEntry!
        try changes("a bottle") { fed = try logbook.add(draft(.bottle, hours: 60) { $0.amountML = 90 }, to: baby, in: context) }
        try changes("its amount put right") { var edited = EntryDraft(entry: fed); edited.amountML = 150; try logbook.update(fed, to: edited, in: context) }
        try changes("a rhythm") { for hours in stride(from: 57.0, through: 3, by: -3) { try logbook.add(draft(.bottle, hours: hours) { $0.amountML = 120 }, to: baby, in: context) } }
        try changes("a weight") { weighed = try logbook.add(draft(.growth, hours: 400) { $0.weightGrams = 7000 }, to: baby, in: context) }
        try changes("what she was born with") { try logbook.add(draft(.growth, hours: 200 * 24) { $0.weightGrams = 3500 }, to: baby, in: context) }
        try changes("the weight taken back") { try logbook.delete(weighed, in: context) }
        try changes("a night two days ago") { try logbook.add(draft(.sleep, hours: 50) { $0.endedAt = $0.startedAt.addingTimeInterval(8 * 3600) }, to: baby, in: context) }
        try changes("pumped milk") { try logbook.add(draft(.pumping, hours: 100) { $0.amountML = 60 }, to: baby, in: context) }
        try changes("the first diaper in a week") { try logbook.add(draft(.diaper, hours: 0.1), to: baby, in: context) }
        try changes("another child") { _ = try logbook.createBaby(name: "Ada", birthDate: now, in: context) }
        try changes("her name") { baby.name = "Olivia"; try Logbook.commit(context) }
    }

    /// A partner's weigh-in of last month isn't among Today's two days.
    func testWhatASyncBringsIsShown() throws {
        XCTAssertEqual(shown(now), fresh(now))
        let merged = expectation(forNotification: .NSManagedObjectContextObjectsDidChange, object: context)
        let other = logbook.persistence.newBackgroundContext()
        try other.performAndWait {
            let hers = try XCTUnwrap(other.fetch(Baby.request()).first)
            try logbook.add(draft(.growth, hours: 700) { $0.weightGrams = 6500 }, to: hers, in: other)
        }
        wait(for: [merged], timeout: 10)
        XCTAssertEqual(shown(now).first?.hasPrefix("6500.0 g"), true)
        XCTAssertEqual(shown(now), fresh(now))
    }

    /// The widget's own process saves the amount before its bottle gets here.
    func testTheAmountOfAWidgetsBottleIsShown() throws {
        Prefs.defaults.set(90.0, forKey: Prefs.lastBottleKey)
        XCTAssertEqual(lookups.facts(for: baby, now: now, logbook: logbook, in: context).bottleML, 90)
        Prefs.defaults.set(180.0, forKey: Prefs.lastBottleKey)
        XCTAssertEqual(lookups.facts(for: baby, now: now, logbook: logbook, in: context).bottleML, 180)
    }

    /// Six days and two hours old at two minutes to midnight, and a week at midnight.
    func testMidnightCountsAnew() throws {
        let midnight = calendar.startOfDay(for: now.addingTimeInterval(600))
        try logbook.add(draft(.diaper, hours: 6 * 24), to: baby, in: context)
        try logbook.add(draft(.sleep, hours: 10) { $0.endedAt = $0.startedAt.addingTimeInterval(3600) }, to: baby, in: context)
        let late = lookups.facts(for: baby, now: now, logbook: logbook, in: context)
        XCTAssertTrue(late.logsDiapers)
        XCTAssertEqual(late.sleepBefore?.last, 0)
        let next = lookups.facts(for: baby, now: midnight, logbook: logbook, in: context)
        XCTAssertFalse(next.logsDiapers)
        XCTAssertEqual(next.sleepBefore?.last, 3600, "today's nap is yesterday's now")
    }

    func testToddlerGoalsOnlyFetchAnOlderFeedForACustomGap() throws {
        baby.birthDate = now.addingTimeInterval(-730 * 86_400)
        try logbook.add(draft(.bottle, hours: 720) { $0.amountML = 90 }, to: baby, in: context)
        try logbook.add(draft(.solid, hours: 1), to: baby, in: context)
        let store = logbook.persistence.newBackgroundContext()
        try store.performAndWait {
            store.retainsRegisteredObjects = true
            let child = try XCTUnwrap(store.fetch(Baby.request()).first)
            let facts = TodayFacts(baby: child, now: now, logbook: logbook, in: store)
            let summary = DaySummary(entries: try store.fetch(TodayLog.request(for: child, now: now)), day: now, now: now)
            func feedsLoaded() -> Int { store.registeredObjects.compactMap { $0 as? LogEntry }.filter { $0.kind == .bottle }.count }
            let usual = facts.goals(for: summary, lastFeed: nil, custom: [:])
            XCTAssertFalse(usual.contains { $0.kind == .feedGap })
            XCTAssertEqual(feedsLoaded(), 0)
            let custom = facts.goals(for: summary, lastFeed: nil, custom: [.feedGap: 5])
            XCTAssertEqual(custom.first { $0.kind == .feedGap }?.value, 5)
            XCTAssertEqual(feedsLoaded(), 1)
        }
    }

    /// At sixteen days Leo is still 200 g under what he was born with: his milk goal
    /// goes by that weight, and he is woken after four hours, not five.
    func testTheGoalsKnowWhatSheWasBornWith() throws {
        let leo = try logbook.createBaby(name: "Leo", birthDate: now.addingTimeInterval(-16 * 86_400), in: context)
        func goals() throws -> [Goal.Kind: Double] {
            let entries = logbook.entries(for: leo, from: now.addingTimeInterval(-86_400), in: context)
            let goals = lookups.facts(for: leo, now: now, logbook: logbook, in: context).goals(for: DaySummary(entries: entries, day: now, now: now), lastFeed: now.addingTimeInterval(-4.2 * 3600), custom: [:])
            return Dictionary(uniqueKeysWithValues: goals.map { ($0.kind, $0.target) })
        }
        try logbook.add(draft(.bottle, hours: 4.2) { $0.amountML = 60 }, to: leo, in: context)
        try logbook.add(draft(.growth, hours: 2) { $0.weightGrams = 3300 }, to: leo, in: context)
        let without = try goals()
        XCTAssertEqual(without[.feedGap], 5)
        try logbook.add(draft(.growth, hours: 16 * 24) { $0.weightGrams = 3500 }, to: leo, in: context)
        let with = try goals()
        XCTAssertEqual(with[.feedGap], 4)
        XCTAssertGreaterThan(try XCTUnwrap(with[.volume]), try XCTUnwrap(without[.volume]))
    }

    /// While she nurses, her row said its length by reading every feed since.
    func testTheTitleOfARunningTimerKeepsUp() throws {
        let entry = try logbook.startNursing(side: .left, for: baby, at: now.addingTimeInterval(-600), in: context)
        func title(_ date: Date, _ unit: VolumeUnit = .ounces) -> String { lookups.facts(for: baby, now: date, logbook: logbook, in: context).title(of: entry, unit: unit) }
        for date in [now, now, now.addingTimeInterval(300)] { XCTAssertEqual(title(date), entry.title(unit: .ounces, now: date)) }
        XCTAssertNotEqual(title(now), title(now.addingTimeInterval(300)))
        try logbook.endNursing(entry, at: now, in: context)
        XCTAssertEqual(title(now), entry.title(unit: .ounces, now: now))
    }
}
