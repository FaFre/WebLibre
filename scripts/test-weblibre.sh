#!/usr/bin/env bash
# Run the whole apps/weblibre test suite as parallel shards.
#
# `flutter test` compiles every test file through one frontend-server process,
# one file after another, so a single run is bound by that queue (~0.7 s a file)
# rather than by the tests themselves. Each shard is its own `flutter test`
# process with its own compiler, so the queues run side by side.
#
# Usage: scripts/test-weblibre.sh [shards]   (default: 2)
#
# Measured on a 16-core machine: 1 process 4:36, 2 shards 2:33, 4 shards 10:44
# (the shards oversubscribe the CPU and each re-compiles the shared app graph).
# Keep it at 2 unless you have measured better.
#
# Prints failures only, plus one summary line per shard; exits non-zero when any
# shard failed. To run a subset (the usual case while working on a change) call
# `flutter test --no-pub <paths>` in apps/weblibre directly.
#
# Each shard also writes a JSON report, into a folder of this run's own under
# apps/weblibre/build/test-reports/, so runs at the same time (parallel
# sessions share the tree) keep their reports apart. A failed shard's report is
# kept, and the names of its failed tests are printed: the failures-only output
# has been seen to show a failure count without naming the test. A run that
# passes removes its folder.
set -u

shards="${1:-2}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT

cd "$root/apps/weblibre"

# Resolve once, up front: concurrent `pub get`s in the shards would race on the
# lockfile, and `--no-pub` below skips the resolve per shard.
flutter pub get >/dev/null || exit 1

mkdir -p "$root/apps/weblibre/build/test-reports"
reports="$(mktemp -d "$root/apps/weblibre/build/test-reports/run.XXXXXX")"

pids=()
for ((i = 0; i < shards; i++)); do
  flutter test --no-pub --reporter failures-only \
    --file-reporter "json:$reports/shard$i.json" \
    --total-shards "$shards" --shard-index "$i" >"$out/shard$i.log" 2>&1 &
  pids+=("$!")
done

# Prints "<file>: <test>" and the first line of its first error for every test
# in a JSON report that did not pass.
failed_tests() {
  python3 - "$1" <<'EOF'
import json, sys

suites, tests, errors, failed = {}, {}, {}, 0
with open(sys.argv[1]) as report:
    for line in report:
        try:
            event = json.loads(line)
        except ValueError:
            continue
        kind = event.get("type")
        if kind == "suite":
            suites[event["suite"]["id"]] = event["suite"].get("path")
        elif kind == "testStart":
            tests[event["test"]["id"]] = event["test"]
        elif kind == "error":
            errors.setdefault(event["testID"], event.get("error", ""))
        elif kind == "testDone" and event.get("result") != "success":
            failed += 1
            test = tests.get(event["testID"], {})
            print(f"  {suites.get(test.get('suiteID'), '?')}: {test.get('name', '?')}")
            message = errors.get(event["testID"], "").strip().splitlines()
            if message:
                print(f"    {message[0]}")

if not failed:
    # Seen 2026-12-15: every test passed and no error was recorded, yet the run
    # failed. The runner keeps each file's "loading" entry open until the file
    # closes, so an error after a file's tests finished can fail the run
    # without failing any test.
    print("  none: every test in the report passed and it records no error;")
    print("  the failure came from outside a test")
EOF
}

status=0
for ((i = 0; i < shards; i++)); do
  if ! wait "${pids[$i]}"; then
    status=1
    echo "=== shard $i failed ==="
    cat "$out/shard$i.log"
    echo "=== shard $i: failed tests (report: $reports/shard$i.json) ==="
    failed_tests "$reports/shard$i.json"
  else
    rm -f "$reports/shard$i.json"
  fi
  tail -n 1 "$out/shard$i.log" | sed "s/^/shard $i: /"
done
[ "$status" -eq 0 ] && rm -rf "$reports"
exit "$status"
