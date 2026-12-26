import CoreData
import XCTest
@testable import Mina

/// A toddler's 8 oz at bedtime was on the newborn's widget, Control Center and
/// watch buttons after that, which log it in one tap, and on her sheet.
final class BottleOfEachChildTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private var toddler: Baby!
    private var newborn: Baby!
    private let now = Date.now
    private let ounce = VolumeUnit.millilitersPerOunce
    private let keys = [Prefs.lastBottleKey, Prefs.unitKey]
    private var saved: [String: Any] = [:]
    /// The app's own takes a partner's bottle for this phone's: `bottle` says only afterwards whose it is.
    private let hook = Logbook.anyEntryLogged

    override func setUpWithError() throws {
        Logbook.anyEntryLogged = nil
        for key in keys { saved[key] = Prefs.defaults.object(forKey: key); Prefs.defaults.removeObject(forKey: key) }
        Prefs.defaults.set(VolumeUnit.ounces.rawValue, forKey: Prefs.unitKey)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        toddler = try logbook.createBaby(name: "Zayn", birthDate: now.addingTimeInterval(-790 * 86_400), in: context)
        newborn = try logbook.createBaby(name: "Olivia", birthDate: now.addingTimeInterval(-4 * 86_400), in: context)
        Prefs.selectedBabyID = newborn.id
    }

    override func tearDown() {
        for key in keys { Prefs.defaults.set(saved[key], forKey: key) }
        Prefs.selectedBabyID = nil
        (toddler, newborn, logbook) = (nil, nil, nil)
        Logbook.anyEntryLogged = hook
    }

    /// Typed on this phone's sheet, or told to its Siri, unless `phone` says otherwise.
    @discardableResult
    private func bottle(_ ounces: Double, for baby: Baby, hoursAgo: Double = 1, on phone: String? = nil) throws -> LogEntry {
        var draft = EntryDraft(kind: .bottle, startedAt: now.addingTimeInterval(-hoursAgo * 3600))
        draft.amountML = ounces * ounce
        let entry = try logbook.add(draft, to: baby, in: context)
        if let phone { entry.deviceID = phone } else { Prefs.rememberBottle(ml: draft.amountML) }
        return entry
    }
    private func next(_ baby: Baby) -> String { VolumeUnit.ounces.format(ml: logbook.bottleML(for: baby, now: now, in: context)) }

    func testAToddlersBottleIsNotOnTheNewbornsButtons() throws {
        try bottle(2, for: newborn, hoursAgo: 2)
        try bottle(8, for: toddler)
        XCTAssertEqual([next(newborn), next(toddler)], ["2 oz", "8 oz"])
        XCTAssertEqual(ControlState.load(logbook: logbook, context: context).bottleValue, "Olivia · 2 oz")
        XCTAssertEqual(logbook.watchStatus(for: newborn, in: context)["bottleTitle"] as? String, "2 oz")
        XCTAssertEqual(logbook.watchStatus(for: toddler, in: context)["bottleTitle"] as? String, "8 oz")
    }

    @MainActor func testAfterRemovingTheToddlerTheNewbornStillStartsAtHerOwnAmount() async throws {
        var backups = AutoBackup(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        backups.freeSpace = { _ in 10_000_000_000 }
        let guessed = Prefs.defaults.object(forKey: Prefs.guessedBottleKey), removed = Prefs.defaults.object(forKey: RemovedLogs.key)
        defer {
            try? FileManager.default.removeItem(at: backups.root)
            Prefs.defaults.set(guessed, forKey: Prefs.guessedBottleKey)
            Prefs.defaults.set(removed, forKey: RemovedLogs.key)
        }
        try bottle(8, for: toddler)
        XCTAssertEqual(next(newborn), "1.5 oz")
        Logbook.anyEntryLogged = { baby, context in FirstBottle.match(baby, in: context) }
        try await RemoveBaby.remove(toddler, in: context, logbook: logbook, backups: backups, patience: 0) { .yes }
        let ml = logbook.bottleML(for: newborn, now: now, in: context)
        XCTAssertEqual(BottleStart(unit: .ounces, lastML: ml).amount, 1.5, accuracy: 0.001)
        XCTAssertEqual(ControlState.load(logbook: logbook, context: context).bottleValue, "1.5 oz")
        XCTAssertEqual(logbook.watchStatus(for: newborn, in: context)["bottleTitle"] as? String, "1.5 oz")
        logFromWidget(EntryDraft(kind: .bottle), logbook: logbook)
        XCTAssertEqual(try XCTUnwrap(logbook.lastFeed(for: newborn, in: context)).amountML, 1.5 * ounce, accuracy: 0.001)
    }

    /// Nothing for her from this phone: her other parent's last, or the guide's.
    func testUntilThisPhoneHasOneOfHersItIsWhatHerLogSays() throws {
        try bottle(8, for: toddler)
        XCTAssertEqual(next(newborn), "1.5 oz", "the guide's at four days")
        try bottle(2.5, for: newborn, hoursAgo: 5, on: "dads-phone")
        try bottle(2, for: newborn, hoursAgo: 2, on: "dads-phone")
        XCTAssertEqual(next(newborn), "2 oz")
        try bottle(1, for: newborn, hoursAgo: 3)
        XCTAssertEqual(next(newborn), "1 oz", "this phone's own, as with one child")
        context.delete(try XCTUnwrap(logbook.lastFeed(for: toddler, in: context)))
        XCTAssertEqual(next(toddler), "3 oz", "the guide has none at two years")
    }

    func testAnAmountPutRightIsNotLoggedAgain() throws {
        let wrong = try bottle(8, for: newborn)
        wrong.amountML = ounce
        XCTAssertEqual(next(newborn), "1 oz")
    }

    /// A button drawn by 1.1.1 carries neither a child nor an amount.
    func testAnOldWidgetButtonLogsWhatHersWouldShow() throws {
        try bottle(2, for: newborn, hoursAgo: 2)
        try bottle(8, for: toddler)
        logFromWidget(EntryDraft(kind: .bottle), logbook: logbook)
        let logged = try XCTUnwrap(logbook.lastFeed(for: newborn, in: context))
        XCTAssertGreaterThan(logged.startedAt ?? .distantPast, now.addingTimeInterval(-60))
        XCTAssertEqual(logged.amountML, 2 * ounce, accuracy: 0.001)
    }

    func testAWatchTapWithoutAnAmountToo() async throws {
        try bottle(2, for: newborn, hoursAgo: 2)
        try bottle(8, for: toddler)
        let reply = try await WatchBridge.shared.perform("bottle", babyID: try XCTUnwrap(newborn.id), logbook: logbook)
        XCTAssertEqual(reply, "Logged 2 oz")
    }

    func testWithOneChildItIsThePhonesAsBefore() throws {
        context.delete(toddler)
        try context.save()
        XCTAssertEqual(next(newborn), "3 oz")
        Prefs.defaults.set(4 * ounce, forKey: Prefs.lastBottleKey)   // from 1.1.1, or the first start
        try bottle(2, for: newborn, on: "dads-phone")
        XCTAssertEqual(next(newborn), "4 oz")
        try bottle(5, for: newborn)
        XCTAssertEqual(next(newborn), "5 oz")
        XCTAssertEqual(Prefs.lastBottleML, 5 * ounce, "where 1.1.1 looks")
    }
}
