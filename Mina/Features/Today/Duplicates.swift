import CoreData
import SwiftUI
import UIKit

/// "Did you both log this?", under an entry on Today that is probably the same
/// feed, diaper or nap the other parent already logged. It is only a question:
/// nothing is deleted until a parent has seen both and said "Same one".

// MARK: The question

struct DuplicateQuestion: Identifiable {
    let pair: LikelyDuplicate
    let id: String

    /// Nil when an answer couldn't be remembered.
    init?(_ pair: LikelyDuplicate) {
        guard let one = pair.first.id, let other = pair.second.id else { return nil }
        self.pair = pair
        id = [one.uuidString, other.uuidString].sorted().joined(separator: "+")
    }

    /// What each answer does. A dose that is deleted by mistake reads as one she never had.
    var explanation: String {
        guard mayBeTwoDoses else {
            return (pair.first.kind == .medicine ? "If you each gave her a dose, or aren't sure, choose “Both happened”.\n\n" : "")
                + "“Same one” deletes yours, and adds anything only yours says to the other. “Both happened” changes nothing, and Mina won't ask about these two again."
        }
        let apart = pair.apart > LikelyDuplicate.closeness ? "These are \(Format.spokenDuration(pair.apart)) apart" : nil
        let differs = pair.amountsDiffer ? [apart, apart == nil ? "The amounts differ" : "and the amounts differ"].compactMap { $0 }.joined(separator: ", ") : apart ?? ""
        let same = isOneParents ? "“Same one” is for one dose you logged twice. It deletes the one from this phone, and adds anything only that one says to the other."
            : "“Same one” is for one dose you both logged. It deletes yours, and adds anything only yours says to the other."
        // One of the two amounts is wrong then, and it may be the one that stays.
        let amount = pair.amountsDiffer ? " The amount stays \(MedicineName.dose(in: pair.first.label ?? "")). If that's not what she had, cancel and correct that entry first." : ""
        return "\(differs). If she had two doses, or you aren't sure, choose “Both happened”: it changes nothing, and Mina won't ask about these two again.\n\n\(same)\(amount)"
    }

    /// Then "Both happened" comes first: a wrong "Same one" deletes a dose she had.
    var mayBeTwoDoses: Bool { pair.mayBeTwoDoses }

    /// Whom to call if she had a medicine twice. Mina knows it before anybody else does.
    func help(in region: HelpRegion = .current) -> Emergencies.Topic? {
        guard pair.first.kind == .medicine, ![pair.first, pair.second].allSatisfy({ Medicines.isPlainlyAVitamin($0.label ?? "") }) else { return nil }
        return Emergencies.twice(in: region)
    }

    /// The questions for Today's entries. Only this phone's own entry can turn
    /// out to be the extra one: with both phones asking, each parent could
    /// delete theirs, and the feed would be gone.
    static func open(in entries: [LogEntry], answered: String, isViewOnly: @autoclosure () -> Bool, deviceID: String = Prefs.deviceID,
                     now: Date, calendar: Calendar = .current) -> [DuplicateQuestion] {
        // What came just before Today's first hour isn't fetched, and could be
        // the third of a cluster. That hour was asked about the day before.
        let start = TodayLog.firstDay(now: now, calendar: calendar).addingTimeInterval(LikelyDuplicate.quiet)
        let questions = LikelyDuplicate.find(in: entries)
            .filter { $0.second.deviceID == deviceID && [$0.first, $0.second].allSatisfy { $0.startedAt ?? .distantPast >= start } }
            .compactMap(DuplicateQuestion.init)
            .filter { !answered.contains($0.id) }
        return questions.isEmpty || isViewOnly() ? [] : questions
    }

    /// Whether a dose may be two, which can't wait for the next visit or the morning.
    var isUrgent: Bool { pair.first.kind == .medicine }

    /// The others, for `TodayVisit` to let one through, the latest first. On the
    /// first day with this, every pair since the day before asked at once.
    static func due(among questions: some Collection<DuplicateQuestion>) -> [TodayVisit.Question] {
        questions.filter { !$0.isUrgent }.sorted { $0.pair.first.startedAt ?? .distantPast > $1.pair.first.startedAt ?? .distantPast }.map { .loggedTwice($0.id) }
    }

    /// Both can be one parent's, who has an iPad too.
    var isOneParents: Bool { Shifts.isMine(pair.first) }
    var title: String { mayBeTwoDoses ? "One dose or two?" : isOneParents ? "Did you log this twice?" : "Did you both log this?" }
    var whoWasFirst: String { isOneParents ? "You, on your other phone" : pair.first.loggedBy ?? pair.first.baby?.unnamedOtherFirst ?? "Your partner" }

    // MARK: "Both happened"

    /// The pairs this phone won't ask about again, one to a line.
    static let answeredKey = "duplicates.bothHappened"

    /// Questions are at most two days old, so only the latest answers matter.
    static func remembering(_ id: String, in answered: String) -> String {
        (answered.split(separator: "\n").map(String.init).filter { $0 != id }.suffix(49) + [id]).joined(separator: "\n")
    }
}

// MARK: "Same one"

/// What "Same one" did, to undo it.
struct KeptEntry {
    fileprivate let entry: LogEntry
    fileprivate let before: EntryDraft
    fileprivate let after: EntryDraft
    fileprivate let deleted: DeletedEntry
}

/// The pair isn't what the parent was looking at any more.
struct DuplicateChanged: LocalizedError {
    var errorDescription: String? { "One of these was changed or deleted since. Close this and look at the list again." }
}

extension Logbook {
    /// Keeps the entry logged first, adds what only the second one says, and
    /// deletes the second, all in one save.
    ///
    /// Known and left: if the partner deletes the first by hand before the two
    /// phones have heard from each other, both are gone.
    func keepFirst(of pair: LikelyDuplicate, in context: NSManagedObjectContext) throws -> KeptEntry {
        let first = pair.first, second = pair.second
        // The partner may have deleted theirs while the question was open, and
        // this one is the only one left.
        guard let baby = second.baby, second.deviceID == Prefs.deviceID, let one = first.startedAt, let other = second.startedAt,
              LikelyDuplicate.find(in: entries(for: baby, from: min(one, other).addingTimeInterval(-LikelyDuplicate.quiet), to: max(one, other).addingTimeInterval(LikelyDuplicate.quiet), in: context))
                .contains(where: { $0.first == first && $0.second == second }) else { throw DuplicateChanged() }
        try requireWriteAccess(to: baby)
        let before = EntryDraft(entry: first), deleted = DeletedEntry(second)
        guard before == pair.firstShown, deleted.draft == pair.secondShown else { throw DuplicateChanged() }
        apply(Self.fill(first, from: deleted.draft), to: first)
        try delete(second, in: context) // Saves both, or takes both back out.
        return KeptEntry(entry: first, before: before, after: EntryDraft(entry: first), deleted: deleted)
    }

    /// `entry` with whatever it doesn't say taken from `other`.
    private static func fill(_ entry: LogEntry, from other: EntryDraft) -> EntryDraft {
        var draft = EntryDraft(entry: entry)
        if draft.amountML <= 0 { draft.amountML = other.amountML }
        // Going by the stored value: one from a newer version reads as nothing.
        if entry.sideRaw == nil { draft.side = other.side }
        if entry.diaperRaw == nil { draft.diaper = other.diaper }
        // Two doses are asked about whatever was written beside them.
        if draft.note.isEmpty { draft.note = other.note } else if !other.note.isEmpty, other.note != draft.note { draft.note += "\n" + other.note }
        if entry.kind == .medicine, MedicineName.dose(in: draft.label).isEmpty, !MedicineName.dose(in: other.label).isEmpty {
            draft.label = "\(draft.label) · \(MedicineName.dose(in: other.label))"
        }
        if draft.photo == nil { draft.photo = other.photo }
        // Logged without a length, it ends when it starts, or never did.
        if draft.endedAt ?? draft.startedAt <= draft.startedAt, let otherEnd = other.endedAt, otherEnd > other.startedAt {
            draft.endedAt = draft.startedAt.addingTimeInterval(otherEnd.timeIntervalSince(other.startedAt))
            draft.label = other.label // "left 8m · right 6m"
        }
        return draft
    }

    /// Undoes `keepFirst`. What the kept entry was given goes back with the
    /// deleted one; what somebody has changed in it since stays.
    func separate(_ kept: KeptEntry, for baby: Baby, in context: NSManagedObjectContext) throws {
        try requireWriteAccess(to: baby)
        if kept.entry.managedObjectContext != nil {
            apply(EntryDraft(entry: kept.entry).changes(since: kept.after, on: kept.before), to: kept.entry)
        }
        try restore(kept.deleted, to: baby, in: context)
    }
}

// MARK: Views

struct DuplicateRow: View {
    let title: String
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "questionmark.circle").accessibilityHidden(true)
                Text(title).multilineTextAlignment(.leading)
            }
            .font(.mina(.footnote))
            .foregroundStyle(MinaTheme.textSecondary)
            // In line with the title of the entry above.
            .padding(.leading, dynamicTypeSize.isAccessibilitySize ? 12 : 66)
            .padding(.trailing, 12)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows both entries")
        .accessibilityIdentifier("duplicate-question")
    }
}

struct DuplicateSheet: View {
    let question: DuplicateQuestion
    /// Throws back here, and the sheet stays open to try again.
    let onSame: () throws -> Void
    let onBoth: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var first: DuplicateSide
    @State private var second: DuplicateSide
    @State private var help: Emergencies.Topic?
    @State private var answered = false
    /// "Both happened" was tapped, and whom to call stays until the parent closes it.
    @State private var bothKept = false
    /// Where VoiceOver goes then: the button it was on is gone.
    @AccessibilityFocusState private var heading: String?
    @State private var error: String?

    init(question: DuplicateQuestion, unit: VolumeUnit, now: Date, onSame: @escaping () throws -> Void, onBoth: @escaping () -> Void) {
        self.question = question
        self.onSame = onSame
        self.onBoth = onBoth
        // As they were when this opened. One of them is deleted while it closes.
        _first = State(initialValue: DuplicateSide(question.pair.first, by: question.whoWasFirst, unit: unit, now: now))
        _second = State(initialValue: DuplicateSide(question.pair.second, by: "You", unit: unit, now: now))
        _help = State(initialValue: question.help())
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if dynamicTypeSize.isAccessibilitySize {
                            DuplicateCard(side: first)
                            DuplicateCard(side: second)
                        } else {
                            HStack(alignment: .top, spacing: 12) {
                                DuplicateCard(side: first)
                                DuplicateCard(side: second)
                            }
                        }
                        // Before the answers: a parent who knows that she had both needs this, not them.
                        if let help {
                            VStack(alignment: .leading, spacing: 8) {
                                EmergencyLines(topic: help, numbers: HelpRegion.current.numbers(poison: true), focus: $heading)
                                Text("From the Guide, under Emergencies. Source: American Academy of Pediatrics.")
                                    .font(.mina(.caption)).foregroundStyle(MinaTheme.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .minaCard()
                            .id(help.id)
                        }
                        if bothKept {
                            Text("Both stay in the log, and Mina won't ask about these two again.")
                                .font(.mina(.subheadline)).foregroundStyle(MinaTheme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            answers(proxy)
                        }
                    }
                    .padding(16)
                    .readableWidth()
                }
            }
            .minaCanvas()
            .navigationTitle(question.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(bothKept ? "Close" : "Cancel") { dismiss() } }
            }
            .errorAlert($error, title: "Nothing was deleted")
        }
    }

    @ViewBuilder
    private func answers(_ proxy: ScrollViewProxy) -> some View {
        Text(question.explanation)
            .font(.mina(.subheadline))
            .foregroundStyle(MinaTheme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        if question.mayBeTwoDoses {
            bothHappened(proxy)
            sameOne
        } else {
            sameOne
            bothHappened(proxy)
        }
    }

    private var sameOne: some View {
        Button {
            guard !answered else { return }
            do {
                try onSame()
                answered = true
                dismiss()
            } catch { self.error = SaveTrouble.words(for: error) }
        } label: {
            Text("Same one").font(.mina(.headline)).frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.bordered).tint(MinaTheme.accentText)
        .accessibilityHint("Deletes your entry")
    }

    private func bothHappened(_ proxy: ScrollViewProxy) -> some View {
        Button {
            guard !answered else { return }
            answered = true
            onBoth()
            guard let help else { return dismiss() }
            bothKept = true
            proxy.scrollTo(help.id, anchor: .top)
            heading = help.id
        } label: {
            Text("Both happened").font(.mina(.headline)).frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.bordered).tint(MinaTheme.accentText)
        .accessibilityHint("Keeps both")
    }
}

/// One of the two, in words that stay as they are when the entry goes.
struct DuplicateSide {
    let who: String
    let title: String
    let time: String
    let detail: String
    let thumb: Data?
    let symbol: String
    let color: Color

    init(_ entry: LogEntry, by who: String, unit: VolumeUnit, now: Date) {
        self.who = who
        title = entry.title(unit: unit, now: now)
        let start = Format.time(entry.startedAt ?? now)
        if entry.kind == .sleep, let end = entry.endedAt { time = "\(start) to \(Format.time(end))" } else { time = start }
        detail = [entry.kind == .nursing ? entry.label : nil, entry.note].compactMap { $0 }.joined(separator: "\n")
        thumb = entry.photoThumb
        symbol = entry.kind.symbol
        color = entry.color
    }
}

private struct DuplicateCard: View {
    let side: DuplicateSide

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: side.symbol).foregroundStyle(side.color).accessibilityHidden(true)
                Text(side.who).foregroundStyle(MinaTheme.textMuted)
            }
            .font(.mina(.caption, weight: .semibold))
            Text(side.title).font(.mina(.headline)).foregroundStyle(MinaTheme.text)
            Text(side.time).font(.mina(.subheadline)).foregroundStyle(MinaTheme.textSecondary)
            if !side.detail.isEmpty { Text(side.detail).font(.mina(.subheadline)).foregroundStyle(MinaTheme.textSecondary) }
            if let thumb = side.thumb, let image = UIImage(data: thumb) {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: 72, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .minaCard(padding: 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Spoken.sentence([side.who, side.title, side.time, side.detail, side.thumb == nil ? nil : "has a photo"]))
    }
}
