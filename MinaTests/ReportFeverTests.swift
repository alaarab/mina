import XCTest
@testable import Mina

/// What a medicine she gets every day pushes off the page for the doctor.
final class ReportFeverTests: XCTestCase {
    private let calendar = Calendar.current
    private let today = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_780_000_000))

    private func at(_ day: Int, _ hour: Int) -> Date {
        calendar.date(bySettingHour: hour, minute: 0, second: 0, of: calendar.date(byAdding: .day, value: day, to: today)!)!
    }

    /// Three doses of something every day are twenty lines in a week. The fever
    /// of last week, and the antibiotic for it, were in "and 24 earlier, in Mina".
    func testLastWeeksFeverStaysOnThePage() throws {
        let doses = (-14 ... -1).flatMap { day in [8, 14, 20].map { looseEntry(.medicine, at: at(day, $0)) { $0.label = $0.startedAt == self.at(day, 14) ? "Vitamin D · 400 IU" : "Famotidine · 0.5 ml" } } }
        let ill = [looseEntry(.temperature, at: at(-10, 3)) { $0.temperatureC = 39.6 }, looseEntry(.medicine, at: at(-10, 12)) { $0.label = "Amoxicillin · 5 ml" }]
        let lines = try XCTUnwrap(report(doses + ill).sections.first { $0.title.hasPrefix("Medicine") }).lines
        XCTAssertEqual(lines.count, 21)
        XCTAssertEqual(lines.filter { $0.contains("Temperature · ") }.count, 1, "\(lines)")
        XCTAssertTrue(lines[lines.count - 3].contains("Amoxicillin"), "\(lines)")
        XCTAssertEqual(lines.last, "and 24 more, in Mina", "some are between these")
    }

    func testTheOnlyTylenolAfterAVitaminDoseStaysOnThePage() throws {
        let combined = looseEntry(.medicine, at: at(-10, 8)) { $0.label = "Vitamin D · 400 IU and Tylenol" }
        let vitamins = (-9...0).map { day in looseEntry(.medicine, at: at(day, 8)) { $0.label = "Vitamin D · 400 IU" } }
        let normal = (-9...0).map { day in looseEntry(.temperature, at: at(day, 9)) { $0.temperatureC = 36.8 } }
        let lines = try XCTUnwrap(report(vitamins + normal + [combined]).sections.first { $0.title.hasPrefix("Medicine") }).lines
        XCTAssertEqual(lines.filter { $0.contains("Tylenol") }.count, 1)
        XCTAssertEqual(lines.count, 21)
    }

    func testNormalReadingsLeaveRoomForTheFeverAndAntibiotic() throws {
        let normal = (0..<20).map { hour in looseEntry(.temperature, at: at(-1, hour)) { $0.temperatureC = 36.8 } }
        let fever = looseEntry(.temperature, at: at(-2, 3)) { $0.temperatureC = 39.6 }
        let dose = looseEntry(.medicine, at: at(-2, 12)) { $0.label = "Amoxicillin" }
        let lines = try XCTUnwrap(report(normal + [fever, dose]).sections.first { $0.title.hasPrefix("Medicine") }).lines
        XCTAssertEqual(lines.count, 21)
        XCTAssertTrue(lines.contains { $0.contains(Measure.temperature(celsius: 39.6)) })
        XCTAssertTrue(lines.contains { $0.contains("Amoxicillin") })
        XCTAssertEqual(lines.last, "and 2 more, in Mina")
    }

    func testOnlyFeverOnTheDisplayedScaleDisplacesANewerReading() throws {
        let previous = Prefs.defaults.string(forKey: Prefs.bodyUnitKey)
        defer { Prefs.defaults.set(previous, forKey: Prefs.bodyUnitKey) }
        let normal = (0..<20).map { hour in looseEntry(.temperature, at: at(-1, hour)) { $0.temperatureC = 36.8 } }
        let boundary = looseEntry(.temperature, at: at(-2, 3)) { $0.temperatureC = 37.95 }
        let fever = looseEntry(.temperature, at: at(-3, 3)) { $0.temperatureC = 39 }
        for unit in BodyUnit.allCases {
            Prefs.defaults.set(unit.rawValue, forKey: Prefs.bodyUnitKey)
            XCTAssertEqual(PartnerAlerts.mustBeTold(boundary), !unit.isImperial)
            XCTAssertEqual(DailyIdea.hasRoom(isAlarmWaiting: false, feedDue: nil, goals: [], entries: [boundary], now: at(-2, 4)), unit.isImperial)
            let lines = try XCTUnwrap(report(normal + [boundary, fever]).sections.first { $0.title.hasPrefix("Medicine") }).lines
            XCTAssertTrue(lines.contains { $0.contains(Measure.temperature(celsius: 39)) })
            XCTAssertEqual(lines.contains { $0.contains(Measure.temperature(celsius: 37.95)) }, !unit.isImperial)
        }
    }

    private func report(_ entries: [LogEntry]) -> ReportContent {
        ReportContent(babyName: "Mina", birthDate: nil, age: "", stats: [], entries: entries.sorted { $0.startedAt! > $1.startedAt! }, growth: [], milestones: [], unit: .milliliters, calendar: calendar)
    }
}
