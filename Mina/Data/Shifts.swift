import CoreData
import Foundation

/// Who is "on" for the baby: the person whose phone rings the feed alarm and
/// gets partner alerts. Either tapped by hand or set by a schedule.
struct ShiftBlock: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String          // "Ala" / "Kiley"; matched to Prefs.yourName, falls back to device id
    var deviceID: String?
    var startMinute: Int      // minutes after midnight
    var endMinute: Int        // may be less than start: wraps past midnight

    func contains(_ minute: Int) -> Bool {
        startMinute <= endMinute ? (minute >= startMinute && minute < endMinute) : (minute >= startMinute || minute < endMinute)
    }
}

enum Shifts {
    static func blocks(for baby: Baby) -> [ShiftBlock] {
        guard let json = baby.shiftsJSON, let data = json.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([ShiftBlock].self, from: data)) ?? []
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
        let minute = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        guard let phone = baby.onDutyDeviceID ?? blocks(for: baby).first(where: { isMine($0) && $0.contains(minute) })?.deviceID else { return false }
        return phone != Prefs.deviceID
    }

    /// This parent tapped "I'm on", here or on another phone of theirs. By name
    /// too, like the blocks: tapped on a phone since replaced, it rang nowhere.
    static func tookOver(_ baby: Baby) -> Bool {
        baby.onDutyDeviceID != nil && isMe(baby.onDutyDeviceID, baby.onDutyName ?? "")
    }

    /// The block covering `date`, if any.
    static func scheduled(for baby: Baby, at date: Date = .now, calendar: Calendar = .current) -> ShiftBlock? {
        let minute = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        return blocks(for: baby).first { $0.contains(minute) }
    }

    /// True if this phone should ring and be alerted right now.
    static func thisPhoneIsOn(for baby: Baby, at date: Date = .now) -> Bool {
        if baby.onDutyDeviceID != nil { return tookOver(baby) }
        if let block = scheduled(for: baby, at: date) {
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
        if let block = scheduled(for: baby, at: now, calendar: calendar), isMine(block) { return now }
        return blocks(for: baby).filter(isMine).compactMap { next($0.startMinute, after: now, calendar: calendar) }.min()
    }

    /// With nobody on, when that ends.
    static func nextStart(for baby: Baby, after now: Date, calendar: Calendar = .current) -> Date? {
        blocks(for: baby).compactMap { next($0.startMinute, after: now, calendar: calendar) }.min()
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
        guard let end = scheduled(for: baby, at: now, calendar: calendar).flatMap({ next($0.endMinute, after: now, calendar: calendar) }) else { return "by schedule" }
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
