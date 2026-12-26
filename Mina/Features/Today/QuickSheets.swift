import CoreData
import SwiftUI
import UIKit

/// The sheets behind the Today buttons: a bottle, a nursing session or timer, a
/// note, and the editor that any logged entry opens into. Each one builds an
/// `EntryDraft` and hands it back, so only the editor writes to the store
/// itself. A sheet closes once its entry is saved: a failure keeps it open with
/// everything typed, and a second tap on the way out does nothing.

// MARK: Which sheet

enum QuickSheet: Identifiable {
    case bottle, nursing, note
    /// Nursing that is over, which is what is left to log once "Did she eat?" is asked.
    case nursed
    case extra(EntryKind)
    var id: String {
        switch self {
        case .bottle: return "bottle"
        case .nursing: return "nursing"
        case .nursed: return "nursed"
        case .note: return "note"
        case .extra(let kind): return "extra-\(kind.rawValue)"
        }
    }
}

// MARK: Bottle

struct BottleStart {
    let unit: VolumeUnit
    let lastML: Double

    var amount: Double { min(unit.display(ml: lastML), unit.maximum) }

    func milliliters(for value: Double) -> Double {
        value == unit.display(ml: lastML) ? lastML : unit.milliliters(fromDisplay: value)
    }
}

struct BottleSheet: View {
    let birthDate: Date?
    let onSave: (EntryDraft) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var amount: Double
    /// The last bottle, which is what the sheet opens with.
    @State private var opened: BottleStart
    @State private var when = Date.now
    @State private var note = ""
    @State private var saved = false
    @State private var error: String?

    /// `lastML` is hers, from `Logbook.bottleML`.
    init(unit: VolumeUnit, birthDate: Date?, lastML: Double, onSave: @escaping (EntryDraft) throws -> Void) {
        self.birthDate = birthDate
        self.onSave = onSave
        let start = BottleStart(unit: unit, lastML: lastML)
        _amount = State(initialValue: start.amount)
        _opened = State(initialValue: start)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
            VStack(spacing: 28) {
                HStack(spacing: dynamicTypeSize.isAccessibilitySize ? 16 : 28) {
                    StepButton(symbol: "minus", value: spokenAmount) { amount = milk.stepped(amount, by: -1) }
                    VStack(spacing: 0) {
                        AmountField(value: $amount, quantity: milk)
                        Text(unit.symbol)
                            .font(.mina(.footnote, weight: .medium))
                            .foregroundStyle(MinaTheme.textMuted)
                            .multilineTextAlignment(.center)
                    }
                    .frame(minWidth: dynamicTypeSize.isAccessibilitySize ? 100 : 150)
                    StepButton(symbol: "plus", value: spokenAmount) { amount = milk.stepped(amount, by: 1) }
                }
                .padding(.top, 12)

                LimitNotice(text: milk.problem(amount) ?? milk.inOtherUnit(amount, opened: opened.amount, birthDate: birthDate, on: when)).multilineTextAlignment(.center)

                ChipRow {
                    ForEach(unit.quickPicks, id: \.self) { pick in
                        Button { amount = pick } label: { Text(VolumeUnit.trim(pick)).frame(minWidth: 24, minHeight: 30) }
                            .buttonStyle(.bordered)
                            .accessibilityLabel("\(VolumeUnit.trim(pick)) \(unit.symbol == "oz" ? "ounces" : "milliliters")")
                            .accessibilityAddTraits(amount == pick ? .isSelected : [])
                            .tint(amount == pick ? MinaTheme.bottleText : MinaTheme.textMuted)
                            .font(.mina(.body, weight: .semibold))
                    }
                }

                VStack(spacing: 12) {
                    DatePicker("When", selection: $when, in: ...Date.now.addingTimeInterval(60), displayedComponents: [.date, .hourAndMinute])
                        .font(.mina(.body))
                    TimeChips(date: $when, range: .distantPast ... Date.now)
                    Divider()
                    TextField("Note (optional)", text: $note)
                        .font(.mina(.body))
                    StoolLines(note: note, date: when)
                }
                .minaCard()
            }
            .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .showsNewLines()
            .safeAreaInset(edge: .bottom) {
                SaveButton(kind: .bottle, action: save)
                    .disabled(amount <= 0 || !milk.takes(amount))
                    .background(MinaTheme.canvas)
            }
            .minaCanvas()
            .sheetTitle("Bottle")
            .cancelButton(asksIf: isTyped) { dismiss() }
            .keyboardDoneButton()
            .errorAlert($error)
            .milkStorageButton(for: .bottle, birthDate: birthDate)
        }
        .interactiveDismissDisabled(isTyped)
    }

    private var isTyped: Bool { !note.isEmpty }
    /// The one it opened with: bottles arriving meanwhile can change the setting.
    private var unit: VolumeUnit { opened.unit }
    private var milk: Quantity { .milk(unit) }
    private var spokenAmount: String { Spoken.text("\(VolumeUnit.trim(amount)) \(unit.symbol)") }

    private func save() {
        guard !saved else { return }
        var draft = EntryDraft(kind: .bottle, startedAt: when)
        draft.amountML = opened.milliliters(for: amount)
        draft.note = note
        do {
            try onSave(draft)
            saved = true
            dismiss()
        } catch { self.error = SaveTrouble.words(for: error) }
    }
}

// MARK: Nursing

struct NursingSheet: View {
    let onStart: (NursingSide) throws -> Void
    let onSave: (EntryDraft) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .largeTitle) private var bigNumber = 72.0
    @State private var manual: Bool
    @State private var side: NursingSide = Prefs.suggestedNursingSide
    @State private var minutes = 15
    @State private var opened = Date.now
    /// Nil until a time is picked: "already done" means she just finished.
    @State private var chosenStart: Date?
    @State private var note = ""
    @State private var saved = false
    @State private var error: String?

    init(alreadyDone: Bool = false, onStart: @escaping (NursingSide) throws -> Void, onSave: @escaping (EntryDraft) throws -> Void) {
        self.onStart = onStart
        self.onSave = onSave
        _manual = State(initialValue: alreadyDone)
    }

    private var isTyped: Bool { !note.isEmpty }
    private var length: TimeInterval { Double(minutes) * 60 }
    private var start: Date { EntryInput.finishedStart(chosenStart, length: length, now: chosenStart == nil ? opened : .now) }

    var body: some View {
        NavigationStack {
            ScrollView {
            VStack(spacing: 24) {
                Picker("Mode", selection: $manual) {
                    Text("Start timer").tag(false)
                    Text("Already done").tag(true)
                }
                .pickerStyle(.segmented)
                // She just finished, which this sheet can have waited for.
                .onChange(of: manual) { _, _ in opened = .now }

                if manual {
                    Picker("Side", selection: $side) {
                        ForEach(NursingSide.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    HStack(spacing: dynamicTypeSize.isAccessibilitySize ? 16 : 28) {
                        StepButton(symbol: "minus", value: "\(minutes) minutes") { minutes = max(1, minutes - 1) }
                        VStack(spacing: 0) {
                            Text("\(minutes)")
                                .font(.system(size: bigNumber, weight: .bold, design: .rounded))
                                .foregroundStyle(MinaTheme.text)
                                .lineLimit(1)
                                .minimumScaleFactor(0.5)
                                .contentTransition(.numericText())
                                .animation(reduceMotion ? nil : .snappy, value: minutes)
                            Text("minutes").font(.mina(.title3, weight: .medium)).foregroundStyle(MinaTheme.textMuted)
                        }
                        .frame(minWidth: dynamicTypeSize.isAccessibilitySize ? 100 : 130)
                        StepButton(symbol: "plus", value: "\(minutes) minutes") { minutes = min(120, minutes + 1) }
                    }

                    MinuteChips(minutes: $minutes)

                    VStack(spacing: 12) {
                        let started = Binding(get: { start }, set: { chosenStart = $0 }), latest = Date.now.addingTimeInterval(-length)
                        DatePicker("Started", selection: started, in: ...latest, displayedComponents: [.date, .hourAndMinute])
                            .font(.mina(.body))
                        TimeChips(date: started, range: .distantPast ... latest)
                        Divider()
                        TextField("Note (optional)", text: $note).font(.mina(.body))
                        StoolLines(note: note, date: start)
                    }
                    .minaCard()
                } else {
                    VStack(spacing: 6) {
                        Text("Which side first?")
                            .font(.mina(.title3, weight: .semibold))
                        if let last = Prefs.lastNursingSide {
                            Text("Last time ended on the \(last.title.lowercased())")
                                .font(.mina(.subheadline)).foregroundStyle(MinaTheme.textMuted)
                        }
                    }
                    .padding(.top, 8)

                    // Nothing to go by the first time, or after a session on
                    // both sides that doesn't say which was last.
                    let suggested = Prefs.lastNursingSide == nil ? nil : Prefs.suggestedNursingSide
                    let sides = ForEach([NursingSide.left, .right]) { candidate in
                            Button { finish { try onStart(candidate) } } label: {
                                VStack(spacing: 6) {
                                    Image(systemName: candidate == .left ? "arrow.left.circle.fill" : "arrow.right.circle.fill")
                                        .font(.largeTitle)
                                        .accessibilityHidden(true)
                                    Text(candidate.title).font(.mina(.headline))
                                    if candidate == suggested {
                                        Text("suggested").font(.mina(.caption2, weight: .semibold))
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 26)
                                .background(candidate == suggested ? MinaTheme.nursing : MinaTheme.card,
                                            in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(MinaTheme.border, lineWidth: 1))
                                .foregroundStyle(candidate == suggested ? MinaTheme.onFill : MinaTheme.text)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(candidate == suggested ? "Start on the \(candidate.title.lowercased()), suggested" : "Start on the \(candidate.title.lowercased())")
                            .accessibilityInputLabels([candidate.title])
                    }
                    if dynamicTypeSize.isAccessibilitySize {
                        VStack(spacing: 14) { sides }
                    } else {
                        HStack(spacing: 14) { sides }
                    }

                    // The first time. After that they have seen it run.
                    if Prefs.lastNursingSide == nil {
                        Text("The timer keeps running if you leave the app. Switch sides or stop from the Today screen.")
                            .font(.mina(.footnote)).foregroundStyle(MinaTheme.textMuted).multilineTextAlignment(.center)
                    }
                }
            }
            .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .showsNewLines()
            .safeAreaInset(edge: .bottom) {
                // Starting the timer is a tap on her side, with nothing to save.
                if manual { SaveButton(kind: .nursing, action: save).background(MinaTheme.canvas) }
            }
            .minaCanvas()
            .sheetTitle("Nursing")
            .cancelButton(asksIf: isTyped) { dismiss() }
            .errorAlert($error)
        }
        .interactiveDismissDisabled(isTyped)
    }

    private func save() {
        var draft = EntryDraft(kind: .nursing, startedAt: start)
        draft.side = side
        draft.endedAt = start.addingTimeInterval(length)
        draft.note = note
        finish { try onSave(draft) }
    }

    private func finish(_ work: () throws -> Void) {
        guard !saved else { return }
        do {
            try work()
            saved = true
            dismiss()
        } catch { self.error = SaveTrouble.words(for: error) }
    }
}

// MARK: Note

struct NoteSheet: View {
    var isToddler = false
    let onSave: (EntryDraft) throws -> Void
    /// Switched on when it is opened to ask the pediatrician something.
    @State var mark = ""

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var when = Date.now
    @State private var photo: EntryPhoto?
    @State private var preparingPhoto = false
    @State private var saved = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
            VStack(spacing: 20) {
                TextField(TodayLayout.noteExample(isToddler: isToddler), text: $text, axis: .vertical)
                    .accessibilityLabel("Note")
                    .lineLimit(3...8)
                    .font(.mina(.body))
                    .minaCard()
                StoolLines(note: text, date: when)
                ForTheVisitToggle(mark: $mark).minaCard()
                // A photo on its own is a note too: the rash, the diaper for the doctor.
                PhotoAttachment(photo: $photo, preparing: $preparingPhoto, tint: MinaTheme.noteText)
                    .minaCard()
                VStack(spacing: 12) {
                    DatePicker("When", selection: $when, in: ...Date.now.addingTimeInterval(60), displayedComponents: [.date, .hourAndMinute])
                        .font(.mina(.body))
                    TimeChips(date: $when, range: .distantPast ... Date.now)
                }
                .minaCard()
            }
            .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .showsNewLines()
            .safeAreaInset(edge: .bottom) {
                SaveButton(kind: .note, title: preparingPhoto ? "Adding photo…" : nil, action: save)
                    .disabled(preparingPhoto || (text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && photo == nil))
                    .background(MinaTheme.canvas)
            }
            .minaCanvas()
            .sheetTitle("Note")
            .cancelButton(asksIf: isTyped) { dismiss() }
            .keyboardDoneButton()
            .errorAlert($error)
        }
        // Reaching for the top of the screen shouldn't throw a written note away.
        .interactiveDismissDisabled(isTyped)
    }

    private var isTyped: Bool { !text.isEmpty || photo != nil || preparingPhoto }

    private func save() {
        guard !saved else { return }
        var draft = EntryDraft(kind: .note, startedAt: when)
        draft.note = text
        draft.label = mark
        draft.photo = photo
        do {
            try onSave(draft)
            saved = true
            dismiss()
        } catch { self.error = SaveTrouble.words(for: error) }
    }
}

// MARK: Pieces

extension EntryKind {
    var saveTitle: String { "Save \(title.lowercased())" }
}

/// The one Save of a sheet, across the bottom of it: within reach of the thumb of
/// the hand that isn't holding her, and on top of the keyboard while that is up.
/// Put it in a `safeAreaInset`, so that everything in the sheet scrolls clear of it.
struct SaveButton: View {
    let kind: EntryKind
    /// Instead of "Save bottle".
    var title: String?
    let action: () -> Void

    var body: some View {
        let title = self.title ?? kind.saveTitle
        // In a stack, for the background it gets: that goes on under the edge of the
        // screen, and would take the button's own frame along.
        VStack(spacing: 0) {
            Button(action: action) {
                // One line in every text size, or it leaves no room for what is being typed.
                Text(title).font(.mina(.headline)).lineLimit(1).minimumScaleFactor(0.5).frame(maxWidth: .infinity).fillLabel()
            }
            .buttonStyle(.borderedProminent)
            // Not the red of a temperature: that says Delete, and the dark label is 3.9:1 on it.
            .tint(kind == .temperature ? MinaTheme.accent : kind.color)
            .controlSize(.large)
            .accessibilityInputLabels(Spoken.names(ofSave: title))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }
}

/// A number typed on the decimal pad. The value follows every keystroke, so
/// tapping Save with the pad still up saves what is on screen.
struct NumberField: View {
    let title: String
    @Binding var value: Double
    @State private var text = ""

    var body: some View {
        TextField(title, text: $text, prompt: Text("0"))
            // With a prompt, iOS tells VoiceOver the number and not what it is.
            .accessibilityLabel(title)
            .keyboardType(.decimalPad)
            .onAppear { text = EntryInput.text(value) }
            .onChange(of: value) { _, new in
                if (EntryInput.number(text) ?? 0) != new { text = EntryInput.text(new) }
            }
            .onChange(of: text) { old, new in
                // Showing a value rounds it ("4.06" for 120 ml); only typing changes it.
                guard new != EntryInput.text(value) else { return }
                let typed = EntryInput.typed(new, replacing: old)
                if typed.text != new { text = typed.text }
                value = typed.value
            }
    }
}

/// A line under a number: why Save is off, or what the number comes to. Nothing
/// while there is nothing to say.
struct LimitNotice: View {
    let text: String?

    var body: some View {
        if let text {
            Text(text)
                .font(.mina(.footnote))
                .foregroundStyle(MinaTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                // "48 in is 122 cm" would be read as the word "in".
                .accessibilityLabel(Spoken.measures(text))
                .saidAloud(Spoken.measures(text))
        }
    }
}

extension View {
    /// The decimal pad has no return key, so a sheet with a `NumberField` puts
    /// one Done button above the keyboard.
    func keyboardDoneButton() -> some View { modifier(KeyboardDoneButton()) }
}

/// A row with room of its own, and not the keyboard's toolbar: iOS 27 lays that one
/// over the lower half of Save, where a tap then does nothing.
private struct KeyboardDoneButton: ViewModifier {
    @State private var isTyping = false

    func body(content: Content) -> some View {
        let center = NotificationCenter.default
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isTyping {
                    HStack {
                        Spacer()
                        Button("Done") {
                            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                        }
                        .fontWeight(.semibold)
                        .frame(minWidth: 44, minHeight: 44)
                    }
                    .padding(.horizontal, 20)
                    .background(.bar)
                }
            }
            // The fields and not the keyboard, which stays away when another one is connected.
            .onReceive(center.publisher(for: UITextField.textDidBeginEditingNotification)) { _ in isTyping = true }
            .onReceive(center.publisher(for: UITextView.textDidBeginEditingNotification)) { _ in isTyping = true }
            .onReceive(center.publisher(for: UITextField.textDidEndEditingNotification)) { _ in isTyping = false }
            .onReceive(center.publisher(for: UITextView.textDidEndEditingNotification)) { _ in isTyping = false }
    }
}

/// The big number in the bottle sheet: type it on the number pad, or use the
/// buttons either side to nudge it.
struct AmountField: View {
    @Binding var value: Double
    let quantity: Quantity
    @ScaledMetric(relativeTo: .largeTitle) private var bigNumber = 64.0

    var body: some View {
        NumberField(title: "Amount in \(quantity.unit.name)", value: $value)
            .multilineTextAlignment(.center)
            .font(.system(size: bigNumber, weight: .bold, design: .rounded))
            .minimumScaleFactor(0.5)
            .foregroundStyle(MinaTheme.text)
    }
}

/// A row of small buttons that wraps onto more lines when large text would
/// push the last of them off the screen.
struct ChipRow<Content: View>: View {
    @ScaledMetric private var narrowest: Double
    private let content: Content

    /// `narrowest` is the room one button needs, its edges included. With less, the
    /// words in it break: "-30m" was two lines in the bottle sheet.
    init(narrowest: Double = 52, @ViewBuilder content: () -> Content) {
        _narrowest = ScaledMetric(wrappedValue: narrowest, relativeTo: .body)
        self.content = content()
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { content }
            HStack(spacing: 4) { content }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: narrowest), spacing: 8)], spacing: 8) { content }
        }
    }
}

/// What was logged late, put right by taps: 40 minutes ago is three of them, and
/// the wheels of the date picker are hard to turn with a baby on the other arm.
struct TimeChips: View {
    @Binding var date: Date
    let range: ClosedRange<Date>

    var body: some View {
        ChipRow(narrowest: 68) {
            ForEach([-30, -15, -5, 5, 15], id: \.self) { minutes in
                Button { date = EntryInput.moved(date, by: minutes, in: range) } label: {
                    Text(minutes > 0 ? "+\(minutes)m" : "\(minutes)m").frame(minHeight: 30)
                }
                .buttonStyle(.bordered).tint(MinaTheme.textMuted).font(.mina(.subheadline, weight: .semibold))
                .disabled(!EntryInput.canMove(date, by: minutes, in: range))
                .accessibilityLabel(minutes > 0 ? "\(minutes) minutes later" : "\(-minutes) minutes earlier")
                .accessibilityInputLabels([minutes > 0 ? "Plus \(minutes)" : "Minus \(-minutes)"])
                .accessibilityValue(Format.time(date))
            }
        }
    }
}

/// The usual lengths of a nursing session, one tap each.
struct MinuteChips: View {
    @Binding var minutes: Int

    var body: some View {
        ChipRow {
            ForEach([5, 10, 15, 20, 30], id: \.self) { pick in
                Button { minutes = pick } label: { Text("\(pick)").frame(minWidth: 24, minHeight: 30) }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("\(pick) minutes")
                    .accessibilityAddTraits(minutes == pick ? .isSelected : [])
                    .tint(minutes == pick ? MinaTheme.nursingText : MinaTheme.textMuted)
                    .font(.mina(.body, weight: .semibold))
            }
        }
    }
}

/// "15 min" beside its own buttons, by name for VoiceOver: "Length, 15 minutes".
struct MinuteStepper: View {
    @Binding var minutes: Int
    let most: Int

    var body: some View {
        Stepper("\(minutes) min", value: $minutes, in: 1...most)
            .accessibilityLabel("Length")
            .accessibilityValue(Format.count(minutes, "minute"))
    }
}

struct StepButton: View {
    let symbol: String
    /// What the number is now, so VoiceOver hears each tap land.
    let value: String
    let action: () -> Void
    /// Grows with the text, but never so far that two of them crowd the number out.
    @ScaledMetric(relativeTo: .title2) private var scaled = 60.0
    private var size: CGFloat { min(scaled, 72) }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title2.weight(.bold))
                .frame(width: size, height: size)
                .background(MinaTheme.cardTint, in: Circle())
                .foregroundStyle(MinaTheme.text)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(symbol == "minus" ? "Less" : "More")
        .accessibilityInputLabels(symbol == "minus" ? ["Minus", "Less"] : ["Plus", "More"])
        .accessibilityValue(value)
    }
}

// MARK: Editor

/// The entry a sheet has open. An entry that is deleted loses its own id, and
/// SwiftUI takes another id for another entry: when the partner deleted it, the
/// sheet closed with what was typed, and an empty one opened in its place.
struct EditedEntry: Identifiable {
    let entry: LogEntry
    var id: NSManagedObjectID { entry.objectID }
}

extension View {
    func entryEditor(_ entry: Binding<LogEntry?>) -> some View {
        sheet(item: Binding<EditedEntry?>(get: { entry.wrappedValue.map { EditedEntry(entry: $0) } }, set: { entry.wrappedValue = $0?.entry })) { edited in
            EntryEditor(entry: edited.entry).minaSheet()
        }
    }
}

/// Edits any entry. Works on a local draft so Cancel really cancels.
struct EntryEditor: View {
    @ObservedObject var entry: LogEntry

    @Environment(\.managedObjectContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var draft: EntryDraft
    @State private var amountDisplay: Double
    @State private var minutes: Int
    @State private var ongoing: Bool
    @State private var wake: Date?
    @State private var confirmDelete = false
    @State private var error: String?
    @State private var preparingPhoto = false
    @State private var saved = 0
    @State private var growth: GrowthInput
    @State private var temperature: Double
    @State private var stashAdding: Bool
    @State private var solidFood: String
    @State private var solidAllergens: Set<String>

    /// The entry when the editor opened. Save writes what differs from it, so
    /// what the other phone changed meanwhile stays.
    @State private var opened: EntryDraft
    /// How the fields showed it. What nobody touched keeps its exact value: the
    /// seconds of a session, the milliliters behind "4.06".
    @State private var original: (minutes: Int, length: TimeInterval, running: Bool, volume: EntryInput.Volume)
    private var unit: VolumeUnit { original.volume.unit }
    /// When the editor opened, or the latest time in the entry if that is later.
    private let openedLatest: Date
    private let canStillBeAsleep: Bool
    /// This parent may look at the entry, and nothing done to it here can be saved.
    private let isViewOnly: Bool

    private static let commonAllergens = ["Milk", "Egg", "Peanut", "Tree nut", "Soy", "Wheat", "Sesame", "Fish", "Shellfish"]

    init(entry: LogEntry) {
        _entry = ObservedObject(wrappedValue: entry)
        // Read once: a session that ends a moment after `openedLatest` has to
        // start a moment earlier, and would look corrected.
        let now = Date.now
        let (draft, running) = EntryDraft.opening(entry, now: now)
        _draft = State(initialValue: draft)
        _opened = State(initialValue: draft)
        let volume = EntryInput.Volume(ml: draft.amountML)
        _amountDisplay = State(initialValue: volume.shown)
        openedLatest = max(now, draft.startedAt, draft.endedAt ?? .distantPast)
        canStillBeAsleep = Logbook.shared.canStillBeAsleep(entry)
        isViewOnly = entry.baby.map(PersistenceController.shared.isViewOnly) ?? false
        let session = EntryInput.session(from: draft.startedAt, to: draft.endedAt ?? (running ? now : draft.startedAt))
        _minutes = State(initialValue: session.minutes)
        _original = State(initialValue: (minutes: session.minutes, length: session.length, running: running, volume: volume))
        _ongoing = State(initialValue: running)
        _growth = State(initialValue: GrowthInput(grams: draft.weightGrams, lengthCM: draft.lengthCM, headCM: draft.headCM, unit: Prefs.bodyUnit))
        _temperature = State(initialValue: EntryInput.reading(celsius: draft.temperatureC, imperial: Prefs.bodyUnit.isImperial))
        _stashAdding = State(initialValue: draft.amountML >= 0)
        let solid = SolidMetadata.decode(draft.label)
        _solidFood = State(initialValue: solid.food)
        _solidAllergens = State(initialValue: Set(solid.allergens))
    }

    var body: some View {
        NavigationStack {
            // No heading over a section that would only say the title of the sheet again.
            Form {
                if isViewOnly { Text("You can only view this log, so changes here can't be saved.").foregroundStyle(MinaTheme.textSecondary) }
                Section {
                    DatePicker(startTitle, selection: startBinding, in: ...latest, displayedComponents: [.date, .hourAndMinute])
                    TimeChips(date: startBinding, range: .distantPast ... latest.addingTimeInterval(-finishedLength))
                }
                switch draft.kind {
                case .bottle:
                    Section("Amount") {
                        HStack {
                            NumberField(title: "Amount in \(amount.unit.name)", value: $amountDisplay)
                                .font(.mina(.title2, weight: .semibold))
                            Text(unit.symbol).foregroundStyle(MinaTheme.textMuted).accessibilityHidden(true)
                            Stepper("Amount", value: $amountDisplay, in: amount.steps(from: amountDisplay), step: amount.step).labelsHidden()
                                .accessibilityValue(Spoken.amount(amountDisplay, amount))
                        }
                        LimitNotice(text: amount.problem(amountDisplay, opened: original.volume.shown)
                            ?? amount.inOtherUnit(amountDisplay, opened: original.volume.shown, birthDate: entry.baby?.birthDate, on: start))
                        ChipRow {
                            ForEach(unit.quickPicks, id: \.self) { pick in
                                Button { amountDisplay = pick } label: { Text(VolumeUnit.trim(pick)).frame(minWidth: 24, minHeight: 30) }
                                    .buttonStyle(.bordered).tint(amountDisplay == pick ? MinaTheme.bottleText : MinaTheme.textMuted).font(.mina(.subheadline, weight: .semibold))
                                    .accessibilityLabel("\(VolumeUnit.trim(pick)) \(unit.symbol == "oz" ? "ounces" : "milliliters")")
                                    .accessibilityAddTraits(amountDisplay == pick ? .isSelected : [])
                            }
                        }
                    }
                case .nursing:
                    Section {
                        if original.running { Toggle("Still nursing", isOn: ongoingBinding) }
                        // A running timer that has switched already knows both sides.
                        if !original.running || opened.side != .both {
                            Picker("Side", selection: Binding(get: { draft.side ?? .left }, set: { draft.side = $0 })) {
                                ForEach(sides) { Text($0.title).tag($0) }
                            }
                            .pickerStyle(.segmented)
                        }
                        if !ongoing {
                            MinuteStepper(minutes: $minutes, most: 120)
                            // A timer left running overnight is a long way to step back.
                            MinuteChips(minutes: $minutes)
                        }
                    }
                case .diaper:
                    Section {
                        Picker("Type", selection: Binding(get: { draft.diaper ?? .wet }, set: { draft.diaper = $0 })) {
                            ForEach(DiaperKind.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                case .sleep:
                    Section {
                        if canStillBeAsleep { Toggle("Still asleep", isOn: ongoingBinding) }
                        if !ongoing {
                            let start = self.start
                            let end = Binding(get: { max(start, wake ?? opened.endedAt ?? start) }, set: { wake = $0 })
                            DatePicker("Woke up", selection: end, in: start...max(start, latest), displayedComponents: [.date, .hourAndMinute])
                            TimeChips(date: end, range: start...max(start, latest))
                        }
                    }
                case .pumping:
                    Section {
                        MeasureRow(title: "Amount", quantity: amount, value: $amountDisplay, opened: original.volume.shown)
                        Picker("Side", selection: Binding(get: { draft.side ?? .both }, set: { draft.side = $0 })) {
                            ForEach(NursingSide.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                case .stash:
                    Section {
                        Picker("Action", selection: $stashAdding) {
                            Text("Add").tag(true)
                            Text("Use").tag(false)
                        }
                        .pickerStyle(.segmented)
                        MeasureRow(title: "Amount", quantity: amount, value: $amountDisplay, opened: original.volume.shown)
                    }
                case .solid:
                    Section {
                        TextField("Food", text: $solidFood)
                        FoodLines(notices: FoodAdvice.notices(for: solidFood, names: names, birthDate: entry.baby?.birthDate, on: start))
                    }
                    Section("Common allergens") {
                        ForEach(Self.commonAllergens, id: \.self) { allergen in
                            Toggle(allergen, isOn: Binding(get: { solidAllergens.contains(allergen) }, set: { on in
                                if on { solidAllergens.insert(allergen) } else { solidAllergens.remove(allergen) }
                            }))
                        }
                    }
                case .tummyTime:
                    Section { MinuteStepper(minutes: $minutes, most: 60) }
                case .medicine:
                    Section {
                        TextField("Name and dose", text: $draft.label).autocorrectionDisabled()
                        FoodLines(notices: [FoodAdvice.honey(inMedicine: draft.label, names: names, birthDate: entry.baby?.birthDate, on: start)].compactMap { $0 })
                    }
                case .growth:
                    GrowthFields(growth: $growth, birthDate: entry.baby?.birthDate, baby: entry.baby, edited: entry, date: start)
                case .temperature:
                    TemperatureFields(temperature: $temperature, unit: growth.unit, opened: openedTemperature, birthDate: entry.baby?.birthDate, date: start)
                case .milestone:
                    Section {
                        if opened.isTick { Text(opened.label) } else { TextField("What she did", text: $draft.label) }
                    }
                case .vaccine, .checkup:
                    Section {
                        if opened.isTick { Text(opened.label) } else { TextField("Name", text: $draft.label) }
                    }
                case .note, .bath:
                    EmptyView()
                }
                Section {
                    TextField(draft.kind == .note ? "Note" : "Note (optional)", text: $draft.note, axis: .vertical).lineLimit(1...6)
                    StoolLines(note: draft.note, diaper: draft.kind == .diaper ? draft.diaper : nil, baby: entry.baby, date: start)
                }
                if entry.kindRaw == EntryKind.note.rawValue { ForTheVisitToggle(mark: $draft.label) }
                if draft.kind == .note || draft.kind == .milestone {
                    Section("Photo") {
                        PhotoAttachment(photo: $draft.photo, preparing: $preparingPhoto, tint: draft.kind == .milestone ? MinaTheme.warningText : MinaTheme.noteText)
                    }
                }
                if !isViewOnly {
                    Section {
                        // On the button: an iPad opens it as a bubble pointing at what it is on, and
                        // on the whole form that was the middle of the sheet.
                        Button("Delete entry", role: .destructive) { confirmDelete = true }
                            .confirmationDialog("Delete this entry?", isPresented: $confirmDelete, titleVisibility: .visible) {
                                Button("Delete", role: .destructive) {
                                    do { try Logbook.shared.delete(entry, in: context) } catch LogbookError.entryGone {} catch { self.error = SaveTrouble.words(for: error); return }
                                    dismiss()
                                    Announce.say("\(opened.kind.title) deleted", after: Announce.afterASheet)
                                }
                            } message: {
                                Text(BeforeTheTap.deleteEntry(hasPhoto: entry.photoThumb != nil))
                            }
                    }
                }
            }
            .showsNewLines()
            .safeAreaInset(edge: .bottom) {
                if !isViewOnly {
                    SaveButton(kind: draft.kind, title: preparingPhoto ? "Adding photo…" : "Save changes", action: save)
                        .disabled(preparingPhoto || !hasValue)
                        .background(.bar)
                }
            }
            .sheetTitle("Edit \(draft.kind.title.lowercased())", for: entry.baby)
            .cancelButton(asksIf: isTyped) { dismiss() }
            .keyboardDoneButton()
            .sensoryFeedback(.success, trigger: saved)
            .errorAlert($error)
        }
        .interactiveDismissDisabled(isTyped)
    }

    private var names: [String] { ((try? context.fetch(Baby.request())) ?? []).compactMap(\.name) }

    // MARK: Times

    /// Nothing can be moved past this.
    private var latest: Date { EntryInput.latest(openedLatest, now: .now) }

    private var startTitle: String {
        switch draft.kind {
        case .sleep: return "Fell asleep"
        case .nursing: return "Started"
        default: return "When"
        }
    }

    /// What the picker shows and Save writes: a start that has happened, early
    /// enough that a finished session is over by now.
    private var start: Date { EntryInput.finishedStart(draft.startedAt, length: finishedLength, now: latest) }
    private var finishedLength: TimeInterval { draft.kind == .tummyTime || (draft.kind == .nursing && !ongoing) ? length : 0 }

    private var startBinding: Binding<Date> { Binding(get: { start }, set: { draft.startedAt = $0 }) }

    /// Switched off, she stopped just now. The editor may have been open since
    /// she started, and her start may have been corrected in it.
    private var ongoingBinding: Binding<Bool> {
        Binding(get: { ongoing }, set: { isOngoing in
            if !isOngoing, opened.endedAt == nil {
                let now = Date.now
                let session = EntryInput.session(from: start, to: now)
                minutes = session.minutes
                original.minutes = session.minutes
                original.length = session.length
                wake = now
            }
            ongoing = isOngoing
        })
    }

    private var sides: [NursingSide] { original.running ? [.left, .right] : NursingSide.allCases }

    private var length: TimeInterval { minutes == original.minutes ? original.length : Double(minutes) * 60 }

    // MARK: Actions

    /// Whether the edit still says something. An entry that arrived without its
    /// amount (an old import) can keep going without one.
    private var hasValue: Bool {
        switch draft.kind {
        case .bottle: return (amountDisplay > 0 || draft.amountML <= 0) && takesAmount
        case .pumping: return takesAmount
        case .stash: return (amountDisplay > 0 || draft.amountML == 0) && takesAmount
        case .growth: return growth.isWithinLimits && (!growth.isEmpty || growth == GrowthInput(unit: growth.unit))
        case .temperature: return Quantity.temperature(growth.unit).takes(temperature, opened: openedTemperature)
        default: return true
        }
    }

    /// Words, or a picture, that would be gone with the sheet.
    private var isTyped: Bool {
        if preparingPhoto || draft.note != opened.note || draft.hasNewPhoto(since: opened) { return true }
        switch draft.kind {
        case .solid: return solidFood != SolidMetadata.decode(opened.label).food
        case .medicine, .milestone, .vaccine, .checkup, .note: return draft.label != opened.label
        default: return false
        }
    }

    private var amount: Quantity { draft.kind == .stash ? .stash(unit) : .milk(unit) }
    private var takesAmount: Bool { amount.takes(amountDisplay, opened: original.volume.shown) }

    private var openedTemperature: Double { EntryInput.reading(celsius: draft.temperatureC, imperial: growth.unit.isImperial) }
    private var temperatureChanged: Bool { EntryInput.tenths(temperature) != openedTemperature }

    private func save() {
        guard saved == 0 else { return }
        do {
            try Logbook.shared.update(entry, from: opened, to: edited, stopNursingAt: ongoing ? nil : start.addingTimeInterval(length), in: context)
            saved &+= 1
            dismiss()
            Announce.say("Saved", after: Announce.afterASheet)
        } catch { self.error = SaveTrouble.words(for: error) }
    }

    /// The draft with everything on screen in it.
    private var edited: EntryDraft {
        var final = draft
        final.startedAt = start
        switch draft.kind {
        case .bottle, .pumping, .stash:
            let amount = original.volume.milliliters(amountDisplay)
            final.amountML = draft.kind == .stash && !stashAdding ? -amount : amount
        case .solid: final.label = SolidMetadata.encode(food: solidFood, allergens: Array(solidAllergens))
        case .tummyTime: final.endedAt = start.addingTimeInterval(length)
        case .nursing where original.running: break // `Logbook.update` stops it, or moves the side log along.
        case .nursing:
            final.endedAt = start.addingTimeInterval(length)
            // "left 8m · right 6m" no longer describes a session whose minutes or side changed.
            if minutes != original.minutes || draft.side != opened.side { final.label = "" }
        case .sleep: final.editSleep(ongoing: ongoing, wake: wake, latest: latest)
        case .growth:
            final.weightGrams = growth.grams
            final.lengthCM = growth.lengthCM
            final.headCM = growth.headCM
        case .temperature:
            if temperatureChanged { final.temperatureC = Measure.celsius(fromDisplay: EntryInput.tenths(temperature), unit: growth.unit) }
        case .diaper, .note, .medicine, .bath, .milestone, .vaccine, .checkup: break
        }
        return final
    }
}
