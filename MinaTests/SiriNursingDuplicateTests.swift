import CoreData
import XCTest
@testable import Mina

/// "Mina nursed", said to Siri on 1.1.1, is an entry without an end. The other
/// parent logging the same feed is as likely as with any other, and an open
/// entry is only out of the question while its timer really runs.
final class SiriNursingDuplicateTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_780_000_000)
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var baby: Baby!

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        context = logbook.persistence.container.viewContext
        baby = try logbook.createBaby(name: "Mina", birthDate: start.addingTimeInterval(-90 * 86_400), in: context)
    }

    private func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    @discardableResult
    private func log(_ kind: EntryKind, _ minutes: Double, lasting: Double? = nil, label: String? = nil, side: NursingSide? = nil, phone: String) throws -> LogEntry {
        let entry = try logbook.add(EntryDraft(kind: kind, startedAt: at(minutes)), to: baby, in: context, save: false)
        entry.endedAt = lasting.map { at(minutes + $0) }
        (entry.label, entry.side, entry.deviceID, entry.createdAt) = (label, side, phone, at(minutes))
        try context.save()
        return entry
    }

    private func sideLog(_ side: NursingSide, _ minutes: Double) -> String { "\(side.rawValue):\(Int(at(minutes).timeIntervalSince1970))" }

    private func asked(at minutes: Double) -> [DuplicateQuestion] {
        DuplicateQuestion.open(in: logbook.entries(for: baby, from: .distantPast, in: context), answered: "", isViewOnly: false, now: at(minutes))
    }

    func testAFeedToldToSiriAndLoggedByThePartnerIsAskedAbout() throws {
        try log(.nursing, 0, phone: "partner")
        try log(.nursing, 2, lasting: 15, phone: Prefs.deviceID)
        XCTAssertEqual(asked(at: 30).count, 1)
    }

    /// The one that stays was logged first and has no length. The other one's
    /// must not go with it.
    func testSameOneKeepsTheLengthAndUndoPutsBothBack() throws {
        let bySiri = try log(.nursing, 0, phone: "partner")
        try log(.nursing, 2, lasting: 15, label: "left 9m · right 6m", side: .both, phone: Prefs.deviceID)
        let pair = LikelyDuplicate.find(in: logbook.entries(for: baby, from: .distantPast, in: context))
        let kept = try logbook.keepFirst(of: XCTUnwrap(pair.first), in: context)
        XCTAssertEqual(logbook.entries(for: baby, from: .distantPast, in: context), [bySiri])
        XCTAssertEqual(bySiri.endedAt, at(15))
        XCTAssertEqual(bySiri.label, "left 9m · right 6m")
        XCTAssertEqual(bySiri.side, .both)

        try logbook.separate(kept, for: baby, in: context)
        XCTAssertNil(bySiri.endedAt)
        XCTAssertNil(bySiri.label)
        XCTAssertEqual(logbook.entries(for: baby, from: .distantPast, in: context).count, 2)
    }

    func testATimerThatRunsIsLeftAlone() throws {
        try log(.nursing, 0, phone: "partner")
        let timer = try log(.nursing, 2, label: sideLog(.left, 2), side: .left, phone: Prefs.deviceID)
        XCTAssertTrue(timer.isRunning(at: at(10)))
        XCTAssertEqual(asked(at: 10).count, 0, "she is nursing right now")

        try log(.sleep, 300, lasting: 30, phone: "partner")
        let nap = try log(.sleep, 303, phone: Prefs.deviceID)
        XCTAssertTrue(nap.isRunning(at: at(320)))
        XCTAssertFalse(asked(at: 320).contains { $0.pair.second === nap }, "she is asleep right now")
    }

    /// The question and "Same one" look at different parts of the log. Both have
    /// to go by the same rule as every other surface.
    func testAnOpenEntryIsJudgedTheSameEverywhere() throws {
        try log(.sleep, 0, lasting: 40, phone: "partner")
        let leftover = try log(.sleep, 3, phone: Prefs.deviceID)
        XCTAssertEqual(asked(at: 30).count, 0, "still asleep")
        try log(.sleep, 200, lasting: 30, phone: "partner")
        for minutes in [30.0, 240] {
            XCTAssertEqual(leftover.openTimer(now: at(minutes))?.isRunning, leftover.isRunning(at: at(minutes)))
        }
        let question = try XCTUnwrap(asked(at: 240).first)
        XCTAssertTrue(question.pair.second === leftover, "a later nap means this one is over")
        XCTAssertNoThrow(try logbook.keepFirst(of: question.pair, in: context))
    }
}
