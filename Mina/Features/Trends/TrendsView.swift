import Charts
import CoreData
import SwiftUI
import UIKit

/// Fourteen days of charts, a seven-day average, the growth entries, and the
/// one-page PDF those all fold into for the pediatrician. `TrendMath` turns the
/// fetched entries into a row per day; everything below it just draws.

// MARK: Day rows

/// One row per day for the charts and the report.
struct DayStat: Identifiable {
    let day: Date
    let summary: DaySummary
    let longestSleep: TimeInterval
    var id: Date { day }
}

enum TrendMath {
    static func stats(entries: [LogEntry], days: Int, now: Date = .now, calendar: Calendar = .current) -> [DayStat] {
        let today = calendar.startOfDay(for: now)
        return (0..<days).reversed().compactMap { offset -> DayStat? in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today),
                  let end = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
            let summary = DaySummary(entries: entries, day: day, now: now, calendar: calendar)
            let longest = entries
                .filter { $0.kind == .sleep && $0.endedAt != nil && ($0.startedAt ?? .distantPast) >= day && ($0.startedAt ?? .distantPast) < end }
                .map { $0.duration(now: now) ?? 0 }
                .max() ?? 0
            return DayStat(day: day, summary: summary, longestSleep: longest)
        }
    }

    static func average(_ values: [Double]) -> Double {
        values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
    }
}

// MARK: Screen

struct TrendsView: View {
    @ObservedObject var baby: Baby
    @StoredVolumeUnit private var unit
    @FetchRequest private var entries: FetchedResults<LogEntry>
    @Environment(\.managedObjectContext) private var context
    @State private var report: Report.Document?
    @State private var reportError: String?
    @State private var asking = false
    /// Charts grow with the text so the axis labels keep their room.
    @ScaledMetric(relativeTo: .body) private var chartHeight = 160.0
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private static let days = 14

    init(baby: Baby) {
        _baby = ObservedObject(wrappedValue: baby)
        let start = Calendar.current.date(byAdding: .day, value: -Self.days, to: Calendar.current.startOfDay(for: .now)) ?? .now
        _entries = FetchRequest(fetchRequest: LogEntry.request(for: baby, from: start), animation: .default)
    }

    var body: some View {
        let stats = TrendMath.stats(entries: Array(entries), days: Self.days)
        let week = Array(stats.suffix(7))
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    let logged = stats.filter { $0.summary.feeds + $0.summary.foods + $0.summary.diapers > 0 || $0.summary.sleepSeconds > 0 }.count
                    if logged < 7 {
                        Label(logged == 0 ? "Trends fill in as you log. Come back after a few days."
                              : "Trends fill in as the week goes. \(Format.count(logged, "day")) logged so far.", systemImage: "chart.bar")
                            .font(.mina(.footnote))
                            .foregroundStyle(MinaTheme.textSecondary)
                            .minaCard(padding: 12)
                    }
                    weekSummary(week)
                    if stats.contains(where: { $0.summary.foods > 0 }) || (baby.guideStage()?.startMonth ?? 0) >= 6 {
                        foodChart(stats)
                    }
                    feedChart(stats)
                    sleepChart(stats)
                    diaperChart(stats)
                    growthList
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .readableWidth(900)
            }
            .minaCanvas()
            .navigationTitle("Trends")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { asking = true } label: { Label("Ask", systemImage: "sparkles") }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        do {
                            let snapshot = try Report.snapshot(for: baby, in: context)
                            report = try Report.render(baby: baby, snapshot: snapshot, unit: unit)
                        } catch { reportError = error.localizedDescription }
                    } label: {
                        Label("Share report", systemImage: "square.and.arrow.up")
                    }
                }
            }
            .errorAlert($reportError)
            .sheet(item: $report) { document in
                ReportShare(document: document)
                    .onDisappear { try? FileManager.default.removeItem(at: document.url) }
            }
            .sheet(isPresented: $asking) {
                AskView(baby: baby, stats: stats, recent: entries.prefix(12).map { "\(($0.startedAt ?? .now).formatted(.dateTime.weekday(.abbreviated).hour().minute())): \($0.title(unit: unit))" }, unit: unit)
            }
        }
    }

    // MARK: Subviews

    private func weekSummary(_ week: [DayStat]) -> some View {
        let feeds = TrendMath.average(week.map { Double($0.summary.feeds) })
        let ml = TrendMath.average(week.map(\.summary.bottleML))
        let sleep = TrendMath.average(week.map(\.summary.sleepSeconds))
        let wet = TrendMath.average(week.map { Double($0.summary.wet) })
        let dirty = TrendMath.average(week.map { Double($0.summary.dirty) })
        let longest = week.map(\.longestSleep).max() ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            Text("Last 7 days, per day").font(.mina(.headline))
            StatTiles(columns: week.contains(where: { $0.summary.foods > 0 }) || (baby.guideStage()?.startMonth ?? 0) >= 6 ? 4 : 3) {
                if week.contains(where: { $0.summary.foods > 0 }) || (baby.guideStage()?.startMonth ?? 0) >= 6 {
                    NavigationLink { HistoryView(baby: baby, filter: .feeds) } label: {
                        StatTile(title: "Food", value: String(format: "%.1f", TrendMath.average(week.map { Double($0.summary.foods) })), color: EntryKind.solid.color, detail: "meals & snacks logged", expect: nil)
                    }
                }
                NavigationLink { HistoryView(baby: baby, filter: .feeds) } label: {
                    StatTile(title: "Feeds", value: String(format: "%.1f", feeds), color: MinaTheme.bottle, detail: ml > 0 ? "\(unit.format(ml: ml)) by bottle" : "no bottles", expect: nil)
                }
                NavigationLink { HistoryView(baby: baby, filter: .diapers) } label: {
                    StatTile(title: "Diapers", value: String(format: "%.1f", wet + dirty), color: MinaTheme.diaper, detail: String(format: "%.1f wet · %.1f dirty", wet, dirty), expect: nil)
                }
                NavigationLink { HistoryView(baby: baby, filter: .sleep) } label: {
                    StatTile(title: "Sleep", value: sleep > 0 ? Format.duration(sleep) : "0m", color: MinaTheme.sleep, detail: longest > 0 ? "longest \(Format.duration(longest))" : "no sleep logged", expect: nil)
                }
            }
        }
    }

    private func feedChart(_ stats: [DayStat]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Bottle \(unit.symbol) per day").font(.mina(.headline))
            Chart(stats) { stat in
                BarMark(x: .value("Day", stat.day, unit: .day), y: .value(unit.symbol, unit.display(ml: stat.summary.bottleML)))
                    .foregroundStyle(MinaTheme.bottle)
                    .cornerRadius(4)
                // The counts above the bars collide once text is large; the bars stand alone then.
                if stat.summary.feeds > 0, !dynamicTypeSize.isAccessibilitySize {
                    PointMark(x: .value("Day", stat.day, unit: .day), y: .value(unit.symbol, unit.display(ml: stat.summary.bottleML)))
                        .annotation(position: .top) { Text("\(stat.summary.feeds)").font(.mina(.caption2)).foregroundStyle(MinaTheme.textMuted) }
                        .opacity(0)
                }
            }
            .chartXAxis { AxisMarks(values: .stride(by: .day, count: 2)) { _ in AxisValueLabel(format: .dateTime.day()) } }
            .frame(height: chartHeight)
            .accessibilityLabel("Bottle \(unit.symbol) per day, last 14 days")
            if !dynamicTypeSize.isAccessibilitySize {
                Text("Number above each bar is the feed count, nursing included.").font(.mina(.caption2)).foregroundStyle(MinaTheme.textMuted)
            }
        }
        .minaCard()
    }

    private func foodChart(_ stats: [DayStat]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Food entries per day").font(.mina(.headline))
            Chart(stats) { stat in
                BarMark(x: .value("Day", stat.day, unit: .day), y: .value("Food entries", stat.summary.foods))
                    .foregroundStyle(EntryKind.solid.color)
                    .cornerRadius(4)
            }
            .chartXAxis { AxisMarks(values: .stride(by: .day, count: 2)) { _ in AxisValueLabel(format: .dateTime.day()) } }
            .frame(height: chartHeight)
            .accessibilityLabel("Food entries per day, last 14 days")
            Text("Counts are logged meals and snacks, not an intake target.")
                .font(.mina(.caption)).foregroundStyle(MinaTheme.textMuted)
        }
        .minaCard()
    }

    private func sleepChart(_ stats: [DayStat]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Sleep hours per day").font(.mina(.headline))
            Chart(stats) { stat in
                BarMark(x: .value("Day", stat.day, unit: .day), y: .value("Hours", stat.summary.sleepSeconds / 3600))
                    .foregroundStyle(MinaTheme.sleep.opacity(0.45))
                    .cornerRadius(4)
                LineMark(x: .value("Day", stat.day, unit: .day), y: .value("Longest", stat.longestSleep / 3600))
                    .foregroundStyle(MinaTheme.sleep)
                    .interpolationMethod(.catmullRom)
                    .symbol(.circle)
            }
            .chartXAxis { AxisMarks(values: .stride(by: .day, count: 2)) { _ in AxisValueLabel(format: .dateTime.day()) } }
            .frame(height: chartHeight)
            .accessibilityLabel("Sleep hours per day, last 14 days")
            Text("Bars are total sleep; the line is her longest single stretch.").font(.mina(.caption2)).foregroundStyle(MinaTheme.textMuted)
        }
        .minaCard()
    }

    private func diaperChart(_ stats: [DayStat]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Diapers per day").font(.mina(.headline))
            Chart(stats) { stat in
                BarMark(x: .value("Day", stat.day, unit: .day), y: .value("Wet", stat.summary.wet))
                    .foregroundStyle(MinaTheme.diaper)
                BarMark(x: .value("Day", stat.day, unit: .day), y: .value("Dirty", stat.summary.dirty))
                    .foregroundStyle(MinaTheme.diaperDirty)
            }
            .chartXAxis { AxisMarks(values: .stride(by: .day, count: 2)) { _ in AxisValueLabel(format: .dateTime.day()) } }
            .frame(height: chartHeight * 0.875)
            .accessibilityLabel("Diapers per day, last 14 days")
            HStack(spacing: 12) {
                Label("Wet", systemImage: "circle.fill").foregroundStyle(MinaTheme.diaper)
                Label("Dirty", systemImage: "circle.fill").foregroundStyle(MinaTheme.diaperDirty)
            }
            .font(.mina(.caption2))
        }
        .minaCard()
    }

    private var growthList: some View {
        let growth = entries.filter { $0.kind == .growth }
        return Group {
            if !growth.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Growth").font(.mina(.headline))
                    ForEach(growth) { entry in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(entry.title(unit: unit)).font(.mina(.subheadline))
                                Spacer()
                                Text((entry.startedAt ?? .now).formatted(date: .abbreviated, time: .omitted)).font(.mina(.caption)).foregroundStyle(MinaTheme.textMuted)
                            }
                            let percentiles = GrowthStandards.results(for: entry, birthDate: baby.birthDate)
                            if !percentiles.isEmpty {
                                Text(percentiles.map(\.label).joined(separator: " · "))
                                    .font(.mina(.caption)).foregroundStyle(MinaTheme.accent)
                            }
                        }
                    }
                    Text("WHO girls' standards; percentiles are a screening reference, not a diagnosis.")
                        .font(.mina(.caption2)).foregroundStyle(MinaTheme.textMuted)
                }
                .minaCard()
            }
        }
    }
}

// MARK: Report

/// A one-page PDF for the pediatrician, rendered from a SwiftUI view.
enum Report {
    struct Document: Identifiable {
        let url: URL
        var id: URL { url }
    }

    struct Snapshot {
        let stats: [DayStat]
        let entries: [LogEntry]
    }

    /// Fetch at the tap, including sleep that overlaps the start of the week.
    /// Rendering runs synchronously on the same context before the share sheet opens.
    static func snapshot(for baby: Baby, in context: NSManagedObjectContext, now: Date = .now,
                         calendar: Calendar = .current) throws -> Snapshot {
        let today = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: -6, to: today),
              let end = calendar.date(byAdding: .day, value: 1, to: today) else { throw CocoaError(.fileReadUnknown) }
        let request = LogEntry.request()
        request.predicate = NSPredicate(
            format: "baby == %@ AND startedAt < %@ AND (startedAt >= %@ OR (kindRaw == %@ AND (endedAt == nil OR endedAt > %@)))",
            baby, end as NSDate, start as NSDate, EntryKind.sleep.rawValue, start as NSDate)
        let entries = try context.fetch(request)
        return Snapshot(stats: TrendMath.stats(entries: entries, days: 7, now: now, calendar: calendar),
                        entries: entries.filter { ($0.startedAt ?? .distantPast) >= start })
    }

    static func foodTitle(_ entry: LogEntry, unit: VolumeUnit) -> String {
        let allergens = SolidMetadata.decode(entry.label).allergens
        let food = entry.title(unit: unit)
        return allergens.isEmpty ? food : food + " · " + allergens.joined(separator: ", ")
    }

    @MainActor
    static func render(baby: Baby, snapshot: Snapshot, unit: VolumeUnit) throws -> Document {
        let view = ReportPage(babyName: baby.displayName, birthDate: baby.birthDate, age: baby.ageDescription(),
                              stats: snapshot.stats, entries: snapshot.entries, unit: unit)
            .frame(width: 612)
        let renderer = ImageRenderer(content: view)
        renderer.proposedSize = .init(width: 612, height: nil)
        let name = baby.displayName.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-week.pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let context = CGContext(url as CFURL, mediaBox: &box, nil) else { throw CocoaError(.fileWriteUnknown) }
        renderer.render { size, draw in
            var page = CGRect(x: 0, y: 0, width: 612, height: max(792, size.height + 40))
            context.beginPage(mediaBox: &page)
            context.translateBy(x: 0, y: page.height - size.height - 20)
            draw(context)
            context.endPage()
        }
        context.closePDF()
        return Document(url: url)
    }
}

private struct ReportShare: UIViewControllerRepresentable {
    let document: Report.Document

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [document.url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private struct ReportPage: View {
    let babyName: String
    let birthDate: Date?
    let age: String
    let stats: [DayStat]
    let entries: [LogEntry]
    let unit: VolumeUnit

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("\(babyName), \(age)").font(.system(size: 22, weight: .bold, design: .rounded))
            Text("Log for \(stats.first.map { $0.day.formatted(date: .abbreviated, time: .omitted) } ?? "") to \(stats.last.map { $0.day.formatted(date: .abbreviated, time: .omitted) } ?? "")")
                .font(.system(size: 12)).foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                GridRow {
                    ForEach(["Day", "Feeds", "Food", "Bottle", "Nursing", "Wet", "Dirty", "Sleep", "Longest"], id: \.self) { Text($0).font(.system(size: 11, weight: .semibold)) }
                }
                Divider()
                ForEach(stats) { stat in
                    GridRow {
                        Text(stat.day.formatted(.dateTime.weekday(.abbreviated).day()))
                        Text("\(stat.summary.feeds)")
                        Text("\(stat.summary.foods)")
                        Text(unit.format(ml: stat.summary.bottleML))
                        Text(stat.summary.nursingSeconds > 0 ? Format.duration(stat.summary.nursingSeconds) : "–")
                        Text("\(stat.summary.wet)")
                        Text("\(stat.summary.dirty)")
                        Text(Format.duration(stat.summary.sleepSeconds))
                        Text(Format.duration(stat.longestSleep))
                    }
                    .font(.system(size: 11))
                }
            }
            let growth = entries.filter { $0.kind == .growth }
            if !growth.isEmpty {
                Text("Growth").font(.system(size: 14, weight: .semibold))
                ForEach(growth) { entry in
                    let percentile = GrowthStandards.results(for: entry, birthDate: birthDate).map(\.label).joined(separator: " · ")
                    Text("\((entry.startedAt ?? .now).formatted(date: .abbreviated, time: .omitted)): \(entry.title(unit: unit))\(percentile.isEmpty ? "" : " · \(percentile)")").font(.system(size: 11))
                }
                Text("Percentiles use WHO girls' standards and are not a diagnosis.").font(.system(size: 9)).foregroundStyle(.secondary)
            }
            let foods = entries.filter { $0.kind == .solid }
            if !foods.isEmpty {
                Text("Foods and allergens").font(.system(size: 14, weight: .semibold))
                ForEach(foods.prefix(20)) { entry in
                    Text("\((entry.startedAt ?? .now).formatted(date: .abbreviated, time: .shortened)): \(Report.foodTitle(entry, unit: unit))").font(.system(size: 11))
                }
            }
            let medicine = entries.filter { $0.kind == .medicine || $0.kind == .temperature }
            if !medicine.isEmpty {
                Text("Medicine and temperature").font(.system(size: 14, weight: .semibold))
                ForEach(medicine.prefix(20)) { entry in
                    Text("\((entry.startedAt ?? .now).formatted(date: .abbreviated, time: .shortened)): \(entry.title(unit: unit))").font(.system(size: 11))
                }
            }
            let notes = entries.filter { $0.kind == .note || $0.kind == .milestone }
            if !notes.isEmpty {
                Text("Notes and milestones").font(.system(size: 14, weight: .semibold))
                ForEach(notes.prefix(15)) { entry in
                    Text("\((entry.startedAt ?? .now).formatted(date: .abbreviated, time: .omitted)): \(entry.title(unit: unit))").font(.system(size: 11))
                }
            }
            Text("Made with Mina").font(.system(size: 9)).foregroundStyle(.secondary)
        }
        .padding(36)
        .background(Color.white)
        .foregroundStyle(.black)
    }
}
