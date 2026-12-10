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
set -u

shards="${1:-2}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT

cd "$root/apps/weblibre"

# Resolve once, up front: concurrent `pub get`s in the shards would race on the
# lockfile, and `--no-pub` below skips the resolve per shard.
flutter pub get >/dev/null || exit 1

pids=()
for ((i = 0; i < shards; i++)); do
  flutter test --no-pub --reporter failures-only \
    --total-shards "$shards" --shard-index "$i" >"$out/shard$i.log" 2>&1 &
  pids+=("$!")
done

status=0
for ((i = 0; i < shards; i++)); do
  if ! wait "${pids[$i]}"; then
    status=1
    echo "=== shard $i failed ==="
    cat "$out/shard$i.log"
  fi
  tail -n 1 "$out/shard$i.log" | sed "s/^/shard $i: /"
done
exit "$status"
