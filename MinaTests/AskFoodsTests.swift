import XCTest
@testable import Mina

/// Ask has the Guide's lines on a food above its answer.
final class AskFoodsTests: XCTestCase {
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 15, hour: 12))!
    private func born(_ months: Int) -> Date { Calendar.current.date(byAdding: .month, value: -months, to: now)! }

    private func asked(_ question: String, months: Int = 8, names: [String] = ["Mia"]) -> [String] { FoodAdvice.lines(for: question, names: names, birthDate: born(months), on: now) }

    func testAskHasTheLinesForWhatItIsAsked() {
        XCTAssertEqual(asked("Can Mia have honey?"), [Guidance.honey, Guidance.afterHoney])
        XCTAssertEqual(asked("she ate some honey nut cheerios"), [Guidance.honey, Guidance.afterHoney])
        XCTAssertEqual(asked("when can she have cow's milk"), [Guidance.cowsMilk])
        XCTAssertEqual(asked("can she drink apple juice?"), [Guidance.juice])
        XCTAssertEqual(asked("can I give her water?", months: 3), [Guidance.water])
        for question in ["how much water can she have", "does she need water when it's hot", "is water safe for her", "she drank some water"] { XCTAssertEqual(asked(question), [Guidance.water], question) }
        XCTAssertEqual(asked("are grapes ok?", months: 20), [Guidance.chokingFoods])
        XCTAssertEqual(asked("What foods should I avoid?"), [Guidance.honey, Guidance.afterHoney, Guidance.cowsMilk, Guidance.juice, Guidance.water, Guidance.chokingFoods])
        XCTAssertEqual(asked("what can't she eat yet", months: 30), [Guidance.chokingFoods])
        XCTAssertEqual(asked("Can she have honey?", months: 13), [])
    }

    func testAskSaysNothingOfThemOtherwise() {
        for question in ["How did Mia sleep last night?", "how much milk did she have today", "is the bath water too hot", "how much water do I mix with the formula", "When did she last eat?", "what has she not eaten today",
                         "is she eating enough", "what should I do if she can't eat", "her food is not staying down", "what medicine can't I give her", "how long can a bottle of breast milk sit out"] {
            XCTAssertEqual(asked(question), [], question)
        }
        XCTAssertEqual(asked("How did Honey sleep?", names: ["Honey"]).count, 2, "a name between other words may be the food: one true line too many")
    }

    /// Without the model there was "Nothing on the Guide's list matched those words", and the list of when to call.
    func testWithoutTheModelTheGuideAnswers() {
        let foods = asked("Can she have honey?"), stage = Guidance.stage(forAgeDays: 250)
        let reply = AskSafety.guideReply(for: "Can she have honey?", stage: stage, ageDays: 250, foods: foods, in: .unitedStates)
        XCTAssertTrue(reply.list.isEmpty)
        XCTAssertFalse(reply.text.contains("Nothing on"))
        XCTAssertTrue(reply.text.contains(AskSafety.ifWorried))
        XCTAssertFalse(AskSafety.guideReply(for: "Can she have honey?", stage: stage, ageDays: 250, in: .unitedStates).list.isEmpty, "nothing was found")
    }

    /// The model reads the short form at the ages it is for, and the rules when a line is above its answer.
    func testTheModelIsToldToo() {
        func data(_ months: Int) -> String { AskContext.build(babyName: "Mia", birthDate: born(months), entries: [], unit: .ounces, now: now, in: .unitedStates) }
        XCTAssertTrue(data(7).contains("Not yet: honey, juice or cow's milk to drink before 12 months; whole grapes"))
        XCTAssertTrue(data(14).contains("Not yet: whole grapes"))
        XCTAssertFalse(data(1).contains("Not yet: "))
        XCTAssertTrue(AskContext.prompt(data: "", after: [], food: true).contains(AskContext.foodRules))
        XCTAssertFalse(AskContext.prompt(data: "", after: []).contains(AskContext.foodRules))
    }

    /// As `AskOlderEntriesTests.testAFullLogStillFitsTheModel`, for a newborn whose weights have a line of their own and a question with both kinds of rules.
    func testAFullLogStillFitsWithBoth() {
        let essay = String(repeating: "She was fussy after the bottle and again at bath time. ", count: 200)
        let evening = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 24, hour: 23, minute: 58))!, medicines = ["Vitamin D · 400 IU", "Infants' Tylenol · 160 mg / 5 ml", "Children's Motrin · 100 mg / 5 ml"]
        for stage in Guidance.stages {
            let birth = Calendar.current.date(byAdding: .day, value: -stage.ageDays.lowerBound, to: evening)!
            var entries: [LogEntry] = []
            for hour in 0..<(24 * 15) {
                let at = evening.addingTimeInterval(-Double(hour) * 3600)
                entries.append(looseEntry(.bottle, at: at) { $0.amountML = 96 })
                entries.append(looseEntry(.nursing, at: at, until: at.addingTimeInterval(1500)) { $0.note = essay })
                entries.append(looseEntry(.sleep, at: at.addingTimeInterval(-3000), until: at.addingTimeInterval(-1200)))
                for kind in [EntryKind.note, .milestone, .medicine, .temperature, .vaccine, .checkup, .growth, .tummyTime, .solid] {
                    entries.append(looseEntry(kind, at: at.addingTimeInterval(-60), until: kind == .tummyTime ? at.addingTimeInterval(600) : nil) {
                        ($0.note, $0.label, $0.temperatureC, $0.weightGrams) = (essay, medicines[hour % medicines.count], 38.4, 3300)
                    })
                }
            }
            entries.append(looseEntry(.growth, at: Calendar.current.startOfDay(for: birth).addingTimeInterval(1)) { $0.weightGrams = 3500 })
            for region in HelpRegion.allCases {
                let data = AskContext.build(babyName: "Mina", birthDate: birth, entries: entries, unit: .milliliters, now: evening, in: region)
                XCTAssertLessThan(AskContext.prompt(data: data, after: [(essay, essay), (essay, essay), (essay, essay)], emergency: true, food: true).count, 10_700, "\(stage.id), \(region)")
            }
        }
    }
}
