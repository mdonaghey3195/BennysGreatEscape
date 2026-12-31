//
//  GameView.swift
//  Benny's Great Escape
//
//  Hosts the SpriteKit scene and the score readout, and holds the title screen
//  over the top until the player taps to begin — PLAY for the main game, or a
//  tile on the Chapters card for one chapter of it (see `Chapters.swift`).
//

import SpriteKit
import SwiftUI

struct GameView: View {
    @AppStorage("bestScore") private var bestScore = 0

    /// Each chapter's own best, for the scoreboard during a chapter run — see
    /// `shownBest`.
    @AppStorage(ChapterProgress.chaseBestKey) private var chaseBest = 0
    @AppStorage(ChapterProgress.skyBestKey) private var skyBest = 0

    /// The chapter being played, or `nil` for the main game. Set when a run
    /// starts and cleared on the way back to the title; the scene keeps its
    /// own copy, which is the one that decides how the run goes.
    @State private var chapter: Chapter?

    /// The bonus bones on the scoreboard in phase two: at stake, banked into
    /// the score at the end of the phase, or lost to an acorn.
    @State private var bonus: GameScene.Bonus = .none
    /// A lost bonus turns red first and only then drops away, so the loss
    /// reads before it goes.
    @State private var bonusDropping = false
    /// A banked or lost bonus swells a touch as it changes colour, then a
    /// banked one settles back, gold, for the rest of the run.
    @State private var bonusPopping = false

    /// Up in the sky with the squadron, where the scoreboard is open with the
    /// bonus panel: from the start in chapter 2, and in the main game from the
    /// moment the squadron starts, when it grows open. The park's board is
    /// shut, with no bonus.
    @State private var inTheSky = false

    /// Built once and held. Creating the scene inside `body` — even indirectly,
    /// via a `GeometryReader` — hands `SpriteView` a brand new scene on every
    /// re-render, so recording a best score would restart the game that just
    /// ended.
    @State private var scene = GameScene.make()

    /// Drawn here rather than as an `SKLabelNode` so it always lands inside the
    /// safe area — the scene is scaled with `.aspectFill`, which crops whichever
    /// edges don't match the screen's aspect.
    @State private var score = 0

    /// Three states, not two: while the opening clip runs, neither the title
    /// nor the score belongs over the top of it.
    @State private var phase: Phase = .title

    private enum Phase {
        case title, intro, playing
    }

    // Each control is taught once, ever.
    @AppStorage("seenJumpHint") private var seenJumpHint = false
    @AppStorage("seenSlideHint") private var seenSlideHint = false

    /// Set on the Settings page; read here only to tell `Music` about it at
    /// launch. Deliberately separate from whether the game currently wants
    /// music — see `Music`.
    @AppStorage("musicOn") private var musicOn = true
    @State private var hint: Hint?

    /// Play was tapped before the run's art had finished loading. The run
    /// starts on its own the moment it has — see `start`.
    @State private var startWhenReady = false

    private enum Hint {
        case jump, slide
    }

    var body: some View {
        ZStack(alignment: .top) {
            SpriteView(scene: scene)
                .ignoresSafeArea()

            // Always in the tree, shown by opacity, rather than added when the
            // run begins. A view's first layout is its dear one — the rounded
            // font, the symbol, the shadow are all loaded then — and added on
            // the frame the run started it measured 60–120 ms of main thread,
            // with the hint card: a visible catch on Benny's first stride.
            // Laid out here at launch it costs the title screen instead, where
            // nothing is moving. Hit-testing is off while hidden so the clip's
            // skip-tap still reaches the scene.
            scoreboard
                .opacity(phase == .playing ? 1 : 0)
                .allowsHitTesting(phase == .playing)
                .animation(.easeOut(duration: 0.35), value: phase)

            // The same for the hint card: one of each is laid out invisibly at
            // launch, so the first one that matters is a fade and not a build.
            if hint == nil {
                HintCard(symbol: "arrow.up", title: "JUMP!", detail: "Swipe up to leap over obstacles.")
                    .opacity(0)
                    .allowsHitTesting(false)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 60)
            }

            // Sits above the scene and takes the first tap itself, so the
            // scene's own touch handling stays purely swipe-and-retry.
            if phase == .title {
                TitleView(bestScore: bestScore, onStart: { start() }, onStartChapter: { start($0) })
                    .transition(.opacity)
            }

            if let hint {
                hintCard(hint)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 60)
                    .allowsHitTesting(false)
            }

            // Only ever seen on a tap that beat the loading, which on a phone
            // means a tap within about a second of launch.
            if startWhenReady {
                Text("Loading…")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(.black.opacity(0.35), in: Capsule())
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 40)
                    .transition(.opacity)
            }
        }
        .statusBarHidden()
        .onAppear {
            #if DEBUG
            // `-ResetChapters`: start from a player who has reached nothing,
            // for trying the locked Chapters card. Not remembered between
            // launches — see `LaunchMemory` — so it resets once per Run.
            if HitboxLab.arguments.contains("-ResetChapters") { ChapterProgress.reset() }
            #endif
            Music.shared.isEnabled = musicOn
            // The same switch. The settings row says "Turn game sounds on or
            // off", and the effects are game sounds.
            Sfx.shared.isEnabled = musicOn
            // Both loaded up front: an effect that decodes its file on the frame
            // it first plays, and a haptic generator that spins the engine up on
            // the frame it first fires, are both a miss.
            Probe.time("Sfx.prepare") { Sfx.shared.prepare() }
            Probe.time("Music.prepare") { Music.shared.prepare() }
            Probe.time("Haptics.prepare") { Haptics.prepare() }
            // Game Center is *not* signed into here. It used to be, and the
            // sign-in finishes a second or so after launch with a system
            // banner — or, signed out, a sheet — on the main thread: measured
            // at 450–600 ms of stall in the simulator, landing under the title
            // or, for a quick tap on Play, on the opening clip. It now happens
            // at the first game over, where the screen is still and the
            // player is reading "Tap to retry", or when the board is opened.
            // `Leaderboard.submit` holds that first score until it is signed in.
            scene.onScoreChange = { score = $0 }
            scene.onGameOver = {
                if let chapter = scene.chapter {
                    // Played from the Chapters card. Never the leaderboard and
                    // never the title screen's best, whatever the score: only
                    // the chapter's own best, in its own points.
                    if ChapterProgress.isTestRun(chapter) {
                        scene.note("test run: chapter \(chapter.number) at \($0) kept out of its best")
                    } else {
                        ChapterProgress.record($0, in: chapter)
                        if chapter == .sky { ChapterProgress.recordBones(scene.bankedBones) }
                        scene.note("chapter \(chapter.number) over at \($0), best \(ChapterProgress.best(chapter))")
                    }
                } else if Leaderboard.isTestRun {
                    // Played with a debug shortcut on: a score no player could
                    // get, kept off the board and out of the best.
                    scene.note("test run: \($0) kept off the board and the best")
                } else {
                    bestScore = max(bestScore, $0)
                    // Every run, not just the ones that beat the local best.
                    // Game Center keeps the higher of the two itself, and
                    // posting unconditionally means a score still reaches the
                    // board on a device whose `bestScore` was wiped by a restore.
                    Leaderboard.shared.submit($0)
                }
                Music.shared.duck()
            }
            scene.onRetry = {
                Music.shared.unduck()
                // Back to the park, the board shutting as it opened, unless
                // this is chapter 2, which is all sky.
                if chapter != .sky {
                    withAnimation(WoodScoreboard.opening) { inTheSky = false }
                }
            }
            scene.onSquadronStarted = {
                withAnimation(WoodScoreboard.opening) { inTheSky = true }
            }
            scene.onBonus = { change in
                switch change {
                case .none:
                    bonus = .none
                    bonusDropping = false
                    bonusPopping = false
                case .atStake:
                    bonusDropping = false
                    bonusPopping = false
                    withAnimation(.snappy) { bonus = change }
                case .banked:
                    // It turns gold and swells as the score takes it, then
                    // settles and stays, so the end of the run still shows
                    // what the bones were worth. (The old corner's line went;
                    // a board left reading 0 beside "+5" read as a mistake.)
                    withAnimation(.snappy) {
                        bonus = change
                        bonusPopping = true
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                        if bonus == change {
                            withAnimation(.easeOut(duration: 0.3)) { bonusPopping = false }
                        }
                    }
                case .lost:
                    // It goes red and swells a touch, long enough to be seen,
                    // then drops away. Fading as it reddened, it only ever
                    // showed as a smudge.
                    withAnimation(.easeOut(duration: 0.15)) {
                        bonus = change
                        bonusPopping = true
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                        guard bonus == change else { return }
                        withAnimation(.easeIn(duration: 0.45)) { bonusDropping = true }
                    }
                }
            }
            scene.onChapterReached = { reached in
                ChapterProgress.reach(reached)
                scene.note("reached chapter \(reached.number)")
            }
            scene.onIntroFinished = beginPlaying
            scene.onFirstLowObstacle = {
                guard !seenSlideHint else { return }
                seenSlideHint = true
                show(.slide)
            }
            Probe.mark("title up")
            #if DEBUG
            // `-AutoPlay`: taps Play two seconds in — see `GameScene.autoplayTick`.
            // `-StartChapter 2` taps that chapter's tile instead, with or without
            // it, and whether or not the chapter is open yet.
            let startChapter = HitboxLab.argument("-StartChapter")
                .flatMap { Int($0) }
                .flatMap(Chapter.init(rawValue:))
            if GameScene.autoplays || startChapter != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { start(startChapter) }
            }
            #endif
        }
    }

    @ViewBuilder
    private func hintCard(_ hint: Hint) -> some View {
        switch hint {
        case .jump:
            HintCard(symbol: "arrow.up", title: "JUMP!", detail: "Swipe up to leap over obstacles.")
        case .slide:
            HintCard(symbol: "arrow.down", title: "DUCK!", detail: "Swipe down to slide under low obstacles.")
        }
    }

    private func show(_ which: Hint) {
        scene.note("hint card \(which)")
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { hint = which }
        Task {
            try? await Task.sleep(for: .seconds(3.5))
            withAnimation(.easeOut(duration: 0.3)) {
                if hint == which { hint = nil }
            }
        }
    }

    /// Play, which now rolls the opening clip rather than dropping straight
    /// into a run.
    ///
    /// The card can be dropped in the same turn because the scene isn't
    /// changing under it — the clip has been standing there behind it since the
    /// world was built. See `stageIntro`.
    ///
    /// Held until the run's art is decoded and on the GPU. `ArtWarmer` starts
    /// that the moment the scene is built, and on a phone it is done well
    /// before a finger can reach the button; the hold is for the tap that
    /// isn't, so that a run never opens on a frame that is still loading.
    ///
    /// `chapter` is a tile on the Chapters card, or `nil` for PLAY. Chapter 1
    /// starts the way PLAY does, clip and all. Chapter 2 has no clip in front
    /// of it — it opens in the sky, on the rabbit — so it goes straight to
    /// playing, and it waits on the launch's and the sky's art as well as the
    /// run's, since it opens on them. The Chapters card starts loading those
    /// while it is up.
    private func start(_ chapter: Chapter? = nil) {
        guard chapter?.isBuilt ?? true else { return }
        let missing = Self.art(for: chapter).filter { !GameScene.ArtWarmer.isReady($0) }
        if let first = missing.first {
            guard !startWhenReady else { return }
            withAnimation(.easeOut(duration: 0.2)) { startWhenReady = true }
            for stage in missing { GameScene.ArtWarmer.warm(stage) }
            GameScene.ArtWarmer.whenReady(first) {
                startWhenReady = false
                start(chapter)
            }
            return
        }
        Probe.mark(chapter.map { "chapter \($0.number) tapped" } ?? "Play tapped")
        self.chapter = chapter
        // The board as the run begins, set while the row is still hidden and
        // never animated: chapter 2 appears open rather than opening.
        var unanimated = Transaction()
        unanimated.disablesAnimations = true
        withTransaction(unanimated) { inTheSky = chapter == .sky }
        scene.start(chapter: chapter)
        if chapter == .sky {
            beginPlaying()
        } else {
            withAnimation(.easeOut(duration: 0.35)) { phase = .intro }
        }
    }

    private static func art(for chapter: Chapter?) -> [GameScene.ArtWarmer.Stage] {
        chapter == .sky ? [.run, .launch, .flight] : [.run]
    }

    /// The clip is over — either it played out or it was tapped away — and this
    /// is the moment the game actually begins.
    ///
    /// The theme starts here rather than on Play, so the clip runs silent and
    /// the music lands with Benny. Likewise the jump hint, which would otherwise
    /// have come and gone before there was anything to jump.
    ///
    /// Chapter 2 comes straight here from `start`, and never shows the jump
    /// hint: there is nothing to jump in the sky.
    private func beginPlaying() {
        scene.note("run begins")
        Music.shared.play()
        withAnimation(.easeOut(duration: 0.35)) { phase = .playing }
        if chapter != .sky, !seenJumpHint {
            seenJumpHint = true
            show(.jump)
        }
    }

    /// Back out to the title. The scene is wound back to its opening state so
    /// the next Play is a fresh run rather than resuming a half-finished one.
    private func returnToTitle() {
        scene.returnToTitle()
        Music.shared.stop()
        score = 0
        chapter = nil
        // Shutting as it fades, rather than jumping to two panels first.
        withAnimation(WoodScoreboard.opening) { inTheSky = false }
        withAnimation(.easeOut(duration: 0.3)) { phase = .title }
    }

    /// The row across the top: Matt's wooden back button tucked into the top
    /// left corner, and his scoreboard in the middle, the same height and from
    /// the same top. The board is shut in the park and open in the sky: it
    /// grows open as the squadron starts, the bonus panel appearing between
    /// SCORE and BEST, and shuts on a retry back to the park (see
    /// `WoodScoreboard`). Chapter 2 starts open: `start` changes it while the
    /// row is still hidden.
    ///
    /// The board is always laid out, its bonus counter too, for the reason
    /// the row itself is: a first layout would otherwise land mid-run, just as
    /// the squirrels arrive.
    ///
    /// The button sits further into the corner than the safe area allows: see
    /// `backButtonShift`. The reader is only for that. It fills the safe area,
    /// so its left edge in the window is the inset; its blank space takes no
    /// touches, so swipes and taps still reach the scene.
    private var scoreboard: some View {
        GeometryReader { row in
            ZStack(alignment: .top) {
                WoodScoreboard(score: score, bonus: bonus, bonusDropping: bonusDropping,
                               bonusPopping: bonusPopping, best: shownBest,
                               open: inTheSky ? 1 : 0)

                HStack {
                    // Sits above the SpriteView, so it takes the tap rather than the
                    // scene turning it into a jump.
                    WoodBackButton(action: returnToTitle)
                        .offset(x: Self.backButtonShift(safeInset: row.frame(in: .global).minX))
                    Spacer()
                }
            }
            // 4, not the 8 the old corner had: the board is as tall as the room
            // above the top lane allows, and every point up is a point clear of it.
            .padding(.top, 4)
        }
    }

    /// How far the back button moves from the safe area's left edge. In
    /// landscape the safe area keeps that whole side clear of the Dynamic
    /// Island (or the notch), but the island sits halfway down: up in the
    /// corner the only thing in the way is the screen's rounded corner, whose
    /// radius runs close to the inset on every iPhone with an island or a
    /// notch. 26 points in from the inset's line leaves the button's own
    /// rounded corner about 3 points inside the screen's, near the 4 above it:
    /// on the iPhone 17 Pro Max 36 points from the edge, where the safe area
    /// and the old padding made it 82. Any further and the corner clips it
    /// (tried: at 12 it cut the button's top left away). With no inset, on an
    /// iPhone SE's square corners, a plain 12 from the edge.
    ///
    /// The inset is read from the row's frame rather than a reader's
    /// `safeAreaInsets`, which, on a reader stretched past the safe area,
    /// came back 0.
    private static func backButtonShift(safeInset inset: CGFloat) -> CGFloat {
        max(12, inset - 26) - inset
    }

    /// The best on the scoreboard: the main game's, or during a chapter run that
    /// chapter's own, so it is counted in the same points as the score beside
    /// it — chapter 2 counts from 0, where the main game is at 100.
    private var shownBest: Int {
        switch chapter {
        case nil: bestScore
        case .chase: chaseBest
        case .sky: skyBest
        }
    }
}

#Preview {
    GameView()
}
