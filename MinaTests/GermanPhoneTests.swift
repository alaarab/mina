import CoreData
import XCTest
@testable import Mina

/// What a phone in Germany changes: a comma on the decimal pad, milliliters,
/// kilograms and °C, and weeks from Monday. `GermanPhoneUITests` does it on screen.
final class GermanPhoneTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "de_DE")
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        calendar.firstWeekday = 2
        return calendar
    }()

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: .now.addingTimeInterval(-30 * 86_400), in: context)
    }
    override func tearDown() { (logbook, baby) = (nil, nil) }

    /// Key by key, over the number the field opened with.
    private func type(_ keys: String, over shown: String) -> Double {
        var field = (text: shown, value: EntryInput.number(shown) ?? 0)
        for length in stride(from: shown.count - 1, through: 0, by: -1) { field = EntryInput.typed(String(shown.prefix(length)), replacing: field.text) }
        for key in keys {
            field = EntryInput.typed(field.text + String(key), replacing: field.text)
            // The field shows a number again only if it stands for another one.
            XCTAssertEqual(EntryInput.number(field.text), field.value, "\(field.text) of \(keys)")
        }
        XCTAssertEqual(field.text, keys)
        return field.value
    }

    func testWhatIsTypedWithACommaIsSavedShownAndOpened() throws {
        let ml = type("87,5", over: "90"), kilograms = type("4,35", over: ""), celsius = type("37,4", over: "37")
        XCTAssertNil(Quantity.milk(.milliliters).problem(ml))
        XCTAssertNil(Quantity.kilograms.problem(kilograms))
        XCTAssertNil(Quantity.temperature(.metric).problem(celsius))

        var bottle = EntryDraft(kind: .bottle, startedAt: .now)
        bottle.amountML = VolumeUnit.milliliters.milliliters(fromDisplay: ml)
        var scale = GrowthInput(unit: .metric)
        scale.fields.kilograms = kilograms
        var growth = EntryDraft(kind: .growth, startedAt: .now)
        growth.weightGrams = scale.grams
        var temperature = EntryDraft(kind: .temperature, startedAt: .now)
        temperature.temperatureC = Measure.celsius(fromDisplay: EntryInput.tenths(celsius), unit: .metric)
        let saved = try [bottle, growth, temperature].map { try logbook.add($0, to: baby, in: context) }

        XCTAssertEqual(saved[0].title(unit: .milliliters), "Bottle · 88 ml")
        XCTAssertEqual(EntryInput.text(VolumeUnit.milliliters.display(ml: EntryDraft(entry: saved[0]).amountML)), "87.5")
        XCTAssertEqual(Measure.weight(grams: saved[1].weightGrams, unit: .metric), "4.35 kg")
        XCTAssertEqual(EntryInput.text(GrowthInput(grams: saved[1].weightGrams, unit: .metric).fields.kilograms), "4.35")
        XCTAssertEqual(Measure.temperature(celsius: saved[2].temperatureC, unit: .metric), "37.4 °C")
        XCTAssertEqual(EntryInput.text(EntryInput.reading(celsius: saved[2].temperatureC, imperial: false)), "37.4")
    }

    func testTheMonthBeginsItsWeeksOnMonday() throws {
        // 1 September 2026 is a Tuesday.
        let september = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: 1)))
        let cells = MonthGrid.cells(for: september, calendar: calendar)
        XCTAssertNil(cells[0])
        XCTAssertEqual(cells[1], september)
        for week in stride(from: 0, to: cells.count, by: 7) {
            if let first = cells[week] { XCTAssertEqual(calendar.component(.weekday, from: first), 2) }
        }
        let letters = calendar.veryShortStandaloneWeekdaySymbols
        XCTAssertEqual(MonthGrid.weekdaySymbols(calendar: calendar), Array(letters[1...] + letters[..<1]))
    }

    /// It says "On Sundays", so it doesn't move with the start of the week.
    func testTheDigestStaysOnSundayEvening() throws {
        let wednesday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: 2, hour: 12)))
        XCTAssertEqual(WeeklyDigest.nextFireDate(after: wednesday, calendar: calendar), calendar.date(from: DateComponents(year: 2026, month: 9, day: 6, hour: 19)))
    }
}
