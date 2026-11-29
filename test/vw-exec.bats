#!/usr/bin/env bats
# shellcheck disable=SC2016 # child commands are single-quoted so the CHILD expands them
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

    export PATH="$BATS_TEST_DIRNAME/stub:$PATH"
    export BW_SERVER=https://vault.example.test
    export BW_CLIENTID=stub-id BW_CLIENTSECRET=stub-secret BW_PASSWORD=stub-master
    export VW_EXEC_CACHE_DIR="$BATS_TEST_TMPDIR/cache"
    unset BW_SESSION VW_EXEC_PASSWORD_ENV
    OUT="$BATS_TEST_TMPDIR/child"
    export OUT
}

# Fails if a value appears anywhere vw-exec could have put it: its stdout,
# its stderr, the arguments it gave bw, or its session cache.
refute_leak() {
    for v in "$DB_VALUE" "$NAS_VALUE"; do
        case "$output$stderr" in *"$v"*) echo "leaked on output: $v"; return 1 ;; esac
        ! grep -rqF -- "$v" "$STUB_DIR/calls" "$VW_EXEC_CACHE_DIR" 2>/dev/null ||
            { echo "leaked to bw's argv or the cache: $v"; return 1; }
    done
}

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
    run --separate-stderr "$VW_EXEC" -e DB='*' -- sh -c 'printf %s "$DB" >"$OUT"'
    [ "$status" -eq 0 ]
    [ "$(cat "$OUT")" = "$DB_VALUE" ]
}

@test "the summary line names variables, not values" {
    run --separate-stderr "$VW_EXEC" -e DB=db -e NAS="NAS admin" -- true
    [ "$status" -eq 0 ]
    [ "$output" = "" ]
    [ "$stderr" = "vw-exec: injected 2 variable(s): DB NAS; command exited 0" ]
}

@test "-q prints nothing of its own" {
    run --separate-stderr "$VW_EXEC" -q -e DB=db -- true
    [ "$status" -eq 0 ]
    [ "$output$stderr" = "" ]
}

@test "the child's output and exit status pass through" {
    run --separate-stderr "$VW_EXEC" -e DB=db -- sh -c 'echo out; echo err >&2; exit 3'
    [ "$status" -eq 3 ]
    [ "$output" = out ]
    [ "${stderr%%$'\n'*}" = err ]
    [[ "$stderr" == *"command exited 3" ]]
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

@test "logs in, unlocks and caches the session once" {
    run "$VW_EXEC" -q -e DB=db -- true
    [ "$status" -eq 0 ]
    run "$VW_EXEC" -q -e DB=db -- true
    [ "$status" -eq 0 ]
    [ "$(grep -c '^login' "$STUB_DIR/calls")" -eq 1 ]
    [ "$(grep -c '^unlock' "$STUB_DIR/calls")" -eq 1 ]
    [ "$(stat -c %a "$VW_EXEC_CACHE_DIR/session")" = 600 ]
    [ "$(stat -c %a "$VW_EXEC_CACHE_DIR")" = 700 ]
}

@test "a stale cached session is replaced" {
    mkdir -p "$VW_EXEC_CACHE_DIR"
    printf stale >"$VW_EXEC_CACHE_DIR/session"
    run "$VW_EXEC" -q -e DB=db -- true
    [ "$status" -eq 0 ]
    [ "$(cat "$VW_EXEC_CACHE_DIR/session")" = "$(cat "$STUB_DIR/session_key")" ]
}

@test "an empty VW_EXEC_CACHE_DIR caches nothing" {
    VW_EXEC_CACHE_DIR='' run "$VW_EXEC" -q -e DB=db -- true
    [ "$status" -eq 0 ]
    run "$VW_EXEC" -q -e DB=db -- true
    [ "$(grep -c '^unlock' "$STUB_DIR/calls")" -eq 2 ]
}

@test "an unlocked BW_SESSION is used without the credentials" {
    : >"$STUB_DIR/logged_in"
    printf '%s' "$BW_SERVER" >"$STUB_DIR/server"
    printf mine >"$STUB_DIR/session_key"
    unset BW_CLIENTID BW_CLIENTSECRET BW_PASSWORD
    BW_SESSION=mine run "$VW_EXEC" -q -e DB=db -- sh -c 'printf %s "$DB" >"$OUT"'
    [ "$status" -eq 0 ]
    [ "$(cat "$OUT")" = "$DB_VALUE" ]
    run ! grep -q '^unlock\|^login' "$STUB_DIR/calls"
    [ ! -e "$VW_EXEC_CACHE_DIR/session" ]
}

@test "VW_EXEC_PASSWORD_ENV names the master password variable" {
    unset BW_PASSWORD
    export MY_MASTER=stub-master VW_EXEC_PASSWORD_ENV=MY_MASTER
    run "$VW_EXEC" -q -e DB=db -- sh -c 'printf %s "${MY_MASTER-unset}" >"$OUT"'
    [ "$status" -eq 0 ]
    [ "$(cat "$OUT")" = unset ]
    grep -q '^unlock --passwordenv MY_MASTER --raw$' "$STUB_DIR/calls"
}

@test "a login to a different server is replaced" {
    : >"$STUB_DIR/logged_in"
    printf https://other.example.test >"$STUB_DIR/server"
    run "$VW_EXEC" -q -e DB=db -- true
    [ "$status" -eq 0 ]
    grep -q '^logout' "$STUB_DIR/calls"
    [ "$(cat "$STUB_DIR/server")" = "$BW_SERVER" ]
}

@test "a missing item names the item and stops before the command" {
    run --separate-stderr "$VW_EXEC" -e DB=db -e X=nope -- sh -c ': >"$OUT"'
    [ "$status" -eq 1 ]
    [[ "$stderr" == "vw-exec: could not read item 'nope'"* ]]
    [[ "$stderr" != *"Not found."* ]]
    [ ! -e "$OUT" ]
    refute_leak
}

@test "an ambiguous name fails rather than picking one" {
    run --separate-stderr "$VW_EXEC" -e X=twin -- true
    [ "$status" -eq 1 ]
    [[ "$stderr" == *"use its id"* ]]
}

@test "an empty password is refused" {
    run --separate-stderr "$VW_EXEC" -e X=empty -- true
    [ "$status" -eq 1 ]
    [[ "$stderr" == *"item 'empty' has an empty password"* ]]
}

@test "a wrong master password fails at unlock" {
    BW_PASSWORD=wrong run --separate-stderr "$VW_EXEC" -e DB=db -- true
    [ "$status" -eq 1 ]
    [[ "$stderr" == *"unlock failed"* ]]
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
