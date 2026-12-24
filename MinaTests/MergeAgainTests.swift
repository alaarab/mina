import CoreData
import XCTest
@testable import Mina

/// Asking about two logs again after "Keep both".
final class MergeAgainTests: XCTestCase {
    private var persistence: PersistenceController!
    private var context: NSManagedObjectContext!

    override func setUp() {
        persistence = PersistenceController(inMemory: true)
        context = persistence.container.viewContext
    }

    private func baby(_ name: String) throws -> Baby {
        try Logbook(persistence: persistence).createBaby(name: name, birthDate: Date(timeIntervalSince1970: 1_780_000_000), in: context)
    }

    func testTheRowIsThereWhileTheLogsLookAlikeAndAsksAboutTheBabyOnScreen() throws {
        let shared = [try baby("Ada"), try baby("Mina")]
        let ada = try baby("Ada"), mina = try baby("mina "), olivia = try baby("Olivia")
        func offer(_ shown: Baby, among locals: [Baby]) -> MergeOffer? {
            MergeOffer.again(in: shared + locals, shown: shown, isShared: shared.contains)
        }
        XCTAssertEqual(offer(mina, among: [ada, mina, olivia])?.local, mina)
        XCTAssertEqual(offer(shared[1], among: [ada, mina, olivia])?.local, mina, "the same two logs, seen from the other one")
        XCTAssertEqual(offer(olivia, among: [ada, mina, olivia])?.local, ada, "one of them, and the row says whose")
        XCTAssertNil(offer(olivia, among: [olivia]))

        // Said "Keep both" once. The launch question is off; this one isn't.
        let key = MergeOffer.declinedKey(mina)
        Prefs.defaults.set(true, forKey: key)
        defer { Prefs.defaults.removeObject(forKey: key) }
        XCTAssertEqual(offer(mina, among: [mina])?.shared, shared[1])

        mina.name = "Mina at Grandma's"
        XCTAssertNil(offer(mina, among: [mina]), "renamed: no longer taken for the same baby")
    }

    /// Else each could move everything into the other's log and delete their own.
    func testOfTwoPhonesThatEachSharedALogOnlyOneMayMerge() throws {
        let alas = try baby("Mina"), kileys = try baby("Mina")
        let onAlasPhone = MergeOffer(local: alas, shared: kileys), onKileysPhone = MergeOffer(local: kileys, shared: alas)
        XCTAssertNotEqual(onAlasPhone.isPartnersToMerge(partnerIsOnMine: true), onKileysPhone.isPartnersToMerge(partnerIsOnMine: true))
        XCTAssertFalse(onAlasPhone.isPartnersToMerge(partnerIsOnMine: false), "nobody else is in the log that goes")
        XCTAssertFalse(onKileysPhone.isPartnersToMerge(partnerIsOnMine: false))
        kileys.id = nil
        XCTAssertTrue(onAlasPhone.isPartnersToMerge(partnerIsOnMine: true), "can't tell whose turn it is: then not here")
    }

    func testTheQuestionSaysWhatItDoes() throws {
        let offer = MergeOffer(local: try baby("Mina"), shared: try baby("Mina"))
        let words = offer.question(entries: 1, partnerIsOnMine: false)
        XCTAssertTrue(words.contains("with 1 entry on this phone"), words)
        XCTAssertTrue(words.contains("Your own log is removed afterwards, and"), words)
        XCTAssertTrue(offer.question(entries: 2, partnerIsOnMine: true).contains("on your partner's phone too"))
    }
}
