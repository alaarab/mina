import CoreData
import XCTest
@testable import Mina

/// Undo after a delete in History or Calendar, where the entry can be weeks old.
final class HistoryUndoTests: XCTestCase {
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

    private func listed(_ filter: HistoryFilter, _ query: String = "") throws -> [UUID?] {
        let request = LogEntry.request()
        request.predicate = HistoryFilter.predicate(baby: baby, filter: filter, query: query)
        return try context.fetch(request).map(\.id)
    }

    private func restoredBottles() throws -> (LogEntry, LogEntry) {
        var draft = EntryDraft(kind: .bottle, startedAt: start)
        draft.amountML = 90
        let entry = try logbook.add(draft, to: baby, in: context)
        let deleted = DeletedEntry(entry)
        try logbook.delete(entry, in: context)
        let local = try logbook.restore(deleted, to: baby, in: context)
        let imported = try logbook.restore(deleted, to: baby, in: context)
        XCTAssertNotEqual(local.objectID, imported.objectID)
        return (local, imported)
    }

    func testOnlyTheCopyDeletedInHistoryGoesOnBothPhones() throws {
        let other = Logbook(persistence: PersistenceController(inMemory: true))
        let second = other.persistence.container.viewContext
        let child = try other.createBaby(name: "Test", birthDate: start, in: second)
        child.id = baby.id
        var draft = EntryDraft(kind: .note, startedAt: start)
        draft.photo = EntryPhoto(full: Data([1, 2]), thumb: Data([1]))
        let original = try logbook.add(draft, to: baby, in: context)
        let deleted = DeletedEntry(original)
        try logbook.delete(original, in: context)
        let a = try logbook.restore(deleted, to: baby, in: context)
        let b = try other.restore(deleted, to: child, in: second)
        let importedA = try other.restore(deleted, to: child, in: second)
        let importedB = try logbook.restore(deleted, to: baby, in: context)
        let id = try XCTUnwrap(deleted.id)
        XCTAssertEqual(Logbook.repeatedIDs(try listed(.all).compactMap { $0 }), [id])
        XCTAssertEqual(Logbook.repeatedIDs(try second.fetch(LogEntry.request()).compactMap(\.id)), [id])

        try other.delete(importedA, in: second)
        XCTAssertEqual(try listed(.all).count, 2)
        try logbook.delete(a, in: context)
        XCTAssertEqual(try context.fetch(LogEntry.request()), [importedB])
        XCTAssertEqual(try second.fetch(LogEntry.request()), [b])
        XCTAssertEqual([importedB.photo, b.photo], [draft.photo?.full, draft.photo?.full])
    }

    func testConflictingRestoresStayForReviewAndAnotherLogStaysSeparate() throws {
        let (local, imported) = try restoredBottles()
        let other = try logbook.createBaby(name: "Other", birthDate: start, in: context)
        let copy = try logbook.restore(DeletedEntry(local), to: other, in: context)
        imported.amountML = 120
        try context.save()
        let entries = logbook.entries(for: baby, from: .distantPast, in: context)
        XCTAssertEqual(entries.map(\.amountML).sorted(), [90, 120])
        XCTAssertEqual(Logbook.repeatedIDs(entries.compactMap(\.id)), [try XCTUnwrap(local.id)])
        XCTAssertEqual(logbook.entries(for: other, from: .distantPast, in: context), [copy])
    }

    /// The bar stays up while the search changes, so the entry has to come back
    /// in its old place and under the search that found it, not as a new one.
    func testAnUndoneDeleteComesBackWhereItWas() throws {
        let days = [0, 1, 2].map { start.addingTimeInterval(Double($0) * 86_400) }
        for (index, day) in days.enumerated() {
            var draft = EntryDraft(kind: .medicine, startedAt: day)
            draft.label = "Vitamin D · 400 IU"
            draft.loggedBy = index == 1 ? "Grandma" : "Mom"
            draft.note = index == 1 ? "Spat half of it out" : ""
            try logbook.add(draft, to: baby, in: context)
        }
        let before = try listed(.health)
        let entry = try XCTUnwrap(logbook.entries(for: baby, from: days[1], to: days[2], in: context).first)

        let deleted = DeletedEntry(entry)
        try logbook.delete(entry, in: context)
        XCTAssertEqual(try listed(.all, "grandma"), [])
        try logbook.restore(deleted, to: baby, in: context)

        XCTAssertEqual(try listed(.health), before, "between the same two entries")
        XCTAssertEqual(try listed(.all, "grandma"), [before[1]])
        XCTAssertEqual(try listed(.all, "spat half"), [before[1]])
        XCTAssertEqual(try listed(.feeds), [])
    }

    /// Calendar's totals for the day, and for the day the night ran into.
    func testAnUndoneDeleteCountsTowardItsDaysAgain() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let evening = calendar.startOfDay(for: start).addingTimeInterval(22 * 3600)
        let nextDay = calendar.startOfDay(for: start).addingTimeInterval(86_400)
        let now = nextDay.addingTimeInterval(20 * 86_400)
        var night = EntryDraft(kind: .sleep, startedAt: evening)
        night.endedAt = evening.addingTimeInterval(8 * 3600)
        let entry = try logbook.add(night, to: baby, in: context)
        func asleep() -> [TimeInterval] {
            let entries = logbook.entries(for: baby, from: .distantPast, in: context)
            return [evening, nextDay].map { DaySummary(entries: entries, day: $0, now: now, calendar: calendar).sleepSeconds }
        }
        let split: [TimeInterval] = [7_200, 21_600]
        XCTAssertEqual(asleep(), split)

        let deleted = DeletedEntry(entry)
        try logbook.delete(entry, in: context)
        XCTAssertEqual(asleep(), [0, 0])
        try logbook.restore(deleted, to: baby, in: context)
        XCTAssertEqual(asleep(), split)
    }
}
