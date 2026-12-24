import XCTest
@testable import Mina

/// Conditions in the sources that make the advice safe to follow half asleep.
final class DevelopmentCautionTests: XCTestCase {
    private func note(_ id: String) throws -> Development.Note { try XCTUnwrap(Development.notes.first { $0.id == id }) }

    /// Falling asleep with her on your chest is how this one goes wrong.
    func testLyingBackWithHerIsOnlyForAParentWhoIsAwake() throws {
        let ideas = Development.checklists.flatMap(\.ideas).filter { $0.contains("your chest") }
        XCTAssertEqual(ideas.count, 1)
        for idea in ideas {
            XCTAssertTrue(idea.contains("wide awake"), idea)
            XCTAssertTrue(idea.contains("on her back in her crib"), idea)
        }
    }

    /// "Under an hour while she's awake" reads as if a nap in the swing may last longer.
    func testTimeInASeatHasNoExceptionForSleep() {
        for idea in Development.checklists.flatMap(\.ideas) where idea.contains("swing") {
            XCTAssertFalse(idea.contains("awake"), idea)
        }
    }

    /// At 3 months and a day the screen shows what she does by 4 months.
    func testAMilestoneIsOnlyLateOnceSheReachesTheAge() {
        XCTAssertTrue(Development.ifNotYet.hasPrefix("If she reaches this age without"))
        XCTAssertTrue(Development.ifNotYet.contains("stops doing something she could"))
        XCTAssertTrue(Development.aboutMilestones.contains("born early, count from her due date"))
    }

    /// The buttons have to ring the numbers the words give.
    func testTheNumbersToTapAreTheNumbersInTheText() throws {
        let parents = try note("parents")
        XCTAssertEqual(parents.calls.count, 3)
        for call in parents.calls {
            let digits = String(call.url.drop { $0 != ":" }.dropFirst())
            XCTAssertTrue(["18338526262", "988"].contains(digits), call.url)
            XCTAssertTrue(parents.tryThis.filter(\.isNumber).contains(digits), call.url)
            XCTAssertNotNil(URL(string: call.url))
        }
        XCTAssertTrue(Development.notes.filter { $0.id != "parents" }.allSatisfy(\.calls.isEmpty))
    }

    func testANewFoodComesWithWhatToWatchFor() throws {
        let advice = try note("allergens").tryThis
        for caution in ["one new food at a time", "rash, vomiting or diarrhea", "stop that food", "Trouble breathing needs urgent medical help"] {
            XCTAssertTrue(advice.contains(caution), caution)
        }
        XCTAssertTrue(try note("tummy").tryThis.contains("born early"))
    }
}
