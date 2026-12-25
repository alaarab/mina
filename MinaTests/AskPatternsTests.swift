import XCTest
@testable import Mina

/// The patterns behind the warning signs and the notes on how she develops. One
/// that isn't a pattern matches nothing, and a fever would then pass without a word.
final class AskPatternsTests: XCTestCase {
    func testEveryPatternCompiles() {
        let patterns = AskEmergencies.patterns + AskSafety.patterns + AskDevelopment.patterns
        XCTAssertGreaterThan(patterns.count, 120)
        for pattern in patterns { XCTAssertNoThrow(try NSRegularExpression(pattern: pattern), pattern) }
    }

    /// The second time comes from the ones kept.
    func testAPatternFindsTheSameEveryTime() {
        for _ in 1...2 {
            XCTAssertTrue(AskPatterns.matches(#"\bfever"#, in: "Does she have a FEVER?"))
            XCTAssertTrue(AskPatterns.matches("baby", in: "👶🏽 my bäby, her baby"), "past an emoji and an umlaut")
            XCTAssertFalse(AskPatterns.matches(#"\bfever"#, in: "She is unfevered"))
            XCTAssertFalse(AskPatterns.matches(#"\bfever"#, in: ""))
        }
    }

    /// A parent can ask while the rest are still being made ready.
    func testAskingFromSeveralThreadsAtOnce() {
        AskPatterns.prepare()
        DispatchQueue.concurrentPerform(iterations: 40) { index in
            let help = AskSafety.help(for: index % 2 == 0 ? "She has a fever" : "How is her sleep trending?", stage: nil)
            XCTAssertEqual(help.isEmpty, index % 2 == 1)
        }
    }
}
