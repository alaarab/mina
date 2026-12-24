import CoreData
import XCTest
@testable import Mina

/// Percentiles against the numbers WHO prints in its weekly girls' tables.
final class GrowthPercentileTests: XCTestCase {
    private var zoned: Calendar {
        var result = Calendar(identifier: .gregorian)
        result.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return result
    }

    private func percentile(_ value: Double, day: Int, _ kind: GrowthStandards.MeasureKind) throws -> Double {
        try XCTUnwrap(GrowthStandards.percentile(value: value, ageDays: day, ageMonths: Double(day) / 30.4375, kind: kind))
    }

    /// The M column.
    func testPublishedMediansAreThe50th() throws {
        let medians: [(week: Int, weight: Double, length: Double, head: Double)] = [
            (0, 3.2322, 49.1477, 33.8787), (1, 3.3388, 50.3298, 34.5529), (2, 3.5693, 51.5120, 35.2272),
            (6, 4.5793, 55.0642, 37.2711), (13, 5.8393, 59.7773, 39.5210),
        ]
        for row in medians {
            XCTAssertEqual(try percentile(row.weight, day: row.week * 7, .weight), 50, accuracy: 0.01, "week \(row.week)")
            XCTAssertEqual(try percentile(row.length, day: row.week * 7, .length), 50, accuracy: 0.01, "week \(row.week)")
            XCTAssertEqual(try percentile(row.head, day: row.week * 7, .head), 50, accuracy: 0.01, "week \(row.week)")
        }
    }

    /// The −2, −1, +1 and +2 SD columns, which WHO rounds to a tenth: a value
    /// just under the printed one is below that percentile and one just over is above.
    func testPublishedSpreadIsWhereItIsPrinted() throws {
        let marks = [2.275, 15.866, 84.134, 97.725]
        let printed: [(week: Int, kind: GrowthStandards.MeasureKind, values: [Double])] = [
            (1, .weight, [2.5, 2.9, 3.9, 4.4]), (2, .weight, [2.7, 3.1, 4.1, 4.7]), (6, .weight, [3.5, 4.0, 5.2, 6.0]), (13, .weight, [4.5, 5.1, 6.6, 7.5]),
            (1, .length, [46.6, 48.4, 52.2, 54.1]), (6, .length, [51.1, 53.1, 57.1, 59.0]), (13, .length, [55.6, 57.7, 61.9, 64.0]),
            (1, .head, [32.2, 33.4, 35.7, 36.9]), (6, .head, [34.9, 36.1, 38.5, 39.6]), (13, .head, [37.0, 38.3, 40.8, 42.0]),
        ]
        for row in printed {
            for (value, mark) in zip(row.values, marks) {
                XCTAssertLessThan(try percentile(value - 0.051, day: row.week * 7, row.kind), mark, "\(row.kind) \(value), week \(row.week)")
                XCTAssertGreaterThan(try percentile(value + 0.051, day: row.week * 7, row.kind), mark, "\(row.kind) \(value), week \(row.week)")
            }
        }
    }

    /// Whatever her birthday, the same weight loses ground evenly from day to
    /// day while the weekly table hands over to the monthly one.
    func testNoJumpWhereWeeksBecomeMonths() throws {
        let persistence = PersistenceController(inMemory: true)
        let logbook = Logbook(persistence: persistence)
        let context = persistence.container.viewContext
        for month in 1...12 {
            let birth = try XCTUnwrap(zoned.date(from: DateComponents(year: 2026, month: month, day: 1)))
            let baby = try logbook.createBaby(name: "Test", birthDate: birth, in: context)
            let daily = try (80...130).map { day -> Double in
                var draft = EntryDraft(kind: .growth, startedAt: try XCTUnwrap(zoned.date(byAdding: .day, value: day, to: birth)))
                draft.weightGrams = 6000
                let entry = try logbook.add(draft, to: baby, in: context, save: false)
                return try XCTUnwrap(GrowthStandards.results(for: entry, birthDate: birth, calendar: zoned).first).percentile
            }
            // Going straight from week 13 to the calendar month makes the 91st day's anything from 0.3 to 3.3.
            for (step, day) in zip(zip(daily, daily.dropFirst()).map({ $0 - $1 }), 80...) {
                XCTAssertGreaterThan(step, 0.4, "born in month \(month), day \(day)")
                XCTAssertLessThan(step, 1.2, "born in month \(month), day \(day)")
            }
        }
    }

    func testTheMonthlyTablesStillHoldFromFourMonths() throws {
        for (months, median) in [(4.0, 6.4237), (6, 7.297), (12, 8.9481), (24, 11.477)] {
            XCTAssertEqual(try XCTUnwrap(GrowthStandards.percentile(value: median, ageMonths: months, kind: .weight)), 50, accuracy: 0.01)
        }
    }
}
