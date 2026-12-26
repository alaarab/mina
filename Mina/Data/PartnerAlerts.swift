import CloudKit
import CoreData
import UIKit
import UserNotifications
import WidgetKit

/// Turns the other phone's entries into a notification on this one.
///
/// CloudKit delivers a silent push when the shared zone changes, the container
/// imports the records, and the store posts a remote-change notification. We
/// read the persistent history for those transactions, merge them into the UI
/// context (which also covers writes from this phone's widget), and post a
/// local notification for anything the partner logged recently.
final class PartnerAlerts {
    static let shared = PartnerAlerts()
    private static let tokenKey = "partnerAlerts.historyToken"

    private let persistence = PersistenceController.shared
    private let queue = DispatchQueue(label: "mina.partner-alerts")
    private let notifications = SerialTasks()
    private var observer: NSObjectProtocol?
    private var editObserver: NSObjectProtocol?
    /// An iCloud catch-up posts dozens of remote-change notifications in a row.
    /// The merge itself has to happen every time, but the work that follows it
    /// (re-arm the alarm, rebuild the digest, reload the widgets) runs once for
    /// the burst instead of once per notification.
    private let followUp = Throttle(interval: 2)
    /// iCloud wakes Mina for the partner's entries and may suspend it before
    /// the follow-up, two seconds later in a burst, has moved the alarm.
    private let awake = BackgroundTime("Moving the feed alarm for a partner's entry")

    func start() {
        guard observer == nil, !persistence.inMemory else { return }
        if lastToken == nil, let token = persistence.container.persistentStoreCoordinator.currentPersistentHistoryToken(fromStores: nil) {
            lastToken = token   // Don't replay the whole log on first launch.
        }
        observer = NotificationCenter.default.addObserver(
            forName: .NSPersistentStoreRemoteChange, object: persistence.container.persistentStoreCoordinator, queue: nil
        ) { [weak self] _ in
            self?.queue.async { self?.processHistory() }
        }
        editObserver = NotificationCenter.default.addObserver(
            forName: .NSManagedObjectContextDidSave, object: persistence.container.viewContext, queue: nil
        ) { [weak self] save in
            guard save.userInfo?[NSUpdatedObjectsKey] != nil || save.userInfo?[NSDeletedObjectsKey] != nil else { return }
            self?.queue.async { self?.processHistory() }
        }
    }

    private static let subscriptionKey = "partner.cloudSubscription.v1"

    /// Earlier builds saved a CloudKit query subscription on the owner's phone
    /// so alerts arrived with the app force-quit. Apple sends one push per
    /// record with no batching, so a catch-up sync became a hundred alerts.
    /// This removes it once; alerts now come only through the batched local
    /// path below.
    func removeCloudSubscriptionIfPresent() async {
        await Self.removeCloudSubscription(defaults: Prefs.defaults) {
            let container = CKContainer(identifier: PersistenceController.cloudContainerIdentifier)
            _ = try await container.privateCloudDatabase.deleteSubscription(withID: "partner-entries-v1")
        }
    }

    /// Offline it stays noted, and the next launch tries again. Earlier builds
    /// noted `false` even when the removal had failed, so any note is tried once more.
    static func removeCloudSubscription(defaults: UserDefaults, delete: () async throws -> Void) async {
        guard defaults.object(forKey: subscriptionKey) != nil else { return }
        do {
            try await delete()
        } catch let error as CKError where error.code == .unknownItem {
            // Gone already.
        } catch {
            return
        }
        defaults.removeObject(forKey: subscriptionKey)
    }

    // MARK: History

    private var lastToken: NSPersistentHistoryToken? {
        get {
            guard let data = Prefs.defaults.data(forKey: Self.tokenKey) else { return nil }
            return try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSPersistentHistoryToken.self, from: data)
        }
        set {
            let data = newValue.flatMap { try? NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: true) }
            Prefs.defaults.set(data, forKey: Self.tokenKey)
        }
    }

    /// What has changed since `place`. A place the store no longer knows (history
    /// pruned, store rebuilt) would fail on every change from here on, so it starts
    /// again from now rather than with the whole log. Something did change, all the
    /// same, and it can be the feed that moves the alarm: that is `isLost`.
    static func read<Place, Change>(after place: Place?, newest: () -> Place?, place next: (Change) -> Place?, fetch: (Place?) throws -> [Change]) -> (changes: [Change], place: Place?, isLost: Bool) {
        do {
            let changes = try fetch(place)
            return (changes, changes.last.flatMap(next) ?? place, false)
        } catch {
            NSLog("partner alerts: history unreadable, restarting from now: \(error)")
            return ([], newest(), true)
        }
    }

    struct EntryHistory {
        var inserted: [NSManagedObjectID] = []
        var updated = Set<NSManagedObjectID>()
        var local = Set<NSManagedObjectID>()
        var deleted = Set<NSManagedObjectID>()

        mutating func update(_ id: NSManagedObjectID, author: String?) {
            guard author != PersistenceController.widgetAuthor else { return }
            updated.insert(id)
            if author == PersistenceController.appAuthor { local.insert(id) }
        }

        func corrections(delivered: [UNNotificationRequest], in context: NSManagedObjectContext, allowed: Bool) -> (remove: [String], replace: [UNNotificationRequest]) {
            PartnerAlerts.corrections(for: updated, local: local, deleted: deleted, delivered: delivered, in: context, allowed: allowed)
        }
    }

    private func processHistory() {
        let context = persistence.newBackgroundContext()
        context.performAndWait {
            let coordinator = persistence.container.persistentStoreCoordinator
            let read = Self.read(after: lastToken, newest: { coordinator.currentPersistentHistoryToken(fromStores: nil) }, place: { $0.token }) { token -> [NSPersistentHistoryTransaction] in
                let result = try context.execute(NSPersistentHistoryChangeRequest.fetchHistory(after: token)) as? NSPersistentHistoryResult
                return result?.result as? [NSPersistentHistoryTransaction] ?? []
            }
            guard read.isLost || !read.changes.isEmpty else { return }
            lastToken = read.place
            var history = EntryHistory()
            for transaction in read.changes {
                for change in transaction.changes ?? [] where change.changedObjectID.entity.name == "LogEntry" {
                    let id = change.changedObjectID
                    switch change.changeType {
                    case .insert: if transaction.author != PersistenceController.appAuthor { history.inserted.append(id) }
                    case .update: history.update(id, author: transaction.author)
                    case .delete: history.deleted.insert(id)
                    @unknown default: break
                    }
                }
            }
            let local = history.local
            history.inserted.removeAll { local.contains($0) }
            history.updated.subtract(history.inserted)
            history.updated.subtract(history.deleted)
            if !history.updated.isEmpty || !history.deleted.isEmpty {
                notifications.enqueue { [history] in await Self.correct(history, in: context) }
            }

            let foreign = read.changes.filter { $0.author != PersistenceController.appAuthor }
            guard read.isLost || !foreign.isEmpty else { return }
            awake.begin()

            let viewContext = persistence.container.viewContext
            viewContext.perform {
                // Which entries changed isn't known then, so all of them are read again.
                if read.isLost { viewContext.refreshAllObjects() }
                for transaction in foreign {
                    viewContext.mergeChanges(fromContextDidSave: transaction.objectIDNotification())
                }
                Task { @MainActor in CareTimerActivities.refresh() }
            }
            let incoming = Set(history.inserted).union(history.updated.subtracting(local)).subtracting(history.deleted)
            if persistence.cloud, !incoming.isEmpty {
                // A correction arriving during comparison must stop the deletion.
                context.mergePolicy = NSErrorMergePolicy
                do {
                    try Logbook.shared.reconcileRestores(incoming, in: context) {
                        persistence.container.recordID(for: $0)?.recordName
                    }
                } catch { NSLog("Couldn't reconcile restored entries: \(error)") }
            }
            // A feed from the other phone moves the alarm, even if Today isn't
            // on screen; the widgets and the digest follow the same entries.
            followUp.call { [awake] in
                awake.claim()
                viewContext.perform {
                    if let baby = Logbook.shared.currentBaby(in: viewContext) {
                        Logbook.shared.didChangeEntries(for: baby, in: viewContext)
                    } else if PersistenceController.shared.loadError == nil {
                        Self.logIsGone(in: viewContext)
                    }
                    Task { await FeedAlerts.settle(); awake.end() }
                }
            }

            guard !history.inserted.isEmpty, Prefs.partnerAlerts, !Quiet.isQuiet() else { return }
            let now = Date.now
            let recent = Self.news(in: history.inserted.compactMap { try? context.existingObject(with: $0) as? LogEntry }, shown: Logbook.shared.currentBaby(in: context), now: now)
            guard !recent.isEmpty else { return }
            // Never more than one notification per sync, and never more than a few per hour,
            // except for a dose or a fever: a sick night has many entries.
            let mustTell = recent.contains(where: Self.mustBeTold)
            let request = Self.request(for: recent, now: now)
            notifications.enqueue {
                // Only alerts that go out count: entries watched arriving on
                // screen must not use up the hour before the phone is locked.
                let background = await MainActor.run { UIApplication.shared.applicationState != .active }
                guard background, mustTell || Self.alertsPostedRecently(now: now) < Self.maxAlertsPerHour else { return }
                Self.recordAlertPosted(now: now)
                try? await UNUserNotificationCenter.current().add(request)
            }
        }
    }

    /// The partner stopped sharing the only log here. What was set from it would
    /// still come: a feed alarm at 3 AM, Sunday's numbers, checkups for years.
    private static func logIsGone(in context: NSManagedObjectContext) {
        FeedAlerts.refresh()
        WeeklyDigest.schedule(in: context)
        VisitReminders.refresh(in: context)
        Logbook.widgetsChanged()
        Task { @MainActor in WatchBridge.shared.refresh() }
    }

    /// What this phone is told of. Only entries that happened recently, not ones
    /// that just landed here: an iCloud catch-up re-inserts old entries.
    static func news(in entries: [LogEntry], shown: Baby?, now: Date) -> [LogEntry] {
        entries.filter { entry in
            // What this parent logs on the iPad needn't ping their phone by the crib.
            guard !Shifts.isMine(entry), entry.isFromPartner, isRecent(entry, now: now) else { return false }
            // Each twin has her own shifts, whoever Today is showing.
            return (entry.baby ?? shown).map { Shifts.thisPhoneIsOn(for: $0, at: now) } ?? true
        }
    }

    // MARK: Rate limiting

    /// Entries older than this never alert, however they arrived.
    static let alertWindow: TimeInterval = 90 * 60
    /// Except what must be told. A dose can be logged hours after it was given, or
    /// be slow to get here, and is still in her when the other parent looks for the
    /// bottle. A day back, as far as Ask counts doses.
    static let mustBeToldWindow: TimeInterval = 86_400
    static let maxAlertsPerHour = 6

    /// A nap typed in afterwards is news when it ended, not when it began: one
    /// from 1 to 3 PM, logged at 3:05, still alerts.
    static func isRecent(_ entry: LogEntry, now: Date) -> Bool {
        guard let at = entry.endedAt ?? entry.startedAt else { return false }
        // Ahead of now, it's from a phone whose clock is. She has had the dose all the same.
        let isDose = mustBeTold(entry), ahead = at.timeIntervalSince(now)
        return -ahead < (isDose ? mustBeToldWindow : alertWindow) && ahead <= (isDose ? mustBeToldWindow : 5 * 60)
    }

    private static let postedKey = "partnerAlerts.posted"

    static func alertsPostedRecently(now: Date) -> Int {
        let stamps = (Prefs.defaults.array(forKey: postedKey) as? [Date]) ?? []
        return stamps.filter { now.timeIntervalSince($0) < 3600 }.count
    }

    static func recordAlertPosted(now: Date) {
        var stamps = (Prefs.defaults.array(forKey: postedKey) as? [Date]) ?? []
        stamps = stamps.filter { now.timeIntervalSince($0) < 3600 } + [now]
        Prefs.defaults.set(stamps, forKey: postedKey)
    }

    /// What the other parent may act on wrongly without knowing: a medicine she has
    /// had, unless it's plainly a vitamin, and a fever.
    static func mustBeTold(_ entry: LogEntry) -> Bool {
        entry.kind == .medicine && !Medicines.isPlainlyAVitamin(entry.label ?? "") || entry.kind == .temperature && EntryInput.isFever(celsius: entry.temperatureC)
    }

    /// One line for a batch: "Kim logged 3 things for Mina: 4 oz bottle, wet diaper, sleep."
    static func summary(for entries: [LogEntry], unit: VolumeUnit, now: Date = .now) -> Message {
        let sorted = entries.sorted { ($0.startedAt ?? .distantPast) > ($1.startedAt ?? .distantPast) }
        let who = list(sorted.compactMap(\.loggedBy)) ?? unnamed(sorted.first?.baby)
        let babies = Set(entries.compactMap(\.baby))
        let baby = list(sorted.compactMap { $0.baby?.displayName }) ?? "the baby"
        // Three are named, and the Tylenol was in "and 2 more".
        let items = (sorted.filter(mustBeTold) + sorted.filter { !mustBeTold($0) }).prefix(3).map { entry in
            // No times here, for all of it is recent. But a dose is told of up to a day later, and
            // again when the log gets here anew: without its time that is a second one.
            let title = entry.surfaceTitle(unit: unit, now: now).lowercased() + (mustBeTold(entry) ? " at \(time(of: entry, now: now))" : "")
            // With twins, "bottle" alone leaves the other parent guessing whose.
            guard babies.count > 1, let name = entry.baby?.displayName else { return title }
            return "\(name) \(title)"
        }
        var body = items.joined(separator: ", ")
        if sorted.count > 3 { body += " and \(sorted.count - 3) more" }
        return Message(title: "\(who) logged \(Format.count(sorted.count, "thing")) for \(baby)", body: clip(body), relevance: 0.8)
    }

    /// "2:15 PM", or "8:00 PM yesterday". Just after midnight 11:55 PM is clear enough.
    static func time(of entry: LogEntry, now: Date) -> String {
        let at = entry.startedAt ?? now
        return Format.time(at) + (isOlder(at, now: now) && at < Calendar.current.startOfDay(for: now) ? " yesterday" : "")
    }

    private static func isOlder(_ at: Date, now: Date) -> Bool { now.timeIntervalSince(at) >= alertWindow }

    private static func unnamed(_ baby: Baby?) -> String { baby?.unnamedOtherFirst ?? "Your partner" }

    /// "Kim", "Kim and Grandma": each name once, or nil when there are none.
    private static func list(_ names: [String]) -> String? {
        var unique: [String] = []
        for name in names where !name.isEmpty && !unique.contains(name) { unique.append(name) }
        guard let last = unique.last else { return nil }
        return unique.count == 1 ? last : unique.dropLast().joined(separator: ", ") + " and \(last)"
    }

    // MARK: Notifications

    struct Message: Equatable {
        let title: String
        let body: String
        /// How high this sits in a notification summary. A feed or a sleep is
        /// what the other parent is waiting on; a note can wait.
        var relevance: Double = 0.6
    }

    /// Notification text is visible on a locked screen, so free text never goes
    /// out whole: a long note is cut to a sentence's worth, and nothing else in
    /// a message is user-typed beyond a name.
    static let bodyLimit = 120

    static func clip(_ text: String, to limit: Int = bodyLimit) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > limit else { return trimmed }
        return trimmed.prefix(limit - 1).trimmingCharacters(in: .whitespaces) + "…"
    }

    static func message(for entry: LogEntry, unit: VolumeUnit, now: Date = .now) -> Message {
        let who = entry.loggedBy.flatMap { $0.isEmpty ? nil : $0 } ?? unnamed(entry.baby)
        let baby = entry.baby?.displayName ?? "the baby"
        let at = time(of: entry, now: now)
        // The kinds below that name nobody: 38.6 °C is another matter at four days than at two years.
        let whose = entry.baby.flatMap { baby in entry.managedObjectContext.flatMap { Logbook.shared.nameToShow(for: baby, in: $0) } }.map { " for \($0)" } ?? ""
        switch entry.kind {
        case .bottle:
            return Message(title: "\(who) fed \(baby)", body: "\(unit.format(ml: entry.amountML)) bottle at \(at)", relevance: 0.9)
        case .nursing:
            if entry.isRunning(at: now) {
                let side = entry.side.map { " \($0.spoken)" } ?? ""
                return Message(title: "\(who) is feeding \(baby)", body: "Started nursing\(side) at \(at)", relevance: 0.9)
            }
            var body = "Nursed"
            if let side = entry.side { body += " \(side.spoken)" }
            if entry.endedAt != nil, let seconds = entry.duration(now: now), seconds > 0 { body += " for \(Format.duration(seconds))" }
            return Message(title: "\(who) fed \(baby)", body: body + " at \(at)", relevance: 0.9)
        case .diaper:
            return Message(title: "\(who) changed \(baby)", body: "\(entry.diaper?.title ?? "Wet") diaper at \(at)")
        case .sleep:
            if entry.endedAt == nil {
                let title = entry.isRunning(at: now) ? "\(baby) is asleep" : "\(baby)'s sleep was logged"
                return Message(title: title, body: who == NanitSync.source ? "The camera saw her fall asleep at \(at)" : "\(who) put her down at \(at)")
            }
            return Message(title: "\(baby) slept \(Format.duration(entry.duration(now: now) ?? 0))", body: "Logged by \(who == unnamed(entry.baby) || who.lowercased() == "your partner" ? who.lowercased() : who)")
        case .note:
            // The picture itself never rides a notification; the text says one is there.
            if entry.hasPhoto {
                let text = (entry.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                return Message(title: "\(who) added a photo\(whose)", body: text.isEmpty ? "Open Mina to see it" : clip(text), relevance: 0.3)
            }
            return Message(title: "\(who) added a note\(whose)", body: clip(entry.note ?? ""), relevance: 0.3)
        case .milestone:
            return Message(title: "\(baby) hit a milestone", body: clip("\(entry.label ?? "") · noted by \(who)" + (entry.hasPhoto ? ", with a photo" : "")), relevance: 0.4)
        case .pumping, .growth, .medicine, .tummyTime, .bath, .temperature, .stash, .solid, .vaccine, .checkup:
            return Message(title: "\(who) logged \(entry.kind.title.lowercased())\(whose)",
                           body: clip("\(entry.title(unit: unit, now: now)) at \(at)"), relevance: 0.5)
        }
    }

    /// One about a single entry goes by it, so that it can be taken back.
    static func name(for entries: [NSManagedObjectID]) -> String {
        entries.count == 1 ? "partner.\(entries[0].uriRepresentation().absoluteString)" : UUID().uuidString
    }

    private static let membersKey = "partner.entries"

    static func request(for entries: [LogEntry], now: Date = .now) -> UNNotificationRequest {
        let text = entries.count == 1 ? message(for: entries[0], unit: Prefs.unit, now: now) : summary(for: entries, unit: Prefs.unit, now: now)
        let ids = entries.map(\.objectID)
        return request(text, name: name(for: ids), members: ids.count > 1 ? ids.map { name(for: [$0]) } : [])
    }

    private static func correct(_ history: EntryHistory, in context: NSManagedObjectContext) async {
        let center = UNUserNotificationCenter.current()
        let delivered = await center.deliveredNotifications().map(\.request)
        guard !delivered.isEmpty else { return }
        let background = await MainActor.run { UIApplication.shared.applicationState != .active }
        let edits = await context.perform {
            history.corrections(delivered: delivered, in: context, allowed: background && Prefs.partnerAlerts && !Quiet.isQuiet())
        }
        if !edits.remove.isEmpty { center.removeDeliveredNotifications(withIdentifiers: edits.remove) }
        for request in edits.replace {
            do { try await center.add(request) }
            catch { center.removeDeliveredNotifications(withIdentifiers: [request.identifier]) }
        }
    }

    static func corrections(for updated: Set<NSManagedObjectID>, local: Set<NSManagedObjectID> = [], deleted: Set<NSManagedObjectID> = [],
                            delivered: [UNNotificationRequest], in context: NSManagedObjectContext,
                            allowed: Bool, now: Date = .now) -> (remove: [String], replace: [UNNotificationRequest]) {
        let old = Dictionary(delivered.map { ($0.identifier, $0.content) }, uniquingKeysWith: { first, _ in first })
        let gone = Set(deleted.map { name(for: [$0]) })
        let changed = gone.union(updated.map { name(for: [$0]) })
        var remove = delivered.filter { request in
            let members = request.content.userInfo[membersKey] as? [String] ?? []
            return gone.contains(request.identifier) || !changed.isDisjoint(with: members)
        }.map(\.identifier)
        var replace: [UNNotificationRequest] = []
        for id in updated {
            let key = name(for: [id])
            guard let content = old[key], let entry = try? context.existingObject(with: id) as? LogEntry else { continue }
            let message = Self.message(for: entry, unit: Prefs.unit, now: now)
            guard content.title != message.title || content.body != clip(message.body) else { continue }
            if allowed && !local.contains(id) && !news(in: [entry], shown: entry.baby ?? Logbook.shared.currentBaby(in: context), now: now).isEmpty {
                replace.append(request(message, name: key, silently: true))
            } else {
                remove.append(key)
            }
        }
        return (remove, replace)
    }

    private static func request(_ message: Message, name: String, members: [String] = [], silently: Bool = false) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        if !members.isEmpty { content.userInfo[membersKey] = members }
        content.title = message.title
        content.body = clip(message.body)
        content.sound = silently ? nil : .default
        content.threadIdentifier = "partner"
        // A partner's entry is news, not an emergency: it must never break
        // through a Focus or a silenced phone the way .timeSensitive would.
        content.interruptionLevel = silently ? .passive : .active
        content.relevanceScore = message.relevance
        return UNNotificationRequest(identifier: name, content: content, trigger: nil)
    }
}
