"""Emit whole-operation thread CPU timings for tvcheck using only temporary synthetic music."""
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
from time import thread_time_ns

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT / "portable/runtime"), str(ROOT / "helpers")]
from personal_music import LOOSE, PersonalLibrary, folder_music


def measure(name, operation, expected):
    # Fixture creation and full output validation are outside the timed region.
    for trial in range(-2, 15):
        start = thread_time_ns()
        result = operation()
        elapsed = thread_time_ns() - start
        if result != expected:
            raise AssertionError(f"Incorrect output for {name}")
        del result
        if trial >= 0:
            print(f"sample library {name} {elapsed}", flush=True)


def run(root):
    library = PersonalLibrary(root / "catalog.json")
    folder = root / "Collection"
    library.data["groups"]["fixture"] = {"source": str(folder), "kind": "folder", "name": "Albums"}
    tracks, rows = [], []
    for i in range(10_000):
        album = Path(f"Artist {i // 1000:02}") / f"Album {i // 100:03}"
        title = f"Track {i:05} · Étude"
        tracks.append(str(folder / album / (title + ".mp3")))
        rows.append({"index": i, "label": f"{title}\n{album}"})
    measure("library10000", lambda: library.describe("fixture", tracks), rows)

    # Create just the first 1,000 paths, in reverse to exercise sorting.
    picked = tracks[:1000]
    for filename in reversed(picked):
        path = Path(filename)
        path.parent.mkdir(parents=True, exist_ok=True)
        path.touch()
    measure("folder1000", lambda: folder_music(folder), picked)

    # Picked songs and folders overlap. Browsing must retain the first source.
    library.data["picked"] = picked
    expected = [{"index": i, "label": f"{Path(track).stem}\nPicked songs"}
                for i, track in enumerate(picked)]
    measure("index1000", lambda: library.local_index({}, lambda: True),
            ([(LOOSE, track) for track in picked], expected, 0))


if __name__ == "__main__":
    with TemporaryDirectory(prefix="micro-library-") as directory:
        run(Path(directory))
