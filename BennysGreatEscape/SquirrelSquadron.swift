//
//  SquirrelSquadron.swift
//  Benny's Great Escape
//
//  Phase two's attackers: squirrels in cannon saucers, firing acorns along the
//  lanes at Benny for a hundred points. One squirrel chases him to start, a
//  second joins at 5 points and a third at 20; from 35 two fire at once, from
//  60 all three, at three speeds, and from 80 two slow and one medium too,
//  sometimes twice in a row. The planning board's run, stage by stage
//  (`GameScene.Squadron.stages`). At the hundredth point they fly off.
//
//  A point is an attack he gets through, whether one acorn, a pair, a
//  staircase or all three at once. Scored by the acorn, the later stages,
//  where they come two and three at a time, went by so fast that the whole
//  run took 1:40 (Dec 2026); by the attack it takes about 2:30, nearly all
//  of the difference in the three-squirrel stages.
//
//  It is a conductor as much as a squadron. A beat at a time it decides who
//  throws where, and it checks every plan is one a person could get through
//  before it commits to it (`SquadronFairness`). The squirrels are drawn with
//  plain shapes until their art arrives.
//
//  It brings in the bonus bones too, eight a run on parachutes, each with an
//  attack and placed so that it can be caught without a hit but not by
//  sitting still (`Squadron.Bones`). The bones are plain shapes for now too.
//
//  The scene steps it each frame (`step`), asks whether an acorn is touching
//  Benny (`acorn(touching:)`) and whether he has caught a bone
//  (`catchBone(touching:)`), and hears from it when an attack has got past
//  him (`onDodged`), when he has caught a bone (`onBone`) and when the run is
//  over (`onFinished`).
//

import SpriteKit

final class SquirrelSquadron: SKNode {

    private typealias Dials = GameScene.Squadron

    /// A lane's coming danger: the fairness check plans around these, and a
    /// debug build's AutoPlay dodges by them.
    struct Threat {
        let lane: Int
        /// When it was first shown: the start of the squirrel's wind-up.
        let tell: TimeInterval
        /// When the acorn is over Benny, from first touching the front of his
        /// outline to clearing the back of it.
        let start: TimeInterval
        let end: TimeInterval
        /// Part of the plan being checked, not yet committed to.
        var new = false
    }

    /// When a bone is over Benny, along which lane: being in that lane at any
    /// moment of it catches the bone. The fairness check can be asked to
    /// keep one catchable, and a debug build's AutoDodge goes for them.
    struct BoneWindow {
        let lane: Int
        /// When it came in.
        let tell: TimeInterval
        let start: TimeInterval
        let end: TimeInterval
    }

    /// The heights the acorns fly along, bottom lane first: through the middle
    /// of Benny's outline in each lane.
    private let lanes: [CGFloat]

    /// The front and back of Benny's outline, which an acorn has to cross.
    private let bennyFront: CGFloat
    private let bennyBack: CGFloat

    /// The lane Benny is in, or on his way to.
    private let bennyLane: () -> Int?

    /// Once for each attack that gets all the way past Benny: when the last
    /// of its acorns does.
    var onDodged: (() -> Void)?

    /// Once, when the last point is in and the squirrels have flown off.
    var onFinished: (() -> Void)?

    /// Once for each bone Benny catches.
    var onBone: (() -> Void)?

    /// The scene's `note`, so the hitch log and the debug notes can say what
    /// the squadron was doing.
    var note: ((String) -> Void)?

    /// The squadron's own clock. It moves only with `step`, on the scene's
    /// clamped frame time, and everything that decides a hit runs on it: the
    /// plans, the wind-ups, the acorns. So the danger the fairness check
    /// works out for an acorn is exactly when it will be over Benny.
    private(set) var now: TimeInterval = 0

    private var squirrels: [Squirrel] = []
    private var pending: [Throw] = []
    private var acorns: [Acorn] = []

    /// Points into phase two: an attack Benny has got all the way through is
    /// one, counted from 0, or from a debug start (`-SquadronFrom`). The
    /// stages go by it.
    private var points: Int
    /// Each attack thrown and not yet all past Benny, by its number, with how
    /// many of its acorns are still to get past him. It holds a point each.
    private var attacksLeft: [Int: Int] = [:]
    /// The number the next attack committed to will have.
    private var nextAttack = 0
    /// Acorns thrown, for the notes.
    private var thrown = 0
    private var stage: Dials.Stage
    private var nextDecision: TimeInterval = .infinity
    /// When the card is due, once the squirrels are flying off.
    private var finishAt: TimeInterval?
    private var hasFinished = false

    /// Bones on their way in, uncaught: one at a time, kept until off the
    /// left edge once past him.
    private var bones: [Bone] = []
    /// The bones still to come, in order (`Squadron.Bones.schedule`).
    private var bonesDue: [(at: Int, style: Dials.Bones.Style)] = []
    /// Attacks committed since the next bone came due with no place for it.
    private var boneTries = 0
    /// Bones brought in, for the notes.
    private var bonesLaunched = 0

    /// Where every acorn leaves from: the muzzle of a cannon at rest on a
    /// squirrel on its perch. The cannon's aim and kick are only drawing.
    private static let muzzleX = Dials.perchX + Squirrel.cannonRest.x + Squirrel.muzzle.x

    /// A throw decided on: who, along which lane, when the wind-up starts and
    /// when the acorn leaves, and how fast it goes.
    private struct Throw {
        let lane: Int
        let squirrel: Int
        let tell: TimeInterval
        let fire: TimeInterval
        let speed: CGFloat
        /// The one of three at once whose lane opens first, the way through:
        /// its squirrel's rim glows yellow and the acorn trails a streak.
        let marked: Bool
        /// Which attack it is part of: its point comes with the last of them.
        let attack: Int
        var told = false
    }

    private struct Acorn {
        let node: SKNode
        let lane: Int
        let speed: CGFloat
        let tell: TimeInterval
        let fire: TimeInterval
        let attack: Int
        var passed = false
    }

    /// A bone on its parachute, coming in along a lane from `launch`.
    private struct Bone {
        let node: SKNode
        let lane: Int
        let launch: TimeInterval
        var passed = false
    }

    /// `points` is where the run starts counting from: 0, or later for a
    /// debug start (`-SquadronFrom`).
    init(lanes: [CGFloat], bennyFront: CGFloat, bennyBack: CGFloat, startingAt points: Int,
         bennyLane: @escaping () -> Int?) {
        let start = min(max(points, 0), Dials.length - 1)
        self.lanes = lanes
        self.bennyFront = bennyFront
        self.bennyBack = bennyBack
        self.bennyLane = bennyLane
        self.points = start
        self.stage = Dials.stage(at: start)
        super.init()
        name = "squadron"
        bonesDue = Dials.Bones.schedule.filter { $0.at >= start }
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// The stage's squirrels fly in after `delay`, each to a lane of its own,
    /// and the first decision is made as they arrive.
    func begin(after delay: TimeInterval) {
        var free = Array(lanes.indices)
        for _ in 0..<min(stage.squirrels, lanes.count) {
            let lane = free.remove(at: Int.random(in: free.indices))
            addSquirrel(in: lane, arrivingAfter: delay)
        }
        nextDecision = now + delay + Dials.entry
        noteStage()
    }

    private func noteStage() {
        let who = ["no squirrels", "one squirrel", "two squirrels", "three squirrels"][min(stage.squirrels, 3)]
        note?("\(who), \(stage.plan.rawValue), from \(points) points")
    }

    // MARK: - The clock

    /// One frame: squirrels glide, wind-ups begin, acorns leave and fly, and
    /// when the beat comes round the next throw is decided. Once the last
    /// point is in, the squirrels fly off instead, and then it is over.
    func step(_ elapsed: TimeInterval) {
        now += elapsed
        for squirrel in squirrels {
            squirrel.glide(at: now)
        }

        for i in pending.indices where !pending[i].told && now >= pending[i].tell {
            pending[i].told = true
            let t = pending[i]
            squirrels[t.squirrel].windUp(over: t.fire - t.tell, marked: t.marked)
            note?("wind-up, lane \(t.lane)\(t.marked ? ", marked" : "")")
        }
        let due = pending.filter { now >= $0.fire }
        if !due.isEmpty {
            pending.removeAll { now >= $0.fire }
            for t in due {
                fire(t)
            }
        }

        var kept: [Acorn] = []
        kept.reserveCapacity(acorns.count)
        for var acorn in acorns {
            acorn.node.position.x = Self.muzzleX - acorn.speed * CGFloat(now - acorn.fire)
            if !acorn.passed, acorn.node.position.x + Dials.acornRadius < bennyBack {
                acorn.passed = true
                let left = (attacksLeft[acorn.attack] ?? 1) - 1
                if left > 0 {
                    attacksLeft[acorn.attack] = left
                } else {
                    attacksLeft[acorn.attack] = nil
                    points += 1
                    onDodged?()
                }
            }
            if acorn.node.position.x < -2 * Dials.acornRadius {
                acorn.node.removeFromParent()
            } else {
                kept.append(acorn)
            }
        }
        acorns = kept

        var keptBones: [Bone] = []
        keptBones.reserveCapacity(bones.count)
        for var bone in bones {
            let age = now - bone.launch
            let x = Dials.Bones.enterX - Dials.Bones.speed * CGFloat(age)
            let bob = Dials.Bones.bob * CGFloat(sin(2 * .pi * age / Dials.Bones.bobPeriod))
            bone.node.position = CGPoint(x: x, y: lanes[bone.lane] + bob)
            if !bone.passed, x + Dials.Bones.catchRadius < bennyBack {
                bone.passed = true
                note?("bone missed")
            }
            if x < -60 {
                bone.node.removeFromParent()
            } else {
                keptBones.append(bone)
            }
        }
        bones = keptBones

        if let finishAt {
            if !hasFinished, now >= finishAt {
                hasFinished = true
                note?("phase two over at \(points) points")
                onFinished?()
            }
        } else if points >= Dials.length, pending.isEmpty, !acorns.contains(where: { !$0.passed }) {
            flyOff()
        } else if now >= nextDecision {
            decide()
        }
    }

    /// The acorn touching any of these outlines, if one is. Only those not yet
    /// past him are asked: one that is can't be touching him.
    func acorn(touching outlines: [[CGPoint]]) -> SKNode? {
        for acorn in acorns where !acorn.passed {
            let centre = acorn.node.position
            if outlines.contains(where: { HitTest.overlaps($0, disc: centre, radius: Dials.acornHitRadius) }) {
                return acorn.node
            }
        }
        return nil
    }

    /// Catches a bone touching any of these outlines, if one is, and says
    /// whether it did. Only bones not yet past him are asked.
    func catchBone(touching outlines: [[CGPoint]]) -> Bool {
        guard let index = bones.firstIndex(where: { bone in
            !bone.passed && outlines.contains {
                HitTest.overlaps($0, disc: bone.node.position, radius: Dials.Bones.catchRadius)
            }
        }) else { return false }
        let bone = bones.remove(at: index)
        note?("bone caught")
        pop(bone)
        onBone?()
        return true
    }

    /// The bone on its way and not yet past him, if there is one.
    func boneWindow() -> BoneWindow? {
        guard let bone = bones.first(where: { !$0.passed }) else { return nil }
        return boneWindow(lane: bone.lane, launch: bone.launch)
    }

    /// Everything still to come over Benny: acorns in the air and throws
    /// decided on, with when each was (or will be) first shown.
    func threats() -> [Threat] {
        var out: [Threat] = []
        for acorn in acorns where !acorn.passed {
            let span = danger(fire: acorn.fire, speed: acorn.speed)
            if span.end > now {
                out.append(Threat(lane: acorn.lane, tell: acorn.tell, start: span.start, end: span.end))
            }
        }
        for t in pending {
            let span = danger(fire: t.fire, speed: t.speed)
            out.append(Threat(lane: t.lane, tell: t.tell, start: span.start, end: span.end))
        }
        return out
    }

    /// When an acorn leaving at `fire` is over Benny: from its hitting disc
    /// first reaching the front of his outline to clearing the back.
    private func danger(fire: TimeInterval, speed: CGFloat) -> (start: TimeInterval, end: TimeInterval) {
        let toFront = Self.muzzleX - (bennyFront + Dials.acornHitRadius)
        let toBack = Self.muzzleX - (bennyBack - Dials.acornHitRadius)
        return (fire + TimeInterval(toFront / speed), fire + TimeInterval(toBack / speed))
    }

    /// The last point is in: back off the way they came, a little higher, and
    /// the card a moment after the last one is gone.
    private func flyOff() {
        var gone = now
        for squirrel in squirrels {
            let start = max(now, squirrel.busyUntil)
            squirrel.glide(to: CGPoint(x: Dials.enterFromX, y: lanes[squirrel.lane] + 40), from: start,
                           over: Dials.flyOff, arc: 0, easeOut: false)
            gone = max(gone, start + Dials.flyOff)
        }
        finishAt = gone + Dials.afterFlyOff
        note?("squirrels flying off")
    }

    // MARK: - Deciding

    /// One acorn of a plan: who throws it along which lane, how long after
    /// the plan's first wind-up, and how fast. `group` is which attack of
    /// the plan it belongs to, for the points: only two in a row has two.
    private struct Shot {
        let lane: Int
        let squirrel: Int
        var after: TimeInterval = 0
        let speed: CGFloat
        var marked = false
        var group = 0
    }

    /// What a decision can come to: shots; squirrels sent to other lanes
    /// without throwing; and when the next decision is, if not a beat after
    /// the last wind-up.
    private struct Option {
        let name: String
        var shots: [Shot] = []
        var moves: [(squirrel: Int, lane: Int)] = []
        var pause: TimeInterval?

        /// The points it is worth: one for each attack in it.
        var attacks: Int { Set(shots.map(\.group)).count }
    }

    /// The next throw, or a squirrel joining. The stage's plan offers its
    /// options, likeliest first and gentlest last; the first that the
    /// squirrels are free for and that is fair is the one. Each attack is a
    /// point, so nothing is planned once the attacks in the air make up the
    /// hundredth, and the run ends on it exactly.
    private func decide() {
        let remaining = Dials.length - points - attacksLeft.count
        guard remaining > 0 else {
            nextDecision = .infinity
            return
        }
        let next = Dials.stage(at: points)
        if next.squirrels > squirrels.count {
            // Everything planned goes first, then the newcomer flies in, then
            // a breather.
            guard pending.isEmpty else {
                nextDecision = now + 0.1
                return
            }
            let taken = Set(squirrels.map(\.lane))
            let lane = lanes.indices.filter { !taken.contains($0) }.randomElement() ?? 0
            addSquirrel(in: lane, arrivingAfter: 0)
            stage = next
            noteStage()
            nextDecision = now + Dials.entry + Dials.breather
            return
        }
        if next.from != stage.from {
            stage = next
            noteStage()
        }

        let benny = bennyLane() ?? 1
        // A bone on its way that he can still catch: plans that leave him able
        // to are tried first, and only if none of those is fair is it let go.
        let keep = catchableBone(benny: benny)
        for keepingBone in keep == nil ? [false] : [true, false] {
            for option in options(benny: benny) where option.attacks <= remaining {
                let planned = throwsFor(option)
                guard squirrelsAreFree(for: planned) else { continue }
                if planned.isEmpty {
                    commit(option, planned)
                    return
                }
                if SquadronFairness.allows(threats() + dangers(of: planned), benny: benny, now: now,
                                           gap: stage.gap, lanes: lanes.count,
                                           catching: keepingBone ? keep : nil) {
                    commitBringingBone(option, planned, benny: benny)
                    return
                }
                note?("not fair: \(option.name)")
            }
        }
        nextDecision = now + 0.25
    }

    /// An option's shots as throws decided on now, `shift` later than the
    /// beat would have them.
    private func throwsFor(_ option: Option, shift: TimeInterval = 0) -> [Throw] {
        let lead = Dials.hop + Dials.settle
        return option.shots.map { shot -> Throw in
            let tell = now + lead + shot.after + shift
            return Throw(lane: shot.lane, squirrel: shot.squirrel, tell: tell,
                         fire: tell + stage.windUp, speed: shot.speed, marked: shot.marked,
                         attack: nextAttack + shot.group)
        }
    }

    /// Throws not yet committed to, as the fairness check sees them.
    private func dangers(of planned: [Throw]) -> [Threat] {
        planned.map { t -> Threat in
            let span = danger(fire: t.fire, speed: t.speed)
            return Threat(lane: t.lane, tell: t.tell, start: span.start, end: span.end, new: true)
        }
    }

    /// Whether each squirrel is done with its last throw in time for this
    /// one: by the wind-up if it is already in the lane, by the start of the
    /// hop if not.
    private func squirrelsAreFree(for planned: [Throw]) -> Bool {
        for t in planned {
            let squirrel = squirrels[t.squirrel]
            let ready = t.tell - (squirrel.lane == t.lane ? 0 : Dials.hop + Dials.settle)
            if squirrel.busyUntil > ready + 1e-6 { return false }
        }
        return true
    }

    private func commit(_ option: Option, _ planned: [Throw], shift: TimeInterval = 0) {
        for attack in Set(planned.map(\.attack)) {
            attacksLeft[attack] = planned.filter { $0.attack == attack }.count
        }
        nextAttack += option.attacks
        for t in planned {
            let squirrel = squirrels[t.squirrel]
            if squirrel.lane != t.lane {
                hop(squirrel, to: t.lane, at: now)
            }
            squirrel.busyUntil = max(squirrel.busyUntil, t.fire + Dials.recover)
            pending.append(t)
        }
        // A move waits for its squirrel to finish what it is doing. Of two
        // swapping, the second swings the other way, in front, so they pass.
        for (i, move) in option.moves.enumerated() {
            let squirrel = squirrels[move.squirrel]
            let start = max(now, squirrel.busyUntil)
            hop(squirrel, to: move.lane, at: start, arc: i == 0 ? Dials.hopArc : -Dials.hopArc / 2)
            squirrel.busyUntil = start + Dials.hop + Dials.settle
        }
        let span = option.shots.map { $0.after }.max() ?? 0
        nextDecision = now + shift + span + (option.pause ?? stage.beat)
        note?(shift > 0 ? "\(option.name), \(Int((shift * 1000).rounded())) ms later for a bone" : option.name)
    }

    /// The options a stage's plan offers, likeliest first.
    private func options(benny: Int) -> [Option] {
        let speed = Dials.acornSpeed(at: points)
        switch stage.plan {
        case .chasing:
            return chasing(benny: benny, speed: speed)
        case .takingTurns, .twoAtOnce, .threeAtOnce, .tightFinish:
            return patterns(benny: benny, speed: speed)
        }
    }

    /// One or two squirrels after Benny: the one in his lane throws, and if
    /// neither is, the one free soonest hops in.
    private func chasing(benny: Int, speed: CGFloat) -> [Option] {
        if let squirrel = squirrelIndex(in: benny) {
            return [Option(name: "chase, \(benny)", shots: [Shot(lane: benny, squirrel: squirrel, speed: speed)])]
        }
        return squirrels.indices
            .sorted { squirrels[$0].busyUntil < squirrels[$1].busyUntil }
            .map { Option(name: "chase, hop to \(benny)", shots: [Shot(lane: benny, squirrel: $0, speed: speed)]) }
    }

    /// Three squirrels, one to a lane: a pattern picked by the stage's odds,
    /// then the fallbacks — a turn each while they are taking turns, and
    /// after that a pair leaving each other lane open, and singles.
    ///
    /// Stairs and switchbacks are spaced so the window between one acorn
    /// clearing Benny and the next arriving is the stage's gap, with room.
    private func patterns(benny: Int, speed: CGFloat) -> [Option] {
        guard let squirrelFor = laneMap() else { return [] }
        let all = Array(lanes.indices)
        let others = all.filter { $0 != benny }
        let over = danger(fire: 0, speed: speed)
        let step = stage.gap + (over.end - over.start) + 0.1

        func single(_ lane: Int) -> Option {
            Option(name: "single, \(lane)", shots: [Shot(lane: lane, squirrel: squirrelFor[lane], speed: speed)])
        }
        func pair(leaving spare: Int) -> Option {
            Option(name: "pair, \(spare) open",
                   shots: all.filter { $0 != spare }.map { Shot(lane: $0, squirrel: squirrelFor[$0], speed: speed) })
        }
        func stairs() -> Option {
            let order: [Int] = Bool.random() ? all : Array(all.reversed())
            let shots = order.enumerated().map { (offset, lane) in
                Shot(lane: lane, squirrel: squirrelFor[lane], after: Double(offset) * step, speed: speed)
            }
            return Option(name: "stairs \(order.map { String($0) }.joined())", shots: shots)
        }
        func switchback() -> Option {
            let low = all[0], high = all[all.count - 1]
            let (a, b) = Bool.random() ? (low, high) : (high, low)
            return Option(name: "switchback \(a)\(b)\(a)",
                          shots: [Shot(lane: a, squirrel: squirrelFor[a], speed: speed),
                                  Shot(lane: b, squirrel: squirrelFor[b], after: step, speed: speed),
                                  Shot(lane: a, squirrel: squirrelFor[a], after: 2 * step, speed: speed)])
        }
        // All three at once. The fast acorn goes in an outside lane, the one
        // away from Benny if he is in the other, and the slow one down the
        // middle: so the way through is the fast one's lane once it has
        // passed, two lanes over from the far side.
        func threeAtOnce() -> [Option] {
            guard all.count == 3 else { return [] }
            let v = Dials.volleySpeeds(at: points)
            let middle = 1
            let outside: [Int]
            if benny == middle {
                outside = Bool.random() ? [0, 2] : [2, 0]
            } else {
                outside = [2 - benny, benny]
            }
            return outside.map { fastLane in
                let middlingLane = 2 - fastLane
                return Option(name: "three at once, fast in \(fastLane)",
                              shots: [Shot(lane: fastLane, squirrel: squirrelFor[fastLane], speed: v.fast, marked: true),
                                      Shot(lane: middle, squirrel: squirrelFor[middle], speed: v.slow),
                                      Shot(lane: middlingLane, squirrel: squirrelFor[middlingLane], speed: v.middling)],
                              pause: Dials.volleyPause)
            }
        }
        // Two slow and one medium, the medium one in a lane next to `lane`:
        // the way through is into its lane after it has passed, before the
        // slow one in his own gets to him. A gap that tight leaves no time to
        // cross two lanes, so from an edge the medium one goes in the middle.
        func tight(from lane: Int, after: TimeInterval = 0, group: Int = 0) -> (medium: Int, shots: [Shot]) {
            let v = Dials.tightSpeeds(at: points)
            let medium = lane == 1 ? (Bool.random() ? 0 : 2) : 1
            let shots = all.map { l in
                Shot(lane: l, squirrel: squirrelFor[l], after: after,
                     speed: l == medium ? v.medium : v.slow, marked: l == medium, group: group)
            }
            return (medium, shots)
        }
        func tightOnce() -> Option {
            let first = tight(from: benny)
            return Option(name: "two slow, one medium in \(first.medium)", shots: first.shots,
                          pause: Dials.volleyPause)
        }
        // Twice in a row: the second's medium one next to the lane the first
        // leaves him in, thrown as soon as the squirrels can wind up again.
        // The fairness check takes both together, before either is thrown.
        func tightTwice() -> Option {
            let first = tight(from: benny)
            let second = tight(from: first.medium,
                               after: stage.windUp + Dials.recover + Dials.doubleTightExtra, group: 1)
            return Option(name: "two slow, one medium, twice: \(first.medium) then \(second.medium)",
                          shots: first.shots + second.shots, pause: Dials.volleyPause)
        }

        var out: [Option] = []
        switch pick(from: stage.mix) {
        case .volley?:
            out += threeAtOnce()
        case .tightVolley?:
            out.append(tightOnce())
        case .doubleTight?:
            out.append(tightTwice())
        case .pair?:
            if let spare = others.randomElement() { out.append(pair(leaving: spare)) }
        case .stairs?:
            out.append(stairs())
        case .switchback?:
            out.append(switchback())
        case .single?:
            out.append(single(benny))
        case .swap?:
            // Two neighbours swap lanes: no throw, just something to follow.
            if let a = all.dropLast().randomElement() {
                let one = squirrelFor[a], two = squirrelFor[a + 1]
                if squirrels[one].busyUntil <= now, squirrels[two].busyUntil <= now {
                    out.append(Option(name: "swap \(a) and \(a + 1)", moves: [(one, a + 1), (two, a)],
                                      pause: Dials.hop + Dials.settle + 0.3))
                }
            }
        case nil:
            break
        }

        if stage.plan == .takingTurns {
            // A turn each, Benny's lane likeliest.
            var pool = [benny, benny] + others
            pool.shuffle()
            var seen = Set<Int>()
            for lane in pool where seen.insert(lane).inserted {
                out.append(Option(name: "turn, \(lane)", shots: [Shot(lane: lane, squirrel: squirrelFor[lane], speed: speed)]))
            }
            return out
        }
        for spare in others {
            out.append(pair(leaving: spare))
        }
        out.append(single(benny))
        for lane in others {
            out.append(single(lane))
        }
        return out
    }

    /// A pattern by the stage's odds, or none, which leaves the fallbacks.
    private func pick(from mix: [(Dials.Pattern, Double)]) -> Dials.Pattern? {
        var roll = Double.random(in: 0..<1)
        for (pattern, odds) in mix {
            if roll < odds { return pattern }
            roll -= odds
        }
        return nil
    }

    private func squirrelIndex(in lane: Int) -> Int? {
        squirrels.firstIndex { $0.lane == lane }
    }

    /// Which squirrel is in each lane, when there is one in every lane.
    private func laneMap() -> [Int]? {
        let map = lanes.indices.compactMap { squirrelIndex(in: $0) }
        return map.count == lanes.count ? map : nil
    }

    // MARK: - Bones

    /// Commits a fair attack, bringing the next bone in with it if one is due,
    /// none is on its way, and there is a place for it.
    private func commitBringingBone(_ option: Option, _ planned: [Throw], benny: Int) {
        if let due = bonesDue.first, points >= due.at, !bones.contains(where: { !$0.passed }) {
            if let place = placeBone(due.style, with: option, benny: benny) {
                commit(option, place.planned, shift: place.shift)
                launchBone(in: place.lane, style: due.style, clearance: place.clearance)
                bonesDue.removeFirst()
                boneTries = 0
                return
            }
            boneTries += 1
        }
        commit(option, planned)
    }

    /// The bone on its way, if he can still catch it with what is already
    /// coming: what the next plan should leave him able to do. One he has
    /// already let go by is no reason to hold anything back.
    private func catchableBone(benny: Int) -> BoneWindow? {
        guard let window = boneWindow(), window.end > now else { return nil }
        return SquadronFairness.allows(threats(), benny: benny, now: now, gap: stage.gap,
                                       lanes: lanes.count, catching: window) ? window : nil
    }

    /// Where the next bone goes with this attack, and how much later the
    /// attack is thrown for it: of the lanes and shifts that leave the bone
    /// catchable without a hit and clear of every acorn in its lane by
    /// `Bones.closest`, the one that suits the bone's style best. None if the
    /// style wants another kind of attack, until it has waited
    /// `Bones.patience` attacks for one.
    private func placeBone(_ style: Dials.Bones.Style, with option: Option, benny: Int)
        -> (lane: Int, shift: TimeInterval, planned: [Throw], clearance: TimeInterval)? {
        let relaxed = boneTries >= Dials.Bones.patience
        let volley = option.name.hasPrefix("three at once") || option.name.hasPrefix("two slow")
        if !relaxed {
            if style == .beforeVolley && !volley { return nil }
            if style == .ahead && option.shots.count != 1 { return nil }
            // Two lanes over is only there from the top or bottom lane, so
            // it waits for him to be in one.
            if style == .twoOver && !lanes.indices.contains(where: { abs($0 - benny) == 2 }) { return nil }
        }
        let placing: Dials.Bones.Style? = relaxed ? nil : style
        let shotLanes = Set(option.shots.map(\.lane))
        let shifts: [TimeInterval] = style == .free ? [0] : Dials.Bones.shifts
        var best: (score: Double, lane: Int, shift: TimeInterval, planned: [Throw], clearance: TimeInterval)?
        for shift in shifts {
            let planned = throwsFor(option, shift: shift)
            guard squirrelsAreFree(for: planned) else { continue }
            let everything = threats() + dangers(of: planned)
            for lane in lanes.indices {
                if placing == .twoOver && abs(lane - benny) != 2 { continue }
                let window = boneWindow(lane: lane, launch: now)
                let inLane = everything.filter { $0.lane == lane }
                let clearance = inLane.map { Self.distance(window, $0) }.min() ?? .infinity
                guard clearance >= Dials.Bones.closest else { continue }
                guard SquadronFairness.allows(everything, benny: benny, now: now, gap: stage.gap,
                                              lanes: lanes.count, catching: window) else { continue }
                let clear = min(clearance, 3)
                var score: Double
                switch placing {
                case .free?:
                    score = -clear + (lane == benny ? 0.5 : 0)
                case .ahead?:
                    let behind = inLane.filter { $0.start >= window.end }.map { $0.start - window.end }.min()
                    score = (behind.map { abs($0 - Dials.Bones.aim(.ahead)) } ?? 9)
                        + (shotLanes.contains(lane) ? 0 : 10)
                case .twoOver?:
                    // The two swipes are what makes it hard, so it goes in the
                    // far lane however empty that is: thrown as soon as it can
                    // be, and a third of a second clear of any acorn there.
                    // Scored against the aim like the others, it landed in his
                    // own lane nearly two times in three, where an acorn was
                    // to be had at the right distance, and held the attack
                    // back most of a second for it.
                    score = max(Dials.Bones.aim(.twoOver) - clearance, 0) + shift * 0.1
                case .beside?:
                    score = abs(clear - Dials.Bones.aim(.beside)) + (shotLanes.contains(lane) ? 0 : 1)
                case .beforeVolley?:
                    score = abs(clear - Dials.Bones.aim(.beforeVolley))
                case nil:
                    score = abs(clear - Dials.Bones.aim(.beside))
                }
                score += Double.random(in: 0..<0.01)
                if best.map({ score < $0.score }) ?? true {
                    best = (score, lane, shift, planned, clearance)
                }
            }
        }
        guard let best else { return nil }
        return (best.lane, best.shift, best.planned, best.clearance)
    }

    /// How far apart in time a bone and an acorn pass him: nought if they
    /// overlap.
    private static func distance(_ window: BoneWindow, _ threat: Threat) -> TimeInterval {
        if threat.start >= window.end { return threat.start - window.end }
        if threat.end <= window.start { return window.start - threat.end }
        return 0
    }

    /// When a bone coming in along `lane` from `launch` is over Benny: from
    /// its catching disc reaching the front of his outline to clearing the
    /// back, less a little at each end, so that being in its lane at any
    /// moment of it is sure to catch it.
    private func boneWindow(lane: Int, launch: TimeInterval) -> BoneWindow {
        let toFront = Dials.Bones.enterX - (bennyFront + Dials.Bones.catchRadius)
        let toBack = Dials.Bones.enterX - (bennyBack - Dials.Bones.catchRadius)
        return BoneWindow(lane: lane, tell: launch,
                          start: launch + TimeInterval(toFront / Dials.Bones.speed) + Self.boneSlack,
                          end: launch + TimeInterval(toBack / Dials.Bones.speed) - Self.boneSlack)
    }

    private static let boneSlack: TimeInterval = 0.06

    private func launchBone(in lane: Int, style: Dials.Bones.Style, clearance: TimeInterval) {
        bonesLaunched += 1
        let node = Self.makeBone()
        node.position = CGPoint(x: Dials.Bones.enterX, y: lanes[lane])
        // Under the acorns, which pass straight through it.
        node.zPosition = 1
        addChild(node)
        bones.append(Bone(node: node, lane: lane, launch: now))
        let window = boneWindow(lane: lane, launch: now)
        let near = clearance.isFinite ? String(format: "%.2f s from an acorn", clearance) : "nothing near it"
        note?("bone \(bonesLaunched) (\(style)), lane \(lane), over him in "
              + String(format: "%.1f s", window.start - now) + ", \(near)")
    }

    /// A caught bone: the parachute sails up and away as the bone goes, and
    /// the points rise off it.
    private func pop(_ bone: Bone) {
        let node = bone.node
        node.run(.sequence([
            .group([
                .moveBy(x: 0, y: 46, duration: 0.45),
                .scale(to: 1.25, duration: 0.45),
                .fadeOut(withDuration: 0.45),
            ]),
            .removeFromParent(),
        ]))
        let label = SKLabelNode(fontNamed: "AvenirNextCondensed-Heavy")
        label.text = "+\(Dials.Bones.worth)"
        label.fontSize = 26
        label.fontColor = GameScene.Palette.ink
        label.verticalAlignmentMode = .center
        label.position = CGPoint(x: node.position.x, y: node.position.y + 18)
        label.zPosition = 4
        addChild(label)
        label.run(.sequence([
            .group([
                .moveBy(x: 0, y: 40, duration: 0.7),
                .sequence([.wait(forDuration: 0.35), .fadeOut(withDuration: 0.35)]),
            ]),
            .removeFromParent(),
        ]))
    }

    /// A bone under a parachute, in plain shapes until its art arrives: a red
    /// canopy with a white panel, three strings, and the bone, swinging gently
    /// from the canopy. The node's own point is the bone at rest, which is
    /// what catching goes by.
    private static func makeBone() -> SKNode {
        let node = SKNode()
        node.name = "bone"
        let hang: CGFloat = 28

        // Everything hangs from the canopy, so the swing turns about it.
        let swing = SKNode()
        swing.position = CGPoint(x: 0, y: hang)
        node.addChild(swing)

        let dome = CGMutablePath()
        dome.move(to: CGPoint(x: -22, y: 0))
        dome.addQuadCurve(to: CGPoint(x: 22, y: 0), control: CGPoint(x: 0, y: 34))
        dome.addQuadCurve(to: CGPoint(x: -22, y: 0), control: CGPoint(x: 0, y: 7))
        dome.closeSubpath()
        let canopy = SKShapeNode(path: dome)
        canopy.fillColor = SKColor(red: 0.88, green: 0.27, blue: 0.22, alpha: 1)
        canopy.strokeColor = SKColor(red: 0.55, green: 0.12, blue: 0.10, alpha: 1)
        canopy.lineWidth = 1.5
        swing.addChild(canopy)

        let stripe = CGMutablePath()
        stripe.move(to: CGPoint(x: -7, y: 3.2))
        stripe.addQuadCurve(to: CGPoint(x: 7, y: 3.2), control: CGPoint(x: 0, y: 30.8))
        stripe.addQuadCurve(to: CGPoint(x: -7, y: 3.2), control: CGPoint(x: 0, y: 6))
        stripe.closeSubpath()
        let panel = SKShapeNode(path: stripe)
        panel.fillColor = .white
        panel.strokeColor = .clear
        swing.addChild(panel)

        let strings = CGMutablePath()
        let tops = [CGPoint(x: -19, y: 1.5), CGPoint(x: 0, y: 3.5), CGPoint(x: 19, y: 1.5)]
        let ends = [CGPoint(x: -8, y: 3 - hang), CGPoint(x: 0, y: 3 - hang), CGPoint(x: 8, y: 3 - hang)]
        for (top, end) in zip(tops, ends) {
            strings.move(to: top)
            strings.addLine(to: end)
        }
        let lines = SKShapeNode(path: strings)
        lines.strokeColor = SKColor(white: 0.25, alpha: 0.8)
        lines.lineWidth = 1
        swing.addChild(lines)

        // The bone: a shaft and four knobs, drawn twice — a slightly larger
        // set in the outline colour under the white one — so the parts read
        // as one shape with one outline.
        let bone = SKNode()
        bone.position = CGPoint(x: 0, y: -hang)
        let outline = SKColor(red: 0.62, green: 0.48, blue: 0.33, alpha: 1)
        let fill = SKColor(red: 1.0, green: 0.97, blue: 0.91, alpha: 1)
        for (grow, colour) in [(CGFloat(1.5), outline), (CGFloat(0), fill)] {
            let shaft = SKShapeNode(rectOf: CGSize(width: 22 + 2 * grow, height: 7 + 2 * grow),
                                    cornerRadius: 3.5 + grow)
            shaft.fillColor = colour
            shaft.strokeColor = .clear
            bone.addChild(shaft)
            for x: CGFloat in [-11, 11] {
                for y: CGFloat in [-3.6, 3.6] {
                    let knob = SKShapeNode(circleOfRadius: 5 + grow)
                    knob.position = CGPoint(x: x, y: y)
                    knob.fillColor = colour
                    knob.strokeColor = .clear
                    bone.addChild(knob)
                }
            }
        }
        swing.addChild(bone)

        let tilt: CGFloat = 0.14
        let there = SKAction.rotate(toAngle: tilt, duration: 0.7, shortestUnitArc: true)
        there.timingMode = .easeInEaseOut
        let back = SKAction.rotate(toAngle: -tilt, duration: 0.7, shortestUnitArc: true)
        back.timingMode = .easeInEaseOut
        swing.zRotation = -tilt
        swing.run(.repeatForever(.sequence([there, back])))
        return node
    }

    // MARK: - Squirrels and acorns

    private func addSquirrel(in lane: Int, arrivingAfter delay: TimeInterval) {
        let squirrel = Squirrel(lane: lane, coat: squirrels.count % Squirrel.coats.count,
                                at: CGPoint(x: Dials.enterFromX, y: lanes[lane]))
        squirrels.append(squirrel)
        addChild(squirrel.node)
        squirrel.glide(to: CGPoint(x: Dials.perchX, y: lanes[lane]), from: now + delay,
                       over: Dials.entry, arc: 0, easeOut: true)
        // It can't be given a throw until it is on its perch.
        squirrel.busyUntil = now + delay + Dials.entry
        note?("squirrel \(squirrels.count) coming in, lane \(lane)")
    }

    /// Sends a squirrel to another lane at `start`, swinging out behind the
    /// others on the way unless told otherwise.
    private func hop(_ squirrel: Squirrel, to lane: Int, at start: TimeInterval,
                     arc: CGFloat = Dials.hopArc) {
        squirrel.lane = lane
        squirrel.glide(to: CGPoint(x: Dials.perchX, y: lanes[lane]), from: start,
                       over: Dials.hop, arc: arc, easeOut: false)
    }

    /// The acorn leaves along its lane, exactly at the lane's height, and the
    /// squirrel kicks back.
    private func fire(_ t: Throw) {
        thrown += 1
        note?("throw \(thrown), lane \(t.lane)")
        squirrels[t.squirrel].kick()

        let acorn = Self.makeAcorn(marked: t.marked)
        acorn.position = CGPoint(x: Self.muzzleX, y: lanes[t.lane])
        acorn.zPosition = 2
        addChild(acorn)
        acorns.append(Acorn(node: acorn, lane: t.lane, speed: t.speed, tell: t.tell, fire: t.fire,
                            attack: t.attack))

        let puff = SKShapeNode(circleOfRadius: 7)
        puff.fillColor = .white
        puff.strokeColor = .clear
        puff.alpha = 0.85
        puff.position = acorn.position
        puff.zPosition = 3
        addChild(puff)
        puff.run(.sequence([
            .group([.scale(to: 2.2, duration: 0.25), .fadeOut(withDuration: 0.25)]),
            .removeFromParent(),
        ]))
    }

    /// An acorn: a nut, a cap and a stem, turning over as it flies. The
    /// marked one of three at once, whose lane opens first, trails a streak,
    /// which doesn't turn.
    private static func makeAcorn(marked: Bool) -> SKNode {
        let acorn = SKNode()
        acorn.name = "acorn"
        if marked {
            let layers: [(length: CGFloat, alpha: CGFloat)] = [(48, 0.22), (34, 0.36), (22, 0.55)]
            for layer in layers {
                let streak = SKShapeNode(rectOf: CGSize(width: layer.length, height: 8), cornerRadius: 4)
                streak.fillColor = .white
                streak.strokeColor = .clear
                streak.alpha = layer.alpha
                streak.position = CGPoint(x: layer.length / 2 + 2, y: 0)
                streak.zPosition = -1
                acorn.addChild(streak)
            }
        }
        let nutAndCap = SKNode()
        let outline = SKColor(red: 0.33, green: 0.19, blue: 0.08, alpha: 1)
        let nut = SKShapeNode(ellipseOf: CGSize(width: 14, height: 15))
        nut.fillColor = SKColor(red: 0.66, green: 0.42, blue: 0.20, alpha: 1)
        nut.strokeColor = outline
        nut.lineWidth = 1.5
        nut.position = CGPoint(x: 0, y: -2.5)
        nutAndCap.addChild(nut)
        let cap = SKShapeNode(ellipseOf: CGSize(width: 17, height: 9))
        cap.fillColor = SKColor(red: 0.43, green: 0.28, blue: 0.13, alpha: 1)
        cap.strokeColor = outline
        cap.lineWidth = 1.5
        cap.position = CGPoint(x: 0, y: 4)
        nutAndCap.addChild(cap)
        let stem = SKShapeNode(rectOf: CGSize(width: 3, height: 4), cornerRadius: 1)
        stem.fillColor = outline
        stem.strokeColor = .clear
        stem.position = CGPoint(x: 0, y: 10)
        nutAndCap.addChild(stem)
        nutAndCap.run(.repeatForever(.rotate(byAngle: 2 * .pi, duration: 1 / Double(Dials.acornSpin))))
        acorn.addChild(nutAndCap)
        return acorn
    }
}

// MARK: - A squirrel

/// One squirrel in its saucer, facing left at Benny, in plain shapes.
///
/// Two nodes, the way Benny is two. `node` is where it is, and the squadron
/// moves it — in, and from lane to lane — on its own clock. `saucer`, inside
/// it, is the drawing: it hovers, takes aim and kicks back on actions, and
/// none of that can argue with a hop.
private final class Squirrel {

    static let cannonRest = CGPoint(x: -12, y: 0)
    static let muzzle = CGPoint(x: -24, y: 0)
    private static let hullSize = CGSize(width: 66, height: 18)
    private static let hullCentre = CGPoint(x: 4, y: -7)

    /// Fur, so the three can be told apart: brown, red and grey.
    struct Coat {
        let fur: SKColor
        let light: SKColor
        let dark: SKColor
    }
    static let coats = [
        Coat(fur: SKColor(red: 0.56, green: 0.35, blue: 0.18, alpha: 1),
             light: SKColor(red: 0.72, green: 0.47, blue: 0.26, alpha: 1),
             dark: SKColor(red: 0.33, green: 0.19, blue: 0.08, alpha: 1)),
        Coat(fur: SKColor(red: 0.74, green: 0.33, blue: 0.14, alpha: 1),
             light: SKColor(red: 0.88, green: 0.50, blue: 0.25, alpha: 1),
             dark: SKColor(red: 0.42, green: 0.16, blue: 0.06, alpha: 1)),
        Coat(fur: SKColor(red: 0.52, green: 0.52, blue: 0.55, alpha: 1),
             light: SKColor(red: 0.70, green: 0.70, blue: 0.73, alpha: 1),
             dark: SKColor(red: 0.27, green: 0.27, blue: 0.30, alpha: 1)),
    ]

    let node = SKNode()
    private let saucer = SKNode()
    private let cannon = SKNode()
    private let rim: SKShapeNode

    /// The lane it is in, or heading for: the squadron plans by this.
    var lane: Int
    /// When it is done with its last throw or move, on the squadron's clock.
    var busyUntil: TimeInterval = 0

    private struct Glide {
        let from: CGPoint
        let to: CGPoint
        let start: TimeInterval
        let duration: TimeInterval
        let arc: CGFloat
        let easeOut: Bool
    }
    private var glides: [Glide] = []
    /// Where the last glide ends, so the next one starts from there.
    private var restingPoint: CGPoint

    init(lane: Int, coat index: Int, at point: CGPoint) {
        self.lane = lane
        self.restingPoint = point
        self.rim = Squirrel.makeRim()
        node.position = point
        build(Squirrel.coats[index])

        let hover = SKAction.sequence([
            .moveBy(x: 0, y: 3, duration: 0.5),
            .moveBy(x: 0, y: -3, duration: 0.5),
        ])
        hover.timingMode = .easeInEaseOut
        saucer.run(.repeatForever(hover), withKey: "hover")
    }

    // MARK: Moving

    /// Queues a move to `point`, starting at `start` on the squadron's clock
    /// (it may be later than now). `arc` swings it out to the right and back
    /// on the way, drawn behind the others while it does.
    func glide(to point: CGPoint, from start: TimeInterval, over duration: TimeInterval,
               arc: CGFloat, easeOut: Bool) {
        glides.append(Glide(from: restingPoint, to: point, start: start, duration: duration,
                            arc: arc, easeOut: easeOut))
        restingPoint = point
    }

    /// Puts it where its glides say it is at `time`.
    func glide(at time: TimeInterval) {
        while let first = glides.first, time >= first.start + first.duration {
            node.position = first.to
            node.zPosition = 0
            glides.removeFirst()
        }
        guard let glide = glides.first, time >= glide.start else { return }
        let u = CGFloat((time - glide.start) / glide.duration)
        let eased: CGFloat
        if glide.easeOut {
            eased = 1 - (1 - u) * (1 - u)
        } else if u < 0.5 {
            eased = 2 * u * u
        } else {
            eased = 1 - 2 * (1 - u) * (1 - u)
        }
        let swing: CGFloat = glide.arc * sin(CGFloat.pi * u)
        let x: CGFloat = glide.from.x + (glide.to.x - glide.from.x) * eased + swing
        let y: CGFloat = glide.from.y + (glide.to.y - glide.from.y) * eased
        node.position = CGPoint(x: x, y: y)
        node.zPosition = glide.arc > 0 ? -1 : 0
    }

    // MARK: Throwing

    /// The hull's edge, lit for the tell: orange, and for the marked one of
    /// three at once, whose lane opens first, a thicker, brighter yellow with
    /// more glow, so it can be picked out before it fires. A paler white-hot
    /// was too close to the sky to read at a glance (simulator, Dec 2026).
    private static let rimColour = SKColor(red: 1, green: 0.55, blue: 0.1, alpha: 1)
    private static let markedRimColour = SKColor(red: 1, green: 0.93, blue: 0.3, alpha: 1)

    /// The tell. The cannon draws back, the saucer tips up to aim with its rim
    /// lit, and it shivers just before it fires.
    func windUp(over duration: TimeInterval, marked: Bool = false) {
        let draw = SKAction.moveTo(x: Self.cannonRest.x + 6, duration: duration * 0.8)
        draw.timingMode = .easeIn
        cannon.run(draw, withKey: "aim")

        let tip = SKAction.rotate(toAngle: 0.12, duration: duration * 0.5, shortestUnitArc: true)
        tip.timingMode = .easeOut
        let shiver = SKAction.sequence([
            .rotate(byAngle: 0.05, duration: 0.03),
            .rotate(byAngle: -0.1, duration: 0.06),
            .rotate(byAngle: 0.05, duration: 0.03),
        ])
        saucer.run(.sequence([
            tip,
            .wait(forDuration: max(duration * 0.5 - 0.12, 0)),
            shiver,
        ]), withKey: "aim")

        rim.removeAllActions()
        rim.strokeColor = marked ? Self.markedRimColour : Self.rimColour
        rim.lineWidth = marked ? 6 : 4
        rim.glowWidth = marked ? 7 : 3
        rim.run(.sequence([
            .fadeAlpha(to: 1, duration: duration * 0.3),
            .repeatForever(.sequence([
                .fadeAlpha(to: 0.45, duration: 0.08),
                .fadeAlpha(to: 1, duration: 0.08),
            ])),
        ]))
    }

    /// The kick as the acorn leaves: the cannon slams home, the saucer jolts
    /// back and levels, and the rim goes out.
    func kick() {
        cannon.run(.moveTo(x: Self.cannonRest.x, duration: 0.05), withKey: "aim")
        saucer.run(.sequence([
            .group([
                .rotate(toAngle: 0, duration: 0.12, shortestUnitArc: true),
                .moveBy(x: 7, y: 0, duration: 0.06),
            ]),
            .moveBy(x: -7, y: 0, duration: 0.2),
        ]), withKey: "aim")
        rim.removeAllActions()
        rim.run(.fadeOut(withDuration: 0.15))
    }

    // MARK: Drawing (placeholder)

    /// Tail, body and head behind the saucer's hull, the cannon in front. The
    /// origin is the height the acorns leave at.
    private func build(_ coat: Coat) {
        let tail = SKShapeNode(ellipseOf: CGSize(width: 16, height: 32))
        tail.fillColor = coat.light
        tail.strokeColor = coat.dark
        tail.lineWidth = 2
        tail.position = CGPoint(x: 24, y: 18)
        tail.zRotation = -0.3
        tail.zPosition = 0
        saucer.addChild(tail)

        let body = SKShapeNode(ellipseOf: CGSize(width: 20, height: 24))
        body.fillColor = coat.fur
        body.strokeColor = coat.dark
        body.lineWidth = 2
        body.position = CGPoint(x: 8, y: 10)
        body.zPosition = 1
        saucer.addChild(body)

        let ear = SKShapeNode(path: { () -> CGPath in
            let path = CGMutablePath()
            path.move(to: CGPoint(x: -4, y: 0))
            path.addLine(to: CGPoint(x: 1, y: 11))
            path.addLine(to: CGPoint(x: 5, y: 0))
            path.closeSubpath()
            return path
        }())
        ear.fillColor = coat.fur
        ear.strokeColor = coat.dark
        ear.lineWidth = 2
        ear.position = CGPoint(x: 3, y: 31)
        ear.zPosition = 2
        saucer.addChild(ear)

        let head = SKShapeNode(circleOfRadius: 10)
        head.fillColor = coat.fur
        head.strokeColor = coat.dark
        head.lineWidth = 2
        head.position = CGPoint(x: 0, y: 26)
        head.zPosition = 3
        saucer.addChild(head)

        let eye = SKShapeNode(circleOfRadius: 3)
        eye.fillColor = .white
        eye.strokeColor = .clear
        eye.position = CGPoint(x: -4, y: 28)
        eye.zPosition = 4
        saucer.addChild(eye)

        let pupil = SKShapeNode(circleOfRadius: 1.6)
        pupil.fillColor = .black
        pupil.strokeColor = .clear
        pupil.position = CGPoint(x: -5, y: 28)
        pupil.zPosition = 5
        saucer.addChild(pupil)

        let nose = SKShapeNode(circleOfRadius: 1.8)
        nose.fillColor = coat.dark
        nose.strokeColor = .clear
        nose.position = CGPoint(x: -10, y: 24)
        nose.zPosition = 4
        saucer.addChild(nose)

        let hull = SKShapeNode(ellipseOf: Self.hullSize)
        hull.fillColor = SKColor(red: 0.73, green: 0.76, blue: 0.80, alpha: 1)
        hull.strokeColor = SKColor(red: 0.36, green: 0.40, blue: 0.45, alpha: 1)
        hull.lineWidth = 2
        hull.position = Self.hullCentre
        hull.zPosition = 6
        saucer.addChild(hull)

        rim.position = Self.hullCentre
        rim.zPosition = 7
        saucer.addChild(rim)

        let gunmetal = SKColor(red: 0.24, green: 0.26, blue: 0.29, alpha: 1)
        let barrel = SKShapeNode(rectOf: CGSize(width: 24, height: 9), cornerRadius: 3)
        barrel.fillColor = gunmetal
        barrel.strokeColor = .black
        barrel.lineWidth = 1
        barrel.position = CGPoint(x: -12, y: 0)
        cannon.addChild(barrel)
        let mouth = SKShapeNode(rectOf: CGSize(width: 4, height: 13), cornerRadius: 1.5)
        mouth.fillColor = gunmetal
        mouth.strokeColor = .black
        mouth.lineWidth = 1
        mouth.position = Self.muzzle
        cannon.addChild(mouth)
        cannon.position = Self.cannonRest
        cannon.zPosition = 8
        saucer.addChild(cannon)

        node.addChild(saucer)
    }

    /// The hull's edge, lit for the tell. Out until then.
    private static func makeRim() -> SKShapeNode {
        let rim = SKShapeNode(ellipseOf: hullSize)
        rim.fillColor = .clear
        rim.strokeColor = rimColour
        rim.lineWidth = 4
        rim.glowWidth = 3
        rim.alpha = 0
        return rim
    }
}

// MARK: - Fairness

/// Whether a person can get through a set of threats, starting in lane
/// `benny` now: the check every plan passes before the squadron commits to it.
///
/// It walks the next few seconds a sixtieth at a time, keeping track of the
/// lanes he could be in. He can always stay put if his lane is clear, and can
/// move a lane at a time, taking `Squadron.laneMove`, if both lanes are clear
/// together for the stage's gap window around the move — so he is never asked
/// to thread a needle. A lane's own gaps shorter than that are closed up for
/// the same reason. He can't start moving for anything new until a reaction
/// after its tell, unless something already coming makes him. And a two-lane
/// escape gets the board's second of warning. If none of the lanes he could be
/// in survives, the plan is unfair. All three lanes in his way at the same
/// moment is the simplest way that happens; three at once at three speeds
/// passes only when the speeds leave him a way through.
///
/// Given a bone (`catching`), it asks for more: a way through that is in the
/// bone's lane at some moment while the bone is over him. That is how a bone
/// is placed — only where it can be caught without a hit — and how a plan
/// made while one is on its way leaves it catchable.
///
/// Mirrors the model it was tuned with, in which a bot with a person's
/// reaction time got through every stage of the run.
enum SquadronFairness {

    private typealias Dials = GameScene.Squadron

    static func allows(_ threats: [SquirrelSquadron.Threat], benny: Int, now: TimeInterval,
                       gap requested: TimeInterval, lanes: Int,
                       catching bone: SquirrelSquadron.BoneWindow? = nil) -> Bool {
        guard (0..<lanes).contains(benny), !threats.isEmpty || bone != nil else { return true }
        let gap = max(requested, Dials.shortestGap)
        let margin = 0.02
        let step = 1.0 / 60

        // Each lane's dangers, merged, with holes shorter than the gap closed.
        var busy: [[(start: TimeInterval, end: TimeInterval)]] = []
        for lane in 0..<lanes {
            var merged: [(start: TimeInterval, end: TimeInterval)] = []
            for t in threats.filter({ $0.lane == lane }).sorted(by: { $0.start < $1.start }) {
                if let last = merged.last, t.start - last.end < gap {
                    merged[merged.count - 1].end = max(last.end, t.end)
                } else {
                    merged.append((t.start, t.end))
                }
            }
            busy.append(merged)
        }

        let last = max(threats.map(\.end).max() ?? now, bone?.end ?? now) + 0.1
        let n = Int(((last - now) / step).rounded(.up)) + 1
        let k = Int((Dials.laneMove / step).rounded())
        let leave = Int((0.03 / step).rounded())
        let half = Int((gap / 2 / step).rounded())
        let total = n + k + half + 2

        // Busy, a step at a time, and counts of busy steps so far, so "is
        // anything busy between here and there" is a subtraction.
        var busyBefore: [[Int]] = []
        for lane in 0..<lanes {
            var marks = [Bool](repeating: false, count: total)
            for span in busy[lane] {
                let from = max(0, Int(((span.start - margin - now) / step).rounded(.up)))
                let to = min(total - 1, Int(((span.end + margin - now) / step).rounded(.down)))
                if from <= to {
                    for i in from...to { marks[i] = true }
                }
            }
            var counts = [Int](repeating: 0, count: total + 1)
            for i in 0..<total { counts[i + 1] = counts[i] + (marks[i] ? 1 : 0) }
            busyBefore.append(counts)
        }
        func isBusy(_ lane: Int, _ i: Int) -> Bool {
            guard i >= 0, i < total else { return false }
            return busyBefore[lane][i + 1] - busyBefore[lane][i] > 0
        }
        func anyBusy(_ lane: Int, from a: Int, through b: Int) -> Bool {
            let lo = max(0, a), hi = min(total - 1, b)
            guard lo <= hi else { return false }
            return busyBefore[lane][hi + 1] - busyBefore[lane][lo] > 0
        }

        // He can't move for what is new until a reaction after its tell,
        // unless his own lane won't let him wait that long.
        let fresh = threats.filter(\.new)
        let react = (fresh.map(\.tell).min() ?? now) + Dials.reaction
        var freeze = max(0, Int(((react - now) / step).rounded(.up)))
        if anyBusy(benny, from: 0, through: min(freeze, n) - 1) {
            freeze = 0
        }

        // A two-lane escape gets a second's warning.
        for t in fresh where t.lane == benny {
            let near = [benny - 1, benny + 1].filter { (0..<lanes).contains($0) }
            let escapes = near.filter { lane in
                !busy[lane].contains { $0.start - margin <= t.end && t.start <= $0.end + margin }
            }
            if escapes.isEmpty && t.start - t.tell < Dials.twoLaneWarning {
                return false
            }
        }

        // The steps the bone is over him, if there is one to catch.
        var catchFrom = 1, catchTo = 0
        if let bone {
            catchFrom = max(0, Int(((bone.start - now) / step).rounded(.up)))
            catchTo = Int(((bone.end - now) / step).rounded(.down))
        }
        func catches(_ lane: Int, _ i: Int) -> Bool {
            lane == bone?.lane && i >= catchFrom && i <= catchTo
        }

        if isBusy(benny, 0) { return false }
        // Where he could be, a step at a time, before ([0]) and after ([1])
        // catching the bone. With no bone to catch he starts out after.
        var reach = [[[Bool]]](repeating: [[Bool]](repeating: [false, false], count: lanes), count: n + k + 1)
        reach[0][benny][bone == nil || catches(benny, 0) ? 1 : 0] = true
        for i in 0..<n {
            for lane in 0..<lanes {
                for got in 0..<2 where reach[i][lane][got] {
                    if !isBusy(lane, i + 1) {
                        reach[i + 1][lane][got == 1 || catches(lane, i + 1) ? 1 : 0] = true
                    }
                    if i < freeze { continue }
                    for to in [lane - 1, lane + 1] where (0..<lanes).contains(to) {
                        let bothClear = !anyBusy(lane, from: i - half, through: i + half)
                            && !anyBusy(to, from: i - half, through: i + half)
                        if bothClear && !anyBusy(to, from: i + leave + 1, through: i + k) {
                            reach[i + k][to][got == 1 || catches(to, i + k) ? 1 : 0] = true
                        }
                    }
                }
            }
        }
        return reach[(n - 1)...].contains { row in row.contains { $0[1] } }
    }
}

#if DEBUG
// MARK: - The test bot's planning

/// How the debug build's AutoDodge picks its lane: like a careful player, from
/// what it has seen. It works out, a sixtieth at a time, which lanes it could
/// still get through from — moving takes `laneChange`, and he is clear of the
/// lane he leaves a few frames in, and in reach of the next a few frames
/// before he gets there, as his eased move has it — and then stays put while
/// staying is safe a look ahead, or moves to a neighbour it can get through
/// from, the one whose next acorn is furthest off. Lazy on purpose: the
/// fairness check plans for a player who stays put until he has seen a throw.
///
/// Given a bone it has seen, it goes for it whenever there is a way to catch
/// it and still get through, by the same reckoning: staying put while that
/// way starts with staying, otherwise moving to the neighbour it starts with.
enum SquadronBot {

    static func nextLane(from here: Int, threats known: [SquirrelSquadron.Threat], now: TimeInterval,
                         lanes: Int, laneChange: TimeInterval,
                         bone: SquirrelSquadron.BoneWindow? = nil) -> Int? {
        guard (0..<lanes).contains(here), !known.isEmpty || bone != nil else { return nil }
        let step = 1.0 / 60
        let margin = 0.03
        // A move, plus the frame or two before the next one can start: the
        // bot only acts once the last move has finished, and two moves chained
        // at the last possible moment got caught that way (Dec 2026). Still
        // quicker than the fairness check's person (`Squadron.laneMove`), so
        // whatever it lets through can still be dodged.
        let move = Int((laneChange / step).rounded(.up)) + 2
        let leave = 3, enter = 2, look = 4
        let horizon = max(known.map(\.end).max() ?? now, bone?.end ?? now) + 0.2
        let n = Int(((horizon - now) / step).rounded(.up)) + move + 2

        var busy = [[Bool]](repeating: [Bool](repeating: false, count: n), count: lanes)
        for t in known where (0..<lanes).contains(t.lane) {
            let a = max(0, Int(((t.start - margin - now) / step).rounded(.down)))
            let b = min(n - 1, Int(((t.end + margin - now) / step).rounded(.up)))
            if a <= b {
                for i in a...b { busy[t.lane][i] = true }
            }
        }
        func clear(_ lane: Int, _ a: Int, _ b: Int) -> Bool {
            let lo = max(0, a), hi = min(n - 1, b)
            guard lo <= hi else { return true }
            for i in lo...hi where busy[lane][i] { return false }
            return true
        }

        // safe[i][lane]: in this lane at this step, he can still get through.
        var safe = [[Bool]](repeating: [Bool](repeating: false, count: lanes), count: n)
        for lane in 0..<lanes {
            safe[n - 1][lane] = !busy[lane][n - 1]
        }
        for i in stride(from: n - 2, through: 0, by: -1) {
            for lane in 0..<lanes where !busy[lane][i] {
                if safe[i + 1][lane] {
                    safe[i][lane] = true
                    continue
                }
                for to in [lane - 1, lane + 1] where (0..<lanes).contains(to) && i + move < n {
                    if clear(lane, i, i + leave), clear(to, i + enter, i + move), safe[i + move][to] {
                        safe[i][lane] = true
                        break
                    }
                }
            }
        }

        // want[i][lane]: in this lane at this step, he can still catch the
        // bone and get through.
        if let bone {
            let from = max(0, Int(((bone.start - now) / step).rounded(.up)))
            let to = min(n - 1, Int(((bone.end - now) / step).rounded(.down)))
            var want = [[Bool]](repeating: [Bool](repeating: false, count: lanes), count: n)
            for i in stride(from: n - 1, through: 0, by: -1) {
                for lane in 0..<lanes where !busy[lane][i] {
                    if lane == bone.lane && i >= from && i <= to && safe[i][lane] {
                        want[i][lane] = true
                        continue
                    }
                    if i + 1 < n && want[i + 1][lane] {
                        want[i][lane] = true
                        continue
                    }
                    for next in [lane - 1, lane + 1] where (0..<lanes).contains(next) && i + move < n {
                        if clear(lane, i, i + leave), clear(next, i + enter, i + move), want[i + move][next] {
                            want[i][lane] = true
                            break
                        }
                    }
                }
            }
            if want[0][here] {
                if look < n, clear(here, 0, look), want[look][here] { return nil }
                for next in [here - 1, here + 1] where (0..<lanes).contains(next) && move < n {
                    if clear(here, 0, leave), clear(next, enter, move), want[move][next] { return next }
                }
            }
        }

        if look < n, clear(here, 0, look), safe[look][here] { return nil }
        var best: Int?
        var bestNext = -1
        for to in [here - 1, here + 1] where (0..<lanes).contains(to) && move < n {
            guard clear(here, 0, leave), clear(to, enter, move), safe[move][to] else { continue }
            let next = (0..<n).first { busy[to][$0] } ?? n
            if next > bestNext {
                best = to
                bestNext = next
            }
        }
        return best
    }
}
#endif
