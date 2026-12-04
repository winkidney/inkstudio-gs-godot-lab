import json
import unittest

from tracker import Sender, normalize


class TrackerTest(unittest.TestCase):
    def test_neutral_clamp_and_mirror(self):
        neutral = (0.5, 0.4, 0.2, 0, 0)
        self.assertEqual(normalize(neutral, neutral), (0, 0, 0, 0, 0))
        self.assertEqual(normalize((0.1, 0.8, 0.4, 2, -2), neutral), (1, -1, 1, 1, -1))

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
