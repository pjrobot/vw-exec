#!/usr/bin/env bats
# shellcheck disable=SC2016 # child commands are single-quoted so the CHILD expands them
# shellcheck disable=SC2030,SC2031 # each @test runs in its own subshell, so changing the environment there is the point
# Runs vw-exec against test/stub/bw, which models the parts of the real CLI
# that vw-exec relies on. The values are distinctive strings, so a leak shows
# up as a plain substring match.

bats_require_minimum_version 1.5.0

DB_VALUE='db-Zq7-secret-value'
NAS_VALUE='nas-Kx3-secret-value'

setup() {
    VW_EXEC="$BATS_TEST_DIRNAME/../vw-exec"
    export STUB_DIR="$BATS_TEST_TMPDIR/stub"
    mkdir -p "$STUB_DIR/items"
    printf '%s' "$DB_VALUE" >"$STUB_DIR/items/db"
    printf '%s' "$NAS_VALUE" >"$STUB_DIR/items/NAS admin"
    : >"$STUB_DIR/items/empty"
    : >"$STUB_DIR/items/twin"
    : >"$STUB_DIR/items/twin.dup"

    # Nothing may touch the real home directory, even through a default.
    export HOME="$BATS_TEST_TMPDIR/home"
    mkdir -p "$HOME"
    unset XDG_CACHE_HOME BW_SESSION VW_EXEC_PASSWORD_ENV VW_EXEC_SYNC

    export PATH="$BATS_TEST_DIRNAME/stub:$PATH"
    export BW_SERVER=https://vault.example.test
    export BW_CLIENTID=stub-id BW_CLIENTSECRET=stub-secret BW_PASSWORD=stub-master
    export VW_EXEC_CACHE_DIR="$BATS_TEST_TMPDIR/cache"
    OUT="$BATS_TEST_TMPDIR/child"
    export OUT
}

# Fails if a value appears anywhere vw-exec could have put it: its stdout,
# its stderr, the arguments it gave bw, its session cache, or the home dir.
refute_leak() {
    for v in "$DB_VALUE" "$NAS_VALUE"; do
        case "$output${stderr-}" in *"$v"*) echo "leaked on output: $v"; return 1 ;; esac
        if grep -rqF -- "$v" "$STUB_DIR/calls" "$VW_EXEC_CACHE_DIR" "$HOME" 2>/dev/null; then
            echo "leaked to bw's argv or a file: $v"
            return 1
        fi
    done
}

calls() { grep -c "^--nointeraction $1" "$STUB_DIR/calls" || true; }
# shellcheck disable=SC2012 # the permission string is all we read, and ls is the portable way to get it
mode() { ls -ld "$1" | cut -c1-10; }

# --- Injection ---------------------------------------------------------------

@test "injects the password into the child's environment" {
    run --separate-stderr "$VW_EXEC" -e DB=db -- sh -c 'printf %s "$DB" >"$OUT"'
    [ "$status" -eq 0 ]
    [ "$(cat "$OUT")" = "$DB_VALUE" ]
    refute_leak
}

@test "injects several, including an item name with a space" {
    run --separate-stderr "$VW_EXEC" -e DB=db -e NAS="NAS admin" -- \
        sh -c 'printf "%s|%s" "$DB" "$NAS" >"$OUT"'
    [ "$status" -eq 0 ]
    [ "$(cat "$OUT")" = "$DB_VALUE|$NAS_VALUE" ]
    refute_leak
}

@test "an item name that looks like a glob is not expanded" {
    printf '%s' "$DB_VALUE" >"$STUB_DIR/items/*"
    # Without set -f, the pair DB=* would glob to this file's name.
    mkdir "$BATS_TEST_TMPDIR/cwd"
    : >"$BATS_TEST_TMPDIR/cwd/DB=decoy"
    cd "$BATS_TEST_TMPDIR/cwd"
    run --separate-stderr "$VW_EXEC" -e DB='*' -- sh -c 'printf %s "$DB" >"$OUT"'
    [ "$status" -eq 0 ]
    [ "$(cat "$OUT")" = "$DB_VALUE" ]
    grep -qx -- '--nointeraction get password \*' "$STUB_DIR/calls"
}

@test "names vw-exec uses internally can't be injected over, and nothing leaks" {
    # The short names were the script's own variables before they were prefixed.
    for name in count names value rc quiet pairs item name status; do
        run --separate-stderr "$VW_EXEC" -e "$name=db" -- sh -c "printf %s \"\$$name\" >\"\$OUT\""
        [ "$status" -eq 0 ] || { echo "failed for $name: $stderr"; return 1; }
        [ "$(cat "$OUT")" = "$DB_VALUE" ] || { echo "child missed $name"; return 1; }
        [ "$stderr" = "vw-exec: injected 1 variable(s): $name" ] ||
            { echo "summary for $name: $stderr"; return 1; }
        refute_leak
    done
}

@test "an injected PATH doesn't reach bw" {
    run --separate-stderr "$VW_EXEC" -q -e PATH=db -e NAS="NAS admin" -- /bin/sh -c 'printf %s "$NAS" >"$OUT"'
    [ "$status" -eq 0 ]
    [ "$(cat "$OUT")" = "$NAS_VALUE" ]
}

@test "the summary line names variables, not values" {
    run --separate-stderr "$VW_EXEC" -e DB=db -e NAS="NAS admin" -- true
    [ "$status" -eq 0 ]
    [ "$output" = "" ]
    [ "$stderr" = "vw-exec: injected 2 variable(s): DB NAS" ]
}

@test "-q prints nothing of its own" {
    run --separate-stderr "$VW_EXEC" -q -e DB=db -- true
    [ "$status" -eq 0 ]
    [ "$output$stderr" = "" ]
}

@test "the child's output, stdin and exit status pass through" {
    run --separate-stderr "$VW_EXEC" -e DB=db -- sh -c 'cat; echo err >&2; exit 3' <<<"from stdin"
    [ "$status" -eq 3 ]
    [ "$output" = "from stdin" ]
    [ "$stderr" = "vw-exec: injected 1 variable(s): DB"$'\n'"err" ]
}

@test "a closed stdin or an inherited descriptor reaches the command untouched" {
    run "$VW_EXEC" -q -e DB=db -- echo ran <&-
    [ "$status" -eq 0 ]
    [ "$output" = ran ]
    echo through-fd-9 >"$BATS_TEST_TMPDIR/nine"
    run "$VW_EXEC" -q -e DB=db -- sh -c 'cat <&9' 9<"$BATS_TEST_TMPDIR/nine"
    [ "$output" = through-fd-9 ]
}

@test "-q passes the exit status through too" {
    run "$VW_EXEC" -q -e DB=db -- sh -c 'exit 4'
    [ "$status" -eq 4 ]
}

@test "the child does not inherit vw-exec's own credentials" {
    run --separate-stderr "$VW_EXEC" -e DB=db -- \
        sh -c 'echo "${BW_SESSION-unset} ${BW_PASSWORD-unset} ${BW_CLIENTID-unset} ${BW_CLIENTSECRET-unset}" >"$OUT"'
    [ "$status" -eq 0 ]
    [ "$(cat "$OUT")" = "unset unset unset unset" ]
}

# A background job of a non-interactive shell starts with INT and QUIT
# ignored. env --default-signal restores them, as a terminal would have them.
signal_reaches_command() { # signal, extra vw-exec args...
    sig="$1"; shift
    env --default-signal=INT,QUIT "$VW_EXEC" "$@" -e DB=db -- \
        sh -c 'trap "exit 7" '"$sig"'; echo ready >"$OUT"; while :; do sleep 0.1; done' 3>&- 2>/dev/null &
    pid=$!
    for _ in $(seq 50); do [ -s "$OUT" ] && break; sleep 0.1; done
    [ -s "$OUT" ] || { echo "command never started"; return 1; }
    kill -s "$sig" "$pid"
    rc=0
    wait "$pid" || rc=$?
    rm -f "$OUT"
    [ "$rc" -eq 7 ] || { echo "$sig with '$*': exit $rc"; return 1; }
}

@test "signals reach the command, Ctrl-C included" {
    env --default-signal=INT true 2>/dev/null || skip "needs env --default-signal (GNU coreutils 8.31+)"
    for sig in INT TERM HUP QUIT; do
        signal_reaches_command "$sig"
        signal_reaches_command "$sig" -q
    done
}

# --- Login, unlock and the cache ----------------------------------------------

@test "logs in, unlocks and caches the session once" {
    run "$VW_EXEC" -q -e DB=db -- true
    [ "$status" -eq 0 ]
    run "$VW_EXEC" -q -e DB=db -- true
    [ "$status" -eq 0 ]
    [ "$(calls login)" -eq 1 ]
    [ "$(calls unlock)" -eq 1 ]
    [ "$(mode "$VW_EXEC_CACHE_DIR/session")" = "-rw-------" ]
    [ "$(mode "$VW_EXEC_CACHE_DIR")" = "drwx------" ]
    [ ! -L "$VW_EXEC_CACHE_DIR/lock" ]
}

@test "syncs on every run, not only after an unlock" {
    run "$VW_EXEC" -q -e DB=db -- true
    run "$VW_EXEC" -q -e DB=db -- true
    [ "$(calls sync)" -eq 2 ]
    VW_EXEC_SYNC=0 run "$VW_EXEC" -q -e DB=db -- true
    [ "$(calls sync)" -eq 2 ]
}

@test "a stale cached session is replaced, in a private file" {
    mkdir -m 700 "$VW_EXEC_CACHE_DIR"
    printf stale >"$VW_EXEC_CACHE_DIR/session"
    chmod 644 "$VW_EXEC_CACHE_DIR/session"
    run "$VW_EXEC" -q -e DB=db -- true
    [ "$status" -eq 0 ]
    [ "$(cat "$VW_EXEC_CACHE_DIR/session")" = "$(cat "$STUB_DIR/session_key")" ]
    [ "$(mode "$VW_EXEC_CACHE_DIR/session")" = "-rw-------" ]
}

@test "a cache directory others can write to is refused" {
    mkdir -m 700 "$VW_EXEC_CACHE_DIR"
    for m in 777 770 702; do
        chmod "$m" "$VW_EXEC_CACHE_DIR"
        run --separate-stderr "$VW_EXEC" -q -e DB=db -- true
        [ "$status" -eq 1 ] || { echo "accepted mode $m"; return 1; }
        [[ "$stderr" == *"writable by others"* ]]
    done
}

@test "a symlink to a private cache directory is accepted" {
    mkdir -m 700 "$BATS_TEST_TMPDIR/real-cache"
    ln -s "$BATS_TEST_TMPDIR/real-cache" "$VW_EXEC_CACHE_DIR"
    run --separate-stderr "$VW_EXEC" -q -e DB=db -- true
    [ "$status" -eq 0 ]
    [ -f "$BATS_TEST_TMPDIR/real-cache/session" ]
}

@test "a cache directory vw-exec can't write to fails at once" {
    [ "$(id -u)" != 0 ] || skip "root can write anywhere"
    mkdir -m 500 "$VW_EXEC_CACHE_DIR"
    SECONDS=0
    run --separate-stderr "$VW_EXEC" -q -e DB=db -- true
    [ "$status" -eq 1 ]
    [[ "$stderr" == *"can't write to"* ]]
    [ "$SECONDS" -lt 5 ]
}

@test "an empty VW_EXEC_CACHE_DIR caches nothing, anywhere" {
    export VW_EXEC_CACHE_DIR=''
    run "$VW_EXEC" -q -e DB=db -- true
    [ "$status" -eq 0 ]
    run "$VW_EXEC" -q -e DB=db -- true
    [ "$status" -eq 0 ]
    [ "$(calls unlock)" -eq 2 ]
    [ -z "$(find "$HOME" -type f)" ]
}

@test "the default cache is under XDG_CACHE_HOME, then HOME" {
    unset VW_EXEC_CACHE_DIR
    run "$VW_EXEC" -q -e DB=db -- true
    [ -f "$HOME/.cache/vw-exec/session" ]
    export XDG_CACHE_HOME="$BATS_TEST_TMPDIR/xdg"
    rm -f "$STUB_DIR/session_key"
    run "$VW_EXEC" -q -e DB=db -- true
    [ -f "$XDG_CACHE_HOME/vw-exec/session" ]
}

@test "no HOME and no cache settings means no cache, not a crash" {
    unset VW_EXEC_CACHE_DIR HOME
    run --separate-stderr "$VW_EXEC" -q -e DB=db -- sh -c 'printf %s "$DB" >"$OUT"'
    [ "$status" -eq 0 ]
    [ "$(cat "$OUT")" = "$DB_VALUE" ]
}

@test "a cached session needs no master password" {
    run "$VW_EXEC" -q -e DB=db -- true
    [ "$status" -eq 0 ]
    unset BW_PASSWORD BW_CLIENTID BW_CLIENTSECRET
    run --separate-stderr "$VW_EXEC" -q -e DB=db -- sh -c 'printf %s "$DB" >"$OUT"'
    [ "$status" -eq 0 ]
    [ "$(cat "$OUT")" = "$DB_VALUE" ]
    [ "$(calls unlock)" -eq 1 ]
}

@test "an unlocked BW_SESSION is used without the credentials" {
    : >"$STUB_DIR/logged_in"
    printf '%s' "$BW_SERVER" >"$STUB_DIR/server"
    printf mine >"$STUB_DIR/session_key"
    unset BW_CLIENTID BW_CLIENTSECRET BW_PASSWORD
    BW_SESSION=mine run "$VW_EXEC" -q -e DB=db -- sh -c 'printf %s "$DB" >"$OUT"'
    [ "$status" -eq 0 ]
    [ "$(cat "$OUT")" = "$DB_VALUE" ]
    [ "$(calls unlock)" -eq 0 ]
    [ "$(calls login)" -eq 0 ]
    [ ! -e "$VW_EXEC_CACHE_DIR/session" ]
}

@test "a stale BW_SESSION falls back to the cached key before unlocking" {
    : >"$STUB_DIR/logged_in"
    printf '%s' "$BW_SERVER" >"$STUB_DIR/server"
    printf cached >"$STUB_DIR/session_key"
    mkdir -m 700 "$VW_EXEC_CACHE_DIR"
    printf cached >"$VW_EXEC_CACHE_DIR/session"
    BW_SESSION=stale run "$VW_EXEC" -q -e DB=db -- true
    [ "$status" -eq 0 ]
    [ "$(calls unlock)" -eq 0 ]
}

@test "a lock left by a run that died is taken over" {
    mkdir -m 700 "$VW_EXEC_CACHE_DIR"
    sh -c 'exit 0' & dead=$!
    wait "$dead"
    ln -s "$dead@$(uname -n)" "$VW_EXEC_CACHE_DIR/lock"
    SECONDS=0
    run "$VW_EXEC" -q -e DB=db -- true
    [ "$status" -eq 0 ]
    [ "$SECONDS" -lt 5 ]
    [ ! -L "$VW_EXEC_CACHE_DIR/lock" ]
}

@test "a lock held on another host is taken over after VW_EXEC_LOCK_WAIT" {
    mkdir -m 700 "$VW_EXEC_CACHE_DIR"
    ln -s "1@some-other-container" "$VW_EXEC_CACHE_DIR/lock"
    VW_EXEC_LOCK_WAIT=1 run "$VW_EXEC" -q -e DB=db -- true
    [ "$status" -eq 0 ]
    [ ! -L "$VW_EXEC_CACHE_DIR/lock" ]
}

@test "a directory where the lock should be is refused, not written into" {
    mkdir -m 700 "$VW_EXEC_CACHE_DIR"
    mkdir "$VW_EXEC_CACHE_DIR/lock"
    run --separate-stderr "$VW_EXEC" -q -e DB=db -- true
    [ "$status" -eq 1 ]
    [[ "$stderr" == *"is not a vw-exec lock"* ]]
    [ -z "$(ls -A "$VW_EXEC_CACHE_DIR/lock")" ]
}

@test "a run that waited for the lock uses the key the holder cached" {
    mkdir -m 700 "$VW_EXEC_CACHE_DIR"
    : >"$STUB_DIR/logged_in"
    printf '%s' "$BW_SERVER" >"$STUB_DIR/server"
    sleep 30 & holder=$!
    ln -s "$holder@$(uname -n)" "$VW_EXEC_CACHE_DIR/lock"
    # The "holder" finishes its unlock two seconds in.
    (sleep 2; printf fresh >"$STUB_DIR/session_key"; printf fresh >"$VW_EXEC_CACHE_DIR/session"
        rm -f "$VW_EXEC_CACHE_DIR/lock"; kill "$holder") 3>&- &
    run "$VW_EXEC" -q -e DB=db -- true
    [ "$status" -eq 0 ]
    [ "$(calls unlock)" -eq 0 ]
}

@test "concurrent cold starts unlock once" {
    for i in 1 2 3 4; do
        "$VW_EXEC" -q -e DB=db -- sh -c 'printf %s "$DB" >"$OUT.'"$i"'"' 3>&- &
    done
    wait
    for i in 1 2 3 4; do [ "$(cat "$OUT.$i")" = "$DB_VALUE" ]; done
    [ "$(calls login)" -eq 1 ]
    [ "$(calls unlock)" -eq 1 ]
}

@test "the lock wait is timed per owner, not across a queue of owners" {
    mkdir -m 700 "$VW_EXEC_CACHE_DIR"
    : >"$STUB_DIR/logged_in"
    printf '%s' "$BW_SERVER" >"$STUB_DIR/server"
    # Three live owners in turn, two seconds each: six seconds in all, past a
    # two-second wait, but no single owner holds it that long.
    # Each hand-over is an atomic rename, so the lock is never free for vw-exec to take.
    (for _ in 1 2 3; do
        sleep 30 & h=$!
        ln -s "$h@$(uname -n)" "$VW_EXEC_CACHE_DIR/next"
        mv -f "$VW_EXEC_CACHE_DIR/next" "$VW_EXEC_CACHE_DIR/lock"
        sleep 1.5; kill "$h"
    done
    printf fresh >"$STUB_DIR/session_key"; printf fresh >"$VW_EXEC_CACHE_DIR/session"
    rm -f "$VW_EXEC_CACHE_DIR/lock") 3>&- &
    sleep 0.2
    VW_EXEC_LOCK_WAIT=2 run "$VW_EXEC" -q -e DB=db -- true
    [ "$status" -eq 0 ]
    [ "$(calls unlock)" -eq 0 ]
}

@test "a session invalidated mid-run says so" {
    printf '%s' "$NAS_VALUE" >"$STUB_DIR/items/rotating"
    : >"$STUB_DIR/items/rotating.revoke"
    run --separate-stderr "$VW_EXEC" -e DB=db -e X=rotating -- sh -c ': >"$OUT"'
    [ "$status" -eq 1 ]
    [[ "$stderr" == *"the session stopped working while reading 'rotating'"* ]]
    [ ! -e "$OUT" ]
    refute_leak
}

@test "VW_EXEC_PASSWORD_ENV names the master password variable" {
    unset BW_PASSWORD
    export MY_MASTER=stub-master VW_EXEC_PASSWORD_ENV=MY_MASTER
    run "$VW_EXEC" -q -e DB=db -- sh -c 'printf %s "${MY_MASTER-unset}" >"$OUT"'
    [ "$status" -eq 0 ]
    [ "$(cat "$OUT")" = unset ]
    grep -q -- '^--nointeraction unlock --passwordenv MY_MASTER --raw$' "$STUB_DIR/calls"
}

# --- Servers ------------------------------------------------------------------

@test "a login to a different server is replaced" {
    : >"$STUB_DIR/logged_in"
    printf https://other.example.test >"$STUB_DIR/server"
    run "$VW_EXEC" -q -e DB=db -- true
    [ "$status" -eq 0 ]
    [ "$(calls logout)" -eq 1 ]
    [ "$(cat "$STUB_DIR/server")" = "$BW_SERVER" ]
}

@test "BW_SERVER is compared as bw stores it" {
    for url in https://vault.example.test/ vault.example.test vault.example.test//; do
        BW_SERVER="$url" run "$VW_EXEC" -q -e DB=db -- true
        [ "$status" -eq 0 ] || { echo "failed for $url"; return 1; }
    done
    [ "$(calls logout)" -eq 0 ]
    [ "$(calls login)" -eq 1 ]
}

@test "a different server's login is left alone when there's no API key to replace it" {
    : >"$STUB_DIR/logged_in"
    printf https://other.example.test >"$STUB_DIR/server"
    unset BW_CLIENTSECRET
    run --separate-stderr "$VW_EXEC" -q -e DB=db -- true
    [ "$status" -eq 1 ]
    [[ "$stderr" == *"logged in to https://other.example.test, not"* ]]
    [ "$(calls logout)" -eq 0 ]
}

# --- Failures -------------------------------------------------------------------

@test "a missing item names the item and stops before the command" {
    run --separate-stderr "$VW_EXEC" -e DB=db -e X=nope -- sh -c ': >"$OUT"'
    [ "$status" -eq 1 ]
    [[ "$stderr" == "vw-exec: could not read item 'nope'"* ]]
    [[ "$stderr" != *"Not found."* ]]
    [ ! -e "$OUT" ]
    refute_leak
}

@test "an ambiguous name fails rather than picking one" {
    run --separate-stderr "$VW_EXEC" -e DB=db -e X=twin -- true
    [ "$status" -eq 1 ]
    [[ "$stderr" == *"use its id"* ]]
    refute_leak
}

@test "an empty password is refused" {
    run --separate-stderr "$VW_EXEC" -e DB=db -e X=empty -- true
    [ "$status" -eq 1 ]
    [[ "$stderr" == *"item 'empty' has an empty password"* ]]
    refute_leak
}

@test "a wrong master password fails at unlock" {
    BW_PASSWORD=wrong run --separate-stderr "$VW_EXEC" -e DB=db -- true
    [ "$status" -eq 1 ]
    [[ "$stderr" == *"unlock failed"* ]]
    [ ! -L "$VW_EXEC_CACHE_DIR/lock" ]
    refute_leak
}

@test "a locked vault with no way to unlock says what to do" {
    unset BW_PASSWORD
    run --separate-stderr "$VW_EXEC" -e DB=db -- true
    [ "$status" -eq 1 ]
    [[ "$stderr" == *"the vault is locked: set BW_PASSWORD"* ]]
}

@test "not logged in and no API key says what to do" {
    unset BW_CLIENTID
    run --separate-stderr "$VW_EXEC" -e DB=db -- true
    [ "$status" -eq 1 ]
    [[ "$stderr" == *"bw is not logged in"* ]]
}

@test "usage errors are caught before bw is called" {
    for args in "-e DB=db true" "-e DB=db --" "-- true" "-e DB -- true" "-e 1X=db -- true" \
        "-e X-Y=db -- true" "-e DB= -- true" "-e BW_SESSION=db -- true" "-e BW_PASSWORD=db -- true" \
        "-e _vw_x=db -- true" "-e IFS=db -- true" "-e DB=db -e DB=twin -- true" "-e X=--help -- true" \
        "--bogus -- true" "-e"; do
        # shellcheck disable=SC2086 # word splitting is the point
        run "$VW_EXEC" $args
        [ "$status" -eq 1 ] || { echo "accepted: $args"; return 1; }
    done
    [ ! -e "$STUB_DIR/calls" ]
}

@test "--help prints usage" {
    run "$VW_EXEC" --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"Usage: vw-exec"* ]]
}

@test "--version prints the version the changelog has a section for" {
    run "$VW_EXEC" --version
    [ "$status" -eq 0 ]
    [[ "$output" =~ ^vw-exec\ [0-9]+\.[0-9]+\.[0-9]+$ ]]
    grep -q "^## ${output#vw-exec } " "$BATS_TEST_DIRNAME/../CHANGELOG.md"
}

# --- scripts/live-check.sh -------------------------------------------------------

@test "live-check passes against a working vw-exec" {
    printf '%s' "$DB_VALUE" >"$STUB_DIR/items/live check"
    VW_EXEC_CHECK_ITEM="live check" VW_EXEC_CHECK_VALUE="$DB_VALUE" \
        run "$BATS_TEST_DIRNAME/../scripts/live-check.sh"
    [ "$status" -eq 0 ]
    [[ "$output" == *"result: pass"* ]]
    refute_leak
}

@test "live-check never prints the value, even from a vw-exec that leaks it" {
    printf '#!/bin/sh\necho "leaked: $VW_EXEC_CHECK_VALUE" >&2\nexit 1\n' >"$BATS_TEST_TMPDIR/leaky"
    chmod +x "$BATS_TEST_TMPDIR/leaky"
    VW_EXEC="$BATS_TEST_TMPDIR/leaky" VW_EXEC_CHECK_ITEM=x VW_EXEC_CHECK_VALUE="$DB_VALUE" \
        run "$BATS_TEST_DIRNAME/../scripts/live-check.sh"
    [ "$status" -eq 1 ]
    [[ "$output" == *"result: FAIL"* ]]
    refute_leak
}
