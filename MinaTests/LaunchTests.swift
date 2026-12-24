import CoreData
import UIKit
import XCTest
@testable import Mina

/// iOS starts Mina by itself after a restart, before the first unlock, while a
/// nap or feed is timed on the Lock Screen. Neither the log nor any setting can
/// be read then.
final class LaunchTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    // MARK: Which phone this is

    func testAPhoneKeepsItsIDWhenItsSettingsCannotBeRead() throws {
        let suite = "launch-tests-\(UUID().uuidString)", settings = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { settings.removePersistentDomain(forName: suite) }
        let copy = folder.appendingPathComponent("device-id")

        // As a phone that has 1.1.1's entries updates.
        let id = UUID().uuidString
        settings.set(id, forKey: Prefs.deviceIDKey)
        XCTAssertEqual(Prefs.deviceID(in: settings, copy: copy), id)
        Prefs.copyDeviceID(id, to: copy)

        settings.removeObject(forKey: Prefs.deviceIDKey)
        XCTAssertFalse(Prefs.areMissing(in: settings, copy: nil), "a new phone has none yet")
        for waited in [true, true, false] {
            XCTAssertTrue(Prefs.areMissing(in: settings, copy: copy))
            XCTAssertEqual(Prefs.deviceID(in: settings, copy: copy), id, "or its own entries become the partner's")
            Prefs.keepDeviceID(waited: waited, in: settings, copy: copy)
        }
        // Started on an unlocked phone and still without them: they are gone.
        XCTAssertFalse(Prefs.areMissing(in: settings, copy: copy))
        XCTAssertEqual(settings.string(forKey: Prefs.deviceIDKey), id)
    }

    func testANewPhoneGetsAnIDOfItsOwn() throws {
        let suite = "launch-tests-\(UUID().uuidString)", settings = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { settings.removePersistentDomain(forName: suite) }
        let copy = folder.appendingPathComponent("device-id")
        try Data("half a fi".utf8).write(to: copy)

        let id = Prefs.deviceID(in: settings, copy: copy)
        XCTAssertNotNil(UUID(uuidString: id))
        XCTAssertEqual(Prefs.deviceID(in: settings, copy: copy), id)
        XCTAssertEqual(try String(contentsOf: copy, encoding: .utf8), id)
        XCTAssertFalse(Prefs.areMissing(in: settings, copy: copy))
        XCTAssertNotEqual(Prefs.deviceID(in: settings, copy: nil), "")
    }

    /// Opening the log asks this first. Looking a setting up before the first
    /// unlock can leave it missing for as long as Mina runs.
    func testAPhoneThatHasALogIsNotAskedForItsSettings() {
        func settings() -> UserDefaults { XCTFail("looked up"); return .standard }
        Prefs.startUnits(newInstall: false, in: settings())
    }

    // MARK: What starts with Mina

    func testNothingStartsUntilTheLogCanBeRead() throws {
        let files = ["Mina.sqlite", "Mina-shared.sqlite"]
        func close(_ persistence: PersistenceController) throws {
            let coordinator = persistence.container.persistentStoreCoordinator
            for store in coordinator.persistentStores { try coordinator.remove(store) }
        }
        func setReadable(_ readable: Bool) throws {
            for file in files { try FileManager.default.setAttributes([.posixPermissions: readable ? 0o644 : 0], ofItemAtPath: folder.appendingPathComponent(file).path) }
        }
        var started = 0
        let first = PersistenceController(cloud: false, folder: folder)
        XCTAssertNil(first.whenOpen { started += 1 })
        XCTAssertEqual(started, 1, "at once, before the first screen")
        try close(first)

        try setReadable(false)
        started = 0
        let persistence = PersistenceController(cloud: false, folder: folder)
        defer { try? close(persistence) }
        XCTAssertNotNil(persistence.loadError)
        let waiting = persistence.whenOpen { started += 1 }
        XCTAssertNotNil(waiting)
        persistence.openMissingStores()
        RunLoop.main.run(until: .now + 0.1)
        XCTAssertEqual(started, 0, "still locked")

        try setReadable(true)
        for _ in 0..<2 { NotificationCenter.default.post(name: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil) }
        RunLoop.main.run(until: .now + 0.2)
        XCTAssertNil(persistence.loadError)
        XCTAssertEqual(started, 1)
    }
}
