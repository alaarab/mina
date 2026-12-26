import CoreData
import SwiftUI

/// The month view: a dot-per-kind grid you can page back through two years, and
/// under it the totals and full timeline for whichever day is selected. The
/// fetch reaches a day either side of the month so an overnight sleep is clipped
/// into the day it belongs to rather than dropped.

// MARK: Grid math

/// Month grid math, kept pure so it can be tested.
enum MonthGrid {
    /// The day on screen by its numbers, not as the midnight it was picked at:
    /// after a flight west that is the evening of the day before.
    struct Day {
        private let parts: DateComponents

        init(_ date: Date, calendar: Calendar = .current) { parts = calendar.dateComponents([.era, .year, .month, .day], from: date) }

        func start(in calendar: Calendar = .current) -> Date { calendar.startOfDay(for: calendar.date(from: parts) ?? .now) }

        /// The same in every time zone. The date its month starts at isn't.
        var month: DateComponents { DateComponents(era: parts.era, year: parts.year, month: parts.month) }
    }

    /// 7-wide rows of days, nil for padding cells outside the month.
    static func cells(for month: Date, calendar: Calendar = .current) -> [Date?] {
        guard let interval = calendar.dateInterval(of: .month, for: month),
              let dayCount = calendar.range(of: .day, in: .month, for: month)?.count else { return [] }
        let firstWeekday = calendar.component(.weekday, from: interval.start)
        let leading = (firstWeekday - calendar.firstWeekday + 7) % 7
        var cells: [Date?] = Array(repeating: nil, count: leading)
        for offset in 0..<dayCount {
            // Where the clocks changed at midnight on the 1st, that day starts at 1 AM and the rest don't.
            cells.append(calendar.date(byAdding: .day, value: offset, to: interval.start).map(calendar.startOfDay(for:)))
        }
        while cells.count % 7 != 0 { cells.append(nil) }
        return cells
    }

    static func weekdaySymbols(calendar: Calendar = .current) -> [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let start = calendar.firstWeekday - 1
        return Array(symbols[start...] + symbols[..<start])
    }

    /// "Today", "Yesterday", "Wed, Sep 10", and "Wed, Sep 10, 2025" once that is another year.
    static func title(of day: Date, now: Date, calendar: Calendar = .current) -> String {
        let title = Format.dayTitle(day, now: now, calendar: calendar)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: now) ?? now
        if calendar.isDate(day, equalTo: now, toGranularity: .year) || calendar.isDate(day, inSameDayAs: yesterday) { return title }
        return title + ", " + day.formatted(.dateTime.year())
    }

    /// A day's totals, given the days on either side: the one before for the
    /// sleep that ran in from it, the one after to see that a sleep nobody ended
    /// was over by then.
    static func totals(of day: Date, byDay: [Date: [LogEntry]], now: Date, calendar: Calendar = .current) -> DaySummary {
        let nearby = (-1...1).flatMap { offset -> [LogEntry] in
            guard let other = calendar.date(byAdding: .day, value: offset, to: day) else { return [] }
            return byDay[calendar.startOfDay(for: other)] ?? []
        }
        return DaySummary(entries: nearby, day: day, now: now, calendar: calendar)
    }

    /// The day as its dots and totals show it: with the sleep that ran in from
    /// the evening before, and the notes, meals and milestones it doesn't total.
    static func spoken(_ day: Date, byDay: [Date: [LogEntry]], now: Date) -> String {
        let summary = MonthGrid.totals(of: day, byDay: byDay, now: now)
        let isToday = Calendar.current.isDate(day, inSameDayAs: now)
        let others = (byDay[day] ?? []).filter { $0.kind.isOnlyDotted || ($0.kind == .sleep && summary.sleepSeconds == 0) }.count
        guard others > 0 else { return Spoken.day(day, summary: summary, isToday: isToday) }
        if summary.feeds + summary.diapers > 0 || summary.sleepSeconds > 0 {
            return Spoken.sentence([Spoken.day(day, summary: summary, isToday: isToday), Format.count(others, "other entry", "other entries")])
        }
        return Spoken.sentence([day.formatted(.dateTime.month(.wide).day()), isToday ? "today" : nil, Format.count(others, "entry", "entries")])
    }

    /// The three totals in words. None logged is not none: a day on which nobody wrote a
    /// diaper down was "0 wet · 0 dirty" here, and "no diapers logged" in Trends.
    static func words(_ summary: DaySummary, unit: VolumeUnit) -> (feeds: String, diapers: String, sleep: String) {
        (summary.feeds > 0 ? Format.count(summary.feeds, "feed") + (summary.bottleML > 0 ? " · \(unit.format(ml: summary.bottleML))" : "") : "no feeds logged",
         summary.diapers > 0 ? "\(summary.wet) wet · \(summary.dirty) dirty" : "no diapers logged",
         summary.sleepSeconds > 0 ? Format.duration(summary.sleepSeconds) : "no sleep logged")
    }

    /// Under the totals of a day that has no entries of its own. Its sleep can
    /// still be hours, from a night that began the evening before.
    static func emptyDay(_ day: Date, sleepSeconds: TimeInterval, canLog: Bool = true, now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return "Nothing logged yet today." + (canLog ? " Her first feed goes in from the Today tab." : "") }
        if day > now { return "That day hasn't come yet." }
        return sleepSeconds > 0 ? "Only the sleep that began the evening before." : "Nothing was logged this day."
    }
}

// MARK: Screen

struct CalendarView: View {
    @ObservedObject var baby: Baby

    @FetchRequest(fetchRequest: Baby.request(), animation: .default) private var babies: FetchedResults<Baby>
    @State private var shown = MonthGrid.Day(.now)
    @State private var showingHistory = DebugLaunch.argument("-open") == "history"
    @State private var showingMoments = DebugLaunch.argument("-open") == "moments"
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The arrow just tapped, by the months it moves. A new month is a new section,
    /// and VoiceOver lost its place in the old one.
    @AccessibilityFocusState private var arrow: Int?

    private var calendar: Calendar { .current }
    private var selected: Date { shown.start(in: calendar) }
    private var month: Date { calendar.dateInterval(of: .month, for: selected)?.start ?? selected }

    var body: some View {
        NavigationStack {
            UndoableDeletes(baby: baby) { delete in
                ScrollView {
                    // Like Today, redrawn every minute: this tab stays open for
                    // days, and yesterday would still be called today.
                    TimelineView(.everyMinute) { timeline in
                        MonthSection(baby: baby, month: month, selected: Binding(get: { selected }, set: { shown = MonthGrid.Day($0) }), now: timeline.date,
                                     sideBySide: sizeClass == .regular, onDelete: delete) { monthHeader(now: timeline.date) }
                            // By its numbers: going by the date, landing in another time
                            // zone closed the editor with the note being typed in it.
                            .id(shown.month)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                    .readableWidth(1100)
                }
            }
            .minaCanvas()
            .navigationTitle(baby.title("Calendar", of: babies.count))
            .navigationDestination(isPresented: $showingHistory) { HistoryView(baby: baby) }
            .navigationDestination(isPresented: $showingMoments) { MomentsView(baby: baby) }
            .onAppear {
                if let back = DebugLaunch.argument("-months-back").flatMap(Int.init), back > 0 { shift(-back) }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink { HistoryView(baby: baby) } label: { Label("History", systemImage: "magnifyingglass") }
                }
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink { MomentsView(baby: baby) } label: { Label("Moments", systemImage: "photo") }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Today") { jumpToToday() }
                        .font(.mina(.subheadline, weight: .semibold))
                }
            }
        }
    }

    // MARK: Subviews

    private func monthHeader(now: Date) -> some View {
        HStack {
            Button { shift(-1) } label: {
                Image(systemName: "chevron.left").font(.callout.weight(.semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Previous month")
            .accessibilityFocused($arrow, equals: -1)
            Spacer()
            Menu {
                ForEach(recentMonths(now: now), id: \.self) { candidate in
                    Button(candidate.formatted(.dateTime.month(.wide).year())) {
                        withAnimation(reduceMotion ? nil : .snappy) { show(candidate) }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(month.formatted(.dateTime.month(.wide).year()))
                        .font(.mina(.title3, weight: .bold))
                        .foregroundStyle(MinaTheme.text)
                        // At the largest text "September" alone is wider than the room between the arrows.
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                    Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(MinaTheme.textMuted).accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityHint("Jumps to another month")
            Spacer()
            Button { shift(1) } label: {
                Image(systemName: "chevron.right").font(.callout.weight(.semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Next month")
            .accessibilityFocused($arrow, equals: 1)
            .disabled(calendar.compare(month, to: now, toGranularity: .month) != .orderedAscending)
        }
        .padding(.top, 4)
    }

    // MARK: Actions

    /// This month and the 23 before it, newest first.
    private func recentMonths(now: Date) -> [Date] {
        let start = calendar.dateInterval(of: .month, for: now)?.start ?? now
        return (0..<24).compactMap { calendar.date(byAdding: .month, value: -$0, to: start) }
    }

    private func shift(_ months: Int) {
        guard let next = calendar.date(byAdding: .month, value: months, to: month) else { return }
        withAnimation(reduceMotion ? nil : .snappy) { show(next) }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(Announce.afterATap))
            arrow = months
        }
    }

    /// Lands on today in the month that has it, and on the first in any other.
    private func show(_ next: Date) {
        let isThisMonth = calendar.isDate(next, equalTo: .now, toGranularity: .month)
        shown = MonthGrid.Day(isThisMonth ? .now : calendar.dateInterval(of: .month, for: next)?.start ?? next)
        Announce.say(next.formatted(.dateTime.month(.wide).year()), after: Announce.afterASheet)
    }

    private func jumpToToday() {
        withAnimation(reduceMotion ? nil : .snappy) { shown = MonthGrid.Day(.now) }
        Announce.say(Date.now.formatted(.dateTime.month(.wide).day().year()), after: Announce.afterATap)
    }
}

// MARK: One month

private struct MonthSection<Header: View>: View {
    @ObservedObject var baby: Baby
    let month: Date
    @Binding var selected: Date
    let now: Date
    /// iPad: the month grid on the left and the selected day beside it.
    let sideBySide: Bool
    let onDelete: ((LogEntry) -> Void)?
    let header: Header

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.managedObjectContext) private var context
    @StoredVolumeUnit private var unit
    @FetchRequest private var entries: FetchedResults<LogEntry>
    @StateObject private var lookups = TodayLookups()
    @State private var editing: LogEntry?

    private var calendar: Calendar { .current }

    init(baby: Baby, month: Date, selected: Binding<Date>, now: Date, sideBySide: Bool, onDelete: ((LogEntry) -> Void)?, @ViewBuilder header: () -> Header) {
        _baby = ObservedObject(wrappedValue: baby)
        self.month = month
        _selected = selected
        self.now = now
        self.sideBySide = sideBySide
        self.onDelete = onDelete
        self.header = header()
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .day, value: -1, to: month) ?? month
        let next = calendar.date(byAdding: .month, value: 1, to: month) ?? month
        let end = calendar.date(byAdding: .day, value: 1, to: next) ?? next
        _entries = FetchRequest(fetchRequest: LogEntry.request(for: baby, from: start, to: end), animation: .default)
    }

    var body: some View {
        let byDay = DayGrouping.byDay(entries, calendar: calendar)
        Group {
            if sideBySide {
                HStack(alignment: .top, spacing: 20) {
                    VStack(spacing: 16) {
                        header
                        grid(byDay: byDay, now: now)
                    }
                    .frame(maxWidth: .infinity)
                    dayDetail(byDay: byDay, now: now)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                }
            } else {
                VStack(spacing: 16) {
                    header
                    grid(byDay: byDay, now: now)
                    dayDetail(byDay: byDay, now: now)
                }
            }
        }
        .entryEditor($editing)
    }

    private func grid(byDay: [Date: [LogEntry]], now: Date) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)
        let today = calendar.startOfDay(for: now)
        return LazyVGrid(columns: columns, spacing: 4) {
            // Weekday letters repeat (S, T), so the position is the identity.
            ForEach(Array(MonthGrid.weekdaySymbols().enumerated()), id: \.offset) { _, symbol in
                Text(symbol)
                    .font(.mina(.caption2, weight: .semibold))
                    .foregroundStyle(MinaTheme.textMuted)
                    .frame(minHeight: 20)
                    .accessibilityHidden(true)
            }
            ForEach(Array(MonthGrid.cells(for: month).enumerated()), id: \.offset) { _, day in
                if let day {
                    let dayEntries = byDay[day] ?? []
                    Button { withAnimation(reduceMotion ? nil : .snappy) { selected = day } } label: {
                        DayCell(day: day, entries: dayEntries, isSelected: day == selected, isToday: day == today, isFuture: day > today)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(MonthGrid.spoken(day, byDay: byDay, now: now))
                    .accessibilityInputLabels(Spoken.names(of: day))
                    .accessibilityAddTraits(day == selected ? .isSelected : [])
                } else {
                    Color.clear.frame(height: 54)
                }
            }
        }
        .minaCard(padding: 10)
    }

    private func dayDetail(byDay: [Date: [LogEntry]], now: Date) -> some View {
        let dayEntries = byDay[selected] ?? []
        let summary = MonthGrid.totals(of: selected, byDay: byDay, now: now), words = MonthGrid.words(summary, unit: unit)
        let sorted = dayEntries.sorted { ($0.startedAt ?? .distantPast) > ($1.startedAt ?? .distantPast) }
        return VStack(alignment: .leading, spacing: 10) {
            Text(MonthGrid.title(of: selected, now: now))
                .font(.mina(.headline))
                .padding(.horizontal, 4)
                .accessibilityAddTraits(.isHeader)
            StatTiles {
                SummaryPill(title: "Feeds", symbol: EntryKind.bottle.symbol, color: MinaTheme.bottle, text: words.feeds)
                SummaryPill(title: "Diapers", symbol: EntryKind.diaper.symbol, color: MinaTheme.diaper, text: words.diapers)
                SummaryPill(title: "Sleep", symbol: EntryKind.sleep.symbol, color: MinaTheme.sleep, text: words.sleep)
            }
            if sorted.isEmpty {
                Text(MonthGrid.emptyDay(selected, sleepSeconds: summary.sleepSeconds, canLog: onDelete != nil, now: now))
                    .font(.mina(.subheadline))
                    .foregroundStyle(MinaTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                    .minaCard()
            } else {
                EntryList(entries: sorted, unit: unit, facts: lookups.facts(for: baby, now: now, in: context), onEdit: { editing = $0 }, onDelete: onDelete)
            }
        }
    }
}

// MARK: Pieces

private extension EntryKind {
    /// Everything without a dot color or a total of its own: notes, growth, visits, milestones, meals.
    var isOnlyDotted: Bool { !isFeed && self != .diaper && self != .sleep }
}

private struct DayCell: View {
    let day: Date
    let entries: [LogEntry]
    let isSelected: Bool
    let isToday: Bool
    let isFuture: Bool
    @Environment(\.accessibilityDifferentiateWithoutColor) private var withoutColor
    /// Grows with the text but stays inside a seventh of the grid.
    @ScaledMetric(relativeTo: .callout) private var scaledCircle = 34.0
    private var circle: CGFloat { min(scaledCircle, 44) }

    private var kinds: [(symbol: String, color: Color)] {
        var kinds: [(symbol: String, color: Color)] = []
        if entries.contains(where: { $0.kind.isFeed }) { kinds.append((EntryKind.bottle.symbol, MinaTheme.bottle)) }
        if entries.contains(where: { $0.kind == .diaper }) { kinds.append((EntryKind.diaper.symbol, MinaTheme.diaper)) }
        if entries.contains(where: { $0.kind == .sleep }) { kinds.append((EntryKind.sleep.symbol, MinaTheme.sleep)) }
        if entries.contains(where: \.kind.isOnlyDotted) { kinds.append((EntryKind.note.symbol, MinaTheme.note)) }
        return kinds
    }

    var body: some View {
        VStack(spacing: 4) {
            Text("\(Calendar.current.component(.day, from: day))")
                .font(.mina(.callout, weight: isSelected || isToday ? .bold : .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(isSelected ? MinaTheme.onFill : (isFuture ? MinaTheme.textMuted : MinaTheme.text))
                .frame(width: circle, height: circle)
                .background(isSelected ? MinaTheme.accent : .clear, in: Circle())
                .overlay(Circle().strokeBorder(isToday && !isSelected ? MinaTheme.accent : .clear, lineWidth: 1.5))
            HStack(spacing: withoutColor ? 1 : 3) {
                ForEach(Array(kinds.enumerated()), id: \.offset) { _, kind in
                    if withoutColor {
                        // The symbols of the totals below, small enough for four side by side.
                        Image(systemName: kind.symbol).resizable().scaledToFit().foregroundStyle(MinaTheme.textSecondary).frame(width: 8, height: 8)
                    } else {
                        Circle().fill(kind.color).frame(width: 5, height: 5)
                    }
                }
            }
            .frame(height: withoutColor ? 8 : 6)
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 54)
        .contentShape(Rectangle())
    }
}

private struct SummaryPill: View {
    let title: String
    let symbol: String
    let color: Color
    let text: String

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(color).accessibilityHidden(true)
            Text(text)
                .font(.mina(.caption2, weight: .medium))
                .foregroundStyle(MinaTheme.textSecondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
        .background(MinaTheme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(MinaTheme.border, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Spoken.sentence([title, text]))
    }
}
