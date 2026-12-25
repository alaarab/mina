import Foundation
import XCTest
@testable import Mina

/// What the model is told is the only thing standing between a parent and a
/// made-up number, so these read the text the way the model will.
final class AskTests: XCTestCase {
    /// 3:12 AM on a Thursday, mid-feed-gap: when these questions get asked.
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 24, hour: 3, minute: 12))!
    private let ounce = VolumeUnit.millilitersPerOunce

    override func setUp() { Goals.setCustom([:]) }
    override func tearDown() { Goals.setCustom([:]) }

    private func ago(days: Int, hour: Int, _ minute: Int = 0) -> Date {
        let day = Calendar.current.date(byAdding: .day, value: -days, to: now)!
        return Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
    }

    private func bottle(_ at: Date, ounces: Double) -> LogEntry { looseEntry(.bottle, at: at) { $0.amountML = ounces * self.ounce } }

    private func build(_ entries: [LogEntry], bornDaysAgo days: Int = 20) -> String {
        AskContext.build(babyName: "Mina", birthDate: ago(days: days, hour: 0), entries: entries, unit: .ounces, now: now)
    }

    private func line(_ prefix: String, in text: String) -> String? {
        text.components(separatedBy: "\n").first { $0.hasPrefix(prefix) }
    }

    /// Asked at 3 AM, today holds one feed. Read as a whole day, that's a baby
    /// who stopped eating.
    func testTodayIsMarkedUnfinishedAndLeftOutOfTheAverages() throws {
        var entries = [bottle(ago(days: 0, hour: 1, 5), ounces: 4)]
        for day in 1...7 { for hour in [2, 5, 8, 11, 14, 17, 20, 23] { entries.append(bottle(ago(days: day, hour: hour), ounces: 3)) } }
        for day in 8...14 { for hour in [2, 8, 14, 20] { entries.append(bottle(ago(days: day, hour: hour), ounces: 3)) } }
        let text = build(entries)
        XCTAssertTrue(try XCTUnwrap(line("Today so far", in: text)).contains("1 milk feed, 4 oz by bottle"), text)
        XCTAssertTrue(try XCTUnwrap(line("This week", in: text)).contains("average a day 8 milk feeds, 24 oz by bottle"), text)
        XCTAssertTrue(try XCTUnwrap(line("Last week", in: text)).contains("average a day 4 milk feeds, 12 oz by bottle"), text)
    }

    func testSaysWhenThingsLastHappened() throws {
        let text = build([
            bottle(ago(days: 0, hour: 1, 5), ounces: 4),
            looseEntry(.diaper, at: ago(days: 0, hour: 1)) { $0.diaper = .wet },
            looseEntry(.diaper, at: ago(days: 1, hour: 21, 12)) { $0.diaper = .both },
            looseEntry(.sleep, at: ago(days: 0, hour: 1, 40)),
        ])
        XCTAssertTrue(try XCTUnwrap(line("Last milk feed: Bottle · 4 oz", in: text)).contains("(2h 7m ago)"), text)
        XCTAssertTrue(try XCTUnwrap(line("Last wet diaper", in: text)).contains("(2h 12m ago)"), text)
        XCTAssertTrue(try XCTUnwrap(line("Last dirty diaper", in: text)).contains("(6h ago)"), text)
        XCTAssertTrue(try XCTUnwrap(line("Asleep now", in: text)).contains("(1h 32m)"), text)
        XCTAssertNil(line("Mina's estimate of the next nap", in: text), "she's asleep")
    }

    /// Ask sits on top of Trends: two numbers for one week, and neither is believed.
    func testAveragesAreTheOnesTrendsShows() throws {
        // Installed one evening, then four whole days with an odd number of feeds.
        var entries = [bottle(ago(days: 5, hour: 20), ounces: 2), looseEntry(.diaper, at: ago(days: 5, hour: 21)), bottle(ago(days: 0, hour: 1), ounces: 4)]
        for (day, feeds) in [(4, 7), (3, 8), (2, 7), (1, 7)] {
            for index in 0..<feeds { entries.append(bottle(ago(days: day, hour: 1 + index * 3), ounces: 3)) }
            entries.append(looseEntry(.diaper, at: ago(days: day, hour: 9)) { $0.diaper = .both })
            entries.append(looseEntry(.diaper, at: ago(days: day, hour: 15)) { $0.diaper = .wet })
        }
        entries.append(looseEntry(.sleep, at: ago(days: 3, hour: 1), until: ago(days: 3, hour: 6)))

        let trends = DayAverages(Array(TrendMath.stats(entries: entries, days: 14, now: now).dropLast().suffix(7)))
        XCTAssertEqual(trends.days, 4)
        let text = build(entries), week = try XCTUnwrap(line("This week", in: text))
        XCTAssertTrue(week.contains("average a day \(String(format: "%.1f", trends.feeds)) milk feeds, \(VolumeUnit.ounces.format(ml: trends.bottleML)) by bottle"), week)
        XCTAssertTrue(week.contains("2 diapers (2 wet, 1 dirty), 5h of sleep over the 1 day with sleep logged, from 4 fully logged days."), week)
        XCTAssertTrue(text.contains("1 milk feed, 2 oz by bottle, 1 diaper (1 wet, 0 dirty), no sleep logged (partly logged)\n"), text)
        XCTAssertNil(line("Last week", in: text))
    }

    func testTheFirstWeeksWetDiapersClimbDaily() {
        for (days, wet) in [(0, 1), (3, 4), (4, 6), (6, 6)] {
            XCTAssertTrue(build([], bornDaysAgo: days).contains("wet diapers: \(wet)+ wet;"), "day \(days)")
            XCTAssertTrue(build([], bornDaysAgo: days).contains(", \(wet) wet,"), "the target agrees on day \(days)")
        }
    }

    /// Left running since Monday, a timer is not a three-day nap.
    func testAForgottenTimerIsNotALength() throws {
        let text = build([looseEntry(.sleep, at: ago(days: 3, hour: 13)), looseEntry(.nursing, at: ago(days: 2, hour: 1)) { $0.label = "left:1" }])
        XCTAssertNil(line("Asleep now", in: text), text)
        XCTAssertTrue(try XCTUnwrap(line("Her sleep timer was started", in: text)).contains("never stopped"))
        XCTAssertTrue(text.contains("Sleep timer, never stopped") && text.contains("Nursing timer, never stopped"), text)
        XCTAssertFalse(text.contains("Sleeping ·") || text.contains("Nursing ·"), text)
    }

    /// Both phones were offline and each started the nap; one marked her awake.
    /// The other's timer is a leftover, so she's awake and due another nap.
    func testALeftoverTimerDoesNotKeepHerAsleep() throws {
        let start = now.addingTimeInterval(-90 * 60)
        for leftover in [start, start.addingTimeInterval(-600)] {
            for entries in [[looseEntry(.sleep, at: leftover), looseEntry(.sleep, at: start, until: now.addingTimeInterval(-1800))],
                            [looseEntry(.sleep, at: start, until: now.addingTimeInterval(-1800)), looseEntry(.sleep, at: leftover)]] {
                let text = build(entries)
                XCTAssertNil(line("Asleep now", in: text), text)
                XCTAssertTrue(try XCTUnwrap(line("Awake since", in: text)).contains("after sleeping 1h."), text)
                XCTAssertNotNil(line("Mina's estimate of the next nap", in: text), text)
                XCTAssertTrue(text.contains("Sleep timer, never stopped") && !text.contains("Sleeping ·"), text)
            }
        }
        XCTAssertNil(line("Mina's estimate of the next nap", in: build([looseEntry(.sleep, at: start)])), "asleep now")
    }

    /// "Log nursing" with no minutes is a finished feed, not a session still going.
    func testNursingWithNoLengthIsNotStillGoing() {
        let text = build([looseEntry(.nursing, at: ago(days: 0, hour: 1)) { $0.side = .left }])
        XCTAssertTrue(text.contains("Nursed · left") && !text.contains("Nursing · left"), text)
    }

    /// A day nobody logged is a gap in the log, not a day without a feed.
    func testUnloggedDaysAreNotZeros() throws {
        let text = build([bottle(ago(days: 5, hour: 9), ounces: 4), bottle(ago(days: 5, hour: 15), ounces: 4), bottle(ago(days: 2, hour: 9), ounces: 4), bottle(ago(days: 2, hour: 12), ounces: 4)])
        XCTAssertEqual(text.components(separatedBy: ": nothing logged\n").count - 1, 3, "days 4, 3 and 1; the days before the log began aren't listed")
        XCTAssertTrue(try XCTUnwrap(line("Today so far", in: text)).hasSuffix("nothing logged yet"), text)
        let week = try XCTUnwrap(line("This week", in: text))
        XCTAssertTrue(week.contains("2 milk feeds, 8 oz by bottle") && week.contains("from 1 fully logged day."), week)
        XCTAssertNil(line("Last week", in: text))
        XCTAssertTrue(text.contains("no sleep logged"), "not 'slept <1m'")
        XCTAssertTrue(build([]).contains("Nothing has been logged in the last 14 days."))
        XCTAssertTrue(build([bottle(ago(days: 0, hour: 1), ounces: 4)]).contains("no fully logged day, so no average"))
    }

    func testLongestStretchCoversTheNightThatStartedIt() throws {
        let text = build([
            looseEntry(.sleep, at: ago(days: 2, hour: 22), until: ago(days: 1, hour: 3, 10)),
            looseEntry(.sleep, at: ago(days: 1, hour: 10), until: ago(days: 1, hour: 11)),
        ])
        XCTAssertTrue(try XCTUnwrap(line("Longest single sleep", in: text)).contains(": 5h 10m, starting"), text)
    }

    /// "Anything for the pediatrician?" has to find Monday's fever, not just
    /// the dozen feeds and diapers since.
    func testHealthEntriesSurviveABusyWeek() {
        var entries = [
            looseEntry(.temperature, at: ago(days: 3, hour: 18)) { $0.temperatureC = 38.4; $0.note = "after a nap" },
            looseEntry(.note, at: ago(days: 4, hour: 9)) { $0.note = "Rash on her cheek" },
            looseEntry(.growth, at: ago(days: 20, hour: 9)) { $0.weightGrams = 4000 },
            looseEntry(.solid, at: ago(days: 1, hour: 9)) { $0.label = SolidMetadata.encode(food: "Oatmeal", allergens: ["Wheat"]) },
        ]
        for day in 0...2 { for hour in 0..<3 { entries.append(looseEntry(.diaper, at: ago(days: day, hour: hour))) } }
        for day in 0...12 { entries.append(looseEntry(.medicine, at: ago(days: day, hour: 1)) { $0.label = "Vitamin D · 400 IU" }) }
        let text = build(entries, bornDaysAgo: 40)
        XCTAssertTrue(text.contains("Temperature · \(Measure.temperature(celsius: 38.4)); after a nap"), text)
        XCTAssertTrue(text.contains("Rash on her cheek"), text)
        XCTAssertTrue(text.contains("Oatmeal; allergens: Wheat"), text)
        XCTAssertTrue(text.contains("20 oz of milk"), "150 ml a kilo from the last weight, though it is older than the days Ask reads")
    }

    func testAPediatriciansTargetBeatsTheGuide() {
        XCTAssertTrue(build([]).contains("Targets for a whole day: 7 milk feeds, "))
        Goals.setCustom([.feeds: 10])
        XCTAssertTrue(build([]).contains("10 milk feeds (set by her parents)"))
    }

    /// Apple's on-device model has a 4,096-token window for everything: this
    /// text, the chat so far, the question and the answer. Text this full of
    /// numbers runs to about three characters a token, so 10,000 leaves room
    /// for a question and a 120-word answer.
    func testNeverOutgrowsTheModelsWindow() {
        let essay = String(repeating: "She was fussy after the bottle and again at bath time. ", count: 200)
        var entries: [LogEntry] = []
        for day in 0...14 {
            for hour in 0..<24 where ago(days: day, hour: hour) <= now {
                entries.append(bottle(ago(days: day, hour: hour), ounces: 3.25))
                entries.append(looseEntry(.nursing, at: ago(days: day, hour: hour), until: ago(days: day, hour: hour, 25)) { $0.note = essay })
                entries.append(looseEntry(.sleep, at: ago(days: day, hour: hour, 25), until: ago(days: day, hour: hour, 55)))
                entries.append(looseEntry(.note, at: ago(days: day, hour: hour)) { $0.note = essay })
                entries.append(looseEntry(.medicine, at: ago(days: day, hour: hour)) { $0.label = "Vitamin D · 400 IU"; $0.note = essay })
            }
        }
        let history = AskContext.history(Array(repeating: (question: essay, answer: essay), count: 30))
        for stage in Guidance.stages {
            let size = AskContext.instructions.count + build(entries, bornDaysAgo: stage.ageDays.lowerBound).count + history.count
            XCTAssertLessThan(size, 10_000, stage.id)
        }
    }

    func testHistoryKeepsTheLastTurnsInOrder() {
        let text = AskContext.history((1...5).map { (question: "q\($0)", answer: "a\($0)") })
        XCTAssertEqual(text, "Parent: q3\nYou: a3\nParent: q4\nYou: a4\nParent: q5\nYou: a5")
        XCTAssertEqual(AskContext.history([]), "")
    }

    // MARK: Questions that can't wait for a model

    private let newborn = Guidance.stage(forAgeDays: 20)
    private let toddler = Guidance.stage(forAgeDays: 600)

    func testFeverInANewbornGetsTheGuidesOwnWords() {
        let rule = "Rectal temperature of 100.4°F (38°C) or higher under 3 months old: call right away, day or night. Don't give her fever medicine before she's been seen."
        for question in ["She has a fever, what do I do?", "her temp is 101", "Temperature 38.2 is that ok", "she feels hot", "is 100.6 degrees bad"] {
            XCTAssertEqual(AskSafety.help(for: question, stage: newborn), [rule], question)
        }
        XCTAssertEqual(AskSafety.help(for: "She has a fever", stage: toddler), [Guidance.olderCallTheDoctor[1]], "the three-month rule isn't a toddler's")
    }

    func testEachWarningSignFindsItsLine() {
        let expected = [
            "she isn't breathing right": "Breathing fast",
            "why are her lips blue": "Blue or grey lips",
            "she's turning a bit gray": "Blue or grey lips",
            "she won\u{2019}t wake up to eat": "Won't wake for feeds",
            "She seems floppy": "Won't wake for feeds",
            "she threw up green stuff": "Forceful or green vomiting",
            "has she had enough wet diapers": "After day 5, fewer than 6 wet diapers",
            "her eyes look yellow": "Yellow skin",
            "Her poop is white": "White, light gray, red, or black",
            "she won't stop crying": "Nonstop crying",
        ]
        for (question, line) in expected {
            XCTAssertTrue(AskSafety.help(for: question, stage: newborn).contains { $0.hasPrefix(line) }, question)
        }
        XCTAssertEqual(AskSafety.help(for: "trouble breathing", stage: toddler), [Guidance.olderCallTheDoctor[0]])
        XCTAssertFalse(AskSafety.help(for: "She has a fever", stage: nil).isEmpty, "no birthday yet still gets the newborn lines")
    }

    /// Shown for everything, the card would stop being read.
    func testOrdinaryQuestionsGetNoWarning() {
        for question in ["How is her sleep trending?", "Is she eating enough for her age?", "Anything I should mention to the pediatrician?",
                         "What was her longest stretch this week?", "How much breast milk did she have?", "when did she last poop", "is yellow poop normal",
                         "did she sleep in the blue bassinet"] {
            XCTAssertEqual(AskSafety.help(for: question, stage: newborn), [], question)
        }
    }

    /// Reworded lines in the guide must not quietly stop matching.
    func testEveryGuideLineCanBeReached() {
        let questions = ["fever", "breathing", "blue lips", "won't wake", "vomiting", "not peeing", "yellow skin", "black poop", "won't stop crying"]
        for stage in [newborn, toddler] {
            let lines = stage.startMonth == nil ? Guidance.callTheDoctor : Guidance.olderCallTheDoctor
            XCTAssertEqual(Set(questions.flatMap { AskSafety.help(for: $0, stage: stage) }), Set(lines))
        }
    }

    // MARK: Phones with no model

    /// iOS 17, or a phone too old for Apple Intelligence. A parent typing
    /// a fever there gets the same line, and nobody is told they're in the clear.
    func testWithoutTheModelTheGuideAnswersWarningSigns() {
        for stage in [newborn, toddler] {
            for starter in AskSafety.starters {
                let reply = AskSafety.guideReply(for: starter, stage: stage)
                XCTAssertFalse(reply.help.isEmpty, starter)
                XCTAssertEqual(reply.help, AskSafety.help(for: starter, stage: stage))
                XCTAssertTrue(reply.list.isEmpty)
                XCTAssertTrue(reply.text.contains(reply.emergencies.isEmpty ? AskSafety.ifWorried : Emergencies.ifInDanger), reply.text)
            }
        }
    }

    func testWithoutTheModelNoMatchIsNotGoodNews() {
        for question in ["there's a rash on her tummy", "How is her sleep trending?", "asdf"] {
            let reply = AskSafety.guideReply(for: question, stage: newborn)
            XCTAssertTrue(reply.help.isEmpty)
            XCTAssertEqual(reply.list, Guidance.callTheDoctor, "the whole list, so the parent can look")
            for part in ["doesn't mean nothing is wrong", "call her pediatrician", "emergency services", "need Apple Intelligence"] {
                XCTAssertTrue(reply.text.contains(part), part)
            }
        }
        XCTAssertEqual(AskSafety.guideReply(for: "a rash", stage: toddler).list, Guidance.olderCallTheDoctor)
    }
}
