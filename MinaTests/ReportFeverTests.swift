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

    private func report(_ entries: [LogEntry]) -> ReportContent {
        ReportContent(babyName: "Mina", birthDate: nil, age: "", stats: [], entries: entries.sorted { $0.startedAt! > $1.startedAt! }, growth: [], milestones: [], unit: .milliliters, calendar: calendar)
    }
}
