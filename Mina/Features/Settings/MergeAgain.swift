import CoreData
import Foundation

/// The merge question a parent once answered with "Keep both", asked again from
/// Settings, under Baby.
extension MergeOffer {
    /// Where "Keep both" is remembered, so that it isn't asked at every launch.
    static func declinedKey(_ local: Baby) -> String { "merge.declined.\(local.id?.uuidString ?? "")" }

    /// Two logs that still look like one baby: those of the baby on screen, or
    /// else the first there are. Nil once they are merged or renamed.
    static func again(in babies: [Baby], shown: Baby, isShared: (Baby) -> Bool) -> MergeOffer? {
        let name = shown.displayName.lowercased()
        return find(in: babies, isShared: isShared) { $0.displayName.lowercased() != name }
            ?? find(in: babies, isShared: isShared) { _ in false }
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

    func question(entries: Int, partnerIsOnMine: Bool) -> String {
        "You already had a log for \(local.displayName) with \(Format.count(entries, "entry", "entries")) on this phone. Move them into the log your partner shared\(local.displayName.lowercased() == shared.displayName.lowercased() ? "" : " for \(shared.displayName)")? "
            + "Your own log is removed afterwards\(partnerIsOnMine ? ", on your partner's phone too" : ""), and the two can't be separated again."
    }

    static let partnersTurn = "Each of you has shared a log with the other. If you both merged, both logs would be removed, so only one phone can do it, and here that is your partner's: in Mina's Settings, under Baby."
}
