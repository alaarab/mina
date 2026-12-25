import XCTest
@testable import Mina

/// What the Guide says to keep from her for now, at the ages it is for.
final class GuideFoodsTests: XCTestCase {
    func testTheGuideHasItWhereSolidsBegin() throws {
        for id in ["month-4", "months-6-8", "months-9-11"] {
            let lines = Guidance.notYet(try XCTUnwrap(Guidance.stages.first { $0.id == id }))
            XCTAssertEqual(lines, [Guidance.honey, Guidance.cowsMilk, Guidance.juice, Guidance.water, Guidance.chokingFoods, Guidance.cerealInABottle], id)
        }
        XCTAssertEqual(Guidance.notYet(try XCTUnwrap(Guidance.stages.first { $0.id == "months-12-17" })), [Guidance.chokingFoods])
        XCTAssertEqual(Guidance.notYet(Guidance.stages[0]), [])
        XCTAssertTrue(Guidance.everyday.contains { $0.contains("no honey or cow's milk") }, "before solids, in Everyday")
        for page in ["Starting-Solid-Foods.aspx", "Botulism.aspx", "Swallowed+Harmless+Substance", "Why-Formula-Instead-of-Cows-Milk.aspx", "Choking-Prevention.aspx"] {
            XCTAssertTrue(Guidance.sources.contains { $0.url.hasSuffix(page) }, page)
        }
    }

    /// It is about the food, never about who gave it.
    func testNobodyIsScolded() {
        for line in [Guidance.honey, Guidance.afterHoney, Guidance.cowsMilk, Guidance.juice, Guidance.water, Guidance.chokingFoods, Guidance.cerealInABottle] {
            for word in ["you should", "shouldn't have", "must", "wrong", "mistake", "never"] { XCTAssertFalse(line.lowercased().contains(word), "\(word): \(line)") }
        }
        XCTAssertTrue(Guidance.afterHoney.contains("don't panic"))
    }
}
