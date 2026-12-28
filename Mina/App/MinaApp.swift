import CloudKit
import Combine
import CoreData
import SwiftUI
import UIKit

/// The app's entry point and its scaffolding: the one-time setup that runs
/// before the first screen, the delegates that catch CloudKit share links and
/// remote pushes, and the tab bar that picks between the baby's log and
/// onboarding.

// MARK: App

@main
struct MinaApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var sync = SyncMonitor()
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var persistence: PersistenceController

    init() {
        DebugLaunch.putPhoneInPlace()
        let persistence = PersistenceController.shared
        _persistence = ObservedObject(wrappedValue: persistence)
        DebugLaunch.seedIfRequested(logbook: .shared, context: persistence.container.viewContext)
        let isLocked = persistence.loadError != nil
        Self.opening = persistence.whenOpen { Self.startServices(waited: isLocked) }
        Self.startRecoveryExportIfNeeded(persistence: persistence)
    }

    private static var opening: AnyCancellable?

    /// What keeps the alarm, the widgets, the watch and Siri in step with the
    /// log, on screen or not.
    @MainActor private static func startServices(waited: Bool) {
        // Before anything that can log: a tap from the watch may be waiting.
        Logbook.anyEntryLogged = { baby, context in
            LogUnits.match(baby, in: context)   // also runs as iCloud delivers a log
            FirstBottle.match(baby, in: context)
            WeeklyDigest.schedule(in: context)
            VisitReminders.entryLogged()
            Task { @MainActor in WatchBridge.shared.refresh() }
        }
        Logbook.loggedHere = { entry, context in Shifts.follow(entry, in: context) }
        Logbook.feedLogged = { _, _ in FeedAlerts.refresh() }
        Logbook.timerChanged = { _, _ in
            Task { @MainActor in CareTimerActivities.refresh() }
        }
        Prefs.keepDeviceID(waited: waited)
        PartnerAlerts.shared.start()
        WatchBridge.shared.start()
        EntryIndex.refresh()
        // These two run again as Mina becomes active, as Today appears and after a save, so
        // three or four times in a launch. Nobody waits for them: away from the screen's
        // thread, one run for the alarm asks her log five questions, about 10 ms in SQLite
        // with 5,000 entries, and one for the timers none unless a timer is running. One
        // run too many is better than an alarm that isn't set.
        CareTimerActivities.start()
        FeedAlerts.start()
        WidgetSettings.start()
        AutoBackup.start()
    }

    /// A build installed as com.alaarab.mina.recovery exists only to pull the
    /// development-environment log down and write it where it can be copied off.
    private static func startRecoveryExportIfNeeded(persistence: PersistenceController) {
        guard Bundle.main.bundleIdentifier?.hasSuffix(".recovery") == true else { return }
        // Write the complete record schema (every entity and field) into the
        // Development environment, so it can be deployed to Production whole.
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) {
            let report: String
            do {
                try persistence.container.initializeCloudKitSchema(options: [])
                report = "schema initialized \(Date.now)"
            } catch {
                report = "schema failed: \(error)"
            }
            try? report.write(to: Backup.autoExportURL.deletingLastPathComponent().appendingPathComponent("schema.txt"), atomically: true, encoding: .utf8)
        }
        Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { _ in
            let context = persistence.container.viewContext
            context.perform {
                guard let baby = Logbook.shared.currentBaby(in: context), let data = try? Backup.exportData(baby: baby, in: context) else { return }
                try? data.write(to: Backup.autoExportURL, options: .atomic)
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                // A fetch made before the log could be opened stays empty, so start over once it is.
                .id([persistence.privateStore != nil, persistence.sharedStore != nil])
                .environment(\.managedObjectContext, persistence.container.viewContext)
                .environmentObject(sync)
                // Links and plain buttons are words. Switches are fills, and keep the brighter coral.
                .tint(MinaTheme.accentText)
                .toggleStyle(SwitchToggleStyle(tint: MinaTheme.accent))
                .minaNightAppearance()
                .orTheWidgets()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                CareTimerActivities.refresh()
                if FeatureFlags.nanit { Task { await NanitSync.shared.sync() } }
            case .background: if FeatureFlags.nanit { NanitSync.scheduleBackgroundRefresh() }
            default: break
            }
        }
    }
}

extension PersistenceController {
    /// Runs `work` as soon as the log can be read, and only once.
    ///
    /// That is right away, except when something starts Mina after a restart
    /// before the first unlock, as iOS does by itself while a nap or feed is
    /// timed on the Lock Screen. Then neither the log nor any setting can be
    /// read. A setting looked up anyway reads as missing, and can go on doing so
    /// in this process once the phone is unlocked: with the alarm "off", ounces,
    /// and a new device id that made this parent's own entries the partner's.
    func whenOpen(_ work: @escaping () -> Void) -> AnyCancellable? {
        // One log that is damaged doesn't stop the alarm for the other.
        func canRead(_ error: Error?) -> Bool { error == nil || privateStore != nil || sharedStore != nil }
        if canRead(loadError) {
            work()
            return nil
        }
        return $loadError.first(where: canRead).receive(on: DispatchQueue.main).sink { _ in work() }
    }
}

// MARK: Delegates

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // CloudKit pushes arrive as silent notifications; the container handles them.
        application.registerForRemoteNotifications()
        NanitSync.registerBackgroundTask()
        NanitSync.shared.forgetWhereOff()
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }

    func application(_ application: UIApplication, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        ShareManager.shared.accept(metadata)
    }
}

/// Receives the partner's tap on the share link.
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    /// The link launched the app. This is the usual first run on the second
    /// phone, and iOS puts the invite here instead of calling the method below,
    /// which only fires when a scene already exists.
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let metadata = connectionOptions.cloudKitShareMetadata { ShareManager.shared.accept(metadata) }
    }

    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        ShareManager.shared.accept(metadata)
    }
}

// MARK: Screens

struct RootView: View {
    @Environment(\.managedObjectContext) private var context
    @FetchRequest(fetchRequest: Baby.request(), animation: .default) private var babies: FetchedResults<Baby>
    @AppStorage(Prefs.selectedBabyKey, store: Prefs.defaults) private var selectedBabyID = ""
    @ObservedObject private var sharing = ShareManager.shared
    @ObservedObject private var putBack = PutBackNotice.shared
    @ObservedObject private var mergeAnswer = MergeAnswer.shared
    @ObservedObject private var entryToOpen = EntryToOpen.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var opened: LogEntry?
    /// The idea widget was tapped, and Learning & play waits for its turn.
    @State private var wantsIdeas = DebugLaunch.argument("-open") == "ideas"
    @State private var showsIdeas = false
    @State private var mergeOffer: MergeOffer?
    @State private var logGone: String?
    /// The alert on screen, or the last one. Kept while it closes, or its words would go first.
    @State private var shown = RootAlert.merged("")
    @State private var shownText = ""
    @State private var isAlerting = false

    var body: some View {
        let persistence = PersistenceController.shared
        Group {
            if let baby = persistence.preferredBaby(from: Array(babies)) {
                MainTabs(baby: baby).id(baby.objectID).onAppear { DebugLaunch.todayIsThere() }
                    .onChange(of: baby.id, initial: true) { _, _ in Logbook.shared.rememberShown(baby, logOpened: persistence.loadError == nil) }
                    .task { LogUnits.match(baby, in: context); FirstBottle.match(baby, in: context) }
                    .task { WatchBridge.shared.refresh(for: baby) }
                    .task { WeeklyDigest.schedule(in: context) }
                    .task { CareTimerActivities.refresh() }
                    .task { await PartnerAlerts.shared.removeCloudSubscriptionIfPresent() }
            } else if let error = persistence.loadError {
                LogUnavailable(error: error)
            } else {
                OnboardingView().onAppear { DebugLaunch.setupIsThere() }
            }
        }
        .onChange(of: babies.count, initial: true) { before, count in
            Invite.arrived(Array(babies), isShared: persistence.isShared)
            // A log that can't be opened yet isn't gone.
            if persistence.loadError == nil, let gone = SharedLogs.look(Array(babies), isShared: persistence.isShared) {
                logGone = gone
            } else if count > before {
                logGone = nil
            }
            offerMergeIfNeeded()
        }
        // Siri knows the names it was last told, which can be from before she was added or renamed.
        .onChange(of: babies.map { SiriNames.Child(id: $0.id, name: $0.displayName) }, initial: true) { _, children in
            SiriNames().tell(children) { MinaShortcuts.updateAppShortcutParameters() }
        }
        // With twins there can be a second log to ask about once the first is settled.
        .onChange(of: mergeSettled) { _, settled in if settled { offerMergeIfNeeded() } }
        .onChange(of: mergeOffer, initial: true) { _, offer in TodayVisit.shared.hasLogsToMerge = offer != nil && OwnLog.isHere() }
        // Here, not in Settings: an invite can fail on any screen, and a tab
        // that isn't showing presents nothing.
        .task(id: waiting) { await showWaiting() }
        .alert(shown.title(hasLog: !babies.isEmpty), isPresented: $isAlerting) {
            if case .offer(let offer) = shown {
                Button("Merge into the shared log") { mergeAnswer.merge(offer, in: context) }
                Button("Keep both", role: .cancel) { Prefs.defaults.set(true, forKey: MergeOffer.declinedKey(offer.local)) }
            } else {
                Button("OK") {}
            }
        } message: {
            Text(shownText)
        }
        .onChange(of: isAlerting) { _, isOpen in if !isOpen { settle(shown) } }
        .entryEditor($opened)
        .onChange(of: opened) { _, entry in if entry == nil { settle(shown) } }
        // Left open the last time, it is what the tap asks for.
        .onOpenURL { url in if url == IdeaCard.url, !babies.isEmpty, !showsIdeas { wantsIdeas = true } }
        .sheet(isPresented: $showsIdeas, onDismiss: { wantsIdeas = false }) {
            if let baby = persistence.preferredBaby(from: Array(babies)) { IdeasSheet(baby: baby).minaSheet() }
        }
        .onChange(of: scenePhase) { _, phase in if phase == .background { entryToOpen.forget(); wantsIdeas = false } }
    }

    // MARK: One alert at a time

    private var waiting: RootAlert? {
        // While no log can be opened the screen says so, and the entry waits for it.
        let canLook = !babies.isEmpty || PersistenceController.shared.loadError == nil
        return RootAlert.next(sharingError: sharing.error, mergeError: mergeAnswer.error, mergeResult: mergeAnswer.result, offer: mergeOffer, backup: putBack.text, gone: logGone, entry: canLook ? entryToOpen.id : nil, ideas: wantsIdeas)
    }

    private func showWaiting() async {
        guard let next = waiting else { return }
        do {
            // iCloud can take a log away and bring it right back.
            if case .gone = next { try await Task.sleep(for: .seconds(5)) }
            // Said with how many entries there are, and all of them have to move.
            if case .offer = next {
                while !OwnLog.isHere() { try await Task.sleep(for: .seconds(1)) }
                // Not at night, and not on top of what Today asked in this visit.
                TodayVisit.shared.hasLogsToMerge = true
                while !TodayVisit.shared.asksToMerge() { try await Task.sleep(for: .seconds(1)) }
            }
            try await Screen.uncovered()
        } catch { return }
        switch next {
        case .entry(let id):
            switch EntryToOpen.find(id, in: context, logOpened: PersistenceController.shared.loadError == nil) {
            case .entry(let entry): (shown, opened) = (next, entry); return
            case .nothing(let why): shownText = why
            }
        case .ideas: (shown, showsIdeas) = (next, true); return
        case .sharing(let text), .gone(let text), .backup(let text), .notMerged(let text), .merged(let text): shownText = text
        case .offer(let offer):
            // By now it may be merged or declined in Settings, no longer shared,
            // or for the partner to merge. Then see what else there is to ask.
            let partnerIsOn = offer.stands && sharing.partnerIsOn(offer.local)
            guard offer.stands, !offer.isPartnersToMerge(partnerIsOnMine: partnerIsOn) else { mergeOffer = nil; return }
            let count = (try? context.count(for: LogEntry.request(for: offer.local, from: .distantPast))) ?? 0
            shownText = offer.question(entries: count, partnerIsOnMine: partnerIsOn)
        }
        shown = next
        isAlerting = true
    }

    /// Read, so the next in line can come. Something newer of the same kind stays.
    private func settle(_ alert: RootAlert) {
        switch alert {
        case .sharing(let text): if sharing.error == text { sharing.error = nil }
        case .entry(let id): entryToOpen.done(id)
        case .ideas: wantsIdeas = false
        case .gone(let text): if logGone == text { logGone = nil }
        case .backup(let text): if putBack.text == text { putBack.text = nil }
        case .notMerged(let text): if mergeAnswer.error == text { mergeAnswer.error = nil }
        case .merged(let text): if mergeAnswer.result == text { mergeAnswer.result = nil }
        case .offer(let offer): if mergeOffer == offer { mergeOffer = nil }
        }
    }

    // MARK: Two logs for one baby

    private var mergeSettled: Bool { mergeOffer == nil && mergeAnswer.result == nil && mergeAnswer.error == nil }

    private func offerMergeIfNeeded() {
        guard mergeSettled else { return }
        var skipped = mergeAnswer.unmerged
        while let offer = MergeOffer.find(in: Array(babies), isShared: PersistenceController.shared.isShared, isViewOnly: PersistenceController.shared.isViewOnly, skipping: {
            skipped.contains($0.objectID) || Prefs.defaults.bool(forKey: MergeOffer.declinedKey($0))
        }) {
            // Each shared a log with the other: if both merged, both logs would be gone.
            guard offer.isPartnersToMerge(partnerIsOnMine: sharing.partnerIsOn(offer.local)) else {
                mergeOffer = offer
                return
            }
            skipped.insert(offer.local.objectID)
        }
    }
}

/// Learning & play over whatever tab is open, which is there again after it.
private struct IdeasSheet: View {
    let baby: Baby
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            DevelopmentView(baby: baby)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

struct LogRecovery: View {
    @ObservedObject var persistence: PersistenceController

    var body: some View {
        let old = persistence.recoveryFiles(old: true)
        let current = persistence.recoveryFiles(old: false)
        if persistence.loadError != nil {
            Button("Try opening the log again") { persistence.openMissingStores() }
        }
        if !old.isEmpty || !current.isEmpty {
            Text("Keep these private files together for recovery. They can contain the full log.")
            if !old.isEmpty {
                ShareLink(items: old) { Label("Export old log files", systemImage: "square.and.arrow.up") }
            }
            if !current.isEmpty {
                ShareLink(items: current) { Label("Export unopened log files", systemImage: "square.and.arrow.up") }
            }
        }
    }
}

/// The log's files wouldn't open: the phone is out of storage, or something
/// launched Mina after a restart before the first unlock. They read as empty
/// then, and onboarding would tell a parent of three weeks that the log is gone.
private struct LogUnavailable: View {
    let error: Error

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.largeTitle)
                    .foregroundStyle(MinaTheme.dangerText)
                    .accessibilityHidden(true)
                Text("Mina couldn't open the log")
                    .font(.mina(.title3, weight: .bold))
                    .foregroundStyle(MinaTheme.text)
                Text("Unlock your phone and check that it has free storage, then try again. Keep Mina installed. Entries that haven’t reached iCloud may be only on this phone.")
                    .font(.mina(.body))
                    .foregroundStyle(MinaTheme.textSecondary)
                LogRecovery(persistence: .shared)
                Text(error.localizedDescription)
                    .font(.mina(.footnote))
                    .foregroundStyle(MinaTheme.textMuted)
                    .textSelection(.enabled)
            }
            .multilineTextAlignment(.center)
            .padding(24)
            .padding(.top, 80)
            .frame(maxWidth: .infinity)
            .readableWidth()
        }
        .background(MinaTheme.canvas.ignoresSafeArea())
    }
}

/// After accepting a share: a log started on this phone for a baby with the
/// same name as a shared one is almost certainly about the same child. So is
/// one started without a name, which is called "Baby", when the birthdays match.
struct MergeOffer: Equatable {
    let local: Baby
    let shared: Baby

    /// Both logs are still here, and nobody has answered since.
    var stands: Bool {
        [local, shared].allSatisfy { !$0.isDeleted && $0.managedObjectContext != nil } && !Prefs.defaults.bool(forKey: Self.declinedKey(local))
    }

    /// The first pair not to be skipped. Every shared baby is looked at: twins come as two.
    /// Never into one this phone can only view: nothing could be moved there.
    static func find(in babies: [Baby], isShared: (Baby) -> Bool, isViewOnly: (Baby) -> Bool = { _ in false }, skipping: (Baby) -> Bool) -> MergeOffer? {
        for shared in babies where isShared(shared) && !isViewOnly(shared) {
            let name = shared.displayName.lowercased()
            // Left out on both phones, it isn't a name they have in common.
            if name != unnamed, let local = babies.first(where: { !isShared($0) && !skipping($0) && $0.displayName.lowercased() == name }) {
                return MergeOffer(local: local, shared: shared)
            }
        }
        for local in babies where !isShared(local) && !skipping(local) {
            // With twins it could be either, whichever phone has them. The ones
            // to skip count too: "Keep both" doesn't make one twin the other.
            let sameAge = babies.filter { $0 != local && isSameAge($0, local) }
            if sameAge.count == 1, let shared = sameAge.first, isShared(shared), !isViewOnly(shared), [local, shared].contains(where: { $0.displayName.lowercased() == unnamed }) {
                return MergeOffer(local: local, shared: shared)
            }
        }
        return nil
    }

    /// What a log started without a name is called.
    private static let unnamed = "baby"

    private static func isSameAge(_ one: Baby, _ other: Baby) -> Bool {
        guard let birthday = one.birthDate, let otherBirthday = other.birthDate else { return false }
        return abs(birthday.timeIntervalSince(otherBirthday)) < 7 * 86_400
    }
}

struct MainTabs: View {
    @Environment(\.managedObjectContext) private var context
    @ObservedObject var baby: Baby
    @State private var tab = DebugLaunch.initialTab ?? "today"
    @State private var showingWhatsNew = DebugLaunch.isDemo && DebugLaunch.argument("-open") == "whats-new"

    var body: some View {
        TabView(selection: $tab) {
            TodayView(baby: baby)
                .tabItem { Label("Today", systemImage: "sun.horizon.fill") }
                .tag("today")
            CalendarView(baby: baby)
                .tabItem { Label("Calendar", systemImage: "calendar") }
                .tag("calendar")
            TrendsView(baby: baby)
                .tabItem { Label("Trends", systemImage: "chart.bar.fill") }
                .tag("trends")
            GuideView(baby: baby)
                .tabItem { Label("Guide", systemImage: "book.fill") }
                .tag("guide")
            SettingsView(baby: baby)
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                .tag("settings")
        }
        .environment(\.showWhatsNew, { showingWhatsNew = true })
        .task(id: baby.birthDate) { VisitReminders.refresh(in: context) }
        .modifier(NotificationAsking())
        .sheet(isPresented: $showingWhatsNew, onDismiss: { Changelog.markSeen() }) { WhatsNewView(onlyNewest: true).minaSheet() }
    }
}
