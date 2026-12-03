#!/bin/sh
# Runs the tests with coverage and prints the line coverage of each core file.
set -e
cd "$(dirname "$0")/.."
# The default build system leaves the query files out of the grammar bundles, so the syntax tests fail with it.
swift test --build-system native --enable-code-coverage
python3 - "$(swift test --build-system native --show-codecov-path)" <<'PY'
import json, sys
for f in json.load(open(sys.argv[1]))["data"][0]["files"]:
    if "/Sources/GrailCore/" in f["filename"]:
        print(f'{f["summary"]["lines"]["percent"]:5.1f}%  {f["filename"].split("/Sources/")[1]}')
PY
