import SwiftUI
import UIKit

/// The app's visual vocabulary in one place: the warm palette every screen
/// draws from, the rounded font ramp, and the handful of view modifiers that
/// give cards, screen backgrounds and error alerts the same shape everywhere.
/// Shared with the widget extension, so it stays free of app-only types.

// MARK: Colors

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }

    static func adaptive(_ shade: TextShade.Shade) -> Color { adaptive(light: shade.light, dark: shade.dark) }

    /// One color for light appearance, another for dark, and `high` for both with Increase Contrast on.
    static func adaptive(light: UInt32, dark: UInt32, high: TextShade.Shade? = nil) -> Color {
        Color(uiColor: UIColor { traits in
            let high = traits.accessibilityContrast == .high ? high : nil
            let hex = traits.userInterfaceStyle == .dark ? high?.dark ?? dark : high?.light ?? light
            return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
                           green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255,
                           alpha: 1)
        })
    }
}

/// The event colors as words, and what they sit on, as numbers so a test can
/// measure them. In light the fills are 2 to 4:1 on a card, too pale to read;
/// in the dark they read as they are, all but `danger`.
enum TextShade {
    struct Shade { let light: UInt32, dark: UInt32 }

    static let accent = Shade(light: 0xA24635, dark: 0xE4826F)
    static let bottle = Shade(light: 0x965000, dark: 0xF0A04B)
    static let nursing = Shade(light: 0xAF3357, dark: 0xE57C9B)
    static let diaper = Shade(light: 0x356F31, dark: 0x6FB56A)
    static let diaperDirty = Shade(light: 0x7E5C3A, dark: 0xB78D62)
    static let sleep = Shade(light: 0x3F59C7, dark: 0x7C8FE0)
    static let note = Shade(light: 0x695B90, dark: 0x9A8FB8)
    static let warning = Shade(light: 0x865800, dark: 0xE3A23C)
    static let danger = Shade(light: 0xB5302C, dark: 0xE5716D)

    /// The bars in Trends: a full day, and today so far. The line for her longest sleep
    /// runs over them. Each is 3:1 or better on what is behind it.
    static let sleepBar = Shade(light: 0x5B70D4, dark: 0x7C8FE0)
    static let sleepBarToday = Shade(light: 0x7C8FE0, dark: 0x5C6BB0)
    static let sleepLine = Shade(light: 0x1D2866, dark: 0xFFFFFF)
    static let bottleBar = Shade(light: 0xB4640F, dark: 0xF0A04B)
    static let bottleBarToday = Shade(light: 0xD97812, dark: 0xA85D0E)
    static let nursingBar = Shade(light: 0xD83C6A, dark: 0xE57C9B)
    static let nursingBarToday = Shade(light: 0xE16A8D, dark: 0xD1295B)
    static let diaperBar = Shade(light: 0x478643, dark: 0x6FB56A)
    static let diaperBarToday = Shade(light: 0x56A250, dark: 0x437E3E)
    static let dirtyBar = Shade(light: 0x997046, dark: 0xB78D62)
    static let dirtyBarToday = Shade(light: 0xB4895C, dark: 0x8F6942)

    static let canvas = Shade(light: 0xFFF7F1, dark: 0x171413)
    static let card = Shade(light: 0xFFFFFF, dark: 0x231F1D)
    static let cardTint = Shade(light: 0xFDEDE3, dark: 0x2E2724)

    /// With Increase Contrast on. The edge of a card is 1.2:1 otherwise, and some
    /// buttons have no other shape.
    static let highBorder = Shade(light: 0x857871, dark: 0x857A73)
    static let highQuiet = Shade(light: 0x4F4642, dark: 0xC4B8B1)
}

/// Warm, quiet palette. Every event kind owns one color so the calendar,
/// timeline and buttons all read the same way.
enum MinaTheme {
    static let canvas = Color.adaptive(TextShade.canvas)
    static let card = Color.adaptive(TextShade.card)
    static let cardTint = Color.adaptive(TextShade.cardTint)
    static let text = Color.adaptive(light: 0x2B2321, dark: 0xF4ECE6)
    static let textSecondary = Color.adaptive(light: 0x6E625D, dark: 0xB8ACA5, high: TextShade.highQuiet)
    /// The quietest text still has to read: 4.6:1 on the canvas in light, 5.3:1 on a card in dark.
    static let textMuted = Color.adaptive(light: 0x7A706C, dark: 0x9C908A, high: TextShade.highQuiet)
    static let border = Color.adaptive(light: 0xF1E3D9, dark: 0x3A332F, high: TextShade.highBorder)
    /// Text on a solid fill of a color below. Those are the same in light and
    /// dark, so this is too: `text` turns pale in the dark, 1.8:1 on `bottle`.
    static let onFill = Color(hex: 0x2B2321)

    // For fills, symbols and charts. Words take the `Text` ones below.
    static let accent = Color(hex: 0xE4826F)
    static let bottle = Color(hex: 0xF0A04B)
    static let nursing = Color(hex: 0xE57C9B)
    static let diaper = Color(hex: 0x6FB56A)
    static let diaperDirty = Color(hex: 0xB78D62)
    static let sleep = Color(hex: 0x7C8FE0)
    static let note = Color(hex: 0x9A8FB8)
    static let warning = Color(hex: 0xE3A23C)
    static let danger = Color(hex: 0xD9534F)

    static let accentText = Color.adaptive(TextShade.accent)
    static let bottleText = Color.adaptive(TextShade.bottle)
    static let nursingText = Color.adaptive(TextShade.nursing)
    static let diaperText = Color.adaptive(TextShade.diaper)
    static let diaperDirtyText = Color.adaptive(TextShade.diaperDirty)
    static let sleepText = Color.adaptive(TextShade.sleep)
    static let noteText = Color.adaptive(TextShade.note)
    static let warningText = Color.adaptive(TextShade.warning)
    static let dangerText = Color.adaptive(TextShade.danger)
}

// MARK: Type

extension Font {
    static func mina(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        .system(style, design: .rounded, weight: weight)
    }
}

// MARK: Modifiers

struct MinaCard: ViewModifier {
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(MinaTheme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(MinaTheme.border, lineWidth: 1))
    }
}

/// iOS writes white on a filled button: 2.1:1 on `bottle`, 2.5:1 on `diaper`,
/// 2.7:1 on `nursing` and `accent`, 3:1 on `sleep` and `note`. The dark text is
/// 5:1 or better on all of them, but not on `danger`. A disabled button loses
/// its fill, so its label goes quiet instead.
struct FillLabel: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content.foregroundStyle(isEnabled ? MinaTheme.onFill : MinaTheme.textMuted)
    }
}

/// Keeps scroll content readable on an iPad: past `max` points the column
/// stops growing and sits centered, so cards never stretch across a 13-inch
/// screen. On a phone (compact width) it does nothing at all.
struct ReadableWidth: ViewModifier {
    var max: CGFloat
    @Environment(\.horizontalSizeClass) private var sizeClass

    func body(content: Content) -> some View {
        if sizeClass == .regular {
            content
                .padding(.horizontal, 8)
                .frame(maxWidth: max)
                .frame(maxWidth: .infinity)
        } else {
            content
        }
    }
}

extension View {
    func minaCard(padding: CGFloat = 16) -> some View { modifier(MinaCard(padding: padding)) }

    /// For the label of a `.borderedProminent` button, inside the button.
    func fillLabel() -> some View { modifier(FillLabel()) }

    /// Centers content in a column no wider than `max` on regular-width
    /// screens (iPad). Apply to a scroll view's content, or to a `Form`.
    func readableWidth(_ max: CGFloat = 680) -> some View { modifier(ReadableWidth(max: max)) }

    /// A sheet that presents as a centered form on iPad (iOS 18+) instead of
    /// a full-height page sheet; unchanged on iPhone and on iOS 17.
    @ViewBuilder
    func minaSheet() -> some View {
        if #available(iOS 18.0, *) {
            presentationSizing(.form)
        } else {
            self
        }
    }

    /// The warm page background every full screen and sheet sits on.
    func minaCanvas() -> some View { background(MinaTheme.canvas.ignoresSafeArea()) }

    /// Shows `message` in a one-button alert and clears it on dismiss. Every
    /// screen keeps its failure in an optional `String`, so this is the whole
    /// error path: `.errorAlert($error)`.
    func errorAlert(_ message: Binding<String?>, title: String = "Couldn't save") -> some View {
        alert(title, isPresented: Binding(get: { message.wrappedValue != nil },
                                          set: { if !$0 { message.wrappedValue = nil } })) {
            Button("OK") {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}
