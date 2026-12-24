import XCTest
@testable import Mina

/// Coral words have to read on every background they sit on. 4.5:1 is WCAG AA
/// for text below 18 pt.
final class CoralTextTests: XCTestCase {
    private let grounds = [("card", CoralText.card), ("canvas", CoralText.canvas), ("card tint", CoralText.cardTint)]

    private func rgb(_ hex: UInt32) -> [Double] { [16, 8, 0].map { Double((hex >> $0) & 0xFF) / 255 } }

    /// Night Mode is the dark appearance with every channel 0.025 lower.
    private func dimmed(_ color: [Double]) -> [Double] { color.map { max(0, $0 - 0.025) } }

    private func contrast(_ a: [Double], _ b: [Double]) -> Double {
        func luminance(_ color: [Double]) -> Double {
            zip([0.2126, 0.7152, 0.0722], color).reduce(0) { sum, pair in
                sum + pair.0 * (pair.1 <= 0.04045 ? pair.1 / 12.92 : pow((pair.1 + 0.055) / 1.055, 2.4))
            }
        }
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    /// iOS fills a `.bordered` button with about 15% of its tint.
    private func borderedFill(_ tint: [Double], on ground: [Double]) -> [Double] { zip(tint, ground).map { $0 * 0.15 + $1 * 0.85 } }

    func testTheMeasureIsTheStandardOne() {
        XCTAssertEqual(contrast(rgb(0x000000), rgb(0xFFFFFF)), 21, accuracy: 0.001)
        XCTAssertEqual(contrast(rgb(0x767676), rgb(0xFFFFFF)), 4.54, accuracy: 0.005)
        XCTAssertEqual(contrast(rgb(0xE4826F), rgb(0xFFFFFF)), 2.72, accuracy: 0.005, "the coral that was used for words")
    }

    func testCoralWordsReadInLightDarkAndNightMode() {
        let words = CoralText.words
        for (name, ground) in grounds {
            XCTAssertGreaterThanOrEqual(contrast(rgb(words.light), rgb(ground.light)), 4.5, "light, \(name)")
            XCTAssertGreaterThanOrEqual(contrast(rgb(words.dark), rgb(ground.dark)), 4.5, "dark, \(name)")
            XCTAssertGreaterThanOrEqual(contrast(dimmed(rgb(words.dark)), dimmed(rgb(ground.dark))), 4.5, "night, \(name)")
        }
    }

    func testCoralWordsReadOnABorderedButton() {
        for (name, ground) in grounds.prefix(2) {
            for (look, words, ground) in [("light", rgb(CoralText.words.light), rgb(ground.light)), ("dark", rgb(CoralText.words.dark), rgb(ground.dark))] {
                let fill = borderedFill(words, on: ground)
                XCTAssertGreaterThanOrEqual(contrast(words, fill), 4.5, "\(look), \(name)")
                if look == "dark" { XCTAssertGreaterThanOrEqual(contrast(dimmed(words), dimmed(fill)), 4.5, "night, \(name)") }
            }
        }
    }
}
