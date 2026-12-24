import CoreData
import Foundation

/// The writes behind who's on; reading it is in Shifts.swift. Stored on the
/// shared baby, so a change here reaches the partner's phone.
extension Shifts {
    static func save(_ blocks: [ShiftBlock], to baby: Baby, in context: NSManagedObjectContext) throws {
        let owned = blocks.map { withOwner($0, baby: baby, in: context) }
        baby.shiftsJSON = String(data: try JSONEncoder().encode(owned), encoding: .utf8)
        try Logbook.commit(context)
    }

    static func takeOver(_ baby: Baby, in context: NSManagedObjectContext) throws {
        baby.onDutyDeviceID = Prefs.deviceID
        baby.onDutyName = Prefs.yourName.isEmpty ? "Me" : Prefs.yourName
        baby.onDutySince = .now
        try Logbook.commit(context)
    }

    /// Back to "everyone" (or the schedule, if there is one).
    static func handOff(_ baby: Baby, in context: NSManagedObjectContext) throws {
        baby.onDutyDeviceID = nil
        baby.onDutyName = nil
        baby.onDutySince = nil
        try Logbook.commit(context)
    }

    // MARK: Whose block

    /// Every block starts out tied to the phone it was typed on. Typed for the
    /// partner, that rang the wrong parent all through the partner's shift. The
    /// log knows which phone goes by that name, so the block is tied to that
    /// one, which the partner's phone understands whatever version it runs.
    private static func withOwner(_ block: ShiftBlock, baby: Baby, in context: NSManagedObjectContext) -> ShiftBlock {
        guard let phone = isMyName(block.name) ? Prefs.deviceID : phone(goingBy: block.name, for: baby, in: context) else { return block }
        var owned = block
        owned.deviceID = phone
        return owned
    }

    /// The phone that last logged under this name. That can be this one, under
    /// the name it had before.
    private static func phone(goingBy name: String, for baby: Baby, in context: NSManagedObjectContext) -> String? {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return nil }
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND deviceID != nil AND loggedBy CONTAINS[cd] %@", baby, name)
        request.fetchLimit = 50
        return (try? context.fetch(request))?.first { $0.loggedBy?.lowercased() == name.lowercased() }?.deviceID
    }

    /// Schedules saved by 1.1.1 can hold a partner's block tied to this phone.
    static func repairOwners(for baby: Baby, in context: NSManagedObjectContext) throws {
        let saved = blocks(for: baby)
        let repaired = saved.map { $0.deviceID == nil || $0.deviceID == Prefs.deviceID ? withOwner($0, baby: baby, in: context) : $0 }
        if repaired != saved { try save(repaired, to: baby, in: context) }
    }
}
