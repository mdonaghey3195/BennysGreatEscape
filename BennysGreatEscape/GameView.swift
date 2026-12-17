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

    /// Each chapter's own best, for the corner of the screen during a chapter
    /// run — see `shownBest`.
    @AppStorage(ChapterProgress.chaseBestKey) private var chaseBest = 0
    @AppStorage(ChapterProgress.skyBestKey) private var skyBest = 0

    /// The chapter being played, or `nil` for the main game. Set when a run
    /// starts and cleared on the way back to the title; the scene keeps its
    /// own copy, which is the one that decides how the run goes.
    @State private var chapter: Chapter?

    /// The bonus bones' line under the score in phase two: at stake, banked
    /// into the score at the end of the phase, or lost to an acorn.
    @State private var bonus: GameScene.Bonus = .none
    /// A lost bonus turns red first and only then drops away, so the loss
    /// reads before it goes.
    @State private var bonusDropping = false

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
            scene.onRetry = { Music.shared.unduck() }
            scene.onBonus = { change in
                switch change {
                case .none:
                    bonus = .none
                    bonusDropping = false
                case .atStake:
                    bonusDropping = false
                    withAnimation(.snappy) { bonus = change }
                case .banked:
                    // It brightens as the score takes it, then goes.
                    withAnimation(.snappy) { bonus = change }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                        if bonus == change {
                            withAnimation(.easeOut(duration: 0.4)) { bonus = .none }
                        }
                    }
                case .lost:
                    // It goes red and swells a touch, long enough to be seen,
                    // then drops away. Fading as it reddened, it only ever
                    // showed as a grey smudge sliding over "Best".
                    withAnimation(.easeOut(duration: 0.15)) { bonus = change }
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
        withAnimation(.easeOut(duration: 0.3)) { phase = .title }
    }

    private var scoreboard: some View {
        HStack(alignment: .top) {
            // Sits above the SpriteView, so it takes the tap rather than the
            // scene turning it into a jump.
            CircleBackButton(action: returnToTitle)

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                Text("\(score)")
                    .font(.system(size: 40, weight: .heavy, design: .rounded))
                    .foregroundStyle(.black)
                    .contentTransition(.numericText())
                    .animation(.snappy, value: score)

                bonusLine

                if shownBest > 0 {
                    Text("Best \(shownBest)")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        // 0.7, up from 0.55. Sampled off the sky actually
                        // behind this corner of the HUD, 0.55 gives 4.01:1 and
                        // this gives 6.30:1 — the first is under the 4.5:1
                        // readability bar and this is comfortably over it.
                        //
                        // Still clearly secondary to the score above it, which
                        // runs at full strength and measures 11.5:1 on screen.
                        .foregroundStyle(.black.opacity(0.7))
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    /// The bonus bones caught, under the score: a bone and the points, at
    /// stake in the same ink as "Best", amber as they are banked into the
    /// score, red as they are lost. Only there once he has caught one.
    @ViewBuilder
    private var bonusLine: some View {
        if let points = bonusPoints {
            HStack(spacing: 5) {
                BoneGlyph()
                    .frame(width: 22, height: 11)
                Text("+\(points)")
                    .contentTransition(.numericText())
            }
            .font(.system(size: 17, weight: .heavy, design: .rounded))
            .foregroundStyle(bonusColour)
            .scaleEffect(bonus == .banked(points) ? 1.15 : bonusLost ? 1.1 : 1, anchor: .trailing)
            .offset(y: bonusDropping ? 16 : 0)
            .rotationEffect(.degrees(bonusDropping ? 12 : 0), anchor: .trailing)
            .opacity(bonusDropping ? 0 : 1)
            .transition(.opacity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(bonusDescription(points))
        }
    }

    private var bonusPoints: Int? {
        switch bonus {
        case .none: nil
        case .atStake(let points), .banked(let points), .lost(let points): points
        }
    }

    private var bonusLost: Bool {
        if case .lost = bonus { return true }
        return false
    }

    private var bonusColour: Color {
        switch bonus {
        case .banked: GameStyle.amberDeep
        case .lost: Color(red: 0.72, green: 0.13, blue: 0.10)
        case .none, .atStake: .black.opacity(0.7)
        }
    }

    private func bonusDescription(_ points: Int) -> String {
        switch bonus {
        case .banked: "Bonus of \(points) banked"
        case .lost: "Bonus of \(points) lost"
        case .none, .atStake: "Bonus of \(points) at stake"
        }
    }

    /// The best under the score: the main game's, or during a chapter run that
    /// chapter's own, so it is counted in the same points as the score above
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
