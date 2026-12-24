import CoreData
import XCTest
@testable import Mina

/// What the phone's own search is given. It rewrites the whole index with this,
/// so what is missing here is gone from search, and when there is no answer the
/// old entries stay.
@MainActor
final class SpotlightEntriesTests: XCTestCase {
    private func phone(_ names: String...) throws -> (logbook: Logbook, babies: [Baby], context: NSManagedObjectContext) {
        Prefs.selectedBabyID = nil
        let logbook = Logbook(persistence: PersistenceController(inMemory: true)), context = logbook.persistence.container.viewContext
        return (logbook, try names.map { try logbook.createBaby(name: $0, birthDate: .now, in: context) }, context)
    }

    private func note(_ text: String) -> EntryDraft {
        var draft = EntryDraft(kind: .note)
        draft.note = text
        return draft
    }

    /// The partner's phone has both twins and nobody was ever picked. The index
    /// stood still from the day the second came: a deleted picture stayed in Search.
    func testADeletedEntryLeavesSearchWithTwinsAndNobodyPicked() async throws {
        let (logbook, babies, context) = try phone("Mina", "Olivia")
        XCTAssertNil(Prefs.selectedBabyID)
        let shown = try XCTUnwrap(logbook.persistence.preferredBaby(from: babies))
        try logbook.add(note("Kept"), to: shown, in: context)
        let mistake = try logbook.add(note("Mistake"), to: shown, in: context)
        let before = await LogEntryEntity.forSearch(in: logbook)
        XCTAssertEqual(Set(before?.map(\.summary) ?? []), ["Kept", "Mistake"])
        try logbook.delete(mistake, in: context)
        let after = await LogEntryEntity.forSearch(in: logbook)
        XCTAssertEqual(after?.map(\.summary), ["Kept"])
    }

    func testWithTwinsAResultSaysWhoseItIs() async throws {
        let (logbook, babies, context) = try phone("Mina", "Olivia")
        Prefs.selectedBabyID = babies[1].id
        defer { Prefs.selectedBabyID = nil }
        var dose = EntryDraft(kind: .medicine)
        dose.label = "Tylenol"
        try logbook.add(dose, to: babies[0], in: context)
        try logbook.add(dose, to: babies[1], in: context)
        let twins = await LogEntryEntity.forSearch(in: logbook)
        XCTAssertEqual(twins?.count, 1, "the log on screen")
        XCTAssertTrue(try XCTUnwrap(twins?.first).searchDescription.hasPrefix("Olivia: Medicine at "))

        let (alone, only, itsContext) = try phone("Mina")
        try alone.add(dose, to: only[0], in: itsContext)
        let one = await LogEntryEntity.forSearch(in: alone)
        XCTAssertTrue(try XCTUnwrap(one?.first).searchDescription.hasPrefix("Medicine at "))
    }

    /// The index is written when she falls asleep and then not again until
    /// something is logged: at 3 AM it still said "Sleeping · <1m".
    func testARunningTimerHasNoLengthToGoStale() async throws {
        let (logbook, babies, context) = try phone("Mina")
        try logbook.add(EntryDraft(kind: .sleep, startedAt: .now.addingTimeInterval(-3 * 3600)), to: babies[0], in: context)
        let running = await LogEntryEntity.forSearch(in: logbook)
        XCTAssertEqual(running?.map(\.summary), ["Sleeping"])
        try logbook.endSleep(for: babies[0], in: context)
        let over = await LogEntryEntity.forSearch(in: logbook)
        XCTAssertEqual(over?.map(\.summary), ["Sleep · 3h"])
    }

    func testALogThatIsGoneEmptiesSearch() async throws {
        let (logbook, _, _) = try phone()
        let gone = await LogEntryEntity.forSearch(in: logbook)
        XCTAssertEqual(gone?.count, 0)
    }
}
