"""Keep a folder whose subtree holds the recording notebook."""
from pathlib import Path
import re
import sqlite3
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
RECORDING = "8af9c47a-284d-4060-a7b4-ae95a1a13f99"


def inside(db, owner, target):
    script = (ROOT / "recorder/recording.sh").read_text()
    function = re.search(r"^owner_inside\(\) \{.*?^\}\n", script, re.S | re.M).group(0)
    function = function.replace("/var/local/ksdk.asset.db", str(db))
    check = f"set -eu\nowner={owner}\n{function}if owner_inside {target}; then echo keep; else echo delete; fi\n"
    return subprocess.run(["sh", "-c", check], capture_output=True, text=True, check=True).stdout.strip()


def test_folder_guard():
    with tempfile.TemporaryDirectory() as tmp:
        db = Path(tmp) / "ksdk.asset.db"
        with sqlite3.connect(db) as c:
            c.execute("CREATE TABLE Folders (FOLDER_ID TEXT, PARENT_FOLDER_ID TEXT)")
            c.execute("CREATE TABLE Nodes (ASSET_ID TEXT, PARENT_FOLDER_ID TEXT)")
            c.executemany("INSERT INTO Folders VALUES (?, ?)", [
                ("00000000-0000-0000-0000-000000000000", None),
                ("folder-a", "00000000-0000-0000-0000-000000000000"),
                ("folder-a-sub", "folder-a"),
                ("folder-b", "00000000-0000-0000-0000-000000000000"),
            ])
            c.executemany("INSERT INTO Nodes VALUES (?, ?)", [
                (RECORDING, "folder-a-sub"),
                ("root-notebook", None),
            ])
        assert inside(db, RECORDING, "folder-a") == "keep"
        assert inside(db, RECORDING, "folder-a-sub") == "keep"
        assert inside(db, RECORDING, "folder-b") == "delete"
        assert inside(db, RECORDING, "root-notebook") == "delete"
        assert inside(db, "root-notebook", "folder-a") == "delete"
        assert inside(Path(tmp) / "missing.db", RECORDING, "folder-b") == "keep"


if __name__ == "__main__":
    test_folder_guard()
