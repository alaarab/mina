import CoreData
import XCTest
@testable import Mina

/// Every launch took the 300 newest entries out of the phone's search and put the
/// same ones back, and so did every diaper. While iOS was busy the first half took
/// half a minute, or never ended, and until then nothing of hers was found.
@MainActor
final class SearchNoteTests: XCTestCase {
    private let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var note: SearchNote { SearchNote(file: file) }   // each launch makes its own
    private let logbook = Logbook(persistence: PersistenceController(inMemory: true))
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    /// The index, by the id of each entry.
    private var index: [UUID: String] = [:]

    override func setUp() async throws { Prefs.selectedBabyID = nil }
    override func tearDown() async throws {
        Prefs.selectedBabyID = nil
        note.forget()
    }

    private func found() async throws -> [LogEntryEntity] {
        let entities = await LogEntryEntity.forSearch(in: logbook)
        return try XCTUnwrap(entities)
    }

    private func words(_ entity: LogEntryEntity) -> String { "\(entity.summary)|\(entity.searchDescription)|\(entity.thumbnail.map { [UInt8]($0) } ?? [])" }

    /// `EntryIndex.rebuild`, up to the point where Mina is ended.
    private func rebuild(now: Date = .now, endedAfter steps: Int = 3) async throws -> SearchNote.Work? {
        let entities = try await found()
        guard let work = note.work(for: entities, now: now) else { return nil }
        note.forget()
        if steps > 0 {
            if work.isAll { index = [:] }
            work.out.forEach { index[$0] = nil }
        }
        if steps > 1 { for entity in work.new { index[entity.id] = (index[entity.id] ?? "") + words(entity) } }
        if steps > 2 { note.keep(entities, filledAt: work.filledAt) }
        return work
    }

    private func checkTheIndex(_ message: String = "", line: UInt = #line) async throws {
        let right = Dictionary(uniqueKeysWithValues: try await found().map { ($0.id, words($0)) })
        XCTAssertEqual(index, right, message, line: line)
    }

    func testALaunchWithNothingNewLeavesSearchAlone() async throws {
        let baby = try logbook.createBaby(name: "Olivia", birthDate: .now, in: context)
        try logbook.add(EntryDraft(kind: .sleep, startedAt: .now.addingTimeInterval(-3600)), to: baby, in: context)
        let first = try await rebuild()
        XCTAssertEqual(first?.isAll, true, "nothing was ever put in")
        let second = try await rebuild()
        XCTAssertNil(second)
        try await checkTheIndex()
    }

    /// One of 300 is new then, and the one before the oldest of them is over the edge.
    func testAnotherDiaperIsAllThatGoesIn() async throws {
        let baby = try logbook.createBaby(name: "Olivia", birthDate: .now, in: context)
        for hour in 1...300 { try logbook.add(EntryDraft(kind: .diaper, startedAt: .now.addingTimeInterval(Double(-hour) * 3600)), to: baby, in: context, save: false) }
        try context.save()
        _ = try await rebuild()
        let entries = try await found(), oldest = try XCTUnwrap(entries.last?.id)
        let diaper = try logbook.add(EntryDraft(kind: .diaper), to: baby, in: context)
        let work = try await rebuild()
        XCTAssertEqual(work?.isAll, false)
        XCTAssertEqual(work?.out, [oldest])
        XCTAssertEqual(work?.new.map(\.id), try [XCTUnwrap(diaper.id)])
        XCTAssertEqual(index.count, 300)
        try await checkTheIndex()
    }

    func testWhateverIsChangedGoesIntoSearch() async throws {
        let baby = try logbook.createBaby(name: "Olivia", birthDate: .now, in: context)
        try logbook.add(EntryDraft(kind: .bath, startedAt: .now.addingTimeInterval(-9000)), to: baby, in: context)
        var draft = EntryDraft(kind: .note, startedAt: .now.addingTimeInterval(-600))
        draft.note = "First smile"
        draft.photo = EntryPhoto(full: Data([1, 2, 3]), thumb: Data([1, 2]))
        let entry = try logbook.add(draft, to: baby, in: context)
        _ = try await rebuild()
        /// How many go out and in.
        func check(_ what: String, _ out: Int, _ new: Int, _ change: () throws -> Void) async throws {
            try change()
            let work = try await rebuild()
            XCTAssertEqual([work?.out.count, work?.new.count], [out, new], what)
            XCTAssertEqual(work?.isAll, false, what)
            try await checkTheIndex(what)
        }
        try await check("her note", 1, 1) { entry.note = "First laugh"; try context.save() }
        try await check("when it was", 1, 1) { entry.startedAt = .now.addingTimeInterval(-7200); try context.save() }
        try await check("another picture", 1, 1) { entry.photoThumb = Data([1, 3]); try context.save() }
        try await check("no picture", 1, 1) { entry.photoThumb = nil; try context.save() }
        try await check("one more", 0, 1) { try logbook.add(EntryDraft(kind: .diaper), to: baby, in: context) }
        try await check("a twin, so whose it is", 3, 3) { try logbook.createBaby(name: "Emma", birthDate: .now, in: context); Prefs.selectedBabyID = baby.id }
        try await check("one less", 1, 0) { try logbook.delete(entry, in: context) }
        try await check("the log is gone", 2, 0) { try context.fetch(Baby.request()).forEach(context.delete); try context.save() }
    }

    /// Taken out and not put back, or not even that. iOS doesn't say which.
    func testEndedHalfwayAllOfItIsDoneAgain() async throws {
        let baby = try logbook.createBaby(name: "Olivia", birthDate: .now, in: context)
        for hour in 1...3 { try logbook.add(EntryDraft(kind: .diaper, startedAt: .now.addingTimeInterval(Double(-hour) * 3600)), to: baby, in: context) }
        for steps in 0...2 {
            _ = try await rebuild()
            let entry = try XCTUnwrap(logbook.entries(for: baby, from: .distantPast, in: context).last)
            entry.diaperRaw = entry.diaperRaw == "dirty" ? "wet" : "dirty"
            try context.save()
            let ended = try await rebuild(endedAfter: steps)
            XCTAssertEqual(ended?.new.count, 1)
            let next = try await rebuild()
            XCTAssertEqual(next?.isAll, true, "ended after \(steps)")
            try await checkTheIndex("ended after \(steps)")
        }
    }

    /// iOS can lose its index without a word, and a new version may put more in it.
    /// What was logged since doesn't put that off.
    func testAllOfItGoesInAgainAfterADayOrAnUpdate() async throws {
        let baby = try logbook.createBaby(name: "Olivia", birthDate: .now, in: context), start = Date.now
        try logbook.add(EntryDraft(kind: .diaper, startedAt: start.addingTimeInterval(-60)), to: baby, in: context)
        _ = try await rebuild(now: start)
        for hour in [8.0, 16, 23] {
            try logbook.add(EntryDraft(kind: .bath, startedAt: start.addingTimeInterval(-hour * 3600)), to: baby, in: context)
            let work = try await rebuild(now: start.addingTimeInterval(hour * 3600))
            XCTAssertEqual(work?.isAll, false)
        }
        let entries = try await found()
        XCTAssertNil(note.work(for: entries, now: start.addingTimeInterval(23.5 * 3600)))
        XCTAssertEqual(note.work(for: entries, now: start.addingTimeInterval(24.5 * 3600))?.isAll, true)
        XCTAssertEqual(note.work(for: entries, now: start.addingTimeInterval(-3600))?.isAll, true, "the clock was set back")
        XCTAssertEqual(SearchNote(file: file, version: "next").work(for: entries)?.isAll, true)
        try Data("24 2 1234567".utf8).write(to: file)
        XCTAssertEqual(note.work(for: entries)?.isAll, true, "written by an earlier build")
    }
}
