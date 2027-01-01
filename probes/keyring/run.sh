#!/usr/bin/env bash
# Builds the keyring probe and runs its checks against a disposable keyring:
# a temporary HOME and XDG folders, a private D-Bus session and an own
# gnome-keyring-daemon with a dummy password. The real keyring is never reached.
# The blood binary comes from $BLOOD or PATH.
set -euo pipefail

MARK=BBPROBE-DUMMY-SECRET

fail() { echo "FAIL $*" >&2; exit 1; }
ok() { echo "ok   $*"; }

# ---- inside the private session ---------------------------------------------
if [[ ${1:-} == --inside ]]; then
    work=$2
    [[ $HOME == "$work/home" && $XDG_RUNTIME_DIR == "$work/run" ]] || fail "not isolated"
    daemon=

    stop_daemon() {
        [[ -n $daemon ]] || return 0
        kill -CONT "$daemon" 2>/dev/null || true
        kill "$daemon" 2>/dev/null || true
        wait "$daemon" 2>/dev/null || true
        daemon=
    }
    trap stop_daemon EXIT

    owner() {
        dbus-send --session --print-reply --dest=org.freedesktop.DBus /org/freedesktop/DBus \
            org.freedesktop.DBus.GetConnectionUnixProcessID string:org.freedesktop.secrets \
            2>/dev/null | awk '/uint32/ { print $2 }'
    }

    # With --unlock the dummy password is read from stdin; without, the keyring stays locked.
    start_daemon() {
        if [[ ${1:-} == --unlock ]]; then
            gnome-keyring-daemon --foreground --components=secrets --unlock \
                < <(printf dummy-password) >>"$work/daemon.log" 2>&1 &
        else
            gnome-keyring-daemon --foreground --components=secrets >>"$work/daemon.log" 2>&1 &
        fi
        daemon=$!
        for _ in $(seq 100); do
            [[ $(owner) == "$daemon" ]] && return 0
            sleep 0.1
        done
        fail "own keyring daemon did not take org.freedesktop.secrets"
    }

    probe() {
        local status=0
        echo "-- $1"
        echo "$1" | timeout 120 "$work/probe" >"$work/out" 2>&1 || status=$?
        cat "$work/out"
        cat "$work/out" >>"$work/all-output"
        [[ $status == 0 ]] || fail "probe $1 (exit $status)"
    }

    start_daemon --unlock

    echo "-- roundtrip (traced)"
    echo roundtrip | timeout 120 strace -f -v -s 65536 -e trace=execve -o "$work/trace" \
        "$work/probe" >"$work/out" 2>&1 || { cat "$work/out"; fail "probe roundtrip"; }
    cat "$work/out"
    cat "$work/out" >>"$work/all-output"

    # Why the probe has a length limit: at 8192 bytes (all kept) and at 8193 (cut)
    # secret-tool alone prints the same warning and exits 0, and store is judged
    # by the exit code.
    for length in 8192 8193; do
        printf "%0${length}d" 0 | secret-tool store --label=canary app bloodbridge-canary 2>"$work/canary" \
            || fail "secret-tool exit code for $length bytes is not 0: MAX_SECRET needs a new look"
        grep -q 'password is too long' "$work/canary" \
            || fail "secret-tool gave no warning for $length bytes: MAX_SECRET needs a new look"
        [[ $(secret-tool lookup app bloodbridge-canary | wc -c) == 8192 ]] \
            || fail "secret-tool did not keep 8192 of $length bytes: MAX_SECRET needs a new look"
        ok "secret-tool alone: $length bytes, exit code 0, warning on stderr, 8192 kept"
    done

    probe seed
    stop_daemon
    start_daemon
    probe locked
    stop_daemon
    start_daemon --unlock

    kill -STOP "$daemon"
    started=$SECONDS
    probe stopped
    (( SECONDS - started < 30 )) || fail "timeouts took too long"
    kill -CONT "$daemon"
    ok "a hanging service is cut off by the timeout"
    stop_daemon

    echo "-- no session bus"
    DBUS_SESSION_BUS_ADDRESS="unix:path=$work/no-bus" probe noservice

    echo "-- session bus without a Secret Service"
    cat >"$work/bus.conf" <<'XML'
<busconfig>
  <type>session</type>
  <listen>unix:tmpdir=/tmp</listen>
  <policy context="default">
    <allow own="*"/>
    <allow send_destination="*" eavesdrop="true"/>
    <allow receive_sender="*"/>
    <allow receive_type="method_call"/>
    <allow receive_type="method_return"/>
    <allow receive_type="signal"/>
    <allow receive_type="error"/>
  </policy>
</busconfig>
XML
    echo noservice | timeout 120 dbus-run-session --config-file="$work/bus.conf" -- "$work/probe" \
        >"$work/out" 2>"$work/err" || { cat "$work/err"; fail "probe without Secret Service"; }
    grep '^ok\|^FAIL' "$work/err"
    cat "$work/out" "$work/err" >>"$work/all-output"

    echo "-- leaks"
    # Control: the same trace and search do find a secret passed as an argument.
    strace -f -v -s 65536 -e trace=execve -o "$work/control" /bin/true "$MARK"
    grep -q -- "$MARK" "$work/control" || fail "control: strace search finds nothing"
    calls=$(grep -c 'execve("/usr/bin/secret-tool"' "$work/trace") || fail "no secret-tool call traced"
    encoded=$(printf %s "$MARK" | base64 | cut -c1-24)
    if grep -q -e "$MARK" -e "$encoded" "$work/trace"; then fail "secret in argv or environment"; fi
    ok "no secret in argv or environment of $calls secret-tool calls"
    if grep -q -e "$MARK" -e "$encoded" "$work/all-output" "$work/daemon.log"; then fail "secret in output"; fi
    ok "no secret in probe output or daemon log"
    [[ -s $XDG_DATA_HOME/keyrings/login.keyring ]] || fail "temporary keyring file is missing"
    if grep -rq -e "$MARK" -e "$encoded" "$XDG_DATA_HOME/keyrings"; then fail "secret in clear on disk"; fi
    ok "temporary keyring file holds no secret in clear"
    exit 0
fi

# ---- outside ------------------------------------------------------------------
blood=${BLOOD:-blood}
for tool in "$blood" /usr/bin/secret-tool gnome-keyring-daemon dbus-run-session dbus-send strace timeout; do
    command -v "$tool" >/dev/null || { echo "missing tool: $tool" >&2; exit 2; }
done
blood=$(command -v "$blood")
here=$(cd "$(dirname "$0")" && pwd)

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -m 700 "$work/home" "$work/run" "$work/pkg"

# Build a copy, so that nothing is left in the source folder.
cp "$here"/*.blood "$work/pkg/"
(
    cd "$work/pkg"
    "$blood" check
    "$blood" lint
    "$blood" test
    "$blood" build keyring_probe.main -o "$work/probe"
)

# env -i drops DISPLAY, WAYLAND_DISPLAY and the address of the real session bus,
# so neither the real keyring nor a prompt on the desktop can be reached.
env -i PATH="$PATH" LANG=C.UTF-8 HOME="$work/home" XDG_RUNTIME_DIR="$work/run" \
    XDG_DATA_HOME="$work/home/.local/share" XDG_CONFIG_HOME="$work/home/.config" \
    XDG_CACHE_HOME="$work/home/.cache" \
    dbus-run-session -- bash "$here/run.sh" --inside "$work"
echo "all checks passed"
