import Foundation

/// Daily targets for her age, judged against the time of day, so "3 wet by
/// noon" is on track and "3 wet at 10 PM" is behind. Targets come from the
/// guide's ranges unless the parent has set their own in Settings (a
/// pediatrician's plan).
struct Goal: Identifiable, Equatable {
    enum Kind: String, CaseIterable { case feeds, volume, wet, dirty, sleep, feedGap }
    enum Status { case onTrack, behind, short, done }

    let kind: Kind
    let title: String
    let value: Double          // so far today
    let target: Double         // for the whole day
    let unit: String           // "feeds", "wet", "h"
    let status: Status
    let detail: String         // "5 of 8 · on track"
    /// The guide's number for her age while she is short of it, whatever the
    /// target: `Goals.concern` goes by this and never by a parent's own number.
    var guideShortOf: Double? = nil
    /// She nursed as well, which has no amount. What was in bottles can't be held
    /// against a goal for all of her milk: "0 of 24 ounces" was a day of eight feeds.
    var nursedToo = false
    /// Nobody writes her diapers down. Today says "none logged yet"; where there is
    /// room for the two numbers alone, "0 of 6 wet" would be about her.
    var noneLogged = false

    var id: String { kind.rawValue }
    var progress: Double { target > 0 ? min(1, value / target) : 0 }
}

extension DaySummary {
    /// Under the number of feeds on Today. A bottle she refused is a feed of 0 oz: "1 · nothing yet" was both at once.
    func feedDetail(unit: VolumeUnit) -> String {
        var parts: [String] = []
        if bottleML > 0 || feeds > nursingCount && nursingCount == 0 { parts.append(unit.format(ml: bottleML)) }
        if nursingCount > 0 { parts.append("\(nursingCount) nursed") }
        return parts.isEmpty ? "nothing yet" : parts.joined(separator: " · ")
    }
}

enum Goals {
    // MARK: The numbers her parents set

    /// Each child's, as JSON [baby id: [kind: target]].
    static let customKey = "goals.byBaby"
    /// The one set there was for every child on a phone, up to 1.1.1, as JSON
    /// [kind: target]. Never written or removed: a phone that goes back finds it.
    static let phoneKey = "goals.custom"

    private static var byBaby: [String: [String: Double]] {
        get { Prefs.defaults.data(forKey: customKey).flatMap { try? JSONDecoder().decode([String: [String: Double]].self, from: $0) } ?? [:] }
        set { Prefs.defaults.set(try? JSONEncoder().encode(newValue), forKey: customKey) }
    }
    private static func key(_ babyID: UUID?) -> String { babyID?.uuidString ?? "" }

    /// Ask `Logbook.goals(setFor:in:)`, which knows whose the phone's old set is.
    static func custom(for babyID: UUID?) -> [Goal.Kind: Double] {
        Dictionary(uniqueKeysWithValues: (byBaby[key(babyID)] ?? [:]).compactMap { k, v in Goal.Kind(rawValue: k).map { ($0, v) } })
    }

    static func setCustom(_ targets: [Goal.Kind: Double], for babyID: UUID?) {
        byBaby[key(babyID)] = targets.isEmpty ? nil : Dictionary(uniqueKeysWithValues: targets.map { ($0.key.rawValue, $0.value) })
    }

    /// The old set, until it has been given to one child: after that never again.
    static var phonesSet: [String: Double]? {
        guard Prefs.defaults.object(forKey: customKey) == nil, let data = Prefs.defaults.data(forKey: phoneKey) else { return nil }
        return try? JSONDecoder().decode([String: Double].self, from: data)
    }

    static func givePhonesSet(to babyID: UUID?) {
        guard let set = phonesSet else { return }
        byBaby = set.isEmpty ? [:] : [key(babyID): set]
    }

    /// Her log goes on under another id. A set that one has already stays.
    static func moveCustom(from old: UUID?, to new: UUID?) {
        var sets = byBaby
        guard old != new, let set = sets.removeValue(forKey: key(old)) else { return }
        sets[key(new)] = sets[key(new)] ?? set
        byBaby = sets
    }

    /// A target as the Daily goals screen shows it: milk in whole ounces or milliliters.
    static func shown(_ target: Double, _ kind: Goal.Kind, unit: VolumeUnit) -> Double {
        kind == .volume ? unit.display(ml: target).rounded() : target
    }

    /// Keeps one number changed on that screen, and leaves the others as they are.
    /// Put back to what her age gives, it isn't kept, and follows her age again.
    static func change(_ kind: Goal.Kind, to number: Double, from guide: [Goal.Kind: Double], unit: VolumeUnit, for babyID: UUID?) {
        var targets = custom(for: babyID)
        if let usual = guide[kind], shown(usual, kind, unit: unit) == number {
            targets[kind] = nil
        } else {
            targets[kind] = kind == .volume ? unit.milliliters(fromDisplay: number) : number
        }
        setCustom(targets, for: babyID)
    }

    // MARK: What her age gives

    /// The usual intake rule once feeding is established: about 150 ml per kilo a day
    /// (2½ oz per pound). Below that, and before a weight is logged, the guide's
    /// per-feed range times its feed count.
    static let mlPerKiloPerDay = 150.0
    /// Where that rule stops. The guide, month 3: "more than 32 oz is worth
    /// mentioning to the doctor". A goal can't ask for what it warns about.
    static let mostMLPerDay = 32 * VolumeUnit.millilitersPerOunce
    /// How long a logged weight is taken for what she weighs. Mina's own choice, not
    /// from the guide or any source: a birth weight asks for too little for months.
    /// After it the goal is the larger of that weight's and the guide's own.
    static let daysAWeightHolds = 28

    /// Whole-day targets for a stage. `custom` is what her parents set, from
    /// `Logbook.goals(setFor:in:)`, and comes before what her age gives.
    static func targets(for stage: GuideStage?, ageDays: Int?, weightGrams: Double? = nil, weighedAt: Date? = nil, birth: BirthWeight? = nil, nurses: Bool = false, custom: [Goal.Kind: Double] = [:], now: Date = .now) -> [Goal.Kind: Double] {
        guideTargets(for: stage, ageDays: ageDays, weightGrams: weightGrams, weighedAt: weighedAt, birth: birth, nurses: nurses, now: now).merging(custom) { _, theirs in theirs }
    }

    /// What her age gives, before anything her parents set.
    /// `weightGrams` is her latest logged weight, from `weighedAt`; volume scales with it.
    ///
    /// Until she is back to her birth weight it goes by that one. Taken from the lower
    /// one the goal fell because she had lost weight, and a baby who needs more milk
    /// was called done with less. This is Mina's own decision and in no source: the
    /// AAP's pages say how much a baby takes for what she weighs, and nothing about this.
    ///
    /// `nurses` is whether most of her feeds of the last days were nursing, from
    /// `Logbook.mostlyNurses`. The milk goal doesn't go by it: that is about bottles.
    static func guideTargets(for stage: GuideStage?, ageDays: Int?, weightGrams: Double? = nil, weighedAt: Date? = nil, birth: BirthWeight? = nil, nurses: Bool = false, now: Date = .now) -> [Goal.Kind: Double] {
        var t: [Goal.Kind: Double] = [:]
        let knownAge = ageDays.map { $0 >= 0 } ?? false
        if knownAge, let stage {
            if let feeds = stage.expectation.feedsPerDay { t[.feeds] = max(Double(feeds.lowerBound), nurses && (ageDays ?? 0) < 28 ? fewestNursings : 0) }
            if let wet = stage.wetDiapers(ageDays: ageDays) { t[.wet] = Double(wet) }
            if let sleep = stage.expectation.sleepHours { t[.sleep] = sleep.lowerBound }
            if let feeds = stage.expectation.feedsPerDay, let volume = stage.expectation.mlPerFeed {
                let usual = Double(feeds.lowerBound) * volume.lowerBound
                t[.volume] = usual
                if let weightGrams, weightGrams > 0, (ageDays ?? 0) >= 7 {
                    let isOld = weighedAt.map { ChildAge.days(birthDate: $0, on: now) > daysAWeightHolds } ?? false
                    let grams = max(weightGrams, birth?.grams ?? 0)
                    t[.volume] = min(mostMLPerDay, max(grams / 1000 * mlPerKiloPerDay, isOld ? usual : 0))
                }
                t[.feedGap] = (ageDays ?? 0) < 14 || isNotBack(ageDays: ageDays, weightGrams: weightGrams, weighedAt: weighedAt, birth: birth, now: now) ? wakeAfterHours : 5
            }
            // The AAP for breastfed babies: 1 or 2 on days 1 and 2, at least 2 on days
            // 3 and 4, then 3 or more. The guide: "some breastfed babies go once a
            // day" in weeks 3 and 4, and no number at all after that.
            if let ageDays, ageDays < 28 { t[.dirty] = ageDays < 2 ? 1 : ageDays < 4 ? 2 : ageDays < 14 ? 3 : 1 }
        }
        return t
    }

    /// In weeks 3 and 4 the Guide's 7 to 10 a day are for a bottle as well. The AAP, on a
    /// newborn who nurses: "A well-nourished newborn should: … Nurse at least 8 to 12 times every 24 hours."
    /// https://www.healthychildren.org/English/ages-stages/baby/breastfeeding/Pages/How-to-Tell-if-Baby-is-Getting-Enough-Milk.aspx
    ///
    /// The page has no age at which that ends but the word, so it holds for as long as she
    /// is one: "A newborn infant, or neonate, refers to a baby in the first 28 days of life" (WHO).
    /// https://www.who.int/westernpacific/health-topics/newborn-health
    /// After that, "Over time the feedings space out but this is a slow process."
    /// https://www.healthychildren.org/English/ages-stages/baby/feeding-nutrition/Pages/How-Often-and-How-Much-Should-Your-Baby-Eat.aspx
    static let fewestNursings = 8.0

    /// The Guide wakes her "if she goes past 4 hours, until she's regained her birth
    /// weight", and at two weeks most have, so that is where it stops when the log says
    /// nothing. When the log says she hasn't, it goes on. The AAP: "If your baby is
    /// having trouble gaining weight, don't wait too long between feeding―even if it
    /// means waking your baby."
    /// https://www.healthychildren.org/English/ages-stages/baby/feeding-nutrition/Pages/How-Often-and-How-Much-Should-Your-Baby-Eat.aspx
    static let wakeAfterHours = 4.0

    /// Whether the weights say she isn't back to her birth weight. One from before she
    /// is about 5 days old, when newborns start gaining, only shows what all of them
    /// lose, and one she was given weeks ago is no longer what she weighs.
    private static func isNotBack(ageDays: Int?, weightGrams: Double?, weighedAt: Date?, birth: BirthWeight?, now: Date) -> Bool {
        guard let ageDays, let weightGrams, let weighedAt, let birth, birth.isMore(than: weightGrams) else { return false }
        let since = ChildAge.days(birthDate: weighedAt, on: now)
        return since <= daysAWeightHolds && ageDays - since >= 5
    }

    /// The same for the guess at her next feed, which must not be later than the gap above.
    static func isUnderBirthWeight(_ weight: LoggedWeight?, ageDays: Int?, now: Date) -> Bool {
        isNotBack(ageDays: ageDays, weightGrams: weight?.grams, weighedAt: weight?.at, birth: weight?.birth, now: now)
    }

    /// Fraction of the day that's passed, used to judge "behind" fairly.
    static func dayFraction(now: Date, calendar: Calendar = .current, coveredFrom: Date? = nil) -> Double {
        guard let day = calendar.dateInterval(of: .day, for: now) else { return 0 }
        let start = max(day.start, coveredFrom ?? day.start)
        return min(1, max(0, now.timeIntervalSince(start) / day.duration))
    }

    /// `logsDiapers` is whether any was logged in the last week, from `Logbook.logsDiapers`.
    /// `sleepBefore` is the sleep logged on each day of the week before, from
    /// `Logbook.sleepBefore`; without it her sleep is judged as if all of it is logged.
    /// `lastWet` and `onlyBottles` are from `NewbornLog`, for Today alone.
    static func evaluate(summary: DaySummary, lastFeed readLastFeed: @autoclosure () -> Date?, stage: GuideStage?, ageDays: Int?, weightGrams: Double? = nil, weighedAt: Date? = nil, birth: BirthWeight? = nil, nurses: Bool = false, logsDiapers: Bool = true, sleepBefore: [TimeInterval]? = nil, lastWet: Date? = nil, onlyBottles: Bool = false, custom: [Goal.Kind: Double] = [:], unit: VolumeUnit = Prefs.unit, now: Date = .now, calendar: Calendar = .current) -> [Goal] {
        let t = targets(for: stage, ageDays: ageDays, weightGrams: weightGrams, weighedAt: weighedAt, birth: birth, nurses: nurses, custom: custom, now: now)
        let guide = guideTargets(for: stage, ageDays: ageDays, weightGrams: weightGrams, weighedAt: weighedAt, birth: birth, nurses: nurses, now: now)
        let needsFeed = t[.feedGap] != nil || (t[.sleep] != nil && (ageDays ?? 14) < 14)
        let lastFeed = needsFeed ? readLastFeed() : nil
        // On the day logging begins, only the hours since then can be judged.
        let fraction = dayFraction(now: now, calendar: calendar, coveredFrom: summary.coveredFrom)
        let late = calendar.component(.hour, from: now) >= 21
        // No diaper in a week, from two weeks old: nobody writes them down, which says
        // nothing about her. Before that it is said either way.
        let noDiapers = !logsDiapers && summary.diapers == 0 && (ageDays ?? 0) >= 14
        var goals: [Goal] = []

        func status(_ value: Double, _ target: Double, grace: Double = 1) -> Goal.Status {
            if value >= target { return .done }
            // After 9 PM anything short of a whole day's target is "short".
            if late, summary.coveredFrom == nil { return .short }
            // Before that, expected-by-now with a one-unit grace.
            if value + grace >= target * fraction { return .onTrack }
            return late ? .short : .behind
        }
        func word(_ s: Goal.Status) -> String {
            switch s { case .done: return "done"; case .onTrack: return "on track"; case .behind: return "a bit behind"; case .short: return "short today" }
        }

        if let target = t[.feeds] {
            let v = Double(summary.feeds); let s = status(v, target)
            goals.append(Goal(kind: .feeds, title: "Feeds", value: v, target: target, unit: "feeds", status: s, detail: "\(Int(v)) of \(Int(target)) · \(word(s))"))
        }
        if let target = t[.volume] {
            let v = summary.bottleML
            // The grace is one feed, as it is for the feed count: a millilitre
            // of it would call her behind at 1 AM every night.
            var s = hasReached(v, target, unit: unit) ? .done : status(v, target, grace: target / max(1, t[.feeds] ?? 8))
            // Nursing has no volume, so a nursed day can't be called short on this.
            if summary.nursingCount > 0, s == .behind || s == .short { s = .onTrack }
            let shown = milk(v, of: target, unit: unit), had = "\(shown.had) \(unit.symbol)", aim = "\(shown.target) \(unit.symbol)"
            var detail = "\(had) of \(aim) · \(word(s))"
            if summary.nursingCount > 0 { detail = "\(had) by bottle + \(Format.count(summary.nursingCount, "nursing")) · \(aim) goal" }
            goals.append(Goal(kind: .volume, title: "Milk", value: v, target: target, unit: unit.symbol, status: s, detail: detail, nursedToo: summary.nursingCount > 0))
        }
        if let target = t[.wet] {
            let v = Double(summary.wet); let s = noDiapers ? .onTrack : status(v, target)
            // "After day 5 … no urine in more than 8 hours" is a call in the Guide. Here it is only the time, with no call: for a log a night
            // nobody wrote down is the same as a dry one, and it is far more common. Over made-up logs, a rule that found two dry spells
            // in three also told half the families who forgot one night to call, and one that told hardly any of them found one in ten.
            var since = ""
            if let lastWet, let ageDays, (5..<28).contains(ageDays), now.timeIntervalSince(lastWet) > 8 * 3600 { since = " · last one logged \(Format.ago(from: lastWet, to: now))" }
            goals.append(Goal(kind: .wet, title: "Wet diapers", value: v, target: target, unit: "wet", status: s, detail: noDiapers ? "none logged yet · goal of \(Int(target))" : "\(Int(v)) of \(Int(target)) · \(word(s))\(since)",
                              guideShortOf: guide[.wet].flatMap { !noDiapers && status(v, $0) == .short ? $0 : nil }, noneLogged: noDiapers))
        }
        if let target = t[.dirty] {
            let v = Double(summary.dirty)
            // "If your baby is formula-fed, they should have at least one bowel movement a day": less than the target, which is for breast milk.
            // A bottle can hold either and the log doesn't say which. So between the two it is neither short nor done, and the row has both numbers.
            let mayBeFormula = onlyBottles && custom[.dirty] == nil && target > 1 && v < target
            let s = noDiapers ? .onTrack : mayBeFormula ? (v >= 1 ? .onTrack : status(v, 1)) : status(v, target)
            let detail = noDiapers ? "none logged yet · goal of \(Int(target))"
                : mayBeFormula && s == .onTrack ? "\(Int(v)) today · 1 or more on formula, \(Int(target)) or more on breast milk" : "\(Int(v)) of \(Int(target)) · \(word(s))"
            goals.append(Goal(kind: .dirty, title: "Dirty diapers", value: v, target: target, unit: "dirty", status: s, detail: detail, noneLogged: noDiapers))
        }
        if let target = t[.sleep] {
            let v = summary.sleepSeconds / 3600
            // No sleep at all means nobody timed it, which says nothing about her. One
            // nap says as little in a family that writes down naps or nights and not both:
            // two thirds of the goal, on three days of the week before, is all of it.
            // The share is ours; three days is what the digest asks for a daily number.
            let isLogged = v > 0 && (v >= target || sleepBefore.map { $0.filter { $0 / 3600 >= target * 2 / 3 }.count >= 3 } ?? true)
            var s: Goal.Status = isLogged ? status(v, target) : .onTrack
            // "Too sleepy to wake for feeds" is worth a call in the Guide's first days, and a sleepy baby who eats too little has slept enough
            // hours before anyone. So until two weeks that is never "done": one feed behind the Guide's count by now, or four hours without.
            let feedsBehind = guide[.feeds].map { Double(summary.feeds) + 1 < $0 * fraction } ?? false, isOverdue = lastFeed.map { now.timeIntervalSince($0) >= wakeAfterHours * 3600 } ?? false
            let feedsFirst = s == .done && (ageDays ?? 14) < 14 && (feedsBehind || isOverdue)
            if feedsFirst { s = .behind }
            let detail = feedsFirst ? "\(Format.duration(summary.sleepSeconds)) · feeds come first: wake her for them" : isLogged ? "\(Format.duration(summary.sleepSeconds)) of \(VolumeUnit.trim(target))h · \(word(s))"
                : "\(v > 0 ? "\(Format.duration(summary.sleepSeconds)) logged" : "none logged yet") · \(VolumeUnit.trim(target))h goal"
            goals.append(Goal(kind: .sleep, title: "Sleep", value: v, target: target, unit: "h", status: s, detail: detail))
        }
        if let limit = t[.feedGap] {
            let gap = lastFeed.map { now.timeIntervalSince($0) / 3600 } ?? 0
            let s: Goal.Status = lastFeed == nil ? .onTrack : (gap >= limit ? .short : (gap >= limit - 0.5 ? .behind : .onTrack))
            let detail = lastFeed == nil ? "no feed yet" : (gap >= limit ? "\(Format.duration(gap * 3600)) since the last feed · check her feeding plan" : "\(Format.duration(gap * 3600)) since the last feed · limit \(VolumeUnit.trim(limit))h")
            // A gap a parent set doesn't move the guide's, shorter or longer.
            let isOverdue = lastFeed != nil && guide[.feedGap].map { gap >= $0 } ?? false
            goals.append(Goal(kind: .feedGap, title: "Since last feed", value: min(gap, limit), target: limit, unit: "h", status: s, detail: detail, guideShortOf: isOverdue ? guide[.feedGap] : nil))
        }
        return goals
    }

    /// The milk she has had and the goal, for Today, the widgets and Siri. Whole ounces
    /// read better as a goal than the log's quarter-ounce precision. But "24 oz of 24 oz" is
    /// a goal she has reached: while she hasn't, both are as exact as it takes to say so.
    static func milk(_ ml: Double, of target: Double, unit: VolumeUnit) -> (had: String, target: String) {
        let had = unit.display(ml: ml), whole = unit.display(ml: target)
        let steps = hasReached(ml, target, unit: unit) ? 1 : [1.0, 4, 100].first { (had * $0).rounded() < (whole * $0).rounded() } ?? 1
        return (VolumeUnit.trim((had * steps).rounded() / steps), VolumeUnit.trim((whole * steps).rounded() / steps))
    }

    /// To the hundredth: six bottles of 4.5 oz add up to a hair less than 27 oz.
    private static func hasReached(_ ml: Double, _ target: Double, unit: VolumeUnit) -> Bool {
        (unit.display(ml: ml) * 100).rounded() >= (unit.display(ml: target) * 100).rounded()
    }

    /// The one-line worry for the day, or nil when there's nothing to say. It is
    /// the guide's, so it names the guide's number, not a goal her parents set.
    static func concern(_ goals: [Goal], ageDays: Int?) -> String? {
        // Both, when both are true: to wake her is for now, and doesn't take the place of a call.
        let lines = [feedConcern(goals, ageDays: ageDays), wetConcern(goals, ageDays: ageDays)].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: " ")
    }

    private static func feedConcern(_ goals: [Goal], ageDays: Int?) -> String? {
        if let ageDays, let hours = goals.first(where: { $0.kind == .feedGap })?.guideShortOf, hours == wakeAfterHours {
            return "Newborns should be woken to feed every \(VolumeUnit.trim(hours)) hours until they're back to birth weight" + (ageDays < 14 ? "." : ", and by her last weight she isn't yet.")
        }
        return nil
    }

    private static func wetConcern(_ goals: [Goal], ageDays: Int?) -> String? {
        // "Fewer wet diapers than her age in days (day 2 with only 1 wet)" is under "Worth a call" in the Guide's days 1–3,
        // and "Fewer than 6 wet diapers after day 5" in the ones after. Not on the day she is born, which began without her.
        if let wet = goals.first(where: { $0.kind == .wet }), wet.guideShortOf != nil, let ageDays, (1...2).contains(ageDays) {
            let logged = wet.value == 0 ? "No wet diapers" : Format.count(Int(wet.value), "wet diaper")
            return "\(logged) logged today, day \(ageDays + 1). Fewer than her age in days is worth a call to the pediatrician."
        }
        if let wet = goals.first(where: { $0.kind == .wet }), let least = wet.guideShortOf, (ageDays ?? 0) >= 5, (ageDays ?? 0) < 183 {
            // With none written down, that is all anyone knows.
            if wet.value == 0 { return "No wet diapers logged today. Fewer than \(Int(least)) after day 5 is worth a call to the pediatrician." }
            return "Fewer than \(Int(least)) wet diapers after day 5 is worth a call to the pediatrician."
        }
        return nil
    }

    /// "4 of 6 wet diapers, 5 of 8 feeds, 9 hours of 15 of sleep" for Siri.
    static func spoken(_ goals: [Goal]) -> String {
        let parts = goals.filter { $0.kind != .feedGap && !$0.nursedToo && !$0.noneLogged }.map { g -> String in
            switch g.kind {
            case .sleep where g.value == 0: return "no sleep logged"
            case .sleep: return "\(Format.spokenDuration(g.value * 3600)) of \(VolumeUnit.trim(g.target)) hours of sleep"
            case .volume:
                let shown = milk(g.value, of: g.target, unit: Prefs.unit)
                return "\(shown.had) of \(shown.target) \(Prefs.unit == .ounces ? "ounces" : "milliliters")"
            default: return "\(Int(g.value)) of \(Int(g.target)) \(g.unit)"
            }
        }
        return parts.joined(separator: ", ")
    }
}
