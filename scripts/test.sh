#!/bin/sh
# Runs the tests with coverage and prints the line coverage of each core file.
set -e
cd "$(dirname "$0")/.."
# With only the Command Line Tools, the build often loses the test macro plugin. Pass its path.
PLUGINS=/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
FLAGS=""
[ -d "$PLUGINS" ] && FLAGS="-Xswiftc -plugin-path -Xswiftc $PLUGINS"
swift test --enable-code-coverage $FLAGS
python3 - "$(swift test --show-codecov-path)" <<'PY'
import json, sys
for f in json.load(open(sys.argv[1]))["data"][0]["files"]:
    if "/Sources/GrailCore/" in f["filename"]:
        print(f'{f["summary"]["lines"]["percent"]:5.1f}%  {f["filename"].split("/Sources/")[1]}')
PY
