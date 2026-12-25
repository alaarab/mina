import XCTest
@testable import Mina

final class HistorySearchTests: XCTestCase {
    private func term(_ word: String) throws -> HistorySearch.Term { try XCTUnwrap(HistorySearch.terms(word).first) }

    func testEveryKindIsFoundByItsOwnRowTitle() throws {
        for kind in EntryKind.allCases {
            for word in HistorySearch.terms(kind.title) where word.text != "time" {
                XCTAssertTrue(word.kinds.contains(kind), "\(word.text) should find \(kind.title)")
            }
        }
        XCTAssertEqual(try term("nursed").kinds, [.nursing])
        XCTAssertEqual(try term("pumped").kinds, [.pumping])
        XCTAssertEqual(try term("Feeds").kinds, [.bottle, .nursing])
        XCTAssertEqual(try term("naps").kinds, [.sleep])
    }

    func testAnUnfinishedWordKeepsEveryKindItCouldBe() throws {
        XCTAssertEqual(Set(try term("b").kinds), [.bottle, .bath])
        XCTAssertEqual(Set(try term("s").kinds), [.sleep, .stash, .solid, .vaccine])
        XCTAssertEqual(Set(try term("mil").kinds), [.milestone, .stash])
    }

    func testAWetAndDirtyDiaperIsBoth() throws {
        XCTAssertEqual(try term("wet").diapers, [.wet, .both])
        XCTAssertEqual(try term("dirty").diapers, [.dirty, .both])
        XCTAssertEqual(try term("poops").diapers, [.dirty, .both])
        for query in ["Wet & dirty", "wet and dirty"] {
            XCTAssertEqual(HistorySearch.terms(query).map(\.diapers), [[.wet, .both], [.dirty, .both]], query)
        }
    }

    func testEachWordIsItsOwnTerm() throws {
        let terms = HistorySearch.terms("  Left   nursing by Mom ")
        XCTAssertEqual(terms.map(\.text), ["left", "nursing", "mom"])
        XCTAssertEqual(terms[0].sides, [.left])
        XCTAssertEqual(terms[1].kinds, [.nursing])
        XCTAssertEqual(terms[2], HistorySearch.Term(text: "mom", kinds: [], diapers: [], sides: []))
        XCTAssertTrue(HistorySearch.terms("   ").isEmpty)
        XCTAssertEqual(HistorySearch.terms("❤️ &").map(\.text), ["❤️"])
        XCTAssertEqual(HistorySearch.terms("by").map(\.text), ["by"])
        XCTAssertEqual(HistorySearch.terms("400").map(\.text), ["400"])
    }
}
