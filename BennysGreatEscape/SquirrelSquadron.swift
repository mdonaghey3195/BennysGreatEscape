//
//  SquirrelSquadron.swift
//  Benny's Great Escape
//
//  Phase two's attackers. For now that is one squirrel in a cannon saucer,
//  hopping between the lanes and firing acorns along them at Benny, drawn with
//  plain shapes until its art arrives. Its numbers are the planning board's, in
//  `GameScene.Squadron`.
//
//  The scene owns it and asks three things of it: move the acorns on each frame
//  (`step`), say whether one is touching Benny (`acorn(touching:)`), and tell it
//  when one has got past him (`onDodged`).
//

import SpriteKit

final class SquirrelSquadron: SKNode {

    private typealias Dials = GameScene.Squadron

    /// The heights the acorns fly along, bottom lane first: through the middle
    /// of Benny's outline in each lane, so one in his lane hits him wherever in
    /// his bob it finds him.
    private let lanes: [CGFloat]

    /// The lane Benny is in, or on his way to, for a squirrel that follows him.
    private let bennyLane: () -> Int?

    /// Once for each acorn that gets all the way past Benny.
    var onDodged: (() -> Void)?

    /// As a wind-up starts, with the lane the acorn will come along. A debug
    /// build's AutoPlay dodges by it.
    var onWindUp: ((Int) -> Void)?

    /// The scene's `note`, so the hitch log and the debug notes can say what
    /// the squirrel was doing.
    var note: ((String) -> Void)?

    /// Two nodes, the way Benny is two. `squirrel` is where it is, its lane,
    /// and moves only to come in and to hop. `saucer`, inside it, is the
    /// drawing: it hovers, takes aim and recoils, and none of that can argue
    /// with a hop.
    private let squirrel = SKNode()
    private let saucer = SKNode()
    private let cannon = SKNode()
    private let rim: SKShapeNode

    /// The cannon's place on the saucer, and its muzzle in its own coordinates.
    private static let cannonRest = CGPoint(x: -12, y: 0)
    private static let muzzle = CGPoint(x: -24, y: 0)
    private static let hullSize = CGSize(width: 66, height: 18)
    private static let hullCentre = CGPoint(x: 4, y: -7)

    private var lane: Int
    private var thrown = 0

    private struct Acorn {
        let node: SKNode
        let speed: CGFloat
        var passed = false
    }
    private var acorns: [Acorn] = []

    init(lanes: [CGFloat], bennyLane: @escaping () -> Int?) {
        self.lanes = lanes
        self.bennyLane = bennyLane
        self.lane = Int.random(in: lanes.indices)
        self.rim = SquirrelSquadron.makeRim()
        super.init()
        name = "squadron"
        buildSquirrel()
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - The run

    /// The squirrel flies in after `delay` and starts throwing.
    func begin(after delay: TimeInterval) {
        let hover = SKAction.sequence([
            .moveBy(x: 0, y: 3, duration: 0.5),
            .moveBy(x: 0, y: -3, duration: 0.5),
        ])
        hover.timingMode = .easeInEaseOut
        saucer.run(.repeatForever(hover), withKey: "hover")

        let enter = SKAction.moveTo(x: Dials.perchX, duration: Dials.entry)
        enter.timingMode = .easeOut
        squirrel.run(.sequence([
            .wait(forDuration: delay),
            .run { [weak self] in
                guard let self else { return }
                self.note?("squirrel in, lane \(self.lane)")
            },
            enter,
        ])) { [weak self] in self?.nextThrow() }
    }

    /// One throw: hop to a lane, settle, wind up, fire, recover — then the next.
    ///
    /// The lane is chosen as the hop starts, so a squirrel that follows Benny
    /// goes where he was then, and he can see it coming and leave.
    private func nextThrow() {
        let stage = Dials.stage(at: thrown)
        let target = pickLane(followingBenny: stage.followsBenny)

        var beats: [SKAction] = []
        if target != lane {
            let hop = SKAction.moveTo(y: lanes[target], duration: Dials.hop)
            hop.timingMode = .easeInEaseOut
            beats.append(hop)
        } else {
            // Staying put keeps the rhythm, so the throws don't bunch up.
            beats.append(.wait(forDuration: Dials.hop))
        }
        beats += [
            .run { [weak self] in self?.lane = target },
            .wait(forDuration: Dials.settle),
            .run { [weak self] in self?.windUp(over: stage.windUp) },
            .wait(forDuration: stage.windUp),
            .run { [weak self] in self?.fire(at: stage.acornSpeed) },
            .wait(forDuration: Dials.recover),
        ]
        squirrel.run(.sequence(beats)) { [weak self] in self?.nextThrow() }
    }

    /// Benny's lane for a squirrel that follows him; otherwise one of the other
    /// two, at random, so it always hops.
    private func pickLane(followingBenny: Bool) -> Int {
        if followingBenny, let benny = bennyLane() { return benny }
        return lanes.indices.filter { $0 != lane }.randomElement() ?? lane
    }

    /// The tell. The cannon draws back, the saucer tips up to aim with its rim
    /// lit, and it shivers just before it fires.
    private func windUp(over duration: TimeInterval) {
        note?("wind-up, lane \(lane)")
        onWindUp?(lane)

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

    /// The acorn leaves along the lane, exactly at its height, and the saucer
    /// kicks back.
    private func fire(at speed: CGFloat) {
        thrown += 1
        note?("throw \(thrown), lane \(lane)")

        let muzzle = cannon.convert(Self.muzzle, to: self)
        let acorn = Self.makeAcorn()
        acorn.position = CGPoint(x: muzzle.x, y: lanes[lane])
        addChild(acorn)
        acorns.append(Acorn(node: acorn, speed: speed))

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

        let puff = SKShapeNode(circleOfRadius: 7)
        puff.fillColor = .white
        puff.strokeColor = .clear
        puff.alpha = 0.85
        puff.position = muzzle
        puff.zPosition = 1
        addChild(puff)
        puff.run(.sequence([
            .group([.scale(to: 2.2, duration: 0.25), .fadeOut(withDuration: 0.25)]),
            .removeFromParent(),
        ]))
    }

    // MARK: - Acorns

    /// Moves every acorn on, scores each the moment it is all the way past
    /// Benny — the `passLine`, the back of his outline — and lets go of the
    /// ones that have left the screen.
    ///
    /// Stepped on the scene's clamped frame time rather than run as actions, so
    /// a stalled frame slows an acorn down instead of jumping it through him.
    func step(_ elapsed: TimeInterval, passLine: CGFloat) {
        var kept: [Acorn] = []
        kept.reserveCapacity(acorns.count)
        for var acorn in acorns {
            acorn.node.position.x -= acorn.speed * CGFloat(elapsed)
            if !acorn.passed, acorn.node.position.x + Dials.acornRadius < passLine {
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

    // MARK: - Drawing (placeholder)

    private static let fur = SKColor(red: 0.56, green: 0.35, blue: 0.18, alpha: 1)
    private static let furLight = SKColor(red: 0.72, green: 0.47, blue: 0.26, alpha: 1)
    private static let furDark = SKColor(red: 0.33, green: 0.19, blue: 0.08, alpha: 1)
    private static let metal = SKColor(red: 0.73, green: 0.76, blue: 0.80, alpha: 1)
    private static let metalDark = SKColor(red: 0.36, green: 0.40, blue: 0.45, alpha: 1)
    private static let gunmetal = SKColor(red: 0.24, green: 0.26, blue: 0.29, alpha: 1)

    /// The squirrel in its saucer, facing left at Benny, in plain shapes: tail,
    /// body and head behind the saucer's hull, the cannon in front. The origin
    /// is the height the acorns leave at.
    private func buildSquirrel() {
        let tail = SKShapeNode(ellipseOf: CGSize(width: 16, height: 32))
        tail.fillColor = Self.furLight
        tail.strokeColor = Self.furDark
        tail.lineWidth = 2
        tail.position = CGPoint(x: 24, y: 18)
        tail.zRotation = -0.3
        tail.zPosition = 0
        saucer.addChild(tail)

        let body = SKShapeNode(ellipseOf: CGSize(width: 20, height: 24))
        body.fillColor = Self.fur
        body.strokeColor = Self.furDark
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
        ear.fillColor = Self.fur
        ear.strokeColor = Self.furDark
        ear.lineWidth = 2
        ear.position = CGPoint(x: 3, y: 31)
        ear.zPosition = 2
        saucer.addChild(ear)

        let head = SKShapeNode(circleOfRadius: 10)
        head.fillColor = Self.fur
        head.strokeColor = Self.furDark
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
        nose.fillColor = Self.furDark
        nose.strokeColor = .clear
        nose.position = CGPoint(x: -10, y: 24)
        nose.zPosition = 4
        saucer.addChild(nose)

        let hull = SKShapeNode(ellipseOf: Self.hullSize)
        hull.fillColor = Self.metal
        hull.strokeColor = Self.metalDark
        hull.lineWidth = 2
        hull.position = Self.hullCentre
        hull.zPosition = 6
        saucer.addChild(hull)

        rim.position = Self.hullCentre
        rim.zPosition = 7
        saucer.addChild(rim)

        let barrel = SKShapeNode(rectOf: CGSize(width: 24, height: 9), cornerRadius: 3)
        barrel.fillColor = Self.gunmetal
        barrel.strokeColor = .black
        barrel.lineWidth = 1
        barrel.position = CGPoint(x: -12, y: 0)
        cannon.addChild(barrel)
        let mouth = SKShapeNode(rectOf: CGSize(width: 4, height: 13), cornerRadius: 1.5)
        mouth.fillColor = Self.gunmetal
        mouth.strokeColor = .black
        mouth.lineWidth = 1
        mouth.position = Self.muzzle
        cannon.addChild(mouth)
        cannon.position = Self.cannonRest
        cannon.zPosition = 8
        saucer.addChild(cannon)

        squirrel.addChild(saucer)
        squirrel.position = CGPoint(x: Dials.enterFromX, y: lanes[lane])
        addChild(squirrel)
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

    /// An acorn: a nut, a cap and a stem, turning over as it flies.
    private static func makeAcorn() -> SKNode {
        let acorn = SKNode()
        acorn.name = "acorn"
        let nut = SKShapeNode(ellipseOf: CGSize(width: 14, height: 15))
        nut.fillColor = SKColor(red: 0.66, green: 0.42, blue: 0.20, alpha: 1)
        nut.strokeColor = furDark
        nut.lineWidth = 1.5
        nut.position = CGPoint(x: 0, y: -2.5)
        acorn.addChild(nut)
        let cap = SKShapeNode(ellipseOf: CGSize(width: 17, height: 9))
        cap.fillColor = SKColor(red: 0.43, green: 0.28, blue: 0.13, alpha: 1)
        cap.strokeColor = furDark
        cap.lineWidth = 1.5
        cap.position = CGPoint(x: 0, y: 4)
        acorn.addChild(cap)
        let stem = SKShapeNode(rectOf: CGSize(width: 3, height: 4), cornerRadius: 1)
        stem.fillColor = furDark
        stem.strokeColor = .clear
        stem.position = CGPoint(x: 0, y: 10)
        acorn.addChild(stem)
        acorn.run(.repeatForever(.rotate(byAngle: 2 * .pi, duration: 1 / Double(Dials.acornSpin))))
        return acorn
    }
}
