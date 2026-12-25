import XCTest
@testable import Mina

/// She was due at 1:50, in Sam's block, and Kim is on from 2:00. Whatever minute
/// Kim's phone hears of that feed, within the hour, it has to ring: it is the only
/// phone that is on, and Sam's may never have heard.
final class HeardAcrossTheHandoverTests: XCTestCase {
    private let fed = Date(timeIntervalSince1970: 1_780_000_000)
    private func after(_ minutes: Double) -> Date { fed.addingTimeInterval(minutes * 60) }

    private func step(heard: Double, _ change: (inout FeedAlarmPlan.Need) -> Void = { _ in }, isQuiet: @escaping (Date) -> Bool = { _ in false }) -> FeedAlarmPlan.Step {
        var need = FeedAlarmPlan.Need(feed: fed, due: after(180), onDutyThen: false, onDutyNow: true, hands: "schedule", hasPartner: true, backup: .wanted, partner: "Sam")
        change(&need)
        return FeedAlarmPlan.step(for: need, armed: .init(), now: after(180 + heard), isQuiet: isQuiet)
    }

    func testItRingsWheneverTheFeedIsHeardOf() {
        for minutes in [10.0, 20, 28] { XCTAssertEqual(step(heard: minutes), .arm(after(210)), "the usual half hour, heard after \(minutes)") }
        for minutes in [29.0, 30, 45, 60] { XCTAssertEqual(step(heard: minutes), .arm(after(182 + minutes)), "heard after \(minutes)") }
        XCTAssertEqual(step(heard: 61), .clear, "that long ago is iCloud catching up")
    }

    func testNotForWhoeverIsOffOrUpOrQuiet() {
        XCTAssertEqual(step(heard: 40, { $0.onDutyNow = false }), .clear)
        XCTAssertEqual(step(heard: 40, { $0.isAttended = true }), .clear)
        XCTAssertEqual(step(heard: 40, { $0.backup = .none }), .clear)
        XCTAssertEqual(step(heard: 40, isQuiet: { $0 > self.after(200) }), .clear)
        XCTAssertEqual(step(heard: 40, isQuiet: { $0 < self.after(200) }), .arm(after(222)), "her quiet hours were over by then")
    }
}
