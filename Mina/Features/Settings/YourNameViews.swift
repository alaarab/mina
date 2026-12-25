import SwiftUI

/// "Your name" and, when another phone goes by it too, what to do about that.
struct YourNameField: View {
    @ObservedObject var baby: Baby
    @Binding var name: String
    var startsTyping = false
    /// Where every letter is saved as it is typed: once the typing is over, with
    /// the name from before.
    var onChanged: (String) -> Void = { _ in }
    var onTyping: (Bool) -> Void = { _ in }

    @Environment(\.managedObjectContext) private var context
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @FocusState private var typing: Bool
    @State private var isTaken = false
    @State private var before = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Side by side, or one above the other once the text is large.
            if dynamicTypeSize.isAccessibilitySize {
                Text("Your name").accessibilityHidden(true)
                field
            } else {
                HStack(spacing: 12) {
                    Text("Your name").accessibilityHidden(true)
                    field.multilineTextAlignment(.trailing)
                }
            }
            if isTaken {
                Text(YourName.takenNotice(name)).font(.mina(.footnote)).foregroundStyle(MinaTheme.textSecondary)
            }
        }
        .onAppear {
            check()
            if startsTyping { typing = true }
        }
        .onChange(of: name) { _, _ in check() }
        .onChange(of: typing) { _, isTyping in
            onTyping(isTyping)
            if isTyping { before = name } else if name != before { onChanged(before) }
        }
    }

    private var field: some View {
        TextField("Optional", text: $name)
            .textContentType(.givenName)   // the keyboard offers it: one tap
            .submitLabel(.done)
            .focused($typing)
            .accessibilityLabel("Your name")
    }

    private func check() { isTaken = YourName.isTaken(name, in: baby, context: context) }
}

/// One optional step before a log is first shared. However it is closed, the
/// sharing goes on.
struct YourNameSheet: View {
    @ObservedObject var baby: Baby
    @Environment(\.managedObjectContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    YourNameField(baby: baby, name: $name, startsTyping: true)
                } footer: {
                    Text("Your partner sees it on what you log, in alerts and in shifts. You can change it in Settings, under Sharing.")
                }
            }
            .navigationTitle("Before you share")
            .navigationBarTitleDisplayMode(.inline)
            .scrollContentBackground(.hidden)
            .minaCanvas()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Skip") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Continue") { YourName.save(name); YourName.changed(from: "", in: context); dismiss() }
                }
            }
        }
        .onAppear { YourName.save("") }   // asked, whatever the answer
    }
}

/// The same question on the phone that joined, on Today until it is answered or waved
/// away. Not a sheet, and below the log buttons: the first thing there can be a feed.
struct YourNameCard: View {
    @ObservedObject var baby: Baby
    @Binding var name: String
    @Environment(\.managedObjectContext) private var context
    @AppStorage(Prefs.nameKey, store: Prefs.defaults) private var saved = ""
    @AppStorage(YourName.askedKey, store: Prefs.defaults) private var asked = false
    @Environment(\.todaysQuestion) private var question
    @State private var isTyping = false

    /// Whoever can only view the log puts a name on nothing.
    static func isDue(for baby: Baby) -> Bool {
        YourName.shouldAsk() && PersistenceController.shared.isShared(baby) && !PersistenceController.shared.isViewOnly(baby)
    }

    var body: some View {
        if question == .name, saved.isEmpty, !asked {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 4) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("What should \(baby.hasManyPhones ? "the others" : "your partner") call you?").font(.mina(.headline)).foregroundStyle(MinaTheme.text)
                        Text("It goes on what you log, so \(baby.hasManyPhones ? "everyone knows" : "you both know") who did the 3 AM feed.").font(.mina(.subheadline)).foregroundStyle(MinaTheme.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    Button { YourName.save("") } label: {
                        Image(systemName: "xmark").font(.footnote.weight(.semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).foregroundStyle(MinaTheme.textMuted)
                    .accessibilityLabel("Not now").accessibilityHint("Your name stays in Settings, under Sharing")
                }
                VStack(alignment: .leading, spacing: 12) {
                    YourNameField(baby: baby, name: $name, onTyping: { isTyping = $0 })
                        .onSubmit { if !isBlank { save() } }
                    Button { save() } label: {
                        Text("Save").font(.mina(.headline)).frame(maxWidth: .infinity, minHeight: 32).fillLabel()
                    }
                    .buttonStyle(.borderedProminent).tint(MinaTheme.accent)
                    .disabled(isBlank)
                }
                .staysInView(while: isTyping, typed: name)
            }
            .minaCard()
        }
    }

    /// Neither this nor the sheet above is shown on a phone that has a name.
    private func save() {
        YourName.save(name)
        YourName.changed(from: "", in: context)
    }

    private var isBlank: Bool { name.trimmingCharacters(in: .whitespaces).isEmpty }
}
