import Foundation

/// Whom this phone can offer to call. Mina is in every country's App Store, and
/// outside the US and Canada 911 may reach nobody, nor do the US lines.
///
/// What to do is written once, for the US, next to the source it comes from. Every
/// screen, Ask and what is read aloud pass it through here, and this is the only
/// place that decides. It goes by the region the phone is set to, which isn't where
/// it is: an American abroad has "US", so nothing here may say where she is. No
/// other country's numbers are in here, because nobody has read them at their source.
/// Canada's 911, and 988 by phone and text, are on its government's own pages
/// (crtc.gc.ca/eng/phone/988.htm). US territories count as elsewhere: Poison Control
/// says it reaches "many" of them without a list, and their note names both numbers.
enum HelpRegion: CaseIterable {
    case unitedStates, canada, elsewhere

    init(_ region: Locale.Region?) {
        switch region?.identifier {
        case "US": self = .unitedStates
        case "CA": self = .canada
        default: self = .elsewhere
        }
    }

    static var current: HelpRegion { HelpRegion(Locale.current.region) }

    // MARK: Words

    /// A line as it reads on this phone.
    func text(_ written: String) -> String {
        words.reduce(written) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }

    /// In this order: the longer ones first, and 911 last.
    private var words: [(String, String)] {
        let poison = [(": 1-800-222-1222", ""), ("911 or Poison Control", "911 or a poison center"),
                      ("Poison Control now if", "your local poison center, or 911, now if"), ("Poison Control", "your local poison center, or 911")]
        switch self {
        case .unitedStates: return []
        case .canada: return poison
        case .elsewhere: return poison + [("911", "emergency services")]
        }
    }

    /// The Guide's "When to get help" lines for her age.
    func whenToGetHelp(_ stage: GuideStage?) -> [String] {
        Guidance.whenToGetHelp(stage).map(text)
    }

    // MARK: Numbers

    /// What stands where the numbers are.
    struct Numbers {
        /// Read before anything else, and large, where there is no number to tap.
        var first: String? = nil
        /// The phone asks before it dials.
        var calls: [Emergencies.Call] = []
        /// For a poison, where the US line can't be reached.
        var poison: String? = nil
        let note: String

        /// An iPad calls through the iPhone of the same Apple Account, once both are set up
        /// for that. Until then a tap on "Call 911" may do nothing.
        /// https://support.apple.com/en-us/102405
        func note(onPad isPad: Bool) -> String {
            isPad && !calls.isEmpty ? note + " If this iPad can't call, use a phone." : note
        }
    }

    func numbers(poison: Bool) -> Numbers {
        let or = "911, or your local emergency number."
        switch self {
        case .unitedStates:
            return Numbers(calls: poison ? [.emergency, .poisonControl] : [.emergency], note: or + (poison ? " Poison Control is a US number." : ""))
        case .canada:
            return Numbers(calls: [.emergency], poison: poison ? "For poisons: your local poison center, or 911." : nil, note: or + (poison ? " In the US: Poison Control at 1-800-222-1222." : ""))
        case .elsewhere:
            return Numbers(first: "Call your local emergency number.", poison: poison ? "For poisons: your local poison center, or emergency services." : nil,
                           note: "In the US: 911, and Poison Control at 1-800-222-1222.")
        }
    }

    /// The hotlines for a parent are US lines too, and 988 also works in Canada.
    func note(_ written: Development.Note) -> Development.Note {
        guard self != .unitedStates, written.id == "parents" else { return written }
        var note = written
        if self == .canada {
            note.tryThis = "If low mood or worry won't lift, tell your doctor or midwife. If you might hurt yourself or her, call 911, or call or text 988, right away. In the US, the National Maternal Mental Health Hotline is 1-833-852-6262."
            note.calls = written.calls.filter { $0.url == "tel:988" }
        } else {
            note.tryThis = "If low mood or worry won't lift, tell your doctor or midwife. If you might hurt yourself or her, call emergency services right away. In the US, the National Maternal Mental Health Hotline is 1-833-852-6262, and the crisis line is 988."
            note.calls = []
        }
        return note
    }
}
