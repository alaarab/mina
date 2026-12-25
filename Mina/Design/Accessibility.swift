import Foundation

/// What VoiceOver says for the pieces that show abbreviations: "4 oz" is read
/// as "4 ounces", "1h 20m" as "1 hour 20 minutes", and a row's separate lines
/// become one sentence. Pure string work, so it's tested.
enum Spoken {
    /// Expands the log's shorthand for reading aloud.
    static func text(_ text: String) -> String {
        var out = text
        func replace(_ pattern: String, _ template: String) {
            out = out.replacingOccurrences(of: pattern, with: template, options: .regularExpression)
        }
        replace(#"<1m\b"#, "under a minute")
        replace(#"\b1 oz\b"#, "1 ounce")
        replace(#"(\d+(?:\.\d+)?) oz\b"#, "$1 ounces")
        replace(#"(\d+(?:\.\d+)?) ml\b"#, "$1 milliliters")
        replace(#"\b1h\b"#, "1 hour")
        replace(#"(\d+(?:\.\d+)?)h\b"#, "$1 hours")
        replace(#"\b1m\b"#, "1 minute")
        replace(#"(\d+)m\b"#, "$1 minutes")
        replace(#"(\d+)d\b"#, "$1 days")
        replace(#"(\d)–(\d)"#, "$1 to $2")
        replace(#"(\d)\+"#, "$1 or more")
        replace(#"\s*×"#, " times")
        out = out.replacingOccurrences(of: " · ", with: ", ")
        out = out.replacingOccurrences(of: "★ ", with: "Milestone, ")
        return out
    }

    /// The same for a weight or a length, where "20 in" was read as the word. Not for
    /// what somebody wrote: "2 in the morning".
    static func measures(_ text: String) -> String {
        let units = [(#"\b1 lb\b"#, "1 pound"), (#"(\d) lb\b"#, "$1 pounds"), (#"\b1 in\b"#, "1 inch"), (#"(\d) in\b"#, "$1 inches")]
        return Spoken.text(units.reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1, options: .regularExpression) })
    }

    /// "4.5 ounces", for a stepper, which says only what it is for.
    static func amount(_ value: Double, _ quantity: Quantity) -> String {
        let shown = VolumeUnit.trim((value * 100).rounded() / 100), name = quantity.unit.name
        switch name {
        case "inches" where shown == "1": return "1 inch"
        case _ where shown == "1" && name.hasSuffix("s") && !name.hasSuffix("Celsius"): return "1 \(name.dropLast())"
        default: return "\(shown) \(name)"
        }
    }

    /// "Weight in kilograms", but not "Pounds in pounds".
    static func field(_ title: String, _ quantity: Quantity) -> String {
        title.lowercased() == quantity.unit.name ? title : "\(title) in \(quantity.unit.name)"
    }

    /// "Bottle, 4 ounces, logged": said when the sheet that logged it has closed.
    static func logged(_ entry: LogEntry, unit: VolumeUnit, now: Date = .now) -> String {
        let title = entry.kind == .note ? entry.kind.title : entry.title(unit: unit, now: now)
        return sentence([entry.kind == .growth ? measures(title) : title, "logged"])
    }

    /// Joins the parts of a row into one sentence, skipping blanks.
    static func sentence(_ parts: [String?]) -> String {
        parts.compactMap { $0 }.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.map(text).joined(separator: ", ")
    }

    /// "Pump, 4 ounces today, 4 ounces stashed": a button on Today, with a pause between its lines.
    static func button(_ title: String, _ subtitle: String?) -> String {
        sentence([title] + (subtitle ?? "").components(separatedBy: "\n"))
    }

    /// "Feeds, 5 of 8, on track"
    static func goal(_ goal: Goal) -> String {
        sentence([goal.title, goal.detail])
    }

    /// "Feeds, 5, 12 ounces, 2 nursed". Without a number the tile
    /// has a dash, and the line under it says why.
    static func tile(title: String, value: String, detail: String) -> String {
        sentence([title, value == "–" ? nil : value, detail])
    }

    /// "Thursday, December 25, today so far": a bar in Trends. Today's is fainter,
    /// for those who see it.
    static func bar(_ day: Date, isToday: Bool) -> String {
        day.formatted(.dateTime.weekday(.wide).month(.wide).day()) + (isToday ? ", today so far" : "")
    }

    /// "14 hours", "24 ounces": the number of a daily goal, where the screen has "14 h".
    static func target(_ number: Double, _ kind: Goal.Kind, unit: VolumeUnit) -> String {
        let shown = VolumeUnit.trim(number)
        switch kind {
        case .volume: return text("\(shown) \(unit.symbol)")
        case .sleep, .feedGap: return text("\(shown)h")
        default: return shown
        }
    }

    /// "You're on" or "Kim is on", once "I'm on" or "Hand off" has turned into the other.
    static func whoIsOn(for baby: Baby, at now: Date = .now) -> String {
        guard let who = Shifts.onDutyLabel(for: baby, at: now) else { return "Nobody's on" }
        return Shifts.thisPhoneIsOn(for: baby, at: now) ? "You're on" : "\(who) is on"
    }

    /// A dose found in the log while its name is typed, and that there is more below.
    static func notice(_ found: MedicineName.Notice, twice title: String) -> String { text(found.words(twice: title)) }

    /// "Save" is enough for Voice Control, whatever the button says it saves.
    static func names(ofSave title: String) -> [String] { [title, "Save"] }

    /// "14" is on the day in the calendar, so "Tap 14" has to find it.
    static func names(of day: Date, calendar: Calendar = .current) -> [String] {
        ["\(calendar.component(.day, from: day))", day.formatted(.dateTime.month(.wide).day())]
    }

    /// "Bottle, 4 ounces, by Mom, 10:00 AM"; a finished sleep adds "to 11:20 AM".
    static func entry(_ entry: LogEntry, unit: VolumeUnit, facts: TodayFacts) -> String {
        let title = facts.title(of: entry, unit: unit)
        var parts: [String?] = [entry.kind == .growth ? measures(title) : title, facts.line(under: entry)?.text, facts.subtitle(of: entry)]
        if entry.hasPhoto { parts.append("has a photo") }
        parts.append(Format.time(entry.startedAt ?? facts.now))
        if entry.kind == .sleep, let endedAt = entry.endedAt { parts.append("to \(Format.time(endedAt))") }
        return sentence(parts)
    }

    /// "September 13, 5 feeds, 3 diapers, 2 hours sleep"; "nothing logged" on an empty day.
    static func day(_ day: Date, summary: DaySummary?, isToday: Bool) -> String {
        var parts: [String?] = [day.formatted(.dateTime.month(.wide).day())]
        if isToday { parts.append("today") }
        if let summary, summary.feeds + summary.diapers > 0 || summary.sleepSeconds > 0 {
            if summary.feeds > 0 { parts.append(Format.count(summary.feeds, "feed")) }
            if summary.diapers > 0 { parts.append(Format.count(summary.diapers, "diaper")) }
            if summary.sleepSeconds > 0 { parts.append("\(Format.duration(summary.sleepSeconds)) sleep") }
        } else {
            parts.append("nothing logged")
        }
        return sentence(parts)
    }
}
