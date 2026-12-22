#!/usr/bin/env bash
# Integration tests on the iOS Simulator, against the test server
# (.env.staging) or the dev server (.env.dev). Never production. See
# TESTING.md.
#
#   ci/scripts/e2e.sh [--env test|dev] [--device <udid|name>] [--out <dir>]
#                     [test files...]
#
# --env defaults to test, the server the testing TestFlight build uses.
#
# With no test files it runs the smoke test, the session store on the real
# Keychain, the two reinstall tests and the guest crawler.
#
# What it does:
#   1. Boots the simulator (default "iPhone 17 Pro Max"; pass one nobody else
#      is using) and fixes its status bar for stable screenshots.
#   2. Runs each test with `flutter test <file> -d <udid> --flavor prod` (the
#      one flavor the app ships; the tests pick the server themselves).
#   3. Saves a simulator screenshot at every "SHOT:<name>" line a test prints,
#      and collects the "REPORT:" lines into report.md.
#
# Everything goes to build/e2e/<timestamp>/: report.md, shots/, <test>.log.
# Exits 0 only if every test passed.
#
# Ported from Bojang's ci/scripts/e2e.sh (48b07d53f3), without its local
# backend and Auth emulator.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DEVICE=""
ENV_NAME="test"
OUT="$ROOT/build/e2e"
TESTS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --env) ENV_NAME="${2:?--env needs a value (test or dev)}"; shift 2 ;;
    --device) DEVICE="${2:?--device needs a simulator name or UDID}"; shift 2 ;;
    --out) OUT="${2:?--out needs a directory}"; shift 2 ;;
    *) TESTS+=("$1"); shift ;;
  esac
done

case "$ENV_NAME" in
  test) ENV_FILE=".env.staging" ;;
  dev) ENV_FILE=".env.dev" ;;
  prod|production) echo "--env $ENV_NAME: the tests never run against production"; exit 2 ;;
  *) echo "--env $ENV_NAME: use test or dev"; exit 2 ;;
esac
[ -f "$ROOT/$ENV_FILE" ] || { echo "$ENV_FILE not found (ci/scripts/create_env_files.sh)"; exit 2; }

resolve_device() { # udid or name -> udid of an available simulator
  if [[ "$1" =~ ^[0-9A-F-]{36}$ ]]; then
    xcrun simctl list devices available | grep -q "$1" && echo "$1"
  else
    xcrun simctl list devices available | grep -F -m1 "    $1 (" | grep -oE '[0-9A-F-]{36}'
  fi
}
boot() { xcrun simctl boot "$1" 2>/dev/null || true; xcrun simctl bootstatus "$1" -b >/dev/null; }

DEVICE="$(resolve_device "${DEVICE:-iPhone 17 Pro Max}" || true)"
[ -n "$DEVICE" ] || { echo "simulator not found or unavailable; pass --device"; exit 2; }
boot "$DEVICE"

if [ ${#TESTS[@]} -eq 0 ]; then
  TESTS=(
    integration_test/smoke_test.dart
    integration_test/session_store_device_test.dart
    # These two in this order, with nothing between them.
    integration_test/reinstall_1_sign_in_test.dart
    integration_test/reinstall_2_still_signed_in_test.dart
    integration_test/crawler_guest_test.dart
  )
fi

RUN="$OUT/$(date +%Y%m%d-%H%M%S)-$ENV_NAME"
mkdir -p "$RUN/shots"

cleanup() { xcrun simctl status_bar "$DEVICE" clear 2>/dev/null || true; }
trap cleanup EXIT

xcrun simctl status_bar "$DEVICE" override --time "9:41" --batteryState charged \
  --batteryLevel 100 --wifiBars 3 --cellularBars 4 2>/dev/null || true

echo "server: $ENV_NAME ($ENV_FILE)  device: $DEVICE  out: $RUN"

FAILED=()
run_test() { # test-file
  local t="$1" name log seen=0 total shot tp
  name="$(basename "$t" .dart)"
  log="$RUN/$name.log"
  echo "=== $t"
  (cd "$ROOT" && flutter test "$t" -d "$DEVICE" --flavor prod \
    --dart-define=E2E_ENV="$ENV_NAME" ${E2E_FLUTTER_ARGS:-}) >"$log" 2>&1 &
  tp=$!
  while kill -0 "$tp" 2>/dev/null; do
    total=$(tr '\r' '\n' <"$log" | grep -c "SHOT:" || true)
    while [ "$seen" -lt "${total:-0}" ]; do
      seen=$((seen + 1))
      shot=$(tr '\r' '\n' <"$log" | grep "SHOT:" | sed -n "${seen}p" | sed 's/.*SHOT://' | tr -d '[:space:]')
      xcrun simctl io "$DEVICE" screenshot "$RUN/shots/$name--$shot.png" >/dev/null 2>&1 || true
    done
    sleep 0.3
  done
  if wait "$tp"; then echo "PASS $name"; else echo "FAIL $name (log: $log)"; FAILED+=("$name"); fi
  tr '\r' '\n' <"$log" | grep "REPORT:" | sed 's/.*REPORT://' >>"$RUN/report.md" || true
}

for t in "${TESTS[@]}"; do run_test "$t"; done

echo
echo "screenshots: $RUN/shots"
[ -f "$RUN/report.md" ] && echo "report: $RUN/report.md"
if [ ${#FAILED[@]} -gt 0 ]; then echo "failed: ${FAILED[*]}"; exit 1; fi
echo "all passed"
