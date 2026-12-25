import CoreData
import XCTest
@testable import Mina

/// The day after a fever: with Tylenol filled in, a quick Save for the vitamin D was a
/// dose of Tylenol in both parents' log.
final class GivenLatelyTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let now = Calendar.current.date(bySettingHour: 8, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: now.addingTimeInterval(-200 * 86_400), in: context)
    }
    override func tearDown() { (baby, logbook) = (nil, nil) }

    @discardableResult
    private func log(_ label: String, hoursAgo: Double) throws -> LogEntry {
        var draft = EntryDraft(kind: .medicine, startedAt: now.addingTimeInterval(-hoursAgo * 3600))
        draft.label = label
        return try logbook.add(draft, to: baby, in: context)
    }

    private var opening: MedicineName.Opening { MedicineName.opening(for: baby, in: context, now: now) }
    private var chips: [String] { opening.given.map { "\($0.name) · \($0.ago(now: now))" } }

    // MARK: What is filled in

    func testAfterAFeverMedicineNoNameIsFilledIn() throws {
        try log("Vitamin D · 400 IU", hoursAgo: 24)
        XCTAssertEqual(opening.name, "Vitamin D")
        XCTAssertEqual(chips, [], "with only one it is filled in, and there is nothing to choose")
        try log("Tylenol · 2.5 ml", hoursAgo: 5)
        XCTAssertEqual(opening.name, "")
        XCTAssertEqual(chips, ["Tylenol · 5h ago", "Vitamin D · yesterday"])
    }

    func testOneMedicineUnderTwoNamesIsStillOne() throws {
        try log("acetaminophen 2.5 ml", hoursAgo: 9)
        try log("Tylenol · 2.5 ml", hoursAgo: 4)
        XCTAssertEqual(opening.name, "Tylenol")
        XCTAssertEqual(chips, [])
    }

    func testOneVitaminInTwoParentsWordsIsStillOne() throws {
        try log("Vitamin D · 400 IU", hoursAgo: 48)
        try log("Vitamin D drops", hoursAgo: 24)
        XCTAssertEqual(opening.name, "Vitamin D drops")
        XCTAssertEqual(chips, [])
        try log("Vitamin K", hoursAgo: 20)
        XCTAssertEqual(chips.count, 2, "another vitamin")
        try log("Vitamin D and Tylenol", hoursAgo: 19)
        XCTAssertEqual(chips.count, 3, "and anything with something else in it")
    }

    /// Four weeks on she only has the vitamin again.
    func testAMedicineOfLongAgoIsLeftOut() throws {
        try log("Tylenol", hoursAgo: 29 * 24)
        try log("Vitamin D", hoursAgo: 24)
        XCTAssertEqual(opening.name, "Vitamin D")
        XCTAssertEqual(chips, [])
    }

    /// None in weeks, and the last one was for a fever: that is no reason to fill it in.
    func testAfterABreakItIsWhatThereWasBefore() throws {
        try log("Vitamin D", hoursAgo: 41 * 24)
        try log("Tylenol", hoursAgo: 40 * 24)
        XCTAssertEqual(opening.name, "")
        XCTAssertEqual(chips, ["Tylenol · 40 days ago", "Vitamin D · 41 days ago"])
    }

    /// "2.5 ml Tylenol" has no name Mina can read off, and still is another medicine.
    func testADoseWithoutANameCountsAsAnother() throws {
        try log("Vitamin D", hoursAgo: 24)
        try log("2.5 ml Tylenol", hoursAgo: 3)
        XCTAssertEqual(opening.name, "")
        XCTAssertEqual(chips, ["Vitamin D · yesterday"])
    }

    // MARK: What a chip says

    func testAChipKeepsTheWordsThatWereTypedAndLeavesOutTheDose() throws {
        try log("Vitamin D one drop", hoursAgo: 48)
        try log("Tylenol half a syringe", hoursAgo: 30)
        try log("infant’s ibuprofen 1.25 ml", hoursAgo: 2)
        try log("Children's Motrin · 2 ml", hoursAgo: 60)
        XCTAssertEqual(chips, ["infant’s ibuprofen · 2h ago", "Tylenol · yesterday", "Vitamin D · 2 days ago"], "the newest words of each")
        XCTAssertEqual(opening.given.map(\.name).filter { $0.contains(where: \.isNumber) }, [])
    }

    /// The Tylenol of two hours ago is on the chip of the cherry one as well.
    func testAChipIsNeverOlderThanTheLineUnderTheName() throws {
        try log("Infants' Tylenol (cherry) 2.5 ml", hoursAgo: 26)
        try log("acetaminophen 2.5 ml", hoursAgo: 2)
        XCTAssertEqual(chips, ["acetaminophen · 2h ago", "Infants' Tylenol (cherry) · 2h ago"])
        for medicine in opening.given {
            XCTAssertEqual(MedicineName.entries(of: medicine.name, for: baby, in: context).first?.startedAt, medicine.at)
        }
    }

    func testHowLongAgo() {
        func ago(_ hours: Double) -> String { MedicineName.Given(id: "", name: "", at: now.addingTimeInterval(-hours * 3600)).ago(now: now) }
        let lastNight: [Double: String] = [0: "just now", 0.5: "30m ago", 7.5: "7h 30m ago", 11.5: "11h 30m ago"]
        let before: [Double: String] = [14: "yesterday", 24: "yesterday", 31: "yesterday", 33: "2 days ago", 216: "9 days ago"]
        for (hours, words) in lastNight.merging(before, uniquingKeysWith: { $1 }) { XCTAssertEqual(ago(hours), words) }
        let evening = now.addingTimeInterval(14 * 3600)
        XCTAssertEqual(MedicineName.Given(id: "", name: "", at: now).ago(now: evening), "14h ago", "today's, not yesterday's")
    }

    func testSixAreEnough() throws {
        for (hours, name) in ["Tylenol", "Vitamin D", "Motrin", "Gas drops", "Gripe water", "Iron", "Zinc", "Probiotic"].enumerated() { try log(name, hoursAgo: Double(hours + 1)) }
        XCTAssertEqual(opening.given.map(\.name), ["Tylenol", "Vitamin D", "Motrin", "Gas drops", "Gripe water", "Iron"])
    }

    // MARK: While the sheet is open

    /// Dad's dose arrives as Mom reaches for a chip. The words change, the places don't.
    func testNoChipMovesUnderAFinger() throws {
        try log("Vitamin D", hoursAgo: 5)
        try log("Tylenol", hoursAgo: 3)
        let before = opening.given
        try log("Vitamin D", hoursAgo: 0.1)
        try log("Motrin", hoursAgo: 0.05)
        let after = MedicineName.updated(before, for: baby, in: context, now: now)
        XCTAssertEqual(after.map { "\($0.name) · \($0.ago(now: now))" }, ["Tylenol · 3h ago", "Vitamin D · 6m ago"])
    }

    /// Whatever fills in the name, the line about the last dose goes by it.
    func testTheWarningsWorkForAChip() throws {
        try log("Vitamin D", hoursAgo: 24)
        try log("acetaminophen 2.5 ml", hoursAgo: 0.5)
        let name = try XCTUnwrap(opening.given.first?.name)
        XCTAssertEqual(MedicineName.notice(name, at: now, for: baby, in: context, now: now)?.mayBeTwice, true)
        XCTAssertNil(MedicineName.notice(opening.name, at: now, for: baby, in: context, now: now), "nothing about a medicine nobody named")
    }
}
