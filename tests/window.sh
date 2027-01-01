#!/usr/bin/env bash
# End-to-end check of the window program against the built service: opening the window starts the
# service, closing it leaves the service running, and `bloodbridge stop` ends it. Builds nothing:
# check.sh builds the two programs.
#
#   tests/window.sh [BLOODBRIDGE [BLOODBRIDGED]]
#
# Works in temporary XDG folders on its own X server and stops only the processes it started. Needs
# xvfb-run and xdotool, and is skipped without them. In CI both must be there.
set -u

root=$(cd "$(dirname "$0")/.." && pwd)
# The processes this check started, directly or through the window: they run a program of the
# temporary folder. Other services of the user are never listed.
running() { # program name
    local p
    for p in /proc/[0-9]*; do
        [ "$(readlink "$p/exe" 2>/dev/null)" = "$work/bin/$1" ] && echo "${p#/proc/}"
    done
}
cleanup() {
    local p
    for p in $(running bloodbridge) $(running bloodbridged); do kill -KILL "$p" 2>/dev/null; done
}
# The outer run only builds the folders and starts the X server.
if [ "${1:-}" != --inside ]; then
    for tool in xvfb-run xdotool; do
        if ! command -v "$tool" >/dev/null; then
            [ "${CI:-}" != true ] || { echo "FAIL the window check needs $tool" >&2; exit 1; }
            echo "SKIP window check: $tool is not installed"
            exit 0
        fi
    done
    # Not below TMPDIR: xvfb-run breaks on a folder with spaces.
    work=$(mktemp -d /tmp/bloodbridge-window.XXXXXX) || exit 2
    # Also covers an inner run that was cut off by the time limit.
    trap 'cleanup; rm -rf "$work"' EXIT
    mkdir -m 700 "$work/bin" "$work/run" "$work/config" "$work/home"
    cp "${1:-$root/build/bloodbridge}" "$work/bin/bloodbridge" || exit 2
    cp "${2:-$root/build/bloodbridged}" "$work/bin/bloodbridged" || exit 2
    XDG_RUNTIME_DIR=$work/run XDG_CONFIG_HOME=$work/config HOME=$work/home WAYLAND_DISPLAY= TMPDIR=/tmp \
        timeout 90 xvfb-run -a -s "-screen 0 1280x800x24" bash "$root/tests/window.sh" --inside "$work"
    exit
fi

work=$2
sock=$XDG_RUNTIME_DIR/bloodbridge/hub.sock
trap cleanup EXIT

failed=0
check() { local name=$1; shift; if "$@"; then echo "ok   $name"; else echo "FAIL $name"; failed=1; fi; }
# Waits up to 15 s until the command succeeds.
await() { for _ in $(seq 150); do "$@" >/dev/null 2>&1 && return 0; sleep 0.1; done; return 1; }
serving() { [ -S "$sock" ] && [ -n "$(running bloodbridged)" ]; }
no_service() { [ -z "$(running bloodbridged)" ]; }
window_id() { xdotool search --name '^BloodBridge$' 2>/dev/null | head -n 1 | grep .; }
# Presses the close button at the top right until the window program has ended. The first frames
# may not take input yet.
close_window() {
    local WIDTH=0
    for _ in $(seq 20); do
        kill -0 "$pid" 2>/dev/null || return 0
        eval "$(xdotool getwindowgeometry --shell "$(window_id)" 2>/dev/null)"
        [ "$WIDTH" -gt 0 ] && xdotool mousemove $((WIDTH - 23)) 26 click 1
        sleep 0.5
    done
    return 1
}

check "no service runs before" no_service
"$work/bin/bloodbridge" 2>"$work/window.log" &
pid=$!
check "the window opens" await window_id
check "and starts the service" await serving
service=$(running bloodbridged)
check "its close button ends the window program" close_window
# The exit status counts only if the program ended by itself.
if kill -0 "$pid" 2>/dev/null; then kill -KILL "$pid"; fi
check "with status 0" wait "$pid"
sleep 0.5
check "the service still runs" test "$(running bloodbridged)" = "$service"
out=$(DISPLAY= timeout 20 "$work/bin/bloodbridge" stop 2>&1)
status=$?
check "bloodbridge stop reports it without a display" test "$status:$out" = "0:BloodBridge service stopped"
check "and the service ends" await no_service

[ "$failed" -eq 0 ] || { sed 's/^/     window: /' "$work/window.log"; echo "the window check failed"; exit 1; }
echo "the window check passed"
