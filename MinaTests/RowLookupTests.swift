import CoreData
import XCTest
@testable import Mina

/// A row is drawn for every key, scroll and minute, and read out by VoiceOver
/// besides. What it says beyond its own entry comes from the screen it is on:
/// each look-up of its own read every entry of the log. Leo was born on March 3, 2026.
final class RowLookupTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private var baby: Baby!
    private var lookups: TodayLookups!

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        lookups = TodayLookups()
        baby = try logbook.createBaby(name: "Leo", birthDate: at(0, 5), in: context)
    }

    override func tearDown() { (baby, lookups, logbook) = (nil, nil, nil) }

    /// `day` 0 is the birthday.
    private func at(_ day: Int, _ hour: Int = 12) -> Date { Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 3 + day, hour: hour))! }
    private func facts(_ now: Date) -> TodayFacts { lookups.facts(for: baby, now: now, logbook: logbook, in: context) }

    @discardableResult
    private func weigh(_ grams: Double, _ day: Int, _ hour: Int = 12) throws -> LogEntry {
        var draft = EntryDraft(kind: .growth, startedAt: at(day, hour))
        draft.weightGrams = grams
        return try logbook.add(draft, to: baby, in: context)
    }

    func testAWeightGoesByWhatItsScreenKnows() throws {
        try weigh(3500, 0, 6)
        let low = try weigh(3400, 15), now = at(20, 13), before = facts(now)
        func read(_ facts: TodayFacts) -> [String] { [facts.line(under: low)?.text ?? "", Spoken.entry(low, unit: .milliliters, facts: facts)] }
        let said = read(before)
        XCTAssertTrue(said.allSatisfy { $0.contains("3% under birth weight: call her pediatrician") }, "\(said)")
        try weigh(3700, 20)
        XCTAssertEqual(read(before), said, "the row looked for itself")
        let after = read(facts(now))
        XCTAssertTrue(after.allSatisfy { $0.contains("3% under birth weight") && !$0.contains("call") }, "\(after)")
    }

    /// How long an open one went on is up to the entry after it.
    func testSoDoesANapNobodyEnded() throws {
        let nap = try logbook.add(EntryDraft(kind: .sleep, startedAt: at(20, 9)), to: baby, in: context)
        let now = at(20, 13), before = facts(now)
        XCTAssertTrue(Spoken.entry(nap, unit: .ounces, facts: before).hasPrefix("Sleeping, 4 hours"))
        var next = EntryDraft(kind: .sleep, startedAt: at(20, 11))
        next.endedAt = at(20, 12)
        try logbook.add(next, to: baby, in: context)
        XCTAssertTrue(Spoken.entry(nap, unit: .ounces, facts: before).hasPrefix("Sleeping, 4 hours"), "the row looked for itself")
        XCTAssertTrue(Spoken.entry(nap, unit: .ounces, facts: facts(now)).hasPrefix("Sleep,"))
    }

    /// Nothing is kept of a row that needn't be looked up: not in the units it was in, nor as it was before an edit.
    func testARowThatLooksNothingUpIsNeverBehind() throws {
        let unit = Prefs.defaults.string(forKey: Prefs.bodyUnitKey)
        defer { Prefs.defaults.set(unit, forKey: Prefs.bodyUnitKey) }
        Prefs.defaults.set(BodyUnit.metric.rawValue, forKey: Prefs.bodyUnitKey)
        let weight = try weigh(3500, 2), bath = try logbook.add(EntryDraft(kind: .bath, startedAt: at(2)), to: baby, in: context), facts = facts(at(3))
        XCTAssertEqual([facts.title(of: weight, unit: .ounces), facts.title(of: bath, unit: .ounces)], ["3.5 kg", "Bath"])
        Prefs.defaults.set(BodyUnit.imperial.rawValue, forKey: Prefs.bodyUnitKey)
        bath.kind = .tummyTime
        XCTAssertEqual([facts.title(of: weight, unit: .ounces), facts.title(of: bath, unit: .ounces)], ["7 lb 11.5 oz", "Tummy time"])
    }

    /// The fields of a weight are drawn at every key.
    func testTheEditorKnowsWhatSheWasBornWith() throws {
        let now = at(3), none = facts(now)
        XCTAssertNil(none.birthWeight(apartFrom: nil))
        let first = try weigh(3500, 0, 6)
        XCTAssertNil(none.birthWeight(apartFrom: nil), "the fields looked again")
        let known = facts(now)
        XCTAssertEqual(known.birthWeight(apartFrom: nil)?.grams, 3500)
        XCTAssertNil(known.birthWeight(apartFrom: first), "held against itself")
        try weigh(3480, 0, 20)
        XCTAssertEqual(facts(now).birthWeight(apartFrom: first)?.grams, 3480)
        XCTAssertEqual(facts(now).birthWeight(apartFrom: nil)?.grams, 3500)
    }

    /// Trends has every weight already.
    func testFromAListItIsTheSameNewestWeight() throws {
        func fromAList() throws -> LoggedWeight? {
            let request = LogEntry.request()
            request.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@", baby, EntryKind.growth.rawValue)
            return LoggedWeight.newest(of: try context.fetch(request), birthDate: baby.birthDate)
        }
        XCTAssertNil(try fromAList())
        for (grams, day) in [(3500.0, 0), (3300, 3), (3600, 14)] {
            try weigh(grams, day)
            // Her length alone, later the same day.
            var length = EntryDraft(kind: .growth, startedAt: at(day, 20))
            length.lengthCM = 51
            try logbook.add(length, to: baby, in: context)
            XCTAssertEqual(try fromAList()?.grams, grams)
            XCTAssertEqual(try fromAList(), logbook.latestWeight(for: baby, in: context))
        }
    }
}
