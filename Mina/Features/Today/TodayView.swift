import CoreData
import SwiftUI

/// The home screen: how long since the last feed, what's running right now, the
/// day's counts, six log buttons (`TodayLayout`), her goals, and a timeline of today
/// and yesterday. Everything on it is derived from a single fetch of the last two
/// days, re-rendered every minute so the relative times stay honest.
///
/// It is read with a baby on one arm: a thing is said once, and what hasn't changed
/// in weeks is in the Guide or in Settings.

// MARK: Screen

struct TodayView: View {
    @ObservedObject var baby: Baby

    @Environment(\.managedObjectContext) private var context
    @StoredVolumeUnit private var unit
    @State private var sheet: QuickSheet? = DebugLaunch.argument("-open") == "bottle" ? .bottle : nil
    @State private var editing: LogEntry?
    @State private var saved = 0

    init(baby: Baby) { _baby = ObservedObject(wrappedValue: baby) }

    var body: some View {
        // Re-render every minute so "1h 20m ago" stays honest. Never with an `id`
        // that changes with the day: at midnight that closed Ask, and the History
        // opened from a tile with whatever was being typed there. The fetch has no
        // end date, so the new day's entries are in it either way.
        TimelineView(.everyMinute) { timeline in
            TodayContent(baby: baby, now: timeline.date, sheet: $sheet, editing: $editing)
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .bottle: BottleSheet(unit: unit, birthDate: baby.birthDate, lastML: Logbook.shared.bottleML(for: baby, in: context)) { try save($0) }.minaSheet()
            case .nursing: NursingSheet(onStart: startNursing) { try save($0) }.minaSheet()
            case .nursed: NursingSheet(alreadyDone: true, onStart: startNursing) { try save($0) }.minaSheet()
            case .note: NoteSheet(isToddler: (baby.guideStage()?.startMonth ?? 0) >= 12) { try save($0) }.minaSheet()
            case .extra(let kind): ExtraSheet(kind: kind, unit: unit, birthDate: baby.birthDate) { try save($0) }.minaSheet()
            }
        }
        .entryEditor($editing)
        .sensoryFeedback(.success, trigger: saved)
    }

    /// Throws back to the sheet, which stays open to try again.
    private func save(_ draft: EntryDraft) throws {
        let entry = try Logbook.shared.add(draft, to: baby, in: context)
        if draft.kind == .bottle { Prefs.rememberBottle(ml: draft.amountML, for: baby.id) }
        saved &+= 1
        Announce.say(Spoken.logged(entry, unit: unit), after: Announce.afterASheet)
    }

    private func startNursing(_ side: NursingSide) throws {
        try Logbook.shared.startNursing(side: side, for: baby, in: context)
        saved &+= 1
        Announce.say("Nursing started, \(side.title.lowercased())", after: Announce.afterASheet)
    }
}

private struct TodayContent: View {
    @ObservedObject var baby: Baby
    let now: Date

    @Environment(\.managedObjectContext) private var context
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StoredVolumeUnit private var unit
    /// Read back through `Logbook`, but observed here so the Bottle button's
    /// "Last 4 oz" follows a feed logged by a widget or by Siri.
    @AppStorage(Prefs.lastBottleKey, store: Prefs.defaults) private var lastBottleML = 0.0
    @FetchRequest private var entries: FetchedResults<LogEntry>
    @Binding private var sheet: QuickSheet?
    @Binding private var editing: LogEntry?
    @State private var error: String?
    @State private var errorTitle = ""
    @State private var asking = DebugLaunch.argument("-open") == "ask"
    @State private var dismissedPromptTick = 0
    @State private var promptShown = 0
    /// A light tap for a one-tap log.
    @State private var tapped = 0
    @State private var lastTap = Date.distantPast
    @State private var undoOffer: UndoOffer?
    @State private var quietTick = 0
    @AppStorage(DuplicateQuestion.answeredKey, store: Prefs.defaults) private var bothHappened = ""
    @State private var asked: DuplicateQuestion?
    @AppStorage(LongSleep.answeredKey, store: Prefs.defaults) private var longSleepsAnswered = ""
    @AppStorage(FeedAlarm.onKey, store: Prefs.defaults) private var alarmOn = false
    @AppStorage(Reminders.feedKey, store: Prefs.defaults) private var remindersOn = false
    /// Looked up once a minute: asking for the share reads the store.
    @State private var isShared = false
    /// By somebody else, with this phone.
    @State private var hasJoined = false
    /// A grandparent may only be allowed to look. No button for what can't be saved.
    @State private var isViewOnly = false
    @StateObject private var lookups = TodayLookups()
    @ObservedObject private var visit = TodayVisit.shared
    /// In the card that asks for it until it is saved. Kept here: the card goes at night,
    /// and starts over when an iPad is turned.
    @State private var typedName = ""

    init(baby: Baby, now: Date, sheet: Binding<QuickSheet?>, editing: Binding<LogEntry?>) {
        _baby = ObservedObject(wrappedValue: baby)
        self.now = now
        _sheet = sheet
        _editing = editing
        _entries = FetchRequest(fetchRequest: TodayLog.request(for: baby, now: now), animation: .default)
    }

    /// One pass over the fetch: everything the screen shows about today,
    /// worked out together instead of by six separate filters.
    private struct Day {
        var sleeping: LogEntry?
        var nursing: LogEntry?
        var lastFeed: LogEntry?
        var hasBottle = false
        /// What the first line is about.
        var lastMeal: LogEntry?
        var summary = DaySummary()
        var stage: GuideStage?
        var feedPrediction: FeedPrediction?
        var napPrediction: NapPrediction?
        var goals: [Goal] = []
        var shownGoals: [Goal] = []
        /// Whom to call and why, under the goals.
        var concern: String?
        var visitLine: String?
        var sections: [(day: Date, entries: [LogEntry], summary: DaySummary)] = []
        var questions: [NSManagedObjectID: DuplicateQuestion] = [:]
        var longSleep: LongSleep?
        let facts: TodayFacts

        init(entries: FetchedResults<LogEntry>, baby: Baby, facts: TodayFacts, custom: [Goal.Kind: Double], answered: String, longSleepsAnswered: String, now: Date) {
            self.facts = facts
            let all = Array(entries)
            var lastWake: Date?
            // The fetch is newest first, so the first match of each kind is the
            // latest one and nothing needs sorting afterwards.
            for entry in all {
                switch entry.kind {
                case .sleep:
                    if let ended = entry.endedAt, ended > lastWake ?? .distantPast { lastWake = ended }
                case .bottle, .nursing:
                    guard let start = entry.startedAt, start <= Logbook.latestFeedStart(now: now) else { continue }
                    if lastFeed == nil { lastFeed = entry }
                    if entry.kind == .bottle { hasBottle = true }
                default:
                    break
                }
            }
            lastMeal = TodayLog.lastMeal(among: all, lastFeed: lastFeed, isToddler: facts.layout.isToddler)
            sleeping = TodayLog.running(.sleep, in: all, now: now)
            nursing = TodayLog.running(.nursing, in: all, now: now)
            let ageDays = baby.ageDays(on: now)
            summary = DaySummary(entries: all, day: now, now: now)
            stage = baby.guideStage(on: now)
            feedPrediction = facts.nextFeed
            napPrediction = sleeping == nil ? Predictor.nextNap(lastWake: lastWake, ageDays: ageDays, now: now, stage: stage) : nil
            let newborn = NewbornLog(all, now: now)
            goals = facts.goals(for: summary, lastFeed: lastFeed?.startedAt, newborn: newborn, custom: custom)
            shownGoals = TodayLog.shown(goals, for: summary, custom: custom, layout: facts.layout)
            concern = facts.concern(goals, summary: summary, newborn: newborn)
            visitLine = facts.visitLine(among: all)
            sections = TodayLog.days(all, now: now)
            longSleep = LongSleep.find(in: all, birthDate: baby.birthDate, from: TodayLog.firstDay(now: now, calendar: .current), answered: longSleepsAnswered, now: now).first
            for question in DuplicateQuestion.open(in: all, answered: answered, isViewOnly: facts.isViewOnly, now: now) {
                questions[question.pair.second.objectID] = question
            }
        }
    }

    /// One publisher, made once: building it inline in `body` would resubscribe
    /// on every render, and this view renders every minute. An iCloud catch-up
    /// posts dozens of these in a row, so it settles for a second first and the
    /// screen refreshes once instead of once per record.
    private static let remoteChangePublisher = NotificationCenter.default
        .publisher(for: .NSPersistentStoreRemoteChange)
        .debounce(for: .seconds(1), scheduler: RunLoop.main)

    var body: some View {
        // Everything below is derived from the one fetch, so it is derived
        // once here rather than per subview: this runs every minute and on
        // every change, and the old computed properties walked the entries
        // half a dozen times each pass.
        // The fetch covers only two days: her latest weight is mostly older, and
        // her rhythm takes nine feeds. Those are looked up once per change.
        let day = Day(entries: entries, baby: baby, facts: lookups.facts(for: baby, now: now, in: context),
                      custom: Logbook.shared.goals(setFor: baby, in: context), answered: bothHappened, longSleepsAnswered: longSleepsAnswered, now: now)
        NavigationStack {
            ScrollView {
                Group {
                    if sizeClass == .regular {
                        // iPad: the day's state and the buttons on the left, the timeline beside them.
                        HStack(alignment: .top, spacing: 20) {
                            VStack(alignment: .leading, spacing: 16) {
                                header
                                StandInNotice(baby: baby)
                                statusCard(day)
                                statsRow(day)
                                concern(day)
                                if let visit = day.visitLine, !isViewOnly { VisitTodayLine(baby: baby, text: visit) }
                                whileOff(day)
                                logging(day)
                                YourNameCard(baby: baby, name: $typedName)
                                longSleep(day)
                                goalsCard(day)
                                idea(day)
                            }
                            .frame(maxWidth: .infinity)
                            timeline(day)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 8)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 16) {
                            header
                            StandInNotice(baby: baby)
                            statusCard(day)
                            statsRow(day)
                            concern(day)
                            if let visit = day.visitLine, !isViewOnly { VisitTodayLine(baby: baby, text: visit) }
                            whileOff(day)
                            logging(day)
                            YourNameCard(baby: baby, name: $typedName)
                            longSleep(day)
                            goalsCard(day)
                            idea(day)
                            timeline(day)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .readableWidth(1100)
            }
            .showsNewLines()
            .safeAreaInset(edge: .bottom) {
                if let offer = undoOffer {
                    UndoBar(offer: offer, onUndo: { undo(offer) }, onEdit: { show(nil); editing = $0 }, onNotAFeed: { takeOut($0, $1) }, onExpire: { show(nil) })
                }
            }
            .minaCanvas()
            .navigationTitle(baby.displayName)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { asking = true } label: { Label("Ask", systemImage: "sparkles") }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        if Quiet.label(now: now) != nil {
                            Button("Turn alerts back on", systemImage: "bell.fill") { resumeAlerts() }
                        } else {
                            Section("Quiet this phone for") {
                                ForEach(Quiet.Pause.allCases) { pause in
                                    Button(pause.title) {
                                        Quiet.pause(pause, now: now)
                                        quietTick &+= 1
                                        Announce.say(Quiet.label(now: .now) ?? "", after: Announce.afterASheet)
                                    }
                                }
                            }
                        }
                    } label: {
                        Label("Quiet", systemImage: Quiet.label(now: now) != nil ? "bell.slash.fill" : "bell")
                    }
                    .accessibilityValue(Quiet.label(now: now) ?? "Off")
                    .id(quietTick)
                }
            }
            .sheet(isPresented: $asking) {
                AskView(baby: baby)
            }
            .sheet(item: $asked) { duplicateSheet($0) }
            .sensoryFeedback(.impact(weight: .light), trigger: tapped)
            .errorAlert($error, title: errorTitle)
            .environment(\.todaysQuestion, question(day))
            .onAppear { FeedAlerts.refresh() }
            .onChange(of: now, initial: true) { _, _ in
                hasJoined = PersistenceController.shared.isShared(baby)
                isShared = hasJoined || ShareManager.shared.existingShare(for: baby) != nil
                isViewOnly = PersistenceController.shared.isViewOnly(baby)
                TodayLog.noteShift(isSomebodyOn: Shifts.onDutyName(for: baby, at: now) != nil, now: now)
            }
            // A partner's "I'm on" arrives through CloudKit; refresh the baby
            // row when the store changes. A catch-up sync posts dozens of these
            // in a row, so the refresh is coalesced.
            .onReceive(Self.remoteChangePublisher) { _ in
                lookups.forget()
                context.refresh(baby, mergeChanges: true)
            }
        }
    }

    /// Whether this phone's alarm or reminder is on, and for her.
    private func rings(_ day: Day) -> Bool { (alarmOn || remindersOn) && FeedAlerts.wants(baby, among: day.facts.children, now: now) }

    private func showsWhoIsOn(_ day: Day) -> Bool {
        TodayLog.showsWhoIsOn(for: baby, entries: Array(entries), isShared: isShared,
                              isOver: isViewOnly && !rings(day) || TodayLog.areShiftsOver(isToddler: day.facts.layout.isToddler, rings: rings(day), now: now))
    }

    private var isNewHere: Bool {
        Invite.isNewHere(isShared: hasJoined, isViewOnly: isViewOnly, joinedAt: Prefs.defaults.double(forKey: Invite.joinedKey), now: now)
    }

    /// Past her first birthday nobody is asked whether Mina shall wake them for the next feed,
    /// and a guest never is.
    private func offersAlarm(_ day: Day) -> Bool { !day.facts.layout.isToddler && !hasJoined && !showsWhoIsOn(day) }

    /// What Today would like to ask. A visit lets one of them through, and at night none.
    private func question(_ day: Day) -> TodayVisit.Question? {
        let offersAlarm = self.offersAlarm(day) && FeedAlarmOffer.isUp(isForHer: FeedAlerts.wants(baby, among: day.facts.children, now: now))
        let timer = isViewOnly ? nil : day.nursing ?? day.sleeping
        var due: [TodayVisit.Question] = []
        if let sleep = day.longSleep, !isViewOnly { due.append(.longSleep(sleep.id)) }
        due += DuplicateQuestion.due(among: day.questions.values)
        if YourNameCard.isDue(for: baby) { due.append(.name) }
        if offersAlarm { due.append(.alarm) }
        if let timer, TimerOffer.isDue(for: timer) { due.append(.lockScreenTimer(timer.kind)) }
        return visit.question(among: due, begun: typedName.isEmpty ? nil : .name)
    }

    // MARK: Subviews

    private var header: some View {
        let age = Text(baby.ageDescription(on: now)).font(.mina(.title3, weight: .semibold)).foregroundStyle(MinaTheme.text)
        let date = Text(now.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())).font(.mina(.subheadline)).foregroundStyle(MinaTheme.textMuted)
            .accessibilityLabel(now.formatted(.dateTime.weekday(.wide).month(.wide).day()))
        // On one line wherever both fit on it.
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) { age; Spacer(minLength: 0); date }
            VStack(alignment: .leading, spacing: 2) { age; date }
        }
        .padding(.top, 4)
    }

    private func statusCard(_ day: Day) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            let showsWhoIsOn = self.showsWhoIsOn(day)
            // She is at it now: "Fed 12m ago" says no more than the timer does.
            let isNursing = day.nursing != nil && day.nursing == day.lastFeed
            let stopped = dismissedPromptTick >= 0 ? FeedAlarm.unansweredDismissal(lastFeed: day.lastFeed?.startedAt) : nil
            // First, whatever else there is to say: at 3 AM it is what Mina is opened for.
            VStack(alignment: .leading, spacing: 8) {
                if isNursing, let nursing = day.nursing { nursingRow(nursing) } else { lastFeedRow(day) }
                // Off, it is in Settings from her first birthday on, and nothing Today has to say.
                if !day.facts.layout.isToddler || rings(day) {
                    NextAlarmLine(baby: baby, now: now, isAlone: !showsWhoIsOn || isNewHere, asksIfSheAte: stopped != nil)
                }
            }
            if quietTick >= 0, let quiet = Quiet.label(now: now) {
                Divider()
                StatusRow(symbol: "bell.slash.fill", color: MinaTheme.textMuted) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(quiet).font(.mina(.headline))
                        Text("No alarm, reminders or alerts on this phone").font(.mina(.subheadline)).foregroundStyle(MinaTheme.textSecondary)
                    }
                    .accessibilityElement(children: .combine)
                } trailing: {
                    if Quiet.until != nil {
                        Button("Resume") { once { resumeAlerts() } }.buttonStyle(.bordered).font(.mina(.subheadline, weight: .semibold))
                            .accessibilityLabel("Resume alerts")
                    }
                }
            }
            if let dismissed = stopped {
                Divider()
                StatusRow(symbol: "alarm.fill", color: MinaTheme.warning) {
                    VStack(alignment: .leading, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Feed alarm went off \(Format.ago(from: dismissed, to: now))").font(.mina(.headline))
                            Text(TodayLog.afterTheAlarm(canLog: !isViewOnly)).font(.mina(.subheadline)).foregroundStyle(MinaTheme.textSecondary)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("Feed alarm went off \(Spoken.text(Format.ago(from: dismissed, to: now))). \(TodayLog.afterTheAlarm(canLog: !isViewOnly))")
                        if !isViewOnly { sheAte(TodayLog.answers(lastFeed: day.lastFeed?.kind)) }
                    }
                } trailing: {
                    Button {
                        once {
                            FeedAlarm.pendingDismissal = nil
                            dismissedPromptTick &+= 1
                        }
                    } label: {
                        Image(systemName: "xmark").font(.footnote.weight(.semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).foregroundStyle(MinaTheme.textMuted).accessibilityLabel(isViewOnly ? "Dismiss" : "Dismiss, she didn't eat")
                }
                // A warning tap when the "did she eat?" prompt comes up.
                .onAppear { promptShown &+= 1 }
                .sensoryFeedback(.warning, trigger: promptShown)
            }
            if showsWhoIsOn {
                let who = Shifts.onDutyLabel(for: baby, at: now)
                let isOn = Shifts.thisPhoneIsOn(for: baby, at: now)
                Divider()
                StatusRow(symbol: isOn ? "person.fill.checkmark" : "person.fill", color: isOn ? MinaTheme.diaper : MinaTheme.textMuted) {
                    VStack(alignment: .leading, spacing: 2) {
                        if let who {
                            Text(isOn ? "You're on" : "\(who) is on").font(.mina(.headline))
                                .onAppear { Prefs.defaults.set(true, forKey: ShiftAlarmGap.hadShiftsKey) }
                            Text(Shifts.howLong(for: baby, now: now)).font(.mina(.subheadline)).foregroundStyle(MinaTheme.textSecondary)
                        } else {
                            NobodyIsOn(isForHer: FeedAlerts.wants(baby, among: day.facts.children, now: now), hasManyPhones: baby.hasManyPhones, isQuiet: Quiet.isQuiet(at: now), until: Shifts.nextStart(for: baby, after: now))
                        }
                    }
                    .accessibilityElement(children: .combine)
                } trailing: {
                    if isViewOnly {
                        EmptyView()
                    } else if Shifts.tookOver(baby) {
                        Button("Hand off") { once { do { try Shifts.handOff(baby, in: context); Announce.say(Spoken.whoIsOn(for: baby), after: Announce.afterATap) } catch { fail("Couldn't save", SaveTrouble.words(for: error)) } } }
                            .buttonStyle(.bordered).tint(MinaTheme.textSecondary).font(.mina(.subheadline, weight: .semibold))
                            .accessibilityHint("Alarms and alerts go back to \(baby.hasManyPhones ? "every phone" : "both phones")")
                    } else {
                        // On by schedule, the same tap keeps this phone on past the end of it.
                        Button { once { do { try Shifts.takeOver(baby, in: context); Announce.say(Spoken.whoIsOn(for: baby), after: Announce.afterATap) } catch { fail("Couldn't save", SaveTrouble.words(for: error)) } } } label: { Text(who != nil && isOn ? "Stay on" : "I'm on").fillLabel() }
                            .buttonStyle(.borderedProminent).tint(MinaTheme.diaper).font(.mina(.subheadline, weight: .semibold))
                            .accessibilityHint("Only this phone rings the alarm and is told what others log")
                    }
                }
            }
            // Not only about shifts: it also says when a twin's alarm went off.
            ShiftAlarmNotice(baby: baby, now: now, children: day.facts.children)
            if isShared { FullICloudNotice(inPartnersLog: PersistenceController.shared.isShared(baby)) }
            if offersAlarm(day) { FeedAlarmOfferRow(isForHer: FeedAlerts.wants(baby, among: day.facts.children, now: now)) }
            // A bottle since it was started is the last feed, and the timer goes on.
            if !isNursing, let nursing = day.nursing {
                Divider()
                nursingRow(nursing)
            }
            // Not once it is due while she sleeps, or while "Did she eat?" is up there.
            if let prediction = day.feedPrediction, day.sleeping == nil && stopped == nil || prediction.expectedAt > now {
                Divider()
                StatusRow(symbol: "sparkles", color: prediction.expectedAt < now.addingTimeInterval(-15 * 60) ? MinaTheme.warning : MinaTheme.textMuted, small: true) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Next feed \(Predictor.phrase(for: prediction.expectedAt, now: now))")
                            .font(.mina(.subheadline, weight: .semibold))
                        Text(TodayLog.line(under: prediction))
                            .font(.mina(.caption))
                            .foregroundStyle(MinaTheme.textMuted)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(Spoken.sentence(["Next feed \(Predictor.phrase(for: prediction.expectedAt, now: now))", TodayLog.line(under: prediction)]))
                }
            }
            if let nap = day.napPrediction {
                Divider()
                StatusRow(symbol: "moon.zzz", color: nap.expectedAt < now ? MinaTheme.sleep : MinaTheme.textMuted, small: true) {
                    // How long she can be awake is in the Guide, the same for weeks.
                    let title = nap.expectedAt < now ? "Nap window is open" : "Nap window \(Predictor.phrase(for: nap.expectedAt, now: now))"
                    Text(title).font(.mina(.subheadline, weight: .semibold)).accessibilityLabel(Spoken.text(title))
                }
            }
            if let sleeping = day.sleeping, let since = sleeping.startedAt {
                Divider()
                StatusRow(symbol: "moon.zzz.fill", color: MinaTheme.sleep) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Asleep for \(Format.duration(now.timeIntervalSince(since)))")
                            .font(.mina(.headline))
                        Text("since \(Format.time(since))")
                            .font(.mina(.subheadline))
                            .foregroundStyle(MinaTheme.textSecondary)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Sleep timer")
                    .accessibilityValue(Spoken.sentence(["asleep for \(Format.duration(now.timeIntervalSince(since)))", "since \(Format.time(since))"]))
                } trailing: {
                    if !isViewOnly {
                        Button { once { endSleep(sleeping) } } label: { Text("Woke up").fillLabel() }
                            .buttonStyle(.borderedProminent)
                            .tint(MinaTheme.sleep)
                            .font(.mina(.subheadline, weight: .semibold))
                    }
                }
                TimerOffer(timer: sleeping)
            }
        }
        .minaCard()
    }

    private func lastFeedRow(_ day: Day) -> some View {
        StatusRow(symbol: "clock.fill", color: MinaTheme.accent) {
            VStack(alignment: .leading, spacing: 2) {
                if let meal = day.lastMeal, let at = meal.startedAt {
                    let ago = "\(meal.kind == .solid ? "Ate" : "Fed") \(Format.ago(from: at, to: now))"
                    Text(ago)
                        .font(.mina(.headline))
                        .accessibilityLabel(Spoken.text(ago))
                    let title = day.facts.title(of: meal, unit: unit)
                    Text("\(title) at \(Format.time(at))")
                        .font(.mina(.subheadline))
                        .foregroundStyle(MinaTheme.textSecondary)
                        .accessibilityLabel(Spoken.sentence([title, "at \(Format.time(at))"]))
                } else {
                    Text(day.facts.noFeedTitle)
                        .font(.mina(.headline))
                    if day.facts.isNew, !isViewOnly, !day.facts.layout.isToddler {
                        Text("Tap Bottle or Nurse below, or say “Hey Siri, my baby ate \(SiriExamples.bottle(unit)).”")
                            .font(.mina(.subheadline))
                            .foregroundStyle(MinaTheme.textSecondary)
                    }
                }
            }
        } trailing: {
            // As on the rows below: a tap opens it.
            if day.lastMeal != nil { RowChevron() }
        }
        .contentShape(Rectangle())
        .onTapGesture { if let meal = day.lastMeal { editing = meal } }
        .accessibilityElement(children: .combine)
        .accessibilityAction { if let meal = day.lastMeal { editing = meal } }
        .accessibilityAddTraits(day.lastMeal == nil ? [] : .isButton)
        .accessibilityHint(day.lastMeal == nil ? "" : "Opens it to edit")
    }

    @ViewBuilder
    private func nursingRow(_ nursing: LogEntry) -> some View {
        let length = Format.duration(now.timeIntervalSince(nursing.startedAt ?? now))
        StatusRow(symbol: "heart.fill", color: MinaTheme.nursing) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Nursing · \(length)")
                    .font(.mina(.headline))
                Text(nursingSideText(nursing))
                    .font(.mina(.subheadline))
                    .foregroundStyle(MinaTheme.textSecondary)
            }
            .contentShape(Rectangle())
            .onTapGesture { editing = nursing }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Nursing timer")
            .accessibilityValue(Spoken.sentence(["running", length, nursingSideText(nursing)]))
            .accessibilityAction { editing = nursing }
            .accessibilityHint("Opens the feed to edit")
        } trailing: {
            if !isViewOnly {
                Button { once { switchSide(nursing) } } label: { Image(systemName: "arrow.left.arrow.right").frame(minWidth: 30, minHeight: 30) }
                    .buttonStyle(.bordered).tint(MinaTheme.nursing)
                    .accessibilityLabel("Switch side")
                Button { once { endNursing(nursing) } } label: { Text("Done").fillLabel() }
                    .buttonStyle(.borderedProminent)
                    .tint(MinaTheme.nursing)
                    .font(.mina(.subheadline, weight: .semibold))
                    .accessibilityLabel("Done nursing")
            }
        }
        TimerOffer(timer: nursing)
    }

    /// Not there without a goal to show: past the Guide's ages it only said to go on logging.
    @ViewBuilder
    private func goalsCard(_ day: Day) -> some View {
        if !day.shownGoals.isEmpty { goalsList(day) }
    }

    private func goalsList(_ day: Day) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            let heading = Text("Today's goals").font(.mina(.headline)).accessibilityAddTraits(.isHeader)
            let stage = Text("for \(day.stage?.title.lowercased() ?? "her age")").font(.mina(.caption)).foregroundStyle(MinaTheme.textMuted)
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) { heading; stage }
            } else {
                HStack { heading; Spacer(); stage }
            }
            ForEach(day.shownGoals) { goal in
                HStack(spacing: 12) {
                    GoalRing(progress: goal.progress, status: goal.status, kind: goal.kind)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(goal.title).font(.mina(.subheadline, weight: .semibold))
                        Text(goal.detail).font(.mina(.caption)).foregroundStyle(goal.status == .short ? MinaTheme.warningText : MinaTheme.textMuted)
                    }
                    Spacer()
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Spoken.goal(goal))
            }
        }
        .minaCard()
    }

    /// Apart from the goals it follows from: they are under the log buttons, or each of
    /// those would be a swipe away, and this is not to be missed.
    @ViewBuilder
    private func concern(_ day: Day) -> some View {
        if let concern = day.concern {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.bubble.fill").foregroundStyle(MinaTheme.warning).accessibilityHidden(true)
                Text(concern).font(.mina(.footnote)).foregroundStyle(MinaTheme.textSecondary).accessibilityLabel(Spoken.text(concern))
                Spacer(minLength: 0)
            }
            .minaCard(padding: 12)
        }
    }

    private func statsRow(_ day: Day) -> some View {
        let summary = day.summary
        let tiles = day.facts.layout.tiles(foodsToday: summary.foods)
        // What her age gives is in the goals below, with how she is doing.
        return StatTiles(columns: tiles.count) {
            if tiles.contains(.food) {
                NavigationLink { HistoryView(baby: baby, filter: .feeds) } label: {
                    StatTile(title: "Food", value: "\(summary.foods)", color: MinaTheme.diaperDirtyText, detail: "meals & snacks")
                }
            }
            if tiles.contains(.feeds) {
                NavigationLink { HistoryView(baby: baby, filter: .feeds) } label: {
                    StatTile(title: "Feeds", value: "\(summary.feeds)", color: MinaTheme.bottleText,
                             detail: feedDetail(summary))
                }
            }
            if tiles.contains(.diapers) {
                NavigationLink { HistoryView(baby: baby, filter: .diapers) } label: {
                    StatTile(title: "Diapers", value: "\(summary.diapers)", color: MinaTheme.diaperText,
                             detail: "\(summary.wet) wet · \(summary.dirty) dirty")
                }
            }
            if tiles.contains(.sleep) {
                NavigationLink { HistoryView(baby: baby, filter: .sleep) } label: {
                    StatTile(title: "Sleep", value: summary.sleepSeconds > 0 ? Format.duration(summary.sleepSeconds) : "0m", color: MinaTheme.sleepText,
                             detail: Format.count(summary.sleeps, "stretch", "stretches"))
                }
            }
        }
    }

    /// The answers to "Did she eat?", the likely one filled in.
    private func sheAte(_ answers: [EntryKind]) -> some View {
        HStack(spacing: 10) {
            ForEach(answers) { kind in
                let title = kind == .nursing ? "Nursed" : "Bottle", action = { sheet = kind == .nursing ? .nursed : .bottle }
                if kind == answers.first {
                    Button(action: action) { Text(title).fillLabel() }.buttonStyle(.borderedProminent).tint(kind.color)
                        .accessibilityLabel(kind == .nursing ? "Log nursing" : "Log a bottle").accessibilityInputLabels([title, "Log it"])
                } else {
                    Button(title, action: action).buttonStyle(.bordered).tint(MinaTheme.textSecondary)
                        .accessibilityLabel(kind == .nursing ? "Log nursing" : "Log a bottle").accessibilityInputLabels([title])
                }
            }
        }
        .font(.mina(.subheadline, weight: .semibold))
    }

    /// Below the log buttons: between the tile and the ring, which both count it. The timeline's
    /// "Yesterday" does too.
    @ViewBuilder
    private func longSleep(_ day: Day) -> some View {
        if let sleep = day.longSleep, question(day) == .longSleep(sleep.id) {
            LongSleepNotice(sleep: sleep, now: now, canEdit: true) { editing = sleep.entry }
        }
    }

    /// What can be logged, and for whoever has just come in whom to call.
    @ViewBuilder
    private func logging(_ day: Day) -> some View {
        if isViewOnly { viewOnlyLine } else { quickLog(day) }
        if isNewHere { EmergenciesLine(baby: baby, now: now, name: day.facts.children.count > 1 ? baby.displayName : nil) }
    }

    private func whileOff(_ day: Day) -> some View {
        WhileYouWereOff(facts: day.facts, entries: Array(entries), questions: Array(day.questions.values), unit: unit) { asked = $0 }
    }

    private var viewOnlyLine: some View {
        Text("You can only view this log.")
            .font(.mina(.footnote)).foregroundStyle(MinaTheme.textSecondary).padding(.horizontal, 4)
    }

    private func quickLog(_ day: Day) -> some View {
        VStack(spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: dynamicTypeSize.isAccessibilitySize ? 1 : 2), spacing: 10) {
                ForEach(day.facts.layout.buttons) { quickButton($0, day) }
            }
            Menu {
                ForEach(day.facts.layout.menu) { kind in
                    Button(kind.title, systemImage: kind.symbol) {
                        switch kind {
                        case .bath: log(EntryDraft(kind: .bath), as: "Bath logged")
                        case .bottle: sheet = .bottle
                        case .nursing: sheet = .nursing
                        default: sheet = .extra(kind)
                        }
                    }
                }
            } label: {
                Label(day.facts.layout.menuTitle, systemImage: "plus.circle").pillLabel()
            }
            .accessibilityIdentifier("quick-log-more")
        }
    }

    /// What a button is for, until something is logged. Then only what is news: "Last 4 oz".
    private func hint(_ text: String) -> String? { entries.isEmpty ? text : nil }

    @ViewBuilder
    private func quickButton(_ kind: EntryKind, _ day: Day) -> some View {
        switch kind {
        case .bottle:
            QuickButton(title: "Bottle", subtitle: day.hasBottle ? "Last \(unit.format(ml: day.facts.bottleML))" : hint("How much and when"), symbol: EntryKind.bottle.symbol, color: MinaTheme.bottle) {
                sheet = .bottle
            }
        case .nursing:
            if let nursing = day.nursing {
                QuickButton(title: "Done nursing", subtitle: nil, symbol: "heart.fill", color: MinaTheme.nursing) {
                    once { endNursing(nursing) }
                }
            } else {
                QuickButton(title: "Nurse", subtitle: Prefs.lastNursingSide == nil ? hint("Left or right") : "Start on the \(Prefs.suggestedNursingSide.title.lowercased())", symbol: EntryKind.nursing.symbol, color: MinaTheme.nursing) {
                    sheet = .nursing
                }
            }
        case .diaper:
            Menu {
                ForEach(DiaperKind.allCases) { kind in
                    Button(kind.title) { logDiaper(kind) }
                }
            } label: {
                QuickButtonLabel(title: "Diaper", subtitle: hint("Wet or dirty"), symbol: EntryKind.diaper.symbol, color: MinaTheme.diaper)
            }
            .accessibilityInputLabels(["Diaper"])
            .accessibilityIdentifier("quick-log-diaper")
        case .sleep:
            if let sleeping = day.sleeping {
                QuickButton(title: "Woke up", subtitle: nil, symbol: "sun.max.fill", color: MinaTheme.sleep) {
                    once { endSleep(sleeping) }
                }
            } else {
                QuickButton(title: "Sleep", subtitle: hint("Start a nap now"), symbol: EntryKind.sleep.symbol, color: MinaTheme.sleep) {
                    once { log(EntryDraft(kind: .sleep), as: "Sleep started") }
                }
            }
        case .pumping:
            QuickButton(title: "Pump", subtitle: TodayLog.pumped(day.summary.pumpedML, stash: day.facts.stashML, unit: unit) ?? hint("Amount and side"), symbol: EntryKind.pumping.symbol, color: MinaTheme.nursing) {
                sheet = .extra(.pumping)
            }
        case .note:
            QuickButton(title: "Note", subtitle: hint("Anything worth remembering"), symbol: EntryKind.note.symbol, color: MinaTheme.note) {
                sheet = .note
            }
        default:
            QuickButton(title: kind == .solid ? "Food" : kind.title, subtitle: hint(kind == .solid ? "What she ate" : kind == .medicine ? "Name and dose" : "What you measured"), symbol: kind.symbol, color: kind.color) {
                sheet = .extra(kind)
            }
        }
    }

    private func timeline(_ day: Day) -> some View {
        let groups = day.sections, current = question(day)
        let questions = day.questions.filter { $0.value.isUrgent || current == .loggedTwice($0.value.id) }
        return VStack(alignment: .leading, spacing: 18) {
            TimesHereLine(baby: baby, entries: Array(entries), now: now)
            if groups.isEmpty {
                let isNew = day.facts.isNew
                VStack(spacing: 6) {
                    Text(isNew ? "Nothing logged yet" : "Nothing logged today or yesterday")
                        .font(.mina(.headline))
                    Text(!isNew ? "Everything from before is in Calendar." : isViewOnly || isShared ? "What is logged comes up here." : "To log together, share this with your partner in Settings.")
                        .font(.mina(.subheadline))
                        .foregroundStyle(MinaTheme.textMuted)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            }
            ForEach(groups, id: \.day) { date, dayEntries, summary in
                VStack(alignment: .leading, spacing: 8) {
                    // The recap sits beside the day; once text is large it goes underneath.
                    let title = Text(Format.dayTitle(date, now: now)).font(.mina(.headline)).accessibilityAddTraits(.isHeader)
                    let recap = recapText(TodayLog.recap(summary, isToday: Calendar.current.isDate(date, inSameDayAs: now), unit: unit))
                    if dynamicTypeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 2) { title; recap }.padding(.horizontal, 4)
                    } else {
                        HStack(alignment: .firstTextBaseline) { title; Spacer(); recap.multilineTextAlignment(.trailing) }.padding(.horizontal, 4)
                    }
                    EntryList(entries: dayEntries, unit: unit, facts: day.facts, onEdit: { editing = $0 },
                              onDelete: day.facts.isViewOnly ? nil : delete,
                              questions: questions, onAsk: { asked = $0 })
                }
            }
        }
    }

    @ViewBuilder
    private func recapText(_ line: String) -> some View {
        if !line.isEmpty { Text(line).font(.mina(.caption)).foregroundStyle(MinaTheme.textMuted).accessibilityLabel(Spoken.text(line)) }
    }

    /// One quiet line under the goals: below two days of entries nobody
    /// would see it. Not there at all while anything needs her parents.
    @ViewBuilder
    private func idea(_ day: Day) -> some View {
        let isAlarmWaiting = FeedAlarm.unansweredDismissal(lastFeed: day.lastFeed?.startedAt) != nil
            || FeedAlarmSlot.known.contains { $0 != baby.id?.uuidString && FeedAlarmSlot(babyID: $0).dismissedAt != nil }
        // The next feed isn't shown while she sleeps past it.
        if day.concern == nil, DailyIdea.hasRoom(isAlarmWaiting: isAlarmWaiting, feedDue: day.sleeping == nil ? day.feedPrediction?.expectedAt : nil,
                             goals: day.goals, entries: Array(entries), now: now) {
            DailyIdeaLine(baby: baby, now: now, children: day.facts.children) {
                offerUndo("Idea of the day turned off") { Prefs.defaults.set(true, forKey: DailyIdea.onKey) }
            }
        }
    }

    private func duplicateSheet(_ question: DuplicateQuestion) -> some View {
        DuplicateSheet(question: question, unit: unit, now: now,
                       onSame: { try keepFirst(question) },
                       onBoth: { bothHappened = DuplicateQuestion.remembering(question.id, in: bothHappened) })
            .minaSheet()
    }

    // MARK: Text

    private func feedDetail(_ summary: DaySummary) -> String { summary.feedDetail(unit: unit) }

    /// "On the left" while one side is running; the split once she's switched.
    private func nursingSideText(_ entry: LogEntry) -> String {
        let segments = (entry.label ?? "").split(separator: "|")
        if let last = segments.last, let side = NursingSide(rawValue: String(last.split(separator: ":").first ?? "")) {
            return segments.count > 1 ? "Now on the \(side.title.lowercased()) · switched \(segments.count - 1)×" : "On the \(side.title.lowercased())"
        }
        return entry.side.map { "On the \($0.title.lowercased())" } ?? ""
    }

    // MARK: Actions

    private func resumeAlerts() {
        Quiet.resume()
        quietTick &+= 1
        Announce.say("Alerts are back on", after: Announce.afterASheet)
    }

    // Actions stamp the moment of the tap, not `now`: that is the last time the
    // screen was drawn, up to a minute ago.

    /// Sleep and Woke up (and Nurse and Done, and I'm on and Hand off) trade
    /// places as soon as one is tapped, so the second half of a double tap would
    /// land on the opposite button and stop the timer it just started. A row that
    /// goes away with its button has the next row's in its place.
    private func once(_ action: () -> Void) {
        guard Date.now.timeIntervalSince(lastTap) > 0.8 else { return }
        lastTap = .now
        action()
    }

    private func log(_ draft: EntryDraft, as message: String) {
        attempt {
            let entry = try Logbook.shared.add(draft, to: baby, in: context), logged = LoggedEntry(entry)
            offerUndo(message, entry) { try Logbook.shared.takeBack(logged, in: context) }
        }
    }

    private func logDiaper(_ kind: DiaperKind) {
        var draft = EntryDraft(kind: .diaper)
        draft.diaper = kind
        log(draft, as: "\(kind.title) diaper logged")
    }

    private func switchSide(_ entry: LogEntry) {
        attempt {
            try Logbook.shared.switchNursingSide(entry, in: context)
            // The button is the same on either side, and the side is in the row above it.
            Announce.say(nursingSideText(entry).components(separatedBy: " · ")[0], after: Announce.afterATap)
        }
    }

    private func endNursing(_ entry: LogEntry) {
        var stopped = StoppedTimers(.nursing, for: baby, in: context)
        attempt {
            try Logbook.shared.endNursing(entry, in: context)
            stopped.noteEnds()
            show(.nursingStopped(entry) { [stopped] in try Logbook.shared.resume(stopped, for: baby, in: context) })
        }
    }

    /// The timer was started by mistake.
    private func takeOut(_ entry: LogEntry, _ logged: LoggedEntry) {
        let deleted = DeletedEntry(entry)
        attempt {
            try Logbook.shared.takeBack(logged, in: context)
            offerUndo("Nursing deleted") { try Logbook.shared.restore(deleted, to: baby, in: context) }
        }
    }

    private func endSleep(_ shown: LogEntry) {
        var stopped = StoppedTimers(.sleep, for: baby, in: context)
        attempt {
            let sleep = try Logbook.shared.endSleep(for: baby, in: context) ?? shown
            stopped.noteEnds()
            offerUndo("Woke up · slept \(Format.duration(sleep.duration() ?? 0))", sleep) { [stopped] in
                try Logbook.shared.resume(stopped, for: baby, in: context)
            }
        }
    }

    private func delete(_ entry: LogEntry) {
        let deleted = DeletedEntry(entry)
        attempt {
            try Logbook.shared.delete(entry, in: context)
            offerUndo("\(deleted.draft.kind.title) deleted") { try Logbook.shared.restore(deleted, to: baby, in: context) }
        }
    }

    /// "Same one". Throws back to the sheet, which stays open.
    private func keepFirst(_ question: DuplicateQuestion) throws {
        let kept = try Logbook.shared.keepFirst(of: question.pair, in: context)
        tapped &+= 1
        offerUndo("Your duplicate deleted") { try Logbook.shared.separate(kept, for: baby, in: context) }
    }

    /// Runs a change that can fail; `Logbook` takes a failed one back out.
    private func attempt(_ work: () throws -> Void) {
        do {
            try work()
            tapped &+= 1
        } catch { fail("Couldn't save", SaveTrouble.words(for: error)) }
    }

    private func fail(_ title: String, _ reason: String) {
        errorTitle = title
        error = reason
    }

    // MARK: Undo

    /// With the `entry` it logged or stopped, the bar offers to correct it as well.
    private func offerUndo(_ message: String, _ entry: LogEntry? = nil, _ undo: @escaping () throws -> Void) {
        show(UndoOffer(message: message, entry: entry, undo: undo))
    }

    private func undo(_ tapped: UndoOffer) {
        // A second tap while the bar slides away has nothing left to undo.
        guard undoOffer?.id == tapped.id else { return }
        let failure = tapped.run()
        show(failure?.again)
        if let failure { return fail("Couldn't undo", failure.reason) }
        self.tapped &+= 1
        Announce.say("Undone", after: Announce.afterATap)
    }

    private func show(_ offer: UndoOffer?) {
        withAnimation(reduceMotion ? nil : .snappy) { undoOffer = offer }
    }
}

// MARK: Pieces

/// The three Feeds / Diapers / Sleep tiles in a row, top-aligned so the big
/// numbers line up whatever the titles wrap to; a column once text is large.
struct StatTiles<Content: View>: View {
    var columns = 3
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 10) { content }
            } else if columns > 3 {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 10) { content }
            } else {
                HStack(alignment: .top, spacing: 10) { content }
            }
        }
        .buttonStyle(.plain)
    }
}

struct StatTile: View {
    let title: String
    let value: String
    let color: Color
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.mina(.caption, weight: .semibold))
                .foregroundStyle(color)
            Text(value)
                .font(.mina(.title, weight: .bold))
                .foregroundStyle(MinaTheme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(detail)
                .font(.mina(.caption2))
                .foregroundStyle(MinaTheme.textSecondary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .minaCard(padding: 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Spoken.tile(title: title, value: value, detail: detail))
    }
}

struct QuickButtonLabel: View {
    let title: String
    let subtitle: String?
    let symbol: String
    let color: Color
    /// Grows with the text, but not so far that the words beside it lose their room.
    @ScaledMetric(relativeTo: .headline) private var scaled = 46.0
    private var badge: CGFloat { min(scaled, 72) }
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(color.opacity(0.18))
                Image(systemName: symbol)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(color)
            }
            .frame(width: badge, height: badge)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.mina(.headline))
                    .foregroundStyle(MinaTheme.text)
                if let subtitle {
                    Text(subtitle)
                        .font(.mina(.caption))
                        .foregroundStyle(MinaTheme.textMuted)
                        // Two lines of its own may each need a second one in larger text.
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : subtitle.contains("\n") ? 4 : 2)
                        .minimumScaleFactor(0.9)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(MinaTheme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(MinaTheme.border, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Spoken.button(title, subtitle))
    }
}

struct QuickButton: View {
    let title: String
    let subtitle: String?
    let symbol: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            QuickButtonLabel(title: title, subtitle: subtitle, symbol: symbol, color: color)
        }
        .buttonStyle(.plain)
        // "Tap Bottle" to Voice Control, which would have it with "Last 4 ounces" after it.
        .accessibilityInputLabels([title])
        .accessibilityIdentifier("quick-log-" + title.lowercased().replacingOccurrences(of: " ", with: "-"))
    }
}

private extension View {
    func pillLabel() -> some View {
        self.font(.mina(.subheadline, weight: .semibold))
            .foregroundStyle(MinaTheme.textSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(MinaTheme.cardTint, in: Capsule())
            .contentShape(Capsule())
    }
}


/// Icon, text and a trailing control in a row of the status card. Once text
/// is large the control drops under the text, so neither gets squeezed into
/// a column of single words.
struct StatusRow<Content: View, Trailing: View>: View {
    let symbol: String
    let color: Color
    /// The prediction rows use a lighter icon.
    var small = false
    @ViewBuilder let content: Content
    @ViewBuilder let trailing: Trailing

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .title3) private var iconWidth = 32.0

    init(symbol: String, color: Color, small: Bool = false, @ViewBuilder content: () -> Content, @ViewBuilder trailing: () -> Trailing) {
        self.symbol = symbol
        self.color = color
        self.small = small
        self.content = content()
        self.trailing = trailing()
    }

    var body: some View {
        let icon = Image(systemName: symbol)
            .font(small ? .body : .title3)
            .foregroundStyle(color)
            .frame(width: iconWidth)
            .accessibilityHidden(true)
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) { icon; content; Spacer(minLength: 0) }
                if Trailing.self != EmptyView.self {
                    HStack(spacing: 10) { trailing }.padding(.leading, iconWidth + 12)
                }
            }
        } else {
            HStack(spacing: 12) { icon; content; Spacer(minLength: 8); trailing }
        }
    }
}

extension StatusRow where Trailing == EmptyView {
    init(symbol: String, color: Color, small: Bool = false, @ViewBuilder content: () -> Content) {
        self.init(symbol: symbol, color: color, small: small, content: content, trailing: { EmptyView() })
    }
}

/// A small progress ring coloured by the goal's kind and status.
struct GoalRing: View {
    let progress: Double
    let status: Goal.Status
    let kind: Goal.Kind
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .subheadline) private var size = 34.0

    private var color: Color {
        if status == .short { return MinaTheme.warning }
        switch kind {
        case .feeds, .feedGap, .volume: return MinaTheme.bottle
        case .wet: return MinaTheme.diaper
        case .dirty: return MinaTheme.diaperDirty
        case .sleep: return MinaTheme.sleep
        }
    }

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.18), lineWidth: 5)
            Circle().trim(from: 0, to: progress).stroke(color, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
            if status == .done { Image(systemName: "checkmark").font(.caption2.weight(.bold)).foregroundStyle(color) }
        }
        .frame(width: size, height: size)
        .animation(reduceMotion ? nil : .snappy, value: progress)
        .accessibilityHidden(true)
    }
}
