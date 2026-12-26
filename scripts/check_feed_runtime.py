"""Exercise the runtime's signature verifier with a real historical public offer."""
from pathlib import Path
import runpy
import sys

ROOT = Path(__file__).resolve().parents[1]
module = runpy.run_path(str(Path(sys.argv[1])))
data = (ROOT / "tests/fixtures/desktop-feed-v1.4.62.json").read_bytes()
assert module["verified_mirror"](data)["target_commitish"] == "f6187b0d0a0b0e449167b5bd1619e40bbfa76f4b"
try:
    module["verified_mirror"](data.replace(b"eyJh", b"eyJi", 1))
except ValueError:
    print("Verified the signed release and rejected a changed payload")
else:
    raise RuntimeError("Accepted a modified update manifest")
