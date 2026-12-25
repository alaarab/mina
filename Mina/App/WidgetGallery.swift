import ActivityKit
import SwiftUI
import WidgetKit

extension View {
    /// `-open widgets` shows what Mina has outside the app in place of the app.
    func orTheWidgets() -> some View {
        #if DEBUG
        return Group {
            if DebugLaunch.argument("-open") == "widgets" { WidgetGallery() } else { self }
        }
        #else
        return self
        #endif
    }
}

#if DEBUG
/// Every widget, Live Activity and control, in the states that matter, a page at a time
/// and each page as light, dark and with larger text. `WidgetPicturesUITests` goes
/// through it. The sizes are Apple's for a screen of 393 by 852 points.
///
/// These are the views iOS draws, given their size and their numbers by hand. What iOS
/// adds is not in here: the glass of the Lock Screen, where exactly the island's parts go,
/// the shape of a control. Only the Debug app has this screen: the release leaves out this
/// code and, in project.yml, the widgets' own files.
private struct WidgetGallery: View {
    @State private var number = 0
    /// Kept, or the times would start again with each page.
    @State private var now = Date.now

    private struct Look {
        let name: String
        var scheme = ColorScheme.light
        var text = DynamicTypeSize.large

        static let light = Look(name: "light"), dark = Look(name: "dark", scheme: .dark)
        static let large = Look(name: "largest ordinary text", text: .xxxLarge)
        static let largeInDark = Look(name: "largest ordinary text", scheme: .dark, text: .xxxLarge)
        static let largest = Look(name: "largest accessibility text", scheme: .dark, text: .accessibility5)
    }

    private enum Page: String, CaseIterable {
        case lastFeed = "Last feed", quickLog = "Quick log", quickLogTrouble = "Quick log, more", ideas = "Idea of the day", lockScreen = "Lock Screen widgets"
        case timers = "Timers on the Lock Screen", ended = "Ended, alarm, island", island = "Island, opened", controls = "Controls"
        /// Has to be reported, or nothing on the other pages would be, either.
        case tooLong = "Too long on purpose"

        var looks: [Look] {
            switch self {
            // On a dark background whatever the phone is set to.
            case .lockScreen, .island: return [.dark, .largeInDark, .largest]
            case .controls: return [.light, .dark]
            case .tooLong: return [.light]
            default: return [.light, .dark, .large, .largest]
            }
        }
    }

    private static let pictures = Page.allCases.flatMap { page in page.looks.map { (page: page, look: $0) } }

    var body: some View {
        let picture = Self.pictures[number]
        tiles(on: picture.page)
            .dynamicTypeSize(picture.look.text)
            .padding(.top, 34)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .overlayPreferenceValue(CutOff.self) { cut in
                header("\(number + 1) of \(Self.pictures.count) · \(picture.page.rawValue) · \(picture.look.name)", cut: cut)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
            .dynamicTypeSize(.large)
            .background(Color(white: picture.look.scheme == .dark ? 0.2 : 0.85).ignoresSafeArea())
            .environment(\.colorScheme, picture.look.scheme)
            .task(id: number) { if number == Self.pictures.count - 1 { startOneForReal() } }
    }

    private func header(_ title: String, cut: [String]) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(title).font(.system(size: 11, weight: .semibold)).accessibilityIdentifier("picture")
                if !cut.isEmpty {
                    Text(cut.joined(separator: "; ")).font(.system(size: 9)).foregroundStyle(.red).lineLimit(1).accessibilityIdentifier("cut")
                }
            }
            Spacer()
            if number + 1 < Self.pictures.count {
                Button("Next") { number += 1 }.accessibilityIdentifier("next")
            }
        }
        .frame(height: 30)
        .padding(.horizontal, 12)
    }

    /// One iOS draws itself, for the pictures from outside the app: a timer in the log and
    /// the switch in Settings, as when a parent nurses. An activity made here, with no such
    /// timer, was there until Mina next looked at the log, which could be a second later.
    private func startOneForReal() {
        let logbook = Logbook.shared, context = logbook.persistence.container.viewContext, start = Date.now.addingTimeInterval(-14 * 60)
        // Only in a log and settings that go when Mina quits.
        guard Prefs.freshInstall != nil, let baby = logbook.currentBaby(in: context) else { return NSLog("timer card: only with -fresh-install -seed-demo") }
        CareTimerPolicy(defaults: Prefs.defaults, deviceID: Prefs.deviceID).setEnabled(true, for: .nursing, now: start)
        do { try logbook.startNursing(side: .left, for: baby, at: start, in: context) } catch { NSLog("timer card: \(error)") }
    }

    // MARK: Pages

    @ViewBuilder private func tiles(on page: Page) -> some View {
        switch page {
        case .lastFeed:
            LazyVGrid(columns: [GridItem(.fixed(158)), GridItem(.fixed(158))], spacing: 6) {
                ForEach(states, id: \.name) { state in
                    Tile(name: state.name, width: 158, height: 158) { StatusWidgetView(entry: entry(state), size: .systemSmall) }
                }
            }
        case .quickLog: quickLogs(states.prefix(4))
        case .quickLogTrouble: quickLogs(states.suffix(4))
        case .ideas:
            VStack(spacing: 6) {
                HStack(spacing: 20) {
                    Tile(name: "longest for small", width: 158, height: 158) { IdeaWidgetView(card: idea(longest(upTo: DailyIdea.shortLength)), size: .systemSmall) }
                    Tile(name: "no birthday, two children", width: 158, height: 158) { IdeaWidgetView(card: idea(IdeaCard.noBirthday, name: longName), size: .systemSmall) }
                }
                Tile(name: "longest", width: 338, height: 158) { IdeaWidgetView(card: idea(longest()), size: .systemMedium) }
                Tile(name: "two children", width: 338, height: 158) { IdeaWidgetView(card: idea(IdeaCard.sample.text, name: longName), size: .systemMedium) }
                Tile(name: "not born yet", width: 338, height: 158) { IdeaWidgetView(card: idea(IdeaCard.notBorn), size: .systemMedium) }
            }
        case .lockScreen: lockScreen
        case .timers:
            VStack(spacing: 6) {
                Card(name: "nursing") { timer("Mina", .nursing).lockScreen }
                Card(name: "asleep, long name") { timer(longName, .sleep).lockScreen }
                Card(name: "a tap that wasn't saved") { timer("Mina", .nursing, problem: WidgetTap.words(for: LogbookError.viewOnly)).lockScreen }
                Card(name: "nobody ended it") { timer(longName, .sleep, isStale: true).lockScreen }
            }
        case .ended:
            VStack(spacing: 6) {
                Card(name: "ended from here") { timer("Mina", .sleep, logged: "Woke up · slept 1h 14m", detail: "10:15 PM to 11:29 PM").lockScreen }
                Card(name: "alarm, snoozed") { FeedAlarmFace(title: "Time to feed \(longName)", until: now.addingTimeInterval(590)).lockScreen }
                Card(name: "alarm, rings") { FeedAlarmFace(title: "Time to feed Mina", until: nil).lockScreen }
                compact("nursing", timer("Mina", .nursing).compactLeading, timer("Mina", .nursing).compactTrailing)
                compact("asleep, for hours", timer("Mina", .sleep, minutes: 434).compactLeading, timer("Mina", .sleep, minutes: 434).compactTrailing)
                compact("nobody ended it", timer("Mina", .sleep, isStale: true).compactLeading, timer("Mina", .sleep, isStale: true).compactTrailing)
                compact("alarm, snoozed", FeedAlarmFace(title: "", until: now.addingTimeInterval(590)).symbolAlone, FeedAlarmFace(title: "", until: now.addingTimeInterval(590)).compactTrailing)
            }
        case .island:
            VStack(spacing: 6) {
                opened("nursing", timer("Mina", .nursing))
                opened("asleep for hours, long name", timer(longName, .sleep, minutes: 434))
                opened("a tap that wasn't saved", timer(longName, .nursing, problem: WidgetTap.words(for: LogbookError.viewOnly)))
                opened("nobody ended it", timer("Mina", .sleep, isStale: true))
            }
        case .controls:
            if #available(iOS 18.0, *) { controls }
        case .tooLong:
            VStack(spacing: 6) {
                Tile(name: "fits", width: 158, height: 158) { Text("Fed").fitted() }
                Tile(name: "one line", width: 158, height: 158) { Text("Nobody can read the end of this line on a small widget.").fitted() }
                Tile(name: "small letters", width: 156, height: 30, margin: 0) { Text("12/8 feeds · 1040/900 ml · 10/6 wet · 14h 45m/16h").font(.caption2).fitted() }
                Tile(name: "all lines", width: 158, height: 158) { Text(longest() + " " + longest()).font(.title3).fitted(lines: nil) }
                Tile(name: "larger than its place", width: 158, height: 72) { Color.gray.frame(width: 100, height: 100) }
                Card(name: "light by day", fill: MinaTheme.card) { Text("Nursing Mina").padding() }
            }
        }
    }

    private func quickLogs(_ states: ArraySlice<Example>) -> some View {
        VStack(spacing: 6) {
            ForEach(states, id: \.name) { state in
                Tile(name: state.name, width: 338, height: 158) { QuickLogWidgetView(entry: entry(state)) }
            }
        }
    }

    private var lockScreen: some View {
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                ForEach(states.prefix(4) + states.suffix(1), id: \.name) { state in
                    Tile(name: state.name, width: 72, height: 72, margin: 0, radius: 36, fill: .black) { StatusWidgetView(entry: entry(state), size: .accessoryCircular) }
                }
            }
            LazyVGrid(columns: [GridItem(.fixed(160)), GridItem(.fixed(160))], spacing: 4) {
                ForEach(states, id: \.name) { state in
                    Tile(name: state.name, width: 160, height: 72, margin: 0, radius: 8, fill: .black) {
                        StatusWidgetView(entry: entry(state), size: .accessoryRectangular).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            // Above the clock. Apple doesn't say whether this line grows with the parent's text,
            // and nobody can tell from here, so only the size it has by default is looked at.
            if Self.pictures[number].look.text == .large {
                VStack(spacing: 1) {
                    ForEach(states, id: \.name) { state in
                        Tile(name: state.name, width: 234, height: 22, margin: 0, radius: 4, fill: .black) { StatusWidgetView(entry: entry(state), size: .accessoryInline).lineLimit(1) }
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .grayscale(1)
    }

    /// Either side of the camera, as wide as Apple gives for this screen.
    private func compact(_ name: String, _ leading: some View, _ trailing: some View) -> some View {
        Tile(name: name, width: 230.66, height: 36.67, margin: 0, radius: 18, fill: .black) {
            HStack(spacing: 126) { leading.frame(width: 52.33); trailing.frame(width: 52.33) }.environment(\.colorScheme, .dark)
        }
    }

    /// As measured in a picture of iOS's own: the first two beside the camera, the rest below it.
    private func opened(_ name: String, _ face: CareTimerFace) -> some View {
        Card(name: name, fill: .black, radius: 40) {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    face.leading.frame(width: 102, alignment: .leading)
                    Spacer(minLength: 0)
                    face.trailing.frame(width: 102, alignment: .trailing)
                }
                .frame(height: 37)
                face.center
                face.bottom
            }
            .padding(.horizontal, 18).padding(.bottom, 24)
        }
    }

    @available(iOS 18.0, *) private var controls: some View {
        LazyVGrid(columns: [GridItem(.fixed(156)), GridItem(.fixed(156))], spacing: 6) {
            ForEach(controlStates, id: \.name) { name, state in
                Control(name: name) { LogBottleControl.words(state) }
                Control(name: name) { WetDiaperControl.words(state) }
                Control(name: name) { Text("Nursing"); NursingControl.words(state, isOn: state.isNursing) }
                Control(name: name) { Text("Sleep"); SleepControl.words(state, isOn: state.isSleeping) }
            }
        }
    }

    // MARK: What they show

    private typealias Example = (name: String, snapshot: MinaSnapshot)
    private let longName = "Alexandra-Rose"
    /// As `Logbook.shortNameToShow` has it.
    private let shortName = "Alexa"

    private func ago(_ hours: Double) -> Date { now.addingTimeInterval(-hours * 3600) }
    private func entry(_ state: Example) -> MinaEntry { MinaEntry(date: now, snapshot: state.snapshot) }

    private var states: [Example] {
        var afternoon = MinaSnapshot()
        afternoon.hasBaby = true
        afternoon.unit = .ounces
        afternoon.lastBottleML = 4.25 * VolumeUnit.millilitersPerOunce
        (afternoon.lastFeedAt, afternoon.lastFeedTitle) = (ago(1.35), "Bottle · 4.25 oz")
        (afternoon.feeds, afternoon.bottleML, afternoon.wet, afternoon.dirty, afternoon.diapers) = (5, 18.25 * VolumeUnit.millilitersPerOunce, 4, 2, 6)
        afternoon.sleepSeconds = 4.25 * 3600
        // As `MinaSnapshot.load` puts it together.
        afternoon.goalLine = "5/8 feeds · 18/24 oz · 4/6 wet · 4h 15m/16h"

        var asleep = afternoon
        asleep.sleepingSince = ago(0.75)

        var nothing = MinaSnapshot()
        nothing.hasBaby = true
        nothing.unit = .ounces
        nothing.lastBottleML = afternoon.lastBottleML
        nothing.goalLine = "0/8 feeds · 0/24 oz · 0/6 wet · 0h/16h"

        var metric = afternoon
        metric.unit = .milliliters
        metric.lastBottleML = 180
        (metric.lastFeedAt, metric.lastFeedTitle) = (ago(11.75), "Bottle · 180 ml")
        (metric.feeds, metric.bottleML, metric.wet, metric.dirty, metric.sleepSeconds) = (12, 1040, 10, 4, 14.75 * 3600)
        metric.goalLine = "12/8 feeds · 1040/900 ml · 10/6 wet · 14h 45m/16h"

        var twins = metric
        (twins.babyName, twins.name) = (longName, shortName)
        (twins.lastFeedAt, twins.lastFeedTitle) = (ago(0.76), "Nursed · right · 1h 14m")

        var old = afternoon
        old.notSince = WidgetTimeline.notSince(ago(6), at: now)

        var closed = MinaSnapshot()
        closed.notice = WidgetTimeline.notice(logOpened: false)

        var notSaved = afternoon
        notSaved.notice = WidgetTap.words(for: LogbookError.viewOnly)
        notSaved.viewOnly = true

        return [("afternoon", afternoon), ("asleep", asleep), ("nothing yet", nothing), ("two children", twins),
                ("in milliliters", metric), ("old numbers", old), ("log not open", closed), ("tap not saved", notSaved)]
    }

    private var controlStates: [Example2] {
        var awake = ControlState()
        awake.hasBaby = true
        (awake.unit, awake.lastBottleML) = (.ounces, 4.25 * VolumeUnit.millilitersPerOunce)
        (awake.suggestedSide, awake.lastWetAt) = (.right, ago(1.2))

        var busy = awake
        (busy.nursingSince, busy.nursingSide, busy.sleepingSince) = (ago(0.2), .left, ago(0.75))

        var twins = busy
        (twins.name, twins.unit, twins.lastBottleML) = (shortName, .milliliters, 180)

        var notSaved = awake
        notSaved.problem = "Not saved"

        return [("afternoon", awake), ("nursing, asleep", busy), ("two children", twins), ("tap not saved", notSaved)]
    }
    private typealias Example2 = (name: String, state: ControlState)

    private func longest(upTo length: Int = .max) -> String {
        Development.checklists.flatMap(\.ideas).filter { $0.count <= length }.max { $0.count < $1.count } ?? ""
    }

    private func idea(_ text: String, name: String? = nil) -> IdeaCard { IdeaCard(date: now, name: name, text: text, shortText: text, isIdea: true) }

    private func timer(_ name: String, _ kind: EntryKind, minutes: Double = 74, problem: String? = nil, logged: String? = nil, detail: String? = nil, isStale: Bool = false) -> CareTimerFace {
        let detail = detail ?? (kind == .nursing ? NursingSide.left.title : "Asleep")
        return CareTimerFace(attributes: CareTimerAttributes(entryID: UUID(), babyName: name, kind: kind.rawValue),
                             state: CareTimerAttributes.ContentState(startedAt: ago(minutes / 60), detail: detail, logged: logged, problem: problem), isStale: isStale)
    }
}

// MARK: Frames

/// A widget in a place of a fixed size: what is larger loses its edges, as on the phone.
private struct Tile<Content: View>: View {
    let name: String
    let width: CGFloat
    let height: CGFloat
    var margin: CGFloat = 16
    var radius: CGFloat = 22
    var fill = MinaTheme.card
    @ViewBuilder let content: Content

    var body: some View {
        content
            .marksTooLarge(for: CGSize(width: width - 2 * margin, height: height - 2 * margin))
            .frame(width: width - 2 * margin, height: height - 2 * margin)
            .padding(margin)
            .framed(name, fill: fill, radius: radius)
    }
}

/// A Live Activity: as tall as it wants to be, up to 160 points. As iOS does it, its words
/// are in the dark whatever the phone is set to, and its background is as the phone is set.
private struct Card<Content: View>: View {
    let name: String
    var fill = ActivityCard.tint
    var radius: CGFloat = 24
    @ViewBuilder let content: Content
    @Environment(\.self) private var phone

    private var canBeRead: Bool { contrast(ActivityCard.words.resolve(in: phone), fill.resolve(in: phone)) >= 4.5 }

    /// WCAG's, from 1 to 21.
    private func contrast(_ a: Color.Resolved, _ b: Color.Resolved) -> Float {
        func light(_ color: Color.Resolved) -> Float { 0.2126 * color.linearRed + 0.7152 * color.linearGreen + 0.0722 * color.linearBlue }
        return (max(light(a), light(b)) + 0.05) / (min(light(a), light(b)) + 0.05)
    }

    var body: some View {
        content
            .environment(\.colorScheme, .dark)
            .background { Color.clear.preference(key: CutOff.self, value: canBeRead ? [] : ["can't be read"]) }
            .marksTooLarge(for: CGSize(width: 371, height: 160))
            .frame(width: 371)
            .frame(maxHeight: 160, alignment: .top)
            .fixedSize(horizontal: false, vertical: true)
            .framed(name, fill: fill, radius: radius)
    }
}

/// Only its words and symbols: iOS alone draws a control. How much room it gives them
/// Apple doesn't say. 90 points beside the symbol is a guess.
private struct Control<Content: View>: View {
    let name: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 2) { content }
            .labelStyle(SymbolBeside())
            .font(.system(size: 13)).lineLimit(1)
            .frame(width: 90, height: 56, alignment: .leading)
            .padding(.leading, 50).padding(.trailing, 16).padding(.vertical, 8)
            .framed(name, fill: Color(uiColor: .systemBackground), radius: 30)
    }

    private struct SymbolBeside: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.title.overlay(alignment: .leading) { configuration.icon.frame(width: 30).offset(x: -36) }
        }
    }
}

private extension View {
    func marksTooLarge(for place: CGSize) -> some View {
        background {
            GeometryReader { took in
                Color.clear.preference(key: CutOff.self, value: took.size.height > place.height + 1 || took.size.width > place.width + 1 ? ["too large"] : [])
            }
        }
    }

    /// With its name under it, and in red if something in it didn't fit.
    func framed(_ name: String, fill: Color, radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return VStack(spacing: 1) {
            background(fill).clipShape(shape)
                .overlayPreferenceValue(CutOff.self) { cut in if !cut.isEmpty { shape.strokeBorder(.red, lineWidth: 2) } }
            Text(name).font(.system(size: 9)).foregroundStyle(.secondary)
        }
        .transformPreference(CutOff.self) { cut in if let first = cut.first { cut = ["\(name): \(first)"] } }
        // The buttons would log.
        .allowsHitTesting(false)
    }
}
#endif
