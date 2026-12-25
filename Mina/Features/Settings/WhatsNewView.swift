import SwiftUI

/// The changelog, parsed from CHANGELOG.md in the bundle. After an update a line
/// on Today offers the newest section; Settings has all of it at any time.
struct ChangelogSection: Identifiable {
    let id: String          // "0.0.16"
    let version: String     // same
    let groups: [(title: String, items: [String])]
}

enum Changelog {
    static let seenKey = "whatsNew.seenVersion"

    static var sections: [ChangelogSection] {
        guard let url = Bundle.main.url(forResource: "CHANGELOG", withExtension: "md"), let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        var result: [ChangelogSection] = []
        var heading = ""; var groups: [(String, [String])] = []; var group = ""
        func flush() {
            if !heading.isEmpty { result.append(ChangelogSection(id: heading, version: heading.split(separator: " ").first.map(String.init) ?? heading, groups: groups.map { ($0.0, $0.1) })) }
            heading = ""; groups = []; group = ""
        }
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("## ") { flush(); heading = String(line.dropFirst(3)) }
            else if line.hasPrefix("### ") { group = String(line.dropFirst(4)); groups.append((group, [])) }
            else if line.hasPrefix("- "), !heading.isEmpty {
                if groups.isEmpty { groups.append(("", [])) }
                groups[groups.count - 1].1.append(String(line.dropFirst(2)))
            }
        }
        flush()
        return result
    }

    static var current: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }

    /// Whether there is anything to read about this version.
    static let hasCurrent = sections.first?.version == current

    /// Until the page was opened or waved away, and not at night: it can wait
    /// for the morning.
    static func isDue(seen: String?, current: String, at date: Date, calendar: Calendar = .current) -> Bool {
        seen != current && !NightMode.isActive(at: date, calendar: calendar, enabled: true)
    }

    static func markSeen() { Prefs.defaults.set(current, forKey: seenKey) }
}

/// On Today in place of the idea of the day, so below the log buttons. The page
/// itself used to open over Today at the first launch after an update, which on
/// most mornings is for a feed.
struct WhatsNewLine: View {
    /// Not a sheet of this line's own, which would go with it once a feed is overdue.
    @Environment(\.showWhatsNew) private var show

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            Button(action: show) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "gift").accessibilityHidden(true)
                    Text("What's new in Mina \(Changelog.current)").multilineTextAlignment(.leading)
                }
                .font(.mina(.footnote))
                .foregroundStyle(MinaTheme.textSecondary)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("whats-new")
            Button { Changelog.markSeen() } label: {
                Image(systemName: "xmark").font(.footnote.weight(.semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(MinaTheme.textMuted)
            .accessibilityLabel("Dismiss what's new")
            .accessibilityHint("It stays in Settings")
        }
        .padding(.leading, 4)
    }
}

extension EnvironmentValues {
    /// Opens the page over the tabs. It counts as seen once it is closed.
    var showWhatsNew: () -> Void {
        get { self[ShowWhatsNewKey.self] }
        set { self[ShowWhatsNewKey.self] = newValue }
    }
}

private struct ShowWhatsNewKey: EnvironmentKey {
    static let defaultValue: () -> Void = {}
}

struct WhatsNewView: View {
    var onlyNewest = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(onlyNewest ? Array(Changelog.sections.prefix(1)) : Changelog.sections) { section in
                        VStack(alignment: .leading, spacing: 12) {
                            Text(onlyNewest ? "What's new in \(section.version)" : section.id)
                                .font(.mina(onlyNewest ? .title : .title3, weight: .bold))
                                .accessibilityAddTraits(.isHeader)
                            ForEach(Array(section.groups.enumerated()), id: \.offset) { _, group in
                                if !group.title.isEmpty {
                                    Text(group.title).font(.mina(.headline)).foregroundStyle(group.title == "Fixed" ? MinaTheme.textSecondary : MinaTheme.accentText)
                                        .accessibilityAddTraits(.isHeader)
                                }
                                ForEach(Array(group.items.enumerated()), id: \.offset) { _, item in
                                    HStack(alignment: .top, spacing: 10) {
                                        Circle().fill(group.title == "Fixed" ? MinaTheme.textMuted : MinaTheme.accent).frame(width: 6, height: 6).padding(.top, 7)
                                        Text(item).font(.mina(.subheadline)).foregroundStyle(MinaTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .minaCard()
                    }
                    if onlyNewest {
                        Button { Changelog.markSeen(); dismiss() } label: {
                            Text("Got it").font(.mina(.headline)).frame(maxWidth: .infinity).fillLabel()
                        }
                        .buttonStyle(.borderedProminent).tint(MinaTheme.accent).controlSize(.large)
                    }
                }
                .padding(16)
                .readableWidth()
            }
            .minaCanvas()
            .navigationTitle(onlyNewest ? "" : "What's new")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if onlyNewest { ToolbarItem(placement: .cancellationAction) { Button("Later") { Changelog.markSeen(); dismiss() } } }
            }
        }
    }
}
