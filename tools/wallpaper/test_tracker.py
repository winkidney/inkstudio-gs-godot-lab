import json
import time
import unittest

from tracker import Sender, normalize, synthetic_pose, wide_horizontal


class TrackerTest(unittest.TestCase):
    def test_neutral_clamp_and_mirror(self):
        neutral = (0.5, 0.4, 0.2, 0, 0)
        self.assertEqual(normalize(neutral, neutral), (0, 0, 0, 0, 0))
        self.assertEqual(normalize((0.1, 0.8, 0.4, 2, -2), neutral), (1, -1, 1, 1, -1))

    def test_wide_lateral_continues_past_legacy_limit(self):
        neutral = (0.5, 0.4, 0.1, 0, 0)
        middle = (0.35, 0.4, 0.1, 0, 0)
        near_edge = (0.25, 0.4, 0.1, 0, 0)
        self.assertEqual(normalize(middle, neutral)[0], 1.0)
        self.assertEqual(normalize(near_edge, neutral)[0], 1.0)
        self.assertLess(wide_horizontal(middle, neutral), wide_horizontal(near_edge, neutral))
        self.assertAlmostEqual(wide_horizontal(near_edge, neutral), 2.5 / 2.7)
        self.assertLess(wide_horizontal((0.75, 0.4, 0.1, 0, 0), neutral), 0)

    def test_synthetic_axes_are_independent(self):
        yaw, wide_x = synthetic_pose(0.75)
        self.assertGreater(yaw[3], 0.8)
        self.assertEqual((yaw[0], yaw[4], wide_x), (0, 0, 0))
        pitch, wide_x = synthetic_pose(3.75)
        self.assertLess(pitch[4], -0.8)
        self.assertEqual((pitch[0], pitch[3], wide_x), (0, 0, 0))
        slide, wide_x = synthetic_pose(7)
        self.assertGreater(wide_x, 0.9)
        self.assertEqual(slide[3:], (0, 0))
        self.assertEqual(synthetic_pose(11), (None, None))

    def test_wire_fields_and_loss(self):
        class UDP:
            def sendto(self, packet, destination):
                self.packet = json.loads(packet)
                self.destination = destination

        udp = UDP()
        sender = Sender(udp, 49385)
        sender.send((0, 0.25, 0, 0, 0))
        self.assertEqual(udp.destination, ("127.0.0.1", 49385))
        self.assertEqual(udp.packet["seq"], 1)
        self.assertEqual(udp.packet["y"], 0.25)
        self.assertTrue(udp.packet["valid"])
        sender.send()
        self.assertEqual(udp.packet["seq"], 2)
        self.assertFalse(udp.packet["valid"])
        self.assertNotIn("y", udp.packet)

    def test_debug_packet_preserves_v1_and_fits_receiver(self):
        class UDP:
            def sendto(self, packet, _destination):
                self.packet = packet

        udp = UDP()
        captured = time.time_ns() // 1_000_000
        sender = Sender(udp, 49385, debug=True)
        sender.send((1, -1, 0.123456789123, -0.876543211234, 1),
                    wide_x=0.7320215755, captured_ms=captured, infer_ms=10.432)
        unpacked = json.loads(udp.packet)
        self.assertLessEqual(len(udp.packet), 512)
        self.assertEqual(unpacked["v"], 1)
        self.assertTrue(unpacked["valid"])
        self.assertEqual(unpacked["wide_x"], 0.7320215755)
        self.assertEqual(unpacked["debug"], dict(state="tracking", sample_ms=captured, infer_ms=10.4))
        sender.send(state="locked")
        self.assertEqual(json.loads(udp.packet)["debug"], {"state": "locked"})

        Sender(udp, 49385).send(state="locked", captured_ms=captured, infer_ms=10.432)
        self.assertNotIn("debug", json.loads(udp.packet))
