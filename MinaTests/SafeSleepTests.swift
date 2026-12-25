import XCTest
@testable import Mina

/// The Guide's lines on safe sleep, and that nothing else in the Guide says otherwise.
final class SafeSleepTests: XCTestCase {
    /// "Room-share, don't bed-share, for at least 6 months" read as if her parents' bed were fine after that.
    func testNoAgeMakesSharingABedFine() {
        XCTAssertTrue(Guidance.herOwnBed.contains("at least her first 6 months, but never in your bed"))
        var others: [String] = Guidance.everyday
        for stage in Guidance.stages { others += stage.sleep; others += stage.feeding; others += stage.watchFor }
        for list in Development.checklists { others += list.ideas }
        for note in Development.notes { others.append(note.tryThis) }
        for line in others {
            XCTAssertNil(line.range(of: #"\bbed-?shar|\bco-?sleep|\byour bed\b"#, options: [.regularExpression, .caseInsensitive]), line)
        }
    }

    /// Fed in bed at 3 a.m., with a parent who can't keep their eyes open.
    func testWhatToClearAwayIsSaidWithoutAllowingIt() throws {
        let line = Guidance.herOwnBed
        for thing in ["pillows", "blankets", "sheets", "cover her", "too hot", "move her back as soon as you wake"] { XCTAssertTrue(line.contains(thing), thing) }
        let never = try XCTUnwrap(line.range(of: "never in your bed")), clear = try XCTUnwrap(line.range(of: "nod off"))
        XCTAssertLessThan(never.lowerBound, clear.lowerBound, "that it isn't safe comes first")
        for word in ["safer", "is fine", "okay", "OK ", "you can"] { XCTAssertFalse(line.contains(word), word) }
        XCTAssertTrue(Guidance.neverOnASofa.contains("far worse") && Guidance.neverOnASofa.contains("67 times"))
        let lines = Guidance.safeSleep
        XCTAssertEqual(lines.firstIndex(of: Guidance.neverOnASofa), lines.firstIndex(of: line).map { $0 + 1 }, "right under it")
    }

    /// The one idea with a swing in it is on Today by itself some days.
    func testASeatIsNeverWhereSheStaysAsleep() {
        let ideas = Development.checklists.flatMap(\.ideas).filter { $0.contains("swing") }
        XCTAssertEqual(ideas.count, 1)
        for idea in ideas { XCTAssertTrue(idea.contains("If she falls asleep in one, move her to her crib, on her back"), idea) }
    }

    /// Every page a line rests on can be opened from the Guide.
    func testItsSourceIsInTheList() {
        for page in ["A-Parents-Guide-to-Safe-Sleep.aspx", "Sleep-Position-Why-Back-is-Best.aspx"] { XCTAssertTrue(Guidance.sources.contains { $0.url.hasSuffix(page) }, page) }
    }
}
