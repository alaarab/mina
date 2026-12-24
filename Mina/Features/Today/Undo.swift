import CoreData
import SwiftUI
import UIKit

/// Taking back the last tap on Today. The big buttons log at once and a long
/// press deletes at once, so for a few seconds a bar at the bottom of the
/// screen offers to undo it.

struct UndoOffer: Identifiable {
    let id = UUID()
    let message: String
    let undo: () throws -> Void
}

struct UndoBar: View {
    let offer: UndoOffer
    let onUndo: () -> Void
    let onExpire: () -> Void

    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl

    var body: some View {
        HStack(spacing: 12) {
            Text(offer.message)
                .font(.mina(.subheadline, weight: .semibold))
                .foregroundStyle(MinaTheme.text)
            Spacer(minLength: 0)
            Button(action: onUndo) {
                Text("Undo").font(.mina(.headline)).frame(minWidth: 72, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(MinaTheme.accent)
            .accessibilityIdentifier("undo")
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 6)
        .background(MinaTheme.cardTint, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(MinaTheme.border, lineWidth: 1))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .readableWidth()
        .task(id: offer.id) {
            do {
                // After the tapped button has finished speaking its own change.
                try await Task.sleep(for: .seconds(0.5))
                UIAccessibility.post(notification: .announcement, argument: "\(Spoken.text(offer.message)). Undo is at the bottom of the screen.")
                try await Task.sleep(for: .seconds(voiceOver || switchControl ? 30 : 8))
                onExpire()
            } catch {}
        }
    }
}

// MARK: Putting things back

/// Everything needed to log a deleted entry again as the one it was: same id,
/// same author, so exports and "by Mom" don't notice.
struct DeletedEntry {
    let draft: EntryDraft
    let id: UUID?
    let createdAt: Date?
    let deviceID: String?

    init(_ entry: LogEntry) {
        draft = EntryDraft(entry: entry)
        id = entry.id
        createdAt = entry.createdAt
        deviceID = entry.deviceID
    }
}

extension Logbook {
    @discardableResult
    func restore(_ deleted: DeletedEntry, to baby: Baby, in context: NSManagedObjectContext) throws -> LogEntry {
        let entry = try add(deleted.draft, to: baby, in: context, save: false)
        entry.id = deleted.id ?? entry.id
        entry.createdAt = deleted.createdAt ?? entry.createdAt
        entry.deviceID = deleted.deviceID
        try Self.commit(context)
        didChangeEntries(for: baby, in: context, feedChanged: entry.kind.isFeed)
        return entry
    }

    /// Puts an entry back to how it was, such as a timer that was stopped by mistake.
    func revert(_ entry: LogEntry, to draft: EntryDraft, in context: NSManagedObjectContext) throws {
        guard entry.managedObjectContext != nil else { return }
        try update(entry, to: draft, in: context)
    }

    /// Saves an edit, or leaves the entry as it was. `end` is for a nursing
    /// timer the edit stops, which turns its side log into the split.
    func update(_ entry: LogEntry, to draft: EntryDraft, stopNursingAt end: Date? = nil, in context: NSManagedObjectContext) throws {
        apply(draft, to: entry)
        if let end, entry.isOngoingNursing {
            // This looks for leftover timers before it saves; if that fails,
            // the edit above has to come back out as well.
            do { try endNursing(entry, at: end, in: context) } catch { context.rollback(); throw error }
        } else {
            try Self.commit(context)
        }
        // A corrected time moves the feed alarm, not only the widgets.
        if let baby = entry.baby { didChangeEntries(for: baby, in: context, feedChanged: entry.kind.isFeed) }
    }
}
