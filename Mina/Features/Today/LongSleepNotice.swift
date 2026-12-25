import SwiftUI

/// Beside a sleep total that counts a stretch longer than she can well have
/// slept (`LongSleep`), and the way to the entry. "17h of 16h · done" was all
/// that a timer left on through the morning had to say for itself.
struct LongSleepNotice: View {
    let sleep: LongSleep
    let now: Date
    /// A grandparent may only be allowed to look.
    let canEdit: Bool
    let onEdit: () -> Void
    @AppStorage(LongSleep.answeredKey, store: Prefs.defaults) private var answered = ""

    var body: some View {
        StatusRow(symbol: "moon.zzz.fill", color: MinaTheme.warning) {
            let spoken = "\(Spoken.text(sleep.title)). \(sleep.detail(canEdit: false, now: now))"
            if canEdit {
                Button(action: onEdit) { words }
                    .buttonStyle(.plain)
                    .accessibilityLabel(spoken)
                    .accessibilityHint("Opens it, to set when she woke")
            } else {
                words.accessibilityElement(children: .combine).accessibilityLabel(spoken)
            }
        } trailing: {
            // While it runs, "Woke up" is the answer.
            if let id = sleep.id {
                Button { answered = DuplicateQuestion.remembering(id, in: answered) } label: {
                    Image(systemName: "xmark").font(.footnote.weight(.semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(MinaTheme.textMuted).accessibilityLabel("Dismiss, she did sleep that long")
            }
        }
        .minaCard()
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(sleep.title).font(.mina(.headline)).foregroundStyle(MinaTheme.text)
            Text(sleep.detail(canEdit: canEdit, now: now)).font(.mina(.subheadline)).foregroundStyle(MinaTheme.textSecondary)
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
    }
}
