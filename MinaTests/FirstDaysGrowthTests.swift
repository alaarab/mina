import Foundation
import XCTest
@testable import Mina

/// The first two weeks, against the percentiles WHO prints for each day of them.
final class FirstDaysGrowthTests: XCTestCase {
    /// P3, P15, P50, P85 and P97 of the day-by-day girls' table, in kg.
    /// https://www.who.int/docs/default-source/child-growth/child-growth-standards/indicators/weight-for-age/expanded-tables/wfa-girls-percentiles-expanded-tables.xlsx
    private let printed: [[Double]] = [
        [2.440, 2.779, 3.232, 3.729, 4.166], [2.398, 2.737, 3.196, 3.704, 4.155], [2.408, 2.748, 3.210, 3.723, 4.181],
        [2.424, 2.766, 3.232, 3.749, 4.212], [2.443, 2.787, 3.256, 3.778, 4.245], [2.464, 2.810, 3.282, 3.808, 4.279],
        [2.487, 2.835, 3.310, 3.840, 4.315], [2.510, 2.861, 3.339, 3.873, 4.352], [2.535, 2.888, 3.369, 3.906, 4.389],
        [2.561, 2.915, 3.400, 3.941, 4.428], [2.587, 2.944, 3.431, 3.977, 4.467], [2.615, 2.974, 3.464, 4.014, 4.508],
        [2.643, 3.004, 3.498, 4.052, 4.550], [2.672, 3.036, 3.533, 4.091, 4.593], [2.702, 3.068, 3.569, 4.131, 4.637],
    ]

    private func percentile(_ kg: Double, day: Int) throws -> Double {
        try XCTUnwrap(GrowthStandards.percentile(value: kg, ageDays: day, ageMonths: Double(day) / 30.4375, kind: .weight))
    }

    /// On day 2 an average girl was at the 45th.
    func testEveryDayIsTheOneWHOPrints() throws {
        for (day, row) in printed.enumerated() {
            for (kg, mark) in zip(row, [3.0, 15.0, 50.0, 85.0, 97.0]) {
                XCTAssertEqual(try percentile(kg, day: day), mark, accuracy: 0.1, "\(kg) kg on day \(day)")
            }
        }
    }

    /// WHO's average girl is lighter on days 1 and 2 than she was at birth, so the
    /// same weight must not stand lower there.
    func testTheAverageGirlLosesWeightFirst() throws {
        XCTAssertGreaterThan(try percentile(3.2322, day: 1), 52)
        XCTAssertGreaterThan(try percentile(3.2322, day: 2), 51)
        XCTAssertLessThan(try percentile(3.2322, day: 4), 50)
    }
}
