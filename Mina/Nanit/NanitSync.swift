import BackgroundTasks
import Combine
import CoreData
import Foundation
import UIKit

/// A sleep the camera saw: when she went down and, if known, when she woke.
struct NanitSleepEvent: Equatable {
    let startID: Int
    let start: Date
    var endID: Int?
    var end: Date?
}

/// Turns Nanit's message feed into sleep events. Nanit's type names for
/// sleep aren't documented, so anything with "sleep" in the name starts a
/// sleep and anything with "wake"/"awake"/"woke" ends it. Settings shows the
/// raw types the account actually sends so the mapping can be tightened.
enum NanitEventMapper {
    static func isSleepStart(_ type: String) -> Bool {
        let lower = type.lowercased()
        return (lower.contains("sleep") || lower.contains("asleep")) && !isWake(type)
    }

    static func isWake(_ type: String) -> Bool {
        let lower = type.lowercased()
        return lower.contains("wake") || lower.contains("awake") || lower.contains("woke")
    }

    static func sleepEvents(from messages: [NanitMessage]) -> [NanitSleepEvent] {
        var events: [NanitSleepEvent] = []
        for message in messages.sorted(by: { $0.time < $1.time }) {
            if isSleepStart(message.type) {
                events.append(NanitSleepEvent(startID: message.id, start: message.time))
            } else if isWake(message.type), let index = events.lastIndex(where: { $0.end == nil && $0.start < message.time }) {
                events[index].endID = message.id
                events[index].end = message.time
            }
        }
        return events
    }
}

@MainActor
final class NanitSync: ObservableObject {
    static let shared = NanitSync()
    // Constants, not state: `nonisolated` so the background-task registration and
    // PartnerAlerts can read them without hopping to the main actor.
    nonisolated static let refreshTaskID = "com.alaarab.mina.nanit-sync"
    nonisolated static let source = "Nanit"

    private nonisolated static let babyKey = "nanit.baby"
    private nonisolated static let logBabyKey = "nanit.logBaby"
    private nonisolated static let linkedAtKey = "nanit.linkedAt"
    private nonisolated static let processedKey = "nanit.processed"
    private nonisolated static let seenTypesKey = "nanit.seenTypes"
    private nonisolated static let lastSyncKey = "nanit.lastSync"

    @Published private(set) var baby: NanitBaby?
    @Published private(set) var lastSync: Date?
    @Published private(set) var lastError: String?
    @Published private(set) var seenTypes: [String] = []
    @Published private(set) var syncing = false

    let client: NanitClient
    private let logbook: Logbook
    private let isOn: Bool
    /// Goes up with every Connect and Disconnect, so that a sync which had to wait
    /// for Nanit can tell that it is about a camera that is no longer linked.
    private var links = 0

    var isLinked: Bool { baby != nil && tokens != nil }

    init(client: NanitClient = NanitClient(), logbook: Logbook = .shared, isOn: Bool = FeatureFlags.nanit) {
        self.client = client
        self.logbook = logbook
        self.isOn = isOn
        if let data = Prefs.defaults.data(forKey: Self.babyKey) { baby = try? JSONDecoder().decode(NanitBaby.self, from: data) }
        lastSync = Prefs.defaults.object(forKey: Self.lastSyncKey) as? Date
        seenTypes = Prefs.defaults.stringArray(forKey: Self.seenTypesKey) ?? []
    }

    private(set) var tokens: NanitTokens? {
        get { Keychain.get("tokens").flatMap { try? JSONDecoder().decode(NanitTokens.self, from: $0) } }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) { Keychain.set(data, for: "tokens") } else { Keychain.delete("tokens") }
        }
    }

    // MARK: Linking

    func link(tokens: NanitTokens, baby: NanitBaby) {
        links += 1
        self.tokens = tokens
        self.baby = baby
        Prefs.defaults.set(try? JSONEncoder().encode(baby), forKey: Self.babyKey)
        Prefs.defaults.set(logbook.currentBaby(in: logbook.persistence.container.viewContext)?.id?.uuidString, forKey: Self.logBabyKey)
        Prefs.defaults.set(Date.now, forKey: Self.linkedAtKey)
        lastError = nil
        Task { await sync() }
    }

    /// Disconnecting leaves nothing behind: the Keychain token, the camera, the
    /// processed message IDs, the seen type list and the scheduled background
    /// refresh all go. Reconnecting later starts from a clean slate, which is
    /// also what makes a re-link re-import recent sleeps that were deleted,
    /// instead of silently skipping them as already processed.
    func unlink() {
        links += 1
        tokens = nil
        baby = nil
        for key in [Self.babyKey, Self.logBabyKey, Self.linkedAtKey, Self.processedKey, Self.seenTypesKey, Self.lastSyncKey] { Prefs.defaults.removeObject(forKey: key) }
        seenTypes = []
        lastSync = nil
        lastError = nil
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshTaskID)
    }

    /// Where the feature is off there is no Disconnect to tap, so what an earlier
    /// build left of a camera goes when Mina starts.
    func forgetWhereOff() {
        if !isOn, baby != nil || tokens != nil { unlink() }
    }

    private func validToken() async throws -> String {
        guard var current = tokens else { throw NanitError.sessionExpired }
        if Date.now.timeIntervalSince(current.issuedAt) > 50 * 60 {
            let link = links
            current = try await client.refresh(current.refreshToken)
            guard link == links else { throw CancellationError() }   // or it would be signed in again
            tokens = current
        }
        return current.accessToken
    }

    // MARK: Sync

    /// Does nothing where the feature is off. A camera can still be linked there,
    /// by an earlier or a personal build, and iOS still starts the background
    /// refresh that one asked for.
    func sync() async {
        guard isOn, let baby, !syncing else { return }
        syncing = true
        defer { syncing = false }
        let link = links
        do {
            let token = try await validToken()
            let messages = try await client.messages(babyUID: baby.uid, limit: 100, token: token)
            guard link == links else { return }
            record(types: messages.map(\.type))
            // Should Nanit start to send milliseconds, tonight would be in the year
            // 58,000. A few minutes are only two clocks that differ.
            let past = messages.filter { $0.time <= .now.addingTimeInterval(5 * 60) }
            try apply(NanitEventMapper.sleepEvents(from: past))
            lastSync = .now
            Prefs.defaults.set(lastSync, forKey: Self.lastSyncKey)
            lastError = nil
        } catch {
            if link == links { lastError = error.localizedDescription }
        }
    }

    private func record(types: [String]) {
        var seen = Set(seenTypes)
        types.forEach { seen.insert($0) }
        seenTypes = seen.sorted()
        Prefs.defaults.set(seenTypes, forKey: Self.seenTypesKey)
    }

    /// Whose crib the camera is over: the baby Mina showed when it was connected,
    /// not the twin it shows now. Builds that didn't note her went by the one shown.
    private func sleeper(in context: NSManagedObjectContext) throws -> Baby? {
        let babies = try context.fetch(Baby.request())
        if let id = Prefs.defaults.string(forKey: Self.logBabyKey).flatMap(UUID.init(uuidString:)) {
            guard let baby = logbook.baby(id, among: babies) else { throw LogbookError.logGone }
            return baby
        }
        let shown = logbook.persistence.preferredBaby(from: babies)
        Prefs.defaults.set(shown?.id?.uuidString, forKey: Self.logBabyKey)
        return shown
    }

    /// Writes new sleep events into the log and closes ones that ended.
    private func apply(_ events: [NanitSleepEvent]) throws {
        var processed = Set(Prefs.defaults.array(forKey: Self.processedKey) as? [Int] ?? [])
        let linkedAt = Prefs.defaults.object(forKey: Self.linkedAtKey) as? Date ?? .distantPast
        let floor = linkedAt.addingTimeInterval(-24 * 3600)
        let context = logbook.persistence.container.viewContext
        guard let target = try sleeper(in: context) else { return }

        // Every event lands in one save, and the after-save hooks run once for
        // the batch rather than once per nap.
        var changed = false
        for event in events where event.start >= floor {
            let isNew = !processed.contains(event.startID)
            let end = event.endID.map(processed.contains) == false ? event.end : nil
            guard isNew || end != nil else { continue }
            // It can be in the log already: from before the camera was connected
            // again, or from the other parent's phone.
            let request = LogEntry.request()
            request.predicate = NSPredicate(format: "baby == %@ AND label == %@", target, "nanit:\(event.startID)")
            request.fetchLimit = 1
            if let entry = try context.fetch(request).first {
                if let end, entry.endedAt == nil {
                    try logbook.requireWriteAccess(to: target)
                    entry.endedAt = end
                    changed = true
                }
            } else if isNew {
                var draft = EntryDraft(kind: .sleep, startedAt: event.start)
                draft.endedAt = event.end
                draft.loggedBy = Self.source
                draft.label = "nanit:\(event.startID)"
                try logbook.add(draft, to: target, in: context, save: false)
                changed = true
            }
            processed.insert(event.startID)
            if let endID = event.endID { processed.insert(endID) }
        }
        if changed {
            try Logbook.commit(context)
            logbook.didChangeEntries(for: target, in: context, feedChanged: false)
        }
        Prefs.defaults.set(Array(processed.sorted().suffix(1000)), forKey: Self.processedKey)
    }

    // MARK: Background refresh

    nonisolated static func registerBackgroundTask() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: refreshTaskID, using: nil) { task in
            Task { @MainActor in
                await NanitSync.shared.sync()
                NanitSync.scheduleBackgroundRefresh()
                task.setTaskCompleted(success: NanitSync.shared.lastError == nil)
            }
        }
    }

    static func scheduleBackgroundRefresh() {
        guard shared.isOn, shared.isLinked else { return }
        let request = BGAppRefreshTaskRequest(identifier: refreshTaskID)
        request.earliestBeginDate = Date.now.addingTimeInterval(30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}
