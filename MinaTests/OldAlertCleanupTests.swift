import CloudKit
import XCTest
@testable import Mina

/// The alerts of an earlier build are switched off in iCloud, which takes a connection.
final class OldAlertCleanupTests: XCTestCase {
    func testItIsTriedAgainUntilICloudHasDoneIt() async throws {
        let suite = UUID().uuidString, key = "partner.cloudSubscription.v1"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: key)
        await PartnerAlerts.removeCloudSubscription(defaults: defaults) { throw CKError(.networkUnavailable) }
        XCTAssertTrue(defaults.bool(forKey: key), "Offline")
        await PartnerAlerts.removeCloudSubscription(defaults: defaults) {}
        XCTAssertFalse(defaults.bool(forKey: key))
        await PartnerAlerts.removeCloudSubscription(defaults: defaults) { XCTFail("Removed already") }
        defaults.set(true, forKey: key)
        await PartnerAlerts.removeCloudSubscription(defaults: defaults) { throw CKError(.unknownItem) }
        XCTAssertFalse(defaults.bool(forKey: key), "Wasn't there any more")
    }

    func testAnEarlierBuildsNoteIsNotTrusted() async throws {
        let suite = UUID().uuidString, key = "partner.cloudSubscription.v1"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        await PartnerAlerts.removeCloudSubscription(defaults: defaults) { XCTFail("Never had the alerts") }
        defaults.set(false, forKey: key)
        var tries = 0
        await PartnerAlerts.removeCloudSubscription(defaults: defaults) { tries += 1; throw CKError(.networkUnavailable) }
        await PartnerAlerts.removeCloudSubscription(defaults: defaults) { tries += 1 }
        await PartnerAlerts.removeCloudSubscription(defaults: defaults) { tries += 1 }
        XCTAssertEqual(tries, 2, "Offline, then done")
    }
}
