import CoreData
import XCTest
@testable import Mina

/// iOS shows one alert at a time and drops the second, so they take turns.
final class RootAlertTests: XCTestCase {
    private var persistence: PersistenceController!
    private var offer: MergeOffer!
    private var declined = ""

    override func setUpWithError() throws {
        persistence = PersistenceController(inMemory: true)
        let logbook = Logbook(persistence: persistence), context = persistence.container.viewContext
        offer = MergeOffer(local: try logbook.createBaby(name: "Mina", birthDate: .now, in: context),
                           shared: try logbook.createBaby(name: "Mina", birthDate: .now, in: context))
        declined = MergeOffer.declinedKey(offer.local)
    }

    override func tearDown() {
        Prefs.defaults.removeObject(forKey: declined)
    }

    func testAFailedInviteComesBeforeTheMergeQuestion() {
        var error: String? = "Offline", result: String? = "3 entries moved into the shared log."
        func next() -> RootAlert? { RootAlert.next(sharingError: error, mergeError: nil, mergeResult: result, offer: offer) }
        XCTAssertEqual(next(), .sharing("Offline"))
        XCTAssertEqual(RootAlert.next(sharingError: nil, mergeError: nil, mergeResult: result, offer: offer, backup: "2 of 3"), .backup("2 of 3"))
        error = nil
        XCTAssertEqual(next(), .merged("3 entries moved into the shared log."))
        result = nil
        XCTAssertEqual(next(), .offer(offer))
        XCTAssertNil(RootAlert.next(sharingError: nil, mergeError: nil, mergeResult: nil, offer: nil))
    }

    /// The question can wait behind an open sheet for as long as that is open.
    func testAMergeQuestionThatWasSettledMeanwhileIsNotAsked() throws {
        XCTAssertTrue(offer.stands)
        Prefs.defaults.set(true, forKey: declined)
        XCTAssertFalse(offer.stands, "“Keep both”, in Settings")
        Prefs.defaults.removeObject(forKey: declined)

        let context = persistence.container.viewContext
        _ = try Logbook(persistence: persistence).merge(offer.local, into: offer.shared, in: context)
        XCTAssertFalse(offer.stands, "merged in Settings")
    }
}
