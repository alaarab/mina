import XCTest
@testable import Mina

/// Ask about talking, tummy time and milestones: the Guide's own words, and
/// never a verdict on her.
final class AskDevelopmentTests: XCTestCase {
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 24, hour: 3, minute: 12))!

    private func born(months: Int, days: Int = 5) -> Date {
        Calendar.current.date(byAdding: DateComponents(month: -months, day: -days), to: now)!
    }

    private func find(_ question: String, months: Int = 5) -> AskDevelopment.Found? {
        AskDevelopment.find(for: question, birthDate: born(months: months), on: now)
    }

    private func reply(_ question: String, months: Int = 5) -> AskSafety.GuideReply {
        AskSafety.guideReply(for: question, stage: Guidance.stage(birthDate: born(months: months), on: now), development: find(question, months: months))
    }

    // MARK: Not doing it yet

    /// Each of these gets the Guide's own line and no model, which could say she's fine.
    func testNotYetAndStoppedShowTheGuidesLineWordForWord() {
        let questions = [
            "She isn't rolling over yet", "she isn\u{2019}t rolling yet", "Mina is not sitting up yet", "she doesnt smile", "she's 7 months and still not crawling",
            "My son hasn't said any words yet", "no words yet at 18 months", "still no babbling", "She won't make eye contact", "she doesn't respond to her name",
            "she never laughs", "She isn't doing that yet", "she's not doing much with her hands yet, doesn't grab toys", "She doesn't seem to want to crawl",
            "she can't hold her head up", "she has yet to walk", "she's not even trying to stand", "I don't think she's crawling yet", "we haven't heard her say mama",
            "I can't get her to laugh", "She stopped babbling", "she used to wave and now she doesn't", "She has lost words she had", "she doesn't point anymore",
            "She was smiling a lot and now she's stopped", "she stopped doing that", "she no longer looks at me", "Rolling over? not yet", "she only says two words",
            "she didn't roll over yet", "she isn't meeting her milestones", "she forgot how to clap", "she isn't walking on her own", "She won't take steps yet",
            "Should she be rolling over?", "should my baby be walking by now", "shouldn't she be talking", "what should she be doing at this age?", "What should a 4 month old be able to do",
            "When do babies start walking?", "when will she sit up", "what age do babies laugh", "is she supposed to be crawling", "how old are babies when they wave",
            "is she behind?", "Is she developmentally delayed", "Is she on track?", "is she a late talker", "could this be a speech delay", "is she developing normally",
            "is she hitting her milestones?", "signs of autism", "has she regressed?",
            "how many words should she have by now", "is she talking enough", "can she hear me?", "I can't tell if she can see", "why doesn't she turn when I call her",
            "is it normal that she crawls backwards",
        ]
        for question in questions {
            guard let found = find(question) else { XCTFail(question); continue }
            XCTAssertTrue(found.notYet, question)
            XCTAssertTrue(found.asWritten, "the model must not answer: \(question)")
            XCTAssertEqual(found.notYetLines.last, Development.ifNotYet, question)
            XCTAssertEqual(reply(question).notYet, found.notYetLines, question)
        }
    }

    /// Whatever the lists hold, or come to hold: "she doesn't" in front of any
    /// milestone has to bring up the line, and that milestone's own list.
    func testEveryMilestoneSheIsNotDoingIsNoticed() {
        // At 3 AM this is crying, which the warning signs have.
        let crying = ["calms down when you talk to her or pick her up", "calms down within 10 minutes after you leave her"]
        for list in Development.checklists {
            for item in list.milestones.flatMap(\.items) where !crying.contains(item) {
                let words = item.split(separator: ",")[0]   // "puts something in a container, like a block in a cup"
                for question in ["She never \(words)", "She no longer \(words)", "I don't think she \(words)"] {
                    XCTAssertEqual(find(question, months: list.month - 1)?.notYet, true, "\(question): add its words to AskDevelopment.skills")
                }
            }
        }
    }

    func testItNamesTheMilestoneAskedAboutHoweverOldSheIs() {
        let rolls = "By 6 months: rolls from her tummy to her back."
        for months in [1, 5, 8, 14] { XCTAssertEqual(find("She isn't rolling over yet", months: months)?.milestones, [rolls], "\(months) months") }
        XCTAssertEqual(find("should she be walking?", months: 13)?.milestones, [
            "By 1 year: walks while holding furniture.", "By 15 months: takes a few steps on her own.", "By 18 months: walks without holding on to anyone or anything.",
        ])
        let all = find("is she behind?", months: 5)?.milestones ?? []
        XCTAssertEqual(all.count, 4, "no skill named, so the whole list for her age, by area")
        for item in Development.checklists[2].milestones.flatMap(\.items) { XCTAssertTrue(all.contains { $0.contains(item) }, item) }
        XCTAssertTrue(all.allSatisfy { $0.hasPrefix("By 6 months, ") })
    }

    /// Shown for the log's own questions, the line would frighten people, and it
    /// would cost them the answer.
    func testQuestionsForTheLogStillGoToTheModel() {
        let questions = [
            "How is her sleep trending?", "Is she eating enough for her age?", "Anything I should mention to the pediatrician?", "What was her longest stretch this week?",
            "She hasn't pooped yet today", "she isn't sleeping through the night yet", "why won't she nap", "she stopped nursing on the left", "she hasn't eaten since 2",
            "is she behind on milk today", "Is she on track for her milk goal?", "is this the 4 month sleep regression", "her sleep has regressed", "She doesn't like the bottle anymore",
            "I don't talk to the doctor until Monday, what should I bring?", "When did she last roll over?", "what milestones has she hit so far?", "She stopped crying",
            "when should we start solids", "should I wake her to feed", "she can't stand the bottle", "she isn't hungry", "did she reach her goal yesterday", "is her poop normal",
            "no wet diapers since noon", "she isn't gaining weight", "should she be sleeping through the night?", "when will she sleep through the night", "She doesn't look tired",
            "I'm not playing music at night, is she sleeping worse?", "we stopped walking her to sleep",
            "She won't take the bottle from me", "she isn't on track for her feeds", "how much tummy time did she have yesterday",
            "why won't she sleep after we play",
        ]
        for question in questions { XCTAssertNil(find(question), question) }
        XCTAssertEqual(find("she doesn't like sitting in her car seat")?.notYet, false)
    }

    /// The one line that matters there is in the tummy note.
    func testSleepingOnHerTummyGetsTheNoteThatSaysBack() {
        for question in ["she sleeps on her tummy, is that ok?", "she rolls onto her tummy asleep"] {
            let found = reply(question)
            XCTAssertEqual(found.notes.map(\.id), ["tummy"], question)
            XCTAssertTrue(found.notes[0].tryThis.contains("For sleep, she goes on her back"))
            XCTAssertTrue(found.ideas.isEmpty, "nothing about toys")
        }
    }

    // MARK: A warning sign comes first

    func testAWarningSignComesBeforeAnythingAboutDevelopment() {
        let stopped = reply("She stopped smiling and has a fever")
        XCTAssertEqual(stopped.help, AskSafety.help(for: "fever", stage: Guidance.stage(forAgeDays: 160)))
        XCTAssertFalse(stopped.help.isEmpty)
        XCTAssertEqual(stopped.notYet, [Development.ifNotYet])
        XCTAssertTrue(stopped.ideas.isEmpty && stopped.notes.isEmpty, "no games for a baby who may be ill")
        XCTAssertTrue(stopped.text.contains(AskSafety.ifWorried))
        // Can't be woken, not "ask about screening".
        for question in ["She isn't responding", "she stopped responding to me", "she's not moving"] {
            XCTAssertTrue(reply(question).help.contains { $0.hasPrefix("Won't wake") }, question)
        }
        for question in ["she doesn't respond to her name", "she won't take a few steps yet"] { XCTAssertEqual(reply(question).help, [AskSafety.ifWorried], question) }
    }

    /// The Guide has no line for a fall or a swallowed bead, and "Follow her
    /// lead. If she's interested, it's working." isn't one.
    func testAHurtBabyIsNeverAnsweredWithPlay() {
        for question in ["She fell off the bed rolling over", "she swallowed part of a toy", "she's choking on a toy", "she hit her head climbing", "she's having a reaction to peanut",
                         "She has hives after egg", "she vomited after eating peanut butter", "she had a seizure while playing", "her tummy hurts when she sits", "there's a rash on her tummy",
                         "she put a battery in her mouth while playing"] {
            XCTAssertNil(find(question), question)
            XCTAssertFalse(reply(question).emergencies.isEmpty && reply(question).help.isEmpty && reply(question).list.isEmpty, "shows when to get help: \(question)")
        }
        let arm = reply("she isn't moving her arm since she fell")
        XCTAssertEqual(arm.notYet, [Development.ifNotYet])
        XCTAssertEqual(arm.list, Guidance.whenToGetHelp(Guidance.stage(forAgeDays: 160)))
        XCTAssertEqual(arm.emergencies.map(\.id), ["head", "limb"])
        XCTAssertTrue(arm.text.contains(Emergencies.ifInDanger))
        XCTAssertTrue(arm.notes.isEmpty)
    }

    /// The hotline can't wait for a model, or depend on her age.
    func testAParentInTroubleGetsTheNoteWithTheHotline() {
        for question in ["I think I have postpartum depression", "I'm so depressed", "I'm scared I might hurt her", "I want to kill myself", "I can't do this anymore"] {
            for months in [0, 5, 20] {
                let found = find(question, months: months)
                XCTAssertEqual(found?.asWritten, true, question)
                XCTAssertTrue(found?.notes.first?.tryThis.contains("988") ?? false, question)
            }
        }
        XCTAssertNil(find("When is my postpartum checkup?"))
    }

    // MARK: How can I help her?

    func testQuestionsFindTheNotesForHerAge() {
        let expected: [(question: String, months: Int, notes: [String])] = [
            ("what can I do to help her talk?", 13, ["talk", "parentese"]), ("How do I help her talk?", 30, ["talk"]),
            ("is tummy time important?", 2, ["tummy"]), ("how much tummy time should she get", 5, ["tummy"]),
            ("When should I start reading to her?", 0, ["reading"]), ("Is TV ok for her?", 8, ["screens"]),
            ("When can she have peanut butter?", 5, ["allergens"]), ("will two languages confuse her?", 13, ["languages", "talk"]),
            ("She was born 6 weeks early, what does that change?", 3, ["early"]), ("Best toys for her age?", 8, ["play"]),
            ("How can I help her learn to walk?", 10, ["movement", "play"]), ("how do I help her crawl", 5, ["movement", "tummy"]),
            ("what can I do with her all day", 3, ["play", "talk"]), (AskDevelopment.starter, 1, ["play", "talk"]),
        ]
        for (question, months, notes) in expected {
            let found = find(question, months: months)
            XCTAssertEqual(found?.notes.map(\.id), notes, question)
            XCTAssertEqual(found?.asWritten, false, question)
        }
        XCTAssertNil(find("When can she have peanut butter?", months: 1), "that note starts with the 4-month list")
        XCTAssertNil(find("She played a lot today, is she eating enough?"))
    }

    func testTheStarterFindsSomethingToDoAtEveryAge() {
        for list in Development.checklists {
            let found = find(AskDevelopment.starter, months: list.month - 1)
            XCTAssertEqual(found?.ideas, list.ideas)
            XCTAssertFalse(found?.notes.isEmpty ?? true)
        }
        XCTAssertNotNil(AskDevelopment.find(for: AskDevelopment.starter, birthDate: nil))
    }

    /// Phones with no model: notes whole, as written, and no promise about her.
    func testWithoutTheModelTheNotesAreShownAsWritten() throws {
        let found = reply("is tummy time important?", months: 2)
        XCTAssertTrue(found.help.isEmpty && found.notYet.isEmpty && found.list.isEmpty)
        XCTAssertEqual(found.notes.map(\.id), ["tummy"])
        XCTAssertFalse(found.ideas.isEmpty)
        XCTAssertTrue(Set(found.ideas).isSubset(of: Development.checklist(birthDate: born(months: 2), on: now).ideas))
        for question in ["is tummy time important?", "she isn't smiling", "is she behind?", "she hates tummy time and screams"] {
            let text = reply(question, months: 2).text
            for verdict in ["she's fine", "she is fine", "normal", "behind", "on track", "don't worry"] { XCTAssertFalse(text.lowercased().contains(verdict), text) }
        }
    }

    // MARK: What the model is told

    /// "A link, not proof" and "ask her clinician first" are the ends of notes:
    /// the first things a cut would lose.
    func testTheModelGetsEachNoteWhole() {
        for list in Development.checklists {
            for note in Development.notes(month: list.month) {
                let data = AskDevelopment.data(AskDevelopment.Found(notes: [note])).joined(separator: "\n")
                for part in [note.evidence.rawValue, note.found, note.howSure, note.tryThis] { XCTAssertTrue(data.contains(part), note.id) }
            }
        }
        XCTAssertTrue(AskDevelopment.rules.contains(Development.Evidence.linked.rawValue), "the rule has to name the label the notes carry")
    }

    /// The same 4,096 tokens as everything else (`testNeverOutgrowsTheModelsWindow`).
    func testNotesFitTheModelsWindowAtEveryAge() throws {
        let essay = String(repeating: "She was fussy after the bottle and again at bath time. ", count: 40)
        func ago(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Calendar.current.date(byAdding: .day, value: -day, to: now)!)!
        }
        var entries: [LogEntry] = []
        for day in 0...14 {
            for hour in 0..<24 where ago(day, hour, 55) <= now {
                entries.append(looseEntry(.bottle, at: ago(day, hour)) { $0.amountML = 96 })
                entries.append(looseEntry(.nursing, at: ago(day, hour), until: ago(day, hour, 25)) { $0.note = essay })
                entries.append(looseEntry(.sleep, at: ago(day, hour, 25), until: ago(day, hour, 55)))
                entries.append(looseEntry(.tummyTime, at: ago(day, hour, 10), until: ago(day, hour, 15)))
                entries.append(looseEntry(.note, at: ago(day, hour)) { $0.note = essay })
                entries.append(looseEntry(.medicine, at: ago(day, hour)) { $0.label = "Vitamin D · 400 IU"; $0.note = essay })
            }
        }
        let questions = [AskDevelopment.starter, "how do I help her talk?", "is tummy time important?", "two languages?", "reading and screens", "peanut or egg first?",
                         "born 8 weeks early, how do I help her crawl", "toys that help her learn to talk and walk"]
        let history = Array(repeating: (question: essay, answer: essay), count: 5)
        for list in Development.checklists {
            let longest = questions.compactMap { find($0, months: list.month - 1) }.max { AskDevelopment.data($0).joined().count < AskDevelopment.data($1).joined().count }
            let found = try XCTUnwrap(longest)
            let data = AskContext.build(babyName: "Mina", birthDate: born(months: list.month - 1), entries: entries, unit: .ounces, now: now, development: found)
            let prompt = AskContext.prompt(data: data, after: history, development: found)
            XCTAssertLessThan(prompt.count, 10_000, list.age)
            XCTAssertTrue(prompt.contains(AskDevelopment.rules))
            for note in found.notes { XCTAssertTrue(prompt.contains(note.howSure) && prompt.contains(note.tryThis), note.id) }
            XCTAssertTrue(data.contains("This week, the 7 days before today: average"), "the averages stay")
            XCTAssertFalse(data.contains("Daily totals"))
            XCTAssertTrue(data.contains("Medicine isn't listed here"), "left out must not read as none given")
        }
    }

    func testAnOrdinaryQuestionCarriesNoNotes() {
        let data = AskContext.build(babyName: "Mina", birthDate: born(months: 5), entries: [], unit: .ounces, now: now)
        XCTAssertFalse(data.contains("Development notes"))
        XCTAssertFalse(AskContext.prompt(data: data, after: []).contains(AskDevelopment.rules))
    }

    /// "Is she getting enough tummy time?" had nothing in the log to go by.
    func testTummyTimeIsAddedUpByDay() {
        let midnight = Calendar.current.startOfDay(for: now)
        func session(_ hours: Double, _ minutes: Double) -> LogEntry {
            looseEntry(.tummyTime, at: midnight.addingTimeInterval(hours * 3600), until: midnight.addingTimeInterval(hours * 3600 + minutes * 60))
        }
        let data = AskContext.build(babyName: "Mina", birthDate: born(months: 2), entries: [session(1, 5), session(-10, 10), session(-6, 8), session(-24 * 9, 30)], unit: .ounces, now: now)
        let line = data.components(separatedBy: "\n").first { $0.hasPrefix("Tummy time logged") }
        let yesterday = midnight.addingTimeInterval(-3600).formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        XCTAssertEqual(line, "Tummy time logged this week, on the days with any: today so far 5m; \(yesterday) 18m.")
    }
}
