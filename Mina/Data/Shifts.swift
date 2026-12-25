import CoreData
import Foundation

/// Who is "on" for the baby: the person whose phone rings the feed alarm and
/// gets partner alerts. Either tapped by hand or set by a schedule.
struct ShiftBlock: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String          // "Sam" / "Kim"; matched to Prefs.yourName, falls back to device id
    var deviceID: String?
    var startMinute: Int      // minutes after midnight
    var endMinute: Int        // may be less than start: wraps past midnight
    /// Whose clock that is: where she was last logged, see `Shifts.follow`. Nil until then, and
    /// after 1.1.1 has saved the schedule: it reads past this and leaves it out.
    var zone: String?

    func contains(_ minute: Int) -> Bool {
        startMinute <= endMinute ? (minute >= startMinute && minute < endMinute) : (minute >= startMinute || minute < endMinute)
    }
}

enum Shifts {
    static func blocks(for baby: Baby) -> [ShiftBlock] {
        guard let json = baby.shiftsJSON, let data = json.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([ShiftBlock].self, from: data)) ?? []
    }

    /// The clock her shifts go by. Every phone went by its own: with Kim six hours ahead there
    /// were hours in which each of the two phones left her to the other.
    static func clock(for blocks: [ShiftBlock], else calendar: Calendar) -> Calendar {
        guard let zone = blocks.lazy.compactMap(\.zone).compactMap({ TimeZone(identifier: $0) }).first else { return calendar }
        var hers = calendar
        hers.timeZone = zone
        return hers
    }

    /// By the clock that is passed, whatever the schedule says.
    static func block(among blocks: [ShiftBlock], at date: Date, by clock: Calendar) -> ShiftBlock? {
        let minute = clock.component(.hour, from: date) * 60 + clock.component(.minute, from: date)
        return blocks.first { $0.contains(minute) }
    }

    static func isMyName(_ name: String) -> Bool {
        !Prefs.yourName.isEmpty && name.trimmingCharacters(in: .whitespaces).lowercased() == Prefs.yourName.lowercased()
    }

    /// A phone without a name signs as "Me", which 1.1.1 shows as it is. On any
    /// other phone that is nobody's name, not even of a parent who typed "Me".
    static func isUnnamed(_ name: String) -> Bool {
        let name = name.trimmingCharacters(in: .whitespaces)
        return name.isEmpty || name.lowercased() == unnamed.lowercased()
    }

    /// By name as well as by phone: on a new phone the id is new too.
    private static func isMe(_ deviceID: String?, _ name: String) -> Bool {
        deviceID == Prefs.deviceID || !isUnnamed(name) && isMyName(name)
    }

    static func isMine(_ block: ShiftBlock) -> Bool { isMe(block.deviceID, block.name) }

    /// Logged here, or on this parent's iPad.
    static func isMine(_ entry: LogEntry) -> Bool { isMe(entry.deviceID, entry.loggedBy ?? "") }

    /// Whether this parent's turn at `date` belongs to another phone of theirs,
    /// or to the one they had before.
    static func isOnOtherPhone(for baby: Baby, at date: Date, calendar: Calendar = .current) -> Bool {
        let blocks = blocks(for: baby)
        guard let phone = baby.onDutyDeviceID ?? block(among: blocks.filter(isMine), at: date, by: clock(for: blocks, else: calendar))?.deviceID else { return false }
        return phone != Prefs.deviceID
    }

    /// This parent tapped "I'm on", here or on another phone of theirs. By name
    /// too, like the blocks: tapped on a phone since replaced, it rang nowhere.
    static func tookOver(_ baby: Baby) -> Bool {
        baby.onDutyDeviceID != nil && isMe(baby.onDutyDeviceID, baby.onDutyName ?? "")
    }

    /// The block covering `date`, if any.
    static func scheduled(for baby: Baby, at date: Date = .now, calendar: Calendar = .current) -> ShiftBlock? {
        let blocks = blocks(for: baby)
        return block(among: blocks, at: date, by: clock(for: blocks, else: calendar))
    }

    /// True if this phone should ring and be alerted right now.
    static func thisPhoneIsOn(for baby: Baby, at date: Date = .now, calendar: Calendar = .current) -> Bool {
        if baby.onDutyDeviceID != nil { return tookOver(baby) }
        if let block = scheduled(for: baby, at: date, calendar: calendar) {
            return isMine(block)
        }
        return true   // nobody claimed it: everyone is on
    }

    /// What decides who is on: the tap on "I'm on", else the schedule. The same
    /// text for as long as neither changes, whatever time is asked about.
    static func hands(for baby: Baby) -> String {
        if let device = baby.onDutyDeviceID { return "\(device) \(baby.onDutyName ?? "")" }
        return blocks(for: baby).map { "\($0.startMinute)-\($0.endMinute) \($0.deviceID ?? "") \($0.name)" }.joined(separator: "\n")
    }

    /// When this phone is next the only one on: now, or when its next block
    /// starts. Nil with no turn of its own coming up.
    static func nextTurn(for baby: Baby, from now: Date = .now, calendar: Calendar = .current) -> Date? {
        if baby.onDutyDeviceID != nil { return tookOver(baby) ? now : nil }
        let blocks = blocks(for: baby), clock = clock(for: blocks, else: calendar)
        if let block = block(among: blocks, at: now, by: clock), isMine(block) { return now }
        return blocks.filter(isMine).compactMap { next($0.startMinute, after: now, calendar: clock) }.min()
    }

    /// With nobody on, when that ends.
    static func nextStart(for baby: Baby, after now: Date, calendar: Calendar = .current) -> Date? {
        let blocks = blocks(for: baby), clock = clock(for: blocks, else: calendar)
        return blocks.compactMap { next($0.startMinute, after: now, calendar: clock) }.min()
    }

    private static func next(_ minute: Int, after date: Date, calendar: Calendar) -> Date? {
        calendar.nextDate(after: date, matching: DateComponents(hour: minute / 60, minute: minute % 60), matchingPolicy: .nextTime)
    }

    static func onDutyLabel(for baby: Baby, at date: Date = .now) -> String? {
        onDutyName(for: baby, at: date).map { $0.isEmpty ? (baby.hasManyPhones ? "Someone else" : "Your partner") : $0 }
    }

    /// Under who is on: since when, or until when the schedule has them.
    static func howLong(for baby: Baby, now: Date, calendar: Calendar = .current) -> String {
        if baby.onDutyDeviceID != nil { return since(baby.onDutySince ?? now, now: now, calendar: calendar) }
        let blocks = blocks(for: baby), clock = clock(for: blocks, else: calendar)
        guard let end = block(among: blocks, at: now, by: clock).flatMap({ next($0.endMinute, after: now, calendar: clock) }) else { return "by schedule" }
        return "until \(Format.time(end))"
    }

    /// A sitter who left without "Hand off" is still on the next day, and "since
    /// 6 PM" sounds like tonight.
    static func since(_ tapped: Date, now: Date, calendar: Calendar = .current) -> String {
        let time = Format.time(tapped)
        guard now.timeIntervalSince(tapped) > 18 * 3600 else { return "since \(time)" }
        let day = Format.dayTitle(tapped, now: now, calendar: calendar)
        return "since \(day == "Yesterday" ? "yesterday" : day), \(time)"
    }

    /// Who is on: nil for nobody, and empty for another phone without a name.
    static func onDutyName(for baby: Baby, at date: Date = .now) -> String? {
        if let device = baby.onDutyDeviceID { return name(baby.onDutyName ?? "", on: device) }
        return scheduled(for: baby, at: date).map { name($0.name, on: $0.deviceID) }
    }

    private static func name(_ name: String, on deviceID: String?) -> String {
        deviceID != Prefs.deviceID && isUnnamed(name) ? "" : name
    }

    // MARK: Is there anybody else

    /// How long a phone that logs nothing is still taken for a parent's.
    private static let partnerSpan: TimeInterval = 14 * 86_400

    /// Whether more than two phones have her log: `people` are on the share, this
    /// parent too, or two others log for her.
    static func areManyPhones(for baby: Baby, people: Int, in context: NSManagedObjectContext, now: Date = .now) -> Bool {
        if people > 2 { return true }
        var known = [Prefs.deviceID] + SharingEnded.phones(without: baby)
        for _ in 0..<2 {
            let request = LogEntry.request()
            request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [NSPredicate(format: "baby == %@ AND deviceID != nil AND startedAt >= %@", baby, now.addingTimeInterval(-partnerSpan) as NSDate)]
                + known.map { NSPredicate(format: "deviceID != %@", $0) })
            request.fetchLimit = 1
            guard let phone = (try? context.fetch(request))?.first?.deviceID else { return false }
            known.append(phone)
        }
        return true
    }

    /// Whether her log shows a second parent. This one's old phone isn't one.
    static func hasPartner(for baby: Baby, in context: NSManagedObjectContext, now: Date = .now) -> Bool {
        if blocks(for: baby).contains(where: { !isMine($0) }) { return true }
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND deviceID != nil AND deviceID != %@ AND startedAt >= %@",
                                        baby, Prefs.deviceID, now.addingTimeInterval(-partnerSpan) as NSDate)
        request.fetchLimit = 50
        let gone = SharingEnded.phones(without: baby)
        return ((try? context.fetch(request)) ?? []).contains { !isMine($0) && !gone.contains($0.deviceID ?? "") }
    }
}
