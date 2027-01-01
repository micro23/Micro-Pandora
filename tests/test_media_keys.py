"""Exercise the desktop player's actual GDBus methods without touching the user bus."""

import os
from queue import Queue
from threading import Event
import unittest
from unittest.mock import Mock, patch

from test_native_pandora import STATION, playback_item
from native_pandora_bridge import PlaybackBridge

try:
    import gi
    gi.require_version("GioUnix", "2.0")
    from gi.repository import Gio, GioUnix, GLib
except (ImportError, ValueError):
    Gio = None
else:
    import native_pandora_mpris as media
    # The real Quickshell helper owns a separate process. During unittest
    # discovery, a preceding offscreen Qt fixture can keep GLib's default
    # context on the main thread and starve the media-key worker.
    os.environ.setdefault("QT_NO_GLIB", "1")


def endpoint(read_fd, write_fd):
    stream = Gio.SimpleIOStream.new(GioUnix.InputStream.new(read_fd, True),
                                    GioUnix.OutputStream.new(write_fd, True))
    return Gio.DBusConnection.new_sync(stream, None, Gio.DBusConnectionFlags.NONE)


@unittest.skipUnless(Gio, "Omarchy GIO bindings unavailable")
class MediaKeyTests(unittest.TestCase):
    def setUp(self):
        # Two pipes carry real D-Bus messages. Only name ownership is stubbed.
        a, b = os.pipe()
        c, d = os.pipe()
        self.client, self.server = endpoint(a, d), endpoint(c, b)
        # Closing one end also closes the peer.
        self.addCleanup(self.client.close_sync)

        def own(bus_type, name, flags, acquired, *_):
            acquired(self.server, name)
            return 42

        self.own = self.enterContext(patch.object(Gio, "bus_own_name", side_effect=own))
        self.release = self.enterContext(patch.object(Gio, "bus_unown_name"))
        self.commands = Queue()
        self.desktop = media.MediaKeys(lambda *args: self.commands.put_nowait(args))
        self.addCleanup(self.desktop.close)
        self.enterContext(patch("native_pandora_bridge.Thread"))
        self.radio = Mock(session="private")
        self.radio.select.return_value = playback_item()
        self.bridge = PlaybackBridge(self.radio, lambda kind, data: self.desktop.update(data) if kind == "state" else None)
        self.addCleanup(self.bridge.close)
        self.bridge.stations = {STATION: "Station"}
        self.bridge.snapshot()
        self.assertIsNone(self.desktop.thread)
        self.bridge.command("play", STATION)
        self.bridge.audio_event("progress", self.bridge.generation, 350)
        self.sync()
        self.assertEqual(self.own.call_args.args[:2], (Gio.BusType.SESSION, "org.mpris.MediaPlayer2.micro_pandora"))

    def sync(self):
        done = Event()
        GLib.idle_add(done.set)
        self.assertTrue(done.wait(2), "Desktop player loop stalled")

    def call(self, method, args=None, interface=None):
        return self.client.call_sync(None, media.PATH, interface or media.PLAYER, method, args, None,
                                     Gio.DBusCallFlags.NONE, 2000).unpack()

    def properties(self, interface=None):
        return self.call("GetAll", GLib.Variant("(s)", (interface or media.PLAYER,)), media.PROPERTIES)[0]

    def dispatch(self):
        self.bridge.command(*self.commands.get(timeout=1))
        self.sync()

    def test_identity_metadata_position_and_sign_out(self):
        self.assertEqual(self.properties(media.ROOT)["Identity"], "Micro-Pandora")
        self.bridge.audio_event("cover", self.bridge.generation, {"artUrl": "file:///tmp/cover.png"})
        self.sync()
        with patch.object(self.desktop, "_publish") as publish:
            self.bridge.audio_event("progress", self.bridge.generation, 545)
            self.sync()
            publish.assert_not_called()
        props = self.properties()
        self.assertTrue(props["CanControl"] and props["CanGoNext"] and props["CanPause"] and props["CanPlay"])
        self.assertFalse(props["CanSeek"] or props["CanGoPrevious"])
        self.assertEqual(props["Position"], 545000)
        self.assertEqual(props["Metadata"], {
            "mpris:trackid": "/org/mpris/MediaPlayer2/track/native_1", "mpris:length": 2000000,
            "mpris:artUrl": "file:///tmp/cover.png", "xesam:title": "Fixture track",
            "xesam:artist": ["Fixture artist"], "xesam:album": "",
        })
        self.radio.session = None
        self.bridge.snapshot()
        self.sync()
        self.release.assert_called_once_with(42)
        self.assertFalse(self.desktop.registrations)
        with self.assertRaises(GLib.Error):
            self.call("Next")

    def test_pause_resume_toggle_stop_and_play_with_no_window(self):
        for method, status in [("Pause", "Paused"), ("Play", "Playing"), ("PlayPause", "Paused"),
                               ("Stop", "Stopped")]:
            self.call(method)
            self.dispatch()
            self.assertEqual(self.properties()["PlaybackStatus"], status)
        self.call("Play")
        self.dispatch()
        self.assertEqual(self.radio.select.call_count, 2)
        self.bridge.audio_event("progress", self.bridge.generation, 150)
        self.sync()
        self.assertEqual(self.properties()["PlaybackStatus"], "Playing")

    def test_desktop_receives_status_changes_without_polling(self):
        # Draining the GLib idle queue does not drain the D-Bus worker. Wait
        # for a reply on the same connection before observing the next change.
        self.assertEqual(self.properties()["PlaybackStatus"], "Playing")
        changes = Queue()

        def watch(connection, message, incoming, data):
            if incoming and message.get_member() == "PropertiesChanged":
                changes.put(message.get_body().unpack())
            return message

        self.addCleanup(self.client.remove_filter, self.client.add_filter(watch, None))
        self.call("Pause")
        self.dispatch()
        self.assertEqual(changes.get(timeout=1), (media.PLAYER, {"PlaybackStatus": "Paused"}, []))
        self.assertTrue(self.commands.empty())

    def test_next_uses_track_guard_and_respects_ad_restriction(self):
        self.radio.event.return_value = playback_item(index=2)
        self.call("Next")
        self.call("Next")
        self.dispatch()
        self.dispatch()
        self.radio.event.assert_called_with("skip", playback_item(), 350)
        self.assertEqual(self.bridge.generation, 2)
        self.bridge._start(playback_item("AudioAdItem", 3))
        self.sync()
        self.assertFalse(self.properties()["CanGoNext"])
        self.call("Next")
        with self.assertRaises(GLib.Error):
            self.call("Previous")
        self.assertTrue(self.commands.empty())

    def test_volume_is_bounded_and_updates_the_same_stream(self):
        for number, level in [(0.45, 0.45), (1.25, 1.0), (-1.0, 0.0)]:
            self.call("Set", GLib.Variant("(ssv)", (media.PLAYER, "Volume", GLib.Variant("d", number))),
                      media.PROPERTIES)
            self.dispatch()
            self.assertEqual(self.bridge.requested_volume, level)
            self.bridge.audio_event("volume", self.bridge.generation, (level, level))
            self.sync()
            self.assertEqual(self.properties()["Volume"], level)
