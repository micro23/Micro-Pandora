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
    image = zlib.compress((b"\0" + b"\x33\xaa\x44" * 128) * 128)
    (path / "cover.png").write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) +
                                     chunk(b"IDAT", image) + chunk(b"IEND", b""))
    for title in ("Micro fixture", "Unrelated fixture"):
        (path / (title.split()[0] + ".html")).write_text("""<!doctype html>
<title>Browser smoke fixture</title><audio src="fixture.wav" controls loop autoplay></audio>
<script>
const player = document.querySelector('audio');
player.addEventListener('playing', () => {
    navigator.mediaSession.metadata = new MediaMetadata({
        title: TITLE, artist: 'Generated audio', album: 'Browser isolation',
        artwork: [{src: new URL('cover.png', location.href).href, sizes: '128x128', type: 'image/png'}]
    });
});
navigator.mediaSession.setActionHandler('pause', () => player.pause());
navigator.mediaSession.setActionHandler('play', () => player.play());
</script>""".replace("TITLE", json.dumps(title)))


class QuietHandler(http.server.SimpleHTTPRequestHandler):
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
    os.environ.update(XDG_RUNTIME_DIR=str(runtime), XDG_DATA_HOME=str(root / "data"),
                      XDG_CACHE_HOME=str(root / "cache"))
    # The X11 runner has no Hyprland compositor. Translate the two commands the
    # production helper uses to operations on actual X11 window IDs and owners.
    hyprctl = bin_dir / "hyprctl"
    hyprctl.write_text("""#!/usr/bin/python3
import json, re, subprocess, sys
if sys.argv[1:] == ['-j', 'clients']:
    rows = subprocess.check_output(['wmctrl', '-lp'], text=True).splitlines()
    print(json.dumps([{'pid': int(c[2]), 'address': c[0], 'mapped': True}
                      for row in rows if len(c := row.split()) > 3]))
else:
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
                        " --ozone-platform=x11 --disable-background-networking" +
                        " --host-resolver-rules='MAP * ~NOTFOUND,EXCLUDE 127.0.0.1'" +
                        ' --autoplay-policy=no-user-gesture-required "$@"\n')
    launcher.chmod(0o755)
    os.environ["PATH"] = str(bin_dir) + ":" + os.environ["PATH"]
    wm = launch("openbox")
    wait("virtual window manager startup", lambda: output("wmctrl", "-m"))
    output("pulseaudio", "--start", "--exit-idle-time=-1")
    wait("PulseAudio null sink", lambda: output("pactl", "get-default-sink"))
    helper = str(Path("helpers/pandora-web").resolve())
    before = json.loads(output(helper, "--status"))
    assert before["available"] and not before["pid"], before
    first = subprocess.run([helper, "--open"], text=True, capture_output=True, timeout=15)
    if first.returncode:
        print(first.stderr, flush=True)
        print("X11 client rows:", len(output("wmctrl", "-lp").splitlines()), flush=True)
        profile = root / "data/io.github.micro23.micro-pandora.web"
        lock = profile / "SingletonLock"
        if lock.is_symlink():
            proc = Path("/proc") / os.readlink(lock).rsplit("-",1)[1]
            if proc.is_dir():
                print("Diagnostic disposable Chrome executable:", os.readlink(proc / "exe"), flush=True)
                args = (proc / "cmdline").read_bytes().split(b"\0")
                print("profile flag matches:", os.fsencode("--user-data-dir=" + str(profile)) in args,
                      "app flag matches:", b"--app=https://www.pandora.com/" in args,
                      "child type present:", any(arg.startswith(b"--type=") for arg in args), flush=True)
        raise RuntimeError("production browser launch did not create a usable window")
    owned = json.loads(first.stdout)["pid"]
    assert owned > 0 and json.loads(output(helper, "--status"))["pid"] == owned
    window_count = len(output("wmctrl", "-lp").splitlines())
    assert json.loads(output(helper, "--open"))["pid"] == owned
    assert len(output("wmctrl", "-lp").splitlines()) == window_count
    print("PASS real Chrome profile adoption and window refocus with no duplicate", flush=True)
    media = root / "media"
    media.mkdir()
    fixture(media)
    server = socketserver.TCPServer(("127.0.0.1", 0), functools.partial(QuietHandler, directory=str(media)))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    origin = "http://127.0.0.1:" + str(server.server_address[1])
    profile = root / "data/io.github.micro23.micro-pandora.web"
    launch(str(launcher), "--user-data-dir=" + str(profile), "--app=" + origin + "/Micro.html")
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
    art = wait("browser publishes cover artwork", lambda: output("playerctl", "-p", primary, "metadata", "mpris:artUrl"))
    parsed = urllib.parse.urlsplit(art)
    art_path = Path(urllib.parse.unquote(parsed.path))
    private_temp = root / "cache/micro-pandora/web-tmp"
    assert parsed.scheme == "file" and art_path.parent.resolve() == private_temp.resolve(), "unexpected artwork location"
    assert art_path.read_bytes().startswith(b"\x89PNG\r\n"), "invalid exported PNG"
    print("PASS Chrome writes real MPRIS PNG artwork into the private temporary directory", flush=True)
    output("playerctl", "-p", primary, "pause")
    wait("owned stream paused", lambda: state(primary) == "Paused")
    assert state(unrelated) == "Playing"
    output("playerctl", "-p", primary, "play")
    wait("owned stream resumed", lambda: state(primary) == "Playing")
    assert state(unrelated) == "Playing"
    print("PASS targeted Play/Pause leaves unrelated Chrome media uninterrupted", flush=True)
    # Only the two synthetic profiles from this job are stopped.
    for pid in (owned, other_pid):
        os.kill(pid, 15)
    other.wait(timeout=10)
    wm.terminate()
    server.shutdown()


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="mp-") as tmp:
        run(Path(tmp))
