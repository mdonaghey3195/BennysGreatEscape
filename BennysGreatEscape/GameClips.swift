//
//  GameClips.swift
//  Benny's Great Escape
//
//  How the three clips are paced — the opening walk, the launch into the sky,
//  and the rabbit's send-off. Beats rather than one duration each, because every
//  beat waits on the one before it.
//
//  Nested inside `GameScene` rather than left at file scope. They were all
//  `private` when they lived in that file, and simply widening them would put
//  names as general as `Layout`, `Launch` and `Palette` into the module — where
//  `Palette` already means something else in `SettingsView`. Nested, the short
//  names still resolve everywhere they did before and nothing new is exported.
//

import SpriteKit
import SwiftUI
import UIKit

extension GameScene {


    /// How the clip is staged and paced.
    enum Intro {
        /// How big the drawing plays, against the size the game plays at.
        ///
        /// Only the drawing. The dog it hands over to is never scaled — he fades in
        /// at the size he runs at and stays there, which is the whole reason this
        /// number is no longer 0.66. At 0.66 Benny grew into his own size over the
        /// takeoff, and a dog inflating against turf that kept its size doesn't read
        /// as a camera closing in; it reads as a dog inflating.
        ///
        /// Set where the drawn dog and the gallop he dissolves into are the same
        /// size on screen, which the two drawings only roughly agree on: the gallop
        /// swings 80…97pt wide through its own cycle and 54…60pt tall. At 0.84 the
        /// redrawn dog on the handoff frame plays 84 by 58, inside both ranges. It
        /// was 0.76 on the old sheet, whose dog was drawn squatter, and at 0.76 the
        /// redrawn one came in at 76 by 52 — Benny visibly swelled as he faded in.
        ///
        /// Every point of this eats the width the rabbit is staged in, so it
        /// shouldn't drift up past what the handoff needs.
        static let scale: CGFloat = 0.84

        /// Sized so the drawn dog is `scale` of the dog you then play as. That one
        /// measurement is what lets the handoff be a cut rather than a trick: Benny
        /// fades in over a drawing of himself, at the drawing's size.
        static var walkerSize: CGSize {
            let width = Layout.dogWidth * scale / IntroArt.dogWidthFraction
            return CGSize(width: width, height: width / IntroArt.walkAspect)
        }

        /// A rabbit against a beagle. Half his length, which is about right and,
        /// more to the point, small enough to read as prey.
        static let rabbitLength: CGFloat = 0.5

        /// Stated against the pose he is actually sitting in, not the canvas that
        /// has to hold the gallop as well.
        ///
        /// Those differ by a third, which is how a rabbit asked for at half a
        /// beagle's length came out at a third of one for the entire approach — the
        /// only stretch of the clip he is sitting still for.
        static var rabbitSize: CGSize {
            let width = Layout.dogWidth * scale * rabbitLength / IntroArt.rabbitStillWidthFraction
            return CGSize(width: width, height: width / IntroArt.rabbitAspect)
        }

        /// The graze canvas, scaled until the rabbit sitting up in it stands exactly
        /// as tall as the rabbit that runs off — the only way two sheets drawn at
        /// two scales end up the same animal.
        ///
        /// Stated against `rabbitSize` rather than against Benny, so the pair can
        /// only move together: restage the clip and both follow.
        static var grazeSize: CGSize {
            let height = rabbitSize.height
                * IntroArt.rabbitStillHeightFraction / IntroArt.grazeSitHeightFraction
            return CGSize(width: height * IntroArt.grazeAspect, height: height)
        }

        /// How long he holds each pose of the graze.
        ///
        /// Six poses at this is one cycle in a little over a second — head down,
        /// three of nibbling, and up again — which is about as long as he is on
        /// screen for. He is clear of the right edge at 1.06s and gone at
        /// `toHandoff`, so a slower graze would show him eating without ever
        /// finishing a mouthful.
        static let grazeFrame: TimeInterval = 0.18

        /// The man's head, and so the man. As far left as the crop allows, which is
        /// where he has to be: everything else in the shot stands to the right of
        /// him, and the room the rabbit is carried in on is whatever is left.
        ///
        /// Placed by his trailing leg at full stride rather than picked — four
        /// points inside what `.aspectFill` actually leaves, so a re-cut sheet moves
        /// him rather than quietly walking his foot off the edge. Lands around 61
        /// with no inset; further right on a notched phone, in whichever of the two
        /// landscape orientations puts the notch on this edge.
        ///
        /// He stays on it for the whole walk now that the ground moves instead of
        /// him, so the clearance no longer has to hold against a slide as well.
        ///
        /// Only his walk. The dive on the last frame reaches further left than any
        /// of this and is cropped by it, but by then the ground is moving and he is
        /// being carried out of shot anyway, which is the point of it.
        static var manX: CGFloat {
            Layout.visibleInset + 4
                + (IntroArt.manCentreXFraction - IntroArt.walkLeftFraction) * walkerSize.width
        }

        /// The rabbit waits here — far enough ahead that Benny spotting him and
        /// giving chase reads as the beat, rather than a near miss the way a
        /// tighter gap once staged it.
        ///
        /// Landscape's wide, uncropped scene already broke the old staging this
        /// used to protect (see `stageIntro`'s "KNOWN LANDSCAPE REGRESSION": the
        /// camera-pan reveal it was tuned against doesn't happen any more, since
        /// he's in view from the first frame regardless of where this puts him),
        /// so there's no tight budget left to spend here. What sets this now is
        /// simply how far he has left to run once he breaks — see `rabbitAheadFraction`.
        static var rabbitX: CGFloat { manX + rabbitAheadFraction * walkerSize.width }

        /// How far ahead of the walker the rabbit sits, as a multiple of the
        /// walker's own width.
        ///
        /// Pushed well out past the old portrait-derived 0.820, so that the run
        /// he breaks into (see `handOff`) has meaningfully less ground to cover —
        /// raising this is the one lever for that, since his run-off distance is
        /// always measured live from wherever this actually places him.
        ///
        /// 2.5 and not the 1.8 it was, because the redrawn walk is a narrower
        /// drawing: the dog takes up more of it, so sizing the clip by the dog
        /// leaves the walker some 161pt wide where it was 223. At 1.8 of that the
        /// rabbit would sit 110pt nearer the man than he did; at 2.5 he is back on
        /// the same mark, about 400pt ahead.
        static let rabbitAheadFraction: CGFloat = 2.5

        /// The first two of the three beats: out for a walk, then Benny leaning into
        /// the leash until it comes out of the man's hand. Eight frames, then nine.
        ///
        /// The eight are one whole stride, so `walkFrame` is that stride's length
        /// divided by eight, and a stride is the thing to set it by: at 0.11 he
        /// covers one in 0.88s, which is a walk with somewhere to be. The two are
        /// set together because between them they fix `scrollSpeed`, and so how
        /// fast the whole shot travels.
        static let walkFrame: TimeInterval = 0.11
        static let lungeFrame: TimeInterval = 0.14

        /// How much ground one stride of the drawn walk covers.
        ///
        /// He used to be slid forward by this against a world held still, which is
        /// the one thing a walk cycle can't survive: the turf was the only reference
        /// and it wasn't moving, so the travel had to be faked and any amount of it
        /// read as a treadmill. Now the turf moves instead, and this is what sets how
        /// fast — his legs and the grass are tied to the same number, so his feet
        /// only slip if this disagrees with what the sheet actually draws.
        ///
        /// A fraction of the drawing rather than a distance, because that is what a
        /// stride is: restage the clip at a different size and the same drawn legs
        /// cover more ground, so a fixed number here would put him straight back on
        /// a treadmill. It was 0.206 on the old sheet — the 50pt it started life as,
        /// against the 243pt-wide drawing it was measured on. The redrawn man takes
        /// a shorter step for his size: heel to toe at full stride he spans 0.275 of
        /// the canvas where the old one spanned 0.314, and this is 0.206 scaled by
        /// the same ratio, so his feet keep the same grip on the turf they had.
        ///
        /// Short of a real stride even so. Raising it speeds the whole shot up,
        /// because everything below is measured off it.
        static let strideFraction: CGFloat = 0.180
        static var walkTravel: CGFloat { walkerSize.width * strideFraction }

        /// The pace the world rolls at through the clip, as a speed and as the
        /// fraction of `gameSpeed` that `worldScroll` actually holds.
        ///
        /// Not chosen — divided out of the walk. One stride is `walkTravel` long and
        /// takes eight frames, so this is the speed at which the ground passes under
        /// a man whose legs are drawing that stride at that cadence.
        static var scrollSpeed: CGFloat { walkTravel / CGFloat(8 * walkFrame) }
        static var scrollFraction: CGFloat { scrollSpeed / Layout.openingSpeed }

        /// How long the clip takes to reach the handoff: the walk, the lunge, and the
        /// single frame the handover is made across. The rabbit's whole approach is
        /// timed against this, so it is derived here rather than counted twice.
        static var toHandoff: TimeInterval { 8 * walkFrame + 8 * lungeFrame + lungeFrame }

        /// The two frames with no dog drawn in them: the man reaching after Benny,
        /// and the man diving. Slower than the rest, because there are only two of
        /// them and they are the beat that has to land.
        ///
        /// Timed apart, because the dive is a miss and only reads as one if Benny
        /// is already out of reach when it starts. They used to share 0.20, and at
        /// 0.20 he wasn't: the ground had barely begun to move, Benny was drifting
        /// back towards his mark and the man was stepping after him, which between
        /// them left the dog some 7pt *nearer* the man than at the handoff — the
        /// dive came down on top of him. Holding the reach for 0.45, with `pickUp`
        /// shortened to match, opens about 58pt between them before he goes down:
        /// better than half a dog's length, his hands coming down behind the tail.
        ///
        /// The reach is the knob. Longer and Benny is further off when the man
        /// dives; much past half a second and the man is standing in a held pose
        /// with the turf sliding under him.
        static let reachFrame: TimeInterval = 0.45
        static let diveFrame: TimeInterval = 0.20

        /// How far the dive throws him forward, over the length of its one frame.
        /// The ground is taking him back twice as fast by then, so the gap still
        /// only opens.
        static let diveLunge: CGFloat = 24

        /// Where the rabbit is planted, off the right of the scene, so that the turf
        /// delivers him to `rabbitX` exactly as the leash goes.
        ///
        /// There is no cue and no fade any more: he is sitting in the grass from the
        /// first frame, and the shot travelling towards him is what brings him on.
        /// He starts around 431, well off the right of the scene; his nose crosses
        /// what is actually shown a third of a second in, and he is clear of it and
        /// full in frame at about 1.06s — just after Benny starts pulling at 0.88s,
        /// so the pull still reads as a reaction to seeing him.
        static var rabbitStartX: CGFloat { rabbitX + scrollSpeed * CGFloat(toHandoff) }

        /// How fast he runs once he breaks, in the screen's own terms rather than
        /// the camera's — he's peeled off the stage at that point (see `handOff`),
        /// so this is his actual, literal ground speed, not a speed netted against
        /// a moving world.
        ///
        /// A speed forced to cross the remaining distance in some fixed short time
        /// looked wrong regardless of the number chosen: the gallop frames keep
        /// their own cadence (`timePerFrame: 0.07` in `handOff`), so pushing the
        /// translation speed up without it slides his legs against the ground —
        /// he reads as skating, not sprinting. This is close to a normal running
        /// pace instead, matched to the same gallop the rest of the game already
        /// runs Benny at (`Layout.topSpeed`), so his legs and his travel agree.
        static let rabbitRunSpeed: CGFloat = Layout.topSpeed

        /// Benny fading in over the drawing of himself, and then how long he takes
        /// to settle into the place he runs from.
        ///
        /// The fade is a shade shorter than `lungeFrame`, which is how long that
        /// drawing is up for: he wants to be fully opaque by the time it goes, or
        /// the cut lands on a half-faded dog.
        static let handoff: TimeInterval = 0.12
        static let takeoff: TimeInterval = 0.9

        /// How long the world takes to get up to speed once he goes.
        ///
        /// 0.4 and not the 0.6 it was. The ground getting up to speed is what
        /// carries the man away from Benny, and at 0.6 it took most of the reach
        /// to do anything — see `reachFrame`, which is set against this.
        static let pickUp: TimeInterval = 0.4

        /// A beat on Benny running, the man already carried out of frame behind
        /// him, before the score comes up over the top.
        ///
        /// Counted from the end of the dive frame. Shortened from 0.55 by what the
        /// longer reach added, so the clip still ends 0.95s after the handoff —
        /// just past the 0.9 of `takeoff`.
        static let hold: TimeInterval = 0.30
    }


    /// How the launch is staged and paced — `Intro`'s job for the other clip.
    enum Launch {
        /// Where the running stops and the flying starts.
        static let atScore = 100

        /// Testing. Set to something small to reach the launch without playing a
        /// hundred obstacles first; ships `nil`, the way `Cliff.debugSpawnAlways`
        /// ships `false`. It moves the trigger and nothing else, so what you get is
        /// the real launch and not a debug approximation of one.
        ///
        /// Set to 5 while the clip is being worked on. Put it back to `nil` before
        /// this ships — `atScore` below is the real figure and is deliberately left
        /// alone, so turning the knob back is the only thing that has to happen.
        static let debugAtScore: Int? = nil
        static var trigger: Int { debugAtScore ?? launchAtArgument ?? atScore }

        /// The same knob without an edit to undo: `-LaunchAt 5` in the scheme's
        /// arguments, or in `lab.args` (see `HitboxLab.arguments`), in a Debug
        /// build. A Release build never reads it, so it can't ship switched on.
        private static var launchAtArgument: Int? {
            #if DEBUG
            return HitboxLab.argument("-LaunchAt").flatMap { Int($0) }
            #else
            return nil
            #endif
        }

        /// How many points before the trigger the clip's art is loaded — see
        /// `ArtWarmer`. Twenty obstacles is half a minute of play, which is far
        /// more than the decode needs; it only has to be well clear of the
        /// frame the dog house is staged on.
        static let warmAhead = 20

        /// How big the dog house stands, from Benny's own length.
        static var houseWidth: CGFloat { Layout.dogWidth * LaunchArt.houseInDogs }

        /// How far the house still has to come when the wind-down begins.
        ///
        /// The one distance the whole hand-over is built on, and everything else is
        /// set equal to it: it is how far Benny dashes, how far the clip carries
        /// him, and how far apart the two trip points are. Winding down linearly
        /// covers half what holding speed would, so a brake of `2 x slide` travels
        /// exactly `speed x slide` — and the drawn dog lands on the real one only
        /// if his dash covered the same ground. Deriving all three from this rather
        /// than from the art's own travel is what keeps them equal when the floor
        /// in `slideBeats` nudges the timing.
        static func stopping(at speed: CGFloat) -> CGFloat {
            speed * CGFloat(slide(at: speed))
        }

        /// The shortest a frame of the slide may be held.
        ///
        /// The art's last step is nothing at all — two of its frames put him in the
        /// same place — and timing purely by distance would give that frame no
        /// duration and nobody would ever see it. The floor costs a few percent of
        /// drift on frames that barely move him, which is invisible; dropping a
        /// drawing is not.
        static let slideFloor: TimeInterval = 0.04

        /// The slide, a texture and a duration at a time.
        ///
        /// Not `.animate(with:timePerFrame:)`, and this is the third and last thing
        /// that was wrong with this clip. The frames are unevenly *drawn* — his step
        /// runs 0.113, 0.100, 0.055, 0.051, 0.066, 0.094, 0.030, 0.000 — so timing
        /// them evenly makes his speed swing by a factor of three against a house
        /// arriving at a steady rate. On screen that came out as a lurch forward
        /// fifteen units, forward eleven, back, back, forward ten, back twenty, at
        /// about fourteen a second. A vibration, not a slide.
        ///
        /// Worse, it was front-loaded: the first two frames carry two fifths of his
        /// travel in a fifth of the time, so the clip opened at roughly twice the
        /// speed of the ground. That is the part that read as *fast*, and it is why
        /// two rounds of measuring the total came out right while the thing still
        /// looked wrong. The average was never the problem.
        ///
        /// Timing each frame by the ground it covers makes his velocity the world's
        /// velocity at every instant, not just on aggregate, so the house's leftward
        /// travel cancels it exactly and he holds still while it comes to him. The
        /// frames that move him least are on screen least, which is the right way
        /// round however odd it looks written down.
        ///
        /// `jumpArc` hand-rolls its frames for a closely related reason: that clip
        /// is timed to an airtime, this one to a ground speed, and neither can be
        /// said with one number.
        static func slideBeats(at speed: CGFloat) -> [SKAction] {
            let canvas = houseWidth / LaunchArt.slideHouseWidth
            return LaunchArt.slideFrames.enumerated().map { index, texture in
                // The last frame has no step after it; it is held by the beat that
                // follows the clip.
                let step = index < LaunchArt.slideSteps.count ? LaunchArt.slideSteps[index] : 0
                let hold = max(slideFloor, TimeInterval(step * canvas / max(speed, 1)))
                return .sequence([.setTexture(texture), .wait(forDuration: hold)])
            }
        }

        /// How long the slide takes altogether — the sum of its own beats, so that
        /// the wind-down can't drift out of step with it when the floor nudges one.
        ///
        /// Derived rather than declared, which was the fix before last. The clip
        /// used to run on a fixed frame time *after* the world had been brought to
        /// a stop for it, so the player watched the game halt, wait, and then play a
        /// little film.
        ///
        /// It is `Intro.scrollSpeed`'s trick upside down. There the world's speed is
        /// taken from the walk cycle so the man can't moonwalk against the grass;
        /// here the cycle's speed is taken from the world so Benny can't.
        static func slide(at speed: CGFloat) -> TimeInterval {
            slideBeats(at: speed).reduce(0) { $0 + $1.duration }
        }

        /// And the wind-down is exactly twice that.
        ///
        /// Winding down linearly covers half the ground that holding speed would, so
        /// a brake of `2 x slide` carries the house exactly as far as Benny walks
        /// across the drawing — and the two cancel. He holds station on screen while
        /// the house comes to him, which is what the game has always shown and what
        /// the clip, left to itself, would contradict.
        static func settle(at speed: CGFloat) -> TimeInterval { 2 * slide(at: speed) }

        static let roofFrame: TimeInterval = 0.09

        /// How much empty turf there is between the last obstacle and the dog
        /// house, on top of whatever is still out there getting past Benny.
        ///
        /// The house used to arrive on the ordinary spawn beat, which meant it
        /// could come over the right-hand edge while the player was still coming
        /// down from jumping the thing before it. That reads as one more obstacle,
        /// and the ending needs to read as the opposite — a clear stretch of
        /// ground is what says the run is over before the house says it.
        static let runway: TimeInterval = 1.1

        /// A beat after he is inside and before the roof moves, so the two read as
        /// cause and effect rather than one continuous shuffle.
        static let beforeRoof: TimeInterval = 0.25

        /// How long the slide takes to become the roof.
        ///
        /// A cross-fade covering a mismatch rather than a flourish: the two sheets
        /// draw different dog houses and a straight cut between them pops. Short
        /// enough to read as a beat, long enough to hide the change of shape.
        static let blend: TimeInterval = 0.18

        /// And another before the engine lights, which is the joke landing.
        static let beforeLaunch: TimeInterval = 0.45

        /// The climb out of the house. Eased in: the rocket is heaviest at the
        /// bottom of it.
        ///
        /// It was 1.35 when the ceiling was the top of the screen and the whole
        /// ascent was 250 units. At 1150 it needs to be an ascent rather than a
        /// flick — and a touch faster per unit than it was at 700, which is what a
        /// rocket that has been burning for three seconds should look like.
        static let climb: TimeInterval = 3.0

        /// How much clear air is left under the frame when the climb stops.
        ///
        /// The whole of what decides how high he goes. Thirty units is enough that
        /// the last cloud has visibly gone rather than being half out of shot, and
        /// little enough that it leaves on the frame the turn begins on.
        static let cloudClearance: CGFloat = 30

        /// Half of what the player can actually see, which is what the frame's edges
        /// are measured from.
        private static var halfFrame: CGFloat { Layout.visibleTop - Layout.sceneSize.height / 2 }

        /// How much clear air is left over the rocket's nose at the top of the
        /// climb, so the shot ends in open sky rather than against a ceiling.
        static let noseMargin: CGFloat = 24

        /// How far the camera rises: until its bottom edge has just cleared the top
        /// of the painted weather, and not a unit further.
        ///
        /// This is the direction the derivation runs now, and it used to run the
        /// other way — a chosen apex, with the camera worked out from it. That put
        /// the frame seventy-three units above the last cloud instead of thirty, and
        /// those extra units cost about half a second. They were worse than they
        /// sound, because the high sky has faded up by then and is parented to the
        /// camera: with the clouds gone and the new sky moving with the frame, there
        /// is nothing on screen that can show the camera moving at all. The rocket
        /// simply hung upright in flat blue until the turn came.
        ///
        /// So the shot's real constraint — be above the weather — decides the
        /// camera, and the rocket is then placed inside the frame rather than the
        /// frame around the rocket.
        static var cameraRise: CGFloat {
            BackdropArt.cloudCeiling + cloudClearance + halfFrame - Layout.sceneSize.height / 2
        }

        /// How far above the turf the rocket climbs, given a rocket that tall:
        /// nose `noseMargin` under the top of the frame the camera has just reached.
        ///
        /// Its height has to be asked for rather than assumed, and that is the
        /// lesson of the first attempt at this. The rocket is 139 units tall and
        /// drawn from its foot; treating it as a point put the nose thirty units
        /// past the top edge and sliced the dog's head off at the one moment of the
        /// clip anybody is looking at him.
        static func apex(forRocketOfHeight height: CGFloat) -> CGFloat {
            Layout.sceneSize.height / 2 + cameraRise + halfFrame - noseMargin - height - Layout.groundTop
        }

        /// When in the climb the high sky starts coming up, and how long it takes.
        ///
        /// Tied to the one moment in the shot worth tying it to: the rocket's foot
        /// passes the cloud ceiling at about 2.6 seconds of the climb — it is eased
        /// in, so most of the distance is covered late — and that is when the air is
        /// meant to change. Any earlier and the new sky is washing over cloud that
        /// is still in frame.
        ///
        /// A cross-fade rather than a cut, and rather than a join. Stacking the two
        /// paintings was the first thought and the measurement killed it: the
        /// running sky's top row is (120, 202, 250) and the high sky's bottom row is
        /// (164, 220, 252), a step of 44 out of 255 — and the wrong way round, since
        /// the new one lightens as it descends. It is a complete sky in its own
        /// right, not a continuation. Faded, though, both are blue and the change
        /// reads as the air thinning.
        /// Timed to *finish* at the top of the climb rather than to start at a
        /// chosen moment. Landing it early was the other half of the dead beat: the
        /// clouds were being covered over while they still had a way to fall, so
        /// they vanished instead of leaving, and what was left was flat blue with
        /// nothing happening in it.
        static var skyFadeAfter: TimeInterval { max(0, climb - skyFade) }
        static let skyFade: TimeInterval = 0.6

        /// The turn from standing on its tail to flying level.
        static let turnFrame: TimeInterval = 0.09

        /// And away. Brisk: he has turned, the shot is over, and the flying phase
        /// is what everyone is waiting for.
        static let away: TimeInterval = 0.8
    }


    /// How the flying phase is paced.
    ///
    /// One place for its numbers from the start, the way `Intro` and `Launch` each
    /// have one, so that when lanes and obstacles arrive they have somewhere to go
    /// that isn't the middle of a function.
    enum Flight {
        /// How long Benny takes to come in from off the left and settle at
        /// `Layout.dogX`, where he runs on the ground. Eased out, so he arrives
        /// rather than stops.
        static let entry: TimeInterval = 0.7

        /// A slow rise and fall while he flies, and how long each half takes.
        /// Small: this is the difference between flying and being a sticker on a
        /// moving picture, not a manoeuvre.
        static let bob: CGFloat = 14
        static let bobTime: TimeInterval = 1.3

        /// How long Benny flies on after the rabbit has gone, before the card.
        ///
        /// It was six seconds, which was padding from when this phase had nothing in
        /// it at all. Now the card is what it was waiting for, and six seconds of a
        /// dog flying at nothing in particular is six seconds of the player
        /// wondering whether the game has stopped working. Long enough to let the
        /// serious pose land, and no longer.
        static let look: TimeInterval = 1.8

        /// The three lanes phase two is played in, bottom to top, on the same
        /// scale as `standoffHeight` — the height the standoff flies him in at.
        ///
        /// 110 apart, which leaves about 30 units of sky between neighbouring
        /// positions. The set sits 25 under the middle of the scene rather than
        /// centred on it, because the top of the screen is not all sky: the back button
        /// comes down to about 392. Checked in the simulator (Dec 2026):
        /// centred on 250 the top lane put his tail under the button, and 15
        /// down left it about 3 units clear, which the bob closes. At 25 down
        /// the top lane clears it with room for the bob, and the bottom one
        /// still has about 27 units above the lower edge of what `.aspectFill`
        /// shows (see `Layout.visibleInsetY`).
        static let laneHeights: [CGFloat] = [115, 225, 335]
        static let startLane = 1
        static var lanePitch: CGFloat { laneHeights[1] - laneHeights[0] }

        /// Where he flies in and the standoff leaves him, which is what
        /// `startFlying` centres his canvas on: with the lanes to come, the lane
        /// he starts in, so they go live around him where he already is;
        /// without them, the middle of the scene.
        ///
        /// It was the middle of the scene either way, and he dropped the 25
        /// units into the middle lane just as the squirrels came for him,
        /// which looked like a hitch at the worst moment (Matt, Dec 2026).
        static var standoffHeight: CGFloat {
            Squadron.enabled ? laneHeights[startLane] : Layout.sceneSize.height / 2
        }

        /// How long one lane takes to cross. Eased out, so the move starts the
        /// moment the swipe resolves and settles into the lane.
        static let laneChange: TimeInterval = 0.13

        /// The rocket pitching through a lane change, drawn with `LaneArt`'s
        /// poses. The way in is quick, because it is the swipe's answer: the
        /// shallow pose for `pitchIn`, then the steep one until he is in his
        /// new lane. The way out is slower, because nothing hangs on it: the
        /// shallow pose for `levelOff.shallow`, the nearly level one for
        /// `levelOff.nearlyLevel`, then his serious face. A one-lane change is
        /// about 0.3 s of nose that way: two or three frames in, five steep,
        /// five shallow and four nearly level, at 60 fps.
        ///
        /// It was 0.16 s and levelled off before he had arrived, which flashed
        /// the drawings past too quickly to read as a swoop (Dec 2026). The
        /// move kept its speed: all the extra time comes after he is in the
        /// lane, so dodging is no slower and only the drawing settles later.
        static let pitchIn: TimeInterval = 0.04
        static let levelOff: (shallow: TimeInterval, nearlyLevel: TimeInterval) = (0.09, 0.07)

        /// The fallback if `LaneArt` is missing: the serious pose tipped by this
        /// much, in radians, nose first, and levelled again over `levelOff`.
        static let laneTilt: CGFloat = 0.12

        /// The bob once the lanes are live. The lane changes are motion enough
        /// now, and the full `bob` would lift his tail under the back button in
        /// the top lane.
        static let laneBob: CGFloat = 5
    }


    /// Phase two's gameplay, behind a switch while it is being built.
    ///
    /// Off, the flight ends on the "To be continued…" card exactly as 1.0 does,
    /// so `master` can ship at any point while this is half done. On, Benny takes
    /// the lanes once the standoff is over and the squirrels come after him for
    /// a hundred points — one, then two, then three, then two and three firing
    /// at once (see `SquirrelSquadron`). Every attack that gets past him
    /// scores, the first acorn that hits him ends the run, and at the
    /// hundredth the squirrels fly off and the card comes up.
    ///
    /// Off unless asked for. `-PhaseTwo` in the scheme's arguments, or in
    /// `lab.args` (see `HitboxLab.arguments`), turns it on in a Debug build, and a
    /// Release build never reads either.
    ///
    /// The numbers below are the planning board's dials.
    enum Squadron {
        static var enabled: Bool {
            #if DEBUG
            return HitboxLab.arguments.contains("-PhaseTwo")
            #else
            return false
            #endif
        }

        /// How many points phase two lasts, from the launch: normally 100 to
        /// 200. The squadron plans its last throws to land on it exactly.
        static let length = 100

        /// How long after the lanes go live the squirrel comes in: a breather,
        /// since the player has only just been handed the controls.
        static let firstSquirrelAfter: TimeInterval = 1.0

        /// Where the squirrel works from: across the screen from Benny, far
        /// enough that an acorn has about 420 units to cover to reach him, and
        /// clear of the score in the top corner. At 640 its tail all but touched
        /// "Best" in the top lane on the tallest phones (simulator, Dec 2026).
        static let perchX: CGFloat = 620

        /// A squirrel flies in from off the right edge, eased out, so it arrives.
        static let enterFromX: CGFloat = 880
        static let entry: TimeInterval = 0.8

        /// At the hundredth point they fly back off the way they came, and the
        /// card comes up a moment after.
        static let flyOff: TimeInterval = 0.9
        static let afterFlyOff: TimeInterval = 0.6

        /// A throw, beat by beat: the squirrel hops to the lane and settles
        /// (`hop` + `settle`, the lead every throw gets, hop or not), winds up
        /// (the stage's `windUp`), fires and recovers. The next throw is a
        /// stage's `beat` after the last one began.
        static let hop: TimeInterval = 0.35
        static let settle: TimeInterval = 0.15
        static let recover: TimeInterval = 0.3

        /// A hop swings out to the right, behind the others, and back, so a
        /// squirrel hopping past another never draws through it.
        static let hopArc: CGFloat = 48

        /// When a squirrel joins, everything already planned goes first, then
        /// it flies in and nobody throws for this long: the board's
        /// "breathers", so the player can take in the new one.
        static let breather: TimeInterval = 2.0

        /// How the squirrels share out the throws in a stage. The names go in
        /// the notes.
        enum Plan: String {
            /// One or two squirrels after Benny: the one in his lane throws,
            /// or a free one hops in. One throw at a time.
            case chasing = "chasing"
            /// Three, one to a lane, one throw a beat, Benny's lane likeliest,
            /// with stairs now and then: one acorn at a time across the lanes,
            /// so he learns to move two lanes before he has to.
            case takingTurns = "taking turns, with stairs"
            /// Three: pairs that leave one lane open, with stairs, switchbacks,
            /// singles and two swapping lanes now and then.
            case twoAtOnce = "two at once"
            /// Three: all three at once at three speeds, with pairs and the
            /// rest between.
            case threeAtOnce = "three at once"
            /// Three, at the very end: three at once as before, and two slow
            /// and one medium, which leaves a tighter gap to slip into the
            /// medium one's lane, sometimes twice in a row.
            case tightFinish = "three at once, tight ones too"
        }

        /// What a pattern-picking stage can throw, with how often it is
        /// picked; whatever is left over is the gentlest options only.
        enum Pattern {
            case pair, stairs, switchback, single, swap, volley, tightVolley, doubleTight
        }

        /// The board's run, stage by stage, by points into phase two.
        ///
        /// `windUp` is the tell, from a squirrel taking aim to its acorn
        /// leaving the cannon; with the acorn's flight on top (about 420
        /// units) it is all the warning a player gets: 1.44 s at the opening,
        /// about 1.0 s at the end, as the board has it. The acorns speed up
        /// through a stage from `acornSpeed` to `acornSpeedTo`. `gap` is the
        /// shortest window he is ever asked to slip through between two
        /// acorns: the board's "gap window", 600 ms down to 200 ms.
        struct Stage {
            let from: Int
            let squirrels: Int
            let beat: TimeInterval
            let windUp: TimeInterval
            let acornSpeed: CGFloat
            let acornSpeedTo: CGFloat
            let gap: TimeInterval
            let plan: Plan
            let mix: [(Pattern, Double)]
        }
        ///
        /// Matt's points (Dec 2026): the opening was too slow, so one squirrel
        /// lasts 5 points and three at once 40, from 60, the last 20 of them
        /// with the tight ones and a 200 ms gap.
        static let stages: [Stage] = [
            Stage(from: 0, squirrels: 1, beat: 1.5, windUp: 0.6, acornSpeed: 500, acornSpeedTo: 500,
                  gap: 0.6, plan: .chasing, mix: []),
            Stage(from: 5, squirrels: 2, beat: 1.3, windUp: 0.55, acornSpeed: 560, acornSpeedTo: 560,
                  gap: 0.5, plan: .chasing, mix: []),
            Stage(from: 20, squirrels: 3, beat: 1.1, windUp: 0.5, acornSpeed: 620, acornSpeedTo: 620,
                  gap: 0.45, plan: .takingTurns, mix: [(.stairs, 0.25)]),
            Stage(from: 35, squirrels: 3, beat: 1.0, windUp: 0.45, acornSpeed: 680, acornSpeedTo: 760,
                  gap: 0.4, plan: .twoAtOnce,
                  mix: [(.pair, 0.45), (.stairs, 0.15), (.switchback, 0.15), (.single, 0.15), (.swap, 0.1)]),
            Stage(from: 60, squirrels: 3, beat: 0.95, windUp: 0.45, acornSpeed: 760, acornSpeedTo: 790,
                  gap: 0.25, plan: .threeAtOnce,
                  mix: [(.volley, 0.4), (.pair, 0.3), (.stairs, 0.1), (.switchback, 0.1), (.single, 0.1)]),
            Stage(from: 80, squirrels: 3, beat: 0.95, windUp: 0.45, acornSpeed: 790, acornSpeedTo: 820,
                  gap: 0.2, plan: .tightFinish,
                  mix: [(.volley, 0.25), (.tightVolley, 0.25), (.doubleTight, 0.1), (.pair, 0.2),
                        (.stairs, 0.1), (.switchback, 0.1)]),
        ]
        static func stage(at points: Int) -> Stage {
            stages.last { $0.from <= points } ?? stages[0]
        }

        /// How far through its stage a point is, nought to one.
        static func progress(through stage: Stage, at points: Int) -> CGFloat {
            let end = stages.first { $0.from > stage.from }?.from ?? length
            guard end > stage.from else { return 1 }
            return min(max(CGFloat(points - stage.from) / CGFloat(end - stage.from), 0), 1)
        }

        static func acornSpeed(at points: Int) -> CGFloat {
            let current = stage(at: points)
            let u = progress(through: current, at: points)
            return current.acornSpeed + (current.acornSpeedTo - current.acornSpeed) * u
        }

        /// Three at once: the fast, middling and slow acorns' speeds at 60,
        /// where it starts, and at the hundredth, across both its stages. Far
        /// apart at first, so the fast one is plain to see, closer by the
        /// hundredth. The fast one
        /// clears its lane first, and the slow one goes down the middle, so
        /// the way through is always the fast one's lane once it has passed,
        /// two lanes over if he is on the far side. With these the gap he has
        /// for that last move shrinks from about 430 ms to 330 ms, over the
        /// fairness check's 290 at the gap and lane-change times below.
        static let volleyFrom: (fast: CGFloat, middling: CGFloat, slow: CGFloat) = (1000, 620, 440)
        static let volleyTo: (fast: CGFloat, middling: CGFloat, slow: CGFloat) = (1100, 700, 520)

        /// Nothing else is thrown for this long after three at once: it is
        /// over Benny for a good second and a half.
        static let volleyPause: TimeInterval = 1.6

        /// Two slow and one medium, from 80: the medium one goes in a lane
        /// next to his, and the way through is into its lane after it has
        /// passed, before the slow one in his own lane gets to him. The
        /// medium one speeds up a little from 80 to the hundredth, so the gap
        /// for that move shrinks from about 300 ms to 265, over the fairness
        /// check's 240 at the stage's 200 ms gap. Faster slow ones would close
        /// it, so they stay at the volley's slowest.
        static let tightMediumFrom: CGFloat = 800
        static let tightMediumTo: CGFloat = 760
        static let tightSlow: CGFloat = 440

        static func tightSpeeds(at points: Int) -> (medium: CGFloat, slow: CGFloat) {
            let u = progress(through: stage(at: points), at: points)
            return (tightMediumFrom + (tightMediumTo - tightMediumFrom) * u, tightSlow)
        }

        /// The second of two in a row fires this long after its squirrel has
        /// recovered from the first: the soonest it can wind up again.
        static let doubleTightExtra: TimeInterval = 0.05

        static func volleySpeeds(at points: Int) -> (fast: CGFloat, middling: CGFloat, slow: CGFloat) {
            let start = stages.first { $0.plan == .threeAtOnce }?.from ?? 0
            let u = min(max(CGFloat(points - start) / CGFloat(length - start), 0), 1)
            return (volleyFrom.fast + (volleyTo.fast - volleyFrom.fast) * u,
                    volleyFrom.middling + (volleyTo.middling - volleyFrom.middling) * u,
                    volleyFrom.slow + (volleyTo.slow - volleyFrom.slow) * u)
        }

        /// The person the fairness check plans for (`SquadronFairness`): how
        /// long from a tell to his swipe, and how long a lane takes him,
        /// swipe and all.
        static let reaction: TimeInterval = 0.3
        static let laneMove: TimeInterval = 0.18

        /// The board's "never" list, in numbers: an escape across two lanes
        /// gets at least a second of warning, and no gap window is ever under
        /// 180 ms. Never all three lanes in his way at the same moment is the
        /// check itself.
        static let twoLaneWarning: TimeInterval = 1.0
        static let shortestGap: TimeInterval = 0.18

        /// An acorn as drawn, and as it hits. A little smaller as it hits, so
        /// one that only grazes him doesn't end the run (the board's
        /// "forgiving hitboxes"); Benny's own outline already leaves out the
        /// flame, his tail and the fin tips (`HitShapes.flier`).
        ///
        /// As drawn is the art's reach from its middle at 24 points square
        /// (`AcornArt`), the tip of the nut or the cap's stem. The art covers
        /// a disc of about 7.7 however it is turned, so the hit is always on
        /// the drawn acorn.
        static let acornRadius: CGFloat = 11
        static let acornHitRadius: CGFloat = 7

        /// How fast an acorn turns over in flight, in turns a second.
        static let acornSpin: CGFloat = 1.5

        /// Bonus bones, the board's strip under the run: eight a run, each
        /// floating in on a parachute with an attack, five points apiece,
        /// and banked into the score only if Benny gets to the end of phase
        /// two. Hit first and they're lost.
        ///
        /// Every bone is placed so that it can be caught without a hit — the
        /// fairness check proves it with the bone in, against everything
        /// already coming — but not by sitting still: it comes just ahead of
        /// an acorn, or across a lane or two, so going for it is a risk.
        enum Bones {
            /// How a bone is placed against the attack it comes with.
            enum Style {
                /// Clear of everything, in a lane he isn't in: to show what a
                /// bone is.
                case free
                /// In a single acorn's lane, just ahead of it: in, then out.
                case ahead
                /// Two lanes from him: it waits for him to be in the top or
                /// bottom lane, and comes down the other one.
                case twoOver
                /// In a lane the attack is thrown down, beside the way through.
                case beside
                /// With three at once, or two slow and one medium.
                case beforeVolley
            }

            /// When each comes due, by points into phase two, and how it is
            /// placed. One at a time, with the first attack it can be placed
            /// with once it is due; one due before a debug start never comes.
            static let schedule: [(at: Int, style: Style)] = [
                (1, .free), (10, .ahead), (23, .twoOver), (30, .twoOver),
                (42, .beside), (52, .beside), (70, .beforeVolley), (88, .beforeVolley),
            ]
            static let worth = 5

            /// How fast a bone drifts in, slower than any acorn, so it is in
            /// view for about two seconds before it reaches him: along its
            /// lane from off the right edge, bobbing a little under its
            /// parachute. It used to come in high and settle into the lane,
            /// but in the top lane that took it straight through the score.
            static let speed: CGFloat = 340
            static let enterX: CGFloat = 860
            static let bob: CGFloat = 4
            static let bobPeriod: TimeInterval = 1.4

            /// Its catching disc: much bigger than an acorn's, so being in its
            /// lane as it reaches him is enough, even partway through a move.
            static let catchRadius: CGFloat = 18

            /// How much later a bone's attack may be thrown than the beat
            /// would have it, to line its acorns up with the bone.
            static let shifts: [TimeInterval] = [0, 0.15, 0.3, 0.45, 0.6, 0.75, 0.9]

            /// Never closer than this to an acorn in its lane, before or
            /// after it, and how close each style aims for. Two lanes over
            /// takes its aim as a minimum: it needs nothing in its lane to be
            /// hard. Tuned on the model (Dec 2026): a bot with a person's
            /// reaction caught all eight in each of twenty runs without a
            /// hit, and one that ignored them caught two or three by chance.
            static let closest: TimeInterval = 0.2
            static func aim(_ style: Style) -> TimeInterval {
                switch style {
                case .free: 3
                case .ahead, .twoOver: 0.35
                case .beside: 0.3
                case .beforeVolley: 0.25
                }
            }

            /// A bone with no place found after this many attacks takes the
            /// first fair place it can, whatever its style asks for.
            static let patience = 6
        }
    }


    /// The clip the flying phase opens on.
    ///
    /// Beats rather than one duration, because each waits on the one before it and
    /// the whole thing is read in order — the same arrangement `Intro` and `Launch`
    /// use for the other two clips in the game.
    enum Rabbit {
        /// How big the saucer is, in Bennys-on-a-rocket. Hung off him rather than
        /// typed in points so the two keep their relative size if he is ever
        /// resized — the same stance `LaunchArt` takes with the dog house.
        ///
        /// A matched pair: 135 units against his 136, so neither craft outranks the
        /// other. It was 1.6, which put the saucer at 1.66x his drawn width and
        /// read even larger than that — his canvas is only 56% full vertically
        /// where the saucer's is 100% full, so comparing canvases flatters it and
        /// comparing drawings is the only honest measure.
        static let widthInFliers: CGFloat = 0.95

        /// How high he hangs, in scene points: 50 above where Benny arrives
        /// (`Flight.standoffHeight`), so the rabbit is looking *down* at him.
        /// Tied to it, so the shot keeps its shape when Benny comes in at the
        /// lane rather than the middle.
        static var height: CGFloat { Flight.standoffHeight + 50 }

        /// In from off the left, and where he stops.
        static let flyIn: TimeInterval = 1.4
        static var stopX: CGFloat { Layout.sceneSize.width / 2 }

        /// A beat with the rabbit alone on screen before Benny turns up, so the
        /// shot reads as the rabbit being here first and Benny arriving — which is
        /// the order the joke needs.
        static let beforeBenny: TimeInterval = 0.25

        /// And another after Benny has settled, before the laugh. This one is the
        /// rabbit noticing him.
        static let beforeLaugh: TimeInterval = 0.5

        /// The laugh, as an order to play the poses in.
        ///
        /// Up through all of them and then back and forth across the top two,
        /// rather than all of them and then the last few on repeat. The repeat is
        /// what it was, and it sawtoothed: the sheet draws his muzzle at four
        /// different widths — 193, 210, 202, 218, a 13% spread, where his ears and
        /// skull are pixel-identical — so cycling the last three snapped him from
        /// the widest pose back to a narrow one three times over, and the face read
        /// as pulsing rather than laughing.
        ///
        /// A ping-pong matches every rise with the same fall back down. The muzzle
        /// still moves, because it is drawn that way and no amount of ordering can
        /// rescale part of a sprite, but it walks instead of snapping.
        ///
        /// Built from the sheet rather than typed, so a redraw with a different
        /// number of poses can't index off the end of it.
        static var laughOrder: [Int] {
            let last = UfoArt.frames.count - 1
            guard last >= 2 else { return Array(0...max(0, last)) }
            // 0,1,…,last, then (last-1, last) twice — up, and back and forth.
            return Array(0...last) + [last - 1, last, last - 1, last, last - 1]
        }

        static let laughFrame: TimeInterval = 0.12
        static var laughing: TimeInterval { TimeInterval(laughOrder.count) * laughFrame }

        /// And away to the right. He came in from the left and carries on rather
        /// than turning round, which keeps him going the way the world goes.
        static let away: TimeInterval = 1.0

        /// Benny's temper, which starts the instant the laugh ends — so the rabbit
        /// is bolting while he is still gritting his teeth, rather than waiting
        /// politely for him to finish.
        static let angryFrame: TimeInterval = 0.13
        static var angry: TimeInterval { TimeInterval(AngerArt.frames.count) * angryFrame }

        /// And a beat held on the burst before he composes himself.
        ///
        /// Longer than the wind-up that gets him there, deliberately. It was 0.45 —
        /// shorter than the six frames it followed — and he looked like he got over
        /// it the moment he arrived. Anger that takes 0.78s to build and 0.45s to
        /// drop reads as a flinch; holding it past the build is what makes it a
        /// grudge.
        ///
        /// He is motionless through this, and that is fine rather than frozen: the
        /// high sky is scrolling past him at `SkyArt.speed` the whole time, so the
        /// shot still moves even though he doesn't.
        static let hold: TimeInterval = 1.0

        /// How far the rocket sinks as he winds up, and jerks back as the burst
        /// goes off. This is the drift the cutter took out of the sheet, put back
        /// deliberately: twenty-four pixels of a 371-pixel drawing is about five
        /// points at the size he flies.
        static let recoil: CGFloat = 5

        /// A slow rise and fall while he waits and laughs, so the saucer reads as
        /// hanging in the air rather than pinned to the glass.
        static let hover: CGFloat = 9
        static let hoverTime: TimeInterval = 0.9
    }


    /// The card the game ends on, now that there is an end to reach.
    ///
    /// V1 ships one story beat: the run, the launch, and the cutscene where the
    /// rabbit laughs and gets away. Someone who reaches it has finished everything
    /// there is, and used to be told "Good boy! Tap to retry" — the crash message,
    /// which says nothing about why the game stopped.
    ///
    /// The cutscene has already done the work: the rabbit escaped and Benny is
    /// furious. That is a cliffhanger whether or not it is labelled one, so the card
    /// names it rather than reading like release notes.
    enum Finale {
        /// Every line of the card, with the size it is drawn at and how far its
        /// centre sits below the line before it.
        ///
        /// A node per line, which is not the obvious way to build this and is the
        /// only way that works. `SKLabelNode` will happily hold all four lines, but
        /// it left-aligns them inside the block whatever `horizontalAlignmentMode`
        /// is set to — measured on screen, the headline landed centred at 400 while
        /// "is coming soon" and "Tap to play again" sat at 369 and 374. It also
        /// draws every line at one size, where the headline wants to be nearly
        /// twice the rest.
        ///
        /// Laying the lines out here also makes the spacing a number rather than a
        /// consequence. The first attempt left three points between the headline's
        /// bottom and the body's top, which on screen read as one crowded block.
        static let lines: [(text: String, size: CGFloat, drop: CGFloat)] = [
            ("To be continued…", 38, 0),
            ("More of Benny's escape", 20, 48),
            ("is coming soon", 20, 26),
            ("Tap to play again", 20, 48),
        ]

        /// The card a chapter ends on when it was played from the Chapters
        /// card: which chapter, its name, the bones banked if there were any,
        /// and the way to play it again, on the same spacing as the story's
        /// card above.
        static func chapterLines(_ chapter: Chapter, bones: Int) -> [(text: String, size: CGFloat, drop: CGFloat)] {
            var lines: [(text: String, size: CGFloat, drop: CGFloat)] = [
                ("Chapter \(chapter.number) complete!", 38, 0),
                (chapter.title, 20, 48),
            ]
            if bones > 0 {
                lines.append(("\(bones) of \(Squadron.Bones.schedule.count) bones, +\(bones * Squadron.Bones.worth)", 20, 26))
            }
            lines.append(("Tap to play again", 20, 48))
            return lines
        }
    }

}
