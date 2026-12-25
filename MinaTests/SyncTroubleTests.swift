import CloudKit
import XCTest
@testable import Mina

/// The iCloud line in Settings, for a parent whose log doesn't reach the other phone.
final class SyncTroubleTests: XCTestCase {
    private func cloud(_ code: Int, _ info: [String: Any] = [:]) -> NSError { NSError(domain: "CKErrorDomain", code: code, userInfo: info) }

    /// How Core Data passes it on: one refusal per record, inside a "partial failure".
    private var full: NSError { cloud(2, [SyncTrouble.refusalsKey: ["entry-1": cloud(22), "entry-2": cloud(25)]]) }

    private func line(_ change: (inout SyncTroubles) -> Void) -> String? {
        var troubles = SyncTroubles()
        change(&troubles)
        return troubles.line
    }

    func testTheNumbersAreCloudKitsOwn() {
        XCTAssertEqual(SyncTrouble.quotaExceeded, CKError.Code.quotaExceeded.rawValue)
        XCTAssertEqual(SyncTrouble.networkUnavailable, CKError.Code.networkUnavailable.rawValue)
        XCTAssertEqual(SyncTrouble.networkFailure, CKError.Code.networkFailure.rawValue)
        XCTAssertEqual(CKErrorDomain, "CKErrorDomain")
        XCTAssertEqual(CKPartialErrorsByItemIDKey, SyncTrouble.refusalsKey)
    }

    func testAFullICloudIsNamedHoweverDeepItIs() {
        XCTAssertEqual(SyncTrouble(full), .full)
        XCTAssertEqual(SyncTrouble(cloud(25)), .full)
        XCTAssertEqual(SyncTrouble(NSError(domain: NSCocoaErrorDomain, code: 134_400, userInfo: [NSUnderlyingErrorKey: full])), .full)
    }

    func testWhoseICloudItIsDependsOnWhoseLogItIs() throws {
        let own = try XCTUnwrap(line { $0.failed("Your log Export", full) })
        XCTAssertTrue(own.hasPrefix("Your iCloud storage is full"), own)
        let partners = try XCTUnwrap(line { $0.failed("Shared log Export", full) })
        XCTAssertTrue(partners.hasPrefix("The iCloud storage of the parent who shared the log is full"), partners)
    }

    /// One bad minute on the hospital's Wi-Fi, and the line said "Synced just
    /// now" while nothing this phone logged had left it for days.
    func testAFullICloudStaysOnTheLineWhileTheRestWorks() throws {
        var troubles = SyncTroubles()
        troubles.failed("Your log Export", full)
        troubles.failed("Your log Import", cloud(4))
        XCTAssertTrue(try XCTUnwrap(troubles.line).hasPrefix("Your iCloud storage is full"))
        troubles.worked("Your log Import")
        XCTAssertTrue(try XCTUnwrap(troubles.line).hasPrefix("Your iCloud storage is full"))
        troubles.worked("Your log Export")
        XCTAssertNil(troubles.line)
    }

    func testBeingOfflineIsNoProblemOnceSomethingWorks() throws {
        let offline = "No connection to iCloud. What you log is kept and sent later."
        XCTAssertEqual(line { $0.failed("Your log Setup", cloud(3)) }, offline)
        XCTAssertEqual(line { $0.failed("Your log Import", NSError(domain: NSURLErrorDomain, code: -1009)) }, offline)
        XCTAssertNil(line { $0.failed("Your log Setup", cloud(3)); $0.worked("Your log Import") })
    }

    func testAnythingElseIsSaidAsItCame() {
        XCTAssertEqual(line { $0.failed("Shared log Import", NSError(domain: "x", code: 1, userInfo: [NSLocalizedDescriptionKey: "Odd."])) },
                       "Problem: Shared log Import: Odd.")
    }

    func testAShareThatCouldNotBeMadeSaysWhy() {
        XCTAssertTrue(SyncTrouble(full).whySharingFailed.hasPrefix("Your iCloud storage is full"))
        XCTAssertEqual(SyncTrouble(NSError(domain: "x", code: 1, userInfo: [NSLocalizedDescriptionKey: "Odd."])).whySharingFailed, "Odd.")
    }
}
