#!/usr/bin/env python3
"""Tests for the hitbox tools themselves: check.py, the source reader and the gate.

    python3 Tools/hitbox-lab/test_hitbox_tools.py

check.py is fed synthetic lab records, so a broken checker is caught without
a simulator. The gate is fed the real source with one number changed at a
time, to prove each rule actually fires. Standard library only.
"""
import contextlib
import io
import json
import os
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
sys.path.insert(0, HERE)

import check  # noqa: E402
import gate  # noqa: E402
from hitbox_source import JUMP_PIECES, SourceError, load_world  # noqa: E402
from timing_model import Model as TimingModel, lengthened, report  # noqa: E402


# --- check.py -----------------------------------------------------------------------

def case(cid, outcome='CLEAR', **kw):
    r = {'id': cid, 'outcome': outcome, 'runs': [outcome], 'd': 100.0, 'notes': [], 'shots': []}
    r.update(kw)
    return r


def frame(n, pose='run_0', paw=0.0, grounded=True, floor=0.0):
    return {'frame': n, 'pose': pose, 'paw': paw, 'grounded': grounded,
            'box': {'top': 56.8, 'back': -33.9, 'front': 36.7, 'floor': floor}}


def good_jump_trace(start=0, landing=None):
    """A clean jump: jump_0..jump_9 airborne with the box lifted, then grounded."""
    trace = [frame(start, 'run_0')]
    for i in range(10):
        trace.append(frame(start + 1 + i * 6, f'jump_{i}', paw=40.0, grounded=False, floor=8.0))
    end = start + 62
    trace.append(frame(end, 'run_0'))
    return trace, end


def dive_trace(trigger='jump_4', landing=40, after=16):
    """A jump dived out of on `trigger`: the arc up to that pose, jump_7 held all
    the way down, touchdown at `landing`, then `after` frames of running."""
    trace = [frame(0, 'run_0')]
    for i in range(int(trigger.split('_')[1]) + 1):
        trace.append(frame(1 + i * 4, f'jump_{i}', paw=60.0, grounded=False, floor=8.0))
    trace += [frame(f, 'jump_7', paw=30.0, grounded=False, floor=3.0)
              for f in range(trace[-1]['frame'] + 1, landing)]
    trace += [frame(f, 'run_0') for f in range(landing, landing + after)]
    return trace


def healthy_run():
    """Every case the invariants need, all well behaved."""
    run = {}
    audit, _ = good_jump_trace()
    run['L-0-JUMP'] = case('L-0-JUMP', 'DONE', trace=audit)
    run['L-2-CADENCE'] = case('L-2-CADENCE', 'DONE', apexes=[144.0, 144.5, 143.8, 144.2, 144.1])
    run['L-3-MIDAIR-jump_2'] = case('L-3-MIDAIR-jump_2', 'DONE', apexes=[144.0])
    land = [frame(n, paw=0.0) for n in range(55, 75)]
    land[3]['paw'] = -1.5
    run['L-1-LANDING'] = case('L-1-LANDING', 'DONE', trace=land, landingFrame=57)
    for cid in ('L-4-JUMP-ON-T+0', 'L-4-JUMP-ON-T+1'):
        first, end = good_jump_trace()
        second, _ = good_jump_trace(end)
        run[cid] = case(cid, 'DONE', trace=first + second[1:], landingFrame=end)
    slide, _ = good_jump_trace()
    run['L-6-JUMP-OUT-OF-SLIDE'] = case('L-6-JUMP-OUT-OF-SLIDE', 'DONE', trace=slide)
    run['J-LOG-TOP'] = case('J-LOG-TOP')
    run['J-LOG-LC-H'] = case('J-LOG-LC-H', 'HIT', hitFrame=4)
    for cid in check.DIVES:
        trigger = cid.rsplit('-', 1)[1]
        run[cid] = case(cid, 'DONE', trace=dive_trace(trigger), landingFrame=40, apexes=[120.0])
    saved = dive_trace(after=0) + [frame(40, 'jump_7'), frame(41, 'slide_1'), frame(42, 'slide_3')]
    run['L-11-DIVE-THEN-SLIDE'] = case('L-11-DIVE-THEN-SLIDE', 'DONE', trace=saved, landingFrame=40, apexes=[120.0])
    for o in (0, 1):
        cid = f'L-12-JUMP-ON-DIVE-LANDING-T+{o}'
        second, _ = good_jump_trace(40)
        run[cid] = case(cid, 'DONE', trace=dive_trace(after=0) + second, landingFrame=40, apexes=[120.0, 144.0])
    run['L-13-DIVE-PAST-LOG'] = case('L-13-DIVE-PAST-LOG', landingFrame=50)
    run['L-14-DIVE-INTO-CLIFF'] = case('L-14-DIVE-INTO-CLIFF', 'GAMEOVER', hitFrame=40)
    return run


def expected_for(run):
    return {cid: {'outcome': r['outcome'], 'hitFrame': r.get('hitFrame'), 'd': r['d']} for cid, r in run.items()}


def checked(run, expected=None, partial=False):
    c = check.Checks()
    with contextlib.redirect_stdout(io.StringIO()):
        if expected is not None:
            check.golden(c, run, expected, partial)
            check.tiers(c, run, expected)
        check.hitches(c, run, partial)
        check.courses(c, run)
        check.invariants(c, run, partial)
    return c


class CheckPy(unittest.TestCase):
    def test_hits_and_clears_agree_with_the_outlines(self):
        run = {'J-A': case('J-A', 'HIT', hitFrame=5, minSep=-1.2, speed=250.0),
               'J-B': case('J-B', 'CLEAR', minSep=3.0, speed=250.0)}

        def judged():
            c = check.Checks()
            check.honest_hits(c, run)
            check.honest_clears(c, run)
            return c
        self.assertEqual(judged().failures, [])
        run['J-A']['minSep'] = 0.4       # a hit with daylight between the outlines
        run['J-B']['minSep'] = -0.6      # a clear that went through
        failures = judged().failures
        self.assertTrue(any('J-A hit something it was touching' in f for f in failures))
        self.assertTrue(any('J-B cleared only what it never touched' in f for f in failures))

    def test_healthy_run_passes(self):
        run = healthy_run()
        c = checked(run, expected_for(run))
        self.assertEqual(c.failures, [])

    def test_changed_outcome_fails(self):
        run = healthy_run()
        exp = expected_for(run)
        run['J-LOG-TOP'] = case('J-LOG-TOP', 'HIT', hitFrame=9)
        self.assertTrue(any('J-LOG-TOP' in f for f in checked(run, exp).failures))

    def test_hit_frame_drift(self):
        run = healthy_run()
        exp = expected_for(run)
        run['J-LOG-LC-H']['hitFrame'] = 5
        c = checked(run, exp)
        self.assertEqual(c.failures, [])
        self.assertTrue(any('one frame later' in w for w in c.warnings))
        run['J-LOG-LC-H']['hitFrame'] = 7
        self.assertTrue(any('hit frame' in f for f in checked(run, exp).failures))

    def test_missing_case_fails_unless_partial(self):
        run = healthy_run()
        exp = expected_for(run)
        del run['J-LOG-TOP']
        self.assertTrue(any('missing' in f for f in checked(run, exp).failures))
        self.assertEqual(checked(run, exp, partial=True).failures, [])

    def test_box_top_moving_fails(self):
        run = healthy_run()
        run['L-0-JUMP']['trace'][4]['box']['top'] = 50.0
        self.assertTrue(any('L-0 box top' in f for f in checked(run).failures))

    def test_double_jump_fails(self):
        run = healthy_run()
        run['L-3-MIDAIR-jump_2']['apexes'] = [144.0, 190.0]
        self.assertTrue(any('no double jump' in f for f in checked(run).failures))

    def test_uneven_apexes_fail(self):
        run = healthy_run()
        run['L-2-CADENCE']['apexes'][2] = 130.0
        self.assertTrue(any('same apex' in f for f in checked(run).failures))

    def test_landing_sink_and_bounce(self):
        run = healthy_run()
        run['L-1-LANDING']['trace'][3]['paw'] = -6.0
        self.assertTrue(any('sinks' in f for f in checked(run).failures))
        run = healthy_run()
        run['L-1-LANDING']['trace'][8]['paw'] = 9.0
        self.assertTrue(any('bounces' in f for f in checked(run).failures))

    def test_run_pose_mid_flight_fails(self):
        run = healthy_run()
        run['L-4-JUMP-ON-T+0']['trace'][-4]['pose'] = 'run_2'
        self.assertTrue(any('keeps its jump poses' in f for f in checked(run).failures))

    def test_flaky_fails(self):
        run = healthy_run()
        run['J-LOG-TOP']['outcome'] = 'FLAKY'
        self.assertTrue(any('flaky' in f for f in checked(run).failures))

    def test_dive_lands_sooner_than_a_jump(self):
        run = healthy_run()
        run['L-10-DIVE-jump_5'].update(trace=dive_trace('jump_5', landing=60), landingFrame=60)
        self.assertTrue(any('L-10-DIVE-jump_5 lands sooner' in f for f in checked(run).failures))

    def test_dive_holds_its_pose(self):
        run = healthy_run()
        next(s for s in run['L-10-DIVE-jump_3']['trace'] if s['frame'] == 25)['pose'] = 'run_2'
        self.assertTrue(any('holds jump_7' in f for f in checked(run).failures))

    def test_dive_without_its_pose_never_came(self):
        run = healthy_run()
        for s in run['L-10-DIVE-jump_1']['trace']:
            if s['pose'] == 'jump_1':
                s['pose'] = 'jump_0'
        self.assertTrue(any('swipe never came' in f for f in checked(run).failures))

    def test_dive_landing_sink_and_double_jump(self):
        run = healthy_run()
        next(s for s in run['L-10-DIVE-jump_5']['trace'] if s['frame'] == 41)['paw'] = -8.0
        self.assertTrue(any('jump_5 sinks' in f for f in checked(run).failures))
        run = healthy_run()
        run['L-10-DIVE-jump_1']['apexes'] = [40.0, 144.0]
        self.assertTrue(any('jump_1 no double jump' in f for f in checked(run).failures))

    def test_saved_slide_plays_on_touchdown(self):
        run = healthy_run()
        for s in run['L-11-DIVE-THEN-SLIDE']['trace']:
            if s['pose'].startswith('slide_'):
                s['pose'] = 'run_0'
        self.assertTrue(any('slides on touchdown' in f for f in checked(run).failures))

    def test_jump_out_of_a_dive_landing(self):
        run = healthy_run()
        next(s for s in run['L-12-JUMP-ON-DIVE-LANDING-T+1']['trace'] if s['pose'] == 'jump_5')['pose'] = 'run_1'
        self.assertTrue(any('T+1 keeps its jump poses' in f for f in checked(run).failures))
        run = healthy_run()
        for s in run['L-12-JUMP-ON-DIVE-LANDING-T+0']['trace']:
            if s['frame'] > 40 and s['pose'] == 'jump_0':
                s['pose'] = 'run_0'
        self.assertTrue(any('T+0 jump starts' in f for f in checked(run).failures))

    def test_dive_past_a_log_and_into_a_cliff(self):
        run = healthy_run()
        run['L-13-DIVE-PAST-LOG'] = case('L-13-DIVE-PAST-LOG', 'HIT', hitFrame=48, landingFrame=50)
        self.assertTrue(any('clears it' in f for f in checked(run).failures))
        run = healthy_run()
        run['L-13-DIVE-PAST-LOG']['landingFrame'] = 57
        self.assertTrue(any('before the jump would have landed' in f for f in checked(run).failures))
        run = healthy_run()
        run['L-14-DIVE-INTO-CLIFF'] = case('L-14-DIVE-INTO-CLIFF', 'DONE')
        self.assertTrue(any('ends the run' in f for f in checked(run).failures))

    def test_missing_dive_case_fails_unless_partial(self):
        run = healthy_run()
        del run['L-11-DIVE-THEN-SLIDE']
        del run['L-10-DIVE-jump_7']
        failures = checked(run).failures
        self.assertTrue(any(f.startswith('L-11-DIVE-THEN-SLIDE') for f in failures))
        self.assertTrue(any(f.startswith('L-10-DIVE-jump_7') for f in failures))
        self.assertEqual(checked(run, partial=True).failures, [])

    def test_tier_rules(self):
        run = healthy_run()
        run['T-log@250-LO-IN'] = case('T-log@250-LO-IN', 'HIT', hitFrame=3)
        run['T-log@250-HI-OUT'] = case('T-log@250-HI-OUT', 'CLEAR')
        c = checked(run, {})
        self.assertTrue(any('T-log@250-LO-IN' in f for f in c.failures))
        self.assertTrue(any('T-log@250-HI-OUT' in w for w in c.warnings))

    def test_hitch_turning_clear_into_hit_fails(self):
        run = healthy_run()
        run['H-J-LOG-TOP@f10+50ms'] = case('H-J-LOG-TOP@f10+50ms', 'HIT', hitFrame=20)
        self.assertTrue(any('H-J-LOG-TOP' in f for f in checked(run).failures))
        run['H-J-LOG-TOP@f10+50ms'] = case('H-J-LOG-TOP@f10+50ms', 'CLEAR')
        self.assertEqual(checked(run).failures, [])

    def test_hitch_on_a_scrape_only_warns(self):
        """A hitch may cost a clear up to HITCH_DAYLIGHT: losing a scrape to
        that is warned about. Costing more fails, and so does a cost the run
        didn't measure."""
        run = healthy_run()
        run['J-LOG-TOP']['minSep'] = 0.3
        run['H-J-LOG-TOP@f10+50ms'] = case('H-J-LOG-TOP@f10+50ms', 'HIT', hitFrame=20, minSep=-0.7)
        c = checked(run)
        self.assertEqual(c.failures, [])
        self.assertTrue(any('H-J-LOG-TOP' in w and 'daylight' in w for w in c.warnings))
        run['H-J-LOG-TOP@f10+50ms']['minSep'] = -4.0
        self.assertTrue(any('H-J-LOG-TOP' in f for f in checked(run).failures))
        del run['H-J-LOG-TOP@f10+50ms']['minSep']
        self.assertTrue(any('H-J-LOG-TOP' in f for f in checked(run).failures))

    def test_course_must_clear(self):
        run = healthy_run()
        run['C-SEED-1'] = case('C-SEED-1', 'HIT', notes=['score 12', 'hit a log at 300'])
        self.assertTrue(any('C-SEED-1' in f for f in checked(run).failures))

    def test_pacing(self):
        with tempfile.TemporaryDirectory() as tmp:
            with open(os.path.join(tmp, 'device.json'), 'w') as fh:
                json.dump({'requestedFPS': 120, 'measuredFPS': 57.2, 'frames': 1000, 'droppedFrames': 30,
                           'simulator': False, 'model': 'iPhone', 'os': '26'}, fh)
            c = check.Checks()
            with contextlib.redirect_stdout(io.StringIO()):
                check.pacing(c, tmp)
            self.assertTrue(any('ran at 120 fps' in f for f in c.failures))
            self.assertTrue(any('dropped' in w for w in c.warnings))
            c = check.Checks()
            with contextlib.redirect_stdout(io.StringIO()):
                check.pacing(c, tmp, lenient=True)
            self.assertEqual(c.failures, [])
            self.assertTrue(any('ran at' in w for w in c.warnings))

    def test_failed_case_ids(self):
        run = healthy_run()
        exp = expected_for(run)
        run['J-LOG-TOP'] = case('J-LOG-TOP', 'HIT', hitFrame=9)
        run['L-2-CADENCE']['apexes'][2] = 130.0
        c = checked(run, exp)
        self.assertEqual(sorted(c.cases), ['J-LOG-TOP', 'L-2-CADENCE'])

    def test_expected_files_are_clean(self):
        for name in ('expected.json',):
            with open(os.path.join(HERE, name)) as fh:
                cases = json.load(fh)['cases']
            self.assertTrue(cases)
            self.assertFalse([k for k, v in cases.items() if v['outcome'] in ('FLAKY', 'NOSCENE', 'NOGROUND')])


# --- The source reader and the gate ---------------------------------------------------

def world_with(file, old, new, count=1):
    def edit(f, text):
        if f != file:
            return text
        if text.count(old) < 1:
            raise AssertionError(f'{old!r} not in {file}')
        return text.replace(old, new, count)
    return load_world(ROOT, edit)


def gate_on(world):
    g = gate.Gate()
    now = gate.snapshot(world)
    gate.safety(g, world, now['timing'])
    changes = gate.baseline(g, now, gate.BASELINE)
    return g, changes


class Source(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.world = load_world(ROOT)

    def test_reads_known_numbers(self):
        w = self.world
        self.assertAlmostEqual(w.const('Layout.worldScale'), 0.8)
        self.assertAlmostEqual(w.const('Layout.jumpHeight'), 129.6)
        self.assertEqual(len(w.const('DogArt.jumpLifts')), w.jump_frames)
        self.assertAlmostEqual(w.gravity, 1350.0)
        self.assertAlmostEqual(w.airtime, 0.8764, places=3)
        self.assertAlmostEqual(w.const('Layout.poseLag'), 2 / 60)
        self.assertAlmostEqual(w.const('Layout.physicsStep'), 1 / 60)
        self.assertEqual(w.pieces['bush'].shape, 'disc')
        self.assertEqual(w.pieces['occupiedBench'].image, w.pieces['bench'].image)
        self.assertAlmostEqual(w.const('ObstacleArt.heightShare'), 0.5)
        self.assertAlmostEqual(w.const('ObstacleArt.maxStretch'), 1.6)
        self.assertEqual(w.pieces['log'].band, (-0.25, 0.05))
        self.assertIsNone(w.pieces['bench'].band)
        # Same-named constants in different types stay apart.
        self.assertNotEqual(w.const('ObstacleArt.clearance'), w.const('Cliff.clearance'))

    def test_bench_is_sized_from_duck_clearance(self):
        w = self.world
        bench = w.pieces['bench']
        underside = bench.low * bench.solid['base'] - (bench.sink - w.const('Layout.dogPlantDepth'))
        self.assertAlmostEqual(underside, w.const('Layout.duckClearance'), places=3)

    def test_renamed_constant_is_named(self):
        with self.assertRaises(SourceError) as e:
            world_with('GameArt.swift', 'static let jumpLifts', 'static let jumpFloorLifts')
        self.assertIn('DogArt.jumpLifts', str(e.exception))

    def test_band_outside_the_drawing_is_refused(self):
        with self.assertRaises(SourceError):
            world_with('ObstacleArt.swift', 'stretchBand: -0.5...0.5', 'stretchBand: -0.6...0.5')

    def test_unreadable_expression_is_named(self):
        with self.assertRaises(SourceError):
            world_with('GameLayout.swift', 'static let jumpHeight: CGFloat = 162 * worldScale',
                       'static let jumpHeight: CGFloat = someFunction(162)')


class Gate(unittest.TestCase):
    def test_current_source_passes(self):
        g, changes = gate_on(load_world(ROOT))
        self.assertEqual(g.failures, [])
        self.assertEqual(changes, [])

    def test_any_number_change_fails_the_baseline(self):
        g, changes = gate_on(world_with('ObstacleArt.swift', 'static let heightJitter: CGFloat = 0.04',
                                        'static let heightJitter: CGFloat = 0.05'))
        self.assertTrue(any('baseline' in f for f in g.failures))
        self.assertEqual([k for k, _, _ in changes], ['source.constants.ObstacleArt.heightJitter'])

    def test_a_lift_out_of_the_body_fails(self):
        g, _ = gate_on(world_with('GameArt.swift', '0.213', '0.900'))
        self.assertTrue(any('box lifts stay' in f for f in g.failures))

    def test_missing_lift_fails(self):
        g, _ = gate_on(world_with('GameArt.swift', '            0.067,   // jump_9  settling      4.8pt\n', ''))
        self.assertTrue(any('one box lift per jump frame' in f for f in g.failures))

    def test_tall_slide_box_fails(self):
        g, _ = gate_on(world_with('GameArt.swift', '0.391', '0.560'))
        self.assertTrue(any('ducked box' in f for f in g.failures))

    def test_shrunk_window_is_called_out(self):
        # Less clearance: every prop is solved taller, every window tighter —
        # by just that much, now the solver measures the window the way hits
        # are judged.
        g, _ = gate_on(world_with('ObstacleArt.swift', 'static let clearance: TimeInterval = 0.185',
                                  'static let clearance: TimeInterval = 0.12'))
        self.assertTrue(any('shrank by more than a frame' in f for f in g.failures))
        self.assertTrue(any('at least 130 ms to jump' in f for f in g.failures))

    def test_cliff_rule(self):
        # Today the 170pt cap binds from about 255 up; lift it and ask for less
        # clearance, and the gaps grow until the rule fires.
        def edit(f, text):
            if f == 'ObstacleArt.swift':
                text = text.replace('static let clearance: TimeInterval = 0.21', 'static let clearance: TimeInterval = 0.10')
                text = text.replace('static let maxGapWidth: CGFloat = 170', 'static let maxGapWidth: CGFloat = 400')
            return text
        g, _ = gate_on(load_world(ROOT, edit))
        self.assertTrue(any('cliff' in f for f in g.failures))

    def test_outline_outside_its_box_fails(self):
        # jump_8's front-bottom corner pushed out past the front of the box.
        g, _ = gate_on(world_with('HitShapes.swift', '[0.3670, 0.0753, 0.3670, 0.7970,',
                                  '[0.4500, 0.0753, 0.3670, 0.7970,'))
        self.assertTrue(any('jump_8: the hit outline is a convex cut of its box' in f for f in g.failures))

    def test_concave_outline_fails(self):
        # The stump's top-right cut pulled inwards into a notch.
        g, _ = gate_on(world_with('HitShapes.swift', '0.4567, 0.8724', '0.3000, 0.8724'))
        self.assertTrue(any('stump: the hit outline is a convex cut of its solid' in f for f in g.failures))

    def test_model_matches_lab_within_a_few_points(self):
        """The model's windows sit within ~8pt of what the lab measured on a
        simulator (plan.json), so it is modelling the same thing."""
        with open(os.path.join(HERE, 'plan.json')) as fh:
            plan = json.load(fh)
        jumps = report(load_world(ROOT))['jumps']
        for key, row in jumps.items():
            lab = plan[key]
            self.assertLess(abs(row['lo'] - lab['winLo']), 8, key)
            self.assertLess(abs(row['hi'] - lab['winHi']), 8, key)


class Model(unittest.TestCase):
    def test_convex_overlap(self):
        from timing_model import Convex, convex_overlap, convex_disc_overlap
        box = Convex.box(0, 0, 10, 10)
        self.assertTrue(convex_overlap(box, 0, 0, box, 5, 5))
        self.assertFalse(convex_overlap(box, 0, 0, box, 10, 0), 'touching along an edge is not a hit')
        # A corner cut away: the boxes around them overlap, the shapes don't.
        cut = Convex([(9, 12), (12, 9), (12, 12)])
        self.assertFalse(convex_overlap(box, 0, 0, cut, 0, 0))
        self.assertTrue(convex_overlap(box, 0, 0, cut, -1.5, -1.5))
        self.assertFalse(convex_disc_overlap(box, 0, 0, 15, 5, 4.5))
        self.assertTrue(convex_disc_overlap(box, 0, 0, 15, 5, 5.5))
        self.assertTrue(convex_disc_overlap(box, 0, 0, 5, 5, 0.5), 'a disc inside overlaps')

    def test_outlines_only_ever_widen_a_window(self):
        """Each outline sits inside its box, so judging by them can only take
        hits away: at the same height, every window is at least as wide as the
        boxes give. Taken at the heights the boxes would size them to, since at
        the outlines' own the boxes leave no window at all."""
        boxes, outlines = TimingModel(load_world(ROOT, shapes=False)), TimingModel(load_world(ROOT))
        for name in JUMP_PIECES:
            for tier in outlines.w.const('ObstacleArt.sizeTiers'):
                height, _ = boxes.solve_height(boxes.w.pieces[name], tier)
                b = boxes.jump_window(boxes.w.pieces[name], tier, height)
                o = outlines.jump_window(outlines.w.pieces[name], tier, height)
                key = f'{name}@{round(tier)}'
                self.assertLessEqual(o.lo, b.lo + 1e-6, key)
                self.assertGreaterEqual(o.hi, b.hi - 1e-6, key)

    def test_the_game_measures_the_window_the_model_finds(self):
        """`game_window` — clearanceWindow's way, a line across each moment's
        overlap — and `jump_window`, bisecting on the lead, find the same edges
        to within the millisecond the first samples at; and every prop comes out
        giving exactly the clearance it was solved for.

        Far edges get a point rather than half of one. Where a corner crosses a
        corner in under a millisecond, the game's samples catch only slivers of
        the overlap and can leave most of a point between them: the log stack's
        far edge at 335 under the Dec 2026 jump, 0.91pt past where a 1/16ms
        sampling puts it (jump_window: 0.20). It errs toward a taller prop, so
        that one comes out about 3ms tighter than asked, never looser."""
        m = TimingModel(load_world(ROOT))
        clearance = m.w.const('ObstacleArt.clearance')
        for name in JUMP_PIECES:
            piece = m.w.pieces[name]
            for tier in m.w.const('ObstacleArt.sizeTiers'):
                height, stretch, slack, _ = m.solve_size(piece, tier)
                near, far = m.game_window(piece, height, tier, stretch)
                w = m.jump_window(piece, tier, height, stretch)
                key = f'{name}@{round(tier)}'
                self.assertAlmostEqual(near, w.lo, delta=0.5, msg=key)
                self.assertAlmostEqual(far, w.hi, delta=1.0, msg=key)
                self.assertAlmostEqual(slack, clearance, delta=1e-4, msg=key)

    def test_lengthening_keeps_the_ends(self):
        """What lies left of the band slides left by half the extra, what lies
        right of it slides right by half, and only the band is stretched — with
        a corner put in wherever an edge crosses either end of it."""
        square = [(-10, 0), (10, 0), (10, 5), (-10, 5)]
        out = lengthened(square, -2, 4, 6)
        self.assertEqual(sorted({round(x, 6) for x, _ in out}), [-13, -5, 7, 13])
        self.assertEqual(len(out), 8)
        self.assertEqual(sorted({round(y, 6) for _, y in out}), [0, 5])

    def test_an_outline_drawn_longer_is_as_long_as_the_drawing(self):
        """Drawn longer, each prop's hit outline reaches exactly as far as its
        ends are moved — by half the extra each, or stretched with the band where
        the band takes in the whole drawing, as the stump's does — stays convex
        and keeps its height. The bush stops being a disc: stretched through its
        middle it isn't one."""
        m = TimingModel(load_world(ROOT))
        h = 60.0
        for name in JUMP_PIECES:
            piece = m.w.pieces[name]
            plain, longer = m.hit_solid(piece, h), m.hit_solid(piece, h, 1.25)
            self.assertEqual(longer[0], 'poly', name)
            points = longer[1].points
            for i in range(len(points)):
                (ax, ay), (bx, by), (cx, cy) = points[i - 2], points[i - 1], points[i]
                self.assertGreaterEqual((bx - ax) * (cy - by) - (by - ay) * (cx - bx), -1e-9, name)
            lo1, hi1 = m._x_extent(longer)
            top1 = max(y for _, y in points)
            if plain[0] == 'poly':
                lo0, hi0 = m._x_extent(plain)
                top0 = max(y for _, y in plain[1].points)
                tolerance = 1e-6
            else:
                _, cx, cy, radius = plain
                lo0, hi0, top0, tolerance = cx - radius, cx + radius, cy + radius, 0.1
            width, extra = h * piece.aspect, 0.25 * h * piece.aspect
            a, b = piece.band[0] * width, piece.band[1] * width

            def moved(x):
                return x - extra / 2 if x <= a else x + extra / 2 if x >= b else a - extra / 2 + (x - a) * (b - a + extra) / (b - a)

            self.assertAlmostEqual(lo1, moved(lo0), delta=tolerance, msg=name)
            self.assertAlmostEqual(hi1, moved(hi0), delta=tolerance, msg=name)
            self.assertAlmostEqual(top1, top0, delta=tolerance, msg=name)

    def test_faster_tiers_grow_part_taller_and_the_rest_longer(self):
        """The opening tier is the height-only answer at the drawing's own
        aspect. A faster one goes ObstacleArt.heightShare of the way up to its
        height-only answer and is drawn just long enough to give the clearance."""
        m = TimingModel(load_world(ROOT))
        share = m.w.const('ObstacleArt.heightShare')
        clearance = m.w.const('ObstacleArt.clearance')
        tiers = m.w.const('ObstacleArt.sizeTiers')
        piece = m.w.pieces['log']
        opening, _ = m.solve_height(piece, tiers[0])
        self.assertEqual(m.solve_size(piece, tiers[0])[:2], (opening, 1.0))
        for tier in tiers[1:]:
            full, _ = m.solve_height(piece, tier)
            height, stretch, slack, clamped = m.solve_size(piece, tier)
            self.assertAlmostEqual(height, opening + share * (full - opening), places=6)
            self.assertGreater(stretch, 1.0)
            self.assertFalse(clamped)
            self.assertAlmostEqual(slack, clearance, delta=1e-4)


if __name__ == '__main__':
    unittest.main(verbosity=1)
