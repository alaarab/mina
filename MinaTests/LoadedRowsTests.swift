import CoreData
import XCTest
@testable import Mina

/// What Mina does after every entry, in the widgets and for Siri, has to load as
/// much from a log of four months as from one of a month. Counted, not timed: a
/// time depends on the Mac, and a slow one would fail for no reason.
final class LoadedRowsTests: XCTestCase {
    private let hooks = (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged)
    override func setUp() { (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = (nil, nil, nil) }
    override func tearDown() { (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = hooks }

    func testALongLogLoadsNoMoreThanAShortOne() throws {
        let now = Date.now   // one for both, or an hour that ends between them is an entry more
        let month = try loaded(days: 30, now: now), longer = try loaded(days: 120, now: now)
        XCTAssertEqual(month, longer)
        XCTAssertGreaterThan(month["digest"] ?? 0, 300, "nothing was counted")
    }

    /// How many entries each path takes out of the store.
    private func loaded(days: Int, now: Date) throws -> [String: Int] {
        let persistence = PersistenceController(inMemory: true), logbook = Logbook(persistence: persistence)
        let context = persistence.container.viewContext
        let baby = try logbook.createBaby(name: "Mina", birthDate: now.addingTimeInterval(-Double(days) * 86_400), in: context)
        let kinds: [EntryKind] = [.bottle, .diaper, .sleep, .bottle, .diaper, .nursing, .bottle, .diaper, .sleep, .bottle, .diaper, .note]
        for index in 0..<(days * 24) {
            var draft = EntryDraft(kind: kinds[index % kinds.count], startedAt: now.addingTimeInterval(-Double(index + 1) * 3600))
            draft.endedAt = draft.kind.isTimed ? draft.startedAt.addingTimeInterval(1200) : nil
            try logbook.add(draft, to: baby, in: context, save: false)
        }
        for day in stride(from: 0, to: days, by: 10) {
            var weight = EntryDraft(kind: .growth, startedAt: now.addingTimeInterval(-Double(day) * 86_400 - 1800))
            weight.weightGrams = 5000 - Double(day)
            try logbook.add(weight, to: baby, in: context, save: false)
        }
        try Logbook.commit(context)

        var counts: [String: Int] = [:]
        func count(_ path: String, adds: Bool = false, _ work: (NSManagedObjectContext, Baby) throws -> Void) throws {
            let own = persistence.newBackgroundContext()
            try own.performAndWait {
                own.retainsRegisteredObjects = true   // before anything is loaded: Core Data refuses it after
                let baby = try XCTUnwrap(own.fetch(Baby.request()).first)
                try work(own, baby)
                // Adding an entry, Core Data also takes the id of every one she has, to
                // keep the baby's own list of them. Those come without their data.
                counts[path] = own.registeredObjects.filter { $0 is LogEntry && !(adds && $0.isFault) }.count
            }
        }
        try count("digest") { context, _ in _ = WeeklyDigest.weeks(until: now, in: context, logbook: logbook, now: now) }
        try count("feed alarm") { context, _ in _ = FeedAlerts.outlooks(logbook: logbook, in: context, now: now) }
        try count("watch") { _ = logbook.watchStatus(for: $1, in: $0, now: now) }
        try count("controls") { context, _ in _ = ControlState.load(logbook: logbook, context: context, now: now) }
        try count("widgets and Siri") {
            _ = logbook.entries(for: $1, from: now.addingTimeInterval(-2 * 86_400), in: $0)
            _ = (logbook.lastFeed(for: $1, in: $0), logbook.lastDirtyDiaper(for: $1, in: $0), logbook.latestWeight(for: $1, in: $0))
        }
        try count("Today") {
            let rows = try $0.fetch(TodayLog.request(for: $1, now: now))
            // All of them, and a second redraw, which asks for nothing.
            let lookups = TodayLookups(), facts = lookups.facts(for: $1, now: now, logbook: logbook, in: $0)
            _ = (facts.weight, facts.logsDiapers, facts.sleepBefore, facts.nextFeed, facts.bottleML, facts.stashML, facts.noFeedTitle, facts.isNew, facts.children)
            XCTAssertTrue(lookups.facts(for: $1, now: now, logbook: logbook, in: $0) === facts)
            rows.forEach { _ = Spoken.entry($0, unit: .ounces, facts: facts) }
        }
        try count("a nap", adds: true) {
            try logbook.startSleep(for: $1, at: now, in: $0)
            try logbook.endSleep(for: $1, at: now, in: $0)
        }
        return counts
    }
}
