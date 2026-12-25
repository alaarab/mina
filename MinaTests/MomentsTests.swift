import CoreData
import XCTest
@testable import Mina

/// Her firsts, which were in History between three thousand diapers.
final class MomentsTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var mina: Baby!
    private let born = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        context = logbook.persistence.container.viewContext
        mina = try logbook.createBaby(name: "Mina", birthDate: born, in: context)
    }

    private func date(_ days: Double) -> Date { born.addingTimeInterval(days * 86_400) }

    @discardableResult
    private func add(_ kind: EntryKind, day: Double, _ text: String, photo: Bool = false, mark: String = "", to baby: Baby? = nil) throws -> LogEntry {
        var draft = EntryDraft(kind: kind, startedAt: date(day))
        if kind == .milestone { draft.label = text } else { draft.note = text; draft.label = mark }
        if photo { draft.photo = EntryPhoto(full: Data([1, 2, 3]), thumb: Data([1])) }
        return try logbook.add(draft, to: baby ?? mina, in: context)
    }

    func testMilestonesAndPhotosNewestFirst() throws {
        let ada = try logbook.createBaby(name: "Ada", birthDate: born, in: context)
        let smile = try add(.milestone, day: 40, "Her first smile")
        let bath = try add(.note, day: 12, "In the big tub", photo: true)
        let steps = try add(.milestone, day: 400, "Four steps to Kim", photo: true)
        try add(.note, day: 41, "spit up after the bottle")
        try add(.diaper, day: 42, "")
        try add(.milestone, day: 50, "Rolled over", to: ada)
        XCTAssertEqual(try context.fetch(Moments.request(for: mina)).map(\.objectID), [steps, smile, bath].map(\.objectID))
    }

    /// The rash on her cheek was photographed for the pediatrician.
    func testAPhotoForTheVisitIsNotOne() throws {
        try add(.note, day: 20, "Is this eczema?", photo: true, mark: VisitMark.open.rawValue)
        try add(.note, day: 21, "Is this a bite?", photo: true, mark: VisitMark.answered.rawValue)
        XCTAssertEqual(try context.fetch(Moments.request(for: mina)).count, 0)
    }

    func testHowOldSheWas() {
        func age(_ days: Double) -> String? { Moments.age(on: date(days), birthDate: born) }
        XCTAssertEqual(age(0), "The day she was born")
        XCTAssertEqual(age(3), "3 days")
        XCTAssertEqual(age(37), "5 weeks, 2 days")
        XCTAssertEqual(age(137), "4 months, 2 weeks")
        XCTAssertEqual(age(430), "1 year, 2 months")
        XCTAssertNil(age(-30), "a picture from before she was born has its date")
        XCTAssertNil(Moments.age(on: born, birthDate: nil))
    }

    /// "By 4 months: …" is what the list says. Over it is when she did.
    func testAMilestoneFromTheListSaysWhatSheDid() throws {
        let list = Development.checklists[0], item = try XCTUnwrap(list.milestones.first?.items.first)
        let ticked = Moments.words(kind: .milestone, label: list.label(item), note: " At the window \n")
        XCTAssertEqual(ticked.title, item.prefix(1).uppercased() + item.dropFirst())
        XCTAssertEqual(ticked.text, "At the window")
        XCTAssertEqual(Moments.words(kind: .milestone, label: "Waved at the dog", note: nil).title, "Waved at the dog")
        XCTAssertEqual(Moments.words(kind: .milestone, label: "", note: nil).title, "Milestone")
        let photo = Moments.words(kind: .note, label: "", note: "")
        XCTAssertNil(photo.title)
        XCTAssertNil(photo.text)
    }

    /// An upright picture as wide as an iPad's page would be taller than its screen.
    func testAnUprightPictureStaysOnTheScreen() {
        XCTAssertEqual(Moments.widest(CGSize(width: 150, height: 200)), 360)
        XCTAssertEqual(Moments.widest(CGSize(width: 200, height: 150)), 640)
        XCTAssertGreaterThan(Moments.widest(.zero), 0)
    }
}
