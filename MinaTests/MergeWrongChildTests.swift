import CoreData
import XCTest
@testable import Mina

/// Two logs run together can't be told apart again, so Mina only asks about
/// two that nothing on the phone says are different children.
final class MergeWrongChildTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    /// The day Mina was set up, which is what a birthday nobody chose stays at.
    private let setUpDay = Date(timeIntervalSince1970: 1_780_012_800)

    override func setUp() {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        context = logbook.persistence.container.viewContext
    }

    private func baby(_ name: String, born days: Double = 0) throws -> Baby {
        try logbook.createBaby(name: name, birthDate: setUpDay.addingTimeInterval(days * 86_400), in: context)
    }

    private func offer(local: [Baby], shared: [Baby], keptBoth: [Baby] = []) -> MergeOffer? {
        let babies = (local + shared).sorted { $0.displayName < $1.displayName }
        return MergeOffer.find(in: babies, isShared: shared.contains, skipping: keptBoth.contains)
    }

    /// The partner shared one twin's log and left the name out. Ada came first
    /// in the alphabet, and saying "Keep both" to her brought up Mina.
    func testTwinsAreNeverGuessedAt() throws {
        let ada = try baby("Ada"), mina = try baby("Mina"), unnamed = try baby("Baby")
        XCTAssertNil(offer(local: [ada, mina], shared: [unnamed]))
        XCTAssertNil(offer(local: [ada, mina], shared: [unnamed], keptBoth: [ada]))
        XCTAssertNil(offer(local: [ada, unnamed], shared: [mina]), "Ada's first log, or Mina's")
        XCTAssertNil(MergeOffer.again(in: [ada, unnamed, mina], shown: unnamed, isShared: { $0 == mina }), "nor from Settings")
        // A name still says which.
        let sharedMina = try baby("Mina")
        XCTAssertEqual(offer(local: [ada, mina], shared: [sharedMina])?.local, mina)
    }

    /// "Baby" on both phones is two people who left the name out, not a name.
    func testTwoLogsWithoutANameNeedTheSameBirthday() throws {
        let newborn = try baby("Baby", born: 1), toddler = try baby("Baby", born: -700)
        XCTAssertNil(offer(local: [toddler], shared: [newborn]))
        let mine = try baby("baby ")
        XCTAssertEqual(offer(local: [mine], shared: [newborn])?.local, mine)
        XCTAssertEqual(offer(local: [toddler, mine], shared: [newborn])?.local, mine, "the older one isn't a twin")
    }

    /// An older child's log set up this week, with the birthday left as it was,
    /// looks just like the newborn's, and so does the other twin's when only one
    /// is shared. Only the parent knows, so the question has to say who.
    func testTheQuestionNamesBothWhenTheNamesDiffer() throws {
        let unnamed = try baby("Baby"), mina = try baby("Mina")
        let asked = try XCTUnwrap(offer(local: [unnamed], shared: [mina])).question(entries: 3, partnerIsOnMine: false)
        XCTAssertTrue(asked.contains("log that was shared with you for Mina"), asked)
        XCTAssertTrue(asked.contains("the same child"), asked)
        let same = MergeOffer(local: try baby("Mina"), shared: mina).question(entries: 3, partnerIsOnMine: false)
        XCTAssertFalse(same.contains("the same child"), same)
    }
}
