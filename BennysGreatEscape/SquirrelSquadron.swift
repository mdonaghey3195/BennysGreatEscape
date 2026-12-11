//
//  SquirrelSquadron.swift
//  Benny's Great Escape
//
//  Phase two's attackers: squirrels in cannon saucers, firing acorns along the
//  lanes at Benny. One to start, a second at 20 acorns and a third at 35, with
//  the throws coming closer together and, from 50, in patterns: the planning
//  board's run, stage by stage (`GameScene.Squadron.stages`).
//
//  It is a conductor as much as a squadron. A beat at a time it decides who
//  throws where, and it checks every plan is one a person could get through
//  before it commits to it (`SquadronFairness`). The squirrels are drawn with
//  plain shapes until their art arrives.
//
//  The scene steps it each frame (`step`), asks whether an acorn is touching
//  Benny (`acorn(touching:)`), and hears from it when one has got past him
//  (`onDodged`).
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

    /// The heights the acorns fly along, bottom lane first: through the middle
    /// of Benny's outline in each lane.
    private let lanes: [CGFloat]

    /// The front and back of Benny's outline, which an acorn has to cross.
    private let bennyFront: CGFloat
    private let bennyBack: CGFloat

    /// The lane Benny is in, or on his way to.
    private let bennyLane: () -> Int?

    /// Once for each acorn that gets all the way past Benny.
    var onDodged: (() -> Void)?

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
    private var thrown: Int
    private var stage: Dials.Stage
    private var nextDecision: TimeInterval = .infinity
    private var holderTurn = true
    private var holderThrows = 0

    /// Where every acorn leaves from: the muzzle of a cannon at rest on a
    /// squirrel on its perch. The cannon's aim and kick are only drawing.
    private static let muzzleX = Dials.perchX + Squirrel.cannonRest.x + Squirrel.muzzle.x

    /// A throw decided on: who, along which lane, when the wind-up starts and
    /// when the acorn leaves.
    private struct Throw {
        let lane: Int
        let squirrel: Int
        let tell: TimeInterval
        let fire: TimeInterval
        let speed: CGFloat
        var told = false
    }

    private struct Acorn {
        let node: SKNode
        let lane: Int
        let speed: CGFloat
        let tell: TimeInterval
        let fire: TimeInterval
        var passed = false
    }

    /// `acorn` is where the run starts counting from: 0, or later for a debug
    /// start (`-SquadronFrom`).
    init(lanes: [CGFloat], bennyFront: CGFloat, bennyBack: CGFloat, startingAt acorn: Int,
         bennyLane: @escaping () -> Int?) {
        self.lanes = lanes
        self.bennyFront = bennyFront
        self.bennyBack = bennyBack
        self.bennyLane = bennyLane
        self.thrown = acorn
        self.stage = Dials.stage(at: acorn)
        super.init()
        name = "squadron"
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
        note?("\(stage.plan.rawValue), from acorn \(thrown)")
    }

    // MARK: - The clock

    /// One frame: squirrels glide, wind-ups begin, acorns leave and fly, and
    /// when the beat comes round the next throw is decided.
    func step(_ elapsed: TimeInterval) {
        now += elapsed
        for squirrel in squirrels {
            squirrel.glide(at: now)
        }

        for i in pending.indices where !pending[i].told && now >= pending[i].tell {
            pending[i].told = true
            let t = pending[i]
            squirrels[t.squirrel].windUp(over: t.fire - t.tell)
            note?("wind-up, lane \(t.lane)")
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
                onDodged?()
            }
            if acorn.node.position.x < -2 * Dials.acornRadius {
                acorn.node.removeFromParent()
            } else {
                kept.append(acorn)
            }
        }
        acorns = kept

        if now >= nextDecision {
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

    // MARK: - Deciding

    /// What a decision can come to: throws, by which squirrel along which lane
    /// how long after the first wind-up; squirrels sent to other lanes
    /// without throwing; and when the next decision is, if not a beat after
    /// the last wind-up.
    private struct Option {
        let name: String
        var shots: [(lane: Int, squirrel: Int, after: TimeInterval)] = []
        var moves: [(squirrel: Int, lane: Int)] = []
        var pause: TimeInterval?
    }

    /// The next throw, or a squirrel joining. The stage's plan offers its
    /// options, likeliest first and gentlest last; the first that the
    /// squirrels are free for and that is fair is the one.
    private func decide() {
        let next = Dials.stage(at: thrown)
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
            note?("\(stage.plan.rawValue), from acorn \(thrown)")
            nextDecision = now + Dials.entry + Dials.breather
            return
        }
        if next.fromAcorn != stage.fromAcorn {
            stage = next
            note?("\(stage.plan.rawValue), from acorn \(thrown)")
        }

        let benny = bennyLane() ?? 1
        let lead = Dials.hop + Dials.settle
        for option in options(benny: benny) {
            let planned = option.shots.map { t -> Throw in
                let tell = now + lead + t.after
                return Throw(lane: t.lane, squirrel: t.squirrel, tell: tell,
                             fire: tell + stage.windUp, speed: stage.acornSpeed)
            }
            guard squirrelsAreFree(for: planned) else { continue }
            if planned.isEmpty {
                commit(option, planned)
                return
            }
            let fresh = planned.map { t -> Threat in
                let span = danger(fire: t.fire, speed: t.speed)
                return Threat(lane: t.lane, tell: t.tell, start: span.start, end: span.end, new: true)
            }
            if SquadronFairness.allows(threats() + fresh, benny: benny, now: now, gap: stage.gap,
                                       lanes: lanes.count) {
                commit(option, planned)
                return
            }
            note?("not fair: \(option.name)")
        }
        nextDecision = now + 0.25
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

    private func commit(_ option: Option, _ planned: [Throw]) {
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
        nextDecision = now + span + (option.pause ?? stage.beat)
        note?(option.name)
    }

    /// The options a stage's plan offers, likeliest first.
    private func options(benny: Int) -> [Option] {
        let all = Array(lanes.indices)
        let others = all.filter { $0 != benny }
        switch stage.plan {
        case .hopsAtRandom:
            let squirrel = squirrels[0]
            let lane = all.filter { $0 != squirrel.lane }.randomElement() ?? squirrel.lane
            return [Option(name: "hop to \(lane)", shots: [(lane, 0, 0)])]

        case .followsBenny:
            return [Option(name: "after Benny, \(benny)", shots: [(benny, 0, 0)])]

        case .holdAndHop:
            let holder = 0, hopper = 1
            let hold = squirrels[holder].lane
            if holderTurn {
                holderTurn = false
                holderThrows += 1
                return [Option(name: "hold \(hold)", shots: [(hold, holder, 0)])]
            }
            holderTurn = true
            let targets = all.filter { $0 != hold }
            let lane = benny != hold && Bool.random() ? benny : (targets.randomElement() ?? benny)
            let name = squirrels[hopper].lane == lane ? "hopper stays, \(lane)" : "hop to \(lane)"
            var option = Option(name: name, shots: [(lane, hopper, 0)])
            if holderThrows % 4 == 0, let spare = all.first(where: { $0 != hold && $0 != lane }) {
                // Every fourth turn the holder moves on, to the lane the
                // hopper isn't going to.
                option.moves = [(holder, spare)]
            }
            return [option]

        case .takingTurns:
            var pool = [benny, benny] + others
            pool.shuffle()
            var seen = Set<Int>()
            var out: [Option] = []
            for lane in pool where seen.insert(lane).inserted {
                if let squirrel = squirrelIndex(in: lane) {
                    out.append(Option(name: "turn, \(lane)", shots: [(lane, squirrel, 0)]))
                }
            }
            return out

        case .drills:
            return drills(benny: benny, others: others)
        }
    }

    /// The last stage's patterns: one picked at random, then the fallbacks —
    /// a pair leaving each other lane open, and singles.
    ///
    /// Stairs and switchbacks are spaced so the window between one acorn
    /// clearing Benny and the next arriving is the stage's gap, with room.
    private func drills(benny: Int, others: [Int]) -> [Option] {
        guard let squirrelFor = laneMap() else { return [] }
        let over = danger(fire: 0, speed: stage.acornSpeed)
        let step = stage.gap + (over.end - over.start) + 0.1
        let all = Array(lanes.indices)

        func pair(leaving spare: Int) -> Option {
            Option(name: "pair, \(spare) open",
                   shots: all.filter { $0 != spare }.map { (lane: $0, squirrel: squirrelFor[$0], after: 0.0) })
        }

        var out: [Option] = []
        let pick = Double.random(in: 0..<1)
        if pick < 0.3, let spare = others.randomElement() {
            out.append(pair(leaving: spare))
        } else if pick < 0.5 {
            let order: [Int] = Bool.random() ? all : Array(all.reversed())
            out.append(Option(name: "stairs \(order.map { String($0) }.joined())",
                              shots: order.enumerated().map { (lane: $0.element, squirrel: squirrelFor[$0.element],
                                                               after: Double($0.offset) * step) }))
        } else if pick < 0.7, let low = all.first, let high = all.last {
            let (a, b) = Bool.random() ? (low, high) : (high, low)
            out.append(Option(name: "switchback \(a)\(b)\(a)",
                              shots: [(a, squirrelFor[a], 0), (b, squirrelFor[b], step), (a, squirrelFor[a], 2 * step)]))
        } else if pick < 0.9 {
            out.append(Option(name: "single, \(benny)", shots: [(benny, squirrelFor[benny], 0)]))
        } else if let a = all.dropLast().randomElement() {
            // Two neighbours swap lanes: no throw, just something to follow.
            let one = squirrelFor[a], two = squirrelFor[a + 1]
            if squirrels[one].busyUntil <= now, squirrels[two].busyUntil <= now {
                out.append(Option(name: "swap \(a) and \(a + 1)", moves: [(one, a + 1), (two, a)],
                                  pause: Dials.hop + Dials.settle + 0.3))
            }
        }
        for spare in others {
            out.append(pair(leaving: spare))
        }
        out.append(Option(name: "single, \(benny)", shots: [(benny, squirrelFor[benny], 0)]))
        for lane in others {
            out.append(Option(name: "single, \(lane)", shots: [(lane, squirrelFor[lane], 0)]))
        }
        return out
    }

    private func squirrelIndex(in lane: Int) -> Int? {
        squirrels.firstIndex { $0.lane == lane }
    }

    /// Which squirrel is in each lane, when there is one in every lane.
    private func laneMap() -> [Int]? {
        let map = lanes.indices.compactMap { squirrelIndex(in: $0) }
        return map.count == lanes.count ? map : nil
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

        let acorn = Self.makeAcorn()
        acorn.position = CGPoint(x: Self.muzzleX, y: lanes[t.lane])
        acorn.zPosition = 2
        addChild(acorn)
        acorns.append(Acorn(node: acorn, lane: t.lane, speed: t.speed, tell: t.tell, fire: t.fire))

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

    /// An acorn: a nut, a cap and a stem, turning over as it flies.
    private static func makeAcorn() -> SKNode {
        let acorn = SKNode()
        acorn.name = "acorn"
        let outline = SKColor(red: 0.33, green: 0.19, blue: 0.08, alpha: 1)
        let nut = SKShapeNode(ellipseOf: CGSize(width: 14, height: 15))
        nut.fillColor = SKColor(red: 0.66, green: 0.42, blue: 0.20, alpha: 1)
        nut.strokeColor = outline
        nut.lineWidth = 1.5
        nut.position = CGPoint(x: 0, y: -2.5)
        acorn.addChild(nut)
        let cap = SKShapeNode(ellipseOf: CGSize(width: 17, height: 9))
        cap.fillColor = SKColor(red: 0.43, green: 0.28, blue: 0.13, alpha: 1)
        cap.strokeColor = outline
        cap.lineWidth = 1.5
        cap.position = CGPoint(x: 0, y: 4)
        acorn.addChild(cap)
        let stem = SKShapeNode(rectOf: CGSize(width: 3, height: 4), cornerRadius: 1)
        stem.fillColor = outline
        stem.strokeColor = .clear
        stem.position = CGPoint(x: 0, y: 10)
        acorn.addChild(stem)
        acorn.run(.repeatForever(.rotate(byAngle: 2 * .pi, duration: 1 / Double(Dials.acornSpin))))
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

    /// The tell. The cannon draws back, the saucer tips up to aim with its rim
    /// lit, and it shivers just before it fires.
    func windUp(over duration: TimeInterval) {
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
        rim.strokeColor = SKColor(red: 1, green: 0.55, blue: 0.1, alpha: 1)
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
/// in survives, the plan is unfair; the "never all three lanes at once" rule
/// is the simplest way that happens.
///
/// Mirrors the model it was tuned with, in which a bot with a person's
/// reaction time got through every stage of the run.
enum SquadronFairness {

    private typealias Dials = GameScene.Squadron

    static func allows(_ threats: [SquirrelSquadron.Threat], benny: Int, now: TimeInterval,
                       gap requested: TimeInterval, lanes: Int) -> Bool {
        guard !threats.isEmpty, (0..<lanes).contains(benny) else { return true }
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

        let last = (threats.map(\.end).max() ?? now) + 0.1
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

        if isBusy(benny, 0) { return false }
        var reach = [[Bool]](repeating: [Bool](repeating: false, count: lanes), count: n + k + 1)
        reach[0][benny] = true
        for i in 0..<n {
            for lane in 0..<lanes where reach[i][lane] {
                if !isBusy(lane, i + 1) {
                    reach[i + 1][lane] = true
                }
                if i < freeze { continue }
                for to in [lane - 1, lane + 1] where (0..<lanes).contains(to) {
                    let bothClear = !anyBusy(lane, from: i - half, through: i + half)
                        && !anyBusy(to, from: i - half, through: i + half)
                    if bothClear && !anyBusy(to, from: i + leave + 1, through: i + k) {
                        reach[i + k][to] = true
                    }
                }
            }
        }
        return reach[(n - 1)...].contains { $0.contains(true) }
    }
}
