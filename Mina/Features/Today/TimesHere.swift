import SwiftUI

/// Every time in Mina is by the clock of the phone it is read on. At home nobody needs to be
/// told. After a flight the bottle of 11 PM is in the list at 4 AM, and to a parent who is
/// away "at 2:15 PM" isn't what it is where she is. Today says so then, over its list.
///
/// The log has no time zones, so of another phone's nothing is known. Of where she is, only
/// what the schedule says, see `Shifts.follow`.
struct TimesHere: Codable, Equatable {
    var zone: String
    /// When Mina first ran in it, and the one before, if there was.
    var since: Date
    var before: String?

    static let key = "timesHere"
    /// As long as Today's list goes back to before the flight, or nearly.
    static let stays: TimeInterval = 86_400

    static func read(_ saved: String?) -> TimesHere? { saved.flatMap { try? JSONDecoder().decode(TimesHere.self, from: Data($0.utf8)) } }

    static func look(now: Date = .now, zone: TimeZone = Calendar.current.timeZone) {
        let old = read(Prefs.defaults.string(forKey: key))
        guard old?.zone != zone.identifier else { return }
        var new = TimesHere(zone: zone.identifier, since: old?.since ?? now, before: old?.before)
        // From New York to Toronto no clock changes.
        if let was = old.flatMap({ TimeZone(identifier: $0.zone) }), was.secondsFromGMT(for: now) != zone.secondsFromGMT(for: now) {
            (new.since, new.before) = (now, was.identifier)
        }
        guard let data = try? JSONEncoder().encode(new) else { return }
        Prefs.defaults.set(String(decoding: data, as: UTF8.self), forKey: key)
    }

    /// Long enough in one place that it's no trip.
    static func isHome(now: Date = .now) -> Bool {
        read(Prefs.defaults.string(forKey: key)).map { now.timeIntervalSince($0.since) >= 14 * 86_400 } ?? false
    }

    /// Nil at home.
    static func line(for baby: Baby, among entries: [LogEntry], noted: TimesHere?, now: Date, calendar: Calendar = .current) -> String? {
        let here = calendar.timeZone, blocks = Shifts.blocks(for: baby), hers = Shifts.clock(for: blocks, else: calendar).timeZone
        if hers.secondsFromGMT(for: now) != here.secondsFromGMT(for: now) {
            // As true with her asleep in the next room, until something is logged there.
            return "Times are by this phone's clock. \(baby.displayName) was last logged where it is \(time(now, in: hers)), and her shifts go by that."
                + (blocks.contains(where: Shifts.isMine) ? " While you are away from her, whoever has her can tap “I'm on”." : "")
        }
        guard let noted, let was = noted.before.flatMap({ TimeZone(identifier: $0) }), now.timeIntervalSince(noted.since) < stays,
              let last = entries.compactMap(\.startedAt).filter({ $0 <= noted.since }).max() else { return nil }
        return "Times are by the clock here now: \(time(last, in: was)) in \(place(was)) is \(time(last, in: here))."
    }

    /// On the Shifts screen, whose times are hers.
    static func shiftsLine(for baby: Baby, now: Date, calendar: Calendar = .current) -> String? {
        let hers = Shifts.clock(for: Shifts.blocks(for: baby), else: calendar).timeZone
        guard hers.secondsFromGMT(for: now) != calendar.timeZone.secondsFromGMT(for: now) else { return nil }
        return "These times are by the clock where \(baby.displayName) was last logged. It is \(time(now, in: hers)) there."
    }

    private static func time(_ date: Date, in zone: TimeZone) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: zone))
    }

    /// "New York", and Boston's clock is New York's.
    private static func place(_ zone: TimeZone) -> String {
        (zone.identifier.split(separator: "/").last.map(String.init) ?? zone.identifier).replacingOccurrences(of: "_", with: " ")
    }
}

/// Mostly not there at all.
struct TimesHereLine: View {
    let baby: Baby
    let entries: [LogEntry]
    let now: Date
    @AppStorage(TimesHere.key, store: Prefs.defaults) private var noted: String?

    var body: some View {
        if let line = TimesHere.line(for: baby, among: entries, noted: TimesHere.read(noted), now: now) {
            Text(line).font(.mina(.footnote)).foregroundStyle(MinaTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
    }
}
