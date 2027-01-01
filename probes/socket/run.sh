#!/usr/bin/env bash
# Checks, tests and builds the probe in a temporary folder, then tries the hub. See README.md.
set -u

blood=${BLOOD:-$(command -v blood)}
[ -x "$blood" ] || { echo "no blood binary: set BLOOD or put blood on PATH" >&2; exit 2; }
blood=$(readlink -f "$blood")
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d) || exit 2
pids=()
cleanup() {
    for p in "${pids[@]}"; do kill "$p" 2>/dev/null; done
    rm -rf "$work"
}
trap cleanup EXIT
umask 022
chmod 755 "$work"

failed=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; failed=1; }
check() { local name=$1; shift; if "$@"; then pass "$name"; else fail "$name"; fi; }
has() { grep -q -- "$2" "$1"; }
count() { grep -c -- "$2" "$1"; }
# Waits up to 10 s until the command succeeds.
await() { for _ in $(seq 200); do "$@" >/dev/null 2>&1 && return 0; sleep 0.05; done; return 1; }
at_least() { [ "$(count "$1" "$2")" -ge "$3" ]; }

mkdir "$work/pkg" "$work/bin" "$work/run"
cp -r "$here/package.blood" "$here/src" "$work/pkg/"
(
    cd "$work/pkg" || exit 1
    "$blood" check || exit 1
    "$blood" lint >../lint.log 2>&1 || { cat ../lint.log; exit 1; }
    if grep -E 'warning|advice' ../lint.log; then exit 1; fi
    "$blood" test || exit 1
    "$blood" build hubprobe.server.main -o ../bin/hub || exit 1
    "$blood" build hubprobe.client.main -o ../bin/client || exit 1
) || { echo "FAIL build"; exit 1; }
pass "check, lint, test, build"

hub=$work/bin/hub
client=$work/bin/client
export XDG_RUNTIME_DIR=$work/run
chmod 700 "$XDG_RUNTIME_DIR"
dir=$XDG_RUNTIME_DIR/bloodbridge-probe
sock=$dir/hub.sock

start_hub() { # log file
    "$hub" 2>"$1" &
    hub_pid=$!
    pids+=("$hub_pid")
    await has "$1" "hub: listening"
}
stop_hub() { kill -TERM "$hub_pid"; wait "$hub_pid"; }
ask() { [ "$(timeout 10 "$client" "$1" 2>&1)" = "ok: $1" ]; }
refuses() { # message
    timeout 10 "$hub" 2>"$work/refused.log"
    [ $? -eq 1 ] && has "$work/refused.log" "$1"
}

env -u XDG_RUNTIME_DIR timeout 10 "$hub" 2>"$work/noenv.log"
check "refuses to start without XDG_RUNTIME_DIR" test $? -eq 1 -a -n "$(grep 'not set' "$work/noenv.log")"

check "starts" start_hub "$work/hub.log"
check "folder has mode 700" test "$(stat -c %a "$dir")" = 700
check "socket has mode 600" test "$(stat -c %a "$sock")" = 600
check "answers a request" ask hello
check "refuses a second instance" refuses "already running"
check "first instance still answers" ask again

timeout 10 "$client" --test-oversize 2>"$work/big.log"
check "refuses an oversized message" await has "$work/hub.log" "refused message of 1000000 bytes"

# 15 of the 16 workers are held by clients that send half a length prefix.
: >"$work/silent.log"
for _ in $(seq 15); do
    timeout 20 "$client" --test-silent 2>>"$work/silent.log" &
    pids+=("$!")
done
check "15 silent clients connect" await at_least "$work/silent.log" "client: connected" 15
before=$(date +%s%N)
check "answers while they are silent" ask quick
ms=$((($(date +%s%N) - before) / 1000000))
check "answer took ${ms} ms, less than the 2000 ms read timeout" test "$ms" -lt 1500
check "read timeout closes all 15" await at_least "$work/silent.log" "hub closed the connection" 15
check "hub logs the timeouts" await at_least "$work/hub.log" "client timed out" 15

timeout 20 "$client" --test-silent 2>"$work/last.log" &
pids+=("$!")
await has "$work/last.log" "client: connected"
before=$(date +%s%N)
check "SIGTERM ends the hub with status 0" stop_hub
ms=$((($(date +%s%N) - before) / 1000000))
check "shutdown with a silent client took ${ms} ms" test "$ms" -lt 1500
check "shutdown removes the socket" test ! -e "$sock"

check "starts again" start_hub "$work/hub2.log"
kill -KILL "$hub_pid"
wait "$hub_pid" 2>/dev/null
check "SIGKILL leaves a stale socket file" test -S "$sock"
check "starts over the stale file" start_hub "$work/hub3.log"
check "says it removed it" has "$work/hub3.log" "removed stale socket"
check "answers afterwards" ask fresh
stop_hub

# The lock alone must refuse: nobody listens and no socket exists.
exec 9>>"$dir/hub.lock"
flock -n 9 || fail "could not take the lock"
check "no socket before the lock check" test ! -e "$sock"
check "refuses to start while the lock is held" refuses "already running"
exec 9>&-

echo keep >"$sock"
check "refuses a file that is no socket" refuses "no socket is in the way"
check "and leaves it there" test "$(cat "$sock")" = keep
rm -f "$sock"

chmod 755 "$dir"
check "refuses an existing folder with mode 755" refuses "not a private folder"
rm -rf "$dir"
ln -s "$work/bin" "$dir"
check "refuses a symbolic link as folder" refuses "not a private folder"
rm -f "$dir"
chmod 777 "$XDG_RUNTIME_DIR"
check "refuses a runtime folder others can write to" refuses "XDG_RUNTIME_DIR is not safe"
chmod 700 "$XDG_RUNTIME_DIR"

if [ "$(id -u)" -ne 0 ] || ! command -v setpriv >/dev/null; then
    echo "SKIP folder of another user is refused: needs root and setpriv"
    echo "SKIP client refuses a server of another user: needs root and setpriv"
    echo "SKIP other user cannot connect: needs root and setpriv"
    echo "SKIP peer uid check refuses another user: needs root and setpriv"
else
    # Two user ids without accounts: nothing to create or delete.
    owner=(setpriv --reuid=64001 --regid=64001 --clear-groups)
    other=(setpriv --reuid=64002 --regid=64002 --clear-groups)
    # Mode 0700 and root can open it, so only the owner check can refuse.
    mkdir -m 700 "$dir"
    chown 64002:64002 "$dir"
    check "refuses a folder owned by another user" refuses "not a private folder"
    rm -rf "$dir"

    export XDG_RUNTIME_DIR=$work/owner-run
    dir=$XDG_RUNTIME_DIR/bloodbridge-probe
    mkdir "$XDG_RUNTIME_DIR"
    chown 64001:64001 "$XDG_RUNTIME_DIR"
    # Wider than the usual 0700, so that the checks below rest on the probe's own folder.
    chmod 711 "$XDG_RUNTIME_DIR"

    "${owner[@]}" "$hub" 2>"$work/owner.log" &
    hub_pid=$!
    pids+=("$hub_pid")
    check "hub starts as the first user" await has "$work/owner.log" "hub: listening"
    check "first user is answered" test "$("${owner[@]}" timeout 10 "$client" mine 2>&1)" = "ok: mine"
    "${other[@]}" timeout 10 "$client" theirs >"$work/other.log" 2>&1
    check "other user cannot connect" test $? -eq 1 -a -n "$(grep 'permission denied' "$work/other.log")"
    stop_hub

    # TEST ONLY: open the folder and the socket to everybody, so that only the peer check is left.
    chmod 755 "$dir"
    "${owner[@]}" "$hub" --test-loose-permissions 2>"$work/loose.log" &
    hub_pid=$!
    pids+=("$hub_pid")
    check "hub starts with loose permissions (test only)" await has "$work/loose.log" "hub: listening"
    check "socket is open to all in this test" test "$(stat -c %a "$dir/hub.sock")" = 666
    "${other[@]}" timeout 10 "$client" theirs >"$work/other2.log" 2>&1
    check "client refuses a server of another user" test $? -eq 1 -a -n "$(grep 'not run by this user' "$work/other2.log")"
    # This request skips the client's own check, so only the hub can stop it.
    "${other[@]}" timeout 10 "$client" --test-foreign >"$work/other3.log" 2>&1
    check "hub gives another user no reply" test $? -eq 1 -a -n "$(grep -E 'closed by hub|connection failed' "$work/other3.log")"
    check "peer uid check refused uid 64002" await has "$work/loose.log" "refused peer uid=64002"
    check "first user is still answered" test "$("${owner[@]}" timeout 10 "$client" still 2>&1)" = "ok: still"
    stop_hub
fi

[ "$failed" -eq 0 ] && echo "all checks passed" || echo "some checks failed"
exit "$failed"
