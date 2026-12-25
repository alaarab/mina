import CoreData
import XCTest
@testable import Mina

/// `YearOfEntriesUITests` opens Mina on this log.
final class FiveThousandEntriesTests: XCTestCase {
    func testItHasFiveThousandEntriesAndTheSameDayAsTheShortOne() async throws {
        let now = Date(timeIntervalSince1970: 1_780_000_020)
        func entries(_ days: Int) -> [Phone111.Row] { Phone111(days: days, now: now).entries(photo: (Data([1]), Data([2]))) }
        func times(_ rows: [Phone111.Row]) -> [String] {
            rows.compactMap { row in (row["startedAt"] as? Date).map { "\(row["kindRaw"] ?? "") \($0.timeIntervalSince1970) \(row["amountML"] ?? 0)" } }.sorted()
        }
        let long = entries(310), short = entries(6), weekAgo = now.addingTimeInterval(-6 * 86_400)
        XCTAssertEqual(long.count, 5000, accuracy: 25)
        XCTAssertEqual(short.count, 102, "what `UpdateFrom111UITests` reads")
        XCTAssertEqual(times(long.filter { ($0["startedAt"] as? Date ?? now) >= weekAgo }), times(short))
        XCTAssertEqual(long.filter { $0["photoThumb"] != nil }.count, 31)
        let oldest = try XCTUnwrap(long.compactMap { $0["startedAt"] as? Date }.min())
        XCTAssertEqual(now.timeIntervalSince(oldest) / 86_400, 310, accuracy: 1, "nothing from before she was born, 312 days ago")
    }
}
