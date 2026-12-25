import CoreData
import Foundation

/// The schedule that came with a backup, for the Shifts screen to offer.
///
/// It doesn't go into the log with the entries. That log starts again on one
/// phone: with Kim's shifts in it this phone would keep quiet through them,
/// while Kim's has no log to ring for. So it waits here, on this phone alone,
/// until everybody in it has the log again and a parent says so, and then it is
/// saved like one that was typed. Any schedule made meanwhile takes its place.
enum ShiftsFromBackup {
    enum Offer: Equatable {
        case ready([ShiftBlock])
        /// Whose phone hasn't logged anything here yet. Empty for one without a name.
        case waiting(for: [String])
    }

    private static let key = "shifts.fromBackup"   // [baby id: the blocks as JSON]

    static func keep(_ blocks: [ShiftBlock]?, for baby: Baby) {
        let day = 0..<24 * 60
        let blocks = (blocks ?? []).filter { day.contains($0.startMinute) && day.contains($0.endMinute) }
        guard let id = baby.id?.uuidString, !blocks.isEmpty, Shifts.blocks(for: baby).isEmpty, let data = try? JSONEncoder().encode(blocks) else { return }
        kept[id] = data
    }

    static func offer(for baby: Baby, in context: NSManagedObjectContext) -> Offer? {
        guard Shifts.blocks(for: baby).isEmpty, let data = baby.id.flatMap({ kept[$0.uuidString] }),
              let blocks = try? JSONDecoder().decode([ShiftBlock].self, from: data) else { return nil }
        var missing: [String] = []
        for block in blocks where !Shifts.isHere(block, for: baby, in: context) {
            let name = Shifts.isUnnamed(block.name) ? "" : block.name.trimmingCharacters(in: .whitespaces)
            if !missing.contains(name) { missing.append(name) }
        }
        return missing.isEmpty ? .ready(blocks) : .waiting(for: missing)
    }

    static func forget(_ baby: Baby) {
        guard let id = baby.id?.uuidString, kept[id] != nil else { return }
        kept[id] = nil
    }

    private static var kept: [String: Data] {
        get { Prefs.defaults.dictionary(forKey: key) as? [String: Data] ?? [:] }
        set { Prefs.defaults.set(newValue, forKey: key) }
    }

    // MARK: Words

    /// "10:00 PM to 6:00 AM, Kim"
    static func line(_ block: ShiftBlock, for baby: Baby, calendar: Calendar = .current) -> String {
        func time(_ minute: Int) -> String { Format.time(calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: .now) ?? .now) }
        let name = Shifts.isMine(block) && Shifts.isUnnamed(block.name) ? "you" : Shifts.isUnnamed(block.name) ? baby.unnamedOther : block.name
        return "\(time(block.startMinute)) to \(time(block.endMinute)), \(name)"
    }

    static func waiting(for names: [String], baby: Baby) -> String {
        let who = names.map { $0.isEmpty ? baby.unnamedOther : $0 }.joined(separator: " and ")
        return "The backup has your old shifts. You can use them again here once \(who) \(names.count == 1 ? "has" : "have") logged something in \(baby.displayName)'s log. Until then every phone with the log rings."
    }
}

extension Shifts {
    /// Whether whoever has this block has the log as well: it is this parent's,
    /// or their phone has logged something. What a backup brought back says
    /// nothing of that: it doesn't know which phone an entry is from.
    static func isHere(_ block: ShiftBlock, for baby: Baby, in context: NSManagedObjectContext) -> Bool {
        if isMine(block) { return true }
        if !isUnnamed(block.name) { return phone(goingBy: block.name, for: baby, in: context) != nil }
        guard let phone = block.deviceID, !SharingEnded.phones(without: baby).contains(phone) else { return false }
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND deviceID == %@", baby, phone)
        request.fetchLimit = 1
        return ((try? context.count(for: request)) ?? 0) > 0
    }
}
