import XCTest
@testable import Mina

/// The bars in Trends. Today's was a pale color made paler again, 1.2 to 1.6:1 on its
/// card in light, so the bar that is still growing couldn't be seen. 3:1 is WCAG's least
/// for a shape that says something.
final class SleepBarTests: XCTestCase {
    private func contrast(_ a: UInt32, _ b: UInt32, dimmed: Double = 0) -> Double {
        func luminance(_ hex: UInt32) -> Double {
            zip([0.2126, 0.7152, 0.0722], [16, 8, 0]).reduce(0) { sum, pair in
                let part = max(0, Double((hex >> pair.1) & 0xFF) / 255 - dimmed)
                return sum + pair.0 * (part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4))
            }
        }
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    func testEveryBarAndTheLineOverItCanBeSeen() {
        XCTAssertEqual(contrast(0xE4E8F9, 0xFFFFFF), 1.22, accuracy: 0.005, "today's bar as it was")
        let bar = TextShade.sleepBar, today = TextShade.sleepBarToday, line = TextShade.sleepLine, card = TextShade.card
        for (look, bar, today, line, card, dimmed) in [("light", bar.light, today.light, line.light, card.light, 0.0),
                                                       ("dark", bar.dark, today.dark, line.dark, card.dark, 0),
                                                       ("night", bar.dark, today.dark, line.dark, card.dark, 0.025)] {
            for (name, one, other) in [("a full day", bar, card), ("today", today, card), ("the line on a bar", line, bar), ("the line on today's", line, today), ("the line between bars", line, card)] {
                XCTAssertGreaterThanOrEqual(contrast(one, other, dimmed: dimmed), 3, "\(name), \(look)")
            }
            XCTAssertLessThan(contrast(today, card, dimmed: dimmed), contrast(bar, card, dimmed: dimmed) / 1.3, "today's is the paler one, \(look)")
        }
    }

    func testTodaysBarCanBeSeenInTheOtherChartsToo() {
        XCTAssertEqual(contrast(0xF8D4AE, 0xFFFFFF), 1.41, accuracy: 0.02, "today's bottles as they were")
        let card = TextShade.card
        for (chart, bar, today) in [("bottle", TextShade.bottleBar, TextShade.bottleBarToday), ("nursing", TextShade.nursingBar, TextShade.nursingBarToday), ("wet, tummy time", TextShade.diaperBar, TextShade.diaperBarToday), ("dirty, food", TextShade.dirtyBar, TextShade.dirtyBarToday)] {
            for (look, bar, today, card, dimmed) in [("light", bar.light, today.light, card.light, 0.0), ("dark", bar.dark, today.dark, card.dark, 0), ("night", bar.dark, today.dark, card.dark, 0.025)] {
                XCTAssertGreaterThanOrEqual(contrast(bar, card, dimmed: dimmed), 3, "\(chart), \(look)")
                XCTAssertGreaterThanOrEqual(contrast(today, card, dimmed: dimmed), 3, "\(chart) today, \(look)")
                XCTAssertLessThan(contrast(today, card, dimmed: dimmed), contrast(bar, card, dimmed: dimmed) / 1.3, "today's is the paler one: \(chart), \(look)")
            }
        }
    }
}
