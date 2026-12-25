import XCTest
@testable import Mina

/// With Increase Contrast on: 7:1 for the quiet words, WCAG's AAA, and 3:1 for the
/// edges, its least for the shape of a control.
final class IncreaseContrastTests: XCTestCase {
    private func luminance(_ hex: UInt32) -> Double {
        zip([0.2126, 0.7152, 0.0722], [16, 8, 0]).reduce(0) { sum, pair in
            let part = Double((hex >> pair.1) & 0xFF) / 255
            return sum + pair.0 * (part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4))
        }
    }

    private func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    func testQuietWordsAndEdgesStandOutOnEveryGround() {
        XCTAssertEqual(contrast(0x767676, 0xFFFFFF), 4.54, accuracy: 0.005, "the measure")
        for (name, ground) in [("canvas", TextShade.canvas), ("card", TextShade.card), ("card tint", TextShade.cardTint)] {
            for (color, shade, least) in [("quiet", TextShade.highQuiet, 7.0), ("border", TextShade.highBorder, 3.0)] {
                XCTAssertGreaterThanOrEqual(contrast(shade.light, ground.light), least, "\(color), light, \(name)")
                XCTAssertGreaterThanOrEqual(contrast(shade.dark, ground.dark), least, "\(color), dark, \(name)")
            }
        }
    }
}
