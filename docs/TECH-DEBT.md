# Tech debt

Things worth fixing, with what they cost today and what fixing them involves.
Newest findings at the top of each section. When one is done, delete it rather
than marking it done — git remembers.

## Correctness

### The world and Benny move at different points in a frame
`GameScene.update` scrolls the ground and every obstacle; SpriteKit moves Benny
afterwards, in the physics step. On a normal frame the gap between the two is
invisible. On a long one the obstacle lurches toward him while he is still at
last frame's height, and the jump arc's actions swap in a pose's hitbox in
between — including `jump_1`, whose box has no lift at all. A contact fires
against something he has already cleared.

A hit is now judged at the end of every frame, against what the frame will
draw (`GameScene.obstacleUnderDog`), so neither a contact fired mid-step nor one
that arrives a frame late can end a run any more. The ordering problem
underneath is still there: on a long frame the world still jumps further toward
him than he has moved. The lab measures what that costs: across the H cases a
hitch takes up to about a point of daylight off a jump (1.02pt at worst over
three runs in Dec 2026, varying from run to run). That is enough to turn
`J-STUMP-RC-M`, a clear with 0.32pt to spare, into a hit at `f42+100ms`, and in
one run `J-BUSH-RC-M` (0.60pt) at `f50+50ms`. The build before the fitted
hitboxes recorded the first of those as a hit too. `check.py` warns rather than
fails when a hitch costs no more than `HITCH_DAYLIGHT` (1.5pt); fixing this is
what would let it fail again.

The fix is to move the world after the physics, in `didSimulatePhysics`, so an
obstacle can never advance toward Benny within a frame in which he has not
moved. Tried and rejected: capping physics and actions with `physicsWorld.speed`
and `scene.speed`, which made it worse (13 failures, from 8) because the two
scale separately and introduce a fresh desync.

### Phase two has no automated coverage at all
The lab's case families are J (jumps), D (ducks), L (landings and sequences),
T (clear windows), H (hitches) and C (whole courses). Every one of them stops
before the dog house. The launch clip, the rocket, the flight and the standoff —
everything from score 100 onward — is tested by playing it and nothing else.
`courses.sh` stops at 60 and the C cases at 50.

## Performance

### The title page's artwork is four times the size it is drawn at
`title_art`, `settings_card` and `about_card` are 6 MB each once decoded, and
`about_header` another 2 MB. They are drawn at a fraction of that. Benny's
gameplay frames went through exactly this exercise in Nov 2026 — 129 MB down to
33 — and the same treatment applies here, with the same rollback discipline
(`Art/benny_fullres`).

### The repository carries 150 MB of source art
`Art/` holds the sheets every cutter reads, some of them 27 MB each, plus two
full rollback copies (`benny_fullres`, `benny_slide_source_previous`). Every
clone pays for all of it. Worth considering Git LFS, or moving the sheets out of
the repo and leaving the cutters to fetch them.

## Accessibility

### No Dynamic Type anywhere
Every font in the app is `\.system(size:)` with a hardcoded point value — 13 of
them in `LeaderboardView` alone — and rows have fixed heights. Turning up the
text size in iOS Settings changes nothing. Defensible for a landscape arcade
game built on fixed proportions, but the leaderboard is mostly text and is the
one screen where it reads as an oversight. Fixing it means scalable fonts and
letting row heights grow.

## Testing

### A baseline recorded on a busy machine bakes in noise
`--record` will happily write a `FLAKY` outcome, which the Linux gate then
rejects — that is how it was caught, after a record run on a Mac that had been
building all day. `check.py --record` should refuse to write a baseline when the
run dropped frames or produced a flaky case, rather than leaving the gate to
notice later.

### Course cases are hard gates but are the most environment-sensitive thing in the suite
The C family plays whole courses with a bot at 60 fps for 90 seconds each.
They pass on a quiet machine and wobble on a loaded one. Either they should warn
rather than fail, or `validate.sh` should refuse to run them when pacing is
already poor.

### The simulator workflow only runs when a PR is labelled
`ci-simulator.yml` is gated on the `run-simulator` label, left over from its
trial. Nothing enforces that the lab has been run before a merge; the Linux gate
only checks numbers read from the source.

## Release

### Version and build numbers are bumped by hand
Two fields in the Xcode target, easy to forget, and a build number collision is
only discovered at upload. `agvtool`, or a script, or a CI step.

### Nothing automatically checks a release build before it ships
The lab runs Debug. The first time Release is exercised end to end is the
archive, by hand, minutes before upload.
