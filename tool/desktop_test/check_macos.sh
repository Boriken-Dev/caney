#!/bin/sh
# Checks caney's drops and pastes on macOS: first the drop view and pasteboard reader in a plain AppKit window (macos_native), then
# the test app's own checks (app/lib/check_macos.dart) in its two windows, each run a new start of the app.
#
#   (in tool/desktop_test/app, with windowing on)  FLUTTER_WINDOWING=true flutter build macos
#   sh tool/desktop_test/check_macos.sh [--runs 5] [--app path/to/caney_desktop_test.app] [--no-native]
#
# Run it in a logged-in session of a Mac, from the repository root. Where the Mac has no Metal device (a virtual machine's display
# adapter) the engine cannot start, so the app runs over a Metal device that draws nothing (macos_no_metal/NoMetal.m, built here
# and loaded into the app alone): all is real but the pixels. Over ssh, start it in the session of the person at the screen (`sudo launchctl asuser <uid> sudo -u <user> sh ...`). Each app run
# starts the app with CANEY_DESKTOP_CHECK naming a new folder, waits for it to end (it closes its main window when done), and reads
# its results.txt. A run passes when no line is FAIL, one is DONE and the app ends with exit code 0. The app pastes from a
# pasteboard of its own and drags with one of its own: the general pasteboard is left alone. The app comes to the front to take
# the keys it posts.
#
# The last line is `DONE <runs> run(s), <failed> failed, native <passed> passed <failed> failed`; the exit code is 1 when anything
# failed, 2 when something could not start.
set -u
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
runs=1
app="$here/app/build/macos/Build/Products/Release/caney_desktop_test.app"
native=1
while [ $# -gt 0 ]; do
  case "$1" in
    --runs) runs=$2; shift 2 ;;
    --app) app=$2; shift 2 ;;
    --no-native) native=0; shift ;;
    *) echo "unknown argument: $1"; exit 2 ;;
  esac
done

work=$(mktemp -d "${TMPDIR:-/tmp}/caney-check.XXXXXX") || exit 2
trap 'rm -rf "$work"' EXIT

native_passed=0
native_failed=0
if [ "$native" = 1 ]; then
  if ! xcrun swiftc -O -o "$work/native" "$root/macos/caney/Sources/caney/CaneyFiles.swift" \
    "$here/macos_native/DraggingStandIn.swift" "$here/macos_native/main.swift"; then
    echo "the native check did not compile"
    exit 2
  fi
  "$work/native" > "$work/native.txt" 2>&1
  native_code=$?
  grep -v '^PASS ' "$work/native.txt" | sed 's/^/  native: /'
  native_passed=$(grep -c '^PASS ' "$work/native.txt")
  native_failed=$(grep -c '^FAIL ' "$work/native.txt")
  if [ "$native_code" != 0 ] && [ "$native_failed" = 0 ]; then native_failed=1; fi
fi

binary="$app/Contents/MacOS/caney_desktop_test"
if [ ! -x "$binary" ]; then
  echo "no app at $app: build it first (see the top of this script)"
  exit 2
fi

# Whether this Mac has a Metal device; without one the app is started over the stand-in.
printf '%s\n' '#import <Metal/Metal.h>' 'int main(void) { return MTLCreateSystemDefaultDevice() != nil ? 0 : 1; }' > "$work/metal.m"
insert=""
if ! xcrun clang -fobjc-arc -framework Metal -o "$work/metal" "$work/metal.m"; then
  echo "the Metal probe did not compile"
  exit 2
fi
if ! "$work/metal"; then
  if ! xcrun clang -dynamiclib -fno-objc-arc -framework Foundation -framework Metal -framework IOSurface \
    -o "$work/libNoMetal.dylib" "$here/macos_no_metal/NoMetal.m"; then
    echo "the Metal stand-in did not compile"
    exit 2
  fi
  insert="$work/libNoMetal.dylib"
  echo "NOTE no Metal device: the app runs over a stand-in that draws nothing"
fi

failed_runs=0
run=1
while [ "$run" -le "$runs" ]; do
  folder="$work/run-$run"
  mkdir -p "$folder"
  if [ -n "$insert" ]; then
    CANEY_DESKTOP_CHECK="$folder" DYLD_INSERT_LIBRARIES="$insert" "$binary" > "$folder/app.log" 2>&1 &
  else
    CANEY_DESKTOP_CHECK="$folder" "$binary" > "$folder/app.log" 2>&1 &
  fi
  pid=$!
  waited=0
  while kill -0 "$pid" 2> /dev/null && [ "$waited" -lt 240 ]; do
    sleep 1
    waited=$((waited + 1))
  done
  if kill -0 "$pid" 2> /dev/null; then
    kill "$pid"
    echo "run $run: the app did not end in 240 s; stopped"
  fi
  wait "$pid"
  code=$?
  results="$folder/results.txt"
  [ -f "$results" ] || : > "$results"
  done_line=$(grep '^DONE ' "$results" | head -1)
  fails=$(grep -c '^FAIL ' "$results")
  dones=$(grep -c '^DONE ' "$results")
  if [ "$fails" = 0 ] && [ "$dones" = 1 ] && [ "$code" = 0 ]; then
    verdict=ok
  else
    verdict=FAILED
    failed_runs=$((failed_runs + 1))
  fi
  echo "run $run: ${done_line:-no DONE}, exit code $code, $verdict"
  if [ "$run" = 1 ] || [ "$verdict" = FAILED ]; then
    grep -v '^DONE ' "$results" | sed 's/^/  /'
    [ -s "$results" ] || sed 's/^/  log: /' "$folder/app.log" | tail -20
  fi
  run=$((run + 1))
done

echo "DONE $runs run(s), $failed_runs failed, native $native_passed passed $native_failed failed"
if [ "$failed_runs" -gt 0 ] || [ "$native_failed" -gt 0 ]; then exit 1; fi
exit 0
