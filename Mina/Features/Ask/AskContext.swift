import CoreData
import Foundation

/// Builds the text the on-device model reasons over: her age, the stage
/// guidance, and two weeks of the log. A small model misreads a table and can't
/// do sums, so the averages, the longest stretch and "how long ago" are worked
/// out here and it only has to quote them. Pure, so it's tested.
enum AskContext {
    /// Full days before today: this week, and last week to hold it against.
    static let days = 14

    /// How far back `build` reads. One day more than it reports, so the night
    /// she was already asleep at the first midnight is counted.
    static func start(now: Date = .now) -> Date {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: -(days + 1), to: today) ?? today
    }

    /// Everything from `start` on, and the newest of what is months apart: the last
    /// checkup, or fever, was missing from two weeks, and read as never. Throws, for
    /// a log that can't be read isn't one with nothing in it.
    static func entries(for baby: Baby, in context: NSManagedObjectContext, now: Date = .now) throws -> [LogEntry] {
        let start = start(now: now)
        var entries = try context.fetch(LogEntry.request(for: baby, from: start))
        // One more temperature than shown, to say when there are more in History.
        for (kind, limit) in [(EntryKind.temperature, 4), (.medicine, 5), (.growth, 3), (.vaccine, 3), (.checkup, 3), (.milestone, 6)] {
            let request = LogEntry.request()
            request.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@ AND startedAt < %@", baby, kind.rawValue, start as NSDate)
            request.fetchLimit = limit
            entries += try context.fetch(request)
        }
        let fever = LogEntry.request()
        fever.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@ AND startedAt < %@ AND temperatureC >= %@",
                                      baby, EntryKind.temperature.rawValue, start as NSDate, NSNumber(value: EntryInput.minimumFeverC))
        fever.fetchLimit = 1
        entries += try context.fetch(fever).filter { !entries.contains($0) }
        // "When did she last have Tylenol?" can be behind weeks of vitamin D, and be called Panadol there.
        for medicine in Medicines.all {
            let request = LogEntry.request()
            request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
                NSPredicate(format: "baby == %@ AND kindRaw == %@", baby, EntryKind.medicine.rawValue),
                NSCompoundPredicate(orPredicateWithSubpredicates: medicine.names.map { NSPredicate(format: "label CONTAINS[cd] %@", $0) }),
            ])
            request.fetchLimit = 1
            entries += try context.fetch(request).filter { !entries.contains($0) }
        }
        // Her last weight, which the milk target goes by: the three above can all be of her head.
        let weighed = LogEntry.request()
        weighed.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@ AND weightGrams > 0", baby, EntryKind.growth.rawValue)
        weighed.fetchLimit = 1
        entries += try context.fetch(weighed).filter { !entries.contains($0) }
        // And what it is held against, which can be the fourth weight back.
        if let birthDate = baby.birthDate {
            let atBirth = LogEntry.request(for: baby, from: birthDate.addingTimeInterval(-2 * 86_400), to: birthDate.addingTimeInterval(4 * 86_400))
            entries += try context.fetch(atBirth).filter { $0.kind == .growth && $0.weightGrams > 0 && !entries.contains($0) }
        }
        return entries
    }

    /// `entries` is what `entries(for:in:now:)` gives, in any order. A question
    /// about her development gets its notes from the guide; medicine and the days
    /// behind the averages make room. `custom` is what her parents set as goals, and `atHerAge` what
    /// `AskAtHerAge` found: her teeth, her car seat and her shots aren't in the stage notes.
    static func build(babyName: String, birthDate: Date?, entries: [LogEntry], unit: VolumeUnit, now: Date = .now, custom: [Goal.Kind: Double] = [:], development: AskDevelopment.Found? = nil, atHerAge: [String] = [], in region: HelpRegion) -> String {
        // Also what is a few minutes ahead: the other phone's clock can be, and everywhere else that feed is in the log.
        let log = entries.filter { $0.startedAt != nil }
            .sorted { ($0.startedAt ?? .distantPast) > ($1.startedAt ?? .distantPast) }
        let stage = birthDate.map { Guidance.stage(birthDate: $0, on: now) }
        let ageDays = birthDate.map { ChildAge.days(birthDate: $0, on: now) }

        var lines = ["It is now \(stamp(now)).", "Baby: \(babyName), \(ChildAge.description(birthDate: birthDate, on: now))."]
        lines.append("The log below starts on \(day(start(now: now))), with only the newest temperatures, medicine, growth, visits and milestones from before.")
        if let development { lines += AskDevelopment.data(development) }
        if let stage { lines += guide(stage, ageDays: ageDays, unit: unit, region: region, foods: development == nil) }
        let notes = lines.joined(separator: "\n"), more = atHerAge.filter { !notes.contains($0) }
        if !more.isEmpty { lines += ["What the Guide says on what was asked:"] + more }
        lines += targets(stage: stage, ageDays: ageDays, weighed: log.first { $0.kind == .growth && $0.weightGrams > 0 }, birth: BirthWeight.find(in: log, birthDate: birthDate), nurses: Logbook.mostlyNurses(log, now: now), custom: custom, unit: unit, now: now)
        lines += latest(log, unit: unit, now: now)
        let weight = weight(log, birthDate: birthDate, now: now)
        lines += weight
        lines += estimates(log, stage: stage, ageDays: ageDays, isUnderBirthWeight: Goals.isUnderBirthWeight(LoggedWeight.newest(of: log, birthDate: birthDate), ageDays: ageDays, now: now), now: now)
        lines += totals(log, birthDate: birthDate, unit: unit, now: now, everyDay: development == nil)
        lines += tummyTime(log, now: now)

        func section(_ title: String, _ kinds: Set<EntryKind>?, limit: Int, length: Int) {
            let all = log.filter { kinds?.contains($0.kind) ?? true }
            guard !all.isEmpty else { return }
            var rows = Array(all.prefix(limit))
            if let kinds, kinds.count > 1, all.count > limit {
                let latest = kinds.compactMap { kind in all.firstIndex { $0.kind == kind } }
                let rest = all.indices.lazy.filter { !latest.contains($0) }.prefix(limit - latest.count)
                rows = (latest + rest).sorted().map { all[$0] }
            }
            // Cut without a word, four of seven doses were all there were.
            lines.append(title + ", newest first" + (all.count > limit ? " (more in History):" : ":"))
            lines += rows.map { "\(stamp($0.startedAt ?? now)): \(text($0, in: log, unit: unit, now: now, length: length))" }
        }
        // Apart, or a sick day's readings push out the last visit, and a daily vitamin D last week's fever.
        lines.append(fever(log, now: now))
        section("Temperatures", [.temperature], limit: 3, length: 50)
        // The line on her weight takes the room of two of these.
        section("Growth, vaccines and visits", [.growth, .vaccine, .checkup], limit: weight.isEmpty ? 5 : 3, length: 50)
        if development == nil {
            let doses = log.filter { $0.kind == .medicine }, recent = doses.filter { now.timeIntervalSince($0.startedAt ?? .distantPast) < 86_400 }
            if doses.isEmpty { lines.append("No medicine is logged. That isn't proof that none was given.") }
            // One parent's Tylenol is the other's acetaminophen, and a small model can't be left to know or count that.
            let known = Medicines.all.compactMap { medicine -> String? in
                func isIt(_ entry: LogEntry) -> Bool { Medicines.named(in: entry.label ?? "").contains(medicine) }
                guard let last = doses.first(where: isIt), let at = last.startedAt else { return nil }
                return "\(medicine.names.joined(separator: "/")): \(recent.filter(isIt).count) logged in 24 hours, last \(text(last, in: log, unit: unit, now: now, length: 26)), \(stamp(at)) (\(Format.ago(from: at, to: now)))."
            }
            lines += known
            // Those lines take the room of a few of these.
            section("Medicine" + (recent.isEmpty ? "" : ", \(Format.count(recent.count, "entry", "entries")) in the last 24 hours"), [.medicine], limit: min(max(4, recent.count), 9 - known.count * 5 / 2), length: 44)
        } else {
            lines.append("Medicine isn't listed here. If asked about it, say to look in History.")
        }
        section("Notes", [.note], limit: 4, length: 100)
        section("Milestones", [.milestone], limit: 4, length: 50)
        section("Most recent entries of any kind", nil, limit: 6, length: 50)
        return lines.joined(separator: "\n")
    }

    static let instructions = """
    You are a calm, practical helper in a family's baby and toddler log, answering a parent's questions about it. \
    Use only the data and the stage notes. Cite the numbers and days you used. Keep answers under 120 words. \
    Quote the averages and times given; do not work out your own. Today is not over: never judge its totals against a whole day. \
    A day with nothing logged means nobody wrote it down, not that nothing happened; one marked partly logged can't be compared either. \
    Use concerns from the provided age-specific stage notes. Do not apply newborn feeding or diaper thresholds to toddlers. If something looks concerning, say to contact the pediatrician. \
    If the question touches anything under "When to get help", say that first. \
    Never diagnose, never give a medicine dose or say when the next is due, and never tell a parent that a symptom can wait. If the data doesn't answer the question, say so and point to History; never say something never happened.
    """

    /// The Guide's lines on whom to call are above the answer, so it must not talk her parent out of it.
    static let emergencyRules = "The parent may be describing an emergency, and the app already shows whom to call above your answer. Never say that she is fine, that it can wait or how to treat her. Answer only what they ask about the log, in a sentence or two."

    /// So are its lines on a food she was asked about.
    static let foodRules = "The app already shows above your answer what the Guide keeps from her at this age, of the foods and drinks asked about. Never say that she can have any of them yet, or that some won't hurt."

    /// And those on how she sleeps.
    static let sleepRules = "The app already shows above your answer what the Guide says about safe sleep, for what was asked. Never say that she can sleep any other way, not for a short while, not if someone watches, and not from some age on."

    /// The whole of what the model is given with a question.
    static func prompt(data: String, after turns: [(question: String, answer: String)], development: AskDevelopment.Found? = nil, emergency: Bool = false, food: Bool = false, sleep: Bool = false) -> String {
        // One turn fewer makes room for the rules, of each kind.
        let history = history(Array(turns.suffix(3 - (emergency ? 1 : 0) - (food ? 1 : 0) - (sleep ? 1 : 0))))
        return instructions + (development == nil ? "" : "\n" + AskDevelopment.rules) + (emergency ? "\n" + emergencyRules : "") + (food ? "\n" + foodRules : "") + (sleep ? "\n" + sleepRules : "") + "\n\nDATA:\n" + data
            // Ask can be left open for hours: "she ate 20 minutes ago" is still in there.
            + (history.isEmpty ? "" : "\n\nEARLIER IN THIS CHAT (its times and numbers are old, use DATA):\n" + history)
    }

    /// The last few turns as text, so "and last week?" still lands. Every
    /// question starts a new session: its numbers are then current even if the
    /// other phone logged something since, and a long chat can't outgrow the
    /// model's small window.
    static func history(_ turns: [(question: String, answer: String)]) -> String {
        turns.suffix(3).map { "Parent: \(clip($0.question, to: 200))\nYou: \(clip($0.answer, to: 400))" }.joined(separator: "\n")
    }

    // MARK: Sections

    private static func guide(_ stage: GuideStage, ageDays: Int?, unit: VolumeUnit, region: HelpRegion, foods: Bool) -> [String] {
        // Today's number, as Today and the goals have it: in the first week it climbs daily.
        let wet = stage.wetDiapers(ageDays: ageDays).map { "\($0)+ wet" } ?? stage.expectation.wetText()
        var lines = [
            "Stage: \(stage.title). Milk feeds: \(stage.expectation.feedsText()); bottle amount: \(stage.expectation.perFeedText(unit: unit)); wet diapers: \(wet); sleep: \(stage.expectation.sleepText()).",
            "Feeding notes: " + stage.feeding.joined(separator: " "),
            "Sleep notes: " + stage.sleep.joined(separator: " "),
            "Watch for: " + stage.watchFor.joined(separator: " "),
        ]
        if foods { lines += notYet(stage) }
        lines.append("When to get help: " + help(stage, in: region))
        return lines
    }

    /// `Guidance.notYet` in fewer characters, or "what can I give her for breakfast?" is answered with honey.
    static func notYet(_ stage: GuideStage) -> [String] {
        let lines = Guidance.notYet(stage)
        guard lines.contains(Guidance.chokingFoods) else { return [] }
        let toFirstBirthday = lines.contains(Guidance.honey) ? "honey, juice or cow's milk to drink before 12 months; " : ""
        return ["Not yet: \(toFirstBirthday)whole grapes, hot dogs, nuts, seeds, popcorn, hard or sticky candy or raw vegetables before 4 years."]
    }

    /// The Guide's lines in fewer characters. A question about one shows it in full above the answer.
    private static func help(_ stage: GuideStage?, in region: HelpRegion) -> String {
        let lines = stage?.startMonth == nil ? inBrief(stage).map(region.text) : region.whenToGetHelp(stage)
        return [("emergency department", "ER"), ("call her pediatrician", "pediatrician"), ("call 911", "911"), ("call emergency services", "emergency"), ("emergency services", "emergency")]
            .reduce(lines.joined(separator: " ")) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }

    /// `Guidance.whenToGetHelp` before six months, line by line.
    static func inBrief(_ stage: GuideStage?) -> [String] {
        guard let stage, !stage.isUnderThreeMonths else { return inBrief }
        return ["Rectal 100.4°F (38°C) or higher: pediatrician within 24 hours. Higher than 104°F (40°C): pediatrician now."] + inBrief.dropFirst()
    }

    /// `Guidance.callTheDoctor`, line by line. The model's window has no room for it in full.
    static let inBrief = [
        "Rectal 100.4°F (38°C) or higher under 3 months: call right away, day or night, before any fever medicine.",
        "After day 5, under 6 wet diapers a day or none in over 8 hours; dark urine, dry mouth or sunken soft spot: pediatrician now. Sunken eyes or lethargy too: 911.",
        "Won't wake for feeds, or refuses two in a row: pediatrician now. Hard to wake: ER now. Can't be woken: 911.",
        "Breathing fast: pediatrician now. Trouble breathing, grunting, flaring nostrils or ribs pulling in: 911.",
        "Blue or grey lips, tongue or face: 911.",
        "Forceful vomiting or blood in stool: pediatrician now. Green vomit: ER now. Vomiting blood, or lots in stool: 911.",
        "Yellow skin deepening or spreading, yellow eyes, or any yellow in her first 24 hours: pediatrician now. Poor feeding or hard to wake too: ER now.",
        "White, gray, pale yellow, red or black stool after meconium: pediatrician now.",
        "Crying nonstop over 2 hours, when touched, moved or held, or an odd cry: pediatrician now. Odd cry in month one, or crying when touched or moved from 3 months: ER now.",
    ]

    /// The same targets Today shows, so Ask can't contradict a pediatrician's plan.
    private static func targets(stage: GuideStage?, ageDays: Int?, weighed: LogEntry?, birth: BirthWeight?, nurses: Bool, custom: [Goal.Kind: Double], unit: VolumeUnit, now: Date) -> [String] {
        let targets = Goals.targets(for: stage, ageDays: ageDays, weightGrams: weighed?.weightGrams, weighedAt: weighed?.startedAt, birth: birth, nurses: nurses, custom: custom, now: now)
        let parts = Goal.Kind.allCases.compactMap { kind -> String? in
            guard let target = targets[kind] else { return nil }
            let number = VolumeUnit.trim(target), text: String
            switch kind {
            case .feeds: text = "\(number) milk feeds"
            case .volume: text = "\(VolumeUnit.trim(unit.display(ml: target).rounded())) \(unit.symbol) of milk"
            case .wet: text = "\(number) wet"
            case .dirty: text = "\(number) dirty"
            case .sleep: text = "\(number)h of sleep"
            case .feedGap: text = "no more than \(number)h between feeds"
            }
            return custom[kind] == nil ? text : text + " (set by her parents)"
        }
        return parts.isEmpty ? [] : ["Targets for a whole day: " + parts.joined(separator: ", ") + "."]
    }

    private static func latest(_ log: [LogEntry], unit: VolumeUnit, now: Date) -> [String] {
        func last(_ name: String, _ matches: (LogEntry) -> Bool) -> String? {
            guard let entry = log.first(where: matches), let at = entry.startedAt else { return nil }
            return "\(name): \(text(entry, in: log, unit: unit, now: now, length: 60)), \(stamp(at)) (\(Format.ago(from: at, to: now)))."
        }
        var lines = [last("Last milk feed") { $0.kind.isFeed } ?? "No milk feeds logged in the last \(days) days."]
        lines += [last("Last wet diaper") { $0.kind == .diaper && $0.diaper != .dirty },
                  last("Last dirty diaper") { $0.kind == .diaper && ($0.diaper == .dirty || $0.diaper == .both) },
                  last("Last food") { $0.kind == .solid }].compactMap { $0 }
        if let started = OpenTimers.running(.sleep, in: log)?.startedAt {
            if now.timeIntervalSince(started) > OpenTimers.forgottenAfter {
                lines.append("Her sleep timer was started \(stamp(started)) and never stopped, so nobody logged when she woke.")
            } else {
                lines.append("Asleep now, since \(stamp(started)) (\(Format.duration(now.timeIntervalSince(started)))).")
            }
        } else if let sleep = log.first(where: { $0.kind == .sleep && $0.endedAt != nil }), let started = sleep.startedAt, let ended = sleep.endedAt {
            lines.append("Awake since \(stamp(ended)) (\(Format.ago(from: ended, to: now))), after sleeping \(Format.duration(ended.timeIntervalSince(started))).")
        }
        return lines
    }

    /// "Is she gaining enough?" is no sum for a small model either. As the growth
    /// sheet says it, and only while her newest weight is still what she weighs.
    private static func weight(_ log: [LogEntry], birthDate: Date?, now: Date) -> [String] {
        guard let newest = log.first(where: { $0.kind == .growth && $0.weightGrams > 0 }), let at = newest.startedAt, ChildAge.days(birthDate: at, on: now) <= Goals.daysAWeightHolds,
              let advice = WeightAdvice(grams: newest.weightGrams, on: at, birth: BirthWeight.find(in: log, birthDate: birthDate), birthDate: birthDate) else { return [] }
        return ["Last weight, \(day(at)): \(advice.brief), \(advice.birth)." + (advice.advice.isEmpty ? "" : " " + advice.advice)]
    }

    /// "When did she last have a fever?" is not for a small model to pick out of
    /// readings, by the same line the temperature sheet draws.
    private static func fever(_ log: [LogEntry], now: Date) -> String {
        let readings = log.filter { $0.kind == .temperature && $0.temperatureC > 0 }
        guard !readings.isEmpty else { return "No temperature is logged." }
        let unit = Prefs.bodyUnit
        guard let last = readings.first(where: { EntryInput.isFever(celsius: $0.temperatureC, unit: unit) }), let at = last.startedAt else { return "No logged temperature is a fever." }
        return "Last temperature that is a fever: \(Measure.temperature(celsius: last.temperatureC, unit: unit)), \(stamp(at)) (\(Format.ago(from: at, to: now)))."
    }

    /// What Today predicts, from the same feeds and sleeps, so the two agree.
    private static func estimates(_ log: [LogEntry], stage: GuideStage?, ageDays: Int?, isUnderBirthWeight: Bool, now: Date) -> [String] {
        let calendar = Calendar.current
        let yesterday = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now)) ?? now
        let recent = log.filter { ($0.startedAt ?? .distantPast) >= yesterday }
        var lines: [String] = []
        if let feed = Predictor.nextFeed(feedTimes: log.filter { $0.kind.isFeed }.compactMap(\.startedAt), stage: stage, isUnderBirthWeight: isUnderBirthWeight, now: now) {
            lines.append("Mina's estimate of the next feed: \(stamp(feed.expectedAt)), going by \(feed.basis).")
        }
        if OpenTimers.running(.sleep, in: recent) == nil,
           let nap = Predictor.nextNap(lastWake: recent.filter { $0.kind == .sleep }.compactMap(\.endedAt).max(), ageDays: ageDays, now: now, stage: stage) {
            lines.append("Mina's estimate of the next nap: \(stamp(nap.expectedAt)), a guess from her age.")
        }
        return lines
    }

    private static func totals(_ log: [LogEntry], birthDate: Date?, unit: VolumeUnit, now: Date, everyDay: Bool) -> [String] {
        let stats = TrendMath.stats(entries: log, days: days + 1, now: now)
        guard let today = stats.last, let first = stats.firstIndex(where: hasEntries) else {
            return ["Nothing has been logged in the last \(days) days."]
        }
        let before = Array(stats.dropLast())
        var lines: [String] = []
        if everyDay {
            lines.append("Daily totals, oldest first:")
            // Named, not left to be worked out: just after midnight, "yesterday" is the day that felt like today.
            lines += stats[first...].dropLast().map { stat in
                (stat.day == before.last?.day ? "Yesterday, " : "") + "\(day(stat.day)): " + (hasEntries(stat) ? row(stat, unit: unit) + (stat.isFull ? "" : " (partly logged)") : "nothing logged")
            }
        }
        lines.append("Today so far, \(day(today.day)), which began \(Format.ago(from: today.day, to: now)): \(hasEntries(today) ? row(today, unit: unit) : "nothing logged yet")")
        lines.append("This week, the 7 days before today: \(average(before.suffix(7), unit: unit) ?? "no fully logged day, so no average").")
        if let average = average(before.dropLast(7), unit: unit) { lines.append("Last week, the 7 days before those: \(average).") }
        let long = LongSleep.find(in: log, birthDate: birthDate, from: before.suffix(7).first?.day ?? today.day, answered: Prefs.defaults.string(forKey: LongSleep.answeredKey) ?? "", now: now)
        if let longest = stats.suffix(8).filter({ $0.longestSleep > 0 }).max(by: { $0.longestSleep < $1.longestSleep }) {
            lines.append("Longest single sleep in that week and today: \(Format.duration(longest.longestSleep)), starting \(day(longest.day))."
                + (long.contains { Calendar.current.isDate($0.start, inSameDayAs: longest.day) } ? " Very long for one sleep: its timer may have run on." : ""))
        }
        if stats.contains(where: { $0.summary.nursingCount > 0 }) {
            lines.append("Nursing has no measured amount, so bottle totals are not all the milk she had.")
        }
        return lines
    }

    /// Nothing else here counts it, and the guide suggests minutes a day.
    private static func tummyTime(_ log: [LogEntry], now: Date) -> [String] {
        let calendar = Calendar.current, today = calendar.startOfDay(for: now)
        let sessions = log.filter { $0.kind == .tummyTime && ($0.duration(now: now) ?? 0) >= 60 }
        let days = (0...7).compactMap { back -> String? in
            guard let start = calendar.date(byAdding: .day, value: -back, to: today) else { return nil }
            let seconds = sessions.filter { $0.startedAt.map { calendar.isDate($0, inSameDayAs: start) } == true }.reduce(0) { $0 + ($1.duration(now: now) ?? 0) }
            return seconds > 0 ? "\(back == 0 ? "today so far" : day(start)) \(Format.duration(seconds))" : nil
        }
        return days.isEmpty ? [] : ["Tummy time logged this week, on the days with any: \(days.joined(separator: "; "))."]
    }

    // MARK: Wording

    private static func hasEntries(_ stat: DayStat) -> Bool {
        let s = stat.summary
        return s.feeds + s.foods + s.diapers > 0 || s.sleepSeconds > 0
    }

    private static func row(_ stat: DayStat, unit: VolumeUnit) -> String {
        let s = stat.summary
        var parts = [s.feeds > 0 ? Format.count(s.feeds, "milk feed") : "no milk feeds logged"]
        if s.bottleML > 0 { parts.append("\(unit.format(ml: s.bottleML)) by bottle") }
        if s.nursingSeconds >= 60 { parts.append("nursed \(Format.duration(s.nursingSeconds))") }
        if s.foods > 0 { parts.append(Format.count(s.foods, "food entry", "food entries")) }
        // A wet and dirty diaper is one diaper, so the two don't add up to the count.
        parts.append(s.diapers > 0 ? "\(Format.count(s.diapers, "diaper")) (\(s.wet) wet, \(s.dirty) dirty)" : "no diapers logged")
        if s.sleepSeconds > 0 { parts.append("slept \(Format.duration(s.sleepSeconds))" + (stat.longestSleep > 0 ? " (longest \(Format.duration(stat.longestSleep)))" : "")) }
        else { parts.append("no sleep logged") }
        return parts.joined(separator: ", ")
    }

    /// The numbers Trends, the report and the digest show, rounded the way
    /// Trends rounds them, so a parent never gets two answers for one week.
    private static func average(_ stats: ArraySlice<DayStat>, unit: VolumeUnit) -> String? {
        let typical = DayAverages(Array(stats))
        guard typical.days > 0 else { return nil }
        func number(_ value: Double) -> String {
            let text = String(format: "%.1f", value)
            return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
        }
        var parts = [typical.feeds > 0 ? "\(number(typical.feeds)) milk feeds" : "no milk feeds logged"]
        if typical.bottleML > 0 { parts.append("\(unit.format(ml: typical.bottleML)) by bottle") }
        if typical.nursingSeconds >= 60 { parts.append("nursed \(Format.duration(typical.nursingSeconds))") }
        if typical.foods > 0 { parts.append("\(number(typical.foods)) food entries") }
        parts.append(typical.diapers > 0 ? "\(number(typical.diapers)) diapers (\(number(typical.wet)) wet, \(number(typical.dirty)) dirty)"
            + (typical.diaperDays < typical.days ? " over the \(Format.count(typical.diaperDays, "day")) with diapers logged" : "") : "no diapers logged")
        if typical.sleepSeconds > 0 {
            let slept = stats.filter { $0.isFull && $0.summary.sleepSeconds > 0 }.count
            parts.append("\(Format.duration(typical.sleepSeconds)) of sleep" + (slept < typical.days ? " over the \(Format.count(slept, "day")) with sleep logged" : ""))
        }
        return "average a day \(parts.joined(separator: ", ")), from \(Format.count(typical.days, "fully logged day"))"
    }

    /// An entry as Today titles it, with the allergens or the note under it.
    private static func text(_ entry: LogEntry, in log: [LogEntry], unit: VolumeUnit, now: Date, length: Int) -> String {
        var parts = [entry.title(unit: unit, now: now)]
        if entry.endedAt == nil, entry.kind == .sleep || entry.kind == .nursing {
            if entry.kind == .nursing, OpenTimers.sideLog(of: entry).isEmpty {
                // Logged as over, just without a length.
                parts = ["Nursed" + (entry.side.map { " · \($0.title.lowercased())" } ?? "")]
            } else if entry !== OpenTimers.running(entry.kind, in: log) || now.timeIntervalSince(entry.startedAt ?? now) > OpenTimers.forgottenAfter {
                // Nobody stopped this one, so there is no length to quote: "Sleeping · 74h" isn't one.
                parts = ["\(entry.kind.title) timer, never stopped"]
            }
        }
        let allergens = entry.kind == .solid ? SolidMetadata.decode(entry.label).allergens : []
        if !allergens.isEmpty { parts.append("allergens: " + allergens.joined(separator: ", ")) }
        if entry.kind != .note, let note = entry.note, !note.isEmpty { parts.append(note) }
        return clip(parts.joined(separator: "; "), to: length)
    }

    /// One line, cut to length: a pasted page of notes would fill the model's window.
    private static func clip(_ text: String, to limit: Int) -> String {
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return line.count > limit ? line.prefix(limit) + "…" : line
    }

    private static func day(_ date: Date) -> String { date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) }
    private static func stamp(_ date: Date) -> String { date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()) }
}
