import XCTest
@testable import Mina

/// Voice Control taps what a parent reads out, so the first name is what is on the screen.
final class VoiceControlNamesTests: XCTestCase {
    func testADayIsCalledByItsNumberFirst() throws {
        let day = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 4)))
        XCTAssertEqual(Spoken.names(of: day), ["4", day.formatted(.dateTime.month(.wide).day())])
    }
}
