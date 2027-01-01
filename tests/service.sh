#!/usr/bin/env bash
# End-to-end checks of the background service. Builds nothing: check.sh builds the two programs.
#
#   tests/service.sh [BLOODBRIDGED [SERVICECTL]]
#
# Works in temporary XDG folders and stops only the processes it started. The checks with a second
# user need root and setpriv and are skipped without them.
set -u

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d) || exit 2
# Readable for the second user of the checks below, who needs to run the programs.
chmod 755 "$work"
mkdir "$work/bin"
cp "${1:-$root/build/bloodbridged}" "$work/bin/bloodbridged" || exit 2
cp "${2:-$root/build/servicectl}" "$work/bin/servicectl" || exit 2
bridged=$work/bin/bloodbridged
ctl=$work/bin/servicectl
umask 022

export XDG_RUNTIME_DIR=$work/run
export XDG_CONFIG_HOME=$work/config
export HOME=$work/home
mkdir -m 700 "$XDG_RUNTIME_DIR" "$HOME"
dir=$XDG_RUNTIME_DIR/bloodbridge
sock=$dir/hub.sock
settings=$XDG_CONFIG_HOME/bloodbridge/settings.json

# The processes this script started, directly or through the client: they run a program of the
# temporary folder. Other services of the user are never listed.
ours() {
    local p exe
    for p in /proc/[0-9]*; do
        exe=$(readlink "$p/exe" 2>/dev/null) || continue
        case $exe in "$work/bin/"*) echo "${p#/proc/}" ;; esac
    done
}
services() {
    local p
    for p in $(ours); do
        case $(readlink "/proc/$p/exe" 2>/dev/null) in */bloodbridged) echo "$p" ;; esac
    done
}
cleanup() {
    local p
    for p in $(ours); do kill -KILL "$p" 2>/dev/null; done
    rm -rf "$work"
}
trap cleanup EXIT

failed=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; failed=1; }
check() { local name=$1; shift; if "$@"; then pass "$name"; else fail "$name"; fi; }
has() { grep -qF -- "$2" <<<"$1"; }
# Waits up to 10 s until the command succeeds.
await() { for _ in $(seq 200); do "$@" >/dev/null 2>&1 && return 0; sleep 0.05; done; return 1; }
count() { [ "$(services | wc -l)" -eq "$1" ]; }
gone() { [ ! -e "$1" ]; }
dead() { ! kill -0 "$1" 2>/dev/null; }
mode() { stat -c %a "$1"; }

# Runs the test tool; sets `out` (stdout and stderr) and `status`.
run() {
    out=$(timeout 20 "$ctl" "$@" 2>&1)
    status=$?
}
# The run succeeds and prints the text.
says() { # text, arguments
    local want=$1
    shift
    run "$@"
    [ "$status" -eq 0 ] && has "$out" "$want" || { echo "     got $status: $out"; return 1; }
}
refused() { # text, arguments
    local want=$1
    shift
    run "$@"
    [ "$status" -eq 1 ] && has "$out" "$want" || { echo "     got $status: $out"; return 1; }
}
# bloodbridged itself, in the foreground, exits with the status and prints the text.
exits() { # status, text
    local got
    got=$(timeout 10 "$bridged" 2>&1)
    local code=$?
    [ "$code" -eq "$1" ] && has "$got" "$2" || { echo "     got $code: $got"; return 1; }
}
# Whether a service answers. Starts none.
listening() { timeout 5 "$ctl" raw '{"protocol":1,"request":"State"}' | grep -q '"State"'; }
# Starts bloodbridged in the background; sets `pid` and `log`.
serve() {
    log=$work/serve.log
    "$bridged" 2>"$log" &
    pid=$!
    await listening
}
# The background job ends within 10 s with status 0.
ends() { await dead "$1" && wait "$1"; }

# --- Start on demand ---
check "stop without a service says so" says "not running" stop
check "stop starts nothing" count 0
check "the first call starts the service" says '"theme":"vein"' state "$bridged"
check "one service runs" count 1
first=$(services)
check "the service outlives the caller" kill -0 "$first"
check "the socket folder has mode 700" test "$(mode "$dir")" = 700
check "the socket has mode 600" test "$(mode "$sock")" = 600
check "the storage folder has mode 700" test "$(mode "$XDG_CONFIG_HOME/bloodbridge")" = 700

# --- Only once ---
check "a second start exits 0 with a line on stderr" exits 0 "already running"
check "one service still runs" count 1
check "it is the first one" test "$(services)" = "$first"
check "a second call uses the running service" says '"theme":"vein"' state "$bridged"

says stopped stop >/dev/null
await count 0
callers=()
for i in $(seq 8); do
    timeout 20 "$ctl" state "$bridged" >"$work/first.$i" 2>&1 &
    callers+=("$!")
done
answered=0
for p in "${callers[@]}"; do wait "$p" && answered=$((answered + 1)); done
check "8 first calls at once are all answered" test "$answered" -eq 8
check "and leave one service" await count 1
first=$(services)

# --- Settings ---
check "settings are changed" says '"theme":"ember-2"' set "$bridged" ember-2 German Dark
check "the settings file has mode 600" test "$(mode "$settings")" = 600
check "stop ends the service" says "stopped" stop
check "the socket is gone when stop returns" gone "$sock"
check "the process ends" await dead "$first"
check "settings survive a restart" says '{"theme":"ember-2","language":"German","mode":"Dark"}' state "$bridged"
for bad in Vein 'a b' ../x "$(printf 'a%.0s' $(seq 65))"; do
    check "refuses the theme '${bad:0:12}'" refused "Refused" set "$bridged" "$bad" System System
done
check "refused themes change nothing" says '"theme":"ember-2"' state "$bridged"
chmod 644 "$settings"
check "a change with a loose file mode succeeds" says '"theme":"b"' set "$bridged" b System System
check "and restores mode 600" test "$(mode "$settings")" = 600

writers=()
for i in $(seq 12); do
    timeout 20 "$ctl" set "$bridged" "theme-$i" English Light >"$work/set.$i" 2>&1 &
    writers+=("$!")
done
wrote=0
for p in "${writers[@]}"; do wait "$p" && wrote=$((wrote + 1)); done
check "12 concurrent changes succeed" test "$wrote" -eq 12
check "the file holds one of them, whole" grep -qxE '\{"theme":"theme-([1-9]|1[0-2])","language":"English","mode":"Light"\}' "$settings"
check "no temporary file is left" test "$(ls -A "$XDG_CONFIG_HOME/bloodbridge")" = settings.json
run state "$bridged"
check "the service and the file agree" has "$out" "$(cat "$settings")"

says stopped stop >/dev/null
echo '{"theme":' >"$settings"
check "damaged settings give the defaults" says '"theme":"vein"' state "$bridged"
says stopped stop >/dev/null
rm -f "$settings"

XDG_CONFIG_HOME= check "without XDG_CONFIG_HOME it stores below HOME" says '"theme":"home"' set "$bridged" home System System
check "the file is there" test "$(mode "$HOME/.config/bloodbridge/settings.json")" = 600
says stopped stop >/dev/null

# --- Messages of another version or no valid ones ---
check "starts for the message checks" says '"theme":"vein"' state "$bridged"
newer='{"protocol":2,"request":{"SetSettings":{"settings":{"theme":"new"}}}}'
check "a newer request gets WrongVersion" says '{"protocol":1,"reply":"WrongVersion"}' raw "$newer"
check "and changes nothing" says '"theme":"vein"' state "$bridged"
check "an unknown request of a newer version gets WrongVersion" says '"reply":"WrongVersion"' raw '{"protocol":9,"request":{"Fly":{}},"extra":1}'
check "an older request gets WrongVersion" says '"reply":"WrongVersion"' raw '{"protocol":0,"request":"State"}'
check "invalid JSON gets Failed" says '"reply":{"Failed"' raw '{"protocol":1,'
check "an unknown request of this version gets Failed" says '"reply":{"Failed"' raw '{"protocol":1,"request":"Fly"}'
check "a message without a version gets Failed" says '"reply":{"Failed"' raw '{"request":"Stop"}'
check "an oversized message is refused" says "closed" oversize
before=$(date +%s%N)
silent=()
for _ in $(seq 15); do
    timeout 20 "$ctl" silent >/dev/null 2>&1 &
    silent+=("$!")
done
sleep 0.3
start=$(date +%s%N)
check "answers while 15 clients are silent" says '"theme"' state "$bridged"
check "without waiting for them" test $((($(date +%s%N) - start) / 1000000)) -lt 1500
for p in "${silent[@]}"; do wait "$p"; done
check "silent clients are cut off after about 2 s" test $((($(date +%s%N) - before) / 1000000)) -lt 8000
check "Stop of a newer version is obeyed" says '"reply":"Stopping"' raw '{"protocol":2,"request":"Stop"}'
check "and removes the socket" gone "$sock"
check "and ends the service" await count 0
says '"theme"' state "$bridged" >/dev/null
check "Stop of an older version is obeyed" says '"reply":"Stopping"' raw '{"protocol":0,"request":"Stop"}'
check "and ends the service too" await count 0

# --- The client meets a service of another version ---
pretend() { # version
    "$ctl" pretend "$1" >"$work/pretend.log" 2>&1 &
    pid=$!
    await grep -q listening "$work/pretend.log"
}
check "a newer service listens" pretend 2
check "the client fails WrongVersion for a newer service" refused "WrongVersion 2" state "$bridged"
check "also when it wants to change settings" refused "WrongVersion 2" set "$bridged" x System System
check "and leaves it running" kill -0 "$pid"
check "without starting another" count 0
check "the client stops a newer service on request" says "stopped" stop
ends "$pid"
check "an older service listens" pretend 0
check "the client replaces an older service" says '"theme"' state "$bridged"
ends "$pid"
check "the older one was told to stop" grep -q stopped "$work/pretend.log"
check "one service of this version runs" count 1
says stopped stop >/dev/null
check "it is gone" await count 0

# --- Signals and a stale socket ---
for signal in INT TERM HUP; do
    # A shell starts background jobs with SIGINT ignored, which the watcher overrides.
    check "starts directly ($signal)" serve
    kill -s "$signal" "$pid"
    check "SIG$signal ends it with status 0" ends "$pid"
    check "SIG$signal removes the socket" gone "$sock"
done
check "starts directly" serve
{ kill -KILL "$pid"; wait "$pid"; } 2>/dev/null
check "SIGKILL leaves a stale socket" test -S "$sock"
check "the client starts a service over it" says '"theme"' state "$bridged"
check "which answers" says '"theme"' state "$bridged"
says stopped stop >/dev/null
await count 0
check "starts directly again" serve
{ kill -KILL "$pid"; wait "$pid"; } 2>/dev/null
check "starts over a stale socket" serve
check "and says it removed it" await grep -q "removed a stale socket" "$log"
says stopped stop >/dev/null
ends "$pid"

# --- What must be refused ---
echo keep >"$sock"
check "refuses a file that is no socket" exits 1 "no socket is in the way"
check "and leaves it there" test "$(cat "$sock")" = keep
rm -f "$sock"
chmod 755 "$dir"
check "refuses a socket folder with mode 755" exits 1 "not a private folder"
rm -rf "$dir"
ln -s "$work/home" "$dir"
check "refuses a link as socket folder" exits 1 "not a private folder"
rm -f "$dir"
chmod 777 "$XDG_RUNTIME_DIR"
check "refuses a runtime folder others can write to" exits 1 "XDG_RUNTIME_DIR is not safe"
chmod 700 "$XDG_RUNTIME_DIR"
XDG_RUNTIME_DIR=relative check "the service refuses a relative runtime folder" exits 1 "XDG_RUNTIME_DIR is not set"
XDG_RUNTIME_DIR=relative check "the client refuses it too" refused "NoRuntimeDir" state "$bridged"
check "a program that cannot start fails CannotStart" refused "CannotStart" state "$work/bin/missing"

# --- The socket or its folder is removed ---
check "starts for the removal checks" serve
rm "$sock"
check "a service without its socket ends" ends "$pid"
check "the next call starts another" says '"theme"' state "$bridged"
says stopped stop >/dev/null
await count 0
check "starts directly once more" serve
rm -rf "$dir"
check "a new service starts while the old one still runs" says '"theme"' state "$bridged"
check "the old one ends" ends "$pid"
check "and leaves the new socket" test -S "$sock"
check "which still answers" listening
check "one service is left" await count 1
says stopped stop >/dev/null
await count 0

# --- A suspended service ---
check "starts to be suspended" serve
kill -STOP "$pid"
held=()
for _ in $(seq 20); do
    timeout 20 "$ctl" silent >/dev/null 2>&1 &
    held+=("$!")
done
sleep 0.5
check "a second start still ends, although the backlog is full" exits 0 "already running"
kill -CONT "$pid"
for p in "${held[@]}"; do wait "$p"; done
says stopped stop >/dev/null
check "the suspended one ends after all" ends "$pid"

# --- No file descriptor left for accept ---
if command -v prlimit >/dev/null; then
    check "starts for the descriptor check" serve
    limit=$(prlimit --pid "$pid" --nofile --output SOFT --noheadings | tr -d ' ')
    prlimit --pid "$pid" --nofile=3:
    timeout 20 "$ctl" raw '{"protocol":1,"request":"State"}' >"$work/limited" 2>&1 &
    waiting=$!
    check "a failing accept is logged" await grep -q "cannot accept" "$log"
    sleep 0.3
    check "and does not end the service" kill -0 "$pid"
    prlimit --pid "$pid" --nofile="$limit":
    wait "$waiting"
    check "the waiting client is answered later" grep -q '"State"' "$work/limited"
    says stopped stop >/dev/null
    ends "$pid"
else
    echo "SKIP a failing accept: needs prlimit"
fi

# --- No zombies in the caller ---
zombies() { # parent
    local f line n=0
    for f in /proc/[0-9]*/stat; do
        line=$(cat "$f" 2>/dev/null) || continue
        case ${line##*) } in "Z $1 "*) n=$((n + 1)) ;; esac
    done
    echo "$n"
}
"$ctl" cycle "$bridged" >"$work/cycle.log" 2>&1 &
caller=$!
check "one caller starts and stops three times" await grep -q cycled "$work/cycle.log"
check "the three services have ended" await count 0
sleep 0.3
check "the caller has no zombie children" test "$(zombies "$caller")" -eq 0
{ kill "$caller"; wait "$caller"; } 2>/dev/null

# --- A closed connection, a start that fails once, many clients and an older service ---
dropper() {
    "$ctl" drop >"$work/drop.log" 2>&1 &
    pid=$!
    await grep -q listening "$work/drop.log"
}
check "a service that closes without an answer listens" dropper
check "the request is sent again" says '"theme"' state "$bridged"
ends "$pid"
check "it had closed the first one" grep -q dropped "$work/drop.log"
says stopped stop >/dev/null
await count 0
cat >"$work/bin/once" <<ONCE
#!/bin/sh
if [ ! -e "$work/tried" ]; then : >"$work/tried"; exit 0; fi
exec "$bridged" "\$@"
ONCE
chmod 755 "$work/bin/once"
check "a start that brings no service is repeated" says '"theme"' state "$work/bin/once"
says stopped stop >/dev/null
await count 0
all=1
for round in $(seq 5); do
    pretend 0 || all=0
    callers=()
    for i in $(seq 8); do
        timeout 20 "$ctl" state "$bridged" >"$work/replace.$i" 2>&1 &
        callers+=("$!")
    done
    for i in $(seq 8); do
        wait "${callers[$((i - 1))]}" || { all=0; echo "     round $round: $(cat "$work/replace.$i")"; }
    done
    ends "$pid" || all=0
    says stopped stop >/dev/null
    await count 0 || all=0
done
check "8 clients replacing an older service are all answered, 5 times" test "$all" -eq 1

# A service that closes every connection late: the client gives up after about 5 seconds in all,
# not after as many tries as fit.
"$ctl" linger 2500 >"$work/linger.log" 2>&1 &
pid=$!
await grep -q listening "$work/linger.log"
SECONDS=0
check "a service that keeps closing late gets NoAnswer" refused "NoAnswer" state "$bridged"
check "after about 5 seconds" test "$SECONDS" -le 9
{ kill -KILL "$pid"; wait "$pid"; } 2>/dev/null
rm -f "$sock"

# --- The length of the socket path ---
# 102 bytes are the most: the folder, "/bloodbridge/hub.sock" (21) and nothing more.
pad=$((81 - ${#work} - 1))
if [ "$pad" -gt 0 ]; then
    long=$work/$(printf 'r%.0s' $(seq "$pad"))
    mkdir -m 700 "$long" "${long}r"
    XDG_RUNTIME_DIR=$long check "a socket path of 102 bytes works" says '"theme"' state "$bridged"
    check "it has that length" test "$(printf %s "$long/bloodbridge/hub.sock" | wc -c)" -eq 102
    XDG_RUNTIME_DIR=$long says stopped stop >/dev/null
    XDG_RUNTIME_DIR=${long}r check "one of 103 bytes does not" exits 1 "longer than 102 bytes"
else
    echo "SKIP the length of the socket path: the temporary folder is too long"
fi

# --- A caller's umask ---
mkdir -m 700 "$work/run2" "$work/home2"
masked() { (
    umask 0277
    export XDG_RUNTIME_DIR=$work/run2 HOME=$work/home2 XDG_CONFIG_HOME=
    "$@"
); }
check "starts under umask 0277" masked says '"theme"' set "$bridged" masked System System
check "the socket folder has mode 700 then" test "$(mode "$work/run2/bloodbridge")" = 700
check "the lock file has mode 600" test "$(mode "$work/run2/bloodbridge/hub.lock")" = 600
check "a new ~/.config has mode 700" test "$(mode "$work/home2/.config")" = 700
check "the storage folder too" test "$(mode "$work/home2/.config/bloodbridge")" = 700
check "the settings file has mode 600 then" test "$(mode "$work/home2/.config/bloodbridge/settings.json")" = 600
masked says stopped stop >/dev/null
await count 0
check "and starts again later" masked says '"theme":"masked"' state "$bridged"
check "where settings can be saved again" masked says '"theme":"again"' set "$bridged" again System System
masked says stopped stop >/dev/null
await count 0

# --- A linked settings file ---
echo '{"theme":"linked"}' >"$work/elsewhere.json"
rm -f "$settings"
ln -s "$work/elsewhere.json" "$settings"
check "a linked settings file is read" says '"theme":"linked"' state "$bridged"
check "but cannot be saved" refused "Refused the settings could not be saved" set "$bridged" other System System
check "the link stays" test -L "$settings"
check "and its target unchanged" test "$(cat "$work/elsewhere.json")" = '{"theme":"linked"}'
says stopped stop >/dev/null
rm -f "$settings"
await count 0

# --- Another user ---
if [ "$(id -u)" -ne 0 ] || ! command -v setpriv >/dev/null; then
    echo "SKIP client and service refuse another user: needs root and setpriv"
else
    check "starts for the user check" says '"theme"' state "$bridged"
    # Opened on purpose, so that only the checks of the user id are left.
    chmod 711 "$XDG_RUNTIME_DIR"
    chmod 755 "$dir"
    chmod 666 "$sock"
    # A user id without an account: nothing to create or delete.
    other=(setpriv --reuid=64002 --regid=64002 --clear-groups)
    got=$("${other[@]}" timeout 10 "$ctl" state "$bridged" 2>&1)
    check "the client refuses a server of another user" has "$got" "UnsafeServer"
    got=$("${other[@]}" timeout 10 "$ctl" raw '{"protocol":1,"request":"Stop"}' 2>&1)
    check "the service gives another user no reply" test "$got" = closed -o "$got" = "system error"
    check "and keeps running" says '"theme"' state "$bridged"
    chmod 700 "$XDG_RUNTIME_DIR" "$dir"
    chmod 600 "$sock"
    says stopped stop >/dev/null
fi

check "no process is left" await test -z "$(ours)"
[ "$failed" -eq 0 ] && echo "all service checks passed" || echo "some service checks failed"
exit "$failed"
