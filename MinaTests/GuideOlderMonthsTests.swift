import Foundation
import XCTest
@testable import Mina

/// The Guide from 4 months to 3 years, where it said something else than the AAP's or
/// the CDC's page about the same thing, or left out what the page asks of parents.
/// The quotes and the pages are next to the lines, in `Guidance`.
final class GuideOlderMonthsTests: XCTestCase {
    private func text(_ lines: KeyPath<GuideStage, [String]>, _ id: String) throws -> String {
        try XCTUnwrap(Guidance.stages.first { $0.id == id }, id)[keyPath: lines].joined(separator: "\n")
    }

    // MARK: 4 and 5 months

    /// The line about vitamin D ended with her third month. The AAP's goes on to her first birthday.
    func testVitaminDGoesOnToHerFirstBirthday() throws {
        for id in ["month-4", "months-6-8", "months-9-11"] {
            XCTAssertTrue(try text(\.feeding, id).contains("Vitamin D: 400 IU a day until she's 1"), id)
            XCTAssertTrue(try text(\.feeding, id).contains("27 oz (800 ml) of formula"), id)
        }
        XCTAssertTrue(try text(\.feeding, "month-3").contains("Vitamin D goes on as before, until she's 1"))
    }

    /// The AAP's own pages differ on when, so it is a question, without a dose.
    func testIronIsAskedAboutAtFourMonths() throws {
        let checkups = try text(\.checkups, "month-4")
        XCTAssertTrue(checkups.contains("If she nurses, even in part, ask then about iron drops"))
        XCTAssertFalse(checkups.contains("mg"))
    }

    /// Hepatitis B is in the round at 2 months, and not in the one at 4.
    func testTheFourMonthVaccinesAreNamed() throws {
        let checkups = try text(\.checkups, "month-4")
        XCTAssertFalse(checkups.contains("second round of the 2-month vaccines"))
        for vaccine in ["rotavirus", "DTaP", "Hib", "pneumococcal", "polio"] { XCTAssertTrue(checkups.contains(vaccine), vaccine) }
        XCTAssertFalse(checkups.localizedCaseInsensitiveContains("hepatitis"))
    }

    /// No page of either has a "regression", or hours awake by age.
    func testSleepAtFourMonthsSaysWhatIsKnown() throws {
        let stage = try XCTUnwrap(Guidance.stages.first { $0.id == "month-4" })
        XCTAssertFalse((stage.sleep + [stage.headline]).contains { $0.contains("regression") })
        XCTAssertTrue(try text(\.sleep, "month-4").contains("Mina's own estimate"))
    }
}
