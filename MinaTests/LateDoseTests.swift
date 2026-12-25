import CoreData
import XCTest
@testable import Mina

/// Two doses of one medicine that only met when the phones did: neither sheet
/// could say "Already logged", so the question on Today is all her parents get.
final class LateDoseTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let evening = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mia", birthDate: evening.addingTimeInterval(-120 * 86_400), in: context)
    }
    override func tearDown() { (logbook, baby) = (nil, nil) }

    @discardableResult
    private func log(_ label: String, kind: EntryKind = .medicine, _ minutes: Double = 0, by phone: String = Prefs.deviceID, note: String = "") throws -> LogEntry {
        var draft = EntryDraft(kind: kind, startedAt: evening.addingTimeInterval(minutes * 60))
        (draft.label, draft.note) = (label, note)
        let entry = try logbook.add(draft, to: baby, in: context)
        (entry.deviceID, entry.createdAt) = (phone, entry.startedAt)
        if phone != Prefs.deviceID { entry.loggedBy = "Dad" }
        try context.save()
        return entry
    }

    private func questions() -> [DuplicateQuestion] {
        DuplicateQuestion.open(in: logbook.entries(for: baby, from: .distantPast, in: context), answered: "", isViewOnly: false, now: evening.addingTimeInterval(3 * 3600))
    }
    private func clear() throws { for entry in logbook.entries(for: baby, from: .distantPast, in: context) { try logbook.delete(entry, in: context) } }

    // MARK: Asked about

    /// Dad gave 2.5 ml at six, Mom 5 ml at twenty past. Nothing on either phone.
    func testTwoDosesWithinTheHourAreAskedAboutWhateverTheAmounts() throws {
        for (minutes, one, other) in [(3, "Tylenol · 2.5 ml", "acetaminophen · 5 ml"), (6, "Tylenol", "Tylenol"), (20, "Tylenol · 2.5 ml", "acetaminophen · 5 ml"), (59, "Motrin · 1.25 ml", "Advil · 1.25 ml"),
                                      (2, "Tylenol · 80 mg", "Tylenol · 2.5 ml"), (30, "Amoxicillin", "amoxicillin · 4 ml"), (30, "Multivitamin with iron", "multivitamin with iron")] as [(Double, String, String)] {
            try log(one, by: "Dad")
            try log(other, minutes)
            let question = try XCTUnwrap(questions().first, "\(one), \(other), \(minutes)")
            XCTAssertEqual(questions().count, 1)
            XCTAssertNotNil(question.help(), "and whom to call")
            try clear()
        }
    }

    /// Dad wrote "38.9", Mom "she was so hot", and the two doses were no question at all.
    func testWhatEachWroteBesideTheDoseDoesNotHideIt() throws {
        try log("Tylenol", by: "Dad", note: "38.9")
        let mine = try log("Tylenol", 3, note: "she was so hot")
        let kept = try logbook.keepFirst(of: try XCTUnwrap(questions().first).pair, in: context)
        XCTAssertNil(mine.managedObjectContext)
        let left = try XCTUnwrap(logbook.entries(for: baby, from: .distantPast, in: context).first)
        XCTAssertEqual(left.note, "38.9\nshe was so hot", "“adds anything only yours says to the other”")
        try logbook.separate(kept, for: baby, in: context)
        XCTAssertEqual(left.note, "38.9")
        XCTAssertEqual(logbook.entries(for: baby, from: .distantPast, in: context).compactMap(\.note).sorted(), ["38.9", "she was so hot"])
    }

    /// Dad, Grandma and Mom each gave her one. A third near it used to end the question.
    func testThreeDosesWithinTheHourAreAskedAboutToo() throws {
        try log("Tylenol", by: "Dad")
        try log("Tylenol", 20, by: "Grandma")
        let mine = try log("acetaminophen", 45)
        XCTAssertEqual(questions().map { $0.pair.second }, [mine], "and Grandma's phone asks about hers")
        XCTAssertEqual(LikelyDuplicate.find(in: logbook.entries(for: baby, from: .distantPast, in: context)).map(\.apart), [1200.0, 1500.0], "seconds")
        XCTAssertNoThrow(try logbook.keepFirst(of: XCTUnwrap(questions().first).pair, in: context))
        XCTAssertEqual(logbook.entries(for: baby, from: .distantPast, in: context).count, 2)
    }

    func testWhatIsNotAskedAbout() throws {
        for (minutes, one, other) in [(60, "Tylenol", "Tylenol"), (90, "Tylenol · 2.5 ml", "Tylenol · 5 ml"), (10, "Tylenol", "Motrin"),
                                      // Given every day, and logged twice all the time.
                                      (6, "Vitamin D", "Vitamin D"), (2, "Vitamin D · 400 IU", "Vitamin D · 1 drop")] as [(Double, String, String)] {
            try log(one, by: "Dad")
            try log(other, minutes)
            XCTAssertEqual(questions().count, 0, "\(one), \(other), \(minutes)")
            try clear()
        }
        try log("Tylenol · 2.5 ml")
        try log("Tylenol · 2.5 ml", 20)
        XCTAssertEqual(questions().count, 0, "one phone means it was meant")
        try clear()
        try log("", kind: .bath, by: "Dad")
        try log("", kind: .bath, 6)
        XCTAssertEqual(questions().count, 0, "the hour is for medicine")
    }

    // MARK: What it says

    private func question(_ one: String, _ other: String, _ minutes: Double) throws -> DuplicateQuestion {
        try clear()
        try log(one, by: "Dad")
        try log(other, minutes)
        return try XCTUnwrap(questions().first)
    }

    /// A wrong "Same one" deletes a dose she had, or keeps the wrong amount.
    func testKeepingBothComesFirstWhereItMayBeTwoDoses() throws {
        for (one, other, minutes) in [("Tylenol · 2.5 ml", "Tylenol · 5 ml", 2), ("Tylenol", "Tylenol", 20)] as [(String, String, Double)] {
            let question = try question(one, other, minutes)
            XCTAssertTrue(question.mayBeTwoDoses)
            XCTAssertEqual(question.title, "One dose or two?")
        }
        for (one, other, minutes) in [("Tylenol · 2.5 ml", "acetaminophen", 3), ("Vitamin D", "Vitamin D", 3)] as [(String, String, Double)] {
            let question = try question(one, other, minutes)
            XCTAssertFalse(question.mayBeTwoDoses, "most likely one, logged twice")
            XCTAssertEqual(question.title, "Did you both log this?")
        }
    }

    func testTheQuestionSaysWhatDiffersAndWhatEachAnswerDoes() throws {
        let start = "If she had two doses, or you aren't sure, choose “Both happened”: it changes nothing, and Mina won't ask about these two again.\n\n“Same one” is for one dose you both logged. It deletes yours, and adds anything only yours says to the other."
        XCTAssertEqual(try question("Tylenol", "Tylenol · 2.5 ml", 20).explanation, "These are 20 minutes apart. " + start)
        XCTAssertEqual(try question("Tylenol · 2.5 ml", "acetaminophen · 5 ml", 2).explanation, "The amounts differ. " + start + " The amount stays 2.5 ml. If that's not what she had, cancel and correct that entry first.")
        XCTAssertEqual(try question("Tylenol · 2.5 ml", "acetaminophen · 5 ml", 45).explanation, "These are 45 minutes apart, and the amounts differ. " + start + " The amount stays 2.5 ml. If that's not what she had, cancel and correct that entry first.")
    }

    /// Dad logged it on his phone, and again on his iPad.
    func testOneParentsTwoDevices() throws {
        Prefs.defaults.set("Dad", forKey: Prefs.nameKey)
        defer { Prefs.defaults.removeObject(forKey: Prefs.nameKey) }
        let question = try question("Tylenol", "Tylenol", 20)
        XCTAssertTrue(question.isOneParents)
        XCTAssertEqual(question.title, "One dose or two?")
        XCTAssertTrue(question.explanation.contains("“Same one” is for one dose you logged twice. It deletes the one from this phone, and"), question.explanation)
    }

    // MARK: The answers

    func testSameOneKeepsTheOtherEntryAndItsAmount() throws {
        let question = try question("Tylenol · 2.5 ml", "acetaminophen · 5 ml", 45)
        let theirs = question.pair.first
        let kept = try logbook.keepFirst(of: question.pair, in: context)
        XCTAssertEqual(logbook.entries(for: baby, from: .distantPast, in: context), [theirs])
        XCTAssertEqual(theirs.label, "Tylenol · 2.5 ml")
        XCTAssertEqual(theirs.startedAt, evening)
        try logbook.separate(kept, for: baby, in: context)
        XCTAssertEqual(logbook.entries(for: baby, from: .distantPast, in: context).compactMap(\.label).sorted(), ["Tylenol · 2.5 ml", "acetaminophen · 5 ml"])
    }

    func testCorrectingTheAmountFirstLeavesTheQuestionOpen() throws {
        let question = try question("Tylenol · 2.5 ml", "acetaminophen · 5 ml", 2)
        question.pair.first.label = "Tylenol · 5 ml"
        try context.save()
        XCTAssertEqual(questions().map(\.id), [question.id])
        XCTAssertFalse(try XCTUnwrap(questions().first).mayBeTwoDoses)
    }
}
