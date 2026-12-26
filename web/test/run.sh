#!/bin/sh
# Baut stv.html, erzeugt eine Test-DB über den Swift-Selbsttest und führt den Browser-Test aus.
# Voraussetzung (einmalig): python3 -m venv web/.venv && web/.venv/bin/pip install playwright && web/.venv/bin/python -m playwright install chromium firefox webkit
set -eu
cd "$(dirname "$0")/../.."
web/build.sh
OUT=$(swift run st-selftest --keep 2>&1 | tee /dev/stderr | sed -n 's/^Testdaten behalten: //p')
web/.venv/bin/python -I web/test/test_stv.py --db "$OUT/sync/screentool.sqlite" --sealed "$OUT/test.sqlite.enc" ${1:+--shots "$1"}
for b in chromium firefox webkit; do web/.venv/bin/python -I web/test/test_stv.py --db "$OUT/sync/screentool.sqlite" --layout --browser $b
  web/.venv/bin/python -I web/test/test_stv.py --db "$OUT/sync/screentool.sqlite" --layout --locale en-GB --browser $b
  web/.venv/bin/python -I web/test/test_stv.py --s3 "$OUT" --browser $b ${1:+--shots "$1"}; done
for b in chromium firefox webkit; do web/.venv/bin/python -I web/test/test_macs.py --data "$OUT" --browser $b ${1:+--shots "$1"}; done
for b in chromium webkit; do web/.venv/bin/python -I web/test/test_webapp.py --s3 "$OUT" --browser $b ${1:+--shots "$1"}; done
rm -rf "$OUT"
