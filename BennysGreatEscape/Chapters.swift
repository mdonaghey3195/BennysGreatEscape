//
//  Chapters.swift
//  Benny's Great Escape
//
//  The main game is one run, from the park to as far as Benny gets, and it is
//  the only thing the leaderboard ever sees. Chapters are that same story cut
//  at its seams, so a part that has been reached can be played again on its
//  own: to practise the sky without running a hundred obstacles to get there
//  first, or just to see it again.
//
//  A chapter opens the first time it is reached. Chapter 1 is open from the
//  start. Chapter 2 opens when Benny gets to the dog house at 100, in the main
//  game or in chapter 1, which is the same hundred obstacles either way.
//
//  A run played from the Chapters card never touches the leaderboard or the
//  best on the title screen. Each chapter keeps a best of its own instead,
//  counted in its own points: 0 to 100 for both, so chapter 2 reads 0 where the
//  main game reads 100.
//
//  All of it lives in `UserDefaults`, under the keys in `ChapterProgress`, so
//  the views can watch it with `@AppStorage` and the scene can report to it
//  without knowing about either.
//

import Foundation

enum Chapter: Int, CaseIterable, Identifiable {
    /// The run: from the park to the dog house, a hundred obstacles.
    case chase = 1
    /// The sky: from the rabbit's standoff to the squirrels flying off, a
    /// hundred attacks.
    case sky = 2

    var id: Int { rawValue }
    var number: Int { rawValue }

    var title: String {
        switch self {
        case .chase: "The Chase"
        case .sky: "The Squirrel Squadron"
        }
    }

    /// The picture on its tile, in the title page's assets: 720 x 464, put
    /// together from the game's own art until there are paintings of them. A
    /// painting at that size simply replaces it.
    var picture: String { "chapter_\(number)" }

    /// How many points long it is. A chapter's best is out of this.
    var length: Int {
        switch self {
        case .chase: GameScene.Launch.atScore
        case .sky: GameScene.Squadron.length
        }
    }

    /// Whether this build has it at all. Phase two is behind a switch until it
    /// ships (`Squadron.enabled`), and until then chapter 2 is coming soon
    /// however far the player has got. Reaching the dog house still opens it,
    /// so the day it ships it is waiting for everyone who already got there.
    var isBuilt: Bool {
        switch self {
        case .chase: true
        case .sky: GameScene.Squadron.enabled
        }
    }
}

enum ChapterProgress {
    /// The highest chapter reached, by number: 1 until the dog house.
    static let reachedKey = "chapterReached"

    /// Each chapter's best, in that chapter's own points. Spelled out rather
    /// than built from the number, because `@AppStorage` wants them written
    /// down.
    static let chaseBestKey = "chapterBest1"
    static let skyBestKey = "chapterBest2"

    /// The most bonus bones banked in one finished run of chapter 2. Bones
    /// only count at the end of the phase, so a run that doesn't finish has
    /// none to give.
    static let skyBonesKey = "chapterBones2"

    static func bestKey(_ chapter: Chapter) -> String {
        switch chapter {
        case .chase: chaseBestKey
        case .sky: skyBestKey
        }
    }

    static var reached: Int { max(UserDefaults.standard.integer(forKey: reachedKey), 1) }

    static func best(_ chapter: Chapter) -> Int {
        UserDefaults.standard.integer(forKey: bestKey(chapter))
    }

    /// Benny has got to the start of `chapter`. Only ever moves forward.
    static func reach(_ chapter: Chapter) {
        guard chapter.number > reached else { return }
        UserDefaults.standard.set(chapter.number, forKey: reachedKey)
    }

    /// A chapter run has ended on `points`. Kept if it is a new best.
    static func record(_ points: Int, in chapter: Chapter) {
        let points = min(max(points, 0), chapter.length)
        guard points > best(chapter) else { return }
        UserDefaults.standard.set(points, forKey: bestKey(chapter))
    }

    /// A finished chapter 2 run has banked `bones`. Kept if it is a new best.
    static func recordBones(_ bones: Int) {
        guard bones > UserDefaults.standard.integer(forKey: skyBonesKey) else { return }
        UserDefaults.standard.set(bones, forKey: skyBonesKey)
    }

    /// A chapter run played with a debug shortcut that changes what its points
    /// mean, kept out of the chapter's best the way `Leaderboard.isTestRun`
    /// keeps a main-game run off the board: a launch moved down from 100 makes
    /// chapter 1 short, `-SquadronFrom` starts chapter 2 part-way through, and
    /// the bots play it for you.
    ///
    /// Not `-PhaseTwo`, which `Leaderboard.isTestRun` does count. Chapter 2
    /// can't be played without it until phase two ships, so counting it would
    /// leave chapter 2 no way to keep a best in a Debug build at all.
    ///
    /// Debug builds only; a Release build can't switch any of them on.
    static func isTestRun(_ chapter: Chapter) -> Bool {
        #if DEBUG
        switch chapter {
        case .chase:
            return GameScene.Launch.trigger != GameScene.Launch.atScore || GameScene.autoplays
        case .sky:
            return HitboxLab.argument("-SquadronFrom") != nil
                || GameScene.autoDodges || GameScene.autoplays
        }
        #else
        return false
        #endif
    }

    #if DEBUG
    /// `-ResetChapters`: back to a player who has reached nothing, for trying
    /// the locked card. Read at launch by `GameView`.
    static func reset() {
        for key in [reachedKey, chaseBestKey, skyBestKey, skyBonesKey] {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
    #endif
}
