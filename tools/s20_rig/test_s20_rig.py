import unittest

import numpy as np
from scipy.spatial import ConvexHull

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

    def test_bend_spreads_while_shoulder_and_collar_stay_seated(self):
        before, _ = motion._clearance_pose(rig.HOLD_START)
        after, _ = motion.pose_at_authored(rig.HOLD_START)
        old, new = (v[rig.SHOULDER_ID].reshape(-1,rig.RING_SIZE,3) for v in (before,after))
        self.assertTrue(np.array_equal(old[:rig.ANCHOR+1],new[:rig.ANCHOR+1]))
        self.assertTrue(np.array_equal(old[-5:],new[-5:]))
        for bone in rig.HEAD:
            self.assertTrue(np.array_equal(before[bone],after[bone]))

        def largest_turn(rings):
            spans = rig.unit(np.diff(rings.mean(axis=1),axis=0))
            angles = np.arccos(np.clip((spans[:-1]*spans[1:]).sum(axis=1),-1.,1.))
            return angles[rig.ANCHOR-1:].max()

        self.assertLess(largest_turn(new),.82*largest_turn(old))

    def test_head_keeps_fire_timing_and_two_second_horn_excursion(self):
        times = np.arange(1921)/240.
        track = rig.INTERP([motion.warp(t) for t in times])
        active = track[(times>=1.96)&(times<=3.24),:3]
        self.assertTrue(np.allclose(active,rig.PEAK,atol=1.e-12,rtol=0))
        horn = np.vstack([rig.VERTS[k] for k in rig.HEAD if rig.PARTS[k]["material"]=="horn"])
        hull = ConvexHull(rig.VERTS["P01-001"][:,:2]).equations
        outside = []
        for t, row in zip(times, track):
            rotate = rig.rz(row[3]) @ rig.ry(-row[4])
            points = row[:3] + (horn-rig.BASE_MOUTH) @ rotate.T
            if (points[:,:2] @ hull[:,:2].T+hull[:,2]).max()>1.e-4:
                outside.append(t)
        self.assertTrue(outside)
        self.assertLessEqual(outside[-1]-outside[0],2.0)


if __name__ == "__main__":
    unittest.main()
