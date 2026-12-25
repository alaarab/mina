import CloudKit
import Combine
import CoreData
import SwiftUI
import UIKit

/// The iCloud side of a two-phone log: making the share, accepting the
/// partner's, saying who is on it, and watching the mirroring for the line
/// Settings shows when sync is stuck.

// MARK: The share

/// Creates the CloudKit share for the baby, accepts one from a partner, and
/// describes who is on it.
@MainActor
final class ShareManager: ObservableObject {
    static let shared = ShareManager()

    struct Item: Identifiable {
        let id = UUID()
        let share: CKShare
        let access: ShareAccess
    }

    @Published var item: Item?
    @Published var error: String?

    let persistence = PersistenceController.shared
    var cloudContainer: CKContainer { CKContainer(identifier: PersistenceController.cloudContainerIdentifier) }

    func existingShare(for baby: Baby) -> CKShare? {
        (try? persistence.container.fetchShares(matching: [baby.objectID]))?[baby.objectID]
    }

    /// Opens the system sharing sheet, creating the share on first use.
    /// Share creation talks to iCloud, so it checks the account first and
    /// gives up after 30 seconds instead of spinning forever.
    func present(for baby: Baby, inviting access: ShareAccess) async {
        do {
            if let share = existingShare(for: baby) {
                item = Item(share: share, access: access)
                return
            }
            let status = try await cloudContainer.accountStatus()
            guard status == .available else {
                throw ShareError.noAccount(status)
            }
            let container = persistence.container
            let share = try await ICloudAnswer.wait(.seconds(30), else: ShareError.timedOut) { @MainActor in   // `baby` is this thread's
                try await container.share([baby], to: nil).1
            }
            share[CKShare.SystemFieldKey.title] = "\(baby.displayName)'s log" as CKRecordValue
            item = Item(share: share, access: access)
        } catch {
            self.error = (error as? ShareError)?.errorDescription ?? SyncTrouble(error).whySharingFailed
        }
    }

    enum ShareError: LocalizedError {
        case noAccount(CKAccountStatus)
        case timedOut

        var errorDescription: String? {
            switch self {
            case .noAccount(.noAccount): return "This phone isn't signed in to iCloud. Sign in under Settings > Apple Account, then try again."
            case .noAccount(.restricted): return "iCloud is restricted on this phone (Screen Time or a profile)."
            case .noAccount: return "iCloud isn't available right now. Try again in a minute."
            case .timedOut: return "iCloud didn't answer in 30 seconds. Check the iCloud line below for a sync error, make sure iCloud Drive is on for Mina in Settings > Apple Account > iCloud, and try again."
            }
        }
    }

    /// Called straight from the scene and app delegates, which are nonisolated,
    /// so this reads the persistence controller from its own static rather than
    /// through the main-actor-isolated `persistence` property.
    nonisolated func accept(_ metadata: CKShare.Metadata) {
        guard metadata.participantRole != .owner else {
            Task { @MainActor in self.error = Invite.ownWords }
            return
        }
        let persistence = PersistenceController.shared
        if persistence.sharedStore == nil { persistence.openMissingStores() }
        guard let store = persistence.sharedStore else {
            // iOS delivers an invite once. Dropped here, the partner's phone
            // just looks empty, with nothing to say why.
            let reason = persistence.loadError.map { " (\($0.localizedDescription))" } ?? ""
            Task { @MainActor in self.error = "Mina couldn't open its storage for shared logs\(reason). Close Mina, open it again, then tap the invite link once more." }
            return
        }
        // The log takes a while to arrive; until then the first screen says it is coming.
        let context = persistence.container.viewContext
        let sharedBefore = context.performAndWait { ((try? context.fetch(Baby.request())) ?? []).filter(persistence.isShared).compactMap(\.id) }
        Invite.opened(sharedBefore: sharedBefore)
        persistence.container.acceptShareInvitations(from: [metadata], into: store) { _, error in
            guard let error else { return }
            Invite.failed()
            Task { @MainActor in self.error = "\(error.localizedDescription)\n\nOpen the invite in Messages again to try once more." }
        }
    }

    struct Participant: Identifiable {
        let id: String
        let name: String
        let isOwner: Bool
        let canWrite: Bool
        let accepted: Bool
    }

    /// Everyone on the share, with what they can do. Owner first.
    /// Takes the share rather than the baby: a screen that already looked it
    /// up should not pay for a second `fetchShares` on every redraw.
    func participants(of share: CKShare?) -> [Participant] {
        guard let share else { return [] }
        let formatter = PersonNameComponentsFormatter()
        formatter.style = .short
        return zip(share.participants, Self.ids(on: share)).map { participant, id in
            let identity = participant.userIdentity
            let name = identity.nameComponents.map { formatter.string(from: $0) }
                ?? identity.lookupInfo?.emailAddress ?? identity.lookupInfo?.phoneNumber ?? ""
            return Participant(id: id, name: name.isEmpty ? Participant.unnamed : name,
                               isOwner: participant.role == .owner, canWrite: participant.permission == .readWrite,
                               accepted: participant.acceptanceStatus == .accepted)
        }.sorted { $0.isOwner && !$1.isOwner }
    }

    private static func ids(on share: CKShare) -> [String] {
        Participant.ids(share.participants.map { $0.userIdentity.userRecordID?.recordName ?? $0.userIdentity.lookupInfo?.emailAddress ?? $0.userIdentity.lookupInfo?.phoneNumber })
    }

    /// Lets one person who could only view the log change it, and saves the share to iCloud.
    func allowChanges(by person: Participant, to baby: Baby) async {
        guard !persistence.isShared(baby) else { error = "Only the person who shared the log can change this. Ask them to do it on their phone."; return }
        guard let share = existingShare(for: baby), let place = Self.ids(on: share).firstIndex(of: person.id) else { error = "\(person.name) isn't on this log any more."; return }
        let participant = share.participants[place], before = participant.permission
        participant.permission = .readWrite
        do {
            let database = cloudContainer.privateCloudDatabase
            let results = try await database.modifyRecords(saving: [share], deleting: [], savePolicy: .changedKeys)
            // The call itself succeeds when iCloud turns the share down; the
            // refusal is only in the result for that record.
            let saved = try results.saveResults[share.recordID]?.get() as? CKShare
            objectWillChange.send()
            // iCloud tells the other phones, not the one that changed it. Until
            // Core Data was told, the row went on saying "view only".
            guard let store = persistence.privateStore else { return }
            persistence.container.persistUpdatedShare(saved ?? share, in: store) { _, _ in
                Task { @MainActor in self.objectWillChange.send() }
            }
        } catch {
            participant.permission = before
            self.error = "Couldn't update the share: \(error.localizedDescription)"
        }
    }

    /// "Shared with Sam" or "Not shared yet".
    ///
    /// The email or phone fallback shows the address the owner typed into the
    /// share sheet themselves, back to that same owner, and only when iCloud has
    /// no name for the participant yet. It is not shown to the invitee, and it
    /// reveals nothing the person reading it did not already provide. Deliberate,
    /// and written down in docs/SECURITY.md.
    func describe(_ share: CKShare?, baby: Baby) -> String {
        guard let share else { return "Not shared yet" }
        let formatter = PersonNameComponentsFormatter()
        formatter.style = .short
        let others = share.participants
            .filter { $0.userIdentity.userRecordID != share.currentUserParticipant?.userIdentity.userRecordID }
            .compactMap { participant -> String? in
                if let components = participant.userIdentity.nameComponents { return formatter.string(from: components) }
                return participant.userIdentity.lookupInfo?.emailAddress ?? participant.userIdentity.lookupInfo?.phoneNumber
            }
        if persistence.isShared(baby) {
            let owner = share.owner.userIdentity.nameComponents.map { formatter.string(from: $0) }
            return owner.map { "Shared with you by \($0)" } ?? "Shared with you"
        }
        // The share is made before the invite is: closing the sheet leaves one with nobody on it.
        if others.isEmpty { return share.participants.count > 1 ? "Invite sent, waiting for your partner" : "Nobody invited yet" }
        return "Shared with \(others.joined(separator: ", "))"
    }
}

/// What the people invited from the sharing sheet can do.
///
/// Apple doesn't say which of the two its sheet starts with where it offers both. With only
/// one of them, an invite "defaults to the included" one, so the first one offers only that:
/// nobody invites a partner who then can't log, or a sitter who can delete.
/// https://developer.apple.com/documentation/uikit/uicloudsharingcontroller/availablepermissions
/// It must not be set on the share itself: that lets in everybody who has the link.
/// https://developer.apple.com/documentation/cloudkit/ckshare/publicpermission
enum ShareAccess: CaseIterable {
    case change, view
    /// Who is on the log already may be either, and stays that.
    case either

    static func offered(isOwner: Bool, hasOthers: Bool) -> [ShareAccess] { isOwner && !hasOthers ? [.change, .view] : [.either] }

    var allowsChange: Bool { self != .view }
    var allowsView: Bool { self != .change }
}

extension ShareManager.Participant {
    static let unnamed = "Invited person"

    /// Somebody iCloud knows nothing of yet goes by their place: two of them are two people.
    static func ids(_ known: [String?]) -> [String] { known.enumerated().map { place, id in id ?? "person \(place)" } }

    /// Under Settings → Sharing, next to the name.
    var rights: String {
        isOwner ? "owner" : (accepted ? "" : "invited, ") + (canWrite ? "can make changes" : "view only")
    }

    /// One at a time and by name: one button for everybody would also let a grandparent make
    /// changes who was invited to view the log on purpose.
    var allowTitle: String { "Let \(name == Self.unnamed ? "this person" : name) make changes" }
}

/// Waits for iCloud, but not forever. A task group can't: before it throws it
/// waits for every task in it, and the call that never answers is one of them.
enum ICloudAnswer {
    static func wait<Answer: Sendable>(_ limit: Duration, else late: Error, for work: @escaping @Sendable () async throws -> Answer) async throws -> Answer {
        // Whoever is first finishes the stream; what comes after that is ignored.
        let answers = AsyncThrowingStream<Answer, Error> { stream in
            Task {
                do { stream.yield(try await work()); stream.finish() } catch { stream.finish(throwing: error) }
            }
            Task {
                try? await Task.sleep(for: limit)
                stream.finish(throwing: late)
            }
        }
        for try await answer in answers { return answer }
        throw late
    }
}

// MARK: Who still has the log

extension SharingEnded.Others {
    init(_ share: CKShare?) {
        let people = (share?.participants ?? []).filter { $0.role != .owner && $0.acceptanceStatus != .removed }
        self = people.contains { $0.acceptanceStatus == .accepted } ? .accepted : people.isEmpty ? .nobody : .invited
    }

    /// iCloud's names for those who accepted, empty where it has none here.
    static func names(on share: CKShare?) -> [String] {
        (share?.participants ?? []).filter { $0.role != .owner && $0.acceptanceStatus == .accepted }.map { $0.userIdentity.userRecordID?.recordName ?? "" }
    }
}

extension SharingEnded {
    /// Each log this parent shares, or shared. `isHere` is `OwnLog.isHere()`: on
    /// a new phone the shifts can arrive before the share does. `known` is what
    /// the sharing sheet has just done.
    static func check(in context: NSManagedObjectContext, persistence: PersistenceController = .shared, isHere: Bool, known: (log: NSManagedObjectID, share: CKShare?)? = nil) {
        for baby in (try? context.fetch(Baby.request())) ?? [] where !persistence.isShared(baby) {
            /// The Apple Account a phone logs with.
            func account(of phone: String) -> String? {
                let request = LogEntry.request()
                request.predicate = NSPredicate(format: "baby == %@ AND deviceID == %@", baby, phone)
                request.fetchLimit = 5
                return ((try? context.fetch(request)) ?? []).lazy.compactMap { persistence.container.record(for: $0.objectID)?.creatorUserRecordID?.recordName }.first
            }
            var share = known?.share
            do {
                try check(baby, in: context, others: {
                    if let known, known.log == baby.objectID { return Others(known.share) }
                    guard isHere, let shares = try? persistence.container.fetchShares(matching: [baby.objectID]) else { return nil }
                    share = shares[baby.objectID]
                    return Others(share)
                }, isOnThisAccount: { phone in
                    isOneAccount(account(of: Prefs.deviceID), account(of: phone), thisAccount: CKCurrentUserDefaultName)
                }, people: { Others.names(on: share) }, account: account)
            } catch { NSLog("shifts after sharing: \(error)") }
        }
    }
}

// MARK: Share sheet

struct CloudSharingView: UIViewControllerRepresentable {
    let share: CKShare
    let access: ShareAccess
    let container: CKContainer
    let title: String
    let log: NSManagedObjectID

    func makeCoordinator() -> Coordinator { Coordinator(title: title, log: log) }

    func makeUIViewController(context: Context) -> UICloudSharingController {
        let controller = UICloudSharingController(share: share, container: container)
        // Only by invite, never for whoever has the link.
        controller.availablePermissions = [.allowPrivate]
        if access.allowsChange { controller.availablePermissions.insert(.allowReadWrite) }
        if access.allowsView { controller.availablePermissions.insert(.allowReadOnly) }
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: UICloudSharingController, context: Context) {}

    final class Coordinator: NSObject, UICloudSharingControllerDelegate {
        let title: String
        let log: NSManagedObjectID
        init(title: String, log: NSManagedObjectID) { (self.title, self.log) = (title, log) }

        func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: Error) {
            Task { @MainActor in ShareManager.shared.error = error.localizedDescription }
        }
        func cloudSharingControllerDidSaveShare(_ csc: UICloudSharingController) { shareChanged(to: csc.share) }
        func cloudSharingControllerDidStopSharing(_ csc: UICloudSharingController) {
            shareChanged(to: nil)
            // Whoever isn't its owner has just left the log.
            let persistence = PersistenceController.shared
            if let baby = try? persistence.container.viewContext.existingObject(with: log) as? Baby, persistence.isShared(baby), let id = baby.id { SharedLogs.leave(id) }
        }

        /// Core Data hears of it by itself. The alarm shouldn't wait for that.
        private func shareChanged(to share: CKShare?) {
            let context = PersistenceController.shared.newBackgroundContext()
            context.perform { [log] in SharingEnded.check(in: context, isHere: false, known: (log, share)) }
        }

        func itemTitle(for csc: UICloudSharingController) -> String? { title }
        func itemType(for csc: UICloudSharingController) -> String? { "com.alaarab.mina.log" }
    }
}

// MARK: Sync health

/// Watches CloudKit import/export events so Settings can say whether sync is
/// healthy, and why not when it isn't.
@MainActor
final class SyncMonitor: ObservableObject {
    @Published private(set) var troubles = SyncTroubles() { didSet { SyncTroubles.latest = troubles } }
    @Published var lastSuccess: Date?
    @Published var accountStatus: CKAccountStatus = .couldNotDetermine
    /// Latest outcome per CloudKit step, so Settings can say which one is stuck.
    @Published var steps: [String: String] = [:]

    private var observer: NSObjectProtocol?

    init() {
        observer = NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: .main
        ) { [weak self] notification in
            guard let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event else { return }
            Task { @MainActor in self?.handle(event) }
        }
        Task { await refreshAccount() }
    }

    /// The most recent error text per step, including CloudKit's per-record detail.
    @Published var details: [String: String] = [:]

    private func handle(_ event: NSPersistentCloudKitContainer.Event) {
        let step: String
        switch event.type {
        case .setup: step = "Setup"
        case .import: step = "Import"
        case .export: step = "Export"
        @unknown default: step = "Other"
        }
        // The private store holds a log you created; the shared store one your partner shared.
        let persistence = PersistenceController.shared
        let store = event.storeIdentifier == persistence.sharedStore?.identifier ? SyncTroubles.shared : "Your log"
        let name = "\(store) \(step)"
        if name == "Your log Import" {
            let babies = try? persistence.container.viewContext.fetch(Baby.request())
            let isEmpty = babies.map { AutoBackup.ownLogs($0, isShared: persistence.isShared).isEmpty } ?? false
            OwnLog.imported(until: event.endDate, failed: event.error != nil, intoEmptyLog: isEmpty)
        }
        guard let endDate = event.endDate else {
            steps[name] = "running…"
            return
        }
        if let error = event.error {
            let nsError = error as NSError
            var lines = ["\(nsError.domain) \(nsError.code): \(nsError.localizedDescription)"]
            lines += Self.nestedErrors(in: nsError).prefix(6)
            troubles.failed(name, nsError)
            steps[name] = "failed \(Format.time(endDate))"
            details[name] = lines.joined(separator: "\n")
        } else {
            troubles.worked(name)
            lastSuccess = endDate
            steps[name] = "ok \(Format.time(endDate))"
            details[name] = nil
        }
    }

    /// CloudKit buries the useful message two levels down; dig it out.
    static func nestedErrors(in error: NSError, depth: Int = 0) -> [String] {
        guard depth < 3 else { return [] }
        var found: [String] = []
        func describe(_ any: Any) {
            guard let nested = any as? NSError else { return }
            var text = "\(nested.domain) \(nested.code): \(nested.localizedDescription)"
            if let reason = nested.userInfo[NSLocalizedFailureReasonErrorKey] as? String { text += " — \(reason)" }
            if let server = nested.userInfo["ServerErrorDescription"] as? String { text += " — \(server)" }
            found.append(text)
            found += nestedErrors(in: nested, depth: depth + 1)
        }
        if let partial = error.userInfo[CKPartialErrorsByItemIDKey] as? [AnyHashable: Any] { partial.values.prefix(6).forEach(describe) }
        if let detailed = error.userInfo[NSDetailedErrorsKey] as? [Any] { detailed.prefix(6).forEach(describe) }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] { describe(underlying) }
        if let server = error.userInfo["ServerErrorDescription"] as? String { found.append(server) }
        return found
    }

    /// One line per store, only for stores that have reported anything.
    var stepsText: String {
        ["Your log", "Shared log"].compactMap { store -> String? in
            let parts = ["Setup", "Export", "Import"].compactMap { step in steps["\(store) \(step)"].map { "\(step) \($0)" } }
            return parts.isEmpty ? nil : "\(store): " + parts.joined(separator: " · ")
        }.joined(separator: "\n")
    }

    func refreshAccount() async {
        let container = CKContainer(identifier: PersistenceController.cloudContainerIdentifier)
        accountStatus = (try? await container.accountStatus()) ?? .couldNotDetermine
    }

    var statusText: String {
        switch accountStatus {
        case .available:
            if let line = troubles.line { return line }
            if let lastSuccess { return "Synced \(Format.ago(from: lastSuccess))" }
            return "Signed in, waiting for first sync"
        case .noAccount: return "Not signed in. Sign in at the top of the phone's own Settings app"
        case .restricted: return "iCloud is restricted on this phone"
        case .temporarilyUnavailable: return "iCloud is temporarily unavailable"
        default: return "Checking iCloud…"
        }
    }
}
