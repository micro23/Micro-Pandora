"""Run an isolated Chrome test with local fixtures on a Linux CI desktop."""
import functools
import http.server
import json
import math
import os
from pathlib import Path
import shlex
import socketserver
import struct
import subprocess
import tempfile
import threading
import time
import urllib.parse
import wave
import zlib


def output(*cmd):
    return subprocess.check_output(cmd, text=True, stderr=subprocess.DEVNULL, timeout=8).strip()


def wait(description, check, seconds=30):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        try:
            value = check()
            if value:
                return value
        except (subprocess.CalledProcessError, FileNotFoundError, ValueError):
            pass
        time.sleep(0.25)
    raise AssertionError(description)


def launch(*args):
    return subprocess.Popen(args, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                            stderr=subprocess.DEVNULL, start_new_session=True)


def fixture(path):
    with wave.open(str(path / "fixture.wav"), "wb") as wav:
        wav.setparams((1, 2, 16000, 0, "NONE", "not compressed"))
        wav.writeframes(b"".join(struct.pack("<h", round(3000 * math.sin(i * 0.05)))
                                 for i in range(16000 * 10)))
    def chunk(name, data):
        return struct.pack(">I", len(data)) + name + data + struct.pack(">I", zlib.crc32(name + data))
    header = struct.pack(">2I5B", 128, 128, 8, 2, 0, 0, 0)
    for name, color in (("cover.png", (51, 170, 68)), ("second.png", (180, 50, 70))):
        image = zlib.compress((b"\0" + bytes(color) * 128) * 128)
        (path / name).write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) +
                                  chunk(b"IDAT", image) + chunk(b"IEND", b""))
    for title in ("Micro fixture", "Unrelated fixture"):
        (path / (title.split()[0] + ".html")).write_text("""<!doctype html>
<title>Browser smoke fixture</title><audio src="fixture.wav" controls loop autoplay></audio>
<script>
const player = document.querySelector('audio');
document.addEventListener('keydown', event => { if (event.key === 'r') player.play(); });
let secondary = false;
function update() {
    navigator.mediaSession.metadata = new MediaMetadata({
        title: secondary ? TITLE + ' 2' : TITLE,
        artist: secondary ? 'Second artist' : 'Generated audio',
        album: secondary ? 'Second album' : 'Browser isolation',
        artwork: [{src: new URL(secondary ? 'second.png' : 'cover.png', location.href).href,
                   sizes: '128x128', type: 'image/png'}]
    });
}
function report(state) {
    fetch("/fixture-state", {method: "POST", body: JSON.stringify([TITLE, state])});
}
player.addEventListener('playing', () => { update(); report('Playing'); });
player.addEventListener('pause', () => report('Paused'));
navigator.mediaSession.setActionHandler('nexttrack', () => { secondary = true; update(); });
navigator.mediaSession.setActionHandler('previoustrack', () => { secondary = false; update(); });
navigator.mediaSession.setActionHandler('pause', () => player.pause());
navigator.mediaSession.setActionHandler('play', () => player.play());
</script>""".replace("TITLE", json.dumps(title)))


class QuietHandler(http.server.SimpleHTTPRequestHandler):
    states = {}
    def do_POST(self):
        if self.path != "/fixture-state":
            self.send_error(404)
            return
        size = int(self.headers.get("Content-Length", "0"))
        assert 0 < size < 100
        title, state = json.loads(self.rfile.read(size))
        assert title in ("Micro fixture", "Unrelated fixture") and state in ("Playing", "Paused")
        self.states[title] = state
        self.send_response(204)
        self.end_headers()
    def log_message(self, *args):
        pass


def descendants(process, browser_pid):
    while process > 1:
        if process == browser_pid:
            return True
        try:
            process = int(Path(f"/proc/{process}/stat").read_text().rsplit(")", 1)[1].split()[1])
        except (FileNotFoundError, IndexError, ValueError):
            return False
    return False


def stream_for(browser_pid):
    for sink in json.loads(output("pactl", "-f", "json", "list", "sink-inputs")):
        pid = sink["properties"].get("application.process.id")
        if pid and descendants(int(pid), browser_pid):
            return sink


def player_for(pid):
    return next((name for name in output("playerctl", "-l").splitlines() if name in
                 (f"chrome.instance{pid}", f"chromium.instance{pid}")), None)


def title(player):
    return output("playerctl", "-p", player, "metadata", "xesam:title")


def state(player):
    return output("playerctl", "-p", player, "status")


def run(root):
    runtime = root / "run"
    runtime.mkdir(mode=0o700)
    bin_dir = root / "bin"
    bin_dir.mkdir()
    long_cache = os.environ["CACHE_LAYOUT"] == "long"
    cache = root / ("long-" + "c" * 80 if long_cache else "cache")
    os.environ.update(XDG_RUNTIME_DIR=str(runtime), XDG_DATA_HOME=str(root / "data"),
                      XDG_CACHE_HOME=str(cache))
    # The X11 runner has no Hyprland compositor. Translate the two commands the
    # production helper uses to operations on actual X11 window IDs and owners.
    hyprctl = bin_dir / "hyprctl"
    hyprctl.write_text("""#!/usr/bin/python3
import json, os, re, subprocess, sys
from pathlib import Path
if sys.argv[1:] == ['-j', 'clients']:
    rows = subprocess.check_output(['wmctrl', '-lp'], text=True).splitlines()
    print(json.dumps([{'pid': int(c[2]), 'address': c[0], 'mapped': True}
                      for row in rows if len(c := row.split()) > 3]))
else:
    if not (Path(os.environ['XDG_RUNTIME_DIR']) / 'allow-focus').exists():
        sys.exit(1)
    address = re.search('address:(0x[0-9a-fA-F]+)', ' '.join(sys.argv[1:])).group(1)
    subprocess.run(['wmctrl', '-ia', address], check=True)
    print('ok')
""")
    hyprctl.chmod(0o755)
    browser = output("which", "google-chrome-stable")
    launcher = bin_dir / "google-chrome-stable"
    # Keep the provider and unrelated network traffic offline throughout. Only the
    # synthetic localhost fixture serves content; Chrome's OS sandbox stays on.
    launcher.write_text("#!/bin/sh\nexec " + shlex.quote(browser) +
                        " --ozone-platform=x11 --no-proxy-server --disable-background-networking --enable-logging=stderr" +
                        " --host-resolver-rules='MAP * ~NOTFOUND,EXCLUDE 127.0.0.1'" +
                        ' --autoplay-policy=no-user-gesture-required "$@" 2>>' + shlex.quote(str(root / "browser.log")) + '\n')
    launcher.chmod(0o755)
    os.environ["PATH"] = str(bin_dir) + ":" + os.environ["PATH"]
    wm = launch("openbox")
    wait("virtual window manager startup", lambda: output("wmctrl", "-m"))
    output("pulseaudio", "--start", "--exit-idle-time=-1")
    wait("PulseAudio null sink", lambda: output("pactl", "get-default-sink"))
    media = root / "media"
    media.mkdir()
    fixture(media)
    server = socketserver.TCPServer(("127.0.0.1", 0), functools.partial(QuietHandler, directory=str(media)))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    origin = "http://127.0.0.1:" + str(server.server_address[1])

    # Import the checkout's unchanged launcher and supply the local site as its
    # provider URL. The full CLI, ownership checks and real Chrome flags still run.
    helper_path = Path("helpers/pandora-web").resolve()
    helper = bin_dir / "fixture-pandora-web"
    helper.write_text("""#!/usr/bin/python3
from importlib.machinery import SourceFileLoader
from importlib.util import module_from_spec, spec_from_loader
import sys
sys.path.insert(0, %r)
loader = SourceFileLoader("fixture_web", %r)
module = module_from_spec(spec_from_loader(loader.name, loader))
loader.exec_module(module)
module.PANDORA = %r
sys.exit(module.main())
""" % (str(helper_path.parent), str(helper_path), origin + "/Micro.html"))
    helper.chmod(0o755)

    before = json.loads(output(helper, "--status"))
    assert before["available"] and not before["pid"], before
    first = subprocess.run([helper, "--open"], text=True, capture_output=True, timeout=15)
    if first.returncode:
        print(first.stderr, flush=True)
        # A cold Chrome can spend longer in startup than a warmed CI machine.
        # Observe without navigating or changing the temporary player's state.
        for elapsed in range(1, 31):
            time.sleep(1)
            if output("wmctrl", "-lp"):
                print("First real mapped window observed after launcher timeout +", elapsed, "seconds", flush=True)
                break
        print((root / "browser.log").read_text()[-4000:], flush=True)
        print(subprocess.run(["ps", "-U", str(os.getuid()), "-o", "pid,ppid,stat,wchan:28,comm", "--forest"],
                             capture_output=True, text=True).stdout[-2500:], flush=True)
        print("X11 client rows:", len(output("wmctrl", "-lp").splitlines()), flush=True)
        profile = root / "data/io.github.micro23.micro-pandora.web"
        lock = profile / "SingletonLock"
        if lock.is_symlink():
            proc = Path("/proc") / os.readlink(lock).rsplit("-",1)[1]
            if proc.is_dir():
                print("Diagnostic disposable Chrome executable:", os.readlink(proc / "exe"), flush=True)
                args = (proc / "cmdline").read_bytes().split(b"\0")
                print("profile flag matches:", os.fsencode("--user-data-dir=" + str(profile)) in args,
                      "app flag matches:", os.fsencode("--app=" + origin + "/Micro.html") in args,
                      "child type present:", any(arg.startswith(b"--type=") for arg in args), flush=True)
        if not output("wmctrl", "-lp"):
            raise RuntimeError("production browser launch did not create a usable window")
        owned = json.loads(output(helper, "--status"))["pid"]
    else:
        owned = json.loads(first.stdout)["pid"]
    assert owned > 0 and json.loads(output(helper, "--status"))["pid"] == owned
    # This fixture compositor deliberately refuses unsolicited focus at first launch.
    (runtime / "allow-focus").touch()
    window_count = len(output("wmctrl", "-lp").splitlines())
    assert json.loads(output(helper, "--open"))["pid"] == owned
    assert len(output("wmctrl", "-lp").splitlines()) == window_count
    print("PASS real Chrome profile adoption and window refocus with no duplicate", flush=True)
    other_dir = root / "other"
    other = launch(str(launcher), "--user-data-dir=" + str(other_dir), "--no-first-run",
                   "--no-default-browser-check", "--app=" + origin + "/Unrelated.html")
    other_pid = wait("unrelated browser's local process singleton",
                     lambda: int(os.readlink(other_dir / "SingletonLock").rsplit("-", 1)[1]))
    primary = wait("owned MPRIS player", lambda: player_for(owned))
    unrelated = wait("unrelated MPRIS player", lambda: player_for(other_pid))
    assert primary != unrelated
    wait("owned metadata", lambda: title(primary) == "Micro fixture")
    wait("unrelated metadata", lambda: title(unrelated) == "Unrelated fixture")
    print("PASS two distinct named MPRIS players expose their expected titles", flush=True)
    stream = wait("owned audio stream belongs to Chrome process tree", lambda: stream_for(owned))
    stranger = wait("unrelated audio stream belongs to other Chrome tree", lambda: stream_for(other_pid))
    assert stream["index"] != stranger["index"]
    assert float(output("python3", "-B", "helpers/web_media.py", "--volume", str(owned), "0.37")) == 0.37
    monitor, index = output("python3", "-B", "helpers/web_media.py", str(owned)).split()
    assert monitor.endswith(".monitor") and int(index) == stream["index"]
    changed = stream_for(owned)
    assert all(v["value_percent"] == "37%" for v in changed["volume"].values()), changed["volume"]
    assert stream_for(other_pid)["volume"] == stranger["volume"]
    print("PASS production helper selects the real PulseAudio monitor and sets isolated per-player volume", flush=True)
    private_temp = runtime / "micro-pandora-web" if long_cache else cache / "micro-pandora/web-tmp"
    assert private_temp.is_dir() and private_temp.stat().st_mode & 0o077 == 0

    def verify_track(track_title, track_artist, track_album, color):
        def confirm():
            fields = output("playerctl", "-p", primary, "metadata", "--format",
                            "{{title}}|{{artist}}|{{album}}|{{mpris:artUrl}}").split("|", 3)
            if len(fields) != 4 or fields[:3] != [track_title, track_artist, track_album]:
                return False
            exported = urllib.parse.urlsplit(fields[3])
            path = Path(urllib.parse.unquote(exported.path))
            if exported.scheme != "file" or path.parent != private_temp or not path.is_file():
                return False
            assert path.read_bytes().startswith(b"\x89PNG\r\n\x1a\n")
            cover = json.loads(output("python3", "-B", "helpers/web_media.py", "--cover", fields[3]))
            if not cover.get("artUrl"):
                return False
            normalized = Path(urllib.parse.unquote(urllib.parse.urlsplit(cover["artUrl"]).path))
            assert normalized.read_bytes().startswith(b"\x89PNG\r\n\x1a\n")
            assert normalized.parent == runtime / "micro-pandora-cover-backdrops"
            pixel = subprocess.check_output(["magick", str(normalized), "-gravity", "center",
                                             "-crop", "1x1+0+0", "+repage", "-depth", "8", "RGB:-"])
            if len(pixel) != 3 or any(abs(a - b) > 2 for a, b in zip(pixel, color)):
                return False
            backdrop = Path(urllib.parse.unquote(urllib.parse.urlsplit(cover["backdropUrl"]).path))
            assert backdrop.read_bytes().startswith(b"\xff\xd8") and cover["artPalette"]["accent"]
            return True
        wait("rendered album, artist and cover for " + track_title, confirm)

    verify_track("Micro fixture", "Generated audio", "Browser isolation", (51, 170, 68))
    output("playerctl", "-p", primary, "next")
    verify_track("Micro fixture 2", "Second artist", "Second album", (180, 50, 70))
    assert title(unrelated) == "Unrelated fixture"
    output("playerctl", "-p", primary, "previous")
    verify_track("Micro fixture", "Generated audio", "Browser isolation", (51, 170, 68))
    print("PASS real MPRIS advancing and returning track, artist, album, PNG pixels, backdrop and palette in "
          + os.environ["CACHE_LAYOUT"] + " cache layout", flush=True)
    output("playerctl", "-p", primary, "pause")
    wait("owned stream paused", lambda: state(primary) == "Paused")
    assert state(unrelated) == "Playing"
    output("playerctl", "-p", primary, "play")
    wait("owned stream resumed", lambda: state(primary) == "Playing")
    assert state(unrelated) == "Playing"
    print("PASS targeted Play/Pause leaves unrelated Chrome media uninterrupted", flush=True)
    def transport():
        current = player_for(owned)
        return (state(current) if current else "Withdrawn",
                QuietHandler.states.get("Micro fixture") == "Playing")

    stop_result = subprocess.run(["playerctl", "-p", primary, "stop"], capture_output=True, text=True)
    deadline = time.monotonic() + 6
    while transport()[1] and time.monotonic() < deadline:
        time.sleep(0.1)
    time.sleep(1)
    stopped_state, audio_active = transport()
    print(f"OBSERVED Chrome Stop exit={stop_result.returncode} status={stopped_state} "
          f"audio_active={audio_active}", flush=True)
    assert state(unrelated) == "Playing"
    assert QuietHandler.states["Unrelated fixture"] == "Playing"
    if audio_active and stopped_state == "Playing":
        # Some sites expose no MPRIS Stop action. Verify the resumable Pause route.
        output("playerctl", "-p", primary, "pause")
        wait("owned audio suspended by Pause fallback", lambda: transport() == ("Paused", False))
        print("PASS Pause fallback stopped only the owned audio element", flush=True)
    else:
        assert not audio_active, "Chrome reported Stop while the HTML audio element kept playing"
    current = player_for(owned)
    if current:
        replay = subprocess.run(["playerctl", "-p", current, "play"], capture_output=True, text=True)
        print(f"OBSERVED Chrome Play after Stop exit={replay.returncode}", flush=True)
    deadline = time.monotonic() + 6
    while transport() != ("Playing", True) and time.monotonic() < deadline:
        time.sleep(0.1)
    if transport() == ("Playing", True):
        print("PASS MPRIS Play restarted the owned audio stream", flush=True)
    else:
        assert json.loads(output(helper, "--open"))["pid"] == owned
        # Trigger only this local synthetic page's ordinary keyboard shortcut.
        output("xdotool", "key", "--clearmodifiers", "r")
        wait("owned page's normal play button can restart audio",
             lambda: transport() == ("Playing", True))
        print("OBSERVED restart required Play in the owned Chrome page", flush=True)
    assert title(unrelated) == "Unrelated fixture" and state(unrelated) == "Playing"
    assert QuietHandler.states["Unrelated fixture"] == "Playing"
    # Only the two synthetic profiles from this job are stopped.
    for pid in (owned, other_pid):
        os.kill(pid, 15)
    other.wait(timeout=10)
    wm.terminate()
    server.shutdown()


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="mp-") as tmp:
        run(Path(tmp))
