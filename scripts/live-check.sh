#!/bin/sh
# Check vw-exec against a real vault, and print a line for a compatibility report.
#
# Make a throwaway item in your vault first, with a password you don't use
# anywhere else. Then, with bw set up as for vw-exec (logged in and BW_SESSION
# exported, or the unattended variables from the README):
#
#   VW_EXEC_CHECK_ITEM="vw-exec live check" VW_EXEC_CHECK_VALUE="its password" \
#     scripts/live-check.sh
#
# The item's password is in this script's environment so that it can confirm
# the command received it. It is never printed: the checks compare it, and
# look for it in vw-exec's output, without echoing it. Delete the item after.
#
# Runs the vw-exec beside this script, or the one named by VW_EXEC.

# shellcheck disable=SC2016 # the checks are single-quoted so the CHILD expands them
set -u

here="$(cd "$(dirname "$0")/.." && pwd)"
vw="${VW_EXEC:-$here/vw-exec}"
item="${VW_EXEC_CHECK_ITEM:?set VW_EXEC_CHECK_ITEM to the name of the throwaway item}"
: "${VW_EXEC_CHECK_VALUE:?set VW_EXEC_CHECK_VALUE to the password of the throwaway item}"
export VW_EXEC_CHECK_VALUE

out="$(mktemp)"
trap 'rm -f "$out"' EXIT
failed=0
pass() { echo "pass  $1"; }
fail() { echo "FAIL  $1"; failed=1; }
# vw-exec's captured output, or a note in its place if it holds the value.
show() {
    if grep -qF -- "$VW_EXEC_CHECK_VALUE" "$out"; then
        echo "[output withheld: it contained the password]"
    else
        cat "$out"
    fi
}
# Fails the check if vw-exec's captured output holds the value.
no_leak() {
    if grep -qF -- "$VW_EXEC_CHECK_VALUE" "$out"; then
        fail "$1: the value appeared on vw-exec's output"
        return 1
    fi
}

# 1. The command receives the value, and vw-exec's output doesn't contain it.
if "$vw" -e V="$item" -- sh -c '[ "$V" = "$VW_EXEC_CHECK_VALUE" ]' >"$out" 2>&1; then
    no_leak "injection" && pass "the command received the password, and it isn't on the output"
else
    no_leak "injection" && fail "injection: $(show)"
fi

# 2. A second run works too, from the cached session if there is one.
start="$(date +%s)"
if "$vw" -q -e V="$item" -- sh -c '[ "$V" = "$VW_EXEC_CHECK_VALUE" ]' >"$out" 2>&1; then
    no_leak "second run" && pass "a second run worked ($(($(date +%s) - start))s)"
else
    no_leak "second run" && fail "second run: $(show)"
fi

# 3. The command's exit status comes back.
"$vw" -q -e V="$item" -- sh -c 'exit 3' >"$out" 2>&1
rc=$?
if [ "$rc" -eq 3 ]; then pass "the exit status passed through"; else fail "exit status: got $rc, wanted 3"; fi

# 4. A missing item fails by name, before the command runs.
missing="vw-exec-check-missing-$$"
if "$vw" -e V="$missing" -- sh -c 'echo ran' >"$out" 2>&1; then
    fail "missing item: vw-exec succeeded"
elif grep -q "ran" "$out"; then
    fail "missing item: the command ran anyway"
elif grep -qF "could not read item '$missing'" "$out"; then
    pass "a missing item fails by name"
else
    fail "missing item: unexpected message: $(show)"
fi

bw_version="$(bw --version 2>/dev/null || echo unknown)"
echo
echo "Report: $("$vw" --version 2>/dev/null | head -n 1), bw $bw_version, $(uname -s), server: <your server and version>," \
    "result: $([ "$failed" = 0 ] && echo pass || echo FAIL)"
exit "$failed"
