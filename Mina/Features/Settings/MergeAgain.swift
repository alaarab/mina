import CoreData
import Foundation

/// The merge question a parent once answered with "Keep both", asked again from
/// Settings, under Baby.
extension MergeOffer {
    /// Where "Keep both" is remembered, so that it isn't asked at every launch.
    static func declinedKey(_ local: Baby) -> String { "merge.declined.\(local.id?.uuidString ?? "")" }

    /// Two logs that still look like one baby: those of the baby on screen, or
    /// else the first there are. Nil once they are merged or renamed.
    static func again(in babies: [Baby], shown: Baby, isShared: (Baby) -> Bool, isViewOnly: (Baby) -> Bool = { _ in false }) -> MergeOffer? {
        let name = shown.displayName.lowercased()
        return find(in: babies, isShared: isShared, isViewOnly: isViewOnly) { $0.displayName.lowercased() != name }
            ?? find(in: babies, isShared: isShared, isViewOnly: isViewOnly) { _ in false }
    }

    /// When each parent shared a log with the other, both phones have one of
    /// their own to give up. If both merged, each would delete the log the other
    /// had just moved everything into. Both work out the same answer here, so
    /// only one of them may.
    func isPartnersToMerge(partnerIsOnMine: Bool) -> Bool {
        guard partnerIsOnMine else { return false }
        guard let mine = local.id, let theirs = shared.id else { return true }
        return mine.uuidString < theirs.uuidString
    }

    /// Whether somebody else may be in a log this phone shared. An invite is
    /// enough: iCloud can take a while to say that it was accepted.
    static func partnerMayBeOn(_ people: [ShareManager.Participant]) -> Bool { people.contains { !$0.isOwner } }

    func question(entries: Int, partnerIsOnMine: Bool) -> String {
        "You already had a log for \(local.displayName) with \(Format.count(entries, "entry", "entries")) on this phone. Move them into the log that was shared with you\(local.displayName.lowercased() == shared.displayName.lowercased() ? "" : " for \(shared.displayName)")? "
            + "Your own log is removed afterwards\(partnerIsOnMine ? ", on every phone that has it" : ""), and the two can't be separated again."
            + (local.displayName.lowercased() == shared.displayName.lowercased() ? "" : " Only merge them if both are for the same child.")
            // In this order: what they log after switching goes to the log that
            // stays. "Showing" and "shared" are what 1.1.1 has there as well.
            + (partnerIsOnMine ? "\n\nFirst, on the other parent's phone: look at the latest entry, then open Settings and, under Baby, set “Showing” to the log not marked “shared”. Merge once that entry is here, or it would be lost. If it asks to merge there too, choose Keep both." : "")
    }

    static let partnersTurn = "Each of you has shared a log with the other. If you both merged, both logs would be removed, so only one phone can do it, and here that is the other parent's: in Mina's Settings, under Baby. If it isn't there, update Mina on that phone. If they never joined your log, stop sharing it, and you can merge here."
}
