"""Finalize a long WAV using only its metadata within the toolbar's stop window."""
from pathlib import Path
import subprocess
import sys
import tempfile


def test_recording_worker():
    script = (Path(__file__).resolve().parents[1] / "recorder/recording.sh").read_text()
    script = (script.replace("/var/run/kindle-notebook-recorder/state", "./state")
              .replace("/usr/bin/arecord", "true")
              .replace('"$runtime/luajit"', "true"))
    # BusyBox wc scans the entire recording. Only metadata is available here.
    stubs = "flock() { :; }\nwc() { return 1; }\n"
    if sys.platform == "darwin":
        stubs += 'stat() { command stat -f %z "$3"; }\n'
    with tempfile.TemporaryDirectory() as tmp:
        draft = Path(tmp) / ".recording.test"
        saved = Path(tmp) / "saved.wav"
        for size in (0, 44, 46, 44 + 3600 * 32000):
            with draft.open("wb") as f:
                f.truncate(size)
            subprocess.run(["sh", "-c", stubs + script, "recording.sh", "worker",
                            str(draft), str(saved), "notebook"], cwd=tmp, check=True)
            assert not draft.exists()
            assert not (Path(tmp) / "state/pid").exists()
            if size > 44:
                assert saved.stat().st_size == size
                saved.unlink()
            else:
                assert not saved.exists()


if __name__ == "__main__":
    test_recording_worker()
