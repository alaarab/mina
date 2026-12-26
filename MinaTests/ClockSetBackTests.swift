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

    func testTheNextBottleFollowsTheCorrectedClock() throws {
        let keys = [Prefs.lastBottleKey, Prefs.guessedBottleKey, Prefs.unitKey]
        let saved = keys.map { Prefs.defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { Prefs.defaults.set(value, forKey: key) } }
        Prefs.defaults.set(VolumeUnit.ounces.rawValue, forKey: Prefs.unitKey)
        let ounce = VolumeUnit.millilitersPerOunce, ahead = now.addingTimeInterval(4 * 3600)
        var draft = EntryDraft(kind: .bottle, startedAt: ahead)
        draft.amountML = 8 * ounce
        try logbook.add(draft, to: baby, in: context)
        FirstBottle.match(baby, in: context, now: ahead)
        XCTAssertEqual(Prefs.lastBottleML, 8 * ounce)
        XCTAssertEqual(logbook.bottleML(for: baby, now: now, in: context), 1.5 * ounce)
        FirstBottle.match(baby, in: context, now: now)
        XCTAssertEqual(Prefs.lastBottleML, 1.5 * ounce)

        draft.startedAt = now
        draft.amountML = 3 * ounce
        let corrected = try logbook.add(draft, to: baby, in: context)
        FirstBottle.match(baby, in: context, now: now)
        XCTAssertEqual(logbook.lastFeed(for: baby, now: now, in: context), corrected)
        XCTAssertEqual(Prefs.lastBottleML, 3 * ounce)
        let facts = TodayFacts(baby: baby, now: now, logbook: logbook, in: context)
        XCTAssertEqual(BottleStart(unit: .ounces, lastML: facts.bottleML).amount, 3, accuracy: 0.001)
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
