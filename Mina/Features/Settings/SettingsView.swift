import AppIntents
import CloudKit
import CoreData
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

/// Everything with a switch on it. Whatever a parent turns off elsewhere, like
/// the idea of the day on Today, can be turned on again here. Each section
/// writes straight through to the store or to `Prefs`, so there is no Save
/// button anywhere on this screen.

// MARK: Screen

struct SettingsView: View {
    @ObservedObject var baby: Baby

    @Environment(\.managedObjectContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var sync: SyncMonitor
    @ObservedObject private var sharing = ShareManager.shared
    @AppStorage(Prefs.nameKey, store: Prefs.defaults) private var yourName = ""
    @AppStorage(Prefs.unitKey, store: Prefs.defaults) private var unitRaw = VolumeUnit.ounces.rawValue
    @AppStorage(Prefs.bodyUnitKey, store: Prefs.defaults) private var bodyUnitRaw = BodyUnit.imperial.rawValue
    @AppStorage(CareTimerPolicy.sleepKey, store: Prefs.defaults) private var sleepActivity = false
    @AppStorage(CareTimerPolicy.nursingKey, store: Prefs.defaults) private var nursingActivity = false
    @State private var name: String
    @FocusState private var isNaming: Bool
    @State private var birthDate: Date
    @State private var preparingShare = false
    @State private var askingName = false
    @AppStorage(Prefs.partnerAlertsKey, store: Prefs.defaults) private var partnerAlerts = true
    @AppStorage(Reminders.feedKey, store: Prefs.defaults) private var feedReminders = false
    @AppStorage(FeedAlarm.onKey, store: Prefs.defaults) private var feedAlarm = false
    @AppStorage(WeeklyDigest.onKey, store: Prefs.defaults) private var weeklyDigest = true
    @AppStorage(CareSchedule.remindersKey, store: Prefs.defaults) private var careReminders = false
    @AppStorage(NightMode.key, store: Prefs.defaults) private var threeAMDimMode = true
    @AppStorage(DailyIdea.onKey, store: Prefs.defaults) private var dailyIdea = true
    @AppStorage(Quiet.hoursOnKey, store: Prefs.defaults) private var quietHours = false
    @AppStorage(Quiet.hoursStartKey, store: Prefs.defaults) private var quietStart = 22 * 60
    @AppStorage(Quiet.hoursEndKey, store: Prefs.defaults) private var quietEnd = Quiet.morningHour * 60
    @AppStorage(FeedAlarm.gapKey, store: Prefs.defaults) private var feedAlarmGap = 180
    @State private var notificationStatus: UNAuthorizationStatus = .notDetermined
    @ObservedObject private var nanit = NanitSync.shared
    @State private var linkingNanit = false
    @State private var exportURL: URL?
    @State private var csvURL: URL?
    @State private var exportedAt: Date?
    @State private var importing = false
    @State private var backupMessage: String?
    /// What the file buttons are busy with.
    @State private var working: String?
    @FetchRequest(fetchRequest: Baby.request(), animation: .default) private var babies: FetchedResults<Baby>
    @AppStorage(Prefs.selectedBabyKey, store: Prefs.defaults) private var selectedBabyID = ""
    @State private var addingBaby = false
    @State private var importQuestion: ImportQuestion?
    @State private var saveError: String?
    @State private var mergeOffer: MergeOffer?
    @State private var partnersTurn: String?
    @State private var removal = BabyRemoval()

    private let persistence = PersistenceController.shared

    init(baby: Baby) {
        _baby = ObservedObject(wrappedValue: baby)
        _name = State(initialValue: baby.name ?? "")
        _birthDate = State(initialValue: baby.birthDate ?? .now)
    }

    var body: some View {
        NavigationStack {
            Form {
                // What a parent needs in the first week comes first, what is set once or looked up last.
                babySection
                sharingSection
                notificationsSection
                shiftsSection
                quietSection
                todaySection
                displaySection
                unitsSection
                siriSection
                if FeatureFlags.nanit { nanitSection }
                backupSection
                aboutSection
            }
            .navigationTitle("Settings")
            .scrollContentBackground(.hidden)
            .readableWidth()
            .minaCanvas()
            .sheet(isPresented: $linkingNanit) { NanitLinkSheet().minaSheet() }
            .sheet(isPresented: $addingBaby) { AddBabySheet().minaSheet() }
            .sheet(isPresented: $askingName, onDismiss: presentShare) { YourNameSheet(baby: baby).minaSheet() }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json], allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls): if let url = urls.first { importFile(url) }
                case .failure(let error): backupMessage = "Import failed: \(error.localizedDescription)"
                }
            }
            .alert(importQuestion?.title ?? "", isPresented: Binding(get: { importQuestion != nil }, set: { if !$0 { importQuestion = nil } }), presenting: importQuestion) { question in
                Button("Import") { add(question.file) }
                Button("Cancel", role: .cancel) {}
            } message: { question in
                Text(question.text)
            }
            .sheet(item: $sharing.item) { item in
                CloudSharingView(share: item.share, container: sharing.cloudContainer, title: "\(baby.displayName)'s log", log: baby.objectID)
                    .ignoresSafeArea()
            }
            .errorAlert($saveError)
            .alert("Merge your log?", isPresented: Binding(get: { mergeOffer != nil }, set: { if !$0 { mergeOffer = nil } }), presenting: mergeOffer) { offer in
                Button("Merge into the shared log") { MergeAnswer.shared.merge(offer, in: context) }
                Button("Keep both", role: .cancel) { Prefs.defaults.set(true, forKey: MergeOffer.declinedKey(offer.local)) }
            } message: { offer in
                let count = (try? context.count(for: LogEntry.request(for: offer.local, from: .distantPast))) ?? 0
                Text(offer.question(entries: count, partnerIsOnMine: sharing.partnerIsOn(offer.local)))
            }
            .errorAlert($partnersTurn, title: "Merge on the other parent's phone")
            .modifier(RemovingBaby(baby: baby, removal: $removal))
            // Off to another tab, or another baby, in the middle of a name.
            .onDisappear { saveName() }
            // Again on the way back from iOS Settings, where both of these get fixed.
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                // "Share the file" days later would be a backup without the days since.
                if let made = exportedAt, Date.now.timeIntervalSince(made) > 3600 { (exportURL, csvURL, backupMessage, exportedAt) = (nil, nil, nil, nil) }
                await sync.refreshAccount()
                notificationStatus = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            }
        }
    }

    // MARK: Sections, in order

    @ViewBuilder
    private var babySection: some View {
        // Taken here, iCloud would turn it down later: her age right on this phone only.
        let isViewOnly = persistence.isViewOnly(baby)
        Section("Baby") {
            if babies.count > 1 {
                Picker("Showing", selection: showing) {
                    ForEach(babies) { candidate in
                        Text(candidate.displayName + (persistence.isShared(candidate) ? " · shared" : "")).tag(candidate.id?.uuidString ?? "")
                    }
                }
            }
            TextField("Name", text: $name)
                .disabled(isViewOnly)
                .submitLabel(.done)
                .focused($isNaming)
                .onChange(of: isNaming) { _, typing in if !typing { saveName() } }
                .onChange(of: baby.name) { before, value in
                    if let value, BabyName.follows(name, before: before, isTyping: isNaming) { name = value }
                }
            DatePicker("Birthday", selection: $birthDate, in: ...Date.now, displayedComponents: .date)
                .disabled(isViewOnly)
                .onChange(of: birthDate) { _, value in
                    // Only another day is a correction, whatever time of day the picker gives it.
                    if let saved = baby.birthDate, Calendar.current.isDate(value, inSameDayAs: saved) { return }
                    baby.birthDate = ChildAge.birthday(picked: value)
                    // A date that didn't save goes back, or picking it again would do nothing.
                    if !saveBaby() { birthDate = baby.birthDate ?? value }
                }
                .onChange(of: baby.birthDate) { _, value in
                    if let value, value != birthDate { birthDate = value }
                }
            if isViewOnly {
                Text("You can only view this log. To add to it, ask \(baby.hasManyPhones ? "the parent who shared it" : "your partner") to open Settings in Mina on their phone and, under Sharing, tap “Let everyone make changes”.")
                    .font(.mina(.footnote)).foregroundStyle(MinaTheme.textSecondary)
            }
            if let offer = MergeOffer.again(in: Array(babies), shown: baby, isShared: persistence.isShared) {
                Button { askToMerge(offer) } label: { Label("Merge the two logs for \(offer.shared.displayName)", systemImage: "arrow.triangle.merge") }
            }
            Button { addingBaby = true } label: { Label("Add another baby", systemImage: "plus") }
            RemoveBabyRow(baby: baby, removal: $removal)
        }
    }

    @ViewBuilder
    private var sharingSection: some View {
        let share = sharing.existingShare(for: baby)
        let people = sharing.participants(of: share)
        Section {
            Label(sharing.describe(share, baby: baby), systemImage: "person.2.fill")
            if persistence.isShared(baby), share != nil {
                Text("To leave this log, tap “Manage sharing” and then “Remove Me”. The log and all you logged stay with the parent who shared it.")
                    .font(.mina(.footnote)).foregroundStyle(MinaTheme.textSecondary)
            }
            Button {
                if share == nil, YourName.shouldAsk() { askingName = true } else { presentShare() }
            } label: {
                HStack {
                    Text(share == nil ? "Share with your partner" : "Manage sharing")
                    if preparingShare { Spacer(); ProgressView() }
                }
            }
            .disabled(preparingShare || persistence.isShared(baby) && share == nil)
            ForEach(people) { person in
                LabeledContent {
                    Text(person.isOwner ? "owner" : person.canWrite ? (person.accepted ? "can make changes" : "invited") : "view only")
                        .foregroundStyle(person.canWrite || person.isOwner ? MinaTheme.textMuted : MinaTheme.dangerText)
                } label: {
                    Text(person.name)
                }
                .font(.mina(.subheadline))
            }
            if people.contains(where: { !$0.isOwner && !$0.canWrite }) {
                Button {
                    Task { await sharing.grantWriteToEveryone(for: baby) }
                } label: {
                    Label("Let everyone make changes", systemImage: "pencil")
                }
            }
            YourNameField(baby: baby, name: $yourName, onChanged: { YourName.changed(from: $0, in: context) })
            LabeledContent("iCloud", value: sync.statusText)
                .font(.mina(.subheadline))
            if !sync.stepsText.isEmpty {
                DisclosureGroup("Sync details") {
                    Text(sync.stepsText).font(.mina(.caption2)).foregroundStyle(MinaTheme.textMuted)
                }
                .font(.mina(.caption))
            }
            ForEach(sync.details.keys.sorted(), id: \.self) { key in
                if let detail = sync.details[key] {
                    DisclosureGroup("\(key) error") {
                        Text(detail).font(.system(.caption2, design: .monospaced)).textSelection(.enabled)
                    }
                    .font(.mina(.caption)).foregroundStyle(MinaTheme.dangerText)
                }
            }
        } header: {
            Text("Sharing")
        } footer: {
            if persistence.isShared(baby) || people.contains(where: { !$0.isOwner && $0.accepted }) {
                Text("Your name goes on what you log, in \(baby.hasManyPhones ? "the others'" : "your partner's") alerts and in shifts.")
            } else {
                Text("Your partner installs Mina first, and both phones need to be signed in to iCloud. Then send the invite by Messages. When your partner opens it, this log appears on their phone, and what either of you logs shows up on both.")
            }
        }
    }

    /// Somebody else has this log as well.
    private var isOnOtherPhones: Bool {
        persistence.isShared(baby) || sharing.participants(of: sharing.existingShare(for: baby)).contains { !$0.isOwner && $0.accepted }
    }

    private var notificationsSection: some View {
        Section {
            if notificationStatus == .denied {
                Button("Notifications are off for Mina. Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .font(.mina(.subheadline))
            }
            if FeedAlarm.isSupported {
                Toggle("Feed alarm (rings through silent)", isOn: $feedAlarm)
                    .onChange(of: feedAlarm) { _, _ in FeedAlerts.refresh(settingsChanged: true) }
                if feedAlarm {
                    Picker("Ring after", selection: $feedAlarmGap) {
                        ForEach(FeedAlarm.gaps, id: \.minutes) { Text($0.title).tag($0.minutes) }
                    }
                    .onChange(of: feedAlarmGap) { _, _ in FeedAlerts.refresh(settingsChanged: true) }
                    if isOnOtherPhones {
                        Text("If \(baby.hasManyPhones ? "every phone rings" : "both phones ring") after the same time, no feed falls between the shifts.")
                            .font(.mina(.footnote)).foregroundStyle(MinaTheme.textSecondary)
                    }
                    FeedAlarmBlockedNotice()
                }
            }
            Toggle("Remind me when a feed is due", isOn: $feedReminders)
                .onChange(of: feedReminders) { _, _ in FeedAlerts.refresh() }
            FeedAlertChildren(babies: FeedAlerts.oneLogEach(Array(babies), shown: baby, isShared: persistence.isShared))
            Toggle(baby.hasManyPhones ? "Alert me when others log" : "Alert me when my partner logs", isOn: $partnerAlerts)
            Toggle("Visit & vaccine reminders", isOn: $careReminders)
                .onChange(of: careReminders) { _, _ in VisitReminders.refresh(in: context) }
            Toggle("Sunday evening digest", isOn: $weeklyDigest)
                .onChange(of: weeklyDigest) { _, _ in WeeklyDigest.schedule(in: context) }
        } header: {
            Text("Notifications")
        } footer: {
            Text((FeedAlarm.isSupported ? "The feed alarm rings through silent mode and Focus, and moves each time a feed is logged. Stopping it logs nothing; Today asks whether she ate. " : "The feed alarm, which rings through silent mode, needs iOS 26. ")
                 + "The reminder is a normal notification at her predicted next feed, so silent mode or a Focus keeps it quiet. Partner alerts come while Mina is in the background: “Mom fed Mina: \(Prefs.unit == .ounces ? "4 oz" : "120 ml") bottle at \(Format.time(hour: 14, minute: 15))”. The digest sums up the week next to the one before.")
        }
    }

    private var shiftsSection: some View {
        Section {
            NavigationLink { ShiftsView(baby: baby, hasOthers: babies.count > 1) } label: {
                LabeledContent("Shifts", value: Shifts.blocks(for: baby).isEmpty ? "Off" : "\(Shifts.blocks(for: baby).count)")
            }
        } header: {
            Text("Who's on")
        } footer: {
            Text(baby.hasManyPhones ? Self.whoIsOnOfMany : "For two phones with the same log. The one that's on rings the feed alarm and gets partner alerts; with nobody on, both do. Take over with “I'm on”, which Today shows once there is a second phone, or set a nightly schedule here.\n\nIf a feed is 30 minutes overdue and nothing is logged, the other phone may ring too: a backup alarm, in case the first one wasn't heard. If it shouldn't, turn its feed alarm and reminder off. It backs up only feeds it logged or that were during its own shift, and can't tell when your phone is off or its battery is empty. Charge the one that's on.")
        }
    }

    private static let whoIsOnOfMany = "One person is on at a time. Their phone rings the feed alarm and is told what the others log; with nobody on, every phone is. Take over with “I'm on” on Today, or set a schedule here. It is the same every day: a sitter who comes on some evenings taps “I'm on” then, and “Hand off” on leaving.\n\nIf a feed is 30 minutes overdue and nothing is logged, other phones may ring too: a backup alarm, in case the first one wasn't heard. If one shouldn't, turn its feed alarm and reminder off. A phone backs up only feeds it logged or that were during its own shift, or while nobody was on, and can't tell when another is off or its battery is empty. Charge the one that's on."

    private var quietSection: some View {
        Section {
            Toggle("Quiet hours", isOn: $quietHours)
                .onChange(of: quietHours) { _, on in Quiet.hoursSwitched(on: on) }
            if quietHours {
                DatePicker("From", selection: minuteBinding($quietStart), displayedComponents: .hourAndMinute)
                    .onChange(of: quietStart) { _, _ in FeedAlerts.refresh() }
                DatePicker("To", selection: minuteBinding($quietEnd), displayedComponents: .hourAndMinute)
                    .onChange(of: quietEnd) { _, _ in FeedAlerts.refresh() }
            }
            if let quiet = Quiet.label() {
                LabeledContent("Right now", value: quiet)
            }
        } header: {
            Text("Quiet")
        } footer: {
            Text("During quiet hours this phone gets no feed alarm, feed reminders or partner alerts. \(baby.hasManyPhones ? "Every phone" : "Your partner's phone") has its own.")
        }
    }

    private var todaySection: some View {
        Section {
            NavigationLink { GoalsSettingsView(baby: baby, hasOthers: babies.count > 1) } label: {
                LabeledContent("Daily goals", value: Logbook.shared.goals(setFor: baby, in: context).isEmpty ? "From her age" : "Custom")
            }
            Toggle("Idea of the day", isOn: $dailyIdea)
        } header: {
            Text("Today")
        } footer: {
            Text("What Today shows besides the log. The goals follow her age until you set your own. The ideas are from Learning & play in the Guide.")
        }
    }

    private var displaySection: some View {
        Section {
            Toggle("3 AM dim mode", isOn: $threeAMDimMode)
            Toggle("Nursing timer on the Lock Screen", isOn: lockScreenTimer(.nursing, isOn: nursingActivity))
            Toggle("Sleep timer on the Lock Screen", isOn: lockScreenTimer(.sleep, isOn: sleepActivity))
        } header: {
            Text("Display")
        } footer: {
            Text("Dim mode uses Mina's dark colors from \(NightMode.hours); the screen's brightness stays as it is.\n\nThe timers have buttons to switch sides and to end them. They show for the selected baby when started on this phone, for up to 8 hours, and in the Dynamic Island on iPhones that have one.")
        }
    }

    /// Not by watching the switch: this tab stays around, and would take "Turn on" on
    /// Today for a tap here, which leaves out the timer that runs already.
    private func lockScreenTimer(_ kind: EntryKind, isOn: Bool) -> Binding<Bool> {
        Binding(get: { isOn }, set: { enabled in
            CareTimerPolicy(defaults: Prefs.defaults, deviceID: Prefs.deviceID).setEnabled(enabled, for: kind)
            Task { @MainActor in CareTimerActivities.refresh() }
        })
    }

    private var unitsSection: some View {
        Section {
            Picker("Bottle amounts", selection: $unitRaw) {
                ForEach(VolumeUnit.allCases) { Text($0.title).tag($0.rawValue) }
            }
            Picker("Weight, length, temperature", selection: $bodyUnitRaw) {
                ForEach(BodyUnit.allCases) { Text($0.title).tag($0.rawValue) }
            }
        } header: {
            Text("Units")
        } footer: {
            Text("On this phone only. What is logged already is shown in the new units too.")
        }
    }

    private var siriSection: some View {
        Section {
            NavigationLink { SiriPhrasesView(baby: baby, phrases: siriPhrases, hasOthers: babies.count > 1) } label: {
                Label("What you can say", systemImage: "waveform")
            }
        } header: {
            Text("Siri")
        } footer: {
            Text("“Hey Siri, my baby ate \(SiriExamples.bottle(VolumeUnit(rawValue: unitRaw) ?? .ounces)).” No setup needed.\(Self.controlsHint)")
        }
    }

    private static var controlsHint: String {
        guard #available(iOS 18.0, *) else { return "" }
        return "\n\nMina's buttons in Control Center work without unlocking the phone too. Open Control Center, tap +, then Add a Control, and pick Mina's Sleep, Nursing, Wet diaper or Log bottle."
    }

    private var nanitSection: some View {
        Section {
            if let camera = nanit.baby {
                Label("Connected to \(camera.name)'s camera", systemImage: "video.fill")
                LabeledContent("Last sync", value: nanit.lastSync.map { Format.ago(from: $0) } ?? "not yet")
                if let error = nanit.lastError { Text(error).font(.mina(.footnote)).foregroundStyle(MinaTheme.dangerText) }
                if !nanit.seenTypes.isEmpty {
                    Text("Events seen: \(nanit.seenTypes.joined(separator: ", "))").font(.mina(.footnote)).foregroundStyle(MinaTheme.textMuted)
                }
                Button { Task { await nanit.sync() } } label: {
                    HStack { Text("Sync now"); if nanit.syncing { Spacer(); ProgressView() } }
                }
                .disabled(nanit.syncing)
                Button("Disconnect Nanit", role: .destructive) { nanit.unlink() }
            } else {
                Button("Connect Nanit") { linkingNanit = true }
            }
        } header: {
            Text("Nanit")
        } footer: {
            Text("Sleep and wake events from the camera become sleep entries, logged as “Nanit”, when the app opens and in the background every so often. Unofficial: Nanit has no public API, so this can stop working if they change things.")
        }
    }

    private var backupSection: some View {
        Section {
            NavigationLink { AutoBackupsView(baby: baby) } label: { Label("Automatic backups", systemImage: "clock.arrow.circlepath") }
            if let exportURL {
                ShareLink(item: exportURL, subject: Text("\(baby.displayName)'s log")) { Label("Share the file", systemImage: "square.and.arrow.up") }
            }
            Button { export() } label: { Label(babies.count > 1 ? "Export everything to a file (\(baby.displayName) only)" : "Export everything to a file", systemImage: "arrow.up.doc") }
                .disabled(working != nil)
            if let csvURL {
                ShareLink(item: csvURL, subject: Text("\(baby.displayName)'s log as CSV")) { Label("Share the spreadsheet (CSV)", systemImage: "tablecells") }
            }
            Button { exportCSV() } label: { Label("Export spreadsheet (CSV)", systemImage: "tablecells") }
                .disabled(working != nil)
            Button { importing = true } label: { Label("Import from a file", systemImage: "arrow.down.doc") }
                .disabled(working != nil)
                .onChange(of: backupMessage) { _, message in Announce.say(message ?? "", after: Announce.afterATap) }
            if let working { HStack(spacing: 10) { ProgressView(); Text(working).font(.mina(.footnote)).foregroundStyle(MinaTheme.textSecondary) } }
            if let backupMessage { Text(backupMessage).font(.mina(.footnote)).foregroundStyle(MinaTheme.textSecondary) }
        } header: {
            Text("Backups of the log")
        } footer: {
            Text("Deleted something by mistake? The automatic backups can put it back. They are only on this phone, so export the log to a file now and then and keep that somewhere else.\(babies.count > 1 ? " A file holds one baby's log. For the others, pick each one under “Showing” at the top of Settings, and export again." : "")\n\nImporting adds only entries that aren't in the log yet, so the same file twice, or one from another phone, is safe.")
        }
    }

    private var aboutSection: some View {
        Section("About") {
            LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
            NavigationLink("What's new") { WhatsNewView() }
            if let loadError = persistence.loadError {
                Text("Storage problem: \(loadError.localizedDescription)").foregroundStyle(MinaTheme.dangerText)
            }
        }
    }

    // MARK: Behind them

    /// The baby on screen. Until one is picked nothing is stored, and a picker
    /// bound to the stored id would show no name at all.
    private var showing: Binding<String> {
        Binding(get: { baby.id?.uuidString ?? "" }, set: { selectedBabyID = $0 })
    }

    /// A birthday is saved at every date on the way to the right one; what follows a save can wait for a pause.
    private static let edits = Throttle(interval: 1)

    private func saveName() {
        // The log can have left this phone meanwhile.
        guard !baby.isDeleted, baby.managedObjectContext != nil else { return }
        if let typed = BabyName.toSave(name, over: baby.name) {
            baby.name = typed
            saveBaby()
        }
        name = baby.name ?? ""
    }

    @discardableResult
    private func saveBaby() -> Bool {
        do { try Logbook.commit(context) } catch {
            saveError = error.localizedDescription
            return false
        }
        // Widgets, the Watch, the digest and the visit reminders all show her name or go by her age.
        Self.edits.call { [baby, context] in
            Logbook.shared.didChangeEntries(for: baby, in: context)
            VisitReminders.refresh(in: context)
        }
        return true
    }

    private func askToMerge(_ offer: MergeOffer) {
        if offer.isPartnersToMerge(partnerIsOnMine: sharing.partnerIsOn(offer.local)) {
            partnersTurn = MergeOffer.partnersTurn
        } else {
            mergeOffer = offer
        }
    }

    private func presentShare() {
        preparingShare = true
        Task { await sharing.present(for: baby); preparingShare = false }
    }

    private func export() {
        inBackground("Exporting…", failure: "Export failed") { context, baby in
            try Self.write(for: baby, as: "json") { try Backup.export(baby: baby, in: context, to: $0) }
        } then: { file in
            exportURL = file.url
            exportedAt = exportedAt ?? .now
            backupMessage = "Ready to share: \(file.size)."
        }
    }

    private func exportCSV() {
        inBackground("Exporting…", failure: "CSV export failed") { context, baby in
            try Self.write(for: baby, as: "csv") { url in
                let data = try Backup.csvData(baby: baby, in: context)
                try data.write(to: url, options: .atomic)
                return data.count
            }
        } then: { file in
            csvURL = file.url
            exportedAt = exportedAt ?? .now
            backupMessage = "CSV ready: \(file.size). Photos are only in the file you get from “Export everything to a file”."
        }
    }

    private func importFile(_ url: URL) {
        let isArriving = OwnLog.mayStillCome(sync.accountStatus) && !PersistenceController.shared.isShared(baby)
        inBackground("Importing…", failure: "Import failed") { context, baby -> (added: Int, question: ImportQuestion?) in
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let file = try Backup.read(url)
            if let question = try ImportQuestion(file, into: baby, in: context, isArriving: isArriving) { return (added: 0, question: question) }
            return (added: try Backup.add(file, to: baby, in: context), question: nil)
        } then: { result in
            guard let question = result.question else { return showImported(result.added) }
            // The file picker may still be closing, and an alert asked for meanwhile is dropped.
            Task { @MainActor in
                try? await Screen.uncovered()
                importQuestion = question
            }
        }
    }

    private func add(_ file: Backup.File) {
        inBackground("Importing…", failure: "Import failed") { context, baby in
            try Backup.add(file, to: baby, in: context)
        } then: { showImported($0) }
    }

    private func showImported(_ added: Int) {
        backupMessage = added == 0 ? "Nothing new in that file." : "Imported \(Format.count(added, "entry", "entries"))."
    }

    /// With a year of photos a backup is tens of megabytes, so files are read
    /// and written away from the main thread, one at a time.
    private func inBackground<Output>(_ title: String, failure: String, _ work: @escaping @Sendable (NSManagedObjectContext, Baby) throws -> Output,
                                      then finish: @escaping (Output) -> Void) {
        guard working == nil else { return }
        working = title
        backupMessage = nil
        Task { @MainActor in
            do { finish(try await Logbook.shared.perform(babyID: baby.id, work)) } catch { backupMessage = AutoBackupWords.failure(failure, error) }
            working = nil
        }
    }

    /// `save` returns how many bytes it wrote.
    private nonisolated static func write(for baby: Baby, as type: String, _ save: (URL) throws -> Int) throws -> (url: URL, size: String) {
        // A slash in her name would be a folder that doesn't exist.
        let name = baby.displayName.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-log.\(type)")
        return (url, ByteCountFormatter.string(fromByteCount: Int64(try save(url)), countStyle: .file))
    }

    private var siriPhrases: [String] {
        SiriExamples.phrases(bottles: VolumeUnit(rawValue: unitRaw) ?? .ounces, body: BodyUnit(rawValue: bodyUnitRaw) ?? .imperial)
    }
}

extension ShareManager {
    /// Whether somebody else is in the log this phone shared, as far as it knows.
    func partnerIsOn(_ log: Baby) -> Bool {
        MergeOffer.partnerMayBeOn(participants(of: existingShare(for: log)))
    }
}

// MARK: Another baby

/// A second child (or twins): a new local log you can share separately.
struct AddBabySheet: View {
    @Environment(\.managedObjectContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var birthDate = Calendar.current.startOfDay(for: .now)
    @State private var error: String?
    @State private var added = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    DatePicker("Birthday", selection: $birthDate, in: ...Date.now, displayedComponents: .date)
                    // The date starts at today.
                    Text(ChildAge.description(birthDate: birthDate)).foregroundStyle(MinaTheme.textSecondary)
                } footer: {
                    Text("Each baby has its own log, its own sharing and its own daily goals. Switch between them under Settings → Baby.")
                }
            }
            .navigationTitle("Add a baby")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        guard !added else { return }
                        do {
                            let baby = try Logbook.shared.createBaby(name: name.trimmingCharacters(in: .whitespaces), birthDate: birthDate, in: context)
                            added = true
                            Prefs.selectedBabyID = baby.id
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .errorAlert($error)
        }
    }
}


// MARK: Shifts

/// A nightly schedule: blocks of time with a name on each. Stored on the
/// shared baby so both phones see the same plan.
struct ShiftsView: View {
    @ObservedObject var baby: Baby
    let hasOthers: Bool
    @Environment(\.managedObjectContext) private var context
    @State private var blocks: [ShiftBlock] = []
    /// The schedule as this screen last saved it.
    @State private var saved: String?
    @State private var fromBackup: ShiftsFromBackup.Offer?
    @State private var error: String?
    /// "Don't tell me again" on Today (`ShiftAlarmNotice`).
    @AppStorage("shiftAlarmNotice.dismissed", store: Prefs.defaults) private var noticeDismissed = false

    var body: some View {
        // As saved: saving can tie a block to the partner's phone.
        let ringsHere = Shifts.tiedToThisPhone(for: baby)
        let standIns = Shifts.standIns(for: baby)
        Form {
            Section {
                ForEach($blocks) { $block in
                    ShiftBlockRow(block: $block, isMine: ringsHere.contains(block.id), isStandIn: standIns.contains(block.id), hasManyPhones: baby.hasManyPhones)
                }
                .onDelete { blocks.remove(atOffsets: $0) }
                Button { blocks.append(ShiftBlock(name: Prefs.yourName.isEmpty ? Shifts.unnamed : Prefs.yourName, deviceID: Prefs.deviceID, startMinute: 21 * 60, endMinute: 2 * 60)) } label: {
                    Label("Add a shift", systemImage: "plus")
                }
            } header: {
                Text("Schedule")
            } footer: {
                Text((SharingEnded.clearedAt(baby).map { SharingEnded.notice($0) + "\n\n" } ?? "")
                     + (hasOthers ? "These are \(baby.displayName)'s shifts, on \(baby.hasManyPhones ? "every phone" : "both phones"). Each baby has her own, so set them up there as well. " : "")
                     + "A shift can cross midnight. Tap the phone icon on your own shift so it follows your phone even if you change your name. Anything outside a shift goes to \(baby.hasManyPhones ? "every phone" : "both phones").")
            }
            if blocks.isEmpty, let fromBackup { backup(fromBackup) }
            Section {
                Toggle("Tell me if my feed alarm is off", isOn: Binding(get: { !noticeDismissed }, set: { noticeDismissed = !$0 }))
            } footer: {
                Text("Today says so when it's your turn, or soon will be, and nothing would ring on this phone.")
            }
            if !blocks.isEmpty {
                Section {
                    Button("Clear the schedule", role: .destructive) { blocks = [] }
                }
            }
        }
        .navigationTitle("Shifts")
        .navigationBarTitleDisplayMode(.inline)
        // One shift went only by swiping it away.
        .toolbar { if !blocks.isEmpty { ToolbarItem(placement: .primaryAction) { EditButton() } } }
        .scrollContentBackground(.hidden)
        .readableWidth()
        .minaCanvas()
        .onAppear {
            // Your partner may have logged under their name since the app was
            // opened. This writes only when that changes whose block it is.
            try? Shifts.repairOwners(for: baby, in: context)
            blocks = Shifts.blocks(for: baby)
            fromBackup = ShiftsFromBackup.offer(for: baby, in: context)
        }
        .onChange(of: blocks) { _, value in
            // Showing the schedule isn't changing it; a save here would sync to the other phone.
            guard value != Shifts.blocks(for: baby) else { return }
            do {
                try Shifts.save(value, to: baby, in: context)
                saved = baby.shiftsJSON
                fromBackup = nil
            } catch {
                self.error = error.localizedDescription
                // Back to the plan both phones have, or this one shows shifts nobody else sees.
                blocks = Shifts.blocks(for: baby)
            }
        }
        // Changed on the other phone. Left as it was, this showed the old plan,
        // and the next edit here put it back on both.
        .onChange(of: baby.shiftsJSON) { _, json in
            guard json != saved else { return }
            saved = nil
            blocks = Shifts.blocks(for: baby)
        }
        .errorAlert($error)
    }

    @ViewBuilder
    private func backup(_ offer: ShiftsFromBackup.Offer) -> some View {
        switch offer {
        case .ready(let old):
            Section {
                ForEach(old) { Text(ShiftsFromBackup.line($0, for: baby)) }
                Button("Use these shifts again") { blocks = old }
            } header: {
                Text("From the backup")
            }
        case .waiting(let names):
            Section {
                Text(ShiftsFromBackup.waiting(for: names, baby: baby)).font(.mina(.footnote)).foregroundStyle(MinaTheme.textSecondary)
            } header: {
                Text("From the backup")
            }
        }
    }
}

private struct ShiftBlockRow: View {
    @Binding var block: ShiftBlock
    let isMine: Bool
    let isStandIn: Bool
    let hasManyPhones: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Somebody has typed here since it opened. Megan starts out as "Me".
    @State private var typed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Who", text: who, prompt: Text(Shifts.isYourPartner(block) && !hasManyPhones ? "Your partner" : "Who"))
                .accessibilityLabel("Who")
            // Two times and a button don't fit side by side once text is large,
            // nor at any size on the narrowest phones.
            if dynamicTypeSize.isAccessibilitySize {
                stacked
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        from.labelsHidden()
                        Text("to").foregroundStyle(MinaTheme.textMuted).accessibilityHidden(true)
                        to.labelsHidden()
                        Spacer(minLength: 0)
                        myPhone
                    }
                    stacked
                }
            }
            if isStandIn {
                Text(Shifts.standInNotice)
                    .font(.mina(.footnote))
                    .foregroundStyle(MinaTheme.textSecondary)
                    .accessibilityLabel("\(block.name). \(Shifts.standInNotice)")
            }
        }
    }

    /// The other phone signs as "Me" until it has a name. Read here, that would
    /// be this parent. Only what is typed is saved.
    private var who: Binding<String> {
        Binding(get: { Shifts.isYourPartner(block) && !typed ? "" : block.name },
                set: { if $0 != who.wrappedValue { typed = true; block.name = $0 } })
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: 8) {
            from
            to
            myPhone
        }
    }

    private var from: some View {
        DatePicker("From", selection: time($block.startMinute), displayedComponents: .hourAndMinute)
    }

    private var to: some View {
        DatePicker("To", selection: time($block.endMinute), displayedComponents: .hourAndMinute)
    }

    private var myPhone: some View {
        Button { block.deviceID = Prefs.deviceID; block.name = Prefs.yourName.isEmpty ? block.name : Prefs.yourName } label: {
            // The one with a badge is newer than iOS 17, and left an empty button there.
            Image(systemName: isMine ? "iphone.circle.fill" : "iphone").frame(minWidth: 30, minHeight: 30)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel("This is my phone")
        .accessibilityValue(isMine ? "yes" : "no")
    }

    private func time(_ minute: Binding<Int>) -> Binding<Date> {
        Binding(get: { Calendar.current.date(bySettingHour: minute.wrappedValue / 60, minute: minute.wrappedValue % 60, second: 0, of: .now) ?? .now },
                set: { minute.wrappedValue = Calendar.current.component(.hour, from: $0) * 60 + Calendar.current.component(.minute, from: $0) })
    }
}

extension Shifts {
    /// The name on a new block while this phone has none.
    static let unnamed = "Me"

    /// Another phone's block, without a name anybody here would know.
    static func isYourPartner(_ block: ShiftBlock) -> Bool { block.deviceID != Prefs.deviceID && isUnnamed(block.name) }

    static func tiedToThisPhone(for baby: Baby) -> Set<UUID> {
        Set(blocks(for: baby).filter { $0.deviceID == Prefs.deviceID }.map(\.id))
    }

    /// The blocks that ring here under somebody else's name. Saving ties a
    /// block to the phone that logs under its name, so one still tied to this
    /// phone names somebody no other phone goes by.
    static func standIns(for baby: Baby) -> Set<UUID> {
        let named = blocks(for: baby).filter { block in
            let name = block.name.trimmingCharacters(in: .whitespaces)
            return !name.isEmpty && name != unnamed && !isMyName(name)
        }
        return tiedToThisPhone(for: baby).intersection(named.map(\.id))
    }

    /// Without the name in it, or it would change at every letter typed above it.
    static var standInNotice: String { "No other phone has logged under this name yet, so this phone will ring for this shift. If it's \(Prefs.manyPhones.isEmpty ? "your partner's" : "someone else's"), ask them to enter this same name in Settings on their phone, under Sharing, and then log something." }
}


// MARK: Goals

extension SettingsView {
    /// A DatePicker over minutes-after-midnight stored in Prefs.
    func minuteBinding(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding(
            get: { Calendar.current.date(bySettingHour: minutes.wrappedValue / 60, minute: minutes.wrappedValue % 60, second: 0, of: .now) ?? .now },
            set: { minutes.wrappedValue = Calendar.current.component(.hour, from: $0) * 60 + Calendar.current.component(.minute, from: $0) })
    }
}

struct GoalsSettingsView: View {
    @ObservedObject var baby: Baby
    let hasOthers: Bool
    /// The numbers her parents changed, as saved. The rest are her age's.
    @State private var custom: [Goal.Kind: Double] = [:]
    @State private var useCustom = false

    @Environment(\.managedObjectContext) private var context
    private var unit: VolumeUnit { Prefs.unit }
    private var defaults: [Goal.Kind: Double] {
        let weight = Logbook.shared.latestWeight(for: baby, in: context)
        return Goals.guideTargets(for: baby.guideStage(), ageDays: baby.ageDays(), weightGrams: weight?.grams, weighedAt: weight?.at, birth: weight?.birth, nurses: Logbook.shared.mostlyNurses(baby, in: context))
    }

    var body: some View {
        Form {
            Section {
                Toggle("Set my own goals", isOn: $useCustom)
            } footer: {
                Text("Off: the goals follow her age, as in the Guide. On: a number you change stays until you turn this off, and the rest still follow her age. Your own numbers are \(hasOthers ? "for \(baby.displayName) only, and " : "")on this phone only.\n\nFeeds, milk by bottle, wet and dirty diapers, sleep and the longest gap between feeds, judged against the time of day. Milk follows her latest logged weight only from one week to six months, or her birth weight until she is back to it, and is never below her age's usual once that weight is more than four weeks old. From six months, milk, feed-gap and diaper goals follow your own plan; sleep guidance continues until her third birthday. Set your own goals with her clinician when useful.")
            }
            if useCustom {
                Section("Per day") {
                    stepper(.feeds, in: 1...20, first: 8)
                    stepper(.volume, in: unit == .ounces ? 4...60 : 100...1800, step: unit == .ounces ? 1 : 10, first: unit.display(ml: 600).rounded())
                    stepper(.wet, in: 1...15, first: 6)
                    stepper(.dirty, in: 0...12, first: 1)
                    stepper(.sleep, in: 8...20, step: 0.5, first: 15)
                    stepper(.feedGap, in: 2...8, step: 0.5, first: 4)
                }
            } else {
                Section("From her age") {
                    ForEach([Goal.Kind.feeds, .volume, .wet, .dirty, .sleep, .feedGap], id: \.rawValue) { kind in
                        if let v = defaults[kind] {
                            LabeledContent(label(kind), value: kind == .sleep || kind == .feedGap ? "\(VolumeUnit.trim(v)) h" : kind == .volume ? unit.format(ml: v) : "\(Int(v))")
                        }
                    }
                }
            }
        }
        // Each child has her own.
        .navigationTitle(Logbook.shared.nameToShow(for: baby, in: context).map { "\($0)'s daily goals" } ?? "Daily goals")
        .navigationBarTitleDisplayMode(.inline)
        .scrollContentBackground(.hidden)
        .readableWidth()
        .minaCanvas()
        .onAppear {
            custom = Logbook.shared.goals(setFor: baby, in: context)
            // On with nothing changed is her age's numbers, which is what off means.
            useCustom = !custom.isEmpty
        }
        .onChange(of: useCustom) { _, on in
            if !on { Goals.setCustom([:], for: baby.id); custom = [:] }
        }
    }

    private func shown(_ kind: Goal.Kind) -> Double? {
        (custom[kind] ?? defaults[kind]).map { Goals.shown($0, kind, unit: unit) }
    }

    /// `first` is where a goal starts that her age has no number for.
    private func stepper(_ kind: Goal.Kind, in range: ClosedRange<Double>, step: Double = 1, first: Double) -> some View {
        let value = Binding<Double>(get: { shown(kind) ?? first }, set: { number in
            Goals.change(kind, to: shown(kind) == nil ? first : number, from: defaults, unit: unit, for: baby.id)
            custom = Goals.custom(for: baby.id)
        })
        let symbol = kind == .volume ? " \(unit.symbol)" : kind == .sleep || kind == .feedGap ? " h" : ""
        return Stepper("\(label(kind)): \(shown(kind).map { VolumeUnit.trim($0) + symbol } ?? "not set")", value: value, in: range, step: step)
            .accessibilityLabel(label(kind)).accessibilityValue(shown(kind).map { Spoken.target($0, kind, unit: unit) } ?? "not set")
    }

    private func label(_ kind: Goal.Kind) -> String {
        switch kind { case .feeds: return "Feeds"; case .volume: return "Milk by bottle"; case .wet: return "Wet diapers"; case .dirty: return "Dirty diapers"; case .sleep: return "Sleep"; case .feedGap: return "Longest feed gap" }
    }
}
