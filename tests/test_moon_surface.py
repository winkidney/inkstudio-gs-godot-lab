"""Architectural splat cells keep the CAD face, not each triangulation half."""
from pathlib import Path
import sys
import unittest

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from moon_surface import rectangular_samples, triangular_samples


class RectangleSamples(unittest.TestCase):
    def test_thin_rail_has_independent_axes_and_no_diagonal_seam(self):
        e = np.array([.6, .8, 0.])
        s = np.array([-.8, .6, 0.])
        start = np.array([.37, -.6, 1.2])
        v = np.array([start, start+2.4*e, start+2.4*e+.082*s, start+.082*s])
        f = np.array([[0,1,2],[0,2,3]])
        pt, n, axis, radii, other = rectangular_samples(v, f, .12)
        self.assertEqual(len(other), 0)
        self.assertEqual(len(pt), 20)
        np.testing.assert_allclose((pt-start)@e, np.linspace(.06,2.34,20), atol=1e-8)
        np.testing.assert_allclose((pt-start)@s,.041,atol=1e-8)
        np.testing.assert_allclose(n[:,2],1,atol=1e-8)
        np.testing.assert_allclose(axis,np.tile(e,(20,1)),atol=1e-8)
        self.assertLess(radii[0,0],radii[1,0])
        self.assertLess(radii[1,1],radii[1,0]*.65)
        self.assertTrue(np.all(radii > 0))

    def test_irregular_face_is_not_replaced_by_an_overhanging_rectangle(self):
        v = np.array([[0,0,0],[3,0,0],[2.1,1.0,0],[0,1,0]],dtype=float)
        f = np.array([[0,1,2],[0,2,3]])
        pt, _, _, _, other = rectangular_samples(v, f, .12)
        self.assertEqual(len(pt),0)
        np.testing.assert_array_equal(other, f)


    def test_nonrectangular_scan_stays_inside_a_sloping_facet(self):
        v = np.array([[0,0,0],[1.8,0,0],[.18,.13,.13]])
        p,n,u,r = triangular_samples(v,np.array([[0,1,2]]),.08)
        self.assertGreater(len(p),16)
        np.testing.assert_allclose(p[:,1],p[:,2],atol=1e-8)
        self.assertTrue(np.all(p[:,0]>.18*p[:,1]/.13))
        self.assertTrue(np.all(p[:,0]<1.8-(1.8-.18)*p[:,1]/.13))
        np.testing.assert_allclose((n*u).sum(axis=1),0,atol=1e-8)
        self.assertTrue(np.all(r>0))


if __name__ == "__main__":
    unittest.main()
