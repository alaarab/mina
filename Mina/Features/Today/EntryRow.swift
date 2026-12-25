import CoreData
import SwiftUI

/// One logged thing as a row, and the card of rows that Today and Calendar both
/// build a day out of. The row shows only what an entry already knows how to
/// say about itself, so a bottle reads the same wherever it appears. A note or
/// milestone with a picture shows its thumbnail, which opens the viewer.

struct EntryRow: View {
    @ObservedObject var entry: LogEntry
    let unit: VolumeUnit
    let facts: TodayFacts
    @ScaledMetric(relativeTo: .body) private var scaled = 42.0
    private var badge: CGFloat { min(scaled, 64) }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                // Large text: the time goes under the title instead of beside it.
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 12) { icon; titles; Spacer(minLength: 0) }
                    HStack(spacing: 12) {
                        if let thumb = entry.photoThumb { EntryThumbnail(thumb: thumb) { entry.photo } }
                        times
                        Spacer(minLength: 8)
                        chevron
                    }
                    .padding(.leading, badge + 12)
                }
            } else {
                HStack(spacing: 12) {
                    icon
                    titles
                    Spacer(minLength: 8)
                    if let thumb = entry.photoThumb { EntryThumbnail(thumb: thumb) { entry.photo } }
                    times
                    chevron
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        // One element per row: "Bottle, 4 ounces, by Mom, 10:00 AM". The
        // photo thumbnail stays reachable as the row's "Photo" action.
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Spoken.entry(entry, unit: unit, facts: facts))
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens the entry to edit")
    }

    private var icon: some View {
        ZStack {
            Circle().fill(entry.color.opacity(0.18))
            Image(systemName: entry.kind.symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(entry.color)
        }
        .frame(width: badge, height: badge)
        .accessibilityHidden(true)
    }

    private var titles: some View {
        let lines = TodayLog.rowLines(entry.kind, isLarge: dynamicTypeSize.isAccessibilitySize)
        return VStack(alignment: .leading, spacing: 2) {
            Text(facts.title(of: entry, unit: unit))
                .font(.mina(.body, weight: .medium))
                .foregroundStyle(MinaTheme.text)
                .lineLimit(lines.title)
            if let weight = facts.line(under: entry) {
                Text(weight.text)
                    .font(.mina(.caption))
                    .foregroundStyle(weight.isCall ? MinaTheme.dangerText : MinaTheme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let subtitle = facts.subtitle(of: entry) {
                Text(subtitle)
                    .font(.mina(.caption))
                    .foregroundStyle(MinaTheme.textMuted)
                    .lineLimit(lines.under)
            }
        }
    }

    private var times: some View {
        VStack(alignment: dynamicTypeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
            Text(Format.time(entry.startedAt ?? facts.now))
                .font(.mina(.subheadline, weight: .medium))
                .foregroundStyle(MinaTheme.textSecondary)
            if entry.kind == .sleep, let endedAt = entry.endedAt {
                Text("to \(Format.time(endedAt))")
                    .font(.mina(.caption2))
                    .foregroundStyle(MinaTheme.textMuted)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var chevron: some View { RowChevron() }
}

/// A tap opens it.
struct RowChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.caption.weight(.semibold))
            .foregroundStyle(MinaTheme.textMuted.opacity(0.7))
            .accessibilityHidden(true)
    }
}

/// A card of rows for one day, tappable to edit and long-pressable to delete.
/// Without `onDelete`, for a parent who may only view the log, a long press offers nothing.
struct EntryList: View {
    let entries: [LogEntry]
    let unit: VolumeUnit
    let facts: TodayFacts
    let onEdit: (LogEntry) -> Void
    let onDelete: ((LogEntry) -> Void)?
    /// "Did you both log this?", by the entry it goes under. Only Today asks.
    var questions: [NSManagedObjectID: DuplicateQuestion] = [:]
    var onAsk: (DuplicateQuestion) -> Void = { _ in }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(entries.enumerated()), id: \.element.objectID) { index, entry in
                EntryRow(entry: entry, unit: unit, facts: facts)
                    .onTapGesture { onEdit(entry) }
                    .accessibilityAction { onEdit(entry) }
                    .contextMenu {
                        if let onDelete {
                            Button("Edit", systemImage: "pencil") { onEdit(entry) }
                            Button("Delete", systemImage: "trash", role: .destructive) { onDelete(entry) }
                        }
                    }
                if let question = questions[entry.objectID] {
                    DuplicateRow(title: question.title) { onAsk(question) }
                }
                if index < entries.count - 1 {
                    Divider().padding(.leading, 66)
                }
            }
        }
        .minaCard(padding: 4)
    }
}
