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
/// Two boards: `scoreboard_plain` (SCORE, BEST) for the run through the park,
/// and `scoreboard_bonus` (SCORE, BONUS, BEST) once the squadron is up, with
/// the bones caught at stake, banked or lost.
///
/// It is as tall as the top of the screen has room for. On a Pro Max in
/// landscape the scene shows up to about 434, and a parachute in the top lane
/// reaches 385 at the top of its bob, as does the top squirrel's leaf. At 44
/// points tall, starting 4 points down, the board ends a few scene points
/// above both, everywhere along its width.
struct WoodScoreboard: View {
    let score: Int
    /// nil in the park, which has no bones and shows the board without them.
    let bonus: GameScene.Bonus?
    /// A lost bonus goes red first and only then drops away.
    let bonusDropping: Bool
    /// The swell as a bonus is banked or lost.
    let bonusPopping: Bool
    let best: Int

    static let height: CGFloat = 44

    /// The score's lettering, and the bonus's and the best's beside their
    /// bone and trophy. The score is the one that matters mid-run.
    private static let scoreSize: CGFloat = 23
    private static let sideSize: CGFloat = 19

    private static let lostRed = Color(red: 0.90, green: 0.27, blue: 0.20)

    var body: some View {
        let board = bonus == nil ? Board.plain : Board.withBonus
        let w = Self.height * board.aspect
        let h = Self.height
        let look = bonusLook
        Image(board.name)
            .resizable()
            .interpolation(.high)
            .frame(width: w, height: h)
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    WoodLettering(text: "\(score)", size: Self.scoreSize)
                        .position(x: w * board.score.x, y: h * board.score.y)

                    if bonus != nil {
                        WoodLettering(text: "\(look.points)", size: Self.sideSize, fill: look.fill)
                            .scaleEffect(look.swell, anchor: .leading)
                            .offset(y: bonusDropping ? 10 : 0)
                            .rotationEffect(.degrees(bonusDropping ? 12 : 0), anchor: .leading)
                            .opacity(bonusDropping ? 0 : 1)
                            .frame(width: w * board.bonusWidth, alignment: .leading)
                            .position(x: w * (board.bonusAt.x + board.bonusWidth / 2), y: h * board.bonusAt.y)
                    }

                    WoodLettering(text: "\(best)", size: Self.sideSize)
                        .frame(width: w * board.bestWidth, alignment: .leading)
                        .position(x: w * (board.bestAt.x + board.bestWidth / 2), y: h * board.bestAt.y)
                }
                .frame(width: w, height: h)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(description)
    }

    /// The bonus as lettered: at stake in the board's cream, gold once it is
    /// banked into the score, red as it is lost. Nought until the first bone.
    private var bonusLook: (points: Int, fill: Color, swell: CGFloat) {
        guard let bonus else { return (0, GameStyle.boardCream, 1) }
        switch bonus {
        case .none: return (0, GameStyle.boardCream, 1)
        case .atStake(let points): return (points, GameStyle.boardCream, 1)
        case .banked(let points): return (points, GameStyle.amber, bonusPopping ? 1.15 : 1)
        case .lost(let points): return (points, Self.lostRed, bonusPopping ? 1.1 : 1)
        }
    }

    private var description: String {
        var parts = ["Score \(score)"]
        if let bonus {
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

    /// Where the numbers go on each board, in fractions of it, measured off
    /// Matt's art trimmed to its edges (2084 by 366 and 1420 by 366 at full
    /// size): the score's middle under SCORE, and where the bonus and the best
    /// start, just right of the bone and the trophy and level with them.
    private struct Board {
        let name: String
        let aspect: CGFloat
        let score: CGPoint
        let bonusAt: CGPoint
        let bonusWidth: CGFloat
        let bestAt: CGPoint
        let bestWidth: CGFloat

        static let withBonus = Board(
            name: "scoreboard_bonus", aspect: 2084.0 / 366,
            score: CGPoint(x: 0.193, y: 0.63),
            bonusAt: CGPoint(x: 0.463, y: 0.605), bonusWidth: 0.18,
            bestAt: CGPoint(x: 0.779, y: 0.61), bestWidth: 0.19)

        static let plain = Board(
            name: "scoreboard_plain", aspect: 1420.0 / 366,
            score: CGPoint(x: 0.2835, y: 0.63),
            bonusAt: .zero, bonusWidth: 0,
            bestAt: CGPoint(x: 0.675, y: 0.61), bestWidth: 0.28)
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
