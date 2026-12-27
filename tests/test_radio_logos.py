"""All logo requests are intercepted before DNS or a real socket."""
from base64 import b64decode
from io import BytesIO
import os
from pathlib import Path
import socket
import sys
from tempfile import TemporaryDirectory
from threading import Event, Thread
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT / "helpers"), str(ROOT / "portable/runtime")]
import radio_logos as logos


FIRST = "https://townsquare.media/site/295/files/2025/01/wpdh-logo.png"
SECOND = "https://somafm.com/img3/deepspaceone-400.png"
PNG = b64decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z/AfAAQAAf8iCjrwAAAAAElFTkSuQmCC")


class Reply(BytesIO):
    def __init__(self, data=PNG, redirect=None, length=None):
        super().__init__(data)
        self.status = 302 if redirect else 200
        self.location = redirect
        self.length = length

    def getheader(self, key):
        return self.location if key == "Location" else None


class RadioLogoTests(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.directory = Path(temp.name) / "station-art"
        self.cache = logos.RadioLogos(self.directory)

    def test_restart_no_network_rechecks_replacement_and_decoder_failure(self):
        with patch.object(logos, "_download", return_value=PNG) as fetch:
            self.assertIsNone(self.cache.local(FIRST))
            self.assertFalse(self.directory.exists())
            path = self.cache.fetch(FIRST)
            self.assertRegex(path.name, r"^[0-9a-f]{64}\.station-image$")
            self.assertEqual(path.read_bytes(), PNG)
            if os.name == "posix":
                self.assertFalse(path.stat().st_mode & 0o077)
            restarted = logos.RadioLogos(self.directory)
            self.assertEqual(restarted.fetch(FIRST), path)
            with patch.object(Path, "open", side_effect=AssertionError("reopened warm hit")):
                self.assertEqual(restarted.local(FIRST), path)
            fetch.assert_called_once_with(FIRST)
            path.write_bytes(b"!" * len(PNG))
            self.assertIsNone(restarted.local(FIRST))
            self.assertEqual(restarted.fetch(FIRST), path)
            restarted.invalidate(FIRST)
            self.assertIsNone(restarted.fetch(FIRST))
            self.assertFalse(path.exists())
            self.assertEqual(fetch.call_count, 2)

    def test_only_approved_requests_and_redirects(self):
        for bad in ("http://somafm.com/img3/a.png", "https://127.0.0.1/a.png", "https://other.invalid/a.png",
                    SECOND + "?token=x", SECOND.replace(".com/", ".com:8443/"), "file:///station.png"):
            with self.subTest(url=bad), patch.object(logos, "_LogoConnection") as make:
                self.assertEqual(logos._download(bad), b"")
                make.assert_not_called()
                make.return_value.getresponse.return_value = Reply(redirect=bad)
                self.assertEqual(logos._download(FIRST), b"")
                self.assertEqual(make.call_count, 1)
        with patch.object(logos, "_LogoConnection") as make:
            make.return_value.getresponse.side_effect = [Reply(redirect=SECOND), Reply()]
            self.assertEqual(logos._download(FIRST), PNG)
            self.assertEqual([args.args[0] for args in make.call_args_list], ["townsquare.media", "somafm.com"])
            request = make.return_value.request.call_args
            self.assertEqual(request.args, ("GET", "/img3/deepspaceone-400.png"))
            self.assertEqual(set(request.kwargs["headers"]), {"Accept", "Connection"})

    def test_transient_heart_redirect_stays_on_the_same_host(self):
        origin = "https://i.iheart.com/v3/catalog/live/1234"
        relative = "/v3/surl/" + "a" * 32 + "?sn=" + "b" * 16 + "&surrogate=" + "c" * 16
        with patch.object(logos, "_LogoConnection") as make:
            make.return_value.getresponse.side_effect = [Reply(redirect=relative), Reply()]
            self.assertEqual(logos._download(origin), PNG)
            requests = make.return_value.request.call_args_list
            self.assertIn("scale%28498%2C0%29", requests[0].args[1])
            self.assertEqual(requests[1].args[1], relative)
            self.assertTrue(all(a.args[0] == "i.iheart.com" for a in make.call_args_list))
        for redirect in (relative + "&unexpected=yes", "https://somafm.com" + relative):
            with patch.object(logos, "_LogoConnection") as make:
                make.return_value.getresponse.return_value = Reply(redirect=redirect)
                self.assertEqual(logos._download(origin), b"")
                self.assertEqual(make.call_count, 1)

    def test_dns_only_connects_to_verified_public_address_with_original_hostname(self):
        private = [(socket.AF_INET, socket.SOCK_STREAM, 6, "", (ip, 443))
                   for ip in ("127.0.0.1", "192.168.1.1", "169.254.169.254", "224.0.0.1", "::1", "fd00::1")]
        public = (socket.AF_INET, socket.SOCK_STREAM, 6, "", ("1.1.1.1", 443))
        with patch.object(logos.ssl, "create_default_context") as tls, \
                patch.object(logos.socket, "getaddrinfo", return_value=private) as lookup, \
                patch.object(logos.socket, "socket") as create:
            client = logos._LogoConnection("somafm.com", logos.monotonic() + 5)
            with self.assertRaises(OSError):
                client.connect()
            create.assert_not_called()
            lookup.return_value = private + [public]
            client.connect()
            sock = create.return_value.__enter__.return_value
            sock.connect.assert_called_once_with(("1.1.1.1", 443))
            tls.return_value.wrap_socket.assert_called_once_with(sock, server_hostname="somafm.com")

    def test_bounded_response_and_dimensions(self):
        for data in (b"<html>not a logo</html>", b"bad", PNG[:26], PNG[:16] + b"\xff" * 8 + PNG[24:],
                     PNG + b"." * logos.MAX_IMAGE):
            with patch.object(logos, "_LogoConnection") as make:
                make.return_value.getresponse.return_value = Reply(data)
                self.assertIsNone(logos.RadioLogos(self.directory).fetch(FIRST))
        with patch.object(logos, "_LogoConnection") as make:
            make.return_value.getresponse.return_value = Reply(length=logos.MAX_IMAGE + 1)
            self.assertIsNone(self.cache.fetch(FIRST))
        self.assertFalse(self.directory.exists())

    def test_header_checks_on_jpeg_and_static_webp(self):
        # The full raster decoder runs later. These are header probes only.
        jpeg = b"\xff\xd8\xff\xe0\x00\x04ab\xff\xc0\x00\x0b\x08\x00\x20\x00\x20\x01\x01\x11\x00\xff\xd9"
        webp = b"RIFF\x16\0\0\0WEBPVP8L\x0a\0\0\0\x2f" + bytes(9)
        for header in (jpeg, webp):
            self.assertTrue(logos._valid_image(BytesIO(header)))
            self.assertFalse(logos._valid_image(BytesIO(header[:-2])))

    def test_download_coalescing_and_disk_budget(self):
        entered, release = Event(), Event()
        results = []

        def held(_):
            entered.set()
            release.wait(3)
            return PNG

        with patch.object(logos, "_download", side_effect=held) as download:
            workers = [Thread(target=lambda: results.append(self.cache.fetch(FIRST))) for _ in range(2)]
            for worker in workers:
                worker.start()
            self.assertTrue(entered.wait(2))
            self.assertIsNone(self.cache.local(FIRST))
            release.set()
            for worker in workers:
                worker.join(3)
            self.assertEqual(results, [self.cache.local(FIRST)] * 2)
            download.assert_called_once()
        with patch.object(logos, "MAX_BYTES", len(PNG)), patch.object(logos, "_download", return_value=PNG):
            self.assertIsNotNone(self.cache.fetch(SECOND))
            self.assertIsNone(self.cache.local(FIRST))
            self.assertEqual(len(list(self.directory.iterdir())), 1)

    def test_offline_throttling_is_in_memory(self):
        with patch.object(logos, "_download", side_effect=TimeoutError) as fetch:
            self.assertIsNone(self.cache.fetch(FIRST))
            self.assertIsNone(self.cache.fetch(FIRST))
            self.assertEqual(fetch.call_count, 1)
            with patch.object(logos, "monotonic", return_value=logos.monotonic() + logos.RETRY_AFTER + 1):
                self.assertIsNone(self.cache.fetch(FIRST))
            self.assertIsNone(logos.RadioLogos(self.directory).fetch(FIRST))
            self.assertEqual(fetch.call_count, 3)
