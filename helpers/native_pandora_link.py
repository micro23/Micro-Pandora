"""Reconnect a disposable shell process to one native player per desktop user."""

from collections import deque
import fcntl
import os
from pathlib import Path
import select
import stat
import subprocess
import sys
from threading import Condition, Thread
import time


# Omarchy allows up to 60 seconds for the shell to restart. Leave room for
# the old shell to exit, but don't leave audio playing after a permanent unload.
RECONNECT_SECONDS = 90
TOKEN_SIZE = 32


def runtime_dir():
    root = Path(os.environ["XDG_RUNTIME_DIR"])
    if not root.is_absolute():
        raise ValueError("Invalid runtime directory")
    path = root / "micro-pandora-player"
    for folder in (root, path):
        if folder != root:
            folder.mkdir(mode=0o700, exist_ok=True)
        info = folder.lstat()
        if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
            raise ValueError("Expected private runtime directory")
    return path


def open_pipe(path, mode):
    fd = os.open(path, mode | os.O_NONBLOCK | os.O_NOFOLLOW)
    info = os.fstat(fd)
    if not stat.S_ISFIFO(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
        os.close(fd)
        raise ValueError("Expected private player pipe")
    return fd


def write_all(fd, data, *, channel=None):
    remaining = memoryview(data)
    while remaining:
        try:
            remaining = remaining[os.write(fd, remaining):]
        except BlockingIOError:
            if channel is not None:
                if channel.closed:
                    return
                select.select([], [fd], [], 0.2)
            elif not select.select([], [fd], [], 1)[1]:
                raise TimeoutError("Player connection stalled")


def wait_for_player(listener, helper, token, response):
    # A rapid reopen can catch a retiring player after it stopped listening
    # but before it released the lock. Keep the FIFO open and take over only
    # after it exits. A slow live player still receives exactly one request.
    deadline = time.monotonic() + 45
    control = open_pipe(listener, os.O_RDWR)
    try:
        sent = False
        while True:
            try:
                fcntl.flock(control, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                if not sent:
                    os.write(control, token)
                    sent = True
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    raise TimeoutError("Player did not answer")
                if select.select([response], [], [], min(0.1, remaining))[0]:
                    return
            else:
                subprocess.Popen([sys.executable, str(helper), "--direct", "--session-fd", str(control)],
                                 pass_fds=(control,), start_new_session=True,
                                 stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                # The old player may already have read the token. Repeating
                # it is safe because _attach unlinks the pipes on first use.
                os.write(control, token)
                break
    finally:
        os.close(control)
    if not select.select([response], [], [], max(0, deadline - time.monotonic()))[0]:
        raise TimeoutError("Player did not answer")


def connect(directory, helper):
    # The first shell hands the lock to the detached player. Overlapping
    # reloads only send a new pipe identifier, never spawn a second stream.
    listener = directory / "attach"
    try:
        os.mkfifo(listener, 0o600)
    except FileExistsError:
        pass
    token = os.urandom(TOKEN_SIZE // 2).hex()
    commands = directory / (token + ".in")
    events = directory / (token + ".out")
    try:
        os.mkfifo(commands, 0o600)
        os.mkfifo(events, 0o600)
        request = open_pipe(commands, os.O_RDWR)
        response = open_pipe(events, os.O_RDONLY)
        wait_for_player(listener, helper, token.encode("ascii"), response)
        while True:
            for fd in select.select([response, 0], [], [])[0]:
                data = os.read(fd, 16384)
                if not data:
                    return
                write_all(1 if fd == response else request, data)
                del data  # Don't retain a login command while waiting for more input.
    finally:
        commands.unlink(missing_ok=True)
        events.unlink(missing_ok=True)


class ShellOutput:
    """Keep a slow or frozen UI off the playback and media-key path."""

    def __init__(self, fd):
        self.pending = deque()
        self.ready = Condition()
        self.closed = False
        Thread(target=self._write, args=(fd,), daemon=True, name="pandora-ui").start()

    def close(self):
        with self.ready:
            self.closed = True
            self.pending.clear()
            self.ready.notify()

    def send(self, line, replaceable):
        with self.ready:
            if self.closed:
                return
            # Only supersede consecutive state updates. Preserve station lists,
            # artwork and replies in order, even across a long UI freeze.
            if replaceable and self.pending and self.pending[-1][1]:
                self.pending.pop()
            if len(self.pending) >= 64:
                self.close()
                return
            self.pending.append((line, replaceable))
            self.ready.notify()

    def _write(self, fd):
        try:
            while True:
                with self.ready:
                    self.ready.wait_for(lambda: self.closed or self.pending)
                    if self.closed:
                        return
                    line, _ = self.pending.popleft()
                write_all(fd, (line + "\n").encode("utf-8"), channel=self)
                del line
        except OSError:
            pass
        finally:
            self.close()
            os.close(fd)


class PlayerSession:
    """The player owns the attach pipe. Per-window pipes carry JSON in memory."""

    def __init__(self, listener, *, timeout=RECONNECT_SECONDS):
        self.directory = runtime_dir()
        info = (self.directory / "attach").lstat()
        if listener < 3 or not stat.S_ISFIFO(info.st_mode) or not os.path.samestat(info, os.fstat(listener)):
            raise ValueError("Invalid player connection")
        self.listener = listener
        os.set_inheritable(listener, False)
        self.timeout = timeout
        self.output = None

    def _attach(self):
        token = os.read(self.listener, TOKEN_SIZE)
        if len(token) != TOKEN_SIZE or any(c not in b"0123456789abcdef" for c in token):
            return None
        name = token.decode("ascii")
        commands = self.directory / (name + ".in")
        events = self.directory / (name + ".out")
        try:
            request = open_pipe(commands, os.O_RDONLY)
            try:
                response = open_pipe(events, os.O_WRONLY)
            except (OSError, ValueError):
                os.close(request)
                raise
        except (OSError, ValueError):
            # A shell can exit before its attach request is processed.
            return None
        finally:
            # Once connected only the open descriptors are needed.
            for path in (commands, events):
                try:
                    if stat.S_ISFIFO(path.lstat().st_mode):
                        path.unlink()
                except FileNotFoundError:
                    pass
        return request, response

    def receive(self, inbox, max_command, request_quit=None):
        reader = None
        pending = b""
        deadline = time.monotonic() + self.timeout
        try:
            while True:
                inputs = [self.listener] if reader is None else [reader, self.listener]
                wait = max(0, deadline - time.monotonic()) if reader is None else None
                ready = select.select(inputs, [], [], wait)[0]
                if not ready:
                    return
                if reader in ready:
                    chunk = os.read(reader, max_command)
                    eof = not chunk
                    pending += chunk
                    del chunk
                    while b"\n" in pending:
                        line, pending = pending.split(b"\n", 1)
                        if request_quit is not None and line == b'{"action":"quit"}':
                            request_quit()
                            return
                        if len(line) < max_command:
                            inbox.put(("input", 0, line.decode("utf-8", "replace")))
                        del line
                    if eof or len(pending) >= max_command:
                        os.close(reader)
                        reader = None
                        pending = b""
                        inbox.put(("detach", 0, None))
                        deadline = time.monotonic() + self.timeout
                if self.listener in ready:
                    pipes = self._attach()
                    if pipes:
                        if reader is not None:
                            os.close(reader)
                        reader, output = pipes
                        pending = b""
                        inbox.put(("attach", 0, output))
        finally:
            if reader is not None:
                os.close(reader)
            inbox.put(("exit", 0, None))

    def attach(self, output):
        if self.output is not None:
            self.output.close()
        self.output = ShellOutput(output) if output is not None else None

    def send(self, line, *, replaceable=False):
        if self.output is not None:
            self.output.send(line, replaceable)


if __name__ == "__main__":
    player = Path(__file__).with_name("native-pandora")
    try:
        runtime = runtime_dir()
    except (KeyError, OSError, ValueError):
        # Outside a desktop session, keep the original foreground player.
        os.execv(sys.executable, [sys.executable, str(player), "--direct", "--bridge"])
    try:
        connect(runtime, player)
    except (OSError, ValueError):
        sys.exit("Micro-Pandora could not connect to the playback session.")
