import CloudKit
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
    private let persistence = PersistenceController.shared

    init() {
        MinaShortcuts.updateAppShortcutParameters()
        DebugLaunch.seedIfRequested(logbook: .shared, context: persistence.container.viewContext)
        PartnerAlerts.shared.start()
        WatchBridge.shared.start()
        EntryIndex.refresh()
        Logbook.anyEntryLogged = { baby, context in
            WeeklyDigest.schedule(for: baby, in: context)
            Task { @MainActor in WatchBridge.shared.refresh(in: context) }
        }
        Logbook.feedLogged = { baby, context in
            let last = Logbook.shared.lastFeed(for: baby, in: context)?.startedAt
            let prediction = Predictor.nextFeed(feedTimes: Logbook.shared.recentFeedTimes(for: baby, in: context), stage: baby.guideStage())
            let on = Shifts.thisPhoneIsOn(for: baby)
            // Today keeps this current while it's on screen. A feed from Siri, a
            // widget or the other phone can land with no screen up, and the old
            // reminder would still ring for a feed that already happened.
            Reminders.scheduleFeed(on ? prediction : nil, babyName: baby.displayName)
            if on {
                FeedAlarm.reschedule(lastFeed: last, prediction: prediction, babyName: baby.displayName)
            } else {
                FeedAlarm.cancel()
            }
        }
        Logbook.timerChanged = { _, _ in
            Task { @MainActor in CareTimerActivities.refresh() }
        }
        CareTimerActivities.start()
        Self.startRecoveryExportIfNeeded(persistence: persistence)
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
                .environment(\.managedObjectContext, persistence.container.viewContext)
                .environmentObject(sync)
                .tint(MinaTheme.accent)
                .minaNightAppearance()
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

// MARK: Delegates

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // CloudKit pushes arrive as silent notifications; the container handles them.
        application.registerForRemoteNotifications()
        NanitSync.registerBackgroundTask()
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
    @State private var mergeOffer: MergeOffer?
    @State private var mergeResult: String?
    @State private var mergeError: String?
    /// Logs that couldn't be merged. Asked again at the next launch, not in a loop.
    @State private var unmerged: Set<NSManagedObjectID> = []

    var body: some View {
        let persistence = PersistenceController.shared
        Group {
            if let baby = persistence.preferredBaby(from: Array(babies)) {
                MainTabs(baby: baby).id(baby.objectID)
                    .task { WatchBridge.shared.refresh(for: baby, in: context) }
                    .task { WeeklyDigest.schedule(for: baby, in: context) }
                    .task { CareTimerActivities.refresh() }
                    .task { PartnerAlerts.shared.removeCloudSubscriptionIfPresent() }
            } else {
                // Settings shows sharing errors, and there is no Settings yet:
                // a failed invite must not look like an empty app.
                OnboardingView()
                    .errorAlert($sharing.error, title: "Couldn't open the shared log")
            }
        }
        .onChange(of: babies.count, initial: true) { _, _ in offerMergeIfNeeded() }
        // With twins there can be a second log to ask about once the first is settled.
        .onChange(of: mergeSettled) { _, settled in if settled { offerMergeIfNeeded() } }
        .alert("Merge your log?", isPresented: Binding(get: { mergeOffer != nil }, set: { if !$0 { mergeOffer = nil } }), presenting: mergeOffer) { offer in
            Button("Merge into the shared log") { merge(offer) }
            Button("Keep both", role: .cancel) { Prefs.defaults.set(true, forKey: Self.declinedKey(offer.local)) }
        } message: { offer in
            let count = Logbook.shared.entries(for: offer.local, from: .distantPast, in: context).count
            Text("You already had a log for \(offer.local.displayName) with \(count) \(count == 1 ? "entry" : "entries") on this phone. Move them into the log your partner shared? Your own copy is removed afterwards.")
        }
        .errorAlert($mergeResult, title: "Merged")
        .errorAlert($mergeError, title: "Couldn't merge")
    }

    private var mergeSettled: Bool { mergeOffer == nil && mergeResult == nil && mergeError == nil }

    private static func declinedKey(_ local: Baby) -> String { "merge.declined.\(local.id?.uuidString ?? "")" }

    private func offerMergeIfNeeded() {
        guard mergeSettled else { return }
        mergeOffer = MergeOffer.find(in: Array(babies), isShared: PersistenceController.shared.isShared) {
            unmerged.contains($0.objectID) || Prefs.defaults.bool(forKey: Self.declinedKey($0))
        }
    }

    private func merge(_ offer: MergeOffer) {
        do {
            let moved = try Logbook.shared.merge(offer.local, into: offer.shared, in: context)
            mergeResult = "\(moved) \(moved == 1 ? "entry" : "entries") moved into the shared log."
        } catch {
            unmerged.insert(offer.local.objectID)
            mergeError = error.localizedDescription
        }
    }
}

/// After accepting a share: a log started on this phone for a baby with the
/// same name as a shared one is almost certainly about the same child.
struct MergeOffer {
    let local: Baby
    let shared: Baby

    /// The first pair not to be skipped. Every shared baby is looked at: twins come as two.
    static func find(in babies: [Baby], isShared: (Baby) -> Bool, skipping: (Baby) -> Bool) -> MergeOffer? {
        for shared in babies where isShared(shared) {
            let name = shared.displayName.lowercased()
            if let local = babies.first(where: { !isShared($0) && !skipping($0) && $0.displayName.lowercased() == name }) {
                return MergeOffer(local: local, shared: shared)
            }
        }
        return nil
    }
}

struct MainTabs: View {
    @Environment(\.managedObjectContext) private var context
    @ObservedObject var baby: Baby
    @State private var tab = DebugLaunch.initialTab ?? "today"
    @State private var showingWhatsNew = Changelog.shouldShow && !DebugLaunch.isDemo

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
        .task(id: baby.birthDate) { CareSchedule.scheduleReminders(for: baby, in: context) }
        .onAppear { if !DebugLaunch.isDemo { PartnerAlerts.shared.requestPermission() } }
        .sheet(isPresented: $showingWhatsNew, onDismiss: { Changelog.markSeen() }) { WhatsNewView(onlyNewest: true).minaSheet() }
    }
}
