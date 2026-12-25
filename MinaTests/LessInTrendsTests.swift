import XCTest
@testable import Mina

/// What Trends says around its charts, and which of them it draws.
final class LessInTrendsTests: XCTestCase {
    private func day(feeds: Int = 0, bottleML: Double = 0, diapers: Int = 0, sleep: Double = 0, foods: Int = 0) -> DayStat {
        var summary = DaySummary()
        (summary.feeds, summary.bottleML, summary.diapers, summary.wet, summary.sleepSeconds, summary.foods) = (feeds, bottleML, diapers, diapers, sleep, foods)
        return DayStat(day: Date(timeIntervalSince1970: 1_780_000_000), summary: summary, longestSleep: 0, isFull: feeds > 0, tummySeconds: 0)
    }

    /// "Trends fill in as the week goes. 3 days logged so far." stood over "Averaged over
    /// 2 full days of logging.", and both over three tiles with "no full day yet".
    func testHowMuchIsLoggedIsSaidOnce() {
        let full = day(feeds: 8, bottleML: 700, diapers: 7, sleep: 50_000)
        XCTAssertEqual(TrendWords.nothingYet([day(), day()]), "Trends fill in as you log. Come back after a few days.")
        XCTAssertNil(TrendWords.nothingYet([day(), full]))
        XCTAssertNil(TrendWords.averages(DayAverages([])), "the tiles say \"no full day yet\"")
        XCTAssertEqual(TrendWords.averages(DayAverages([full, full])), "Averaged over 2 full days of logging. Today, the last bar, counts once it's over.")
        XCTAssertEqual(TrendWords.averages(DayAverages(Array(repeating: full, count: 7))), "Today, the last bar, counts once it's over.", "\"Last 7 days\" is the heading")
    }

    func testAnAverageOverFewerDaysIsStillSaid() {
        let full = day(feeds: 8, bottleML: 700, diapers: 7, sleep: 50_000), noSleep = day(feeds: 8, bottleML: 700, diapers: 7)
        let average = DayAverages(Array(repeating: full, count: 5) + [noSleep, noSleep])
        XCTAssertEqual(TrendWords.averages(average), "\(try! XCTUnwrap(average.sleepNote)) Today, the last bar, counts once it's over.")
    }

    /// A family that writes down no sleep had an empty chart of it every day.
    func testOnlyWhatIsLoggedHasAChart() {
        XCTAssertEqual(TrendWords.charts([day()]), [])
        XCTAssertEqual(TrendWords.charts([day(), day(feeds: 8, bottleML: 700)]), [.bottle])
        XCTAssertEqual(TrendWords.charts([day(feeds: 8, bottleML: 700, diapers: 6, sleep: 40_000, foods: 2)]), [.food, .bottle, .sleep, .diapers])
        XCTAssertEqual(TrendWords.charts([day(sleep: 40_000), day(diapers: 1)]), [.sleep, .diapers])
    }

    /// "Bottle oz per day" had fourteen bars of no height for a baby who nurses, with the
    /// number of feeds standing on the axis.
    func testABabyWhoOnlyNursesHasHerFeedsDrawn() {
        XCTAssertEqual(TrendWords.charts([day(feeds: 9), day(feeds: 10)]), [.feeds])
        XCTAssertEqual(TrendWords.charts([day(feeds: 9), day(feeds: 10, bottleML: 60)]), [.bottle], "one bottle, and the ounces are news")
    }

    /// "Feeds –, none logged" stood in the middle of a two-year-old's week.
    func testAToddlersWeekHasTilesForWhatIsLogged() {
        let week = [day(sleep: 40_000, foods: 5), day(diapers: 3, sleep: 41_000, foods: 4)]
        XCTAssertEqual(TrendWords.tiles(week, isToddler: true), [.food, .diapers, .sleep])
        XCTAssertEqual(TrendWords.tiles(week, isToddler: false), [.food, .feeds, .diapers, .sleep], "under one, no feeds are worth seeing")
        XCTAssertEqual(TrendWords.tiles([day(feeds: 1, foods: 5)], isToddler: true), [.food, .feeds], "a last bottle at bedtime")
        XCTAssertEqual(TrendWords.tiles([day(), day()], isToddler: true), [.food, .diapers, .sleep])
        XCTAssertEqual(TrendWords.tiles([day()], isToddler: false), [.feeds, .diapers, .sleep], "as it was")
    }
}
