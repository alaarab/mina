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

    override func setUpWithError() throws {
        let previous = Prefs.defaults.string(forKey: Prefs.bodyUnitKey)
        addTeardownBlock { Prefs.defaults.set(previous, forKey: Prefs.bodyUnitKey) }
        Prefs.defaults.set(BodyUnit.metric.rawValue, forKey: Prefs.bodyUnitKey)
    }

    func testALongLogLoadsNoMoreThanAShortOne() throws {
        let now = Date.now   // one for both, or an hour that ends between them is an entry more
        let month = try loaded(days: 30, now: now), longer = try loaded(days: 120, now: now)
        XCTAssertEqual(month, longer)
        XCTAssertGreaterThan(month["digest"] ?? 0, 300, "nothing was counted")
    }

    @MainActor func testAnUnmatchedMedicineOnlyLoadsNearbyRowsOnTheMainContext() async throws {
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        let persistence = PersistenceController(inMemory: true), logbook = Logbook(persistence: persistence)
        let source = persistence.container.viewContext
        let baby = try logbook.createBaby(name: "Mina", birthDate: now, in: source)
        for index in 0..<10_000 {
            var draft = EntryDraft(kind: .medicine, startedAt: now.addingTimeInterval(-Double(index) * 7200))
            draft.label = index == 0 ? "Tylenol" : "Vitamin D"
            try logbook.add(draft, to: baby, in: source, save: false)
        }
        try Logbook.commit(source)
        let main = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        main.persistentStoreCoordinator = persistence.container.persistentStoreCoordinator
        main.retainsRegisteredObjects = true
        let child = try XCTUnwrap(main.fetch(Baby.request()).first)
        let lookup = MedicineName.Lookup()
        lookup.update("Unfamiliar", at: now, for: child, in: main, now: now)
        let search = try XCTUnwrap(lookup.history)
        XCTAssertNil(lookup.notice)
        XCTAssertEqual(main.registeredObjects.filter { $0 is LogEntry }.count, 1)
        lookup.update("acetaminophen", at: now, for: child, in: main, now: now)
        XCTAssertTrue(search.isCancelled)
        XCTAssertEqual(lookup.notice?.mayBeTwice, true)
        let finished = expectation(description: "The superseded search stopped")
        Task { await search.value; finished.fulfill() }
        await fulfillment(of: [finished], timeout: 5)
        XCTAssertEqual(lookup.notice?.mayBeTwice, true)
        XCTAssertEqual(main.registeredObjects.filter { $0 is LogEntry }.count, 1)
    }

    func testWidgetCountsDiapersOncePerCalendarDay() throws {
        let logbook = Logbook(persistence: PersistenceController(inMemory: true)), context = logbook.persistence.container.viewContext
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_780_000_000))
        let first = try XCTUnwrap(calendar.date(byAdding: .day, value: -6, to: today))
        let baby = try logbook.createBaby(name: "Mina", birthDate: first, in: context)
        try logbook.add(EntryDraft(kind: .diaper, startedAt: first), to: baby, in: context)
        for hour in [9, 22] {
            let now = try XCTUnwrap(calendar.date(bySettingHour: hour, minute: 0, second: 0, of: today))
            let dates = WidgetTimeline.dates(from: now) + [WidgetTimeline.late(from: now)]
            var requests = 0
            let logged = WidgetTimeline.logsDiapers(at: dates) { date in
                requests += 1
                return logbook.logsDiapers(for: baby, now: date, in: context)
            }
            XCTAssertEqual(requests, hour == 9 ? 1 : 2)
            XCTAssertEqual(logged, dates.map { calendar.isDate($0, inSameDayAs: today) })
        }
    }

    func testAskLoadsBoundedTemperaturesAndKeepsTheLastRoundedFever() throws {
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        func loaded(_ days: Int) throws -> Int {
            let persistence = PersistenceController(inMemory: true), logbook = Logbook(persistence: persistence)
            let context = persistence.container.viewContext
            let baby = try logbook.createBaby(name: "Mina", birthDate: now.addingTimeInterval(-800 * 86_400), in: context)
            for day in 0..<days {
                var draft = EntryDraft(kind: .temperature, startedAt: now.addingTimeInterval(-Double(day) * 86_400))
                draft.temperatureC = day == 25 ? 37.95 : day == 29 ? 39 : 37.949
                try logbook.add(draft, to: baby, in: context, save: false)
            }
            try Logbook.commit(context)
            let own = persistence.newBackgroundContext()
            return try own.performAndWait {
                own.retainsRegisteredObjects = true
                let child = try XCTUnwrap(own.fetch(Baby.request()).first)
                let entries = try AskContext.entries(for: child, in: own, now: now)
                let data = AskContext.build(babyName: "Mina", birthDate: child.birthDate, entries: entries, unit: .milliliters, now: now)
                let last = try XCTUnwrap(data.split(separator: "\n").first { $0.hasPrefix("Last temperature that is a fever") })
                XCTAssertTrue(last.contains("(25d ago)"), "\(last)")
                XCTAssertEqual(Set(entries).count, entries.count)
                return own.registeredObjects.filter { $0 is LogEntry }.count
            }
        }
        let month = try loaded(30)
        XCTAssertGreaterThan(month, 0)
        XCTAssertLessThanOrEqual(month, 21)
        XCTAssertEqual(try loaded(730), month)
    }

    func testAskRetrievesTheLastFeverOnTheDisplayedScale() throws {
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        let logbook = Logbook(persistence: PersistenceController(inMemory: true)), context = logbook.persistence.container.viewContext
        let baby = try logbook.createBaby(name: "Mina", birthDate: now.addingTimeInterval(-60 * 86_400), in: context)
        for day in 20...25 {
            var draft = EntryDraft(kind: .temperature, startedAt: now.addingTimeInterval(-Double(day) * 86_400))
            draft.temperatureC = day == 25 ? 39 : day == 24 ? 37.95 : 36.8
            try logbook.add(draft, to: baby, in: context)
        }
        for unit in BodyUnit.allCases {
            Prefs.defaults.set(unit.rawValue, forKey: Prefs.bodyUnitKey)
            XCTAssertEqual(Measure.temperature(celsius: 37.95), unit.isImperial ? "100.3 °F" : "38 °C")
            XCTAssertTrue(EntryInput.isFever(celsius: EntryInput.minimumFeverC))
            XCTAssertFalse(EntryInput.isFever(celsius: EntryInput.minimumFeverC.nextDown))
            let entries = try AskContext.entries(for: baby, in: context, now: now)
            XCTAssertEqual(entries.count, 5)
            for log in [entries, try context.fetch(LogEntry.request())] {
                let data = AskContext.build(babyName: "Mina", birthDate: baby.birthDate, entries: log, unit: .milliliters, now: now)
                let last = try XCTUnwrap(data.split(separator: "\n").first { $0.hasPrefix("Last temperature that is a fever") })
                XCTAssertTrue(last.contains(unit.isImperial ? "102.2 °F" : "38 °C"), "\(last)")
                XCTAssertTrue(last.contains(unit.isImperial ? "(25d ago)" : "(24d ago)"), "\(last)")
            }
        }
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
