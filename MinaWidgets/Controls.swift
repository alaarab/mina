import AppIntents
import SwiftUI
import WidgetKit

/// Control Center: a bottle at the last amount, a wet diaper, the nursing timer, and sleep.
/// Add them from Control Center → + → Mina. Each reads the shared store the
/// way the widgets do and reloads when the app or a widget logs something.
/// Control Center opens on a locked phone, so amounts and times are redacted
/// there. On and off stay visible: a toggle that hides which
/// way it is set can't be used in the dark. So does a tap that wasn't saved.
/// The words are functions so that the Debug app can show them, too (`-open widgets`).

@available(iOS 18.0, *)
struct ControlProvider: ControlValueProvider {
    /// The controls gallery shows this; it must never be a real entry.
    var previewValue: ControlState {
        var state = ControlState()
        state.hasBaby = true
        state.lastBottleML = 4 * VolumeUnit.millilitersPerOunce
        state.unit = .ounces
        state.suggestedSide = .left
        return state
    }

    func currentValue() async throws -> ControlState {
        PersistenceController.shared.openForWidget()
        return ControlState.load()
    }
}

@available(iOS 18.0, *)
struct LogBottleControl: ControlWidget {
    static let kind = "com.alaarab.mina.control.bottle"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind, provider: ControlProvider()) { state in
            ControlWidgetButton(action: WidgetLogBottleIntent(baby: state.tapBaby, milliliters: state.lastBottleML)) { Self.words(state) }
            .tint(MinaTheme.bottle)
        }
        .displayName("Log bottle")
        .description("Log a bottle at the last amount.")
    }

    @ViewBuilder static func words(_ state: ControlState) -> some View {
        Label("Log bottle", systemImage: "waterbottle.fill")
        Text(state.bottleValue).privacySensitive(state.problem == nil)
    }
}

/// The one step of an ordinary night that had no button outside a phone that is unlocked.
@available(iOS 18.0, *)
struct WetDiaperControl: ControlWidget {
    static let kind = "com.alaarab.mina.control.wet"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind, provider: ControlProvider()) { state in
            ControlWidgetButton(action: WidgetLogPeeIntent(baby: state.tapBaby)) { Self.words(state) }
            .tint(MinaTheme.diaper)
        }
        .displayName("Wet diaper")
        .description("Log a wet diaper.")
    }

    @ViewBuilder static func words(_ state: ControlState) -> some View {
        Label("Wet diaper", systemImage: "drop.fill")
        Text(state.wetValue).privacySensitive(state.problem == nil)
    }
}

@available(iOS 18.0, *)
struct NursingControl: ControlWidget {
    static let kind = "com.alaarab.mina.control.nursing"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind, provider: ControlProvider()) { state in
            ControlWidgetToggle("Nursing", isOn: state.isNursing, action: WidgetSetNursingIntent(baby: state.tapBaby, side: state.suggestedSide)) { isOn in
                Self.words(state, isOn: isOn)
                    .controlWidgetActionHint(isOn ? "Stop nursing" : "Start nursing")
            }
            .tint(MinaTheme.nursing)
        }
        .displayName("Nursing")
        .description("Start the nursing timer on the suggested side, or stop it.")
    }

    static func words(_ state: ControlState, isOn: Bool) -> some View {
        Label(state.nursingValue, systemImage: isOn ? "heart.fill" : "heart").privacySensitive(state.problem == nil)
    }
}

@available(iOS 18.0, *)
struct SleepControl: ControlWidget {
    static let kind = "com.alaarab.mina.control.sleep"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind, provider: ControlProvider()) { state in
            ControlWidgetToggle("Sleep", isOn: state.isSleeping, action: WidgetSetSleepIntent(baby: state.tapBaby)) { isOn in
                Self.words(state, isOn: isOn)
                    .controlWidgetActionHint(isOn ? "Log that she woke up" : "Start a sleep")
            }
            .tint(MinaTheme.sleep)
        }
        .displayName("Sleep")
        .description("Start a sleep, or log that she woke up.")
    }

    static func words(_ state: ControlState, isOn: Bool) -> some View {
        Label(state.sleepValue, systemImage: isOn ? "moon.zzz.fill" : "sun.max.fill").privacySensitive(state.problem == nil)
    }
}
