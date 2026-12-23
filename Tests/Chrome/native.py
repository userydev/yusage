"""Exercise the packaged Chrome host without touching the user's quota records."""
import json
import os
from pathlib import Path
import struct
import subprocess
import tempfile

BINARY = os.environ.get("YUSAGE_TEST_BINARY", ".build/YUsage.app/Contents/MacOS/YUsage")
EXTENSION_ID = "jfhnepkjllgdljgmbbbgfahnjgdjamlk"


def send(directory, message, origin=EXTENSION_ID):
    payload = json.dumps(message).encode()
    process = subprocess.run(
        [BINARY, f"chrome-extension://{origin}/"],
        input=struct.pack("<I", len(payload)) + payload,
        stdout=subprocess.PIPE,
        timeout=5,
        check=True,
        env={**os.environ, "YUSAGE_DATA_DIR": str(directory)},
    )
    if not process.stdout:
        return None
    size = struct.unpack("<I", process.stdout[:4])[0]
    assert size == len(process.stdout) - 4
    return json.loads(process.stdout[4:])


def verify(folder):
    assert send(folder, {"type": "check"}) == {"ok": True}
    assert send(folder, {"type": "colab", "value": 10}, "untrusted") is None
    assert send(folder, {"type": "colab", "value": -2}) == {"ok": False}
    assert send(folder, {"type": "flow", "value": 8, "extra": "x" * 2049}) == {"ok": False}
    assert send(folder, {
        "type": "gemini", "shortUsed": 25, "weekUsed": 87.5,
        "value": 2, "extra": "never-persist",
    }) == {"ok": True}
    snapshot = folder / "chrome-gemini.json"
    assert "never-persist" not in snapshot.read_text()
    assert snapshot.stat().st_mode & 0o777 == 0o600
    assert send(folder, {"type": "ai", "value": 0, "extra": "ignored"}) == {"ok": True}
    balance = json.loads((folder / "chrome-ai.json").read_text())
    assert balance["value"] == 0 and "extra" not in balance
    assert not (folder / "quota.json").exists()
    (folder / "settings.json").write_text('{"paused":["gemini"]}')
    assert send(folder, {"type": "check"}) == {"ok": False, "paused": True}
    assert send(folder, {"type": "flow", "value": 84}) == {"ok": False, "paused": True}
    assert not (folder / "chrome-flow.json").exists()


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as temporary:
        verify(Path(temporary))
    print("Chrome native messaging checks passed")
