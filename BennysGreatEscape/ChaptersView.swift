//
//  ChaptersView.swift
//  Benny's Great Escape
//
//  The Chapters card: a popup over the title screen, opened from the painted
//  CHAPTERS button, and drawn rather than painted for the reason
//  `LeaderboardView` gives — there is no card art to lay it over, so it is made
//  of the same parchment, ink and amber, and the two popups agree.
//
//  One tile a chapter, side by side: its picture, its number and name, and how
//  far the player has got in it. A tile that is open is the button that plays
//  it. One that isn't is greyed, padlocked and says what opens it. What is
//  open, and the bests, come from `ChapterProgress` through `@AppStorage`, so a
//  run that opens a chapter is on the card the next time it is shown.
//

import SwiftUI

struct ChaptersView: View {
    /// Plays a chapter. `TitleView` passes it up to `GameView`, which owns the
    /// scene; this view only knows which tile was tapped.
    let onPlay: (Chapter) -> Void

    /// Closed by `TitleView`, which owns whether the popup is showing at all —
    /// same shape as `SettingsView.onDismiss`.
    let onDismiss: () -> Void

    @AppStorage(ChapterProgress.reachedKey) private var reached = 1
    @AppStorage(ChapterProgress.chaseBestKey) private var chaseBest = 0
    @AppStorage(ChapterProgress.skyBestKey) private var skyBest = 0
    @AppStorage(ChapterProgress.skyBonesKey) private var skyBones = 0

    var body: some View {
        ZStack(alignment: .topTrailing) {
            // As tall as the chapters on it, up to the height `TitleView`
            // allows; on a phone too short for that, it scrolls instead.
            ViewThatFits(in: .vertical) {
                panel
                ScrollView { panel }
            }

            // The leaderboard's way out, for the same reason: a plain disc,
            // since there's no painted card to carve a BACK plate into.
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .black))
                    .foregroundStyle(GameStyle.ink.opacity(0.7))
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(.white.opacity(0.7)))
            }
            .padding(10)
            .accessibilityLabel("Close")
        }
        .background(GameStyle.parchment)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: .black.opacity(0.35), radius: 20, y: 10)
        .onAppear {
            // Chapter 2 starts in the sky, on art a main-game run only loads
            // on its way to the launch. Loading it while the card is up means
            // it is ready by the time a thumb reaches the tile, and the
            // "Loading…" note is only ever seen after a very quick tap.
            if isOpen(.sky) {
                GameScene.ArtWarmer.warm(.launch)
                GameScene.ArtWarmer.warm(.flight)
            }
        }
    }

    private func isOpen(_ chapter: Chapter) -> Bool {
        chapter.isBuilt && chapter.number <= reached
    }

    private func best(_ chapter: Chapter) -> Int {
        switch chapter {
        case .chase: chaseBest
        case .sky: skyBest
        }
    }

    // MARK: - Panel

    private var panel: some View {
        VStack(spacing: 0) {
            heading

            // One line on most phones. What opens a locked chapter is said on
            // its own tile.
            Text("Chapter runs don't count toward the leaderboard.")
                .font(.system(size: 13.5, weight: .medium, design: .rounded))
                .foregroundStyle(GameStyle.ink.opacity(0.7))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 40)
                .padding(.bottom, 14)

            // Equal heights whichever title wraps: each tile asks for all the
            // height there is, and the row is held to the tallest of them.
            HStack(alignment: .top, spacing: 14) {
                ForEach(Chapter.allCases) { tile($0) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 22)
        }
        .padding(.bottom, 22)
    }

    private var heading: some View {
        HStack(spacing: 12) {
            Image(systemName: "book.fill")
                .font(.system(size: 20))
                .foregroundStyle(GameStyle.amberDeep)
            Text("CHAPTERS")
                .font(.system(size: 30, weight: .black, design: .rounded))
                .kerning(1.5)
                .foregroundStyle(GameStyle.ink)
            Image(systemName: "book.fill")
                .font(.system(size: 20))
                .foregroundStyle(GameStyle.amberDeep)
        }
        .padding(.top, 20)
        .padding(.bottom, 6)
    }

    // MARK: - A tile

    private func tile(_ chapter: Chapter) -> some View {
        let open = isOpen(chapter)
        return Button {
            onPlay(chapter)
        } label: {
            VStack(spacing: 0) {
                picture(chapter, open: open)

                VStack(spacing: 3) {
                    Text("CHAPTER \(chapter.number)")
                        .font(.system(size: 11, weight: .black, design: .rounded))
                        .kerning(1.2)
                        .foregroundStyle(GameStyle.ink.opacity(0.5))

                    Text(chapter.title)
                        .font(.system(size: 16, weight: .black, design: .rounded))
                        .foregroundStyle(GameStyle.ink)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)

                    status(chapter, open: open)
                        .padding(.top, 1)
                }
                .padding(.horizontal, 8)
                .padding(.top, 9)
                .padding(.bottom, 11)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(.white.opacity(open ? 0.5 : 0.3),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(SpringyButton())
        .disabled(!open)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Chapter \(chapter.number), \(chapter.title)")
        .accessibilityValue(accessibleStatus(chapter, open: open))
    }

    /// The chapter's picture, at the shape it was composed at, with a play
    /// disc on it when it can be played and a padlock over it when it can't.
    private func picture(_ chapter: Chapter, open: Bool) -> some View {
        Color.clear
            .aspectRatio(720.0 / 464.0, contentMode: .fit)
            .overlay {
                Image(chapter.picture)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .saturation(open ? 1 : 0.1)
                    .overlay { Color.black.opacity(open ? 0 : 0.3) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(alignment: open ? .bottomTrailing : .center) {
                disc(open ? "play.fill" : "lock.fill", tint: open ? .white : GameStyle.bark,
                     fill: open ? AnyShapeStyle(GameStyle.amberDeep) : AnyShapeStyle(GameStyle.parchment))
                    .padding(open ? 7 : 0)
            }
            .padding(6)
    }

    private func disc(_ symbol: String, tint: Color, fill: AnyShapeStyle) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .black))
            .foregroundStyle(tint)
            .frame(width: 36, height: 36)
            .background {
                Circle()
                    .fill(fill)
                    .overlay(Circle().strokeBorder(.white.opacity(0.85), lineWidth: 2))
                    .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
            }
    }

    @ViewBuilder
    private func status(_ chapter: Chapter, open: Bool) -> some View {
        let points = best(chapter)
        Group {
            if !chapter.isBuilt {
                Text("Coming soon")
            } else if !open {
                Text("Reach \(GameScene.Launch.trigger) to unlock")
            } else if points >= chapter.length {
                Label(completeText(chapter), systemImage: "checkmark.seal.fill")
                    .foregroundStyle(GameStyle.amberDeep)
            } else if points > 0 {
                Text("Best \(points) / \(chapter.length)")
            } else {
                Text("Tap to play")
            }
        }
        .font(.system(size: 13, weight: .bold, design: .rounded))
        .foregroundStyle(GameStyle.ink.opacity(0.65))
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }

    /// "Complete", with chapter 2's best haul of bones once there is one.
    private func completeText(_ chapter: Chapter) -> String {
        guard chapter == .sky, skyBones > 0 else { return "Complete" }
        return "Complete · \(skyBones)/\(GameScene.Squadron.Bones.schedule.count) bones"
    }

    private func accessibleStatus(_ chapter: Chapter, open: Bool) -> String {
        let points = best(chapter)
        if !chapter.isBuilt { return "Coming soon" }
        if !open { return "Locked. Reach \(GameScene.Launch.trigger) to unlock" }
        if points >= chapter.length {
            guard chapter == .sky, skyBones > 0 else { return "Complete" }
            return "Complete, \(skyBones) of \(GameScene.Squadron.Bones.schedule.count) bones"
        }
        if points > 0 { return "Best \(points) of \(chapter.length)" }
        return "Not played yet"
    }
}

#Preview {
    ChaptersView(onPlay: { _ in }, onDismiss: {})
        .frame(width: 520, height: 370)
        .padding()
        .background(Color.gray)
}
