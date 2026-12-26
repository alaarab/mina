import CoreData
import XCTest
@testable import Mina

/// A new install starts in its region's units; nobody already using Mina may see theirs move.
final class FirstUnitsTests: XCTestCase {
    private let keys = [Prefs.unitKey, Prefs.bodyUnitKey, Prefs.deviceIDKey, Prefs.lastBottleKey, Prefs.guessedUnitsKey, LogUnits.logSeenKey]
    private var saved: [String: Any] = [:]
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let now = Date(timeIntervalSince1970: 1_780_000_000)
    private let germany = Locale(identifier: "de_DE"), america = Locale(identifier: "en_US")

    override func setUp() {
        saved = [:]
        for key in keys { saved[key] = Prefs.defaults.object(forKey: key) }
        clear()
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
    }

    override func tearDown() {
        logbook = nil
        clear()
        for (key, value) in saved { Prefs.defaults.set(value, forKey: key) }
    }

    private func clear() { for key in keys { Prefs.defaults.removeObject(forKey: key) } }

    private func check(_ volume: VolumeUnit, _ body: BodyUnit, _ message: String = "", line: UInt = #line) {
        XCTAssertEqual(Prefs.unit, volume, message, line: line)
        XCTAssertEqual(Prefs.bodyUnit, body, message, line: line)
    }

    // MARK: Regions

    func testRegions() {
        for region in ["US", "PR", "GU", "VI", "AS", "MP"] {
            XCTAssertTrue(Prefs.regionalUnits(Locale(identifier: "en_\(region)")) == (.ounces, .imperial), region)
        }
        for region in ["GB", "IE", "CA", "AU", "NZ", "DE", "FR", "MX", "IN", "JP", "BR"] {
            XCTAssertTrue(Prefs.regionalUnits(Locale(identifier: "en_\(region)")) == (.milliliters, .metric), region)
        }
        XCTAssertTrue(Prefs.regionalUnits(Locale(identifier: "es_US")) == (.ounces, .imperial), "the region, not the language")
    }

    func testANewInstallKeepsItsFirstUnitsWhenThePhoneMoves() {
        Prefs.startUnits(newInstall: true, locale: germany)
        check(.milliliters, .metric)
        XCTAssertEqual(Prefs.unit.format(ml: Prefs.lastBottleML), "90 ml", "not 89")
        Prefs.startUnits(newInstall: false, locale: america)
        Prefs.startUnits(newInstall: true, locale: america)   // a widget got here before the log's file was made
        check(.milliliters, .metric)
    }

    // MARK: Updating

    func testAnUpdateLeavesAParentOnTheOldDefaultAlone() {
        Prefs.startUnits(newInstall: false, locale: germany)
        check(.ounces, .imperial)
        XCTAssertNil(Prefs.defaults.object(forKey: Prefs.unitKey), "before the first unlock a saved choice reads as missing, and must not be written over")
        XCTAssertEqual(Prefs.unit.format(ml: Prefs.lastBottleML), "3 oz")
    }

    func testAPhoneThatLoggedBeforeIsNotNewEvenWithoutItsLog() {
        Prefs.defaults.set("a phone", forKey: Prefs.deviceIDKey)
        Prefs.startUnits(newInstall: true, locale: germany)
        check(.ounces, .imperial)
    }

    func testASavedChoiceStays() {
        Prefs.defaults.set(VolumeUnit.milliliters.rawValue, forKey: Prefs.unitKey)
        Prefs.startUnits(newInstall: true, locale: america)
        check(.milliliters, .imperial, "what 1.1.1 showed")
    }

    // MARK: Joining a log

    /// A baby that arrived from iCloud or an invite, with what other phones logged.
    private func arrive(_ drafts: EntryDraft..., in locale: Locale) throws -> Baby {
        let baby = try logbook.createBaby(name: "Test", birthDate: now, in: context)
        clear()
        Prefs.startUnits(newInstall: true, locale: locale)
        try receive(drafts, for: baby)
        return baby
    }

    private func receive(_ drafts: [EntryDraft], for baby: Baby) throws {
        for draft in drafts { try logbook.add(draft, to: baby, in: context, save: false).deviceID = "another phone" }
        try context.save()
        LogUnits.match(baby, in: context, now: now)
    }

    private func bottle(_ amount: Double, _ unit: VolumeUnit) -> EntryDraft {
        var draft = EntryDraft(kind: .bottle, startedAt: now)
        draft.amountML = unit.milliliters(fromDisplay: amount)
        return draft
    }

    private func weight(_ grams: Double) -> EntryDraft {
        var draft = EntryDraft(kind: .growth, startedAt: now)
        draft.weightGrams = grams
        return draft
    }

    private func temperature(_ value: Double, _ unit: BodyUnit) -> EntryDraft {
        var draft = EntryDraft(kind: .temperature, startedAt: now)
        draft.temperatureC = Measure.celsius(fromDisplay: value, unit: unit)
        return draft
    }

    /// Always on the old default in Berlin, then a new phone: still ounces and pounds.
    func testReinstallingKeepsTheUnitsTheLogWasTypedIn() throws {
        _ = try arrive(bottle(4, .ounces), bottle(4.5, .ounces), in: germany)
        check(.ounces, .imperial)
    }

    func testEachUnitFollowsItsOwnEntries() throws {
        _ = try arrive(bottle(120, .milliliters), bottle(95, .milliliters), bottle(3, .ounces), weight(116 * Measure.gramsPerOunce), in: america)
        check(.milliliters, .imperial, "bottles in ml, the scale still in pounds; one odd bottle doesn't decide")
        clear()
        _ = try arrive(weight(3.45 * 1000), temperature(37.8, .metric), in: america)
        check(.ounces, .metric)
        clear()
        _ = try arrive(temperature(99.1, .imperial), in: germany)
        check(.ounces, .imperial, "°F was the default together with ounces")
    }

    func testAmountsThatSayNothingLeaveTheRegionsUnits() throws {
        _ = try arrive(EntryDraft(kind: .diaper, startedAt: now), temperature(38, .metric), in: germany)
        check(.milliliters, .metric)
        clear()
        _ = try arrive(temperature(100.4, .imperial), bottle(120, .milliliters), bottle(4, .ounces), in: america)
        check(.ounces, .imperial)
    }

    /// iCloud brings the baby first and her entries over the next minutes.
    func testTheAmountsCanTrailTheBaby() throws {
        let baby = try arrive(in: germany)
        try receive([EntryDraft(kind: .diaper, startedAt: now)], for: baby)
        check(.milliliters, .metric)
        try receive([bottle(4, .ounces)], for: baby)
        check(.ounces, .imperial)
        try receive([weight(3450), weight(3500)], for: baby)
        check(.ounces, .metric, "the weights had their own say")
        XCTAssertNil(Prefs.defaults.object(forKey: Prefs.guessedUnitsKey))
        try receive([bottle(120, .milliliters), bottle(125, .milliliters)], for: baby)
        check(.ounces, .metric, "settled")
    }

    // MARK: Never under someone using them

    func testAnOpenEditKeepsOuncesWhenMoreBottlesSettleTheUnit() throws {
        let four = bottle(4, .ounces)
        let baby = try arrive(bottle(120, .milliliters), four, in: america)
        check(.ounces, .imperial)
        let entry = try XCTUnwrap(try context.fetch(LogEntry.request()).first { $0.amountML == four.amountML })
        let opened = EntryDraft(entry: entry)
        let volume = EntryInput.Volume(ml: opened.amountML)
        XCTAssertEqual(volume.shown, 4)
        let typed = 5.0
        try receive([bottle(90, .milliliters)], for: baby)
        check(.milliliters, .imperial)
        var edited = opened
        edited.amountML = volume.milliliters(typed)
        try logbook.update(entry, from: opened, to: edited, in: context)
        XCTAssertEqual(entry.amountML, 147.8675, accuracy: 0.000001)
    }

    func testANewLogKeepsItsUnitsWhenAPartnerTypesOthers() throws {
        Prefs.startUnits(newInstall: true, locale: germany)
        let baby = try logbook.createBaby(name: "Test", birthDate: now, in: context)
        try receive([bottle(4, .ounces)], for: baby)
        check(.milliliters, .metric)
    }

    func testUnitsAlreadyInUseStay() throws {
        let baby = try arrive(in: germany)
        try logbook.add(bottle(120, .milliliters), to: baby, in: context)
        try receive([bottle(4, .ounces), bottle(5, .ounces)], for: baby)
        XCTAssertEqual(Prefs.unit, .milliliters, "typed here first")
        clear()

        let second = try arrive(in: germany)
        Prefs.defaults.set(VolumeUnit.ounces.rawValue, forKey: Prefs.unitKey)
        try receive([weight(116 * Measure.gramsPerOunce)], for: second)
        try receive([bottle(120, .milliliters)], for: second)
        XCTAssertEqual(Prefs.unit, .ounces, "chosen in Settings")
        clear()

        let third = try arrive(in: germany)
        LogUnits.match(third, in: context, now: now.addingTimeInterval(2 * 86_400))
        try receive([bottle(4, .ounces)], for: third)
        check(.milliliters, .metric, "two days in, this is what they read")
    }
}
