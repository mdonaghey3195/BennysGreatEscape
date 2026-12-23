//
//  GameStyle.swift
//  Benny's Great Escape
//
//  The handful of tokens the illustrated screens share, pulled from the
//  artwork itself so the SwiftUI parts sit on top of it seamlessly.
//

import SwiftUI

enum GameStyle {
    /// Sampled from the About page's parchment panel.
    static let parchment = Color(red: 245 / 255, green: 229 / 255, blue: 201 / 255)

    /// The deep navy the headings are set in.
    static let ink = Color(red: 0.10, green: 0.20, blue: 0.35)

    /// Laid over a painted button while a finger is down. The title screen's
    /// buttons live inside the illustration, so they can't light up on their
    /// own — this is the only way they can answer a press.
    ///
    /// Slightly blue rather than pure black, because a flat black wash reads as
    /// a dimmed screenshot; a cool shadow reads as a shadow.
    static let pressShadow = Color(red: 0.06, green: 0.07, blue: 0.12).opacity(0.16)

    /// The amber of the painted buttons.
    static let amber = Color(red: 0.98, green: 0.76, blue: 0.24)
    static let amberDeep = Color(red: 0.85, green: 0.58, blue: 0.10)

    /// The brown the Chapters card's lock is drawn in. Darker than the paw
    /// prints the About page's headings carry, so it holds small on a light disc.
    static let bark = Color(red: 0.47, green: 0.27, blue: 0.10)

    /// The scoreboard's lettering, sampled from the labels on Matt's board: the
    /// cream they are filled with and the dark brown edge round them.
    static let boardCream = Color(red: 252 / 255, green: 223 / 255, blue: 183 / 255)
    static let boardInk = Color(red: 62 / 255, green: 21 / 255, blue: 1 / 255)
}

/// The way out of a run: Matt's taupe wooden button with a cream arrow
/// (`back_button_wood`, Dec 2026), at the left end of the scoreboard's row and
/// as tall as the board, so the two read as one row. 56 by 44 points, the size
/// a thumb should be asked to find.
struct WoodBackButton: View {
    let action: () -> Void
    var label = "Back"

    /// The art, trimmed to its edges, is 1390 by 1084.
    private static let aspect: CGFloat = 1390.0 / 1084

    var body: some View {
        Button(action: action) {
            Image("back_button_wood")
                .resizable()
                .interpolation(.high)
                .frame(width: WoodScoreboard.height * Self.aspect, height: WoodScoreboard.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(SpringyButton())
        .accessibilityLabel(label)
    }
}

struct SpringyButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
            .hapticOnPress(configuration.isPressed)
    }
}

private extension View {
    /// A tick as the finger lands, not as it lifts.
    ///
    /// Fired from the button styles rather than from the buttons, so every
    /// painted button in the app gets it without being told — the title
    /// screen's three, and both ways back out. `onChange` rather than a plain
    /// call in `makeBody`, because a style's body is evaluated whenever SwiftUI
    /// feels like it and a haptic fired from one would go off at random.
    func hapticOnPress(_ isPressed: Bool) -> some View {
        onChange(of: isPressed) { _, pressed in
            if pressed { Haptics.press() }
        }
    }
}

/// Lays a button-shaped shadow over a painted button while a finger is down.
///
/// Buttons that live inside an illustration can't light up on their own, so a
/// press is answered by darkening them. Shared by the title screen and the
/// settings BACK plate so every painted button answers a press the same way.
///
/// The shadow is an *overlay* rather than the button's label, and the label
/// stays a plain `Color.clear`. That keeps the hit-testing path identical to a
/// button with no press state at all — a label held at zero opacity is the kind
/// of thing that can quietly stop taking taps.
struct PressTint: ButtonStyle {
    let shadow: CGSize
    let cornerRadius: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(GameStyle.pressShadow)
                    .frame(width: shadow.width, height: shadow.height)
                    .opacity(configuration.isPressed ? 1 : 0)
                    .allowsHitTesting(false)
            }
            // Instant down, gentle up. A press has to register the moment the
            // finger lands; fading *in* would make the button feel slow, while
            // snapping back out looks like a glitch rather than a release.
            .animation(configuration.isPressed ? nil : .easeOut(duration: 0.22),
                       value: configuration.isPressed)
            .hapticOnPress(configuration.isPressed)
    }
}
