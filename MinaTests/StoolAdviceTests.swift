import XCTest
@testable import Mina

/// "White poop" in a note: the Guide's line on stool colors comes up under it.
final class StoolAdviceTests: XCTestCase {
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 15, hour: 12))!
    private func born(_ days: Int) -> Date { Calendar.current.date(byAdding: .day, value: -days, to: now)! }

    private func lines(_ note: String, _ diaper: DiaperKind? = nil, days: Int = 20, names: [String] = ["Mia"]) -> [String] {
        StoolAdvice.lines(for: note, diaper: diaper, names: names, birthDate: born(days), on: now, in: .unitedStates)
    }
    private let colors = Guidance.callTheDoctor.filter { $0.contains("meconium") }
    private let blood = Guidance.callTheDoctor.filter { $0.contains("blood in the stool") }

    func testTheGuideHasOneLineOfEach() {
        XCTAssertEqual(colors.count, 1)
        XCTAssertEqual(blood.count, 1)
    }

    func testAColorWithAWordForStoolInAnyNote() {
        for note in ["White poop", "her poop was white", "white-ish poop again", "chalky white stool", "poop looks really pale today", "light grey poo", "clay-colored stool", "stool is a light gray, runny",
                     "poop: white", "second bm today, white", "The dirty diaper was almost white.", "Poop has been white since yesterday", "red poop", "red streaks in her poop", "poop with red specks", "some red in her stool",
                     "black poop", "her poo is black and tarry", "tarry stool", "sticky black poop", "poop turned black"] {
            XCTAssertEqual(lines(note), colors, note)
            XCTAssertEqual(lines(note, .dirty), colors, note)
            XCTAssertEqual(lines(note, .wet), colors, note)
        }
    }

    /// "Babies with blocked bile ducts have stools that are light gray or pale yellow."
    func testPaleYellow() {
        for note in ["pale yellow poop", "poop was pale yellow", "Poop is a pale, yellowish color", "pale yellow stool again"] { XCTAssertEqual(lines(note), colors, note) }
        for note in ["pale yellow", "Pale yellow and runny"] {
            XCTAssertEqual(lines(note, .dirty), colors, note)
            XCTAssertEqual(lines(note, .wet), [], "\(note): \"nearly colorless or pale yellow urine\"")
        }
        XCTAssertTrue(colors.allSatisfy { $0.contains("pale yellow instead of mustard or tan") })
    }

    func testAColorByItselfInADirtyDiapersNote() {
        for note in ["White", "very white, runny", "light gray", "almost black", "it was white", "Big one. Black and sticky", "red streaks", "looked pale"] {
            XCTAssertEqual(lines(note, .dirty), colors, note)
            XCTAssertEqual(lines(note, .both), colors, note)
            XCTAssertEqual(lines(note, .wet), [], note)
            XCTAssertEqual(lines(note), [], note)
        }
    }

    /// Two weeks of ordinary notes, and colors of everything else.
    func testAColorOfSomethingElseIsNothing() {
        for note in ["white noise", "White noise helped, then a big poop", "red blanket", "red bottom", "a bit of a red bum, used the white cream", "diaper rash, still red", "poop all over her white onesie", "poop on the black car seat",
                     "blowout, changed into the red sleeper", "poop, then white noise and a nap", "yellow and seedy", "white curds in her poop", "poop with white seeds", "green poop", "dark green, sticky", "mustard yellow", "yellow poop", "light yellow blanket", "pale yellow pee",
                     "no more white poop", "poop wasn't white", "not black any more", "brick red dust", "red cheeks", "black cat in the crib", "tan", "pooped twice", "orange stain", ""] {
            XCTAssertEqual(lines(note), [], note)
            XCTAssertEqual(lines(note, .dirty), [], note)
        }
    }

    /// "This thick black or dark green substance filled their intestines before birth."
    func testBlackIsMeconiumInTheFirstDays() {
        for day in 0...3 {
            XCTAssertEqual(lines("black sticky poop", .dirty, days: day), [], "day \(day + 1)")
            XCTAssertEqual(lines("white poop", .dirty, days: day), colors)
            XCTAssertEqual(lines("red poop", .dirty, days: day), colors)
        }
        XCTAssertEqual(lines("black sticky poop", .dirty, days: 4), colors)
    }

    func testBloodIsCaughtTheSameWay() {
        for note in ["blood in her poop", "bloody poop", "poop had a bit of blood", "a streak of blood in the stool", "stool with blood"] { XCTAssertEqual(lines(note), blood, note) }
        XCTAssertEqual(lines("a spot of blood", .dirty), blood)
        XCTAssertEqual(lines("red, looks like blood", .dirty), Guidance.callTheDoctor.filter { (blood + colors).contains($0) })
        for note in ["no blood in her poop", "blood test this morning", "blood test after her poop", "a bit of blood from the cord stump", "my nipple bled, blood in her spit up"] { XCTAssertEqual(lines(note, .dirty), [], note) }
    }

    /// "A small spot of blood in the diaper" can be her mother's hormones in the first week. "After that time … never normal."
    func testBloodInAnyDiaperAfterTheFirstWeek() {
        for (note, diaper) in [("a spot of blood", DiaperKind.wet), ("blood in her diaper", nil), ("bloody diaper", nil)] {
            XCTAssertEqual(lines(note, diaper, days: 7), blood, note)
            for day in 0...6 { XCTAssertEqual(lines(note, diaper, days: day), [Guidance.spotOfBlood], "\(note), day \(day + 1)") }
        }
        XCTAssertEqual(lines("blood in her poop", days: 2), blood)
        XCTAssertEqual(lines("diaper rash, a little blood", .wet), [])
    }

    /// In stool it is no spot from her mother's hormones, on any day, and from a sore or the cord it is neither.
    func testTheSpotOfTheFirstWeekIsNotEveryBlood() {
        XCTAssertEqual(lines("a spot of blood", .dirty, days: 2), blood)
        XCTAssertEqual(lines("a little blood from her vagina", days: 4), [Guidance.spotOfBlood])
        for note in ["a bit of blood from the cord stump", "no blood in her diaper", "blood test this morning"] { XCTAssertEqual(lines(note, .wet, days: 4), [], note) }
        XCTAssertEqual(lines("a spot of blood", days: 4), [], "not said where")
        for age in [2, 6] { XCTAssertTrue(Guidance.stage(forAgeDays: age).diapers.contains(Guidance.spotOfBlood)) }
        XCTAssertFalse(Guidance.stage(forAgeDays: 7).diapers.contains(Guidance.spotOfBlood))
    }

    /// From six months the Guide has its own lines on both.
    func testLaterItIsTheLaterListsLines() {
        let colors = Guidance.olderCallTheDoctor.filter { $0.contains("light gray stool") }
        XCTAssertEqual(colors.count, 1)
        for days in [184, 250, 900] {
            for note in ["white poop", "red poop after the beets", "black poop", "tarry stool"] { XCTAssertEqual(lines(note, days: days), colors, "\(note), \(days) days") }
            for note in ["pale yellow poop", "green poop", "white onesie, big poop"] { XCTAssertEqual(lines(note, days: days), [], "\(note), \(days) days") }
        }
        XCTAssertEqual(lines("blood in her poop", days: 250), Guidance.olderCallTheDoctor.filter { $0.contains("blood in stool") || $0.contains("blood in her stool") })
        XCTAssertEqual(lines("blood in her poop", days: 250).count, 2)
        XCTAssertEqual(lines("fell off the stool and there was blood", days: 500), [])
    }

    func testItsSourcesAreInTheList() {
        for page in ["Stools+-+Unusual+Color", "Stools+-+Blood+In", "Babys-First-Days-Bowel-Movements-and-Urination.aspx"] { XCTAssertTrue(Guidance.sources.contains { $0.url.hasSuffix(page) }, page) }
    }

    func testAChildCalledGray() {
        XCTAssertEqual(lines("Gray again", .dirty, names: ["Gray"]), [])
        XCTAssertEqual(lines("Gray's was yellow", .dirty, names: ["Gray", "Mia"]), [])
        XCTAssertEqual(lines("Gray poop", names: ["Gray"]), colors)
    }

    func testTheNumberIsThisPhones() {
        XCTAssertTrue(StoolAdvice.lines(for: "blood in her poop", birthDate: born(20), on: now, in: .elsewhere).allSatisfy { !$0.contains("911") && $0.contains("emergency services") })
    }
}
