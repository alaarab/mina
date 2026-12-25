import CoreData
import XCTest
@testable import Mina

/// On a new phone or iPad iCloud brings the parent's own log in pieces, and the
/// partner's may be there first. A merge moves only what has come so far and
/// deletes the log: the rest would then arrive for a log that is gone, on no
/// screen and in no backup, and disappear from every other phone as well.
final class MergeOwnLogArrivingTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUp() { tearDown() }
    override func tearDown() {
        OwnLog.latest = nil
        for key in [Prefs.ownLogArrivingKey, Prefs.selectedBabyKey] { Prefs.defaults.removeObject(forKey: key) }
    }

    func testNothingIsMergedUntilAllOfItIsHere() throws {
        let persistence = PersistenceController(inMemory: true), context = persistence.container.viewContext, logbook = Logbook(persistence: persistence)
        let backups = AutoBackup(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: backups.root) }
        let local = try logbook.createBaby(name: "Mina", birthDate: start, in: context), shared = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
        Prefs.selectedBabyID = local.id
        func arrive(_ minutes: ClosedRange<Int>) throws {
            for minute in minutes { try logbook.add(EntryDraft(kind: .bottle, startedAt: start.addingTimeInterval(Double(minute) * 60)), to: local, in: context) }
        }
        func count(_ baby: Baby) -> Int { logbook.entries(for: baby, from: .distantPast, in: context).count }
        let offer = MergeOffer(local: local, shared: shared)

        try arrive(1...3)
        XCTAssertThrowsError(try offer.merge(in: context, logbook: logbook, backups: backups, isHere: false)) {
            XCTAssertTrue($0.localizedDescription.contains("still bringing"), $0.localizedDescription)
        }
        XCTAssertEqual([count(local), count(shared)], [3, 0])
        XCTAssertEqual(Prefs.selectedBabyID, local.id)

        try arrive(4...9)
        XCTAssertEqual(try offer.merge(in: context, logbook: logbook, backups: backups, isHere: true), 9)
        XCTAssertEqual(count(shared), 9)
        XCTAssertEqual(try context.fetch(Baby.request()), [shared])
    }

    func testANewInstallHasItAllOnceNoImportHasFollowedForAWhile() {
        Prefs.defaults.set(true, forKey: Prefs.ownLogArrivingKey)
        XCTAssertFalse(OwnLog.isHere(at: start), "nothing heard from iCloud yet")
        OwnLog.imported(until: nil, at: start)
        XCTAssertFalse(OwnLog.isHere(at: start + 300), "a big piece is coming in")
        OwnLog.imported(until: start + 300, at: start + 300)
        XCTAssertFalse(OwnLog.isHere(at: start + 305), "the next piece may be right behind it")
        OwnLog.imported(until: nil, at: start + 306)
        XCTAssertFalse(OwnLog.isHere(at: start + 330))
        OwnLog.imported(until: start + 340, failed: true, at: start + 340)
        XCTAssertFalse(OwnLog.isHere(at: start + 400), "that one never came")
        OwnLog.imported(until: nil, at: start + 500)
        OwnLog.imported(until: start + 501, at: start + 501)
        XCTAssertTrue(OwnLog.isHere(at: start + 511))
    }

    /// iCloud may not look again for a day, so that isn't asked for at every launch.
    func testAPhoneThatHasItAllOnlyWaitsForAnImportThatIsGoingOn() {
        XCTAssertTrue(OwnLog.isHere(at: start), "updated from 1.1.1, or launched again")
        OwnLog.imported(until: nil, at: start)
        XCTAssertFalse(OwnLog.isHere(at: start + 1), "an iPad that was in a drawer for three weeks")
        OwnLog.imported(until: start + 2, failed: true, at: start + 2)
        XCTAssertFalse(OwnLog.isHere(at: start + 3))
        XCTAssertTrue(OwnLog.isHere(at: start + 12), "offline")
    }

    func testTheNextImportDoesNotUndoThatTheFirstWasAll() {
        Prefs.defaults.set(true, forKey: Prefs.ownLogArrivingKey)
        OwnLog.imported(until: start, at: start)
        OwnLog.imported(until: nil, at: start + 60)
        OwnLog.imported(until: start + 61, failed: true, at: start + 61)
        XCTAssertTrue(OwnLog.isHere(at: start + 80))
    }
}
