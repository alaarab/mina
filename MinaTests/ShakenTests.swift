import XCTest
@testable import Mina

/// A baby who has been shaken can look well and be bleeding inside. Whoever says so is told to have her seen today, not
/// that a visit can be booked.
final class ShakenTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_780_000_000)
    private func born(_ months: Int) -> Date { Calendar.current.date(byAdding: .day, value: -3, to: Calendar.current.date(byAdding: .month, value: -months, to: now)!)! }

    private let seen = "If she has been shaken or hit, she must be seen today even if she seems well: she can be bleeding inside. Call her pediatrician now, and go to the emergency department if they can't see her today."

    func testSheIsSeenTodayEvenIfSheSeemsWell() {
        for months in [0, 2, 11, 14, 40] {
            let lines = ParentQuestions.tooMuch.lines(months: months, in: .unitedStates)
            XCTAssertEqual(lines.last, seen, "\(months) months")
            XCTAssertFalse(lines.contains { $0.contains("urgent visit") }, "\(months) months")
        }
    }

    /// What Ask answers, beside the card for a hit to the head.
    func testAskSaysTheSame() {
        for question in ["I shook her", "my husband shook her but she seems fine", "the nanny has shaken the baby", "I shook her she seems ok", "I shook him an hour ago is he ok", "I shook our baby at 3am, what do I do",
                         "he shook her a few times but not hard", "I shook her again last night", "I shook my newborn what should I do", "i shook her but shes smiling now"] {
            for months in [2, 14] {
                let emergencies = AskEmergencies.topics(for: question, ageDays: months * 30, in: .unitedStates)
                XCTAssertTrue(emergencies.contains { $0.id == "head" }, question)
                let answers = AskQuestions.answers(for: question, birthDate: born(months), isEmergency: true, on: now, in: .unitedStates)
                XCTAssertEqual(answers.first?.lines.last, seen, question)
            }
        }
    }

    /// What is hers, or shaken awake, is not her.
    func testAnOrdinaryShakeIsNone() {
        for question in ["she shook her head", "I shook her bottle", "he shook his rattle", "I shook her toy and she laughed", "she shook her hips to the music", "I shook him awake", "I shook her formula too hard", "we shook hands"] {
            XCTAssertEqual(AskEmergencies.topics(for: question, ageDays: 60, in: .unitedStates).map(\.id), [], question)
        }
    }

    /// Nothing else in the answer says less than it did.
    func testTheRestIsAsItWas() {
        let said = ParentQuestions.tooMuch.lines(months: 2, in: .unitedStates).joined(separator: " ")
        for sentence in ["Never shake, throw or hit her, however bad it gets.", "Shaking can blind her, damage her brain or kill her.", "Tell everyone who looks after her never to shake her.",
                         "Look in on her every 5 to 10 minutes, and go back to her once you are calm.", "Let someone else take over, even for an hour.",
                         "If you might hurt her or yourself, call 911 now.", "Also if she has been shaken or hit and vomits, has trouble breathing, has a seizure or is hard to wake."] {
            XCTAssertTrue(said.contains(sentence), sentence)
        }
    }
}
