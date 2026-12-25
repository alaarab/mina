import CoreData
import XCTest
@testable import Mina

/// What Trends, the medicine sheet, the goals and "I'm on" show and VoiceOver
/// left out, or read as letters.
final class SpokenScreensTests: XCTestCase {
    private func at(_ hour: Int) -> Date { Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))! }

    /// It is paler, and only the caption far above says why.
    func testTodaysBarSaysThatTheDayGoesOn() {
        let day = at(12).formatted(.dateTime.weekday(.wide).month(.wide).day())
        XCTAssertEqual(Spoken.bar(at(12), isToday: false), day)
        XCTAssertEqual(Spoken.bar(at(12), isToday: true), day + ", today so far")
    }

    func testATileWithoutANumberSaysWhyAndNoDash() {
        XCTAssertEqual(Spoken.tile(title: "Diapers", value: "–", detail: "none logged", expect: nil), "Diapers, none logged")
        XCTAssertEqual(Spoken.tile(title: "Feeds", value: "8.4", detail: "22 oz by bottle", expect: nil), "Feeds, 8.4, 22 ounces by bottle")
        XCTAssertEqual(Spoken.tile(title: "Sleep", value: "14h 5m", detail: "longest 3h 20m", expect: "expect 14–17h a day"),
                       "Sleep, 14 hours 5 minutes, longest 3 hours 20 minutes, expect 14 to 17 hours a day")
    }

    func testAGoalSaysItsNumberInWords() {
        XCTAssertEqual(Spoken.target(8, .feeds, unit: .ounces), "8")
        XCTAssertEqual(Spoken.target(24.5, .volume, unit: .ounces), "24.5 ounces")
        XCTAssertEqual(Spoken.target(700, .volume, unit: .milliliters), "700 milliliters")
        XCTAssertEqual(Spoken.target(14, .sleep, unit: .ounces), "14 hours")
        XCTAssertEqual(Spoken.target(1, .feedGap, unit: .ounces), "1 hour")
    }

    func testADoseThatMayBeTheSecondAlsoSaysThatThereIsMoreBelow() {
        func said(_ text: String, twice: Bool) -> String { Spoken.notice(.init(text: text, isVitamin: false, mayBeTwice: twice), twice: "If she had it twice") }
        XCTAssertEqual(said("Last logged 6 hours ago: Tylenol, 2.5 ml, today at 9:00 AM.", twice: false), "Last logged 6 hours ago: Tylenol, 2.5 milliliters, today at 9:00 AM.")
        XCTAssertEqual(said("Already logged: Tylenol, today at 9:00 AM, 10 minutes before this one.", twice: true),
                       "Already logged: Tylenol, today at 9:00 AM, 10 minutes before this one. If she had it twice: whom to call is below.")
    }

    /// The button turns into the other one, and the row above it is where it says so.
    func testWhoIsOnIsSaidAsTodayHasIt() throws {
        let logbook = Logbook(persistence: PersistenceController(inMemory: true)), context = logbook.persistence.container.viewContext
        let baby = try logbook.createBaby(name: "Mina", birthDate: at(0), in: context)
        XCTAssertEqual(Spoken.whoIsOn(for: baby, at: at(3)), "Nobody's on")
        try Shifts.takeOver(baby, in: context)
        XCTAssertEqual(Spoken.whoIsOn(for: baby, at: at(3)), "You're on")
        try Shifts.handOff(baby, in: context)
        XCTAssertEqual(Spoken.whoIsOn(for: baby, at: at(3)), "Nobody's on")
        baby.shiftsJSON = String(data: try JSONEncoder().encode([ShiftBlock(name: "Kim", deviceID: "kims-phone", startMinute: 0, endMinute: 6 * 60)]), encoding: .utf8)
        XCTAssertEqual(Spoken.whoIsOn(for: baby, at: at(3)), "Kim is on", "back to the schedule")
    }
}
