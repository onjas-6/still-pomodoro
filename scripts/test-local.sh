#!/bin/sh
# Run the local acceptance checks without opening or replacing the installed app.
set -eu
cd "$(dirname "$0")/.."

./scripts/test.sh
./scripts/test-journal.sh
./scripts/test-inspiration.sh
./scripts/test-focus-shortcuts.sh
STILL_INSTALL_PATH=build/Still.app ./scripts/build.sh release
./build/Still.app/Contents/MacOS/Still --self-test
