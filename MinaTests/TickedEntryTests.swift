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

    /// Everything 1.1.1 could tick, in its words (4fbace4). A tick is kept only
    /// as text: with one word changed here, a vaccine she had is due again and
    /// a milestone loses its date.
    func testEverythingTickedIn111IsStillOnTheLists() {
        let checkups = [
            "3–5 day checkup", "1-month checkup", "2-month checkup", "4-month checkup", "6-month checkup", "9-month checkup",
            "12-month checkup", "15-month checkup", "18-month checkup", "2-year checkup", "30-month checkup", "3-year checkup"
        ]
        let vaccines = [
            "Birth vaccines", "2-month vaccines", "4-month vaccines", "6-month vaccines", "12-month vaccines", "15-month vaccines", "18-month vaccines"
        ]
        let milestones = [
            "Rooting and sucking reflexes, tight fists, startles at noise.",
            "Sees about 8–12 inches, roughly your face while feeding.",
            "Turns toward your voice, calms when held, brief moments of eye contact.",
            "Lifts her head briefly in tummy time, follows a face slowly, hands mostly fisted.",
            "Holds her head up briefly, moves it side to side in tummy time, focuses on faces.",
            "First real smiles show up around 4–6 weeks.",
            "Social smiles around 6–8 weeks, cooing, follows objects with her eyes, holds her head up in tummy time, hands starting to open.",
            "Crying peaks around 6 weeks, then eases.",
            "Holds her head steady, pushes up on her forearms, bats at toys, brings her hands together, laughs and squeals, knows you.",
            "Rolls tummy to back, grabs and holds toys, babbles, laughs, may push down with her legs when held standing.",
            "By 6 months: takes turns making sounds with you.",
            "By 6 months: reaches for a wanted toy.",
            "By 6 months: supports sitting by leaning on her hands.",
            "By 9 months: looks toward you when called by name.",
            "By 9 months: sits with no support.",
            "By 9 months: moves an object between her hands.",
            "By 1 year: waves goodbye.",
            "By 1 year: pulls herself up to stand.",
            "By 1 year: walks while holding furniture.",
            "Save new words, play and movement in dated milestone notes. Use the CDC 18-month checklist with her clinician.",
            "By 2 years: combines at least two words.",
            "By 2 years: kicks a ball.",
            "By 2 years: eats using a spoon.",
            "By 30 months: follows an instruction with two steps.",
            "By 30 months: uses objects for pretend play.",
            "By 30 months: jumps with both feet leaving the ground.",
        ]
        XCTAssertEqual(Set(CareSchedule.items.filter { $0.kind == .checkup }.map(\.title)).intersection(checkups), Set(checkups))
        XCTAssertEqual(Set(CareSchedule.items.filter { $0.kind == .vaccine }.map(\.title)).intersection(vaccines), Set(vaccines))
        let ticked = Set(Guidance.stages.flatMap(\.milestones))
        for label in milestones { XCTAssertTrue(ticked.contains(label), label) }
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
