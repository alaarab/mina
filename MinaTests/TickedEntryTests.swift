import CoreData
import XCTest
@testable import Mina

/// Typing the vaccine's brand over "2-month vaccines" in the editor took the
/// tick off Visits & vaccines. The editor leaves those words alone.
final class TickedEntryTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: .now, in: context)
    }
    override func tearDown() { baby = nil; logbook = nil }

    private func draft(_ kind: EntryKind, _ label: String) -> EntryDraft {
        var draft = EntryDraft(kind: kind)
        draft.label = label
        return draft
    }

    func testEverythingTheListsTickIsRecognized() throws {
        for item in CareSchedule.items {
            try logbook.tickCareItem(kind: item.kind, label: item.title, for: baby, in: context)
            let entry = try XCTUnwrap(logbook.labelled(item.title, kind: item.kind, for: baby, in: context))
            XCTAssertTrue(EntryDraft(entry: entry).isTick, item.title)
        }
        for label in Guidance.stages.flatMap(\.milestones) + Development.checklists.flatMap({ list in list.milestones.flatMap { $0.items.map(list.label) } }) {
            XCTAssertTrue(draft(.milestone, label).isTick, label)
        }
    }

    /// Tapped again while the phone was busy, or just as the partner's tick
    /// arrived: the row still looked empty, and the second tap deleted the tick
    /// with its date, note and photo from both phones.
    func testASecondTapNeverTakesATickBack() throws {
        for _ in 1...2 {
            try logbook.tickCareItem(kind: .vaccine, label: "2-month vaccines", for: baby, in: context)
            try logbook.tickMilestone("By 6 months: reaches for a wanted toy.", for: baby, in: context)
            for entry in logbook.entries(for: baby, from: .distantPast, in: context) where entry.note == nil { entry.note = "Left leg" }
        }
        XCTAssertEqual(logbook.entries(for: baby, from: .distantPast, in: context).map(\.note), ["Left leg", "Left leg"])
    }

    func testWhatAParentWroteCanStillBeReworded() {
        XCTAssertFalse(draft(.milestone, "First laugh").isTick)
        XCTAssertFalse(draft(.vaccine, "RSV").isTick)
        XCTAssertFalse(draft(.vaccine, "2-month checkup").isTick, "the name of a visit, not of a vaccine")
        XCTAssertFalse(draft(.medicine, "").isTick)
    }
}
