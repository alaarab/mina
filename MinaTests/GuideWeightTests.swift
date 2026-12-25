import XCTest
@testable import Mina

/// The Guide's lines on a newborn's weight, as the AAP's pages have them.
final class GuideWeightTests: XCTestCase {
    func testHowMuchSheMayLose() {
        XCTAssertTrue(Guidance.stages[0].growth.joined().contains("8–10%"))
        XCTAssertTrue(Guidance.stages.first { $0.id == "weeks-3-4" }!.watchFor.contains("Still under her birth weight."))
        XCTAssertTrue(Guidance.sources.contains { $0.url.hasSuffix("Warning-Signs-of-Breastfeeding-Problems.aspx") })
    }
}
