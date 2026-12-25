import Combine
import CoreData
import SwiftUI
import UIKit

/// iOS shows one sheet or alert at a time. A second one asked for meanwhile is
/// dropped, and SwiftUI goes on as if it were on screen.
@MainActor
enum Screen {
    static var isCovered: Bool {
        UIApplication.shared.connectedScenes.contains { ($0 as? UIWindowScene)?.keyWindow?.rootViewController?.presentedViewController != nil }
    }

    /// Returns once the screen has settled and nothing covers it. Throws when
    /// the task is cancelled, because there is nothing left to show.
    static func uncovered() async throws {
        repeat { try await Task.sleep(for: .milliseconds(500)) } while isCovered
    }
}

/// Merges, and keeps how that went for `RootView` to say. Settings can't: once
/// the log on screen has moved, the app goes on with the shared one, and every
/// tab starts anew.
@MainActor
final class MergeAnswer: ObservableObject {
    static let shared = MergeAnswer()
    @Published var result: String?
    @Published var error: String?
    /// Logs that couldn't be merged. Asked again at the next launch, not in a loop.
    private(set) var unmerged: Set<NSManagedObjectID> = []

    func merge(_ offer: MergeOffer, in context: NSManagedObjectContext, logbook: Logbook = .shared, backups: AutoBackup = AutoBackup(), isHere: Bool? = nil, troubles: SyncTroubles = .latest) {
        do {
            if let full = troubles.notSent(inPartnersLog: true) { throw SharedLogFull(title: full.title) }
            let moved = try offer.merge(in: context, logbook: logbook, backups: backups, isHere: isHere)
            result = "\(Format.count(moved, "entry", "entries")) moved into the shared log."
        } catch {
            unmerged.insert(offer.local.objectID)
            self.error = error.localizedDescription
        }
    }
}

/// What can come up on any screen at any moment: an invite fails, or the
/// partner's log arrives, while a bottle is being typed in or "What's new" is
/// open. The first in line is shown once the screen is free, then the next.
enum RootAlert: Equatable {
    /// First: iOS hands an invite over once, and this says to open it again.
    case sharing(String)
    /// Tapped in the phone's search. A sheet with the entry, or the word that it is gone.
    case entry(UUID)
    /// The idea widget was tapped: a sheet with Learning & play.
    case ideas
    /// The log a partner shared has left this phone.
    case gone(String)
    /// The backup of a log that was gone, when not all of it is back.
    case backup(String)
    case notMerged(String)
    case merged(String)
    case offer(MergeOffer)

    static func next(sharingError: String?, mergeError: String?, mergeResult: String?, offer: MergeOffer?, backup: String? = nil, gone: String? = nil, entry: UUID? = nil, ideas: Bool = false) -> RootAlert? {
        if let sharingError { return .sharing(sharingError) }
        if let entry { return .entry(entry) }
        if ideas { return .ideas }
        return gone.map(RootAlert.gone) ?? backup.map(RootAlert.backup) ?? mergeError.map(notMerged) ?? mergeResult.map(merged) ?? offer.map(RootAlert.offer)
    }

    func title(hasLog: Bool) -> String {
        switch self {
        case .sharing(Invite.ownWords): return "This is your own invite"
        case .sharing: return hasLog ? "Sharing problem" : "Couldn't open the shared log"
        case .entry: return "That entry isn't here"
        case .ideas: return "Learning & play"
        case .gone: return "No longer on this phone"
        case .backup: return "Your backup"
        case .notMerged: return "Couldn't merge"
        case .merged: return "Merged"
        case .offer: return "Merge your log?"
        }
    }
}
