"""Resolve the active page after tinyrot has replaced /var/log/messages."""
from pathlib import Path
import os
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
PID = 11209
NOTEBOOK = "64e2ca77-ca83-4ee3-aee6-ed73aab941fd"


def event(time, message):
    return f"261208:{time} KPPMainApp: [{PID}:11425] {message}\n"


OPENED = (
    "261208:221600.000 system: I tinyrot:def::Rotating file /var/log/netlog\n"
    + event("221644.321", f"[NotebookAppManager:INFO] Opening notebook with ID: {NOTEBOOK}, ActionType=Open, CurrentPage=1")
    + event("221644.737", "[EditorCoordinator:INFO] Registering EditorView 0x970a2a7c with noteId caJj9lg60Q9ieE_rRqSCvxg0")
    + event("221644.738", "[EditorCoordinator:INFO] Registering EditorView 0x970a3000 with noteId cPage2")
    + event("221644.739", "[EditorCoordinator:INFO] Registering EditorView 0x970a4000 with noteId cPage3")
    + event("221644.881", "[EditorCoordinator:INFO] Setting active EditorView 0x970a2a7c, canvas size: W(1986.000000), H(2648.000000)")
)
# Logged to the old file after the last poll, just before tinyrot renames it.
LAST_TURN = event("221759.000", "[EditorCoordinator:INFO] Setting active EditorView 0x970a3000, canvas size: W(1986.000000), H(2648.000000)")
ROTATED = (
    "261208:221800.000 syslog-ng[737]: Configuration reload finished;\n"
    + event("221801.000", "[EditorCoordinator:INFO] Deregistering EditorView 0x970a4000")
)


class Follower:
    """Run the bridge's journal code from bridge.lua under LuaJIT."""

    def __init__(self, tmp, log, journal):
        bridge = (ROOT / "recorder/bridge.lua").read_text()
        start = bridge.index("local journal = ")
        end = bridge.index('c.setsockopt(fd, 1, 20, ffi.new("struct timeout", {10, 0})')
        code = (bridge[start:end]
                .replace('"/var/log/messages"', repr(str(log)))
                .replace('"/var/run/kindle-notebook-recorder/page-events"', repr(str(journal))))
        harness = tmp / "follow.lua"
        harness.write_text("local c = {chmod = function() end}\n" + code +
                           "for _ in io.lines() do follow_log(); print('ok'); io.stdout:flush() end\n")
        self.lua = subprocess.Popen(["luajit", str(harness)], stdin=subprocess.PIPE,
                                    stdout=subprocess.PIPE, text=True)

    def follow(self):
        self.lua.stdin.write("go\n")
        self.lua.stdin.flush()
        assert self.lua.stdout.readline() == "ok\n"

    def close(self):
        self.lua.stdin.close()
        assert self.lua.wait() == 0


def resolve(tmp, log, journal):
    stub = tmp / "bin"
    stub.mkdir(exist_ok=True)
    (stub / "pidof").write_text(f"#!/bin/sh\necho {PID}\n")
    (stub / "pidof").chmod(0o755)
    script = (ROOT / "recorder/active-page.sh").read_text()
    script = (script.replace("/var/run/kindle-notebook-recorder/page-events", str(journal))
              .replace("/var/log/messages", str(log))
              .replace("/var/local/log/messages_", str(tmp / "missing_")))
    (tmp / "active-page.sh").write_text(script)
    env = dict(os.environ, PATH=f"{stub}:{os.environ['PATH']}")
    return subprocess.run(["sh", str(tmp / "active-page.sh"), NOTEBOOK],
                          env=env, capture_output=True, text=True)


def test_page_journal():
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        log, journal = tmp / "messages", tmp / "page-events"
        bridge = Follower(tmp, log, journal)
        # A partial final line is completed by the next read.
        log.write_text(OPENED[:-20])
        bridge.follow()
        with log.open("a") as f:
            f.write(OPENED[-20:])
        bridge.follow()
        # The page turn reaches the old file only, then tinyrot renames it.
        with log.open("a") as f:
            f.write(LAST_TURN)
        log.rename(tmp / "messages.1")
        log.write_text(ROTATED)
        bridge.follow()
        bridge.close()

        result = resolve(tmp, log, journal)
        assert result.returncode == 0, result.stderr
        assert result.stdout == "cPage2\n"
        lines = journal.read_text().splitlines()
        # One open line, the two remaining views and the active view.
        assert len(lines) == 4, lines
        assert not any("0x970a4000" in line for line in lines)

        # A restarted bridge after the rotation keeps the open notebook.
        (tmp / "messages.1").unlink()
        restarted = Follower(tmp, log, journal)
        restarted.follow()
        restarted.close()
        result = resolve(tmp, log, journal)
        assert result.returncode == 0, result.stderr
        assert result.stdout == "cPage2\n"
        assert journal.read_text().count("Opening notebook") == 1


if __name__ == "__main__":
    test_page_journal()
