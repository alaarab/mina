import Foundation

/// The buttons, the menu under them and the tiles, once she has outgrown some. At two her
/// parents still had Bottle, Nurse and Pump in front of them, and lunch, a dose and a
/// fever behind "and more".
///
/// It goes by what they log. Her age only says from when a button may change: one nobody
/// has used for four weeks gives up its place and goes into the menu, and the first entry
/// made from there brings it back. Before six months nothing moves.
struct TodayLayout: Equatable {
    enum Tile: CaseIterable { case food, feeds, diapers, sleep }

    /// Longer than two weeks at the grandparents' that nobody wrote down.
    static let days = 28

    /// From six months.
    private let eats: Bool
    /// From her first birthday.
    let isToddler: Bool
    /// What was logged in those days, empty before six months.
    let lately: Set<EntryKind>
    let buttons: [EntryKind]
    let menu: [EntryKind]

    /// `months` is where her stage in the Guide begins, nil before six. Until then `look`
    /// isn't asked: it reads four weeks of the log.
    init(months: Int?, lately look: () -> Set<EntryKind>) {
        let eats = (months ?? 0) >= 6, isToddler = (months ?? 0) >= 12
        let lately = eats ? look() : []
        var buttons: [EntryKind] = [.bottle, .nursing, .diaper, .sleep, .pumping, .note]
        /// The first of these places that nobody needs any more, so all the others stay where they are.
        func give(_ places: [EntryKind], to kind: EntryKind) {
            guard let place = places.first(where: { !lately.contains($0) && buttons.contains($0) }), let index = buttons.firstIndex(of: place) else { return }
            buttons[index] = kind
        }
        if isToddler || lately.contains(.solid) { give([.nursing, .pumping, .bottle], to: .solid) }
        if isToddler {
            for kind in [EntryKind.medicine, .temperature] { give([.bottle, .pumping, .nursing], to: kind) }
        }
        self.eats = eats
        self.isToddler = isToddler
        self.lately = lately
        self.buttons = buttons
        menu = (EntryKind.extras.filter { $0 != .pumping } + [.bottle, .nursing, .pumping]).filter { kind in
            // She walks. Nobody looks for it there, unless they still log it.
            !buttons.contains(kind) && !(kind == .tummyTime && isToddler && !lately.contains(kind))
        }
    }

    /// "Feeds 0, nothing yet" was there every day of her second and third year. A first spoon
    /// written down at five months counts as well.
    func tiles(foodsToday: Int) -> [Tile] {
        guard isToddler else { return Tile.allCases.filter { $0 != .food || eats || foodsToday > 0 } }
        let kept = Tile.allCases.filter { !lately.isDisjoint(with: $0.kinds) }
        return kept.isEmpty ? [.food, .diapers, .sleep] : kept
    }

    /// Whether her sleep is anything to go by. "None logged yet · 11h goal" isn't about her
    /// when nobody has written down a nap for weeks.
    var hasSleep: Bool { !isToddler || lately.contains(.sleep) }

    /// In an empty note.
    static func noteExample(isToddler: Bool) -> String {
        isToddler ? "A new word, something funny she did, a rash…" : "Spit up after the bottle, vitamin D drops, first smile…"
    }

    /// On the menu: three that are in it.
    var menuTitle: String {
        let names: [(kind: EntryKind, name: String)] = [(.medicine, "medicine"), (.temperature, "temperature"), (.solid, "food"), (.bottle, "bottle"), (.nursing, "nursing"), (.growth, "growth"), (.bath, "bath")]
        let words = names.filter { menu.contains($0.kind) }.prefix(3).map(\.name).joined(separator: ", ")
        return words.prefix(1).uppercased() + words.dropFirst() + " and more"
    }
}

private extension TodayLayout.Tile {
    var kinds: Set<EntryKind> {
        switch self {
        case .food: return [.solid]
        case .feeds: return [.bottle, .nursing]
        case .diapers: return [.diaper]
        case .sleep: return [.sleep]
        }
    }
}
