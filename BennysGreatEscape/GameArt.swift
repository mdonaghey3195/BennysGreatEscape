//
//  GameArt.swift
//  Benny's Great Escape
//
//  What the artwork is, and the measurements taken off it.
//
//  Every one of these is a number read from a drawing rather than chosen, and
//  most name the script in `Art/` that prints it. Re-cut a sheet and the figures
//  here are what changes.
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


    // MARK: - Artwork

    /// Every animation in the game is a numbered run of images in the catalogue,
    /// collected until one is missing — so adding a frame is a pure asset drop with
    /// nothing here to change.
    ///
    /// Looked for in a sprite atlas named for the clip first — `benny_run` holds
    /// `benny_run_0` and up — and among the loose images second. An atlas is one
    /// texture for the whole clip, handed to the GPU once rather than a frame at
    /// a time as the animation first plays, and it is what `ArtWarmer` can load
    /// ahead of time in a single piece. The cutters in `Art/` file every numbered
    /// clip into one; a set that isn't packed yet still loads the old way.
    ///
    /// The atlas is probed through `textureNames`, and the loose images through
    /// `UIImage(named:)`, rather than either through `SKTexture(imageNamed:)`,
    /// which hands back a placeholder for a missing name instead of nil and so
    /// can't tell you where the frames stop.
    static func numberedTextures(_ prefix: String) -> [SKTexture] {
        var textures: [SKTexture] = []
        var index = 0

        let atlas = SKTextureAtlas(named: prefix)
        // Some builds list the names with their extension, some without.
        let packed = Set(atlas.textureNames.map { ($0 as NSString).deletingPathExtension })
        if !packed.isEmpty {
            while packed.contains("\(prefix)_\(index)") {
                textures.append(atlas.textureNamed("\(prefix)_\(index)"))
                index += 1
            }
            return textures
        }

        while let image = UIImage(named: "\(prefix)_\(index)") {
            textures.append(SKTexture(image: image))
            index += 1
        }
        return textures
    }


    // MARK: - Loading ahead of time

    /// The artwork, decoded and handed to the GPU before the frame that first
    /// draws it.
    ///
    /// Every set in this file is a lazy static: nothing is read from the
    /// catalogue until the first line that names it runs, and SpriteKit uploads
    /// a texture on the first frame it is drawn. Left to that, the first jump of
    /// a session decoded its ten poses on the main thread one at a time as the
    /// arc played, the first slide did the same with eight, the second bench and
    /// the first swingset each stalled on their own art, and the dog house at the
    /// launch score decoded the whole clip in the frame it was staged. Each was a
    /// pause the player could feel, and each happened once per launch — which is
    /// "sometimes".
    ///
    /// Three stages, warmed as the game approaches them: the run's art while the
    /// title card is up, the launch clip's a few obstacles before the trigger,
    /// and the flight's once the launch is on its way. Each is warmed once; the
    /// statics hold what they load for the life of the process, so a retry or a
    /// trip to the title costs nothing.
    ///
    /// The work is done on a background queue. Touching a static there is what
    /// runs its initialiser, so the decoding happens off the main thread, and
    /// `SKTexture.preload` does the upload. If the game reaches a set first it
    /// simply blocks on the same once-only initialiser, which is no worse than
    /// what happened before.
    enum ArtWarmer {
        enum Stage {
            /// Benny, the obstacles, the cliff, the backdrop and the opening clip.
            case run
            /// The dog house, the roof and the rocket.
            case launch
            /// The high sky, the UFO and the standoff.
            case flight
        }

        private static var warmed = Set<Stage>()
        private static var ready = Set<Stage>()
        private static var waiting: [Stage: [() -> Void]] = [:]

        static func warm(_ stage: Stage) {
            guard !warmed.contains(stage) else { return }
            warmed.insert(stage)
            DispatchQueue.global(qos: .userInitiated).async {
                SKTexture.preload(textures(for: stage)) {
                    DispatchQueue.main.async {
                        ready.insert(stage)
                        waiting.removeValue(forKey: stage)?.forEach { $0() }
                    }
                }
            }
        }

        /// Whether a stage's art is decoded and on the GPU. Main thread only.
        static func isReady(_ stage: Stage) -> Bool { ready.contains(stage) }

        /// Runs `action` on the main thread once `stage` is ready — at once if
        /// it already is. The title screen holds Play on this, so a run can't
        /// begin on art that is still loading.
        static func whenReady(_ stage: Stage, _ action: @escaping () -> Void) {
            if ready.contains(stage) { action(); return }
            waiting[stage, default: []].append(action)
            warm(stage)
        }

        private static func textures(for stage: Stage) -> [SKTexture] {
            switch stage {
            case .run:
                var all = DogArt.frames + DogArt.jumpFrames + DogArt.slideFrames
                all += IntroArt.walkFrames + IntroArt.rabbitFrames + IntroArt.grazeFrames
                let pieces = ObstacleArt.jumps
                    + [ObstacleArt.bench, ObstacleArt.occupiedBench, ObstacleArt.swingset]
                all += pieces.flatMap(\.textures)
                all += [BackdropArt.sheet, Cliff.sheet].compactMap { $0 }
                all += [GameScene.shadowTexture, GameScene.dustTexture]
                return all
            case .launch:
                return LaunchArt.slideFrames + LaunchArt.roofFrames + LaunchArt.flyFrames
                    + [LaunchArt.rocket, LaunchArt.houseShut].compactMap { $0 }
            case .flight:
                var all = UfoArt.frames + AngerArt.frames + LaneArt.textures
                all += SquirrelArt.crews.flatMap { $0 }
                all += [SkyArt.sheet, AngerArt.serious, AcornArt.texture, BoneArt.texture]
                    .compactMap { $0 }
                return all
            }
        }
    }


    /// Benny, drawn side-on and facing right — the way he runs.
    enum DogArt {
        /// The run cycle, ten frames: add `benny_run_10` and it joins the gallop on
        /// its own. `gallop`'s `timePerFrame` is set against the count, though, so a
        /// frame added or removed changes the tempo until that is retuned.
        static let frames: [SKTexture] = numberedTextures("benny_run")

        /// The jump arc, ten frames — crouch, launch, two rising, two at the apex,
        /// descend, reach down, land, settle. `jumpArc` weights these individually,
        /// so its weights are tied to this count.
        static let jumpFrames: [SKTexture] = numberedTextures("benny_jump")

        /// The slide, eight frames: upright through flat, all of it going down.
        ///
        /// There is no recovery pose on the sheet, so `startSlide` plays the entry
        /// frames backwards to stand him up. Which costs no art and reads correctly
        /// — getting up really is lying down in reverse.
        static let slideFrames: [SKTexture] = numberedTextures("benny_slide")

        /// Width / height of the drawing. The fallback only matters if the asset is
        /// missing entirely, in which case the placeholder block is drawn instead.
        static var aspect: CGFloat {
            guard let size = frames.first?.size(), size.height > 0 else { return 4.0 / 3.0 }
            return size.width / size.height
        }

        /// The physics body covers the part of the drawing that is Benny in *every*
        /// frame — the torso and head — found by intersecting the ten **run**
        /// silhouettes. `Art/CutDogFrames.swift` measures and prints these; they are
        /// not numbers to tune by eye. The legs sweep through a much larger envelope during a
        /// gallop and the tail sweeps behind; catching an obstacle with a trailing
        /// paw or the tail shouldn't end a run, while hitting one body-on still
        /// does.
        ///
        /// The offset is large because the canvas is sized to the fully extended
        /// poses, whose rear legs reach a long way back, leaving the body sitting
        /// well right of centre.
        ///
        /// **The run frames are not the whole story, and that is the limitation to
        /// understand before touching these.** There are ten jump frames on the same
        /// canvas, and they throw the body diagonally, so one static box fits none of
        /// them well: 28% of this box is dog in all ten running poses and only 14%
        /// across all twenty.
        ///
        /// A better static shape can't fix that. The leading edge already sits 5pt
        /// behind the furthest any of the twenty poses reaches, and pulling it in
        /// further starts missing hits rather than excusing them. The box is not too
        /// big; one box cannot fit twenty silhouettes. The accurate fix is a body per
        /// pose, swapped with the animation, carrying the velocity across each time.
        ///
        /// The extra frames did not make this worse where it is felt. Against the six
        /// that shipped before, all of the width the intersection gained is on the
        /// *trailing* edge, behind his tail — the leading edge came in by 1.2pt.
        static let bodyWidthFraction: CGFloat = 0.786
        static let bodyHeightFraction: CGFloat = 0.797
        static let bodyOffsetXFraction: CGFloat = 0.054

        /// How far each jump pose's own lowest drawn point sits above the paw
        /// line, as a fraction of the canvas height.
        ///
        /// The physics box's floor is the paw line, which is right while he is
        /// standing on it and wrong the moment he isn't. At the apex Benny tucks
        /// his legs right up under himself — `jump_5` draws nothing in the bottom
        /// 15.3pt of his own frame — so a box anchored to the paw line hangs that
        /// far below the dog, and an obstacle he has visibly cleared still ends
        /// the run. Against obstacles 47–100pt tall that phantom slab is 15–32%
        /// of their height, and it bites hardest on frames 4 and 5, which
        /// `jumpArc` holds longest because that is where the flight spends its
        /// time.
        ///
        /// So each pose lifts the box's floor to its own. The top does not move:
        /// only the empty part is given back.
        ///
        /// Measured, not guessed — `Art/CutDogFrames.swift` prints these from the
        /// same paw-line pass that registers the frames, so a redrawn sheet
        /// reprints them.
        static let jumpLifts: [CGFloat] = [
            0.077,   // jump_0  crouch        5.5pt
            0.000,   // jump_1  launch        0.0pt
            0.032,   // jump_2  rising        2.3pt
            0.078,   // jump_3  rising        5.6pt
            0.186,   // jump_4  apex         13.3pt
            0.213,   // jump_5  apex         15.2pt
            0.100,   // jump_6  descending    7.1pt
            0.046,   // jump_7  reaching      3.3pt
            0.072,   // jump_8  landing       5.2pt
            0.067,   // jump_9  settling      4.8pt
        ]

        /// The lift for a pose, or none for an index the sheet doesn't have.
        static func jumpLift(_ index: Int) -> CGFloat {
            index >= 0 && index < jumpLifts.count ? jumpLifts[index] : 0
        }

        /// How far the leading edge is pulled back, as a fraction of the canvas.
        ///
        /// Forgiveness, and named as such rather than folded into the fractions
        /// above, because it is not a measurement of the drawing — it is a decision
        /// about how close a near miss may be before it counts. The fractions stay
        /// honest about what they measure and this says what was traded.
        ///
        /// It exists because of a run that ended at 87 with the stump plainly
        /// uncleared only by the box: his front paws were above its top and his
        /// hind legs behind it, the drawings never touched, and the lower leading
        /// corner of the box — empty in that pose — caught it.
        ///
        /// The cost is the other direction: a nose-first hit now needs this much
        /// more overlap before it registers. Eight units against a stump some ninety
        /// wide, which is the smallest amount that clears the case above with
        /// margin.
        static let forgivenessFraction: CGFloat = 0.08

        /// Where Benny's paws are when he's *running*, as a fraction up from the
        /// bottom of the canvas — the sprite's anchor, and what sits on the turf.
        ///
        /// Very nearly the bottom of the canvas, now, and that is measured rather
        /// than assumed: across all twenty-eight frames nothing is drawn below the
        /// deepest paw line but a single row, so there is no dangle for the anchor to
        /// leave room for. It was 0.263 when the sheets were cropped loosely and a
        /// rear-up pose hung well below the running paw line.
        ///
        /// It stays a fraction rather than a zero because the next redraw may dangle
        /// again, and because this is what the cutter measures.
        static let groundLineFraction: CGFloat = 0.001

        /// The ducked box, measured off the slide poses the same way. Notably the
        /// slide frames are aligned on the *ground* rather than the collar — a
        /// sliding dog's head drops, and pinning his collar to the running collar
        /// would cancel exactly the crouch that makes ducking work.
        ///
        /// 35pt tall against 71pt running, so a rail at `Layout.duckClearance`'s 52
        /// is hit standing and cleared sliding — more margin either way than the
        /// 41-against-68 these replace.
        ///
        /// 96pt against the drawing's 122, because the intersection drops the front
        /// paws he stretches out ahead of himself on the way down: a paw brushing an
        /// obstacle doesn't end the run.
        static let slideWidthFraction: CGFloat = 0.770
        static let slideHeightFraction: CGFloat = 0.391
        static let slideOffsetXFraction: CGFloat = -0.028
    }


    // MARK: - The opening clip's artwork

    /// The frames of the clip that plays before a run: a man out walking Benny, and
    /// the rabbit that ends it.
    ///
    /// The fractions are measured off the artwork rather than typed in — they are
    /// what `Art/SliceIntroSheets.swift` prints when it prepares it, so rerunning
    /// it over redrawn artwork reprints the numbers to paste back here.
    enum IntroArt {
        /// Man, leash and dog together in one drawing, all nineteen drawn on one
        /// canvas with the man's head held still, so he holds his ground while the
        /// dog pulls away from him.
        ///
        /// They fall into five beats: 0–8 out for a walk, 9–11 Benny pulling at
        /// the leash, 12–14 the lunge that takes it out of the man's hand, 15–16
        /// Benny loose and running, and 17–18 the man alone, reaching after him
        /// and then diving. From frame seventeen the dog isn't drawn at all — that
        /// is where the game's own Benny takes over — though the slipped leash
        /// lying in the grass still is.
        static let walkFrames: [SKTexture] = numberedTextures("intro_walk")

        /// A gallop cycle, facing right, the way he runs off.
        static let rabbitFrames: [SKTexture] = numberedTextures("intro_rabbit")

        /// The same rabbit before anything has startled him: six poses of him
        /// grazing, which is what he is doing while the walk comes towards him.
        ///
        /// He used to hold a single pose of the gallop through the whole approach,
        /// and a rabbit sitting perfectly still in the grass reads as scenery — the
        /// shot wants something for Benny to have noticed.
        ///
        /// His own sheet, drawn at its own scale, so the two rabbits are matched by
        /// what they draw rather than by their canvases — see `Intro.grazeSize`.
        static let grazeFrames: [SKTexture] = numberedTextures("intro_graze")

        /// The pose the graze opens on and comes back to: sitting up, head clear of
        /// the grass. Also what he is holding when the clip is staged behind the
        /// title card, which is why it is the first frame and not a nibble.
        static var grazeStill: SKTexture? { grazeFrames.first }

        static let walkAspect: CGFloat = 1.184
        static let rabbitAspect: CGFloat = 1.464
        static let grazeAspect: CGFloat = 1.087

        /// Where the man's head sits across the drawing — the sprite's anchor, and
        /// so the point that stays put as the frames change under it.
        static let manCentreXFraction: CGFloat = 0.190

        /// Where his feet are, as a fraction up from the bottom of the canvas. All
        /// but zero: the frames share one foot baseline, and the canvas is cropped
        /// to the lowest pixel any of them draws, which is a shoe two rows under it.
        static let groundLineFraction: CGFloat = 0.006

        /// The drawn dog, measured on the handoff frame: how wide he is, and where
        /// he stands. The first sets the whole clip's scale, the second is where
        /// Benny is put when he takes the drawing's place.
        static let dogWidthFraction: CGFloat = 0.521
        static let dogCentreXFraction: CGFloat = 0.738

        /// The leftmost the drawing reaches while the man is still on his mark —
        /// his trailing foot at full stride. `Intro.manX` is set against it, which
        /// is the only way to put him as far left as the crop allows without
        /// guessing.
        ///
        /// Measured over the walk and the lunge only, which on these frames is
        /// also where the canvas edge is: nothing after the handoff reaches further
        /// left than his trailing foot does mid-walk.
        static let walkLeftFraction: CGFloat = 0.000

        /// How much of the rabbit's canvas the still pose actually fills.
        ///
        /// The canvas is the union of all six poses and the gallop stretches it a
        /// third wider than the sitting rabbit is, so sizing him by the canvas is
        /// sizing him by a pose he isn't in. The same trap `Layout.dogWidth`
        /// sidesteps by measuring Benny off his collar.
        static let rabbitStillWidthFraction: CGFloat = 0.616

        /// How tall the sitting rabbit stands in the graze canvas, and how tall the
        /// still pose stands in the gallop's. Between them they make one rabbit of
        /// two sheets drawn at two scales: `Intro.grazeSize` stretches the graze
        /// canvas until those two poses come out the same height.
        ///
        /// Height and not width, because he is the same animal in two attitudes —
        /// sitting up he is short and deep, stretched down into the grass he is long
        /// and low — and his height is the one of the two that survives the change.
        static let rabbitStillHeightFraction: CGFloat = 0.863
        static let grazeSitHeightFraction: CGFloat = 0.948

        /// Where the sitting rabbit's own centre falls across the graze canvas.
        ///
        /// Not the middle of it: the canvas is stretched rightwards by the poses
        /// that reach down into the grass, so the sitting pose sits left of centre
        /// in it. Anchoring on this is what keeps `Intro.rabbitX` meaning the same
        /// place when the sheet under him changes.
        static let grazeSitCentreXFraction: CGFloat = 0.396
    }


    /// The painted world Benny runs through, and the handful of numbers it is
    /// staged by.
    ///
    /// One image, cut from a much longer painting by `Art/CropBackground.swift`.
    /// The fractions below are what that script prints — measured off the crop
    /// rather than typed in, so a repainted background is a rerun and a paste.
    enum BackdropArt {
        /// Probed rather than named directly, for the reason `ObstacleArt.load`
        /// gives: `SKTexture(imageNamed:)` hands back a placeholder for a missing
        /// name instead of admitting the art has gone.
        static let sheet: SKTexture? = UIImage(named: "bg_scroll").map(SKTexture.init(image:))

        /// The crop is exactly one repeat of the painting, so laying two of them end
        /// to end joins with nothing to see. Both the length of that repeat and
        /// where to take it from were found by sliding the source over itself —
        /// see the script, which prints how much better the join it chose is than
        /// the worst one available.
        static let aspect: CGFloat = 0.5880

        /// Down from the top of the crop: the top of the weather.
        ///
        /// Measured, like everything else here, and printed by the cutter —
        /// `cloudLine` in `Art/CropBackground.swift` reports the highest row
        /// carrying cloud every time the backdrop is cut. The launch climbs to this
        /// and stops, so a repainted sky moves the top of the shot with it instead
        /// of leaving the rocket hanging wherever a number typed in last year
        /// happened to put it.
        ///
        /// It is printed rather than measured by hand because it moves further than
        /// anyone expects. The painting this came from was handed over as a tweak to
        /// one cloud and shifted the ceiling ninety-one rows, which is about forty
        /// units of climb.
        static let cloudCeilingFraction: CGFloat = 0.3960

        /// That row in scene coordinates — the height at which the sky runs out of
        /// weather.
        static var cloudCeiling: CGFloat { bottomY + height * (1 - cloudCeilingFraction) }

        /// Down from the top of the crop: the near and far edges of the grass, and
        /// the band of flat sky the two scrolling layers are cut at.
        static let grassLineFraction: CGFloat = 0.8497
        static let earthLineFraction: CGFloat = 0.8820
        static let skySplitFraction: CGFloat = 0.7910

        /// How far down the grass everything stands. Nought is its near edge, one
        /// the lip of the cut earth.
        ///
        /// Half way, so there is field behind them and field in front — which is
        /// what standing in a field looks like. On the near edge, where this
        /// started, the bush line sits at Benny's heels and the whole flowered
        /// strip lies in front of him untouched, and he reads as pressed against a
        /// hedge rather than running through a park.
        ///
        /// **Not** the way to slide the scene up or down, however much it looks
        /// like it. This moves the painting *relative to* everything standing on
        /// it: Benny and the obstacles are staged against `Layout.groundTop`, which
        /// does not follow, so turning this down drops the countryside and leaves
        /// the whole cast planted further back up the grass — the dog house ends up
        /// mid-turf with a band of field in front of its feet. `Layout.groundTop`
        /// is the knob that moves both at once; this one only ever changes where in
        /// the grass they stand.
        static let standFraction: CGFloat = 0.5

        /// The row of the painting the game is played on, and so the row that has
        /// to land on `Layout.groundTop`.
        ///
        /// Everything in the world is staged against that line and nothing against
        /// the artwork, so this is the only place the two meet: move it and Benny,
        /// the obstacles and the whole opening cast move together, while the
        /// physics, the jump and the bench's clearance never know anything
        /// happened.
        static var anchorFraction: CGFloat {
            grassLineFraction + standFraction * (earthLineFraction - grassLineFraction)
        }

        /// How much field there is to stand on, in scene points — the strip between
        /// the near edge of the grass and the lip of the cut earth.
        ///
        /// This is what sets the whole painting's scale now, and it is the number to
        /// hold if the backdrop is ever repainted: everything the game is staged
        /// against hangs off it, and it has been 60.9 since the world went
        /// landscape.
        static let turfBand: CGFloat = 60.9

        /// How tall the whole crop is drawn, in scene points — whatever it takes to
        /// give `turfBand` the size it has always had.
        ///
        /// It used to be the larger of two demands: fill the scene above the line
        /// they stand on, or fill it below. That worked for exactly as long as the
        /// painting's sky was the short side, because then the sky was the one
        /// asking and the ground came along with room to spare.
        ///
        /// The tall painting inverts it. Give the scene three times the sky and the
        /// *ground* becomes the binding term, and the picture is scaled to whatever
        /// makes a ground-height of field reach the bottom — which came out a third
        /// smaller, shrinking the turf, the hills, the repeat and Benny's footing
        /// with it. Nothing about the game had changed; only which way round the
        /// `max` fell.
        ///
        /// So the band is pinned and the sky is allowed to come out as tall as it is
        /// drawn, which is the whole point of the new painting. At the figures above
        /// that is 1885 points, of which 1632 stand above the ground line — against
        /// 325 before, and none of it reachable.
        static var height: CGFloat { turfBand / (earthLineFraction - grassLineFraction) }

        /// One repeat, in scene points — and so how far the world travels before it
        /// comes round again.
        static var tileWidth: CGFloat { height * aspect }

        /// How many copies of the repeat it takes to cover the scene at every point
        /// in the scroll, rather than at most of them.
        ///
        /// Two was right in portrait and is wrong here, and the precondition the
        /// old comment stated — "given a repeat wider than the screen" — is exactly
        /// what landscape broke. The copies are laid end to end and wrap round each
        /// other, so the pair reach only `tileWidth` right of the origin at the
        /// moment before one wraps, never `2 * tileWidth`. Portrait had 1067
        /// against a 400-wide scene and a repeat to spare; landscape has 667
        /// against 800, so for a fifth of every cycle the last 133 units of the
        /// scene had nothing painted over them and showed `Palette.field` — a flat
        /// green slab down the right-hand edge, blinking in and out as the world
        /// came round.
        ///
        /// Derived rather than bumped to three, because it follows `tileWidth`,
        /// which follows `height`, which follows the scene and `groundTop`. Retune
        /// either and this keeps up.
        static var stripCount: Int {
            max(2, Int((Layout.sceneSize.width / tileWidth).rounded(.up)) + 1)
        }

        /// The bottom of the painting, and the seam between its two layers, in
        /// scene coordinates. Both fall out of standing the grass line on
        /// `Layout.groundTop`, which is the whole of how this is positioned: the
        /// painted turf lands where the code used to draw its own, so nothing
        /// physical moves.
        static var bottomY: CGFloat { Layout.groundTop - height * (1 - anchorFraction) }
        static var splitY: CGFloat { bottomY + height * (1 - skySplitFraction) }

        /// Everything above the split, and everything below it. Two rectangles of
        /// one texture rather than two images: the split is a measurement, and a
        /// measurement is better kept as a number than baked into a second file.
        ///
        /// Texture coordinates count up from the bottom where the crop's fractions
        /// count down from the top, hence the inversion.
        static var sky: SKTexture? {
            sheet.map { SKTexture(rect: CGRect(x: 0, y: 1 - skySplitFraction, width: 1, height: skySplitFraction), in: $0) }
        }

        static var land: SKTexture? {
            sheet.map { SKTexture(rect: CGRect(x: 0, y: 0, width: 1, height: 1 - skySplitFraction), in: $0) }
        }

        static var skySize: CGSize { CGSize(width: tileWidth, height: height * skySplitFraction) }
        static var landSize: CGSize { CGSize(width: tileWidth, height: height * (1 - skySplitFraction)) }

        /// How fast the sky drifts. Its own speed, and a slow one: the land travels
        /// at whatever the world is doing, and clouds keeping pace with the grass
        /// under Benny's feet is exactly the flat painted wall that having two
        /// layers is for.
        static let skySpeed: CGFloat = 16
    }


    /// The sky the flying phase is played against.
    ///
    /// A single painting rather than the running game's pair of layers, because up
    /// here there is nothing to be in front of anything else: no ground to travel at
    /// the world's speed and no hills to lag behind it. One texture, tiled sideways,
    /// and that is the whole backdrop.
    ///
    /// Cut by `Art/CropSky.swift`, which exists because `CropBackground` cannot do
    /// this one — that script's job is to find the grass line, the lip of the cut
    /// earth and the band of flat sky the layers split at, and this painting has no
    /// ground in it to find them in.
    enum SkyArt {
        /// Same stance as `BackdropArt.sheet` and for the same reason:
        /// `SKTexture(imageNamed:)` hands back a placeholder for a name that isn't
        /// there, so it can't tell you the art has gone missing.
        static let sheet: SKTexture? = UIImage(named: "bg_sky").map(SKTexture.init(image:))

        /// Printed by the cutter. One repeat of the painting.
        static let aspect: CGFloat = 2.6741

        /// Drawn to the *authored* height, not the visible one.
        ///
        /// `.aspectFill` crops the scene vertically by between nothing and
        /// `Layout.visibleInsetY` depending on how square the device is, so a sky
        /// sized to the 368 units a phone shows would come up short on an iPad and
        /// leave `Palette.field` along the top and bottom. Sized to all 500, the
        /// narrow case simply sees the middle of it.
        static var height: CGFloat { Layout.sceneSize.height }
        static var tileWidth: CGFloat { height * aspect }

        /// Same derivation as `BackdropArt.stripCount`, same reason: enough copies
        /// to cover the scene at every point in the scroll rather than at most of
        /// them.
        static var stripCount: Int {
            max(2, Int((Layout.sceneSize.width / tileWidth).rounded(.up)) + 1)
        }

        /// Faster than the running game's clouds, which drift at 16 against a world
        /// doing 300-odd. Up here the sky *is* the ground — it is the only thing
        /// telling the player they are moving at all — so it travels at something
        /// like flying speed.
        static let speed: CGFloat = 150
    }


    /// The drawings the launch is made of, and where they sit against each other.
    ///
    /// All of it measured off the five sheets and printed by `Art/CutLaunch.swift`,
    /// in the same arrangement `IntroArt` uses: this enum holds nothing but
    /// fractions read off the art, and `Launch` next door turns them into positions
    /// and pacing.
    ///
    /// Four clips arrived and only two of them are clips. The climb sheet's every
    /// frame separates into a house and a rocket of *exactly* 345,414 pixels — the
    /// same number five times over, which is one drawing being moved rather than
    /// five drawings. So the rocket is a single sprite flown up from inside the
    /// house, and the house's own drawing does the occluding that the rise sheet's
    /// early frames are a picture of. See the script's header.
    enum LaunchArt {
        static let slideFrames = numberedTextures("launch_slide")
        static let roofFrames = numberedTextures("launch_roof")
        static let flyFrames = numberedTextures("launch_fly")
        static let rocket = load("launch_rocket")

        /// The house alone, for the run in. Cut from the slide sheet's first frame
        /// and onto the slide's own canvas, so the changeover into the clip moves
        /// nothing. Not from its last frame, which looks like the obvious choice and
        /// has Benny's tail still hanging out of the door.
        static let houseShut = load("launch_house_shut")

        /// The slide's canvas, in fractions of itself: where the house stands on it,
        /// how wide the house is across it, and where the drawn Benny starts —
        /// which is the mark the real one is swapped at. Its ground line is the
        /// canvas's own bottom row, so an anchor of 0 puts it on the turf.
        static let slideHouseLeft: CGFloat = 0.448
        static let slideHouseWidth: CGFloat = 0.546
        static let slideBennyCentre: CGFloat = 0.174

        /// How far each frame of the slide moves him, across the canvas, and the
        /// sum of them.
        ///
        /// The steps are what the clip is timed off, because the art does not space
        /// him quite evenly — his longest frame covers more than twice his shortest.
        /// Played at a flat frame time that becomes a lurch; see
        /// `Launch.slideBeats(at:)`.
        ///
        /// They used to read as far more uneven than this, and most of that was a
        /// bug rather than the drawing: the frames were being registered backwards,
        /// so the house slid about underneath him and his measured travel went with
        /// it. These come off art that is actually lined up.
        ///
        /// Measured off his tail rather than his centre, because from the third
        /// frame on he overlaps the house and only his trailing edge can be told
        /// from it; `Art/CutLaunch.swift` explains why.
        static let slideSteps: [CGFloat] = [0.093, 0.077, 0.072, 0.086, 0.042, 0.100, 0.067, 0.002]
        static let slideSpan: CGFloat = 0.538

        /// The roof's canvas, stated the same way. Its last frame is also the house
        /// the rocket climbs out of — there is no separate drawing of that, on
        /// purpose: a second copy would be a second thing to keep in agreement, and
        /// the swap onto it would be exactly where they disagreed.
        static let roofHouseLeft: CGFloat = 0.009
        static let roofHouseWidth: CGFloat = 0.887

        /// The climb, in house widths from the house's ground-left corner.
        ///
        /// It starts on the floor of the house — the one place "inside" can mean
        /// without guessing. Sideways it barely moves: 0.18 to 0.23 across the climb
        /// sheet's five frames, so the ascent is vertical and that spread is just
        /// drawing.
        ///
        /// Where it *stops* is not taken from the art — see `Launch.apex`. The climb
        /// sheet carries the rocket 2.29 house widths up, which was once a taller
        /// shot than this game had sky for; now the sky goes to 1807 and the limit
        /// is the shot rather than the frame.
        static let rocketFrom = CGPoint(x: 0.215, y: 0.000)

        /// Sizes, each against the thing it hangs off, so the whole clip follows
        /// Benny — the one thing in it the game already decides the size of.
        static let houseInDogs: CGFloat = 1.617
        static let rocketInHouses: CGFloat = 0.503

        /// The flight sheet is drawn at its own scale, so its canvas is sized to put
        /// the first pose — the same upright rocket the climb ends on — at exactly
        /// the height `rocket` renders. Swapping between the two then doesn't resize
        /// the rocket in the middle of the shot.
        static let flyInHouses: CGFloat = 0.878

        /// Where the rocket's nose cone sits on this sheet's canvas, as a fraction
        /// across and up.
        ///
        /// The flier is anchored here rather than at its centre, because the clip
        /// swaps him onto `AngerArt`'s sheets, and those put the nose somewhere
        /// else entirely — 0.87 across and 0.22 up, against 0.91 and 0.38 here. A
        /// centred anchor would jump the rocket by a sixth of its height on the
        /// swap, which is about fourteen points and plainly visible. Anchored on
        /// the nose, every pose hangs from the same point and nothing moves.
        static let flyNose = CGPoint(x: 0.9050, y: 0.3830)

        /// Same reasoning as `ObstacleArt.load` and `DogArt`: `SKTexture(imageNamed:)`
        /// hands back a placeholder for a name that isn't there, so it can't tell you
        /// the art has gone missing. A nil here means the clip doesn't play.
        private static func load(_ name: String) -> SKTexture? {
            UIImage(named: name).map(SKTexture.init(image:))
        }
    }


    /// The rabbit's saucer, four frames of him laughing.
    ///
    /// The same rabbit from the opening clip, which is the whole joke: Benny chased
    /// him across a park, lost him, got into a rocket, and the rabbit is already up
    /// here and finds it funny.
    ///
    /// Cut by `Art/CutRabbit.swift`, which hangs every frame from the saucer's rim.
    /// The sheet draws them at four different heights, and a sprite swapping between
    /// them in place would jump forty-three pixels — not a subtle fault on a craft
    /// meant to hang in the air.
    enum UfoArt {
        /// `ufo_0` is the calm pose he flies in on; 1 to 3 are the laugh.
        static let frames: [SKTexture] = numberedTextures("ufo")

        /// Printed by the cutter.
        static let aspect: CGFloat = 1.3848
    }


    /// A squirrel at the controls of its craft, an acorn with a glass dome and a
    /// cannon, drawn facing right: the squadron turns it round to face Benny.
    ///
    /// Twelve frames of the lead-up to a shot (Dec 2026): calm at first, then the
    /// cannon's mouth starts to glow from the fourth, and by the ninth he is
    /// hunched over the controls with it white-hot. The acorn is the shot, so
    /// there is no frame for it; the wind-up plays them and the kick puts him
    /// back to the first.
    ///
    /// Three squirrels, so three sets of the same frames, outline for outline:
    /// `ready` is red-brown with a red scarf (`Ready.atlas`), `silver` grey in a
    /// navy jacket and blue scarf, `gold` golden in a green jacket and scarf
    /// (`Silver.atlas`, `Gold.atlas`).
    enum SquirrelArt {
        static let ready: [SKTexture] = numberedTextures("squirrel_ready")
        static let silver: [SKTexture] = numberedTextures("squirrel_silver")
        static let gold: [SKTexture] = numberedTextures("squirrel_gold")

        /// One set a squirrel, in the order they join: the first one alone, the
        /// second at 5 points, the third at 20.
        static var crews: [[SKTexture]] { [ready, silver, gold] }

        /// Measured off the frames, in pixels from the top left of the 640-pixel
        /// square: the cannon's mouth, the middle of the gold band under the
        /// dome, and the band's width.
        static let pixels: CGFloat = 640
        static let mouth = CGPoint(x: 575, y: 366)
        static let band = CGPoint(x: 280, y: 393)
        static let bandWidth: CGFloat = 480
    }

    /// The acorn the squirrels fire (`Acorn.png`, Dec 2026): cap on the left,
    /// point on the right. It turns over as it flies, so which way it faces
    /// doesn't matter.
    ///
    /// Filed at 96 pixels square, scaled down from Matt's 640
    /// (`Art/acorn_source.png`). It is drawn 24 points square, about 86
    /// pixels on a Pro Max, and a texture shrunk much more than that on screen
    /// glitters at its edges as it turns. Cut it again from the source if it
    /// is ever drawn much bigger.
    enum AcornArt {
        static let texture: SKTexture? = UIImage(named: "acorn").map(SKTexture.init(image:))

        /// Measured off the 640-pixel square: how far the acorn reaches from
        /// the middle of the square at the most, and at the least, whichever
        /// way it is turned.
        static let pixels: CGFloat = 640
        static let reach: CGFloat = 293
        static let core: CGFloat = 205
    }

    /// A bone strapped under a red and white parachute (`ParachuteBone.png`,
    /// Dec 2026): the bonus the squadron brings in.
    ///
    /// Filed at 256 pixels square from Matt's 640
    /// (`Art/bone_parachute_source.png`), for the same reason as the acorn:
    /// it is drawn 60 points square, about 215 pixels on a Pro Max.
    enum BoneArt {
        static let texture: SKTexture? = UIImage(named: "bone_parachute").map(SKTexture.init(image:))

        /// Measured off the 640-pixel square, from its top left: the middle of
        /// the bone, and the middle of the canopy's rim, which the cords hang
        /// from.
        static let pixels: CGFloat = 640
        static let bone = CGPoint(x: 320, y: 512)
        static let rim = CGPoint(x: 320, y: 293)
    }


    /// Benny losing his temper, and the face he settles into afterwards.
    ///
    /// Cut by `Art/CutAngry.swift`, which hangs all seven poses — six angry frames
    /// and the serious one — from the rocket's nose cone. The sheet draws the craft
    /// sinking twenty-four pixels across the six and snapping back eighteen on the
    /// last, which is both a visible fault and exactly the shape a registration bug
    /// takes; it is taken out there and a recoil is put back here, where it can be
    /// shaped.
    enum AngerArt {
        /// Six frames: tongue-out happy, through gritted teeth, to a burst of anger
        /// over his head.
        static let frames: [SKTexture] = numberedTextures("benny_angry")

        /// Mouth closed, eyes forward. What the flying phase is played on.
        static let serious: SKTexture? = UIImage(named: "benny_serious").map(SKTexture.init(image:))

        /// Printed by the cutter, and shared by all seven — they are installed on
        /// one common canvas, which is the whole point of registering them.
        static let aspect: CGFloat = 1.7090
        static let nose = CGPoint(x: 608.0 / 699.0, y: 1 - 321.0 / 409.0)

        /// How wide these are drawn against the launch sheet's flight pose.
        ///
        /// Measured on the nose cone, the one feature that is the same object in
        /// all of them: it is 0.13947 of the launch canvas and 0.13877 of this one.
        /// Half a percent, so this changes almost nothing — but it is the number
        /// that would matter if either sheet were ever recropped, and guessing it
        /// is how Benny ends up a different size mid-shot.
        static let widthInFlyFrames: CGFloat = 1.0050
    }


    /// The rocket pitched up and down, for phase two's lane changes.
    ///
    /// Borrowed from the launch: three of the climb's poses on the way to
    /// level (about 4°, 12° and 22° nose up) and three of the dive's (about
    /// 5°, 10° and 22° nose down), all cut by `Art/CutLaunch.swift` from the
    /// one flight sheet at one scale. The nearly level ones are for the end of
    /// the level-off, so the nose comes down in steps rather than one 12°
    /// jump. The dive's is drawn dead level, so the game turns it 5° nose down
    /// itself (`Pose.tilt`) to match the climb's.
    ///
    /// CutLaunch centres each pose on its canvas by its outline, which is right
    /// for the launch clip and wrong here — swapped in place, those would move
    /// the rocket about. So every pose hangs from its porthole instead, at the
    /// anchor that puts the porthole exactly where the serious pose's is. The
    /// porthole is the same object in every drawing and sits about where a
    /// pitching rocket would turn.
    ///
    /// Measured and printed by `Art/measure_lane_poses.py`; rerun it after
    /// recutting the flight sheet or the serious pose.
    ///
    /// All six have his happy face, tongue out, where the flying phase is
    /// played on the serious one. Over a lane change that reads as him
    /// enjoying the swoop; if it reads as a change of mood instead, the fix is
    /// the six poses redrawn with his mouth shut (and the script rerun), not
    /// code.
    enum LaneArt {
        struct Pose {
            let texture: SKTexture
            /// Where the drawing hangs from, as a fraction of its canvas.
            let anchor: CGPoint
            /// Its canvas's width against the climb canvas, at the same scale.
            let widthInFlyFrames: CGFloat
            /// How far the game turns the drawing, in radians, nose up
            /// positive: for an angle the sheet doesn't have. The anchor allows
            /// for it, so the porthole still lands where the others' do.
            let tilt: CGFloat
        }

        /// Nearly level, shallow, steep. A direction missing any of them is
        /// left empty, and the lane change falls back to tilting the serious
        /// pose.
        static let up: [Pose] = complete([
            pose(fly(5), anchor: CGPoint(x: 0.9032, y: 0.3724), widthInFlyFrames: 1.0000),
            pose(fly(4), anchor: CGPoint(x: 0.9023, y: 0.4000), widthInFlyFrames: 1.0000),
            pose(fly(3), anchor: CGPoint(x: 0.8970, y: 0.4337), widthInFlyFrames: 1.0000),
        ])
        static let down: [Pose] = complete([
            pose(load("launch_dive_4"), anchor: CGPoint(x: 0.8990, y: 0.3484), widthInFlyFrames: 1.0148, tilt: -5),
            pose(load("launch_dive_3"), anchor: CGPoint(x: 0.8901, y: 0.3240), widthInFlyFrames: 1.0148),
            pose(load("launch_dive_2"), anchor: CGPoint(x: 0.8526, y: 0.3066), widthInFlyFrames: 1.0148),
        ])

        /// For `ArtWarmer`'s flight stage, so the first lane change doesn't
        /// stall on a texture upload.
        static var textures: [SKTexture] { (up + down).map(\.texture) }

        private static func complete(_ poses: [Pose?]) -> [Pose] {
            let found = poses.compactMap { $0 }
            return found.count == poses.count ? found : []
        }

        /// `tilt` is in degrees here, as the script prints it.
        private static func pose(_ texture: SKTexture?, anchor: CGPoint, widthInFlyFrames: CGFloat,
                                 tilt: CGFloat = 0) -> Pose? {
            texture.map {
                Pose(texture: $0, anchor: anchor, widthInFlyFrames: widthInFlyFrames,
                     tilt: tilt * .pi / 180)
            }
        }

        /// The climb poses are loaded already, from their atlas.
        private static func fly(_ index: Int) -> SKTexture? {
            LaunchArt.flyFrames.indices.contains(index) ? LaunchArt.flyFrames[index] : nil
        }

        /// The dive poses are plain image sets. Nil for a name that isn't
        /// there, for the reason `LaunchArt.load` gives.
        private static func load(_ name: String) -> SKTexture? {
            UIImage(named: name).map(SKTexture.init(image:))
        }
    }

}
