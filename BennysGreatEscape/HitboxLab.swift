//
//  HitboxLab.swift
//  Benny's Great Escape
//
//  DEBUG-only test harness for comparing hitboxes between builds. Stages one
//  obstacle at an exact lead distance, fires the game's own jump or slide,
//  measures Benny's real physics box every frame by probing the physics world,
//  measures the separation the game judges hits by (`GameScene.labHitOutline`
//  against the jump props' outlines, `labHitBox` against the duck pieces'
//  boxes), and saves annotated screenshots of the decisive frame: physics box
//  in cyan, what Benny is judged by in yellow, solids in magenta.
//
//  Launch arguments:
//    -HitboxLab cases|sweep|all   run the lab instead of the game
//    -LabBuild before|after       label for the output folder and HUD
//    -LabOnly <prefix>            only cases / sweep targets with this prefix
//                                 (comma-separated for several)
//    -LabFPS 60|120               frame rate to ask for (Debug builds only)
//    -LabSeeds 1,2,3              course seeds for the C cases (default 1,2,3)
//    -LabScore 50                 score each course is played to (default 50)
//    -LabOut <path>               output folder (default: the host's
//                                 ~/Development/BGE-lab-results/<build>)
//    -ShowPhysics                 draw SpriteKit's physics outlines
//
//  Nothing here reads the hitbox's parameters: the boxes are probed, and the hit
//  outline comes from `GameScene.labHitOutline`, `labHitBox` and
//  `Piece.outlinePoints`, the same functions the game itself uses. On a branch
//  from before the fitted outlines (feature/fitted-hitboxes), use that branch's
//  copy of this file.
//

#if DEBUG
import SpriteKit
import UIKit

// MARK: - Configuration

enum LabPiece: String {
    case log, logStack, hedge, stump, bush, bench, occupiedBench, swingset, cliff, none

    var piece: GameScene.ObstacleArt.Piece? {
        switch self {
        case .log: GameScene.ObstacleArt.log
        case .logStack: GameScene.ObstacleArt.logStack
        case .hedge: GameScene.ObstacleArt.hedge
        case .stump: GameScene.ObstacleArt.stump
        case .bush: GameScene.ObstacleArt.bush
        case .bench: GameScene.ObstacleArt.bench
        case .occupiedBench: GameScene.ObstacleArt.occupiedBench
        case .swingset: GameScene.ObstacleArt.swingset
        case .cliff, .none: nil
        }
    }
}

/// `swipeDown` goes through the game's own routing — a slide on the ground, a
/// dive in the air, a slide saved for the landing mid-dive — where `slide` calls
/// the slide directly.
enum LabAction: String { case jump, slide, swipeDown, none }

enum LabInput {
    /// Frames counted from the trigger; 0 is the trigger frame itself.
    case at(Int, LabAction)
    /// The first frame this pose is on screen.
    case onPose(String, LabAction)
    /// Touchdown frame plus an offset.
    case onLanding(Int, LabAction)
    /// Jump on the first grounded frame after every landing, this many times.
    case jumpOnEveryLanding(Int)
    /// When obstacle `index` has passed behind Benny's box.
    case whenCleared(Int, LabAction)
    /// Stall the main thread this many milliseconds at this frame: a hitch.
    case hitch(Int, Int)
}

enum LabFreeze {
    /// HIT: the contact frame. CLEAR: the frame of closest approach.
    case outcome
    /// The frame the obstacle's centre crosses Benny's anchor.
    case top
    case frames([Int])
    case poses([String])
    case landing([Int])
    /// A screenshot only if the first run hits; no second pass for a clear.
    case hitOnly
    case none
}

enum LabDistance {
    case fixed(CGFloat)
    /// Key into plan.json for the case's target, with a model-predicted fallback.
    case plan(String, CGFloat)
    case planOffset(String, CGFloat, CGFloat)
}

struct LabCase {
    var id: String
    var piece: LabPiece = .none
    var speed: CGFloat = GameScene.Layout.openingSpeed
    /// Size tier for jump props. Nil: the piece's fixed height.
    var tier: CGFloat? = nil
    var target: String = ""
    var d: LabDistance = .fixed(150)
    var inputs: [LabInput] = []
    var freeze: LabFreeze = .outcome
    var repeats = 3
    var intercept = true
    var maxFrames = 150
    /// A second obstacle placed this far behind the first (pair spacing).
    var follower: LabPiece? = nil
    /// Let the real game-over happen, tap to retry, then jump once.
    var crashThenRetry = false
    /// A whole generated course instead of one staged obstacle: the spawner
    /// seeded with this, played by the lab's bot up to `courseScore`.
    var courseSeed: UInt64? = nil
    var courseScore = 50
}

// MARK: - Measurements

struct LabBox: Codable {
    var floor: Double, top: Double, back: Double, front: Double
}

struct LabSample: Codable {
    var frame: Int
    var pose: String
    var paw: Double            // paw line above the ground line
    var box: LabBox?           // edges: floor/top above the paw line, back/front from dogX
    var sep: Double?           // signed separation to the nearest obstacle solid
    var grounded: Bool
    var obstacleX: Double?     // first obstacle's centre minus dogX
}

struct LabResult: Codable {
    var outcome = "CLEAR"
    var hitFrame: Int?
    var hitPose: String?
    var minSep: Double?
    var minSepFrame: Int?
    var minSepPose: String?
    var topFrame: Int?
    var landingFrame: Int?
    var apexes: [Double] = []
    var groundEvents: [String] = []
    var samples: [LabSample] = []
    var shots: [String] = []
    var note: String?
    /// Benny's horizontal scale a few frames after a real crash — see
    /// `GameScene.labDogBodyScale`. Nil when the case never crashed for real.
    var squashAfterCrash: Double?
}

struct LabCaseRecord: Codable {
    var id: String
    var build: String
    var piece: String
    var speed: Double
    var height: Double?
    /// The length it was drawn at, which a faster tier may draw longer than
    /// its own aspect (`ObstacleArt.heightShare`).
    var width: Double?
    var d: Double
    var outcome: String
    var runs: [String]
    var hitFrame: Int?
    var hitPose: String?
    var minSep: Double?
    var minSepPose: String?
    var landingFrame: Int?
    var apexes: [Double]
    var groundEvents: [String]
    var shots: [String]
    var notes: [String]
    var trace: [LabSample]?
    var squashAfterCrash: Double?
}

struct LabSweepRecord: Codable {
    var target: String
    var build: String
    var piece: String
    var action: String
    var speed: Double
    var height: Double
    var width: Double?
    var d: Double
    var outcome: String
    var minSep: Double?
    var minSepPose: String?
    var hitFrame: Int?
    var hitPose: String?
}

/// The solid of an obstacle, in scene coordinates.
enum LabShape {
    /// A plain box: a duck piece's, which the game holds Benny's box to
    /// rather than his drawing (`GameScene.obstacleUnderDog`).
    case rect(CGRect)
    case disc(CGPoint, CGFloat)
    /// The fitted outline the game judges hits against (`HitShapes`).
    case polygon([CGPoint])

    var isPlainBox: Bool {
        if case .rect = self { return true }
        return false
    }

    var maxX: CGFloat {
        switch self {
        case .rect(let r): r.maxX
        case .disc(let c, let r): c.x + r
        case .polygon(let p): p.map(\.x).max() ?? 0
        }
    }

    var topY: CGFloat {
        switch self {
        case .rect(let r): r.maxY
        case .disc(let c, let r): c.y + r
        case .polygon(let p): p.map(\.y).max() ?? 0
        }
    }

    /// Positive: clear by that much. Negative: overlapping by that much.
    /// Measured with `HitTest`, the same geometry the game decides hits with.
    func separation(from outline: [CGPoint]) -> CGFloat {
        switch self {
        case .rect(let o): HitTest.separation(outline, HitTest.corners(of: o))
        case .disc(let c, let r): HitTest.separation(outline, disc: c, radius: r)
        case .polygon(let p): HitTest.separation(outline, p)
        }
    }

    /// Where the two come closest, for the zoomed screenshot.
    func focus(with box: CGRect) -> CGPoint {
        switch self {
        case .rect(let o):
            return CGPoint(x: (max(box.minX, o.minX) + min(box.maxX, o.maxX)) / 2,
                           y: (max(box.minY, o.minY) + min(box.maxY, o.maxY)) / 2)
        case .polygon(let p):
            let xs = p.map(\.x), ys = p.map(\.y)
            let o = CGRect(x: xs.min() ?? 0, y: ys.min() ?? 0,
                           width: (xs.max() ?? 0) - (xs.min() ?? 0), height: (ys.max() ?? 0) - (ys.min() ?? 0))
            return LabShape.rect(o).focus(with: box)
        case .disc(let c, let r):
            let qx = min(max(c.x, box.minX), box.maxX)
            let qy = min(max(c.y, box.minY), box.maxY)
            let dx = qx - c.x, dy = qy - c.y
            let len = max(0.001, hypot(dx, dy))
            return CGPoint(x: (qx + c.x + dx / len * r) / 2, y: (qy + c.y + dy / len * r) / 2)
        }
    }

    static func of(_ piece: GameScene.ObstacleArt.Piece, size: CGSize, at position: CGPoint) -> LabShape {
        let x = position.x + size.width * piece.offsetXFraction
        guard piece.texture != nil else {
            return .rect(CGRect(x: position.x - size.width / 2, y: position.y,
                                width: size.width, height: size.height))
        }
        if let outline = piece.outlinePoints(size: size) {
            return .polygon(HitTest.moved(outline, by: position))
        }
        switch piece.solid {
        case let .box(w, h, base):
            return .rect(CGRect(x: x - size.width * w / 2,
                                y: position.y + size.height * base - piece.sink,
                                width: size.width * w, height: size.height * h))
        case let .disc(radius, centre):
            return .disc(CGPoint(x: x, y: position.y + size.height * centre - piece.sink),
                         size.height * radius)
        }
    }
}

// MARK: - Launch memory

/// Keeps a phone set up for testing after it's closed. Only Xcode (or
/// `simctl`) passes launch arguments: opened from the home screen, the same
/// Debug build starts with none, so the scheme's `-PhaseTwo -LaunchAt 5
/// -SquadronFrom 75` lasted only until the app was closed (Dec 2026). So a
/// launch that's given arguments, or runs under the debugger, leaves its play
/// flags here, and a launch with neither, which is one from the home screen,
/// picks them up again.
///
/// A Run from Xcode always replaces them, even with nothing ticked: that's how
/// to put the phone back to the ordinary game. Only the flags below are kept.
/// The lab's own and `-AutoPlay` never are, so a lab run can't come back by
/// itself, and a scripted launch, which always has arguments, picks up none.
enum LaunchMemory {
    private static let flags: Set<String> = ["-PhaseTwo", "-ShowStats"]
    private static let flagsWithValue: Set<String> = ["-LaunchAt", "-SquadronFrom"]
    private static let key = "LaunchMemory.flags"

    /// The flags this launch picked up from the last one, for the notes. Empty
    /// when it was given its own.
    static var recalled: [String] {
        _ = HitboxLab.arguments  // decided the first time they're read
        return pickedUp
    }
    private static var pickedUp: [String] = []

    static func arguments(given launched: [String]) -> [String] {
        let given = Array(launched.dropFirst())  // the first is the app's own path
        guard given.isEmpty, !runsUnderDebugger else {
            UserDefaults.standard.set(playFlags(in: given), forKey: key)
            return launched
        }
        pickedUp = UserDefaults.standard.stringArray(forKey: key) ?? []
        return launched + pickedUp
    }

    /// The flags worth keeping among `args`, each with its value where it
    /// takes one.
    private static func playFlags(in args: [String]) -> [String] {
        var kept: [String] = []
        var i = 0
        while i < args.count {
            if flags.contains(args[i]) {
                kept.append(args[i])
            } else if flagsWithValue.contains(args[i]), i + 1 < args.count,
                      !args[i + 1].hasPrefix("-") {
                kept += [args[i], args[i + 1]]
                i += 1
            }
            i += 1
        }
        return kept
    }

    /// True for a Run from Xcode, which starts the app under its debugger: the
    /// kernel's traced flag, as in Apple's Technical Q&A QA1361.
    private static var runsUnderDebugger: Bool {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0 else { return false }
        return info.kp_proc.p_flag & P_TRACED != 0
    }
}

// MARK: - The lab

final class HitboxLab {
    static var shared: HitboxLab?
    static var isActive: Bool { shared != nil }

    /// Launch arguments, plus any in `lab.args` in the host's results folder —
    /// so the lab can be driven without editing the scheme. Delete that file
    /// and an ordinary Run is an ordinary game again.
    ///
    /// Opened from the home screen, the app is given no arguments at all, so
    /// that launch takes the play flags of the last one that had any: see
    /// `LaunchMemory`.
    static let arguments: [String] = {
        var args = LaunchMemory.arguments(given: ProcessInfo.processInfo.arguments)
        if let host = ProcessInfo.processInfo.environment["SIMULATOR_HOST_HOME"] {
            let file = URL(fileURLWithPath: host).appendingPathComponent("Development/BGE-lab-results/lab.args")
            if let text = try? String(contentsOf: file, encoding: .utf8) {
                args += text.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init)
            }
        }
        return args
    }()
    /// The value given after `name`. Where it's given twice, the later one
    /// wins, so a value in `lab.args`, which comes after the scheme's, can
    /// override it for a run: `-SquadronFrom 0` there against the scheme's
    /// `-SquadronFrom 75`.
    static func argument(_ name: String) -> String? {
        guard let i = arguments.lastIndex(of: name), i + 1 < arguments.count else { return nil }
        let value = arguments[i + 1]
        return value.hasPrefix("-") ? nil : value
    }
    static var showPhysics: Bool { arguments.contains("-ShowPhysics") || arguments.contains("-HitboxLab") }

    /// SpriteKit's own frame rate, draw count and node count in the corner.
    /// `-ShowStats` in the scheme's arguments, for watching a run on a phone.
    static var showStats: Bool { arguments.contains("-ShowStats") }

    /// Creates the lab if the launch arguments ask for it.
    static func configure(scene: GameScene) -> HitboxLab? {
        if let shared { shared.scene = scene; return shared }
        guard let mode = argument("-HitboxLab") else { return nil }
        let lab = HitboxLab(mode: mode, scene: scene)
        shared = lab
        return lab
    }

    weak var scene: GameScene?
    let mode: String
    let build: String
    let only: String?
    let root: URL
    let out: URL
    var plan: [String: [String: Double]] = [:]

    private var waiters: [CheckedContinuation<Void, Never>] = []
    private(set) var frameCount = 0

    /// The frame rate asked for (-LabFPS, default 60), and how many of its frames
    /// make one 60 Hz frame — every count below that means "frames" was tuned at
    /// 60, so at 120 it is doubled to keep meaning the same time.
    let fps: Int = Int(HitboxLab.argument("-LabFPS") ?? "") ?? 60
    var frameScale: Double { Double(fps) / 60 }
    func frames(_ n: Int) -> Int { Int((Double(n) * frameScale).rounded()) }

    /// Frame pacing over the measured part of the run.
    private var pacingStart: CFTimeInterval = 0
    private var lastTick: CFTimeInterval = 0
    private var pacedFrames = 0
    private var droppedFrames = 0
    private var longestFrame: CFTimeInterval = 0
    /// Set while the lab itself holds the view still for a screenshot, so that
    /// pause isn't counted against the device's frame pacing.
    private var skipPacing = false
    private var started = false

    // Per-trial contact state, written by `observe`.
    private var intercepting = true
    private var pendingHit = false
    private var groundLog: [String] = []
    private var trialFrame = 0

    init(mode: String, scene: GameScene) {
        self.mode = mode
        self.scene = scene
        build = HitboxLab.argument("-LabBuild") ?? "unlabelled"
        only = HitboxLab.argument("-LabOnly")
        if let custom = HitboxLab.argument("-LabOut") {
            root = URL(fileURLWithPath: custom)
        } else if let host = ProcessInfo.processInfo.environment["SIMULATOR_HOST_HOME"] {
            root = URL(fileURLWithPath: host).appendingPathComponent("Development/BGE-lab-results")
        } else {
            root = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("HitboxLab")
        }
        out = root.appendingPathComponent(build)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    }

    // MARK: Frame clock

    /// Called from `GameScene.didFinishUpdate`, after physics, every frame.
    /// Off while a course is played, so the real spawner can run.
    var holdSpawner = true

    func tick() {
        frameCount += 1
        // SwiftUI may set the view's frame rate again on any update, so it is
        // re-asserted every frame rather than once.
        if let view = scene?.view, view.preferredFramesPerSecond != fps {
            view.preferredFramesPerSecond = fps
        }
        let now = CACurrentMediaTime()
        if pacingStart > 0, !skipPacing {
            let dt = now - lastTick
            pacedFrames += 1
            longestFrame = max(longestFrame, dt)
            if dt > 1.5 / Double(fps) { droppedFrames += 1 }
        }
        lastTick = now
        skipPacing = false
        if holdSpawner { scene?.labHoldWorld() }
        if !started, frameCount > 30 {
            started = true
            Task { @MainActor in await self.runAll() }
        }
        let ready = waiters
        waiters = []
        for waiter in ready { waiter.resume() }
    }

    func nextFrame() async {
        await withCheckedContinuation { waiters.append($0) }
    }

    /// Contacts, from the scene's delegate. Returns true to swallow one.
    func observe(_ contact: SKPhysicsContact, began: Bool) -> Bool {
        let categories = contact.bodyA.categoryBitMask | contact.bodyB.categoryBitMask
        if categories == (GameScene.PhysicsCategory.dog | GameScene.PhysicsCategory.ground) {
            groundLog.append("\(trialFrame + 1):\(began ? "begin" : "end")")
            return false
        }
        if began, categories == (GameScene.PhysicsCategory.dog | GameScene.PhysicsCategory.obstacle) {
            pendingHit = true
            return intercepting
        }
        return false
    }

    /// An obstacle contact the game has judged real — see
    /// `GameScene.didSimulatePhysics`, which asks only once the boxes can be
    /// compared honestly. Returns whether the lab is standing in for the crash.
    func observeObstacleHit() -> Bool {
        pendingHit = true
        return intercepting
    }

    // MARK: Whole courses, at volume

    /// Plays complete runs through the game's own spawner and scorer, as many
    /// as asked for, and writes down every obstacle each one stood up.
    ///
    /// No rendering and no physics: the view is paused and `update` is called
    /// with a clock of our own, sixty synthetic frames to the second, so a
    /// course that takes a minute and a half to play takes a few milliseconds
    /// to generate. That is what makes a thousand of them possible. The cost is
    /// that Benny does not actually run — nothing here says a jump connects,
    /// which is what `C-SEED` and the rest of the catalogue are for. What it
    /// does say is what the spawner *asked* of him: how much timing each
    /// obstacle leaves, how much room each duck piece leaves under it, and how
    /// much ground separates one from the next.
    ///
    ///     -HitboxLab courses -LabCourses 1000 -LabScore 60
    ///
    /// `-LabFirstSeed` moves the block of seeds, so a second thousand need not
    /// repeat the first.
    func auditCourses() async {
        guard let scene else { return }
        let count = Int(HitboxLab.argument("-LabCourses") ?? "") ?? 100
        let target = Int(HitboxLab.argument("-LabScore") ?? "") ?? 50
        let first = UInt64(HitboxLab.argument("-LabFirstSeed") ?? "") ?? 1

        // Paused, so SpriteKit stops driving `update` with the wall clock and
        // ours is the only one stepping the world.
        let view = scene.view
        view?.isPaused = true
        scene.labLogsSpawns = true
        defer {
            scene.labLogsSpawns = false
            scene.labSpawns = []
            view?.isPaused = false
        }

        let started = CACurrentMediaTime()
        for index in 0..<count {
            let seed = first + UInt64(index)
            if index % 50 == 0 {
                status("course \(index + 1)/\(count) seed \(seed)")
            }
            scene.labRestart()
            scene.labSeedSpawner(seed)
            scene.labSpawns = []
            scene.labScroll = 0

            var clock: TimeInterval = 0
            let step: TimeInterval = 1.0 / 60
            var frames = 0
            // Ten minutes of game time. A course to fifty takes about ninety
            // seconds; this only ever catches a spawner that has stopped
            // spawning, which is itself the thing worth hearing about.
            let limit = 60 * 60 * 10
            while scene.score < target && frames < limit {
                clock += step
                frames += 1
                scene.update(clock)
            }
            append(CourseRecord(
                seed: seed,
                score: scene.score,
                frames: frames,
                stalled: scene.score < target,
                spawns: scene.labSpawns
            ), to: "courses.jsonl")
            // The audit owns the main actor for as long as it runs; this hands
            // it back between courses so the app stays alive and the status
            // file keeps moving.
            await Task.yield()
        }
        let took = CACurrentMediaTime() - started
        status(String(format: "%d courses in %.1fs", count, took))
    }

    struct CourseRecord: Codable {
        var seed: UInt64
        var score: Int
        var frames: Int
        var stalled: Bool
        var spawns: [GameScene.LabSpawn]
    }

    // MARK: Output

    private func append(_ line: some Encodable, to file: String) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard var data = try? encoder.encode(line) else { return }
        data.append(0x0A)
        let url = out.appendingPathComponent(file)
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: url)
        }
    }

    private func status(_ text: String) {
        print("LAB \(build): \(text)")
        try? "\(Date()) \(text)\n".data(using: .utf8)?.write(to: out.appendingPathComponent("STATUS.txt"))
    }

    // MARK: Running

    @MainActor
    func runAll() async {
        Music.shared.isEnabled = false
        Sfx.shared.isEnabled = false
        Leaderboard.shared.isEnabled = false
        for name in ["results.jsonl", "sweep.jsonl", "DONE"] where mode != "cases" || name != "sweep.jsonl" {
            try? FileManager.default.removeItem(at: out.appendingPathComponent(name))
        }
        // On a device the plan arrives in the environment, since the app can't
        // read the Mac's files; in the simulator it is a file beside the results.
        let planData = ProcessInfo.processInfo.environment["LAB_PLAN"].flatMap { $0.data(using: .utf8) }
            ?? (try? Data(contentsOf: root.appendingPathComponent("plan.json")))
        if let planData, let decoded = try? JSONDecoder().decode([String: [String: Double]].self, from: planData) {
            plan = decoded
        }
        // A locked phone suspends the app and the run with it.
        UIApplication.shared.isIdleTimerDisabled = true
        status("started mode=\(mode) only=\(only ?? "-") plan=\(plan.isEmpty ? "none" : "loaded")")

        // Warm-up: the first trials after launch run while textures and audio
        // are still loading, and a hitch there shifts the physics against the
        // scroll. Two throwaway jumps over a log settle it.
        var warmup = LabCase(id: "warmup")
        warmup.piece = .log
        warmup.tier = GameScene.Layout.openingSpeed
        warmup.inputs = [.at(0, .jump)]
        for _ in 0..<2 { _ = await trial(warmup, d: 117, stopAt: nil, captureHit: nil) }
        pacingStart = CACurrentMediaTime()
        pacedFrames = 0
        droppedFrames = 0
        longestFrame = 0

        if mode == "courses" {
            await auditCourses()
            writeDeviceReport()
            UIApplication.shared.isIdleTimerDisabled = false
            status("done")
            try? "done\n".data(using: .utf8)?.write(to: out.appendingPathComponent("DONE"))
            print("LAB DONE")
            return
        }
        if mode == "sweep" || mode == "all" { await runSweeps() }
        if mode == "cases" || mode == "all" {
            let cases = HitboxLab.catalogue().filter { selected($0.id) }
            for (i, c) in cases.enumerated() {
                status("case \(i + 1)/\(cases.count) \(c.id)")
                await runCase(c)
            }
        }
        writeDeviceReport()
        UIApplication.shared.isIdleTimerDisabled = false
        status("done")
        try? "done\n".data(using: .utf8)?.write(to: out.appendingPathComponent("DONE"))
        print("LAB DONE")
    }

    /// What the run was measured on, and how steadily it ran — `check.py` reads
    /// it to tell a slow or throttled machine from a real regression.
    private func writeDeviceReport() {
        var system = utsname()
        uname(&system)
        let model = withUnsafeBytes(of: &system.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        let elapsed = lastTick - pacingStart
        let report: [String: Any] = [
            "model": ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? model,
            "simulator": ProcessInfo.processInfo.environment["SIMULATOR_HOST_HOME"] != nil,
            "os": UIDevice.current.systemVersion,
            "requestedFPS": fps,
            "measuredFPS": elapsed > 0 ? Double(pacedFrames) / elapsed : 0,
            "frames": pacedFrames,
            "droppedFrames": droppedFrames,
            "longestFrameMs": longestFrame * 1000,
            "lowPowerMode": ProcessInfo.processInfo.isLowPowerModeEnabled,
            "thermalState": ProcessInfo.processInfo.thermalState.rawValue,
        ]
        if let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: out.appendingPathComponent("device.json"))
        }
        // The screenshots, by name, so a device run can be fetched file by file.
        let names = (try? FileManager.default.contentsOfDirectory(atPath: out.path))?
            .filter { $0.hasSuffix(".png") }.sorted() ?? []
        try? (names.joined(separator: "\n") + "\n").data(using: .utf8)?.write(to: out.appendingPathComponent("files.txt"))
    }

    /// Whether -LabOnly (a comma-separated list of ID prefixes) includes this.
    func selected(_ id: String) -> Bool {
        guard let only else { return true }
        return only.split(separator: ",").contains { id.hasPrefix($0.trimmingCharacters(in: .whitespaces)) }
    }

    // MARK: Cases

    func distance(_ c: LabCase) -> CGFloat {
        switch c.d {
        case .fixed(let d): return d
        case .plan(let key, let fallback): return CGFloat(plan[c.target]?[key] ?? Double(fallback))
        case .planOffset(let key, let fallback, let offset):
            return CGFloat(plan[c.target]?[key] ?? Double(fallback)) + offset
        }
    }

    @MainActor
    func runCase(_ c: LabCase) async {
        guard let scene else { return }
        if let seed = c.courseSeed {
            await runCourse(c, seed: seed)
            return
        }
        // A boundary the sweep found no such thing for (no phantom zone at this
        // size, say) is recorded as not applicable rather than run at a guess.
        if !plan.isEmpty {
            var key: String?
            switch c.d {
            case .plan(let k, _), .planOffset(let k, _, _): key = k
            case .fixed: key = nil
            }
            if let key, plan[c.target]?[key] == nil {
                append(LabCaseRecord(
                    id: c.id, build: build, piece: c.piece.rawValue, speed: Double(c.speed), height: nil,
                    d: 0, outcome: "N/A", runs: [], hitFrame: nil, hitPose: nil, minSep: nil,
                    minSepPose: nil, landingFrame: nil, apexes: [], groundEvents: [], shots: [],
                    notes: ["no \(key) boundary for \(c.target) in the sweep"], trace: nil
                ), to: "results.jsonl")
                return
            }
        }
        let d = distance(c)
        var runs: [LabResult] = []
        for r in 0..<max(1, c.repeats) {
            runs.append(await trial(c, d: d, stopAt: nil, captureHit: r == 0 && c.freeze != LabFreeze.none ? c.id : nil))
        }
        let outcomes = runs.map(\.outcome)
        let first = runs[0]
        var outcome = Set(outcomes).count == 1 ? first.outcome : "FLAKY"
        var shots = first.shots
        var notes: [String] = []
        if let n = first.note { notes.append(n) }

        // Captures that need a second pass at a known frame.
        var stops: [(Int, String)] = []
        switch c.freeze {
        case .outcome:
            if first.outcome != "HIT", let f = first.minSepFrame { stops.append((f, c.id)) }
        case .top:
            if let f = first.topFrame { stops.append((f, c.id)) }
        case .frames(let list):
            for f in list { stops.append((f, "\(c.id)_f\(f)")) }
        case .poses(let poses):
            for pose in poses {
                if let s = first.samples.first(where: { $0.pose == pose && $0.frame > 0 }) ?? first.samples.first(where: { $0.pose == pose }) {
                    stops.append((s.frame, "\(c.id)_\(pose)"))
                } else {
                    notes.append("pose \(pose) never shown")
                }
            }
        case .landing(let offsets):
            if let t = first.landingFrame {
                for o in offsets { stops.append((t + o, "\(c.id)_T\(o >= 0 ? "+" : "")\(o)")) }
            } else {
                notes.append("no landing seen")
            }
        case .none, .hitOnly:
            break
        }
        for (frame, label) in stops {
            let shot = await trial(c, d: d, stopAt: frame, captureHit: nil, label: label)
            shots += shot.shots
            if let n = shot.note { notes.append(n) }
            if c.freeze == .outcome || c.freeze == .top, shot.outcome == "HIT", first.outcome != "HIT" {
                outcome = "FLAKY"
                notes.append("capture pass hit at frame \(shot.hitFrame ?? -1)")
            }
        }

        let size = c.piece.piece.map { piece in
            c.tier.map { scene.labSize(piece, tier: $0) } ?? piece.size(height: piece.heightRange.lowerBound)
        }
        let keepTrace = true
        append(LabCaseRecord(
            id: c.id, build: build, piece: c.piece.rawValue, speed: Double(c.speed),
            height: size.map { Double($0.height) }, width: size.map { Double($0.width) },
            d: Double(d), outcome: outcome, runs: outcomes,
            hitFrame: first.hitFrame, hitPose: first.hitPose, minSep: first.minSep,
            minSepPose: first.minSepPose, landingFrame: first.landingFrame, apexes: first.apexes,
            groundEvents: first.groundEvents, shots: shots, notes: notes,
            trace: keepTrace ? first.samples : nil,
            squashAfterCrash: first.squashAfterCrash
        ), to: "results.jsonl")
    }

    // MARK: Courses

    /// Plays a whole generated course: the real spawner, seeded so the same
    /// course comes up every time, answered by a simple bot. The bot answers
    /// each obstacle at the middle of its window, in seconds rather than points
    /// so it holds at every speed — the sweeps put every jump prop's centre at
    /// 0.46–0.48 s out, a slide's at about 0.54 s, and a cliff is crossed at
    /// half a jump. A jump waits for any bench Benny is still under, since
    /// standing up beneath it is the crash the slide was avoiding.
    ///
    /// A hit or a fall here means the spawner served something the bot couldn't
    /// clear at the middle of its window — an impossible combination, or one so
    /// tight it needs better timing than the window's centre. The notes say what.
    @MainActor
    func runCourse(_ c: LabCase, seed: UInt64) async {
        guard let scene else { return }
        let dogX = GameScene.Layout.dogX
        intercepting = true
        pendingHit = false
        holdSpawner = true
        scene.labRestart()
        scene.labSeedSpawner(seed)
        var grounded = 0
        while grounded < frames(10) {
            await nextFrame()
            grounded = scene.labGrounded ? grounded + 1 : 0
        }
        holdSpawner = false
        defer {
            holdSpawner = true
            scene.labSeedSpawner(nil)
        }

        // A jump is taken on the middle of the window the obstacle itself
        // allows — stamped on every spawn by `GameScene.clearanceWindow`, so
        // the bot's timing follows the game's own arithmetic rather than a
        // lead chosen by hand. `jumpLead` is only the fallback for an obstacle
        // that carries no window.
        let jumpLead: CGFloat = 0.47
        let cliffLead = scene.labAirtime / 2
        // A slide is timed from the piece's near edge, not its centre.
        //
        // A bench is about 170pt across, so its leading edge reaches Benny 85pt
        // before its middle does; a lead measured to the middle has him already
        // inside the thing when the slide finally fires. That, and not the
        // sliding itself, is what the bot kept dying of on benches and
        // swingsets. A slide is also held open by distance rather than time, so
        // at speed it can end before a wide piece has finished going past —
        // hence the re-slide below, which is what a player does.
        // Late on purpose. The slide is held open for a fixed distance, so the
        // later it starts the more of the piece it covers; it only has to be
        // down before Benny's nose reaches the solid.
        let slideLead: CGFloat = 0.06
        let dogHalf = GameScene.Layout.dogSize.width * GameScene.DogArt.bodyWidthFraction / 2
        // Keyed by the obstacle's own number rather than its address — see
        // `GameScene.labNextId`.
        var acted = Set<Int>()
        // What the bot did about each obstacle, so a hit can say whether it
        // was missed outright or merely mistimed.
        var answeredWith: [Int: String] = [:]
        var counts: [String: Int] = [:]
        var failures: [String] = []
        var notes: [String] = []
        var shots: [String] = []
        var topSpeed: CGFloat = 0
        var frame = 0
        let limit = frames(60 * 240)

        func labIdOf(_ node: SKNode) -> Int { (node.userData?["labId"] as? Int) ?? -1 }

        func describe(_ node: SKNode) -> String {
            if node === scene.labActiveCliff { return "cliff" }
            return (node.userData?["labPiece"] as? String) ?? "?"
        }

        while frame < limit, scene.score < c.courseScore {
            await nextFrame()
            frame += 1
            let speed = scene.labSpeed
            topSpeed = max(topSpeed, speed)
            // Nearest first. The scene hands them over in the order they were
            // stood up, which is not the order they arrive in: a pair's
            // follower is placed further down the turf than the mark, so an
            // obstacle spawned after it can still reach Benny first. Taking
            // them in scene order let that nearer one sit unanswered behind a
            // pair while the bot waited on the farther piece.
            let obstacles = scene.labObstacles.sorted { $0.position.x < $1.position.x }

            if scene.labGameOver {
                failures.append("fell or crashed at score \(scene.score), \(Int(speed)) pt/s")
                break
            }
            if pendingHit {
                pendingHit = false
                let nearest = obstacles.min { abs($0.position.x - dogX) < abs($1.position.x - dogX) }
                let id = nearest.map(labIdOf) ?? -99
                let how = answeredWith[id] ?? "never answered"
                let rel = nearest.map { $0.position.x - dogX } ?? 0
                failures.append("hit \(nearest.map(describe) ?? "?") #\(id) at \(Int(rel))pt, score \(scene.score), \(Int(speed)) pt/s, pose \(scene.labPose), \(how); seen \(acted.sorted().suffix(4).map(String.init).joined(separator: ","))")
                if shots.count < 12, let box = scene.labProbeBox() {
                    let sample = LabSample(frame: frame, pose: scene.labPose,
                                           paw: Double(scene.labPawY - GameScene.Layout.dogGroundLine),
                                           box: nil, sep: nil, grounded: scene.labGrounded, obstacleX: nil)
                    shots += await capture(name: "\(c.id)_hit\(failures.count)", sample: sample, box: box, shapes: [],
                                           text: "\(c.id) · \(build.uppercased()) · \(failures.last ?? "")")
                }
            }

            // The nearest obstacle still ahead. A duck piece stays in play
            // until its back edge is behind Benny, so a slide that ended early
            // can be taken again; everything else is answered once.
            func half(_ node: SKNode) -> CGFloat { ((node.userData?["labWidth"] as? CGFloat) ?? 0) / 2 }
            // The solid where there is one, falling back to the drawing.
            func solidHalf(_ node: SKNode) -> CGFloat {
                (node.userData?["labSolidHalf"] as? CGFloat) ?? half(node)
            }
            func labId(_ node: SKNode) -> Int { (node.userData?["labId"] as? Int) ?? -1 }
            func answered(_ node: SKNode) -> Bool {
                guard acted.contains(labId(node)) else { return false }
                guard (node.userData?["labVerb"] as? String) == "duck" else { return true }
                // Still answered while he is down; only a stand-up with the
                // piece still alongside puts it back in play.
                return scene.labSliding || node.position.x + half(node) < dogX - 34
            }
            guard let next = obstacles.first(where: { !answered($0) && $0.position.x + half($0) > dogX - 34 }) else { continue }
            let isCliff = next === scene.labActiveCliff
            let verb = isCliff ? "cliff" : ((next.userData?["labVerb"] as? String) ?? "jump")
            let rel = next.position.x - dogX
            // For a duck piece the distance that matters is Benny's nose to the
            // piece's near edge; for a jump the window is already measured
            // against the whole solid, so its own centre is the right mark.
            let approach = verb == "duck" ? rel - solidHalf(next) - dogHalf : rel
            let lead: CGFloat
            if verb == "duck" {
                lead = slideLead
            } else if isCliff {
                lead = cliffLead
            } else if let lo = next.userData?["labLeadLo"] as? CGFloat,
                      let hi = next.userData?["labLeadHi"] as? CGFloat {
                // Anywhere between `lo` and `hi` clears it. The middle is the
                // safest place to be, but the earlier the jump the earlier the
                // landing — and with something close behind, ground time to
                // answer the next one matters more than margin on this one.
                // Taking the middle every time was the last way the bot could
                // still be caught out: airborne, with the next obstacle's own
                // window already going past.
                let crowded = obstacles.contains { other in
                    other !== next && other.position.x > next.position.x
                        && other.position.x - next.position.x < speed * 1.4
                }
                lead = lo + (hi - lo) * (crowded ? 0.78 : 0.5)
            } else {
                lead = jumpLead
            }
            guard approach <= speed * lead else { continue }
            if verb != "duck" {
                let underBench = obstacles.contains { o in
                    o !== next && (o.userData?["labVerb"] as? String) == "duck"
                        && o.position.x < next.position.x
                        && o.position.x + ((o.userData?["labWidth"] as? CGFloat) ?? 0) / 2 > dogX - 34
                }
                if underBench && approach > speed * 0.30 { continue }
            }
            let ready = scene.labGrounded && (verb != "duck" || !scene.labSliding)
            if !ready {
                if approach > speed * 0.30 { continue }
                notes.append("no ground time to answer \(describe(next)) at score \(scene.score)")
            }
            let fresh = acted.insert(labId(next)).inserted
            if fresh { counts[describe(next), default: 0] += 1 }
            answeredWith[labId(next)] = String(
                format: "%@ at %.0fpt (%.2fs lead, wanted %.2f), grounded %@, sliding %@",
                verb, rel, rel / max(speed, 1), lead,
                scene.labGrounded ? "y" : "n", scene.labSliding ? "y" : "n")
            if verb == "duck" { scene.labSlide() } else { scene.labJump() }
        }

        let met = counts.values.reduce(0, +)
        let mix = counts.sorted { $0.key < $1.key }.map { "\($0.value) \($0.key)" }.joined(separator: ", ")
        notes.insert("met \(met) obstacles to score \(scene.score), up to \(Int(topSpeed)) pt/s: \(mix)", at: 0)
        if failures.isEmpty, scene.score < c.courseScore { notes.append("stopped at the time limit") }
        let outcome = failures.isEmpty ? "CLEAR" : "HIT"
        append(LabCaseRecord(
            id: c.id, build: build, piece: "course", speed: Double(topSpeed), height: nil, d: Double(seed),
            outcome: outcome, runs: [outcome], hitFrame: nil, hitPose: nil, minSep: nil, minSepPose: nil,
            landingFrame: nil, apexes: [], groundEvents: [], shots: shots, notes: notes + failures, trace: nil
        ), to: "results.jsonl")
    }

    // MARK: Sweeps

    struct SweepTarget {
        let id: String
        let piece: LabPiece
        let speed: CGFloat
        let tier: CGFloat?
        let action: LabAction
        let range: ClosedRange<CGFloat>
        let step: CGFloat
    }

    static func sweepTargets() -> [SweepTarget] {
        var targets: [SweepTarget] = []
        let jumps: [LabPiece] = [.log, .logStack, .hedge, .stump, .bush]
        for piece in jumps {
            for tier in GameScene.ObstacleArt.sizeTiers {
                targets.append(SweepTarget(
                    id: "\(piece.rawValue)@\(Int(tier.rounded()))", piece: piece, speed: tier, tier: tier,
                    action: .jump, range: (tier * 0.30)...(tier * 0.62), step: 2))
            }
        }
        let top = GameScene.Layout.topSpeed
        for piece in [LabPiece.bench, .swingset] {
            targets.append(SweepTarget(id: "\(piece.rawValue)/hurdle", piece: piece, speed: top, tier: nil,
                                       action: .jump, range: 140...240, step: 2))
        }
        // Out to 600: a slide now holds itself down while something is still
        // overhead, which put its early edge near 450 (Dec 2026), past the old
        // 280, so the sweep stopped finding it. There is no late edge to find:
        // a slide fired on the trial's first frame is down before anything is
        // judged, wherever the piece stands.
        for piece in [LabPiece.bench, .swingset] {
            targets.append(SweepTarget(id: "\(piece.rawValue)/slide", piece: piece,
                                       speed: GameScene.Layout.openingSpeed, tier: nil,
                                       action: .slide, range: 60...600, step: 8))
        }
        return targets
    }

    @MainActor
    func runSweeps() async {
        guard let scene else { return }
        let targets = HitboxLab.sweepTargets().filter { selected($0.id) || selected("S-\($0.id)") }
        for (i, t) in targets.enumerated() {
            status("sweep \(i + 1)/\(targets.count) \(t.id)")
            var c = LabCase(id: "S-\(t.id)")
            c.piece = t.piece
            c.speed = t.speed
            c.tier = t.tier
            c.inputs = t.action == .none ? [] : [.at(0, t.action)]
            c.maxFrames = 200
            let piece = t.piece.piece!
            let size = t.tier.map { scene.labSize(piece, tier: $0) } ?? piece.size(height: piece.heightRange.lowerBound)

            var results: [CGFloat: String] = [:]
            func record(_ d: CGFloat) async -> String {
                let r = await trial(c, d: d, stopAt: nil, captureHit: nil)
                append(LabSweepRecord(
                    target: t.id, build: build, piece: t.piece.rawValue, action: t.action.rawValue,
                    speed: Double(t.speed), height: Double(size.height), width: Double(size.width),
                    d: Double(d), outcome: r.outcome,
                    minSep: r.minSep, minSepPose: r.minSepPose, hitFrame: r.hitFrame, hitPose: r.hitPose
                ), to: "sweep.jsonl")
                return r.outcome
            }

            var d = t.range.lowerBound
            var grid: [CGFloat] = []
            while d <= t.range.upperBound + 0.001 { grid.append(d); d += t.step }
            for d in grid { results[d] = await record(d) }

            // Refine every outcome change down to a quarter point, then repeat the
            // two points either side of it.
            for (a, b) in zip(grid, grid.dropFirst()) where results[a] != results[b] {
                var lo = a, hi = b
                let loOutcome = results[a]
                while hi - lo > 0.26 {
                    let mid = ((lo + hi) / 2 * 4).rounded() / 4
                    if mid <= lo || mid >= hi { break }
                    let o = await record(mid)
                    if o == loOutcome { lo = mid } else { hi = mid }
                }
                for _ in 0..<2 {
                    _ = await record(lo)
                    _ = await record(hi)
                }
            }
        }
    }

    // MARK: One trial

    @MainActor
    func trial(_ c: LabCase, d: CGFloat, stopAt: Int?, captureHit: String?, label: String? = nil) async -> LabResult {
        var result = LabResult()
        guard let scene else { result.outcome = "NOSCENE"; return result }

        // Reset through the game's own path, then wait for Benny to settle.
        intercepting = true
        pendingHit = false
        scene.labRestart()
        scene.labSpeed = c.speed
        var grounded = 0
        var waited = 0
        while grounded < frames(10) {
            await nextFrame()
            waited += 1
            grounded = scene.labGrounded && !scene.labSliding ? grounded + 1 : 0
            if waited > frames(400) { result.outcome = "NOGROUND"; return result }
        }

        // L-7: crash for real first, retry, and only then run the case.
        if c.crashThenRetry {
            intercepting = false
            let crashPiece = GameScene.ObstacleArt.log
            let crashSize = scene.labSize(crashPiece, tier: GameScene.Layout.openingSpeed)
            _ = scene.labPlace(crashPiece, size: crashSize, centreX: GameScene.Layout.dogX + d)
            scene.labJump()
            var waitedCrash = 0
            while !scene.labGameOver, waitedCrash < frames(200) { await nextFrame(); waitedCrash += 1 }
            // Three frames into the crash, where the squash is near its widest:
            // `endGame` takes him to 1.35 over 0.08s and back over 0.16s.
            if scene.labGameOver {
                for _ in 0..<frames(3) { await nextFrame() }
                result.squashAfterCrash = Double(scene.labDogBodyScale)
            }
            result.note = scene.labGameOver ? "crashed at +\(waitedCrash), retried" : "did not crash"
            for _ in 0..<frames(20) { await nextFrame() }
            scene.labTapToRetry()
            scene.labSpeed = c.speed
            grounded = 0
            while grounded < frames(10) {
                await nextFrame()
                grounded = scene.labGrounded ? grounded + 1 : 0
            }
        }

        intercepting = c.intercept
        pendingHit = false
        groundLog = []
        trialFrame = 0

        // Trigger.
        let groundLine = GameScene.Layout.dogGroundLine
        let dogX = GameScene.Layout.dogX
        var obstacles: [(node: SKNode, piece: GameScene.ObstacleArt.Piece, size: CGSize)] = []
        var cliffGap: CGFloat?
        if c.piece == .cliff {
            cliffGap = scene.labPlaceCliff(centreX: dogX + d)
        } else if let piece = c.piece.piece {
            let size = c.tier.map { scene.labSize(piece, tier: $0) } ?? piece.size(height: piece.heightRange.lowerBound)
            let node = scene.labPlace(piece, size: size, centreX: dogX + d)
            obstacles.append((node, piece, size))
            if let followerKind = c.follower, let fp = followerKind.piece {
                let fs = scene.labSize(fp, tier: c.speed)
                let gap = scene.labPairSeparation(lead: piece, leadSize: size, follower: fp, followerSize: fs)
                let f = scene.labPlace(fp, size: fs, centreX: dogX + d + gap)
                obstacles.append((f, fp, fs))
            }
        }
        if let cliffGap { result.note = "cliff gap \(String(format: "%.1f", cliffGap))" }

        var fired = Set<Int>()
        var jumpsOnLanding = 0
        var airborne = false
        var apex: CGFloat = 0
        var landing: Int?
        var poseSeen = Set<String>()
        var cleared = Set<Int>()

        func apply(_ action: LabAction) {
            switch action {
            case .jump: scene.labJump()
            case .slide: scene.labSlide()
            case .swipeDown: scene.labSwipeDown()
            case .none: break
            }
        }

        func inputs(frame: Int, pose: String, newlyLanded: Bool) {
            for (i, input) in c.inputs.enumerated() where !fired.contains(i) {
                switch input {
                case let .at(f, action) where frames(f) == frame:
                    fired.insert(i); apply(action)
                case let .onPose(p, action) where frame > 0 && p == pose:
                    fired.insert(i); apply(action)
                case let .onLanding(o, action):
                    if let t = landing, frame == t + o { fired.insert(i); apply(action) }
                case let .jumpOnEveryLanding(count):
                    if frame == 0 || newlyLanded, jumpsOnLanding < count {
                        jumpsOnLanding += 1
                        apply(.jump)
                    }
                case let .whenCleared(index, action):
                    if cleared.contains(index) { fired.insert(i); apply(action) }
                case let .hitch(f, ms) where frames(f) == frame:
                    fired.insert(i)
                    // Block the main thread, as a slow frame on a real phone
                    // would: the next update arrives late, all at once.
                    Thread.sleep(forTimeInterval: Double(ms) / 1000)
                    skipPacing = true
                default:
                    break
                }
            }
        }

        func measure(frame: Int) -> (LabSample, CGRect?, [LabShape]) {
            let paw = scene.labPawY
            let box = scene.labProbeBox()
            let shapes = obstacles.map { LabShape.of($0.piece, size: $0.size, at: $0.node.position) }
            // Against what the game judges hits with — on a jump prop Benny's
            // fitted pose outline in the air and his box otherwise, on a duck
            // piece his box — not the physics box.
            let outline = scene.labHitOutline, hitBox = scene.labHitBox
            let sep = shapes.map { $0.separation(from: $0.isPlainBox ? hitBox : outline) }.min()
            let sample = LabSample(
                frame: frame, pose: scene.labPose, paw: Double(paw - groundLine),
                box: box.map { LabBox(floor: Double($0.minY - paw), top: Double($0.maxY - paw),
                                      back: Double($0.minX - dogX), front: Double($0.maxX - dogX)) },
                sep: sep.map(Double.init), grounded: scene.labGrounded,
                obstacleX: obstacles.first.map { Double($0.node.position.x - dogX) }
            )
            return (sample, box, shapes)
        }

        func hud(_ s: LabSample, outcome: String) -> String {
            let floor = s.box.map { String(format: "%+.1f", $0.floor) } ?? "?"
            let sep = s.sep.map { String(format: "%+.1f", $0) } ?? "-"
            return "\(label ?? captureHit ?? c.id) · \(build.uppercased()) · \(String(format: "%.1f", c.speed)) pt/s · d \(String(format: "%.2f", d)) · f\(s.frame) \(s.pose) · floor \(floor) · sep \(sep) · \(outcome)"
        }

        // Frame 0 is the trigger: state before the first step, inputs fire now.
        var frame = 0
        let (s0, _, _) = measure(frame: 0)
        result.samples.append(s0)
        poseSeen.insert(s0.pose)
        inputs(frame: 0, pose: s0.pose, newlyLanded: false)
        if stopAt == 0 {
            let (s, box, shapes) = measure(frame: 0)
            result.shots += await capture(name: label ?? c.id, sample: s, box: box, shapes: shapes, text: hud(s, outcome: "FRAME"))
            return result
        }

        while true {
            await nextFrame()
            frame += 1
            trialFrame = frame
            scene.labSpeed = c.speed

            let (s, box, shapes) = measure(frame: frame)
            result.samples.append(s)
            let newPose = !poseSeen.contains(s.pose)
            poseSeen.insert(s.pose)

            // Airborne bookkeeping: touchdown frame and apexes.
            var newlyLanded = false
            if !s.grounded { airborne = true; apex = max(apex, CGFloat(s.paw)) }
            if airborne && s.grounded {
                airborne = false
                newlyLanded = true
                if landing == nil { landing = frame; result.landingFrame = frame }
                result.apexes.append(Double(apex))
                apex = 0
            }
            _ = newPose

            if let sep = s.sep, result.minSep == nil || sep < result.minSep! {
                result.minSep = sep
                result.minSepFrame = frame
                result.minSepPose = s.pose
            }
            if result.topFrame == nil, let x = s.obstacleX, x <= 0 { result.topFrame = frame }
            if let box {
                for (i, shape) in shapes.enumerated() where shape.maxX < box.minX { cleared.insert(i) }
            }

            if pendingHit, result.hitFrame == nil {
                result.outcome = "HIT"
                result.hitFrame = frame
                result.hitPose = s.pose
                if intercepting {
                    if let name = captureHit ?? label {
                        result.shots += await capture(name: name, sample: s, box: box, shapes: shapes, text: hud(s, outcome: "HIT"))
                    }
                    break
                }
            }
            if scene.labGameOver {
                if result.hitFrame == nil { result.outcome = "GAMEOVER"; result.hitFrame = frame; result.hitPose = s.pose }
                break
            }
            if let stopAt, frame >= stopAt {
                let state = result.hitFrame == nil ? "CLEAR" : "HIT"
                result.shots += await capture(name: label ?? c.id, sample: s, box: box, shapes: shapes, text: hud(s, outcome: state))
                break
            }

            inputs(frame: frame, pose: s.pose, newlyLanded: newlyLanded)

            let allCleared = !obstacles.isEmpty && cleared.count == obstacles.count
            let landedAndSettled = landing.map { frame > $0 + frames(20) } ?? false
            var waitingOnInput = false
            for (i, input) in c.inputs.enumerated() {
                if case .jumpOnEveryLanding(let n) = input {
                    if jumpsOnLanding < n || airborne { waitingOnInput = true }
                } else if !fired.contains(i) {
                    waitingOnInput = true
                }
            }
            if stopAt == nil, allCleared, !airborne || landedAndSettled, !waitingOnInput { break }
            if stopAt == nil, obstacles.isEmpty, c.piece != .cliff, landedAndSettled, !waitingOnInput { break }
            let limit = frames(c.maxFrames)
            if frame >= (stopAt.map { max($0 + 5, limit) } ?? limit) { break }
        }
        result.groundEvents = groundLog
        if c.piece == .none || c.piece == .cliff, result.hitFrame == nil { result.outcome = "DONE" }
        return result
    }

    // MARK: Screenshots

    @MainActor
    func capture(name: String, sample: LabSample, box: CGRect?, shapes: [LabShape], text: String) async -> [String] {
        guard let scene, let view = scene.view else { return [] }
        view.isPaused = true
        defer {
            view.isPaused = false
            skipPacing = true
        }

        let layer = SKNode()
        layer.zPosition = 900
        scene.addChild(layer)
        defer { layer.removeFromParent() }

        let cyan = SKColor(red: 0, green: 0.9, blue: 1, alpha: 1)
        let magenta = SKColor(red: 1, green: 0.1, blue: 0.85, alpha: 1)
        if let box {
            let node = SKShapeNode(rect: box)
            node.strokeColor = cyan
            node.lineWidth = 1.5
            node.fillColor = cyan.withAlphaComponent(0.12)
            layer.addChild(node)
        }
        let yellow = SKColor(red: 1, green: 0.85, blue: 0, alpha: 1)
        let outline = shapes.contains(where: \.isPlainBox) ? scene.labHitBox : scene.labHitOutline
        if outline.count >= 3 {
            let path = CGMutablePath()
            path.addLines(between: outline)
            path.closeSubpath()
            let node = SKShapeNode(path: path)
            node.strokeColor = yellow
            node.lineWidth = 1.5
            node.fillColor = yellow.withAlphaComponent(0.12)
            layer.addChild(node)
        }
        for shape in shapes {
            let node: SKShapeNode
            switch shape {
            case .rect(let r): node = SKShapeNode(rect: r)
            case .disc(let c, let r):
                node = SKShapeNode(circleOfRadius: r)
                node.position = c
            case .polygon(let p):
                let path = CGMutablePath()
                path.addLines(between: p)
                path.closeSubpath()
                node = SKShapeNode(path: path)
            }
            node.strokeColor = magenta
            node.lineWidth = 1.5
            node.fillColor = .clear
            layer.addChild(node)

            let line = CGMutablePath()
            line.move(to: CGPoint(x: 0, y: shape.topY))
            line.addLine(to: CGPoint(x: 800, y: shape.topY))
            let dashed = SKShapeNode(path: line.copy(dashingWithPhase: 0, lengths: [6, 4]))
            dashed.strokeColor = magenta.withAlphaComponent(0.8)
            dashed.lineWidth = 1
            layer.addChild(dashed)
        }

        let label = SKLabelNode(fontNamed: "Menlo-Bold")
        label.text = text
        label.fontSize = 11
        label.fontColor = .white
        label.horizontalAlignmentMode = .center
        label.verticalAlignmentMode = .center
        label.position = CGPoint(x: 400, y: 418)
        let width = min(790, label.frame.width + 16)
        let plate = SKShapeNode(rect: CGRect(x: 400 - width / 2, y: 408, width: width, height: 20), cornerRadius: 4)
        plate.fillColor = SKColor(white: 0, alpha: 0.72)
        plate.strokeColor = .clear
        layer.addChild(plate)
        layer.addChild(label)

        await Task.yield()

        var files: [String] = []
        let visible = CGRect(x: 0, y: GameScene.Layout.visibleInsetY, width: GameScene.Layout.sceneSize.width,
                             height: GameScene.Layout.sceneSize.height - 2 * GameScene.Layout.visibleInsetY)
        if let data = png(view.texture(from: scene, crop: visible), width: 1600) {
            let file = "\(name)_full.png"
            try? data.write(to: out.appendingPathComponent(file))
            files.append(file)
        }
        let focus: CGPoint
        if let box, let nearest = shapes.min(by: { $0.separation(from: outline) < $1.separation(from: outline) }) {
            focus = nearest.focus(with: box)
        } else if let box {
            focus = CGPoint(x: box.midX, y: box.minY)
        } else {
            focus = CGPoint(x: GameScene.Layout.dogX, y: GameScene.Layout.dogGroundLine)
        }
        // The HUD is redrawn into the zoom so every picture carries its label.
        label.position = CGPoint(x: focus.x, y: focus.y + 52)
        label.fontSize = 4
        plate.removeFromParent()
        if let data = png(view.texture(from: scene, crop: CGRect(x: focus.x - 100, y: focus.y - 60, width: 200, height: 120)), width: 1600) {
            let file = "\(name)_zoom.png"
            try? data.write(to: out.appendingPathComponent(file))
            files.append(file)
        }
        return files
    }

    private func png(_ texture: SKTexture?, width: CGFloat) -> Data? {
        guard let cg = texture?.cgImage() else { return nil }
        let scale = width / CGFloat(cg.width)
        let size = CGSize(width: CGFloat(cg.width) * scale, height: CGFloat(cg.height) * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            context.cgContext.interpolationQuality = scale > 1.5 ? .none : .high
            UIImage(cgImage: cg).draw(in: CGRect(origin: .zero, size: size))
        }
        return image.pngData()
    }
}

extension LabFreeze: Equatable {
    static func == (a: LabFreeze, b: LabFreeze) -> Bool {
        switch (a, b) {
        case (.outcome, .outcome), (.top, .top), (.none, .none), (.hitOnly, .hitOnly): true
        default: false
        }
    }
}

// MARK: - The catalogue (sections J, D and L of the test plan)

extension HitboxLab {
    /// Model-predicted edges at the opening speed, used until plan.json exists:
    /// late edge, master's early edge, the branch's early edge.
    static let predicted: [LabPiece: (late: CGFloat, earlyBefore: CGFloat, earlyAfter: CGFloat)] = [
        .log: (94.23, 139.91, 142.04),
        .logStack: (93.54, 139.16, 141.48),
        .hedge: (94.42, 140.02, 142.40),
        .stump: (94.29, 139.86, 142.55),
        .bush: (94.57, 139.58, 141.65),
    ]

    static func catalogue() -> [LabCase] {
        var cases: [LabCase] = []
        let opening = GameScene.Layout.openingSpeed
        let openTier = Int(opening.rounded())
        let jumpPieces: [(LabPiece, String)] = [(.log, "LOG"), (.logStack, "STACK"), (.hedge, "HEDGE"), (.stump, "STUMP"), (.bush, "BUSH")]

        // J — jump obstacles, every side.
        for (piece, name) in jumpPieces {
            let p = predicted[piece]!
            func make(_ suffix: String, _ d: LabDistance, input: Bool = true, freeze: LabFreeze = .outcome) -> LabCase {
                var c = LabCase(id: "J-\(name)-\(suffix)")
                c.piece = piece
                c.tier = opening
                c.target = "\(piece.rawValue)@\(openTier)"
                c.d = d
                c.inputs = input ? [.at(0, .jump)] : []
                c.freeze = freeze
                return c
            }
            cases.append(make("LF", .fixed(150), input: false))
            cases.append(make("LF-J", .planOffset("lateHit", p.late - 0.5, -15)))
            cases.append(make("LC-H", .plan("lateHit", p.late - 0.5)))
            cases.append(make("LC-M", .plan("lateMiss", p.late + 0.5)))
            cases.append(make("TOP", .plan("centre", (p.late + p.earlyBefore) / 2), freeze: .top))
            cases.append(make("RC-M", .plan("earlyMissBoth", p.earlyBefore - 0.5)))
            cases.append(make("RC-P", .plan("phantom", (p.earlyBefore + p.earlyAfter) / 2)))
            cases.append(make("LC-P", .plan("latePhantom", p.late - 1)))
            cases.append(make("RC-H", .plan("earlyHitAfter", p.earlyAfter + 0.5)))
            cases.append(make("TOP-H", .planOffset("earlyHitAfter", p.earlyAfter + 0.5, 15)))
        }
        for (suffix, key, fallback) in [("T3-LP", "latePhantom", CGFloat(126.0)), ("T3-RC-P", "phantom", CGFloat(187.3))] {
            var c = LabCase(id: "J-STUMP-\(suffix)")
            c.piece = .stump
            c.tier = 335
            c.speed = 335
            c.target = "stump@335"
            c.d = .plan(key, fallback)
            c.inputs = [.at(0, .jump)]
            cases.append(c)
        }

        // D — duck obstacles.
        let duckPieces: [(LabPiece, String, String, CGFloat, CGFloat, CGFloat, CGFloat)] = [
            // piece, name, plan target, slide window low, high, hurdle d,
            // d for a jump out from under it
            (.bench, "BENCH", "bench", 120.0, 202.8, 184.5, 134.0),
            (.occupiedBench, "OCC", "bench", 120.0, 202.8, 184.5, 134.0),
            (.swingset, "SWING", "swingset", 110.5, 213.2, 195.0, 139.12),
        ]
        for (piece, name, target, low, high, hurdle, under) in duckPieces {
            func make(_ suffix: String, _ d: LabDistance, _ inputs: [LabInput], plan: String = "slide") -> LabCase {
                var c = LabCase(id: "D-\(name)-\(suffix)")
                c.piece = piece
                c.target = "\(target)/\(plan)"
                c.d = d
                c.inputs = inputs
                c.maxFrames = 220
                return c
            }
            cases.append(make("1-STAND", .fixed(200), []))
            cases.append(make("2-SL-OK", .plan("centre", (low + high) / 2), [.at(0, .slide)]))
            cases.append(make("3-SL-LATE-M", .plan("lateMiss", low + 0.5), [.at(0, .slide)]))
            cases.append(make("4-SL-LATE-H", .plan("lateHit", low - 0.5), [.at(0, .slide)]))
            cases.append(make("5-SL-EARLY-M", .plan("earlyMiss", high - 0.5), [.at(0, .slide)]))
            cases.append(make("6-SL-EARLY-H", .plan("earlyHit", high + 0.5), [.at(0, .slide)]))
            cases.append(make("7-JUMP-IN", .fixed(170), [.at(0, .jump)]))
            // A jump ten frames into a slide, with the seat's front edge just
            // over him, must hit it. Fixed rather than at the slide window's
            // centre: a slide holds itself down until the seat has gone past, so
            // that window has no late edge and its centre only says where the
            // sweep began — 222.75 since the sweep was widened, by which lead the
            // jump comes long before the seat and he lands on it instead. These
            // are the centres it had before (Nov 2026).
            cases.append(make("8-SL-JUMP", .fixed(under), [.at(0, .slide), .at(10, .jump)]))
            var top = make("9-HURDLE-TOP", .plan("d", hurdle), [.at(0, .jump)], plan: "hurdle")
            top.speed = GameScene.Layout.topSpeed
            cases.append(top)
        }

        // L — landing, double jumps and state.
        var audit = LabCase(id: "L-0-RUN")
        audit.freeze = .frames([0]); audit.repeats = 1; audit.maxFrames = 5
        cases.append(audit)
        var auditJump = LabCase(id: "L-0-JUMP")
        auditJump.inputs = [.at(0, .jump)]
        auditJump.freeze = .poses((0..<10).map { "jump_\($0)" })
        auditJump.repeats = 1
        auditJump.maxFrames = 90
        cases.append(auditJump)
        var auditSlide = LabCase(id: "L-0-SLIDE")
        auditSlide.inputs = [.at(0, .slide)]
        auditSlide.freeze = .poses(["slide_\(max(0, GameScene.DogArt.slideFrames.count - 1))"])
        auditSlide.repeats = 1
        auditSlide.maxFrames = 90
        cases.append(auditSlide)

        var landing = LabCase(id: "L-1-LANDING")
        landing.inputs = [.at(0, .jump)]
        landing.freeze = .landing([-1, 0, 1, 2, 4])
        landing.maxFrames = 100
        cases.append(landing)

        var cadence = LabCase(id: "L-2-CADENCE")
        cadence.inputs = [.jumpOnEveryLanding(10)]
        cadence.freeze = .none
        cadence.repeats = 1
        cadence.maxFrames = 700
        cases.append(cadence)

        for f in 1...9 {
            var c = LabCase(id: "L-3-MIDAIR-jump_\(f)")
            c.inputs = [.at(0, .jump), .onPose("jump_\(f)", .jump)]
            c.freeze = .none
            c.repeats = 1
            c.maxFrames = 100
            cases.append(c)
        }
        for o in [0, 1] {
            var j = LabCase(id: "L-4-JUMP-ON-T+\(o)")
            j.inputs = [.at(0, .jump), .onLanding(o, .jump)]
            j.freeze = .none
            j.repeats = 2
            j.maxFrames = 160
            cases.append(j)
            var s = LabCase(id: "L-5-SLIDE-ON-T+\(o)")
            s.inputs = [.at(0, .jump), .onLanding(o, .slide)]
            s.freeze = .poses(["slide_\(max(0, GameScene.DogArt.slideFrames.count - 1))"])
            s.repeats = 1
            s.maxFrames = 160
            cases.append(s)
        }
        var outOfSlide = LabCase(id: "L-6-JUMP-OUT-OF-SLIDE")
        outOfSlide.inputs = [.at(0, .slide), .at(10, .jump)]
        outOfSlide.freeze = .poses(["jump_5"])
        outOfSlide.repeats = 1
        outOfSlide.maxFrames = 100
        cases.append(outOfSlide)

        var retry = LabCase(id: "L-7-CRASH-RETRY")
        retry.piece = .none
        retry.target = "log@\(openTier)"
        retry.d = .plan("earlyHitAfter", predicted[.log]!.earlyAfter + 0.5)
        retry.crashThenRetry = true
        retry.inputs = []
        retry.freeze = .frames([0])
        retry.repeats = 1
        cases.append(retry)
        var retryJump = retry
        retryJump.id = "L-7-CRASH-RETRY-JUMP"
        retryJump.crashThenRetry = true
        retryJump.inputs = [.at(0, .jump)]
        retryJump.freeze = .poses(["jump_5"])
        retryJump.maxFrames = 90
        cases.append(retryJump)

        let airtimeDistance = opening * 0.924
        for (suffix, d, jump, freeze) in [
            ("JUMP", airtimeDistance / 2, true, LabFreeze.landing([0, 1])),
            ("NOJUMP", CGFloat(40), false, LabFreeze.none),
            ("EARLY", airtimeDistance, true, LabFreeze.none),
        ] {
            var c = LabCase(id: "L-8-CLIFF-\(suffix)")
            c.piece = .cliff
            c.d = .fixed(d)
            c.inputs = jump ? [.at(0, .jump)] : []
            c.intercept = false
            c.freeze = freeze
            c.repeats = 1
            c.maxFrames = 120
            cases.append(c)
        }

        var pairCase = LabCase(id: "L-9-PAIR")
        pairCase.piece = .bench
        pairCase.follower = .log
        pairCase.target = "bench/slide"
        pairCase.d = .plan("centre", 161.4)
        pairCase.inputs = [.at(0, .slide), .whenCleared(0, .jump)]
        pairCase.maxFrames = 300
        cases.append(pairCase)

        // Dives: a swipe down in mid-air. Off the launch, on the climb, at the
        // top and on the way down; a second swipe saved for the landing; a jump
        // straight out of a dive's touchdown; a dive the moment a log is behind
        // him, which is what the dive is for; and one over a cliff's gap, which
        // is the player's own to lose.
        for f in [1, 3, 5, 7] {
            var c = LabCase(id: "L-10-DIVE-jump_\(f)")
            c.inputs = [.at(0, .jump), .onPose("jump_\(f)", .swipeDown)]
            // From the apex is the hardest he ever lands, so that is the
            // touchdown worth looking at.
            c.freeze = f == 5 ? .landing([-1, 0, 1]) : .none
            c.repeats = 1
            c.maxFrames = 100
            cases.append(c)
        }

        var diveSlide = LabCase(id: "L-11-DIVE-THEN-SLIDE")
        // The second swipe comes on the dive's first frame, a hundred points up,
        // so the only thing it can be is a slide saved for the landing.
        diveSlide.inputs = [.at(0, .jump), .onPose("jump_4", .swipeDown), .onPose("jump_7", .swipeDown)]
        diveSlide.freeze = .poses(["slide_\(max(0, GameScene.DogArt.slideFrames.count - 1))"])
        diveSlide.repeats = 1
        diveSlide.maxFrames = 160
        cases.append(diveSlide)

        for o in [0, 1] {
            var c = LabCase(id: "L-12-JUMP-ON-DIVE-LANDING-T+\(o)")
            c.inputs = [.at(0, .jump), .onPose("jump_4", .swipeDown), .onLanding(o, .jump)]
            c.freeze = .none
            c.repeats = 2
            c.maxFrames = 160
            cases.append(c)
        }

        // Jumped 5pt (20ms) before the latest jump that clears the log, not at
        // the window's centre: the log is sized to the drawing now, and from a
        // centre-timed jump it is behind him only about 105ms before he lands.
        // A down-swipe that close to the landing is a slide saved for it
        // (`Layout.slideBuffer`), not a dive. From here it is behind him about
        // 175ms out, so the swipe is a dive and comes down early.
        var pastLog = LabCase(id: "L-13-DIVE-PAST-LOG")
        let logEdges = predicted[.log]!
        pastLog.piece = .log
        pastLog.tier = opening
        pastLog.target = "log@\(openTier)"
        pastLog.d = .planOffset("lateMiss", logEdges.late + 0.5, 5)
        pastLog.inputs = [.at(0, .jump), .whenCleared(0, .swipeDown)]
        pastLog.freeze = .landing([0])
        cases.append(pastLog)

        var cliffDive = LabCase(id: "L-14-DIVE-INTO-CLIFF")
        cliffDive.piece = .cliff
        cliffDive.d = .fixed(airtimeDistance / 2)
        cliffDive.inputs = [.at(0, .jump), .onPose("jump_4", .swipeDown)]
        cliffDive.intercept = false
        cliffDive.freeze = .none
        cliffDive.repeats = 1
        cliffDive.maxFrames = 120
        cases.append(cliffDive)

        // T — the window edges at every speed tier, from the sweeps (winLo and
        // winHi in plan.json). IN is one frame of travel inside an edge and must
        // clear, or the window has shrunk; OUT is one frame outside and should
        // hit; EDGE is the edge itself, recorded but only ever warned about.
        for t in sweepTargets() where !(t.action == .jump && t.tier == nil) {
            let travel = t.speed / 60
            let name = t.id.replacingOccurrences(of: "/", with: "-")
            for (edge, key, sign) in [("LO", "winLo", CGFloat(1)), ("HI", "winHi", CGFloat(-1))] {
                for (suffix, offset) in [("EDGE", CGFloat(0)), ("IN", sign * travel), ("OUT", -sign * travel)] {
                    var c = LabCase(id: "T-\(name)-\(edge)-\(suffix)")
                    c.piece = t.piece
                    c.speed = t.speed
                    c.tier = t.tier
                    c.target = t.id
                    c.d = offset == 0 ? .plan(key, 0) : .planOffset(key, 0, offset)
                    c.inputs = [.at(0, t.action)]
                    c.freeze = .hitOnly
                    c.repeats = 2
                    c.maxFrames = 220
                    cases.append(c)
                }
            }
        }

        // H — the same jumps and slides with a hitch: the main thread stalled
        // 50 or 100 ms at points through the move. A hitch must never turn a
        // clear into a hit; check.py compares each with the case it copies.
        let hitchBases = ["J-LOG-TOP", "J-LOG-LC-M", "J-LOG-RC-M", "J-STUMP-TOP", "J-STUMP-LC-M", "J-STUMP-RC-M",
                          "J-BUSH-TOP", "J-BUSH-LC-M", "J-BUSH-RC-M",
                          "D-BENCH-2-SL-OK", "D-BENCH-3-SL-LATE-M", "D-BENCH-5-SL-EARLY-M"]
        for id in hitchBases {
            guard let base = cases.first(where: { $0.id == id }) else { continue }
            let at = id.hasPrefix("J-") ? [3, 12, 27, 42, 50] : [3, 20, 40, 60]
            for f in at {
                for ms in [50, 100] {
                    var c = base
                    c.id = "H-\(id)@f\(f)+\(ms)ms"
                    c.inputs = base.inputs + [.hitch(f, ms)]
                    c.freeze = .hitOnly
                    c.repeats = 1
                    cases.append(c)
                }
            }
        }

        // C — whole generated courses, to score 50 (past top speed), each from
        // a fixed seed so a failure can be replayed exactly. -LabSeeds swaps in
        // other seeds (the nightly run's, or one a failure named) and
        // -LabScore plays them further.
        let seeds = (HitboxLab.argument("-LabSeeds") ?? "1,2,3")
            .split(separator: ",").compactMap { UInt64($0.trimmingCharacters(in: .whitespaces)) }
        let score = Int(HitboxLab.argument("-LabScore") ?? "") ?? 50
        for seed in seeds {
            var c = LabCase(id: "C-SEED-\(seed)")
            c.courseSeed = seed
            c.courseScore = score
            c.repeats = 1
            cases.append(c)
        }

        return cases
    }
}
#endif
