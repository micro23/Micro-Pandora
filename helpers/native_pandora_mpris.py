"""Expose the selected station to Omarchy's media service over the session bus."""

import math
from queue import Full
from threading import Thread

from gi.repository import Gio, GLib

from native_pandora_pulse import APPLICATION_NAME


ROOT = "org.mpris.MediaPlayer2"
PLAYER = ROOT + ".Player"
NAME = ROOT + ".micro_pandora"
PATH = "/org/mpris/MediaPlayer2"
PROPERTIES = "org.freedesktop.DBus.Properties"
ACTIONS = {"Play": "resume", "Pause": "pause", "PlayPause": "toggle", "Stop": "stop", "Next": "next"}

INTERFACES = Gio.DBusNodeInfo.new_for_xml(f"""
<node>
  <interface name="{ROOT}">
    <method name="Raise"/>
    <method name="Quit"/>
    <property name="CanQuit" type="b" access="read"/>
    <property name="CanRaise" type="b" access="read"/>
    <property name="HasTrackList" type="b" access="read"/>
    <property name="Identity" type="s" access="read"/>
    <property name="SupportedUriSchemes" type="as" access="read"/>
    <property name="SupportedMimeTypes" type="as" access="read"/>
  </interface>
  <interface name="{PLAYER}">
    <method name="Play"/>
    <method name="Pause"/>
    <method name="PlayPause"/>
    <method name="Stop"/>
    <method name="Next"/>
    <method name="Previous"/>
    <method name="Seek"><arg type="x"/></method>
    <method name="SetPosition"><arg type="o"/><arg type="x"/></method>
    <method name="OpenUri"><arg type="s"/></method>
    <signal name="Seeked"><arg type="x"/></signal>
    <property name="PlaybackStatus" type="s" access="read"/>
    <property name="Metadata" type="a{{sv}}" access="read"/>
    <property name="Volume" type="d" access="readwrite"/>
    <property name="Rate" type="d" access="readwrite"/>
    <property name="MinimumRate" type="d" access="read"/>
    <property name="MaximumRate" type="d" access="read"/>
    <property name="Position" type="x" access="read">
      <annotation name="org.freedesktop.DBus.Property.EmitsChangedSignal" value="false"/>
    </property>
    <property name="CanControl" type="b" access="read"/>
    <property name="CanPlay" type="b" access="read"/>
    <property name="CanPause" type="b" access="read"/>
    <property name="CanGoNext" type="b" access="read"/>
    <property name="CanGoPrevious" type="b" access="read"/>
    <property name="CanSeek" type="b" access="read"/>
  </interface>
</node>
""")

IDENTITY = {
    "Identity": GLib.Variant("s", APPLICATION_NAME),
    "CanQuit": GLib.Variant("b", False),
    "CanRaise": GLib.Variant("b", False),
    "HasTrackList": GLib.Variant("b", False),
    "SupportedUriSchemes": GLib.Variant("as", []),
    "SupportedMimeTypes": GLib.Variant("as", []),
}


def metadata(state, art_url):
    if not state["trackId"]:
        return {}
    # Only publish display fields and a local track identifier. Stream URLs
    # and Pandora's playback tokens are private to the native client.
    fields = {
        "mpris:trackid": GLib.Variant("o", PATH + "/track/" + state["trackId"].replace("-", "_")),
        "xesam:title": GLib.Variant("s", state["title"]),
        "xesam:artist": GLib.Variant("as", [state["artist"]] if state["artist"] else []),
        "xesam:album": GLib.Variant("s", state["album"]),
    }
    if state["lengthMs"] > 0:
        fields["mpris:length"] = GLib.Variant("x", state["lengthMs"] * 1000)
    if art_url.startswith("file://"):
        fields["mpris:artUrl"] = GLib.Variant("s", art_url)
    return fields


class MediaKeys:
    def __init__(self, dispatch):
        self.dispatch = dispatch
        self.loop = GLib.MainLoop()
        self.thread = None
        self.last = None
        self.art_url = ""
        self.position = 0
        self.owner = 0
        self.bus = None
        self.registrations = []
        self.track = ""
        self.properties = {
            "CanControl": GLib.Variant("b", True),
            "CanPlay": GLib.Variant("b", True),
            "CanGoPrevious": GLib.Variant("b", False),
            "CanSeek": GLib.Variant("b", False),
            "Rate": GLib.Variant("d", 1.0),
            "MinimumRate": GLib.Variant("d", 1.0),
            "MaximumRate": GLib.Variant("d", 1.0),
            "Volume": GLib.Variant("d", 1.0),
        }

    def update(self, state):
        # Called by the playback thread. Progress is read on demand, never
        # broadcast at FFmpeg's ten updates per second.
        self.position = state["positionMs"] * 1000
        if not state["connected"] or not state["stationPath"]:
            if self.last is not None:
                self.last = None
                self.art_url = ""
                GLib.idle_add(self._release)
            return
        if "artwork" in state:
            self.art_url = state["artwork"].get("artUrl", "")
        key = (state["trackId"], state["status"], state["canGoNext"], state["volume"],
               state["title"], state["artist"], state["album"], state["lengthMs"], self.art_url)
        if key == self.last:
            return
        self.last = key
        if self.thread is None:
            self.thread = Thread(target=self.loop.run, name="mpris", daemon=True)
            self.thread.start()
        GLib.idle_add(self._publish, state, self.art_url)

    def _publish(self, state, art_url):
        self.track = state["trackId"]
        values = {
            "PlaybackStatus": GLib.Variant("s", state["status"]),
            "CanPause": GLib.Variant("b", bool(self.track)),
            "CanGoNext": GLib.Variant("b", state["canGoNext"]),
            "Metadata": GLib.Variant("a{sv}", metadata(state, art_url)),
        }
        if state["volume"] is not None:
            values["Volume"] = GLib.Variant("d", state["volume"])
        changed = {k: v for k, v in values.items() if v != self.properties.get(k)}
        self.properties.update(changed)
        if not self.owner:
            self.owner = Gio.bus_own_name(Gio.BusType.SESSION, NAME, Gio.BusNameOwnerFlags.NONE,
                                          self._export, None, None)
        elif changed and self.bus and not self.bus.is_closed():
            self.bus.emit_signal(None, PATH, PROPERTIES, "PropertiesChanged",
                                 GLib.Variant("(sa{sv}as)", (PLAYER, changed, [])))

    def _export(self, bus, name):
        bus.set_exit_on_close(False)
        self.bus = bus
        for interface in INTERFACES.interfaces:
            self.registrations.append(bus.register_object(PATH, interface, self._call, self._get, self._set))

    def _get(self, bus, sender, path, interface, prop):
        if interface == ROOT:
            return IDENTITY[prop]
        if prop == "Position":
            return GLib.Variant("x", self.position)
        return self.properties[prop]

    def _set(self, bus, sender, path, interface, prop, value):
        number = value.get_double()
        if prop == "Rate":
            return number == 1.0
        if prop != "Volume" or not self.track or not math.isfinite(number):
            return False
        try:
            self.dispatch("volume", max(0.0, min(1.0, number)))
            return True
        except Full:
            return False

    def _call(self, bus, sender, path, interface, method, args, invocation):
        action = ACTIONS.get(method)
        if not action:
            invocation.return_dbus_error("org.freedesktop.DBus.Error.NotSupported", "Unavailable for Pandora radio.")
            return
        try:
            if action != "next" or self.properties["CanGoNext"].get_boolean():
                # Preserve the same stale-track protection as clicking Next.
                self.dispatch(action, self.track if action == "next" else None)
        except Full:
            invocation.return_dbus_error("org.freedesktop.DBus.Error.LimitsExceeded", "Player is busy.")
            return
        invocation.return_value(None)

    def _release(self):
        if self.owner:
            Gio.bus_unown_name(self.owner)
            self.owner = 0
        for registration in self.registrations:
            self.bus.unregister_object(registration)
        self.registrations.clear()
        self.bus = None
        self.track = ""
        self.properties.pop("Metadata", None)

    def close(self):
        if self.thread:
            GLib.idle_add(self._release)
            GLib.idle_add(self.loop.quit)
            self.thread.join(timeout=1)
