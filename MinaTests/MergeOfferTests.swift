import CoreData
import XCTest
@testable import Mina

/// Which logs Mina offers to merge after a partner's share arrives.
final class MergeOfferTests: XCTestCase {
    private var persistence: PersistenceController!
    private var context: NSManagedObjectContext!

    override func setUp() {
        persistence = PersistenceController(inMemory: true)
        context = persistence.container.viewContext
    }

    private func baby(_ name: String) throws -> Baby {
        try Logbook(persistence: persistence).createBaby(name: name, birthDate: Date(timeIntervalSince1970: 1_780_000_000), in: context)
    }

    /// Only the first shared baby was looked at, so with one twin's log started
    /// here the other's name hid it, and with both the second was never offered.
    func testEachTwinIsOffered() throws {
        let shared = [try baby("Ada"), try baby("Mina")]
        let mina = try baby("mina "), ada = try baby("Ada")
        func offer(among locals: [Baby], skipping: [Baby] = []) -> MergeOffer? {
            MergeOffer.find(in: shared + locals, isShared: shared.contains, skipping: skipping.contains)
        }
        let only = try XCTUnwrap(offer(among: [mina]))
        XCTAssertEqual(only.local, mina)
        XCTAssertEqual(only.shared, shared[1])

        XCTAssertEqual(offer(among: [mina, ada])?.local, ada)
        XCTAssertEqual(offer(among: [mina, ada], skipping: [ada])?.local, mina, "keeping one twin's log doesn't settle the other's")
        XCTAssertNil(offer(among: [mina, ada], skipping: [ada, mina]))
    }

    /// Started without a name while waiting for the invite, then the shared log
    /// took its place on screen and nothing said where the first feeds were.
    func testALogStartedWithoutANameIsOffered() throws {
        let mina = try baby("Mina"), ada = try baby("Ada"), unnamed = try baby("Baby")
        func offer(_ babies: [Baby], shared: [Baby]) -> MergeOffer? { MergeOffer.find(in: babies, isShared: shared.contains, skipping: { _ in false }) }
        XCTAssertEqual(offer([mina, unnamed], shared: [mina])?.local, unnamed)
        XCTAssertEqual(offer([mina, unnamed], shared: [unnamed])?.local, mina, "the partner left the name out")
        XCTAssertNil(offer([mina, ada, unnamed], shared: [mina, ada]), "either of the twins")
        unnamed.birthDate = mina.birthDate?.addingTimeInterval(-700 * 86_400)
        XCTAssertNil(offer([mina, unnamed], shared: [mina]), "an older child's log")
    }

    func testOtherBabiesAreLeftAlone() throws {
        let shared = try baby("Mina"), local = try baby("Olivia")
        XCTAssertNil(MergeOffer.find(in: [shared, local], isShared: { $0 == shared }, skipping: { _ in false }))
        XCTAssertNil(MergeOffer.find(in: [shared, local], isShared: { _ in false }, skipping: { _ in false }))
    }
}
