import Foundation

/// What the Mina on the phone can do with a tap, going by the status it sent.
/// The watch app is updated on its own and can be days ahead of the phone.
///
/// The watch app compiles this file as well; its tests run here.
struct WatchPhone {
    /// 1.1.1 is the only version whose status doesn't name the bottle.
    let is111: Bool

    init(status: [String: Any]) { is111 = status["babyID"] != nil && status["bottleTitle"] == nil }

    /// 1.1.1 has one sleep button, which flips what it has saved. It answers
    /// "Unknown action" to being told which way, and saves nothing.
    func action(_ action: String) -> String {
        is111 && ["asleep", "awake"].contains(action) ? "sleep" : action
    }

    /// 1.1.1 throws away what the watch queues for it.
    var takesQueuedTaps: Bool { !is111 }
}
