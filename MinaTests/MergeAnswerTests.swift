import CoreData
import XCTest
@testable import Mina

/// How a merge went. Settings can't say it: once the log on screen has moved,
/// the app goes on with the shared one, and every tab starts anew.
@MainActor
final class MergeAnswerTests: XCTestCase {
    private var logbook: Logbook!
    private var offer: MergeOffer!
    private var backups: AutoBackup!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUp() async throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        offer = MergeOffer(local: try logbook.createBaby(name: "Mina", birthDate: .now, in: context),
                           shared: try logbook.createBaby(name: "Mina", birthDate: .now, in: context))
        try logbook.add(EntryDraft(kind: .diaper), to: offer.local, in: context)
        Prefs.selectedBabyID = offer.local.id
        backups = AutoBackup(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        backups.freeSpace = { _ in 10_000_000_000 }
    }

    override func tearDown() async throws {
        Prefs.selectedBabyID = nil
        try? FileManager.default.removeItem(at: backups.root)
    }

    private func next(_ answer: MergeAnswer) -> RootAlert? {
        RootAlert.next(sharingError: nil, mergeError: answer.error, mergeResult: answer.result, offer: nil)
    }

    func testAMergeThatWorkedIsSaidOverTheOtherLog() async throws {
        let answer = MergeAnswer(), shared = offer.shared.id
        answer.merge(offer, in: context, logbook: logbook, backups: backups)
        XCTAssertEqual(Prefs.selectedBabyID, shared, "Settings of the log that went is gone with it")
        XCTAssertEqual(next(answer), .merged("1 entry moved into the shared log."))
        XCTAssertEqual(answer.unmerged, [])
    }

    /// Everything is copied and the shared log is on screen, but the parent's
    /// own couldn't be backed up, so it stays.
    func testSoIsOneThatStoppedAfterTheAppWentOnWithTheOther() async throws {
        let answer = MergeAnswer(), local = offer.local.objectID
        try Data().write(to: backups.root)   // a file where the folder would go
        answer.merge(offer, in: context, logbook: logbook, backups: backups)
        XCTAssertEqual(Prefs.selectedBabyID, offer.shared.id)
        guard case .notMerged(let text) = next(answer) else { return XCTFail("\(String(describing: next(answer)))") }
        XCTAssertTrue(text.hasPrefix("Your own log is still here."), text)
        XCTAssertEqual(answer.unmerged, [local], "not asked again until the next launch")
    }

    /// Their partner's iCloud is full. The merge would take the only copy out of
    /// this parent's own iCloud, and what it added would stay on this phone.
    func testNotWhileNothingGetsIntoTheSharedLog() async throws {
        let answer = MergeAnswer()
        var troubles = SyncTroubles()
        troubles.failed(SyncTroubles.sharedExport, NSError(domain: "CKErrorDomain", code: SyncTrouble.quotaExceeded))
        answer.merge(offer, in: context, logbook: logbook, backups: backups, troubles: troubles)
        XCTAssertEqual(Prefs.selectedBabyID, offer.local.id)
        XCTAssertEqual(logbook.entries(for: offer.shared, from: .distantPast, in: context).count, 0)
        XCTAssertEqual(next(answer), .notMerged("Nothing was moved. The iCloud storage of the parent who shared the log is full, so your entries would be on this phone only. Once there is room, merge in Settings, under Baby."))

        // Their own being full, or being offline for a moment, says nothing about the shared one.
        troubles = SyncTroubles()
        troubles.failed(SyncTroubles.ownExport, NSError(domain: "CKErrorDomain", code: SyncTrouble.quotaExceeded))
        troubles.failed(SyncTroubles.sharedExport, NSError(domain: "CKErrorDomain", code: SyncTrouble.networkFailure))
        answer.error = nil
        answer.merge(offer, in: context, logbook: logbook, backups: backups, troubles: troubles)
        XCTAssertEqual(next(answer), .merged("1 entry moved into the shared log."))
    }

    /// On a new phone the question at launch waits for the parent's own log.
    /// Merging from Settings meanwhile doesn't, so it says why not.
    func testOneThatCameTooEarlySaysSo() async throws {
        let answer = MergeAnswer()
        answer.merge(offer, in: context, logbook: logbook, backups: backups, isHere: false)
        XCTAssertEqual(Prefs.selectedBabyID, offer.local.id)
        XCTAssertEqual(next(answer), .notMerged(try XCTUnwrap(StillArriving().errorDescription)))
        // The question that waits is asked after that is read.
        answer.error = nil
        XCTAssertEqual(RootAlert.next(sharingError: nil, mergeError: answer.error, mergeResult: answer.result, offer: offer), .offer(offer))
    }
}
