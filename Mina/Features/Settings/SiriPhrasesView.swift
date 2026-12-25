import AppIntents
import SwiftUI

/// What to say to Siri, and how to put Mina in Control Center. Opened from Settings.
struct SiriPhrasesView: View {
    @ObservedObject var baby: Baby
    let phrases: [String]
    /// With a second baby on this phone, whose log a phrase goes into needs saying.
    let hasOthers: Bool
    @State private var tipVisible = true

    var body: some View {
        Form {
            Section {
                SiriTipView(intent: LogBottleIntent(), isVisible: $tipVisible)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(phrases, id: \.self) { phrase($0) }
                }
                .padding(.vertical, 4)
                ShortcutsLink()
            } footer: {
                Text(hasOthers
                     ? "Say “Hey Siri” and any of these. “Mina”, “my baby”, “the baby” and “our baby” all work, and log for the baby selected in Settings. To name one, say “log a bottle for \(baby.displayName) in Mina”."
                     : "Say “Hey Siri” and any of these. No setup needed. “Mina”, “my baby”, “the baby” and “our baby” all work, whatever your baby is called.")
            }
            if Self.hasControls {
                Section("Control Center") {
                    Text("Mina's buttons there work without unlocking the phone too. Open Control Center, tap +, then Add a Control, and pick Mina's Sleep, Nursing, Wet diaper or Log bottle.")
                        .font(.mina(.footnote)).foregroundStyle(MinaTheme.textSecondary)
                }
            }
        }
        .navigationTitle("What you can say")
        .navigationBarTitleDisplayMode(.inline)
        .scrollContentBackground(.hidden)
        .readableWidth()
        .minaCanvas()
    }

    static var hasControls: Bool {
        if #available(iOS 18.0, *) { return true }
        return false
    }

    private func phrase(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "waveform").foregroundStyle(MinaTheme.accent).font(.caption.weight(.semibold)).accessibilityHidden(true)
            Text("“\(text)”").font(.mina(.subheadline)).foregroundStyle(MinaTheme.textSecondary)
        }
    }
}
