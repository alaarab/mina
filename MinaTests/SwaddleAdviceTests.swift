import XCTest
@testable import Mina

/// Ticked that she rolls: swaddling stops now.
final class SwaddleAdviceTests: XCTestCase {
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 15, hour: 12))!
    private func born(_ months: Int, _ days: Int = 0) -> Date { Calendar.current.date(byAdding: DateComponents(month: -months, day: -days), to: now)! }

    /// As the two screens label them. Their words stay as they are: the dates parents saved hang on them.
    private var labels: [String] { Guidance.stages.flatMap(\.milestones) + Development.checklists.flatMap { list in list.milestones.flatMap { $0.items.map(list.label) } } }

    func testBothListsWithRollingHaveIt() {
        let rolling = labels.filter { SwaddleAdvice.line(under: $0, isTicked: true, birthDate: born(4), on: now) != nil }
        XCTAssertEqual(rolling, ["Rolls tummy to back, grabs and holds toys, babbles, laughs, may push down with her legs when held standing.", "By 6 months: rolls from her tummy to her back."])
        for label in rolling { XCTAssertEqual(SwaddleAdvice.line(under: label, isTicked: true, birthDate: born(4), on: now), Guidance.noMoreSwaddling) }
    }

    func testItsSourceIsInTheList() {
        XCTAssertTrue(Guidance.sources.contains { $0.url.hasSuffix("Swaddling-Is-it-Safe.aspx") })
    }

    func testOnlyOnceItIsTicked() {
        for label in labels { XCTAssertNil(SwaddleAdvice.line(under: label, isTicked: false, birthDate: born(4), on: now), label) }
    }

    /// Filled in for the baby book at ten months, or years later.
    func testNotOnceSheIsLongPastIt() {
        let label = "By 6 months: rolls from her tummy to her back."
        XCTAssertNotNil(SwaddleAdvice.line(under: label, isTicked: true, birthDate: born(2), on: now), "some roll early")
        XCTAssertNotNil(SwaddleAdvice.line(under: label, isTicked: true, birthDate: born(8, 27), on: now))
        XCTAssertNil(SwaddleAdvice.line(under: label, isTicked: true, birthDate: born(9), on: now))
        XCTAssertNil(SwaddleAdvice.line(under: label, isTicked: true, birthDate: born(30), on: now))
        XCTAssertNotNil(SwaddleAdvice.line(under: label, isTicked: true, birthDate: nil, on: now), "her age isn't known")
    }
}
