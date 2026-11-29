#!/bin/sh
# Regression checks for FocusShortcutWorker cleanup and cross-session ordering.

set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
TEMP_DIR=$(mktemp -d "${TMPDIR:-/tmp}/still-focus-shortcuts.XXXXXX")
trap 'rm -rf "$TEMP_DIR"' EXIT HUP INT TERM
export TMPDIR="$TEMP_DIR/worker-tmp"
mkdir -p "$TMPDIR"

cat > "$TEMP_DIR/main.swift" <<'SWIFT'
import Foundation

// Foundation can choose the user's macOS temp directory even when TMPDIR is set.
FocusShortcutWorker.run(shortcutsURL: URL(fileURLWithPath: CommandLine.arguments[1]),
                        temporaryDirectory: URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true))
SWIFT

swiftc \
    "$PROJECT_ROOT/Sources/Still/FocusShortcutWorker.swift" \
    "$TEMP_DIR/main.swift" \
    -o "$TEMP_DIR/focus-shortcut-worker"

cat > "$TEMP_DIR/shortcuts" <<'SH'
#!/bin/sh
set -eu

name=$2
printf '%s\n' "$name" >> "$FOCUS_TEST_LOG"
if [ "${FOCUS_TEST_BLOCK_NAME:-}" = "$name" ]; then
    : > "$FOCUS_TEST_STARTED"
    while [ ! -e "$FOCUS_TEST_RELEASE" ]; do sleep 0.01; done
fi
SH
chmod +x "$TEMP_DIR/shortcuts"

python3 - "$TEMP_DIR/focus-shortcut-worker" "$TEMP_DIR/shortcuts" "$TEMP_DIR" <<'WORKER_TEST'
import json
import os
from pathlib import Path
import subprocess
import sys
import time

worker, shortcuts, directory = sys.argv[1:]
root = Path(directory)
log = root / "actions"
started, release = root / "started", root / "release"
env = dict(os.environ, FOCUS_TEST_LOG=str(log), FOCUS_TEST_BLOCK_NAME="old start",
           FOCUS_TEST_STARTED=str(started), FOCUS_TEST_RELEASE=str(release))

def launch():
    return subprocess.Popen([worker, shortcuts, str(root / "worker-tmp")],
                            stdin=subprocess.PIPE, stdout=subprocess.PIPE, env=env)

def send(process, name, fallback=None):
    process.stdin.write((json.dumps({"name": name, "endOnDisconnect": fallback}) + "\n").encode())
    process.stdin.flush()

# An explicit end command disarms the fallback, including when followed by EOF.
with launch() as normal:
    send(normal, "start", "end")
    send(normal, "end")
    normal.stdin.close()
    assert normal.wait(timeout=5) == 0
assert log.read_text().splitlines() == ["start", "end"]
log.unlink()

# Drop both GUI pipe handles mid-start, exactly as the OS does on a force quit.
# Reopen immediately and ensure the earlier cleanup finishes before the new start.
with launch() as old, launch() as new:
    try:
        send(old, "old start", "old end")
        deadline = time.monotonic() + 5
        while not started.exists():
            if time.monotonic() >= deadline:
                raise AssertionError("The first start did not run")
            time.sleep(0.01)
        old.stdout.close()
        old.stdin.close()
        send(new, "new start", "new end")
        new.stdin.close()
        release.touch()
        assert old.wait(timeout=5) == new.wait(timeout=5) == 0
    finally:
        release.touch()
        for process in [old, new]:
            if process.poll() is None:
                process.kill()
assert log.read_text().splitlines() == ["old start", "old end", "new start", "new end"]
print("Focus shortcut worker regression checks passed")
WORKER_TEST
