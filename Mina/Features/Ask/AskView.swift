import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif

/// One turn in the chat. The reply is filled in as the model streams it.
private struct AskMessage: Identifiable {
    enum Role { case you, mina }
    let id = UUID()
    let role: Role
    var text: String
    /// Whom to call for what may have happened, above everything else.
    var emergencies: [Emergencies.Topic] = []
    /// The guide's own lines when the question was about a warning sign.
    var help: [String] = []
    /// What the Guide says to keep from her for now, of the foods asked about.
    var foods: [String] = []
    /// And what it says about how she sleeps.
    var sleep: [String] = []
    /// How long milk keeps.
    var milk: [String] = []
    /// What parents ask most, answered in the Guide. Without the model also what the Guide says at her age.
    var answers: [AskQuestions.Answer] = []
    /// Under those on her crying, her last feed and sleep and a temperature from today.
    var latest: AskLatest.Found?
    /// What the lists say she might be doing, and what to do if she isn't.
    var notYet: [String] = []
    /// The guide's whole list, when there was no model and no line matched.
    var list: [String] = []
    var ideas: [String] = []
    /// Research notes, as written. Under a model's answer, how sure they are
    /// doesn't then depend on how it put them.
    var notes: [Development.Note] = []
    /// None of the reply came from the model: it's the guide's, or says why there is none.
    var fromGuide = false
    var streaming = false
    var error: String?
    /// When the log was read for it. Mina can be opened on this chat hours later,
    /// and "she ate 20 minutes ago" looks the same then.
    var readAt: Date?

    /// What the speaker reads, in the order it's shown. After an answer, a note
    /// is only named, with how far to trust it.
    var aloud: String {
        var parts = emergencies.flatMap(\.aloud) + help
        for answer in answers { parts += [answer.title] + answer.lines }
        if let latest { parts.append(latest.spoken) }
        parts += foods + sleep + milk + notYet
        parts.append(text)
        parts += list + ideas
        for note in notes {
            let isNamed = !fromGuide && error == nil
            parts.append(isNamed ? "\(note.title): \(note.evidence.rawValue)." : "\(note.title). \(AskDevelopment.inFull(note))")
        }
        return parts.joined(separator: " ")
    }
}

struct AskView: View {
    @ObservedObject var baby: Baby

    @Environment(\.managedObjectContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StoredVolumeUnit private var unit
    @FetchRequest(fetchRequest: Baby.request(), animation: .default) private var babies: FetchedResults<Baby>
    @State private var question = ""
    /// What was in the composer when dictation began; the spoken words follow it.
    @State private var typed = ""
    @State private var messages: [AskMessage] = []
    /// Why there are no answers from the log on this phone right now. Ask still
    /// looks things up in the guide then, and says that's all it is doing.
    @State private var unavailable: String?
    @State private var revision = 0
    @State private var answering: Task<Void, Never>?
    @StateObject private var dictation = Dictation()
    @StateObject private var speaker = Speaker()
    @AppStorage(Speaker.key, store: Prefs.defaults) private var speaks = false
    @FocusState private var composing: Bool
    @State private var showingEmergencies = false
    /// The answer VoiceOver is taken to.
    @AccessibilityFocusState private var reading: UUID?

    private let starters = ["How is her sleep trending?", "Is she eating enough for her age?", "Anything I should mention to the pediatrician?", "What was her longest stretch this week?"]
    private static let bottom = "ask-bottom"
    /// The guide's reply is there all at once and can be longer than the screen,
    /// and whom to call must not scroll away as an answer grows under it.
    private var readsFromTheTop: Bool { messages.last.map { $0.fromGuide || !$0.emergencies.isEmpty } ?? false }
    private static let stopped = "Stopped."

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                toEmergencies
                transcript
                composer
            }
            .background(MinaTheme.canvas.ignoresSafeArea())
            .navigationTitle(babies.count > 1 ? "Ask about \(baby.displayName)" : "Ask")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .navigationDestination(isPresented: $showingEmergencies) { EmergenciesView(stage: baby.guideStage(), ageDays: baby.ageDays(), name: babies.count > 1 ? baby.displayName : nil) }
            .onAppear { checkAvailability(); AskPatterns.prepare() }
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .active: checkAvailability()   // Back from turning Apple Intelligence on in Settings.
                case .background: dictation.stop()
                default: break
                }
            }
            .onChange(of: dictation.state) { was, now in heard(now, after: was) }
            .onChange(of: dictation.problem) { _, problem in
                guard let problem else { return }
                messages.append(AskMessage(role: .mina, text: "", error: problem))
                readLast()
                dictation.problem = nil   // so the same problem shows again next time
            }
        }
        // Of Ask itself: an answer goes on while Emergencies is open over the chat.
        .onDisappear { stop(); dictation.stop(); speaker.stop() }
    }

    /// Whom to call, a tap away from every question and before the first one. It never
    /// scrolls, and nothing that was typed decides whether it is there. One line in every
    /// text size, so it leaves room for the chat with the keyboard up.
    private var toEmergencies: some View {
        VStack(spacing: 0) {
            emergenciesButton
            MinaTheme.border.frame(height: 1)
        }
        // On the stack: a color goes up behind the title, and on the button it took the
        // button's frame along. Its middle, where Switch Control taps, was the title.
        .background(MinaTheme.card)
    }

    private var emergenciesButton: some View {
        Button {
            dictation.stop()
            speaker.stop()
            composing = false
            showingEmergencies = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "phone.fill").font(.footnote.weight(.semibold)).accessibilityHidden(true)
                ViewThatFits(in: .horizontal) {
                    Text("Emergencies: whom to call")
                    Text("Emergencies").minimumScaleFactor(0.5)
                }
                .font(.mina(.subheadline, weight: .semibold))
                .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).accessibilityHidden(true)
            }
            .foregroundStyle(MinaTheme.dangerText)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .readableWidth()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Emergencies: whom to call")
    }

    // MARK: - Transcript

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if let unavailable { notice("Answers from her log need Apple Intelligence. \(unavailable)") }
                    if messages.isEmpty { emptyState }
                    ForEach(messages) { message in
                        AskMessageRow(message: message, reading: $reading).id(message.id)
                    }
                    Color.clear.frame(height: 1).id(Self.bottom)
                }
                .padding(.horizontal, 18)
                .padding(.top, 18)
                .padding(.bottom, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .readableWidth()
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: messages.count) { _, _ in
                let top = readsFromTheTop ? messages.dropLast().last?.id : nil
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                    if let top { proxy.scrollTo(top, anchor: .top) } else { proxy.scrollTo(Self.bottom, anchor: .bottom) }
                }
            }
            // Streaming snapshots arrive faster than an animation can settle,
            // so the follow is unanimated — that reads as smooth, not jittery.
            .onChange(of: revision) { _, _ in if !readsFromTheTop { proxy.scrollTo(Self.bottom, anchor: .bottom) } }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(unavailable == nil ? "On-device · Apple Intelligence" : "When to get help", systemImage: unavailable == nil ? "sparkles" : "phone.fill")
                .font(.mina(.caption, weight: .semibold))
                .foregroundStyle(unavailable == nil ? MinaTheme.accentText : MinaTheme.dangerText)
            Text(unavailable == nil ? "Answers come from Apple's on-device model using only this log and the guide. Nothing leaves your phone."
                 : "You can still type or say what's worrying you, or ask how to help her learn, and Mina shows what the Guide says about it. Nothing leaves your phone. \(AskSafety.ifWorried)")
                .font(.mina(.footnote))
                .foregroundStyle(MinaTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            AskFlow(spacing: 8) {
                ForEach((unavailable == nil ? starters : AskSafety.starters) + [AskDevelopment.starter], id: \.self) { starter in
                    Button { ask(starter) } label: {
                        Text(starter)
                            .font(.mina(.subheadline))
                            .foregroundStyle(MinaTheme.text)
                            .multilineTextAlignment(.leading)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .background(MinaTheme.card, in: Capsule())
                            .overlay(Capsule().strokeBorder(MinaTheme.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Ask: \(starter)")
                    .accessibilityInputLabels([starter])
                }
            }
            .padding(.top, 4)
        }
    }

    private func notice(_ text: String) -> some View {
        Label(text, systemImage: "info.circle")
            .font(.mina(.footnote))
            .foregroundStyle(MinaTheme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .minaCard(padding: 12)
    }

    // MARK: - Composer

    private var composer: some View {
        VStack(spacing: 0) {
            TextField(unavailable == nil ? "Ask about her log…" : "What's worrying you?", text: $question, axis: .vertical)
                .lineLimit(1...5)
                .focused($composing)
                .font(.mina(.body))
                .foregroundStyle(MinaTheme.text)
                .tint(MinaTheme.accent)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                .accessibilityLabel("Question")
                .accessibilityInputLabels(["Question", unavailable == nil ? "Ask about her log" : "What's worrying you"])
            HStack(alignment: .bottom, spacing: 4) {
                Button { newChat() } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(MinaTheme.textSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .disabled(messages.isEmpty && question.isEmpty)
                .accessibilityLabel("New chat")

                Button {
                    speaks.toggle()
                    if !speaks { speaker.stop() }
                    else if let last = messages.last(where: { $0.role == .mina && !$0.text.isEmpty }), !streaming { speaker.speak(last.aloud) }
                } label: {
                    Image(systemName: speaks ? "speaker.wave.2.fill" : "speaker.slash")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(speaks ? MinaTheme.accent : MinaTheme.textSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(speaks ? "Stop reading answers aloud" : "Read answers aloud")

                Button {
                    speaker.stop()   // or the microphone hears the answer
                    if !dictation.listening { typed = question.trimmingCharacters(in: .whitespacesAndNewlines) }
                    dictation.toggle()
                } label: {
                    Image(systemName: dictation.listening ? "mic.fill" : "mic")
                        .font(.body.weight(.medium))
                        .foregroundStyle(dictation.listening ? Color.white : MinaTheme.textSecondary)
                        .frame(width: 36, height: 36)
                        .background(dictation.listening ? MinaTheme.danger : Color.clear, in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .disabled(streaming)
                .accessibilityLabel(dictation.listening ? "Stop dictating" : "Dictate a question")

                Spacer(minLength: 4)

                Button { streaming ? stop() : ask(question) } label: {
                    Image(systemName: streaming ? "stop.fill" : "arrow.up")
                        .font((streaming ? Font.footnote : .body).weight(.semibold))
                        .foregroundStyle(sendEnabled ? MinaTheme.onFill : MinaTheme.textMuted)
                        .frame(width: 36, height: 36)
                        .background(sendEnabled ? MinaTheme.accent : MinaTheme.border, in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .disabled(!sendEnabled)
                .accessibilityLabel(streaming ? "Stop answering" : "Send question")
                .keyboardShortcut(.return, modifiers: .command)
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 4)
        }
        .buttonStyle(.plain)
        .padding(.top, 2)
        .background(MinaTheme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(MinaTheme.border, lineWidth: 1))
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .readableWidth()
        .background(MinaTheme.canvas.ignoresSafeArea(.container, edges: .bottom))
    }

    /// Words fill the composer as they come; with the speaker on, a finished question sends itself.
    private func heard(_ now: Dictation.State, after was: Dictation.State) {
        guard now.listening || now.complete else { return }
        var text = question
        if !now.text.isEmpty, now.text != was.text {
            text = typed.isEmpty ? now.text : typed + " " + now.text
            question = text
        }
        if was.listening, !now.listening, speaks { ask(text) }
    }

    private var sendEnabled: Bool {
        if streaming { return true }
        return !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - Asking

    private var streaming: Bool { messages.contains { $0.streaming } }

    private func checkAvailability() {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available: unavailable = nil
            case .unavailable(let reason):
                switch reason {
                case .deviceNotEligible: unavailable = "It takes an iPhone 15 Pro or newer, or an iPad that can run it."
                case .appleIntelligenceNotEnabled: unavailable = "You can turn it on in Settings."
                case .modelNotReady: unavailable = "Its model is still downloading, so try again in a bit."
                @unknown default: unavailable = "It isn't available right now."
                }
            }
            return
        }
        #endif
        unavailable = "It comes with iOS 26, on an iPhone 15 Pro or newer or an iPad that can run it."
    }

    /// Everything the model gets to see, read from the log as it is right now.
    private func instructions(after turns: [(question: String, answer: String)], development: AskDevelopment.Found?, atHerAge: [String], emergency: Bool, food: Bool, sleep: Bool) throws -> String {
        let entries = try AskContext.entries(for: baby, in: context)
        let data = AskContext.build(babyName: baby.displayName, birthDate: baby.birthDate, entries: entries, unit: unit, custom: Logbook.shared.goals(setFor: baby, in: context), development: development, atHerAge: atHerAge, in: .current)
        return AskContext.prompt(data: data, after: turns, development: development, emergency: emergency, food: food, sleep: sleep)
    }

    /// Question and answer pairs so far, for the model. A question that got no
    /// answer, or only the guide's lines before there was a model, is left out.
    private var turns: [(question: String, answer: String)] {
        zip(messages, messages.dropFirst())
            .filter { $0.role == .you && $1.role == .mina && !$1.text.isEmpty && $1.text != Self.stopped && !$1.fromGuide }
            .map { (question: $0.text, answer: $1.text) }
    }

    /// Her last feed and sleep, for under the Guide's lines on crying. Always of the child on screen.
    private func inTheLogNow() -> AskLatest.Found? {
        guard let entries = try? context.fetch(LogEntry.request(for: baby, from: AskLatest.start())) else { return nil }
        return AskLatest.find(in: entries, name: babies.count > 1 ? baby.displayName : nil, birthDate: baby.birthDate)
    }

    private func ask(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !streaming else { return }
        dictation.stop()
        speaker.stop()
        question = ""
        composing = false
        let earlier = turns
        messages.append(AskMessage(role: .you, text: trimmed))
        let other = AskOtherChild.named(in: trimmed, among: Array(babies), shown: baby), stage = (other ?? baby).guideStage(), ageDays = (other ?? baby).ageDays(), region = HelpRegion.current
        let development = AskDevelopment.find(for: trimmed, birthDate: (other ?? baby).birthDate, in: region)
        let foods = FoodAdvice.lines(for: trimmed, names: babies.compactMap(\.name), birthDate: (other ?? baby).birthDate)
        let emergencies = AskEmergencies.topics(for: trimmed, ageDays: ageDays, in: region)
        let sleep = AskSleep.lines(for: trimmed, birthDate: (other ?? baby).birthDate, isEmergency: !emergencies.isEmpty)
        let milk = AskMilk.lines(for: trimmed, birthDate: (other ?? baby).birthDate, isEmergency: !emergencies.isEmpty, hasSigns: AskSafety.hasSigns(trimmed, stage: stage, in: region))
        var answers = AskQuestions.answers(for: trimmed, birthDate: (other ?? baby).birthDate, isEmergency: !emergencies.isEmpty, in: region)
        let atHerAge = answers.isEmpty && development == nil ? AskAtHerAge.lines(for: trimmed, stage: stage, isEmergency: !emergencies.isEmpty, in: region) : []
        // Under the lines on how long milk keeps the model could still write "up to 12 months", so they are the whole answer. So are those to what parents ask most.
        guard unavailable == nil, development?.asWritten != true, milk.isEmpty, answers.isEmpty, other == nil || development == nil else {
            // The model gets them with its notes.
            if unavailable != nil, !atHerAge.isEmpty { answers = [AskQuestions.Answer(title: AskAtHerAge.title, lines: atHerAge)] }
            let found = AskSafety.guideReply(for: trimmed, stage: stage, ageDays: ageDays, development: development, foods: foods, sleep: sleep, milk: milk, answers: answers, in: region)
            let latest = other == nil && found.emergencies.isEmpty && AskLatest.isFor(trimmed, answers: answers) ? inTheLogNow() : nil
            var help = found.help
            // A fever she had today comes first, whatever she cries about.
            if let advice = latest?.advice, !help.contains(advice) { help = [advice] + help.filter { $0 != AskSafety.ifWorried } }
            let reply = AskMessage(role: .mina, text: found.text, emergencies: found.emergencies, help: help, foods: foods, sleep: sleep, milk: milk, answers: answers, latest: latest, notYet: found.notYet, list: found.list, ideas: found.ideas, notes: found.notes, fromGuide: true)
            messages.append(reply)
            readLast()
            if speaks { speaker.speak(reply.aloud) }
            return
        }
        let help = AskSafety.aboveTheAnswer(to: trimmed, stage: stage, emergencies: emergencies, in: region)
        if let other {
            let reply = AskMessage(role: .mina, text: AskOtherChild.reply(about: other, over: baby), emergencies: emergencies, help: help, foods: foods, sleep: sleep, fromGuide: true)
            messages.append(reply)
            readLast()
            if speaks { speaker.speak(reply.aloud) }
            return
        }
        let reply = AskMessage(role: .mina, text: "", emergencies: emergencies, help: help, foods: foods, sleep: sleep, notes: development?.notes ?? [], streaming: true, readAt: .now)
        messages.append(reply)
        readLast()
        answering = Task { @MainActor in
            #if canImport(FoundationModels)
            if #available(iOS 26.0, *) {
                do {
                    // The model has the rectal limit only, and could call 99.5 under her arm no fever.
                    let given = try instructions(after: earlier, development: development, atHerAge: atHerAge, emergency: !emergencies.isEmpty || help.contains(Guidance.armpitFeverUnderThreeMonths), food: !foods.isEmpty, sleep: !sleep.isEmpty)
                    let session = LanguageModelSession(instructions: given)
                    // Each snapshot carries the whole answer so far, not a
                    // delta — assign it, don't append it.
                    for try await snapshot in session.streamResponse(to: trimmed) {
                        if Task.isCancelled { return }
                        update(reply.id) { $0.text = snapshot.content }
                        revision &+= 1
                    }
                    finish(reply.id)
                } catch {
                    finish(reply.id, error: "Couldn't answer that: \(error.localizedDescription)\n\(AskSafety.whoToCall(emergencies, in: region))")
                }
                return
            }
            #endif
            finish(reply.id, error: "Answers from her log need iOS 26 and Apple Intelligence.")
        }
    }

    /// Takes VoiceOver to the top of the newest answer, where whom to call is. It
    /// stayed on Send, with nothing said, however much had come up above it.
    private func readLast() {
        guard let id = messages.last?.id else { return }
        Task { @MainActor in
            // The keyboard goes down and the row scrolls in first.
            try? await Task.sleep(for: .seconds(Announce.afterATap))
            if messages.last?.id == id { reading = id }
        }
    }

    /// Ends a reply and reads it aloud: the guide's lines and notes even if the
    /// model failed or refused, which it can for a medical question. `stop()` may have
    /// settled the reply already, or a new chat cleared it: then this does
    /// nothing, so a cancelled answer winding down can't cut off or speak over
    /// the one that replaced it, or talk after Ask has closed.
    private func finish(_ id: UUID, error: String? = nil) {
        guard let reply = messages.first(where: { $0.id == id }), reply.streaming else { return }
        update(id) { $0.streaming = false; $0.error = error }
        // Not over the lines on whom to call, which may still be read out.
        if !speaks || error != nil { Announce.say(error ?? "The answer is ready", firmly: false) }
        if speaks, error == nil || !reply.emergencies.isEmpty || !reply.help.isEmpty || !reply.foods.isEmpty || !reply.sleep.isEmpty || !reply.notes.isEmpty, let ended = messages.first(where: { $0.id == id }) { speaker.speak(ended.aloud) }
    }

    /// Stops the answer and keeps whatever arrived.
    private func stop() {
        answering?.cancel()
        answering = nil
        for index in messages.indices where messages[index].streaming {
            messages[index].streaming = false
            if messages[index].text.isEmpty {
                messages[index].text = Self.stopped
                messages[index].readAt = nil
            }
        }
    }

    private func newChat() {
        stop()
        speaker.stop()
        messages = []
        question = ""
        checkAvailability()
    }

    private func update(_ id: UUID, _ change: (inout AskMessage) -> Void) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        change(&messages[index])
    }
}

// MARK: - Rows

private struct AskMessageRow: View {
    let message: AskMessage
    let reading: AccessibilityFocusState<UUID?>.Binding

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            if message.role == .you { Spacer(minLength: 40) }
            VStack(alignment: .leading, spacing: 8) {
                if message.role == .you {
                    Text(message.text)
                        .font(.mina(.body))
                        .foregroundStyle(MinaTheme.text)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    // Nothing to see: a place for VoiceOver to land and to jump to by heading.
                    Color.clear.frame(height: 1).padding(.bottom, -9)
                        .accessibilityElement()
                        .accessibilityLabel(message.emergencies.isEmpty ? "Answer" : "Answer, whom to call first")
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused(reading, equals: message.id)
                    if !message.emergencies.isEmpty { AskEmergencyCard(topics: message.emergencies) }
                    if !message.help.isEmpty { AskHelpCard(lines: message.help) }
                    ForEach(message.answers, id: \.title) { AskGuideCard(title: $0.title, symbol: "questionmark.circle.fill", lines: $0.lines, credit: "From the Guide") }
                    if let latest = message.latest {
                        Text(latest.line)
                            .font(.mina(.body))
                            .foregroundStyle(MinaTheme.text)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityLabel(latest.spoken)
                    }
                    if !message.foods.isEmpty { AskGuideCard(title: "Not for her yet", symbol: "hand.raised.fill", lines: message.foods, credit: "From the Guide") }
                    if !message.sleep.isEmpty { AskGuideCard(title: "Safe sleep", symbol: "bed.double.fill", lines: message.sleep, credit: "From the Guide") }
                    if !message.milk.isEmpty { AskGuideCard(title: MilkStorage.title, symbol: "clock.fill", lines: message.milk, credit: "From the Guide") }
                    if !message.notYet.isEmpty { AskGuideCard(title: "If she isn't doing it yet", symbol: "star.fill", lines: message.notYet) }
                    if !message.text.isEmpty { AskRichText(text: message.text).equatable() }
                    if let readAt = message.readAt, !message.streaming, !message.text.isEmpty {
                        Text("From the log as it was at \(Format.time(readAt))")
                            .font(.mina(.caption))
                            .foregroundStyle(MinaTheme.textSecondary)
                    }
                    if !message.list.isEmpty { AskHelpCard(lines: message.list) }
                    if message.streaming { AskCaret() }
                    if let error = message.error {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .font(.mina(.footnote))
                            .foregroundStyle(MinaTheme.dangerText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !message.ideas.isEmpty { AskGuideCard(title: "Ways to help", symbol: "lightbulb.fill", lines: message.ideas) }
                    // After the answer, so they don't push it around as it arrives.
                    if !message.streaming { ForEach(message.notes) { AskNoteCard(note: $0) } }
                }
            }
            .padding(message.role == .you ? 14 : 0)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(message.role == .you ? MinaTheme.cardTint : .clear, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(message.role == .you ? "Your question" : "")
    }
}

/// Whom to call for what may have happened, with the numbers to tap.
private struct AskEmergencyCard: View {
    let topics: [Emergencies.Topic]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Before the lines: they can be longer than the screen in large text.
            EmergencyCalls(numbers: HelpRegion.current.numbers(poison: topics.contains(where: \.callsPoisonControl)))
            ForEach(topics) { EmergencyLines(topic: $0) }
            Text("From the Guide, under Emergencies. \(Emergencies.credit(for: topics))")
                .font(.mina(.caption))
                .foregroundStyle(MinaTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .minaCard(padding: 14)
    }
}

/// The guide's "when to get help" lines, above whatever the model has to say. The
/// general sentence is over many ordinary questions too, so it's one small line.
private struct AskHelpCard: View {
    let lines: [String]

    var body: some View {
        if lines == [AskSafety.ifWorried] {
            Label(AskSafety.ifWorried, systemImage: "phone.fill")
                .font(.mina(.subheadline, weight: .semibold))
                .foregroundStyle(MinaTheme.dangerText)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            card
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("When to get help", systemImage: "phone.fill")
                .font(.mina(.headline))
                .foregroundStyle(MinaTheme.dangerText)
            ForEach(lines, id: \.self) { line in
                Text(line)
                    .font(.mina(.body))
                    .foregroundStyle(MinaTheme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("From the Guide")
                .font(.mina(.caption))
                .foregroundStyle(MinaTheme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .minaCard(padding: 14)
        .accessibilityElement(children: .combine)
    }
}

/// The Guide's lines on what parents ask, foods, safe sleep and how long milk keeps, and those from Learning & play that aren't a warning.
private struct AskGuideCard: View {
    let title: String
    let symbol: String
    let lines: [String]
    var credit = AskGuideCredit.development

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol)
                .font(.mina(.headline))
                .foregroundStyle(MinaTheme.text)
            ForEach(lines, id: \.self) { line in
                Text(line)
                    .font(.mina(.body))
                    .foregroundStyle(MinaTheme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            AskGuideCredit(text: credit)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .minaCard(padding: 14)
        .accessibilityElement(children: .combine)
    }
}

/// A research note, whole: what to do first, then what it rests on.
private struct AskNoteCard: View {
    let note: Development.Note

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(note.title).font(.mina(.headline)).foregroundStyle(MinaTheme.text)
                Text(note.evidence.rawValue).font(.mina(.caption, weight: .semibold)).foregroundStyle(MinaTheme.textSecondary)
            }
            part("Try this", note.tryThis)
            part("What they found", note.found)
            part("How sure is this?", note.howSure)
            AskGuideCredit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .minaCard(padding: 14)
        .accessibilityElement(children: .combine)
    }

    private func part(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.mina(.caption, weight: .semibold)).foregroundStyle(MinaTheme.textSecondary)
            Text(text).font(.mina(.subheadline)).foregroundStyle(MinaTheme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct AskGuideCredit: View {
    static let development = "From the Guide, under Learning & play"
    var text = AskGuideCredit.development

    var body: some View {
        Text(text)
            .font(.mina(.caption))
            .foregroundStyle(MinaTheme.textSecondary)
    }
}

/// The "still writing" cursor at the end of a streaming answer.
private struct AskCaret: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false
    var body: some View {
        Capsule()
            .fill(MinaTheme.accent)
            .frame(width: 4, height: 14)
            .opacity(dim ? 0.15 : 1)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) { dim = true }
            }
            .accessibilityHidden(true)
    }
}

// MARK: - Markdown

/// Native Markdown in Mina's rounded type: paragraphs, headings, bullets and
/// the occasional fenced block. Nothing is fetched; this only formats text.
struct AskRichText: View, Equatable {
    let text: String
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.text == rhs.text }

    private enum Kind { case paragraph, heading, bullet, code }
    private struct Block: Identifiable {
        let id: Int
        let text: String
        let kind: Kind
        var marker: String?
        var language: String?
    }

    /// Splits "- a" / "1. a" off a list line; nil when the line is prose.
    private static func bullet(_ line: String) -> (marker: String, text: String)? {
        let trimmed = line.drop(while: { $0 == " " || $0 == "\t" })
        for prefix in ["- ", "* ", "• "] where trimmed.hasPrefix(prefix) {
            return ("•", String(trimmed.dropFirst(prefix.count)))
        }
        if let range = trimmed.range(of: #"^\d{1,2}[.)] "#, options: .regularExpression) {
            return (String(trimmed[range]).trimmingCharacters(in: .whitespaces), String(trimmed[range.upperBound...]))
        }
        return nil
    }

    private var blocks: [Block] {
        var result: [Block] = [], lines: [String] = []
        var language: String?
        func flush() {
            guard !lines.isEmpty else { return }
            let raw = lines.joined(separator: "\n")
            // Code keeps its whitespace; prose does not need blank lines.
            let content = language == nil ? raw.trimmingCharacters(in: .whitespacesAndNewlines) : raw
            lines = []
            guard !content.isEmpty else { return }
            result.append(Block(id: result.count, text: content, kind: language == nil ? .paragraph : .code, language: language))
        }
        for line in text.components(separatedBy: "\n") {
            if line.hasPrefix("```") {
                flush()
                language = language == nil ? String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces) : nil
            } else if language != nil {
                lines.append(line)
            } else if line.range(of: #"^#{1,6} "#, options: .regularExpression) != nil {
                flush()
                result.append(Block(id: result.count, text: String(line.drop(while: { $0 == "#" || $0 == " " })), kind: .heading))
            } else if let item = Self.bullet(line) {
                flush()
                result.append(Block(id: result.count, text: item.text, kind: .bullet, marker: item.marker))
            } else {
                lines.append(line)
            }
        }
        flush()
        return result
    }

    private func styled(_ markdown: String) -> AttributedString {
        (try? AttributedString(markdown: markdown, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(markdown)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(blocks) { block in
                switch block.kind {
                case .heading:
                    Text(styled(block.text))
                        .font(.mina(.headline, weight: .semibold))
                        .foregroundStyle(MinaTheme.text)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                case .bullet:
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(block.marker ?? "•")
                            .font(.mina(.body, weight: .semibold))
                            .foregroundStyle(MinaTheme.accentText)
                        Text(styled(block.text))
                            .font(.mina(.body))
                            .foregroundStyle(MinaTheme.text)
                            .lineSpacing(3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .textSelection(.enabled)
                case .code:
                    Text(block.text)
                        .font(.system(.footnote, design: .monospaced))
                        .foregroundStyle(MinaTheme.textSecondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(MinaTheme.cardTint, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                case .paragraph:
                    Text(styled(block.text))
                        .font(.mina(.body))
                        .foregroundStyle(MinaTheme.text)
                        .lineSpacing(3)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

/// Chips wrap onto as many rows as they need. iOS has no stock flow layout.
private struct AskFlow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let limit = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, width: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: limit, height: nil))
            if x > 0 && x + size.width > limit { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += size.width + spacing
            width = max(width, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(width, limit), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            if x > 0 && x + size.width > bounds.width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            view.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
