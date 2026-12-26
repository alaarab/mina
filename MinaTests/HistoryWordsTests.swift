import CoreData
import XCTest
@testable import Mina

/// What a parent types into History when she knows what she is looking for.
final class HistoryWordsTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var baby: Baby!
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        let persistence = PersistenceController(inMemory: true)
        logbook = Logbook(persistence: persistence)
        context = persistence.container.viewContext
        baby = try logbook.createBaby(name: "Test", birthDate: start, in: context)
    }

    @discardableResult
    private func log(_ kind: EntryKind, _ configure: (inout EntryDraft) -> Void = { _ in }) throws -> LogEntry {
        var draft = EntryDraft(kind: kind, startedAt: start)
        configure(&draft)
        return try logbook.add(draft, to: baby, in: context, save: false)
    }

    private func found(_ query: String, _ filter: HistoryFilter = .all) throws -> [LogEntry] {
        let request = LogEntry.request()
        request.predicate = HistoryFilter.predicate(baby: baby, filter: filter, query: query)
        return try context.fetch(request)
    }

    /// "Tummy time" was on the row, and typing it found nothing.
    func testARowIsFoundByTheWordsOnIt() throws {
        let photo = EntryPhoto(full: Data([1, 2]), thumb: Data([1]))
        let rows = [
            try log(.bottle) { $0.amountML = 90 }, try log(.nursing) { $0.side = .left; $0.endedAt = self.start.addingTimeInterval(600) },
            try log(.pumping) { $0.side = .both }, try log(.stash) { $0.amountML = 90 }, try log(.stash) { $0.amountML = -90 }, try log(.stash),
            try log(.solid), try log(.diaper) { $0.diaper = .both }, try log(.sleep) { $0.endedAt = self.start.addingTimeInterval(600) },
            try log(.tummyTime) { $0.endedAt = self.start.addingTimeInterval(600) }, try log(.bath), try log(.growth), try log(.medicine),
            try log(.temperature) { $0.temperatureC = 37 }, try log(.vaccine), try log(.checkup), try log(.note), try log(.note) { $0.photo = photo }, try log(.milestone),
        ]
        try context.save()
        for row in rows {
            // Amounts and lengths aren't searched.
            let words = row.title(unit: .ounces, now: start).components(separatedBy: " · ").filter { $0.rangeOfCharacter(from: .decimalDigits) == nil }.joined(separator: " · ")
            XCTAssertTrue(try found(words).contains(row), "“\(words)” should find its row")
            if row.kind == .stash { XCTAssertEqual(try found(words), [row], words) }
        }
    }

    func testStashActionsStillFindNotesAndPartialWords() throws {
        let note = try log(.note) { $0.note = "Used from stash" }
        let added = try log(.stash) { $0.amountML = 90 }
        let used = try log(.stash) { $0.amountML = -90; $0.loggedBy = "" }
        let adjustment = try log(.stash)
        try context.save()
        XCTAssertEqual(Set(try found("Used from stash")), [used, note])
        XCTAssertEqual(Set(try found("ad", .feeds)), [added, adjustment])
        XCTAssertEqual(Set(try found("stash", .feeds)), [added, used, adjustment])
    }

    func testASleepGoingOnIsFoundByItsRow() throws {
        let nap = try log(.sleep)
        try context.save()
        XCTAssertTrue(nap.title(unit: .ounces, now: start.addingTimeInterval(600)).hasPrefix("Sleeping"))
        XCTAssertEqual(try found("sleeping"), [nap])
    }

    func testThePlainWordsForThings() throws {
        let bottle = try log(.bottle), nap = try log(.sleep) { $0.endedAt = self.start.addingTimeInterval(600) }, bath = try log(.bath)
        let dose = try log(.medicine) { $0.label = "Tylenol" }, shot = try log(.vaccine) { $0.label = "Hepatitis B, dose 1" }
        try context.save()
        for (word, row) in [("feeding", bottle), ("feedings", bottle), ("nap time", nap), ("bath time", bath), ("medication", dose), ("vaccination", shot), ("immunizations", shot)] {
            XCTAssertEqual(try found(word), [row], word)
        }
    }

    func testPhotosAreFoundWhateverTheyAreOn() throws {
        let photo = EntryPhoto(full: Data([1, 2]), thumb: Data([1]))
        try log(.note) { $0.note = "Slept badly" }
        let smile = try log(.milestone) { $0.label = "First smile"; $0.photo = photo }, picnic = try log(.note) { $0.note = "Picnic"; $0.photo = photo }
        try context.save()
        XCTAssertEqual(Set(try found("photos")), [smile, picnic])
        XCTAssertEqual(try found("photo smile"), [smile])
        XCTAssertEqual(try found("picnic photo"), [picnic])
    }

    // MARK: Nothing found

    /// Opened from the Feeds tile, History shows feeds only. "Nothing matches
    /// Tylenol" there reads as no dose given.
    func testNothingFoundSaysWhereItLooked() throws {
        try log(.medicine) { $0.label = "Tylenol" }
        try context.save()
        XCTAssertTrue(try found("tylenol", .feeds).isEmpty)
        XCTAssertEqual(HistoryFilter.feeds.emptyText(query: " tylenol ", name: nil), "Nothing under Feeds matches “tylenol”. That doesn't mean she had none. Tap All to search everything.")
        XCTAssertEqual(HistoryFilter.all.emptyText(query: "nap", name: nil), "Nothing matches “nap”. It may be logged in other words, or not at all. Try a word from a note, a medicine name, or who logged it.")
        XCTAssertTrue(HistoryFilter.feeds.emptyText(query: " ", name: nil).hasPrefix("No feeds yet."))
    }

    /// With two babies the dose may be in the other one's log, and only Today
    /// said which one this is.
    func testWithTwoBabiesItSaysWhoseLog() throws {
        XCTAssertEqual(HistoryFilter.all.emptyText(query: "nap", name: "Mia"), "Nothing in Mia's log matches “nap”. It may be logged in other words, or not at all. Try a word from a note, a medicine name, or who logged it.")
        XCTAssertEqual(HistoryFilter.health.emptyText(query: "tylenol", name: "Mia"), "Nothing under Health in Mia's log matches “tylenol”. That doesn't mean she had none. Tap All to search everything.")
        let mia = try logbook.createBaby(name: "Mia", birthDate: start, in: context)
        XCTAssertEqual(mia.title("Calendar", of: 2), "Mia's calendar")
        XCTAssertEqual(mia.title("History", of: 1), "History")
    }
}
