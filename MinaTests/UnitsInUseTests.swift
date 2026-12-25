import CoreData
import XCTest
@testable import Mina

/// What a parent reads in their own unit, beside a partner who uses the other one.
final class UnitsInUseTests: XCTestCase {
    private let keys = [Prefs.unitKey, Prefs.bodyUnitKey, Prefs.deviceIDKey, Prefs.lastBottleKey, Prefs.guessedUnitsKey, LogUnits.logSeenKey]
    private let now = Date(timeIntervalSince1970: 1_780_000_000)
    /// The app's own looks at the units after every save, by today's date: months after
    /// `now`, by which time they are settled anyway.
    private let hook = Logbook.anyEntryLogged

    override func setUp() {
        Logbook.anyEntryLogged = nil
        keys.forEach { Prefs.defaults.removeObject(forKey: $0) }
    }
    override func tearDown() {
        keys.forEach { Prefs.defaults.removeObject(forKey: $0) }
        Logbook.anyEntryLogged = hook
    }

    /// A new phone in Berlin, 120 ml and 3.45 kg typed on it, and only then the other
    /// parent's ounces and pounds come in: the next "120" was one of ounces.
    func testUnitsTypedOnThisPhoneStayWhenThePartnersComeIn() throws {
        let logbook = Logbook(persistence: PersistenceController(inMemory: true)), context = logbook.persistence.container.viewContext
        let baby = try logbook.createBaby(name: "Mina", birthDate: now, in: context)
        Prefs.startUnits(newInstall: true, locale: Locale(identifier: "de_DE"))
        func log(_ ml: Double, _ grams: Double, on phone: String) throws {
            var bottle = EntryDraft(kind: .bottle, startedAt: now), weight = EntryDraft(kind: .growth, startedAt: now)
            (bottle.amountML, weight.weightGrams) = (ml, grams)
            for draft in [bottle, weight] { try logbook.add(draft, to: baby, in: context).deviceID = phone }
            try context.save()
            LogUnits.match(baby, in: context, now: now.addingTimeInterval(3600))
        }
        try log(120, 3450, on: Prefs.deviceID)
        try log(4 * VolumeUnit.millilitersPerOunce, 122 * Measure.gramsPerOunce, on: "kims-phone")
        try log(5 * VolumeUnit.millilitersPerOunce, 123 * Measure.gramsPerOunce, on: "kims-phone")
        XCTAssertEqual(Prefs.unit, .milliliters)
        XCTAssertEqual(Prefs.bodyUnit, .metric)
    }

    /// 100.5 °F on the other phone is 38.055… °C, and 38.1 in the list here: also in the editor.
    func testATemperatureOpensAsItReadsInTheList() {
        let stored = Measure.celsius(fromDisplay: 100.5, unit: .imperial)
        XCTAssertEqual(Measure.temperature(celsius: stored, unit: .metric), "38.1 °C")
        XCTAssertEqual(EntryInput.reading(celsius: stored, imperial: false), 38.1)
    }
}
