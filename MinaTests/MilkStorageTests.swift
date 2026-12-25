import XCTest
@testable import Mina

/// The Guide's lines on how long milk keeps.
final class MilkStorageTests: XCTestCase {
    private func lines(_ months: Int) -> [String] { MilkStorage.sections(months: months).flatMap(\.lines) }

    func testTheBottleSheDrankFromComesFirst() {
        for months in [0, 11, 12, 30] { XCTAssertEqual(lines(months).first, MilkStorage.started) }
        XCTAssertTrue(MilkStorage.started.contains("within 1 hour"))
    }

    func testNoLineIsSaidTwice() {
        XCTAssertEqual(Set(MilkStorage.all).count, MilkStorage.all.count)
    }

    /// Each of these is on one of the pages, and another page has less.
    func testWherePagesDifferItIsTheShortest() {
        for longer in ["48", "72", "5 days", "6 hours", "8 hours", "9 months", "12 months", "40°F"] {
            XCTAssertFalse(MilkStorage.all.contains { $0.contains(longer) && $0 != MilkStorage.drankOldCall }, longer)
        }
        XCTAssertTrue(MilkStorage.formulaRoom.contains("within 1 hour"))
        XCTAssertTrue(MilkStorage.formulaOpened.contains("within 24 hours"))
        XCTAssertTrue(MilkStorage.breastFreezer.contains("6 months"))
    }

    func testTemperaturesAreInBothUnits() {
        for line in MilkStorage.all where line.contains("°F") { XCTAssertTrue(line.contains("°C)"), line) }
        for (line, both) in [(MilkStorage.breastRoom, "77°F (25°C)"), (MilkStorage.breastFridge, "39°F (4°C)"), (MilkStorage.breastFreezer, "0°F (−18°C)")] { XCTAssertTrue(line.contains(both), line) }
    }

    /// Mina doesn't know what became of the milk in a parent's hand.
    func testMinaNeverSaysThatItIsFine() {
        for line in MilkStorage.all { XCTAssertNil(line.range(of: #"\b(fine|safe|still good|ok|okay)\b"#, options: [.regularExpression, .caseInsensitive]), line) }
    }

    func testFromHerFirstBirthdayOnlyBreastMilk() {
        XCTAssertEqual(lines(11), MilkStorage.all)
        XCTAssertFalse(lines(12).contains { $0.localizedCaseInsensitiveContains("formula") })
        XCTAssertTrue(lines(12).contains(MilkStorage.breastFridge))
        XCTAssertFalse(MilkStorage.detail(months: 12).contains("formula"))
    }

    /// Whom to call stands before what may make a parent wait.
    func testOldMilkSheDrank() {
        XCTAssertEqual(MilkStorage.ifSheDrankIt(months: 2), [MilkStorage.drankOldSeen, MilkStorage.drankOldCall])
        XCTAssertEqual(MilkStorage.ifSheDrankIt(months: 3), [MilkStorage.drankOldSeen, MilkStorage.drankOldCall, MilkStorage.drankOldOften])
        XCTAssertEqual(MilkStorage.ifSheDrankIt(months: 12), [MilkStorage.drankOldCall, MilkStorage.drankOldOften], "the CDC's page is about babies under one")
    }

    func testInTheGuideUntilHerSecondBirthday() {
        for stage in Guidance.stages { XCTAssertEqual(MilkStorage.isInGuide(months: stage.startMonth ?? 0), (stage.startMonth ?? 0) < 24, stage.id) }
    }

    func testHerAgeInTheSheet() {
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 15, hour: 12))!
        for (birth, months) in [(DateComponents(year: 2026, month: 9, day: 14), 0), (DateComponents(year: 2025, month: 9, day: 16), 11), (DateComponents(year: 2025, month: 9, day: 15), 12)] {
            XCTAssertEqual(MilkStorage.months(birthDate: Calendar.current.date(from: birth), on: now), months)
        }
        XCTAssertEqual(MilkStorage.months(birthDate: nil, on: now), 0, "she may be a newborn")
    }

    func testThePagesAreTheCDCsAndTheAAPs() {
        XCTAssertEqual(Set(MilkStorage.sources.map(\.url)).count, MilkStorage.sources.count)
        for source in MilkStorage.sources {
            let url = URL(string: source.url)
            XCTAssertEqual(url?.scheme, "https", source.url)
            XCTAssertEqual(url?.host, source.title.hasPrefix("CDC: ") ? "www.cdc.gov" : "www.healthychildren.org", source.url)
        }
    }
}
