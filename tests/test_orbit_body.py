"""The atlas uses a fixed-axis rotation of the full spherical model."""
import importlib.util
import math
from pathlib import Path
import unittest

SOURCE = Path(__file__).resolve().parents[1]/"portable/bake_orbit_rotation.py"
SPEC = importlib.util.spec_from_file_location("orbit_body",SOURCE)
orbit = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(orbit)


class OrbitBodyTests(unittest.TestCase):
    def test_front_normal_rolls_onto_different_latitudes_not_longitudes(self):
        sample = lambda angle: orbit.project(0,0,1,angle)
        self.assertAlmostEqual(sample(0)[1],.5)
        self.assertAlmostEqual(sample(math.pi/2)[1],0)
        self.assertAlmostEqual(sample(math.pi)[1],.5)
        self.assertAlmostEqual(sample(3*math.pi/2)[1],1)
        self.assertAlmostEqual(sample(math.tau)[1],.5)
        self.assertAlmostEqual(sample(0)[0],sample(math.tau)[0])

    def test_local_x_does_not_move_when_the_other_coordinates_roll(self):
        # A point on the actual tilted X axis cannot orbit away from it.
        vectors = [orbit.body_point(orbit.TILT_C,orbit.TILT_S,0,math.cos(a),math.sin(a))
                   for a in (.0,.42,math.pi/2,math.pi,math.tau)]
        self.assertTrue(all(abs(y)<1e-12 and abs(z)<1e-12 for _,y,z in vectors))
        self.assertTrue(all(x==vectors[0][0] for x,_,_ in vectors))

    def test_four_seconds_at_release_speed_moves_near_side_landmarks(self):
        angle=4*math.tau/48
        first=orbit.project(0,0,1,0)
        next_=orbit.project(0,0,1,angle)
        self.assertAlmostEqual(first[0],next_[0])
        self.assertAlmostEqual(first[1]-next_[1],1/6)


if __name__ == "__main__":
    unittest.main()
