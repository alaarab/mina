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

    /// By name as well as by phone: on a new phone the id is new too.
    private static func isMine(_ block: ShiftBlock) -> Bool {
        block.deviceID == Prefs.deviceID || isMyName(block.name)
    }

    /// This parent tapped "I'm on", here or on another phone of theirs. By name
    /// too, like the blocks: tapped on a phone since replaced, it rang nowhere.
    static func tookOver(_ baby: Baby) -> Bool {
        guard let device = baby.onDutyDeviceID else { return false }
        return device == Prefs.deviceID || isMyName(baby.onDutyName ?? "")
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

    /// When this phone is next the only one on: now, or when its next block
    /// starts. Nil with no turn of its own coming up.
    static func nextTurn(for baby: Baby, from now: Date = .now, calendar: Calendar = .current) -> Date? {
        if baby.onDutyDeviceID != nil { return tookOver(baby) ? now : nil }
        if let block = scheduled(for: baby, at: now, calendar: calendar), isMine(block) { return now }
        return blocks(for: baby).filter(isMine).compactMap { block in
            calendar.nextDate(after: now, matching: DateComponents(hour: block.startMinute / 60, minute: block.startMinute % 60), matchingPolicy: .nextTime)
        }.min()
    }

    static func onDutyLabel(for baby: Baby, at date: Date = .now) -> String? {
        if let name = baby.onDutyName, baby.onDutyDeviceID != nil { return name }
        return scheduled(for: baby, at: date)?.name
    }
}
