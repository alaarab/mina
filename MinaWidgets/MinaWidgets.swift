import AppIntents
import CoreData
import SwiftUI
import WidgetKit

extension PersistenceController {
    /// Nothing tells a widget's process that the phone has been unlocked for the
    /// first time since a restart, so it tries again each time it draws.
    func openForWidget() {
        guard loadError != nil else { return }
        if Thread.isMainThread { openMissingStores() } else { DispatchQueue.main.sync { openMissingStores() } }
    }
}

/// Everything a widget shows at one moment of its timeline.
struct MinaSnapshot {
    var babyName = "Mina"
    var name: String?          // set only with more than one baby
    var tapBaby: String?       // see `babyToCarry`
    /// Said in place of the log: there is none to show, or the last tap wasn't saved.
    var notice: String?
    var lastFeedAt: Date?
    var lastFeedTitle = ""
    var feeds = 0
    var bottleML = 0.0
    var wet = 0
    var dirty = 0
    var diapers = 0
    var sleepingSince: Date?
    var sleepSeconds = 0.0
    var lastBottleML = Prefs.lastBottleML
    var unit = Prefs.unit
    var hasBaby = false
    var goalLine = ""          // "5/8 feeds · 4/6 wet · 9h/15h"
    var viewOnly = false       // see `ViewOnlyLog`
    /// In place of the totals, on a widget iOS hasn't redrawn for hours: they can be yesterday's.
    var notSince: String?

    /// The log read once, then summed up for each date, so an entry drawn after
    /// midnight counts the new day and a running nap keeps adding up.
    static func load(at dates: [Date]) -> [MinaEntry] {
        guard let first = dates.first else { return [] }
        PersistenceController.shared.openForWidget()
        let context = PersistenceController.shared.container.viewContext
        return context.performAndWait {
            context.refreshAllObjects()
            let knowsWhichBaby = Logbook.shared.knowsWhichBaby(in: context)
            guard let baby = Logbook.shared.currentBaby(in: context), knowsWhichBaby else {
                var snapshot = MinaSnapshot()
                snapshot.notice = WidgetTimeline.notice(logOpened: PersistenceController.shared.loadError == nil && knowsWhichBaby)
                return [MinaEntry(date: first, snapshot: snapshot)]
            }
            let name = Logbook.shared.shortNameToShow(for: baby, in: context)
            let tapBaby = Logbook.shared.babyToCarry(baby, in: context)
            let bottle = Logbook.shared.bottleML(for: baby, now: first, in: context)
            let feed = Logbook.shared.lastFeed(for: baby, now: first, in: context)
            let sleepingSince = Logbook.shared.ongoingSleep(for: baby, in: context)?.startedAt
            let dates = WidgetTimeline.dates(dates, asleepSince: sleepingSince)
            let weight = Logbook.shared.latestWeight(for: baby, in: context)
            let custom = Logbook.shared.goals(setFor: baby, in: context)
            // Two days back, for whether she mostly nurses: asked once, it was yesterday's answer after midnight.
            let start = Calendar.current.date(byAdding: .day, value: -2, to: Calendar.current.startOfDay(for: first)) ?? first
            let entries = Logbook.shared.entries(for: baby, from: start, in: context)
            let feedTitles = feed?.surfaceTitles(unit: Prefs.unit, at: dates)
            let logsDiapers = WidgetTimeline.logsDiapers(at: dates) { Logbook.shared.logsDiapers(for: baby, now: $0, in: context) }
            return dates.enumerated().map { index, date in
                var snapshot = MinaSnapshot()
                snapshot.hasBaby = true
                snapshot.babyName = baby.displayName
                snapshot.name = name
                snapshot.tapBaby = tapBaby
                snapshot.lastBottleML = bottle
                snapshot.viewOnly = ViewOnlyLog.isShown(baby)
                snapshot.notSince = WidgetTimeline.notSince(first, at: date)
                snapshot.notice = WidgetTap.problem(at: date)?.text
                snapshot.lastFeedAt = feed?.startedAt
                snapshot.lastFeedTitle = feedTitles?[index] ?? ""
                let summary = DaySummary(entries: entries, day: date, now: date)
                snapshot.feeds = summary.feeds
                snapshot.bottleML = summary.bottleML
                snapshot.wet = summary.wet
                snapshot.dirty = summary.dirty
                snapshot.diapers = summary.diapers
                snapshot.sleepSeconds = summary.sleepSeconds
                snapshot.sleepingSince = Logbook.isForgotten(sleepingSince, at: date) ? nil : sleepingSince
                let goals = Goals.evaluate(summary: summary, lastFeed: snapshot.lastFeedAt, stage: baby.guideStage(on: date), ageDays: baby.ageDays(on: date), weightGrams: weight?.grams, weighedAt: weight?.at, birth: weight?.birth, nurses: Logbook.mostlyNurses(entries, now: date), logsDiapers: logsDiapers[index], custom: custom, now: date)
                snapshot.goalLine = goals.filter { $0.kind != .feedGap && $0.kind != .dirty && !$0.noneLogged && !($0.nursedToo && $0.value == 0) }.map { g -> String in
                    switch g.kind {
                    case .sleep: return "\(Format.sleepProgress(g.value * 3600))/\(VolumeUnit.trim(g.target))h"
                    case .volume:
                        let shown = Goals.milk(g.value, of: g.target, unit: Prefs.unit)
                        return g.nursedToo ? "\(shown.had) \(g.unit)" : "\(shown.had)/\(shown.target) \(g.unit)"
                    default: return "\(Int(g.value))/\(Int(g.target)) \(g.unit)"
                    }
                }.joined(separator: " · ")
                return MinaEntry(date: date, snapshot: snapshot)
            }
        }
    }
}

struct MinaEntry: TimelineEntry {
    let date: Date
    let snapshot: MinaSnapshot
}

struct MinaProvider: TimelineProvider {
    /// Stand-in numbers only. The widget gallery, the placeholder that shows
    /// while a timeline loads, and any snapshot the system takes for a preview
    /// all come through here, and none of them may show a real entry.
    func placeholder(in context: Context) -> MinaEntry {
        var snapshot = MinaSnapshot()
        snapshot.hasBaby = true
        snapshot.lastFeedAt = Date.now.addingTimeInterval(-80 * 60)
        snapshot.lastFeedTitle = "Bottle · 4 oz"
        snapshot.feeds = 5; snapshot.bottleML = 18 * VolumeUnit.millilitersPerOunce; snapshot.wet = 4; snapshot.dirty = 2; snapshot.diapers = 6
        snapshot.sleepSeconds = 4 * 3600
        return MinaEntry(date: .now, snapshot: snapshot)
    }

    func getSnapshot(in context: Context, completion: @escaping (MinaEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : MinaSnapshot.load(at: [.now])[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MinaEntry>) -> Void) {
        let now = Date.now
        let entries = MinaSnapshot.load(at: WidgetTimeline.dates(from: now, also: WidgetTap.problem(at: now)?.until) + [WidgetTimeline.late(from: now)])
        let hasLog = entries.contains { $0.snapshot.hasBaby }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(hasLog ? WidgetTimeline.length : WidgetTimeline.retryAfter))))
    }
}

// MARK: - Views

/// The two lines every widget is built from, worded once. Lengths and clock
/// times are drawn by the system, so they keep running between redraws and
/// follow the phone into another time zone.
private extension MinaSnapshot {
    /// "Fed 1 hr, 20 min ago", "Olivia · Asleep 45 min", or why there is neither.
    var headline: Text { headline(name) }

    func headline(_ name: String?) -> Text {
        if let notice { return Text(notice) }
        if let since = sleepingSince { return Text(ControlState.named("Asleep ", name)) + Text(since, style: .relative) }
        if let at = lastFeedAt { return Text(ControlState.named("Fed ", name)) + Text(at, style: .relative) + Text(" ago") }
        return Text(ControlState.named("No feeds yet", name))
    }

    /// "8 feeds" for a day of nursing, as in the app: "8 feeds · 0 oz" was a day without milk.
    var fed: String { Format.count(feeds, "feed") + (bottleML > 0 ? " · \(unit.format(ml: bottleML))" : "") }

    /// The last feed. While she sleeps the headline doesn't say when that was,
    /// which is what a parent checks before the next one.
    var feedLine: Text? {
        guard let at = lastFeedAt else { return nil }
        guard sleepingSince != nil || notice != nil else { return Text(lastFeedTitle) }
        return Text("Fed at ") + Text(at, style: .time)
    }

    /// The day so far, what matters most first.
    var totals: [String] {
        goalLine.isEmpty ? [Format.count(feeds, "feed"), Format.count(diapers, "diaper"), Format.sleepTotal(sleepSeconds)] : goalLine.components(separatedBy: " · ")
    }

    var symbol: String { sleepingSince == nil ? "waterbottle.fill" : "moon.zzz.fill" }

    /// "Alexa · 45 min, 12 sec" for the one line above the clock, beside the symbol that says
    /// which. It is cut off at the end when it is too long, and that is where the time is.
    var shortHeadline: Text {
        if let notice { return Text(notice.prefix { $0 != "." }) }
        guard let at = sleepingSince ?? lastFeedAt else { return Text("No feeds yet") }
        return Text(name.map { "\($0) · " } ?? "") + Text(at, style: .relative)
    }

    /// `feedLine`, and whose it is.
    var namedFeedLine: Text? {
        guard let name else { return feedLine }
        return feedLine.map { Text(ControlState.named("", name)) + $0 } ?? Text(name)
    }
}

extension View {
    /// One line that shrinks before it is cut off: a widget can't grow.
    func fitted(lines: Int? = 1, to least: CGFloat = 0.6) -> some View { modifier(Fitted(lines: lines, least: least)) }

    /// The phone's own text size where there is room for it. At the largest ones
    /// the totals, or the buttons, were pushed off the edge of a small iPhone's widget.
    func largestTextThatFits() -> some View {
        ViewThatFits(in: .vertical) {
            self
            dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            dynamicTypeSize(...DynamicTypeSize.xxLarge)
            dynamicTypeSize(...DynamicTypeSize.xLarge)
            dynamicTypeSize(...DynamicTypeSize.large)
        }
    }
}

/// Larger text shrinks to the same points as text of the default size does. At 0.6 for
/// all, what fitted there was cut off for a parent who needs it larger.
private struct Fitted: ViewModifier {
    let lines: Int?
    let least: CGFloat
    @ScaledMetric(relativeTo: .caption2) private var growth: CGFloat = 1

    func body(content: Content) -> some View {
        let scale = least / max(1, growth)
        content.lineLimit(lines).minimumScaleFactor(scale)
            #if DEBUG
            .background { CutOffCheck(words: content, scale: scale) }
            #endif
    }
}

#if DEBUG
/// What is too long for its place, for `-open widgets` to say.
struct CutOff: PreferenceKey {
    static let defaultValue: [String] = []
    static func reduce(value: inout [String], nextValue: () -> [String]) { value += nextValue() }
}

/// Lays the same words out again, unseen, with all the lines they want at the smallest
/// they may get. If that is taller than the place they got, iOS put an ellipsis there.
/// iOS sets small letters further apart: a line that shrinks from 11 points to 7 stays
/// 6% longer than its size says, one that starts at 17 stays 8% longer.
private struct CutOffCheck<Words: View>: View {
    let words: Words
    let scale: CGFloat

    var body: some View {
        GeometryReader { place in
            words.frame(width: place.size.width / scale * 0.92).fixedSize(horizontal: false, vertical: true).hidden()
                .background {
                    GeometryReader { wanted in
                        Color.clear.preference(key: CutOff.self, value: wanted.size.height * scale > place.size.height + 1 ? ["cut off"] : [])
                    }
                }
        }
    }
}
#endif

struct StatusWidgetView: View {
    let entry: MinaEntry
    /// Said only where no widget is drawn, on the Debug app's `-open widgets`.
    var size: WidgetFamily?
    @Environment(\.widgetFamily) private var family
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let snap = entry.snapshot
        switch size ?? family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    // The other widgets have her name. With twins this was a time, and nothing to say whose.
                    if let name = snap.name {
                        Text(name).font(.system(size: 9, weight: .semibold, design: .rounded)).fitted().accessibilityLabel(snap.babyName)
                    }
                    // On the icon, not the whole widget: a label isn't hidden with
                    // the time while the phone is locked.
                    Image(systemName: snap.symbol).font(.system(size: 13, weight: .semibold))
                        .accessibilityLabel(snap.sleepingSince == nil ? "Fed" : "Asleep")
                        .accessibilityHidden(snap.sleepingSince == nil && snap.lastFeedAt == nil)
                    if let since = snap.sleepingSince ?? snap.lastFeedAt {
                        Text(since, style: .timer).font(.system(size: 11, weight: .semibold, design: .rounded)).fitted().multilineTextAlignment(.center)
                    } else {
                        // VoiceOver read "Fed" and nothing else, for a log that can't be opened yet.
                        Text("—").font(.system(size: 11, weight: .semibold, design: .rounded)).accessibilityLabel(snap.notice ?? "No feeds yet")
                    }
                }
            }
            .accessibilityElement(children: .combine)
        case .accessoryInline:
            ViewThatFits(in: .horizontal) {
                Label { snap.headline } icon: { Image(systemName: snap.symbol) }
                Label { snap.shortHeadline } icon: { Image(systemName: snap.symbol) }
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                // Behind her name, the time was cut off.
                snap.headline(nil).font(.headline).fitted(lines: snap.notice == nil ? 1 : 2)
                if let feed = snap.namedFeedLine { feed.font(.subheadline).fitted() }
                if snap.hasBaby, snap.notice == nil {
                    if let notSince = snap.notSince { Text(notSince).font(.caption2).fitted() } else { TotalsThatFit(totals: snap.totals) }
                }
            }
            .largestTextThatFits()
        default:
            VStack(alignment: .leading, spacing: 1) {
                HStack {
                    Text(snap.babyName).font(.mina(.headline)).foregroundStyle(MinaTheme.text).fitted()
                    Spacer()
                    Image(systemName: snap.symbol)
                        .foregroundStyle(snap.sleepingSince == nil ? MinaTheme.bottle : MinaTheme.sleep)
                        .accessibilityHidden(true)
                }
                Spacer(minLength: 0)
                if let notice = snap.notice {
                    Text(notice).font(.mina(.subheadline, weight: .semibold)).foregroundStyle(MinaTheme.text).fitted(lines: nil, to: 0.7)
                } else if let since = snap.sleepingSince {
                    Text("Asleep").font(.mina(.caption, weight: .semibold)).foregroundStyle(MinaTheme.textSecondary).fitted()
                    Text(since, style: .relative).font(.mina(.title3, weight: .bold)).foregroundStyle(MinaTheme.text).fitted()
                } else if let at = snap.lastFeedAt {
                    Text("Fed").font(.mina(.caption, weight: .semibold)).foregroundStyle(MinaTheme.textSecondary).fitted()
                    (Text(at, style: .relative) + Text(" ago")).font(.mina(.title3, weight: .bold)).foregroundStyle(MinaTheme.text).fitted()
                } else {
                    Text("No feeds yet").font(.mina(.headline)).foregroundStyle(MinaTheme.text).fitted()
                }
                if let feed = snap.feedLine { feed.font(.mina(.caption2)).foregroundStyle(MinaTheme.textSecondary).fitted() }
                Spacer(minLength: 0)
                if let notSince = snap.notSince {
                    Text(notSince).font(.mina(.caption2)).foregroundStyle(MinaTheme.textSecondary).fitted(lines: 2)
                } else if snap.hasBaby, !textSize.isAccessibilitySize {
                    // With these it is full at the default text size, and stayed at that for
                    // a parent who can't read it. The time grows when they make room.
                    Text(snap.fed)
                        .font(.mina(.caption2)).foregroundStyle(MinaTheme.textMuted).fitted()
                    // "no sleep logged" made the line too long to read.
                    Text("\(snap.wet) wet · \(snap.dirty) dirty" + (snap.sleepSeconds > 0 ? " · \(Format.sleepTotal(snap.sleepSeconds))" : ""))
                        .font(.mina(.caption2)).foregroundStyle(MinaTheme.textMuted).fitted()
                }
            }
            .largestTextThatFits()
        }
    }
}

/// One line under the clock. At 7 points it had room for all of the totals, and nobody
/// could read them at night. So the last ones go: sleep, then diapers.
private struct TotalsThatFit: View {
    let totals: [String]
    @ScaledMetric(relativeTo: .caption2) private var least: CGFloat = 9

    var body: some View {
        ViewThatFits(in: .horizontal) {
            first(4).font(.caption2)
            first(4).font(.system(size: least))
            first(3).font(.caption2)
            first(3).font(.system(size: least))
            first(2).font(.caption2)
            first(2).font(.system(size: least))
            first(1).font(.caption2).fitted()
        }
    }

    private func first(_ count: Int) -> Text { Text(totals.prefix(count).joined(separator: " · ")) }
}

struct QuickLogWidgetView: View {
    let entry: MinaEntry

    var body: some View {
        let snap = entry.snapshot
        VStack(spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    // Why it wasn't saved is what stands below in place of the buttons.
                    (snap.viewOnly && snap.notice != nil ? snap.shortHeadline : snap.headline(nil))
                        .font(.mina(.headline)).foregroundStyle(MinaTheme.text).fitted()
                    // Before the time, her name made it the smallest line there is.
                    if let feed = snap.namedFeedLine { feed.font(.mina(.caption2)).foregroundStyle(MinaTheme.textSecondary).fitted() }
                }
                Spacer()
                if let notSince = snap.notSince {
                    Text(notSince).font(.mina(.caption2)).foregroundStyle(MinaTheme.textSecondary)
                        .fitted(lines: 2).multilineTextAlignment(.trailing)
                } else if snap.hasBaby {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(snap.fed).fitted()
                        Text("\(snap.wet) wet · \(snap.dirty) dirty").fitted()
                    }
                    .font(.mina(.caption2)).foregroundStyle(MinaTheme.textMuted)
                }
            }
            if snap.viewOnly {
                Text("You can only view this log.").font(.mina(.caption)).foregroundStyle(MinaTheme.textSecondary)
            } else if snap.hasBaby {
                HStack(spacing: 8) {
                    WidgetButton(intent: WidgetLogBottleIntent(baby: snap.tapBaby, milliliters: snap.lastBottleML), title: snap.unit.format(ml: snap.lastBottleML), spoken: "Log a bottle", symbol: "waterbottle.fill", color: MinaTheme.bottle)
                    WidgetButton(intent: WidgetLogPeeIntent(baby: snap.tapBaby), title: "Pee", symbol: "drop.fill", color: MinaTheme.diaper)
                    WidgetButton(intent: WidgetLogPoopIntent(baby: snap.tapBaby), title: "Poop", symbol: "drop.circle.fill", color: MinaTheme.diaperDirty)
                    WidgetButton(intent: WidgetToggleSleepIntent(asleep: snap.sleepingSince == nil, baby: snap.tapBaby), title: snap.sleepingSince == nil ? "Sleep" : "Awake",
                                 symbol: snap.sleepingSince == nil ? "moon.zzz.fill" : "sun.max.fill", color: MinaTheme.sleep)
                }
                // All as tall as the tallest wants to be. With half of the widget, and the lines
                // above with the other half, they made their own words smaller.
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .largestTextThatFits()
    }
}

private struct WidgetButton<Intent: AppIntent>: View {
    let intent: Intent
    let title: String
    /// VoiceOver says this before the title: "4 oz" alone doesn't tell what the
    /// button does. Keep the log out of it, a locked phone reads it too.
    var spoken = "Log"
    let symbol: String
    let color: Color

    var body: some View {
        Button(intent: intent) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.callout.weight(.semibold)).foregroundStyle(color).accessibilityLabel(spoken)
                // The colors are 2:1 to 3:1 on the card in light mode, too faint for words.
                Text(title).font(.mina(.caption2, weight: .semibold)).foregroundStyle(MinaTheme.text).fitted()
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Widgets

struct MinaStatusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MinaStatus", provider: MinaProvider()) { entry in
            StatusWidgetView(entry: entry)
                // iOS draws this on a locked phone, too, and shows what it says. Marked,
                // it is hidden there once a parent turns Lock Screen widgets off in
                // iOS Settings.
                .privacySensitive()
                .containerBackground(MinaTheme.card, for: .widget)
        }
        .configurationDisplayName("Last feed")
        .description("When she last ate, and today's totals.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct MinaQuickLogWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MinaQuickLog", provider: MinaProvider()) { entry in
            QuickLogWidgetView(entry: entry)
                .privacySensitive()
                .containerBackground(MinaTheme.card, for: .widget)
        }
        .configurationDisplayName("Quick log")
        .description("Log a bottle, pee, poop or sleep with one tap.")
        .supportedFamilies([.systemMedium])
    }
}
