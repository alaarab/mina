import CoreData
import XCTest
@testable import Mina

/// "Did you both log this?" on Today: when it is asked, and what each answer does.
final class DuplicateQuestionTests: XCTestCase {
    private struct DiskFull: Error {}
    private final class FlakyContext: NSManagedObjectContext, @unchecked Sendable {
        var failing = false
        override func save() throws {
            if failing { throw DiskFull() }
            try super.save()
        }
    }

    private var logbook: Logbook!
    private var context: FlakyContext!
    private var baby: Baby!
    /// Six in the evening, so that the day has room before and after.
    private let evening = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        context = FlakyContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = logbook.persistence.container.persistentStoreCoordinator
        baby = try logbook.createBaby(name: "Test", birthDate: evening, in: context)
    }
    override func tearDown() { Prefs.lastNursingSide = nil }

    private func at(_ minutes: Double) -> Date { evening.addingTimeInterval(minutes * 60) }

    /// `logged` is in minutes too: whoever logged later has the extra one.
    @discardableResult
    private func log(_ kind: EntryKind, _ minutes: Double, by phone: String, logged: Double? = nil, _ configure: (inout EntryDraft) -> Void = { _ in }) throws -> LogEntry {
        var draft = EntryDraft(kind: kind, startedAt: at(minutes))
        configure(&draft)
        let entry = try logbook.add(draft, to: baby, in: context)
        entry.deviceID = phone
        entry.createdAt = at(logged ?? minutes)
        try context.save()
        return entry
    }

    private var mine: String { Prefs.deviceID }
    private var all: [LogEntry] { logbook.entries(for: baby, from: .distantPast, in: context) }

    private func asked(answered: String = "", isViewOnly: Bool = false, on phone: String? = nil, now: Date? = nil) -> [DuplicateQuestion] {
        DuplicateQuestion.open(in: all, answered: answered, isViewOnly: isViewOnly, deviceID: phone ?? mine, now: now ?? at(60))
    }

    // MARK: When it asks

    func testOnlyThePhoneThatLoggedTheSecondOneAsks() throws {
        let theirs = try log(.bottle, 0, by: "Dad"), ours = try log(.bottle, 3, by: mine)
        XCTAssertEqual(asked().map(\.pair.second), [ours])
        XCTAssertEqual(asked().map(\.pair.first), [theirs])
        XCTAssertEqual(asked(on: "Dad").count, 0, "or each could delete theirs, and the feed is gone")
    }

    func testAViewOnlyLogIsNeverAskedAbout() throws {
        try log(.medicine, 0, by: "Dad") { $0.label = "Vitamin D" }
        try log(.medicine, 1, by: mine) { $0.label = "Vitamin D" }
        XCTAssertEqual(asked().count, 1)
        try log(.bath, 0, by: "Dad")
        try log(.bath, 1, by: mine)
        XCTAssertEqual(asked().count, 2)
        XCTAssertEqual(asked(isViewOnly: true).count, 0)
    }

    func testBothHappenedIsRemembered() throws {
        try log(.bath, 0, by: "Dad")
        try log(.bath, 1, by: mine)
        try log(.diaper, 0, by: "Dad")
        try log(.diaper, 1, by: mine)
        let questions = asked()
        XCTAssertEqual(questions.count, 2)
        var answered = DuplicateQuestion.remembering(questions[0].id, in: "")
        XCTAssertEqual(asked(answered: answered).map(\.id), [questions[1].id])
        answered = DuplicateQuestion.remembering(questions[1].id, in: answered)
        XCTAssertEqual(asked(answered: answered).count, 0)
        XCTAssertEqual(all.count, 4, "nothing was deleted")

        for number in 0..<200 { answered = DuplicateQuestion.remembering("pair \(number)", in: answered) }
        XCTAssertEqual(answered.split(separator: "\n").count, 50)
        XCTAssertTrue(answered.hasSuffix("pair 199"))
    }

    /// Today fetches from midnight, so the feed at ten to twelve can't be seen.
    func testTheFirstHourShownIsLeftAlone() throws {
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: at(60))!
        let midnight = Calendar.current.startOfDay(for: evening).timeIntervalSince(evening) / 60
        try log(.bottle, midnight + 20, by: "Dad")
        try log(.bottle, midnight + 22, by: mine)
        XCTAssertEqual(asked().count, 1, "the day before is fetched as well")
        XCTAssertEqual(asked(now: tomorrow).count, 0)
    }

    // MARK: "Same one"

    func testTheFirstTakesWhatOnlyTheSecondSaysAndUndoPutsBothBack() throws {
        let theirs = try log(.bottle, 0, by: "Dad")
        let ours = try log(.bottle, 3, by: mine) {
            $0.amountML = 90
            $0.note = "Spit up"
            $0.photo = EntryPhoto(full: Data([1, 2, 3]), thumb: Data([1]))
        }
        let id = ours.id
        let kept = try logbook.keepFirst(of: try XCTUnwrap(asked().first).pair, in: context)
        XCTAssertEqual(all, [theirs])
        XCTAssertEqual(theirs.startedAt, at(0))
        XCTAssertEqual(theirs.deviceID, "Dad")
        XCTAssertEqual(theirs.amountML, 90)
        XCTAssertEqual(theirs.note, "Spit up")
        XCTAssertEqual(theirs.photo, Data([1, 2, 3]))

        try logbook.separate(kept, for: baby, in: context)
        XCTAssertEqual(all.count, 2)
        XCTAssertEqual(theirs.amountML, 0)
        XCTAssertNil(theirs.note)
        XCTAssertNil(theirs.photo)
        let back = try XCTUnwrap(all.first { $0.id == id })
        XCTAssertEqual(back.amountML, 90)
        XCTAssertEqual(back.photo, Data([1, 2, 3]))
        XCTAssertEqual(back.deviceID, mine)
        XCTAssertEqual(asked().count, 1, "still a question")
    }

    func testWhatTheFirstSaysStays() throws {
        let theirs = try log(.bottle, 0, by: "Dad") { $0.amountML = 90; $0.note = "Slow" }
        try log(.bottle, 3, by: mine) { $0.amountML = 3 * VolumeUnit.millilitersPerOunce }
        _ = try logbook.keepFirst(of: try XCTUnwrap(asked().first).pair, in: context)
        XCTAssertEqual(theirs.amountML, 90)
        XCTAssertEqual(theirs.note, "Slow")
    }

    func testNursingTakesTheSideAndTheLength() throws {
        let theirs = try log(.nursing, 0, by: "Dad") { $0.endedAt = $0.startedAt }
        try log(.nursing, 2, by: mine) {
            $0.side = .both
            $0.endedAt = $0.startedAt.addingTimeInterval(14 * 60)
            $0.label = "left 8m · right 6m"
        }
        let kept = try logbook.keepFirst(of: try XCTUnwrap(asked().first).pair, in: context)
        XCTAssertEqual([theirs.startedAt, theirs.endedAt], [at(0), at(14)])
        XCTAssertEqual(theirs.side, .both)
        XCTAssertEqual(theirs.label, "left 8m · right 6m")
        try logbook.separate(kept, for: baby, in: context)
        XCTAssertEqual(theirs.endedAt, at(0))
        XCTAssertNil(theirs.side)
        XCTAssertNil(theirs.label)
    }

    /// A side from a newer version reads as none, and isn't Mina's to replace.
    func testAValueFromANewerVersionStays() throws {
        let theirs = try log(.diaper, 0, by: "Dad")
        theirs.diaperRaw = "dry"
        try context.save()
        try log(.diaper, 1, by: mine) { $0.diaper = .wet }
        _ = try logbook.keepFirst(of: try XCTUnwrap(asked().first).pair, in: context)
        XCTAssertEqual(theirs.diaperRaw, "dry")
    }

    // MARK: When things moved on

    func testADoseCorrectedWhileTheQuestionIsOpenNeedsAnotherLook() throws {
        let first = try log(.medicine, 0, by: "partner") { $0.label = "Tylenol · 2.5 ml" }
        let second = try log(.medicine, 3, by: mine) { $0.label = "Tylenol · 2.5 ml" }
        for entry in [second, first] {
            let question = try XCTUnwrap(asked().first)
            entry.label = "Tylenol · 5 ml"
            try context.save()
            XCTAssertThrowsError(try logbook.keepFirst(of: question.pair, in: context)) { XCTAssertTrue($0 is DuplicateChanged) }
            XCTAssertEqual(all, [second, first])
            XCTAssertEqual(entry.label, "Tylenol · 5 ml")
            XCTAssertEqual(try XCTUnwrap(asked().first).pair.amountsDiffer, entry == second)
        }
    }

    /// The partner deletes theirs while the question is open: ours is the feed.
    func testTheOnlyOneLeftIsNeverDeleted() throws {
        let theirs = try log(.bottle, 0, by: "Dad"), ours = try log(.bottle, 3, by: mine)
        let pair = try XCTUnwrap(asked().first).pair
        try logbook.delete(theirs, in: context)
        XCTAssertThrowsError(try logbook.keepFirst(of: pair, in: context)) { XCTAssertTrue($0 is DuplicateChanged) }
        XCTAssertEqual(all, [ours])
    }

    func testAPairThatIsNoLongerOneIsLeftAlone() throws {
        let theirs = try log(.diaper, 0, by: "Dad")
        try log(.diaper, 3, by: mine) { $0.diaper = .wet }
        let pair = try XCTUnwrap(asked().first).pair
        theirs.diaper = .dirty
        try context.save()
        XCTAssertThrowsError(try logbook.keepFirst(of: pair, in: context))
        XCTAssertEqual(all.count, 2)
    }

    func testAFailedSaveChangesNeither() throws {
        let theirs = try log(.bottle, 0, by: "Dad")
        try log(.bottle, 3, by: mine) { $0.amountML = 90 }
        let pair = try XCTUnwrap(asked().first).pair
        context.failing = true
        XCTAssertThrowsError(try logbook.keepFirst(of: pair, in: context))
        context.failing = false
        XCTAssertEqual(all.count, 2)
        XCTAssertEqual(theirs.amountML, 0)
        XCTAssertFalse(context.hasChanges)

        let kept = try logbook.keepFirst(of: pair, in: context)
        context.failing = true
        XCTAssertThrowsError(try logbook.separate(kept, for: baby, in: context))
        context.failing = false
        XCTAssertEqual(all, [theirs])
        XCTAssertEqual(theirs.amountML, 90)
        try logbook.separate(kept, for: baby, in: context)
        XCTAssertEqual(all.count, 2, "and Undo can be tapped again")
    }

    func testUndoLeavesACorrectionAlone() throws {
        let theirs = try log(.bottle, 0, by: "Dad")
        try log(.bottle, 3, by: mine) { $0.amountML = 90 }
        let kept = try logbook.keepFirst(of: try XCTUnwrap(asked().first).pair, in: context)
        theirs.amountML = 120
        try context.save()
        try logbook.separate(kept, for: baby, in: context)
        XCTAssertEqual(theirs.amountML, 120)
        XCTAssertEqual(all.count, 2)
    }
}
