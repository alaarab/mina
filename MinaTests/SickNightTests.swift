import CoreData
import XCTest
@testable import Mina

/// A sick baby at night, from the thermometer to the medicine to the other
/// parent's phone: what each says has to be what the Guide says for her age.
final class SickNightTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let now = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!

    override func setUp() { logbook = Logbook(persistence: PersistenceController(inMemory: true)) }
    override func tearDown() { logbook = nil }

    private func born(days: Int) -> Date { Calendar.current.date(byAdding: .day, value: -days, to: now)! }
    private func advice(_ reading: Double, days: Int?) -> String? { TemperatureAdvice.text(typed: reading, birthDate: days.map(born), on: now) }

    // MARK: The reading

    /// Tylenol hides a newborn's fever from the doctor she has to see. The Guide said so, the sheet didn't.
    func testAFeverUnderThreeMonthsSaysTheWholeLine() throws {
        for days in [0, 5, 60, 88, nil] {
            for reading in [100.4, 103, 38, 39.5] {
                XCTAssertEqual(advice(reading, days: days), Guidance.feverUnderThreeMonths, "\(reading), \(days ?? -1)")
            }
        }
        XCTAssertTrue(Guidance.callTheDoctor.contains(Guidance.feverUnderThreeMonths))
        XCTAssertTrue(Guidance.feverUnderThreeMonths.contains("Don't give her fever medicine before she's been seen."))
    }

    /// 103 °F at five months read: "under 3 months old is a call to the doctor". So hers isn't?
    func testAFeverLaterOnIsNotToldAboutSomebodyYounger() {
        for days in [95, 150, 200, 400, 900] {
            XCTAssertEqual(advice(103, days: days), "Call her pediatrician about a fever.", "\(days) days")
            XCTAssertNil(advice(99.5, days: days))
            XCTAssertNil(advice(96, days: days))
        }
    }

    /// The Guide's line about a newborn who is too cold was only in the Guide.
    func testALowReadingInHerFirstMonthSaysWhatTheGuideSays() throws {
        let line = try XCTUnwrap(Emergencies.topics.first { $0.id == "newborn" }?.groups.first { $0.step == .pediatrician }?.lines.first { $0.text.contains("below 96.8°F") })
        for reading in [96.7, 95, 35.9, 34] {
            for days in [3, 30, nil] {
                let text = try XCTUnwrap(advice(reading, days: days), "\(reading)")
                XCTAssertEqual(text, "In her first month, call her pediatrician or get care now if her rectal temperature is below 96.8°F (36.0°C) and doesn't come up with warming.")
                XCTAssertTrue(text.hasSuffix(String(line.text.dropFirst())))
            }
            XCTAssertNil(advice(reading, days: 40))
        }
        for reading in [96.8, 36, 98.6, 37, 9, 0] { XCTAssertNil(advice(reading, days: 3), "\(reading)") }
    }

    // MARK: The medicine

    func testFeverMedicineBeforeThreeMonthsSaysToHaveHerSeenFirst() {
        for name in ["Tylenol", "infant acetaminophen", "Motrin"] {
            XCTAssertEqual(MedicineName.beforeSheIsSeen(name, birthDate: born(days: 40), on: now), Guidance.feverUnderThreeMonths, name)
            XCTAssertEqual(MedicineName.beforeSheIsSeen(name, birthDate: nil, on: now), Guidance.feverUnderThreeMonths, name)
            XCTAssertNil(MedicineName.beforeSheIsSeen(name, birthDate: born(days: 120), on: now), name)
        }
        for name in ["", "Vitamin D", "Tyl"] { XCTAssertNil(MedicineName.beforeSheIsSeen(name, birthDate: born(days: 40), on: now), name) }
    }
}
