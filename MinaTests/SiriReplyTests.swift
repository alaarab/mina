import CoreData
import XCTest
@testable import Mina

/// What Siri answers, and that it matches what is in the log.
final class SiriReplyTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let now = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Olivia", birthDate: now, in: context)
    }
    override func tearDown() { baby = nil; logbook = nil; Prefs.lastNursingSide = nil }

    // MARK: Which baby

    func testALogThatIsNotOpenYetIsNotABabyThatWasNeverSetUp() {
        let olivia = UUID(), emma = UUID()
        XCTAssertThrowsError(try BabyChoice.pick(nil, from: [], selected: nil, logOpened: false)) { XCTAssertTrue($0 is LogNotOpenError) }
        // Only the other log opened: this must not go into that one.
        XCTAssertThrowsError(try BabyChoice.pick(nil, from: [emma], selected: olivia, logOpened: false)) { XCTAssertTrue($0 is LogNotOpenError) }
        XCTAssertThrowsError(try BabyChoice.pick(olivia, from: [emma], selected: nil, logOpened: false)) { XCTAssertTrue($0 is LogNotOpenError) }
        XCTAssertEqual(try BabyChoice.pick(nil, from: [emma], selected: emma, logOpened: false), emma)
        XCTAssertNil(try BabyChoice.pick(nil, from: [emma], selected: nil, logOpened: false))
    }

    func testAsksWhichTwinUnlessOneIsNamedOrSelected() {
        let olivia = UUID(), emma = UUID(), gone = UUID()
        XCTAssertNil(try BabyChoice.pick(nil, from: [], selected: nil, logOpened: true), "Logbook says to set up")
        XCTAssertNil(try BabyChoice.pick(nil, from: [olivia], selected: gone, logOpened: true))
        XCTAssertEqual(try BabyChoice.pick(emma, from: [olivia, emma], selected: olivia, logOpened: true), emma)
        XCTAssertEqual(try BabyChoice.pick(nil, from: [olivia, emma], selected: olivia, logOpened: true), olivia)
        for selected in [nil, gone] {
            XCTAssertThrowsError(try BabyChoice.pick(nil, from: [olivia, emma], selected: selected, logOpened: true)) {
                guard case LogbookError.ambiguous = $0 else { return XCTFail("\($0)") }
            }
        }
    }

    // MARK: Replies

    func testAStoppedTimerSaysTheSideThatWasSaved() throws {
        try logbook.startNursing(side: .left, for: baby, at: now.addingTimeInterval(-14 * 60), in: context)
        let (entry, stopped) = try LogNursingIntent.record(side: .right, minutes: nil, for: baby, in: context, logbook: logbook, now: now)
        XCTAssertTrue(stopped)
        XCTAssertEqual(logbook.lastFeed(for: baby, in: context)?.side, .left)
        XCTAssertEqual(LogNursingIntent.stopped(entry), "Stopped Olivia's nursing timer at 14 minutes, on the left.")
    }

    func testUndoDoesNotReadOutWhatWasTyped() throws {
        var note = EntryDraft(kind: .note, startedAt: now)
        note.note = "Called the doctor about the rash"
        XCTAssertEqual(UndoLastEntryIntent.removed(EntrySnapshot(entry: try logbook.add(note, to: baby, in: context))), "Removed the note for Olivia.")
        var medicine = EntryDraft(kind: .medicine, startedAt: now)
        medicine.label = "Vitamin D"
        XCTAssertEqual(UndoLastEntryIntent.removed(EntrySnapshot(entry: try logbook.add(medicine, to: baby, in: context))), "Removed the medicine for Olivia.")
        var diaper = EntryDraft(kind: .diaper, startedAt: now)
        diaper.diaper = .wet
        XCTAssertEqual(UndoLastEntryIntent.removed(EntrySnapshot(entry: try logbook.add(diaper, to: baby, in: context))), "Removed Wet diaper for Olivia.")
    }

    func testCountsTodaysDiapersBeforeTheFirstFeed() throws {
        XCTAssertEqual(FeedStatusIntent.today(DaySummary(entries: [], day: now, now: now), unit: .ounces), "")
        var diaper = EntryDraft(kind: .diaper, startedAt: now)
        diaper.diaper = .wet
        let entry = try logbook.add(diaper, to: baby, in: context)
        XCTAssertEqual(FeedStatusIntent.today(DaySummary(entries: [entry], day: now, now: now), unit: .ounces), " Today: 0 feeds, 1 wet and 0 dirty diaper.")
    }
}
