import unittest

import numpy as np

import export_cage as cage
import motion
from nozzle import beam
import rig
import swept_clearance as swept


class CageTests(unittest.TestCase):
    def test_continuous_crossing_with_clear_endpoints(self):
        triangle = np.array([[0., 0., 0.], [1., 0., 0.], [0., 1., 0.]])
        lower = triangle - [0., 0., 1.]
        upper = triangle + [0., 0., 1.]
        self.assertTrue(swept._clear(triangle, lower, triangle, lower, 10))
        self.assertTrue(swept._clear(triangle, upper, triangle, upper, 10))
        self.assertFalse(swept._clear(triangle, lower, triangle, upper, 10))

    def test_rest_and_frozen_anchor_are_exact_f32(self):
        self.assertTrue(np.array_equal(cage.at_sec(0.), cage.CAD_REST))
        self.assertTrue(np.array_equal(cage.at_sec(8.), cage.CAD_REST))
        for time in (.8, 1.72, rig.CLIMAX, 4.2):
            self.assertTrue(np.array_equal(cage.at_sec(time)[:cage.STATIC_ANCHOR],
                                           cage.CAD_REST[:cage.STATIC_ANCHOR]))

    def test_hidden_nostril_containment_is_repaired(self):
        old, _ = motion.unadjusted_pose(1.33)
        now = cage.decode(cage.at_u(1.33).astype(float))
        self.assertEqual(cage.count_inside(old[cage.NOSE], old[cage.NECK][cage.FACETS]), 70)
        self.assertEqual(cage.count_inside(now[cage.NOSE], now[cage.NECK][cage.FACETS]), 0)
        self.assertTrue(np.array_equal(now[cage.NOSE], old[cage.NOSE].astype("<f4").astype(float)))
        self.assertEqual(swept.scan(cage.at_u(1.33).astype(float), cage.at_u(1.33).astype(float))[0], [])

    def test_side_and_lower_armor_keep_their_seats(self):
        for authored_time in (.79, 1.92):
            old, _ = motion.unadjusted_pose(authored_time)
            bad = cage.pack(old).astype(float)
            good = cage.at_u(authored_time).astype(float)
            self.assertTrue(swept.scan(bad, bad)[0])
            self.assertFalse(swept.scan(good, good)[0])

    def test_apex_nozzle_and_rays_unchanged(self):
        old, _ = motion.unadjusted_pose(rig.HOLD_START)
        now = cage.decode(cage.at_u(rig.HOLD_START).astype(float))
        self.assertEqual(beam(cage.decode(cage.pack(old).astype(float))), beam(now))
        result = beam(now)
        self.assertEqual(len(result["proof"]), 129)
        self.assertTrue(all(not hull["intersected_parts"] for hull in result["shape_checks"]))


if __name__ == "__main__":
    unittest.main()
