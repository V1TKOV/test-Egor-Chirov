"""Linux portal contracts and synthetic GStreamer input. No real input or desktop capture."""
import io
import sys
import time
import unittest

import handpanel as hp

try:
    if sys.platform.startswith("linux"):
        sys.path.append("/usr/lib/python3/dist-packages")
    import gi
    gi.require_version("Gst", "1.0")
    from gi.repository import GLib, Gst
except (ImportError, ValueError):
    Gst = None


@unittest.skipUnless(Gst, "requires GStreamer GI bindings")
class PortalTests(unittest.TestCase):
    def test_scaled_capture_and_pointer(self):
        Gst.init(None)
        with hp.PortalScreen(True, True, 720) as screen:
            screen.GLib, screen.Gst = GLib, Gst
            screen.logical = (1920, 1080)
            screen.start_capture("videotestsrc is-live=true pattern=ball")
            self.assertTrue(screen.ready.wait(4))
            a = screen.read_jpeg()
            self.assertEqual(hp.Image.open(io.BytesIO(a)).size, (720, 404))
            time.sleep(0.2)
            self.assertNotEqual(a, screen.read_jpeg())
            self.assertEqual(screen.size(), (1920, 1080))
            screen.node, screen.session = 17, "/test"
            events = []
            screen.dbus = lambda interface, name, params: events.append((name, params.unpack()))
            try:
                screen.click(512, 123)
                self.assertEqual(events, [
                    ("NotifyPointerMotionAbsolute", ("/test", {}, 17, 512.0, 123.0)),
                    ("NotifyPointerButton", ("/test", {}, 272, 1)),
                    ("NotifyPointerButton", ("/test", {}, 272, 0)),
                ])
                screen.control = False
                screen.click(9, 8)
                self.assertEqual(len(events), 3)
            finally:
                screen.session = None


if __name__ == "__main__":
    unittest.main()
