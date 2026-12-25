import XCTest
@testable import Mina

/// The partner's alarm goes by the feeds that reach them. With no room in
/// iCloud none do, and only a line far down in Settings said so.
final class FullICloudOnTodayTests: XCTestCase {
    private let full = NSError(domain: "CKErrorDomain", code: SyncTrouble.quotaExceeded)
    private var keys: [String] { [SyncTroubles.ownExport, SyncTroubles.sharedExport].map(SyncTroubles.dismissedKey) }

    override func tearDown() { keys.forEach { Prefs.defaults.removeObject(forKey: $0) } }

    func testOnlyWhatThisPhoneCannotSendIsSaid() throws {
        var troubles = SyncTroubles()
        XCTAssertNil(troubles.notSent(inPartnersLog: false))
        troubles.failed(SyncTroubles.ownExport, full)
        XCTAssertEqual(troubles.notSent(inPartnersLog: false)?.title, "Your iCloud storage is full")
        XCTAssertNil(troubles.notSent(inPartnersLog: true), "that log is in the partner's iCloud")

        troubles = SyncTroubles()
        troubles.failed(SyncTroubles.sharedExport, full)
        XCTAssertEqual(troubles.notSent(inPartnersLog: true)?.title, "The iCloud storage of the parent who shared the log is full")

        troubles = SyncTroubles()
        troubles.failed("Your log Import", full)
        troubles.failed(SyncTroubles.ownExport, NSError(domain: "CKErrorDomain", code: SyncTrouble.networkFailure))
        XCTAssertNil(troubles.notSent(inPartnersLog: false), "offline is sent later by itself")
    }

    func testDismissedItComesBackOnceItHasWorkedInBetween() {
        var troubles = SyncTroubles()
        keys.forEach { Prefs.defaults.set(true, forKey: $0) }
        troubles.failed(SyncTroubles.ownExport, full)
        troubles.worked("Your log Import")
        XCTAssertEqual(keys.map(Prefs.defaults.bool), [true, true], "still the same trouble")
        troubles.worked(SyncTroubles.ownExport)
        XCTAssertEqual(keys.map(Prefs.defaults.bool), [false, true])
    }
}
