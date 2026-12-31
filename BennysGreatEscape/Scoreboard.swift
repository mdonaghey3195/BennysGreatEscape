//
//  Scoreboard.swift
//  Benny's Great Escape
//
//  The scoreboard across the top of the screen during a run: Matt's wooden
//  board, with the numbers lettered onto it where the art leaves room.
//

import SwiftUI

/// The score, the bonus bones in phase two, and the best, on Matt's wooden
/// board (Dec 2026). The art carries the labels, the dividers, the bone and
/// the trophy; the numbers are lettered on in the same cream and brown.
///
/// One board, which opens. Matt drew it with the bonus (SCORE, BONUS, BEST)
/// and without (SCORE, BEST), and the one without is the one with the bonus
/// panel cut out, pixel for pixel. So only `scoreboard_bonus` is drawn, in
/// three pieces. Shut, as in the park, it is his board without the bonus. As
/// the squadron starts it grows from the middle: SCORE slides left and BEST
/// right, the one divider splits in two, and the bonus panel opens between
/// them, its counter popping on once it is open. A retry back to the park
/// shuts it the same way. Nothing fades or swaps, so it reads as one board.
///
/// It is as tall as the top of the screen has room for. On a Pro Max in
/// landscape the scene shows up to about 434, and a parachute in the top lane
/// reaches 385 at the top of its bob, as does the top squirrel's leaf. At 44
/// points tall, starting 4 points down, the board ends a few scene points
/// above both, everywhere along its width.
struct WoodScoreboard: View, Animatable {
    let score: Int
    /// Nought until the first bone. Shown only with the board open.
    let bonus: GameScene.Bonus
    /// A lost bonus goes red first and only then drops away.
    let bonusDropping: Bool
    /// The swell as a bonus is banked or lost.
    let bonusPopping: Bool
    let best: Int
    /// 0 shut (SCORE and BEST), 1 open (the bonus panel between them).
    /// Animated, the board grows from one to the other.
    var open: CGFloat

    var animatableData: CGFloat {
        get { open }
        set { open = newValue }
    }

    static let height: CGFloat = 44

    /// The board opening or shutting: a spring with no bounce, quick to start
    /// and easing off as it gets there. (A bounce would overshoot the panel's
    /// width, and the art has nothing past it.)
    ///
    /// In a Debug build, `-SlowBoard 20` in `lab.args` (see
    /// `HitboxLab.arguments`) makes it take 20 seconds instead, to watch it
    /// open and shut a step at a time.
    static var opening: Animation {
        #if DEBUG
        if let seconds = HitboxLab.argument("-SlowBoard").flatMap(Double.init) {
            return .smooth(duration: seconds)
        }
        #endif
        return .smooth(duration: 0.5)
    }

    /// The score's lettering, and the bonus's and the best's beside their
    /// bone and trophy. The score is the one that matters mid-run.
    private static let scoreSize: CGFloat = 23
    private static let sideSize: CGFloat = 19

    private static let lostRed = Color(red: 0.90, green: 0.27, blue: 0.20)

    /// How open to draw it, kept between shut and open. A change that lands
    /// mid-animation without an animation of its own, such as chapter 2
    /// started while the board was still shutting from the run before, has
    /// what was left of the old animation added on top: `open` runs past 1
    /// for a moment, and drawn as it was, the gap outgrew the bonus panel and
    /// showed the dividers' edges twice. (Seen in the Simulator.)
    private var shown: CGFloat { min(max(open, 0), 1) }

    var body: some View {
        let h = Self.height
        let s = h / Art.height                  // points per pixel of the art
        let full = Art.width * s
        let side = Art.side * s
        let w = (Art.shut + (Art.width - Art.shut) * shown) * s
        let look = bonusLook
        let counter = self.counter
        Canvas { context, _ in
            let art = context.resolve(Image(Art.name).interpolation(.high))
            // The whole art drawn from x, showing only from `from` to `to`. The
            // clip is square-edged so the pieces meet with no seam: a soft edge
            // on each would leave a faint line where two meet.
            func piece(at x: CGFloat, from: CGFloat, to: CGFloat) {
                guard to > from else { return }
                var clipped = context
                clipped.clip(to: Path(CGRect(x: from, y: 0, width: to - from, height: h)),
                             style: FillStyle(antialiased: false))
                clipped.draw(art, in: CGRect(x: x, y: 0, width: full, height: h))
            }
            if w < 2 * side {
                // The two dividers still overlap: cut down the middle of where
                // they lie, which, shut, is Matt's board without the bonus.
                piece(at: 0, from: 0, to: w / 2)
                piece(at: w - full, from: w / 2, to: w)
            } else {
                // The bonus panel, centred, shown from its middle out as the
                // gap between the dividers widens.
                piece(at: (w - full) / 2, from: side, to: w - side)
                piece(at: 0, from: 0, to: side)
                piece(at: w - full, from: w - side, to: w)
            }
        }
        .frame(width: w, height: h)
        .overlay(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                // Each number rides on its piece of the board.
                WoodLettering(text: "\(score)", size: Self.scoreSize)
                    .position(x: Art.scoreX * s, y: h * Art.scoreY)

                // Always laid out, for the reason the board is: see GameView.
                WoodLettering(text: "\(look.points)", size: Self.sideSize, fill: look.fill)
                    .scaleEffect(look.swell * counter.scale, anchor: .leading)
                    .offset(y: bonusDropping ? 10 : 0)
                    .rotationEffect(.degrees(bonusDropping ? 12 : 0), anchor: .leading)
                    .opacity(bonusDropping ? 0 : counter.opacity)
                    .frame(width: Art.room * s, alignment: .leading)
                    .position(x: w / 2 + (Art.bonusX - Art.width / 2 + Art.room / 2) * s,
                              y: h * Art.bonusY)

                WoodLettering(text: "\(best)", size: Self.sideSize)
                    .frame(width: Art.room * s, alignment: .leading)
                    .position(x: w - (Art.width - Art.bestX - Art.room / 2) * s, y: h * Art.bestY)
            }
            .frame(width: w, height: h)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(description)
    }

    /// The bonus counter pops on as the panel finishes opening and off as it
    /// starts to shut: nothing up to 80% open, then up to full size by 100%,
    /// overshooting a touch on the way (an ease-out-back). Worked out from
    /// how open the board is rather than animated on its own, so it can't get
    /// out of step.
    private var counter: (scale: CGFloat, opacity: Double) {
        let q = min(max((shown - 0.8) / 0.2, 0), 1)
        let t = q - 1
        let back = 1 + 3.2 * t * t * t + 2.2 * t * t
        return (0.4 + 0.6 * back, Double(min(q / 0.3, 1)))
    }

    /// The bonus as lettered: at stake in the board's cream, gold once it is
    /// banked into the score, red as it is lost. Nought until the first bone.
    private var bonusLook: (points: Int, fill: Color, swell: CGFloat) {
        switch bonus {
        case .none: return (0, GameStyle.boardCream, 1)
        case .atStake(let points): return (points, GameStyle.boardCream, 1)
        case .banked(let points): return (points, GameStyle.amber, bonusPopping ? 1.15 : 1)
        case .lost(let points): return (points, Self.lostRed, bonusPopping ? 1.1 : 1)
        }
    }

    private var description: String {
        var parts = ["Score \(score)"]
        if shown > 0.5 {
            switch bonus {
            case .none: parts.append("no bonus yet")
            case .atStake(let points): parts.append("bonus of \(points) at stake")
            case .banked(let points): parts.append("bonus of \(points) banked")
            case .lost(let points): parts.append("bonus of \(points) lost")
            }
        }
        parts.append("best \(best)")
        return parts.joined(separator: ", ")
    }

    /// Matt's board with the bonus, in pixels of the art at full size, trimmed
    /// to its edges: 2084 by 366. His board without it is the first 710
    /// columns and the last 710, each cut down the middle of a divider 16
    /// wide. So each side's piece, its divider whole, is 718 wide; shut, the
    /// two pieces overlap by a divider's width, and open, the bonus panel
    /// between them is 648.
    private enum Art {
        static let name = "scoreboard_bonus"
        static let width: CGFloat = 2084
        static let height: CGFloat = 366
        static let side: CGFloat = 718
        static let divider: CGFloat = 16
        /// 1420: his board without the bonus.
        static let shut = 2 * side - divider

        /// Where the numbers go: the score's middle under SCORE, and where the
        /// bonus and the best start, just right of the bone and the trophy and
        /// level with them. Across in pixels of the whole art (the score in the
        /// left piece, the bonus in the panel, the best in the right piece),
        /// down in fractions of its height.
        static let scoreX: CGFloat = 402
        static let scoreY: CGFloat = 0.63
        static let bonusX: CGFloat = 965
        static let bonusY: CGFloat = 0.605
        static let bestX: CGFloat = 1623
        static let bestY: CGFloat = 0.61
        /// Room for the bonus and the best right of where they start.
        static let room: CGFloat = 390
    }
}

/// Numbers lettered like the board's own labels: cream, with a thick dark
/// brown edge all the way round. The edge is the same text drawn twelve times
/// a couple of points out in every direction, under the fill.
///
/// The numbers change in a snap. The rolling `.numericText()` the old corner
/// used blurs each digit on its way through, and with twelve brown copies
/// under the cream that blur showed as a brown smudge on every point scored.
struct WoodLettering: View {
    let text: String
    let size: CGFloat
    var fill: Color = GameStyle.boardCream

    var body: some View {
        let font = Font.system(size: size, weight: .black, design: .rounded).monospacedDigit()
        let edge = max(1.6, size * 0.08)
        ZStack {
            ForEach(0..<12, id: \.self) { step in
                let angle = CGFloat(step) * .pi / 6
                Text(text)
                    .font(font)
                    .foregroundStyle(GameStyle.boardInk)
                    .offset(x: edge * cos(angle), y: edge * sin(angle))
            }
            Text(text)
                .font(font)
                .foregroundStyle(fill)
        }
        .fixedSize()
    }
}
