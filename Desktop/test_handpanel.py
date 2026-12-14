"""Offline regression tests. No desktop permissions, Wi-Fi or real input."""
import io
import secrets
import socket
import struct
import threading
import unittest
import http.client
from types import SimpleNamespace
from unittest.mock import patch

import handpanel as hp


class ScreenTests(unittest.TestCase):
    def test_primary_and_second_monitor(self):
        monitors = [{}, dict(left=-640, top=0, width=640, height=480),
                    dict(left=0, top=0, width=800, height=600, is_primary=True)]
        capture = SimpleNamespace(monitors=monitors)
        self.assertEqual(hp.choose_monitor(capture, None), (monitors[2], True))
        self.assertEqual(hp.choose_monitor(capture, 1), (monitors[1], False))
        with self.assertRaises(ValueError):
            hp.choose_monitor(capture, 0)

    def test_recovers_when_first_capture_backend_is_black(self):
        capture = SimpleNamespace(grab=lambda m: SimpleNamespace(size=(64, 32), bgra=bytes(64*32*4)))
        with patch.object(hp.sys, "platform", "win32"), patch.object(
                hp.ImageGrab, "grab", return_value=hp.Image.new("RGB", (64, 32), "green")) as grab:
            screen = hp.Screen(capture, {}, True)
            for _ in range(4):
                screen.read()
            self.assertTrue(screen.use_pillow)
            self.assertEqual(screen.read().getpixel((0, 0)), (0, 128, 0))
            self.assertEqual(screen.black, 0)
            other = hp.Screen(capture, {}, False)
            for _ in range(6):
                other.read()
            grab.assert_called_once()

    def test_browser_capture_and_pairing(self):
        with hp.BrowserScreen() as source:
            conn = http.client.HTTPConnection(source.host, timeout=3)
            def post(path, data, origin):
                conn.request("POST", path, data, {"Origin": origin})
                response = conn.getresponse()
                response.read()
                return response.status
            url = "/frame/" + source.token
            origin = "http://" + source.host
            buf = io.BytesIO()
            hp.pattern(1).save(buf, "JPEG")
            jpeg = buf.getvalue()
            self.assertEqual(post(url, jpeg, "https://example.org"), 403)
            self.assertEqual(post("/frame/wrong", jpeg, origin), 403)
            self.assertEqual(post(url, b"not a jpeg", origin), 400)
            self.assertFalse(source.ready.is_set())
            self.assertEqual(post(url, jpeg, origin), 204)
            qr = hp.qrcode.QRCode()
            qr.add_data("offline-test")
            source.show_code(qr)
            headers = {"Origin": origin, "X-Request-QR": "1"}
            conn.request("POST", url, jpeg, headers)
            response = conn.getresponse()
            self.assertEqual(response.status, 200)
            self.assertEqual(response.getheader("Cache-Control"), "no-store")
            self.assertEqual(hp.Image.open(io.BytesIO(response.read())).format, "PNG")
            server, client = socket.socketpair()
            client.settimeout(3)
            aes = hp.AESGCM(secrets.token_bytes(32))
            def run():
                with server:
                    try:
                        hp.stream(server, aes, source, None)
                    except (OSError, EOFError):
                        pass
            thread = threading.Thread(target=run)
            thread.start()
            with client:
                challenge = hp.read_exact(client, 16)
                nonce = secrets.token_bytes(12)
                client.sendall(nonce + aes.encrypt(nonce, struct.pack("!ff", -1, -1), challenge))
                received = hp.read_exact(client, int.from_bytes(hp.read_exact(client, 4), "big"))
                data = aes.decrypt(received[:12], received[12:], challenge + nonce)
                self.assertEqual(data, bytes([0]) + jpeg)
                self.assertIsNone(source.pair_png)
                conn.request("POST", url, jpeg, headers)
                response = conn.getresponse()
                self.assertEqual(response.status, 204)
                self.assertEqual(response.getheader("X-Connected"), "1")
                self.assertEqual(response.read(), b"")
                self.assertEqual(post("/stop/" + source.token, b"", origin), 204)
                self.assertIsNone(source.latest)
                with self.assertRaises(EOFError):
                    source.read_jpeg()
            conn.close()
            thread.join(4)
            self.assertFalse(thread.is_alive())

    def test_encrypted_frames_change(self):
        server, client = socket.socketpair()
        client.settimeout(4)
        aes = hp.AESGCM(secrets.token_bytes(32))

        def sender():
            with server:
                try:
                    hp.stream(server, aes, hp.Screen(None, None, False), None)
                except (EOFError, BrokenPipeError, ConnectionResetError):
                    pass
        thread = threading.Thread(target=sender)
        thread.start()
        samples = []
        with client:
            for _ in range(3):
                challenge = hp.read_exact(client, 16)
                nonce = secrets.token_bytes(12)
                request = nonce + aes.encrypt(nonce, struct.pack("!ff", -1, -1), challenge)
                client.sendall(request)
                length = int.from_bytes(hp.read_exact(client, 4), "big")
                frame = hp.read_exact(client, length)
                data = aes.decrypt(frame[:12], frame[12:], challenge+nonce)
                self.assertEqual(data[0], 0)
                image = hp.Image.open(io.BytesIO(data[1:]))
                self.assertEqual(image.size, (960, 540))
                samples.append(image.getpixel((18, 270)))
        thread.join(5)
        self.assertFalse(thread.is_alive())
        self.assertGreater(min(samples[0]), 220)
        self.assertLess(samples[-1][0], 100)


if __name__ == "__main__":
    unittest.main()
