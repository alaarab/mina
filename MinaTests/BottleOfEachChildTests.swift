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
    private let keys = [Prefs.lastBottleKey, Prefs.lastBottlesKey, Prefs.unitKey]
    private var saved: [String: Any] = [:]

    override func setUpWithError() throws {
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
    }

    private func bottle(_ ounces: Double, for baby: Baby, hoursAgo: Double = 1) throws {
        var draft = EntryDraft(kind: .bottle, startedAt: now.addingTimeInterval(-hoursAgo * 3600))
        draft.amountML = ounces * ounce
        try logbook.add(draft, to: baby, in: context)
    }
    private func next(_ baby: Baby) -> String { VolumeUnit.ounces.format(ml: logbook.bottleML(for: baby, now: now, in: context)) }

    func testAToddlersBottleIsNotOnTheNewbornsButtons() throws {
        try bottle(2, for: newborn)
        Prefs.rememberBottle(ml: 2 * ounce, for: newborn.id)
        try bottle(8, for: toddler)
        Prefs.rememberBottle(ml: 8 * ounce, for: toddler.id)
        XCTAssertEqual([next(newborn), next(toddler)], ["2 oz", "8 oz"])
        XCTAssertEqual(ControlState.load(logbook: logbook, context: context).bottleValue, "Olivia · 2 oz")
        XCTAssertEqual(logbook.watchStatus(for: newborn, in: context)["bottleTitle"] as? String, "2 oz")
        XCTAssertEqual(logbook.watchStatus(for: toddler, in: context)["bottleTitle"] as? String, "8 oz")
    }

    /// After the update there is one amount, from whichever of them had the last bottle.
    func testUntilThereIsOneOfHersItIsWhatHerLogSays() throws {
        Prefs.defaults.set(8 * ounce, forKey: Prefs.lastBottleKey)
        XCTAssertEqual(next(newborn), "2 oz", "the guide's at four days")
        XCTAssertEqual(next(toddler), "3 oz", "the guide has none at two years")
        try bottle(2.5, for: newborn, hoursAgo: 5)
        try bottle(1.5, for: newborn, hoursAgo: 2)
        try bottle(7, for: toddler, hoursAgo: 1)
        XCTAssertEqual([next(newborn), next(toddler)], ["1.5 oz", "7 oz"])
    }

    /// A button drawn by 1.1.1 carries neither a child nor an amount.
    func testAnOldWidgetButtonLogsWhatHersWouldShow() throws {
        Prefs.rememberBottle(ml: 2 * ounce, for: newborn.id)
        Prefs.rememberBottle(ml: 8 * ounce, for: toddler.id)
        logFromWidget(EntryDraft(kind: .bottle), logbook: logbook)
        XCTAssertEqual(logbook.lastFeed(for: newborn, in: context)?.amountML ?? 0, 2 * ounce, accuracy: 0.001)
        XCTAssertNil(logbook.lastFeed(for: toddler, in: context))
    }

    func testAWatchTapWithoutAnAmountToo() async throws {
        Prefs.rememberBottle(ml: 2 * ounce, for: newborn.id)
        Prefs.rememberBottle(ml: 8 * ounce, for: toddler.id)
        let reply = try await WatchBridge.shared.perform("bottle", babyID: try XCTUnwrap(newborn.id), logbook: logbook)
        XCTAssertEqual(reply, "Logged 2 oz")
    }

    func testWithOneChildItIsThePhonesAsBefore() throws {
        context.delete(toddler)
        try context.save()
        XCTAssertEqual(next(newborn), "3 oz")
        Prefs.defaults.set(4 * ounce, forKey: Prefs.lastBottleKey)   // from 1.1.1, or the first start
        try bottle(2, for: newborn)                                 // her partner's
        XCTAssertEqual(next(newborn), "4 oz")
        Prefs.rememberBottle(ml: 5 * ounce, for: newborn.id)
        XCTAssertEqual(next(newborn), "5 oz")
        XCTAssertEqual(Prefs.lastBottleML, 5 * ounce, "where 1.1.1 looks")
    }

    func testTheWidgetsAreDrawnAgain() {
        Prefs.rememberBottle(ml: 2 * ounce, for: newborn.id)
        let before = WidgetSettings.Shown()
        Prefs.rememberBottle(ml: 2 * ounce, for: toddler.id)
        XCTAssertNotEqual(WidgetSettings.Shown(), before)
    }
}
