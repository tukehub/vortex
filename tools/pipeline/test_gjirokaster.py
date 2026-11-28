"""Gjirokastër's pipeline changes on synthetic data: the tower houses trimmed
back to the race road's edge (old_quarters._trim_to_road), the terrain banked
up to a road on a switchback (conform_terrain fill) and the steeper profile
(smooth_elevation max_grade)."""
import math
import unittest

import numpy as np

import old_quarters
from build_city import TrackRef, conform_terrain, smooth_elevation


def _straight(hw_y=10.0, length=400.0, step=2.0):
    x = np.arange(-length / 2, length / 2, step)
    return TrackRef(np.column_stack([x, np.zeros_like(x)]), np.full_like(x, hw_y))


class TrimTest(unittest.TestCase):
    def setUp(self):
        self.ref = _straight()

    def test_far_house_is_kept(self):
        ring = [(0.0, 20.0), (10.0, 20.0), (10.0, 30.0), (0.0, 30.0)]
        self.assertEqual(old_quarters._trim_to_road(ring, self.ref, 9.0), ring)

    def test_house_on_the_kerb_steps_back(self):
        ring = [(0.0, 6.0), (10.0, 6.0), (10.0, 20.0), (0.0, 20.0)]
        out = old_quarters._trim_to_road(ring, self.ref, 9.0)
        self.assertIsNotNone(out)
        self.assertGreaterEqual(min(abs(z) for _, z in out), 9.0 - 1e-6)
        self.assertLessEqual(max(abs(z) for _, z in out), 20.0 + 1e-6)

    def test_house_across_the_road_goes(self):
        ring = [(0.0, -6.0), (10.0, -6.0), (10.0, 6.0), (0.0, 6.0)]
        self.assertIsNone(old_quarters._trim_to_road(ring, self.ref, 9.0))

    def test_house_mostly_on_the_road_goes(self):
        ring = [(0.0, 2.0), (10.0, 2.0), (10.0, 11.0), (0.0, 11.0)]
        self.assertIsNone(old_quarters._trim_to_road(ring, self.ref, 9.0))


class SwitchbackTest(unittest.TestCase):
    """Two legs 50 m apart, the upper one 20 m above the lower, on a slope
    that the DSM's min-filter has dug down to the lower leg's level."""

    def setUp(self):
        x = np.arange(-200.0, 200.0, 2.0)
        upper = np.column_stack([x, np.full_like(x, -25.0)])
        lower = np.column_stack([x[::-1], np.full_like(x, 25.0)])
        xz = np.vstack([upper, lower])
        y = np.concatenate([np.full(len(x), 120.0), np.full(len(x), 100.0)])
        self.ref = TrackRef(xz, y)
        self.n, self.cell, self.x0 = 61, 15.0, -450.0
        self.ground = np.full((self.n, self.n), 98.0, np.float32)

    def height(self, h, x, z):
        return h[int(round((z - self.x0) / self.cell)), int(round((x - self.x0) / self.cell))]

    def test_cut_only_leaves_the_upper_leg_in_the_air(self):
        h = conform_terrain(self.ground.copy(), self.x0, self.x0, self.cell, self.ref, 7.5)
        self.assertLess(self.height(h, 0.0, -30.0), 101.0)

    def test_fill_banks_the_ground_up_to_each_leg(self):
        h = conform_terrain(self.ground.copy(), self.x0, self.x0, self.cell, self.ref, 7.5, fill=True)
        self.assertAlmostEqual(float(self.height(h, 0.0, -30.0)), 119.5, delta=0.6)
        self.assertLessEqual(float(self.height(h, 0.0, 30.0)), 99.5 + 1e-3)


class SteepStreetTest(unittest.TestCase):
    """A straight street climbing at 13 %: the ground under it follows it,
    not the same street 60 m further down."""

    def test_fill_follows_the_street(self):
        x = np.arange(-300.0, 300.0, 2.0)
        ref = TrackRef(np.column_stack([x, np.zeros_like(x)]), 100.0 + 0.13 * x)
        n, cell, x0 = 61, 15.0, -450.0
        ground = np.full((n, n), 40.0, np.float32)
        cut = conform_terrain(ground.copy(), x0, x0, cell, ref, 7.5)
        filled = conform_terrain(ground.copy(), x0, x0, cell, ref, 7.5, fill=True)
        at = lambda h, px, pz: float(h[int(round((pz - x0) / cell)), int(round((px - x0) / cell))])
        self.assertAlmostEqual(at(filled, 0.0, 0.0), 99.5, delta=0.3)
        self.assertAlmostEqual(at(filled, 150.0, 0.0), 100.0 + 0.13 * 150.0 - 0.5, delta=0.3)
        self.assertLess(at(cut, 0.0, 0.0), 40.5)


class GradeTest(unittest.TestCase):
    def test_steeper_profile_keeps_its_climb(self):
        s = np.arange(0.0, 2000.0, 2.0)
        climb = np.clip((s - 600.0) * 0.13, 0.0, 100.0)
        y = np.concatenate([climb, climb[::-1]])
        flat = smooth_elevation(y.copy(), 2.0)
        steep = smooth_elevation(y.copy(), 2.0, 0.135)
        grade = lambda p: float(np.max(np.abs(np.diff(p))) / 2.0)
        self.assertGreater(grade(steep), grade(flat))
        self.assertLess(float(np.max(np.abs(steep - y))), float(np.max(np.abs(flat - y))))
        self.assertTrue(math.isfinite(grade(steep)))


if __name__ == '__main__':
    unittest.main()
