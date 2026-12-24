import CoreData
import XCTest
@testable import Mina

/// Which visits a phone goes on reminding of, and for whom.
final class VisitRemindersTests: XCTestCase {
    private var persistence: PersistenceController!
    private var context: NSManagedObjectContext!
    private var selected: UUID?

    override func setUp() {
        selected = Prefs.selectedBabyID
        persistence = PersistenceController(inMemory: true)
        context = persistence.container.viewContext
    }

    override func tearDown() { Prefs.selectedBabyID = selected }

    private func baby(_ name: String) throws -> Baby {
        try Logbook(persistence: persistence).createBaby(name: name, birthDate: .now, in: context)
    }

    /// Only the twin on screen when Mina opened had reminders.
    func testEachTwinIsReminded() throws {
        let ada = try baby("Ada"), mina = try baby("Mina")
        for shown in [ada, mina] {
            Prefs.selectedBabyID = shown.id
            XCTAssertEqual(Set(VisitReminders.reminded([ada, mina], persistence: persistence)), [ada, mina])
        }
        XCTAssertTrue(Set(VisitReminders.identifiers(for: ada)).isDisjoint(with: VisitReminders.identifiers(for: mina)))
        XCTAssertEqual(VisitReminders.reminded([], persistence: persistence), [])
    }

    /// After a merge the reminders of the log that was given up came as well.
    func testOnlyTheVisitsOfALogThatIsGoneAreTakenBack() throws {
        let kept = VisitReminders.identifiers(for: try baby("Mina")), gone = VisitReminders.identifiers(for: try baby("Mina"))
        XCTAssertEqual(Set(kept + gone).count, 2 * CareSchedule.items.count)
        let others = ["weekly-digest", "feed-reminder", "careful"]
        XCTAssertEqual(VisitReminders.leftOver(others + kept + gone, wanted: Set(kept)), gone)
        XCTAssertEqual(VisitReminders.leftOver(others + kept, wanted: Set(kept)), [])
    }
}
