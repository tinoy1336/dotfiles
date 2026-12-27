#!/bin/sh
# sudo-shim-probe — decide the shim that sits in front of every sudo on a machine.
#
# ~/.local/bin/sudo answers for `sudo` because that directory is first in PATH.
# It is there for hyprpm, which refuses to run as root and still shells out to a
# superuser binary for cache work it owns. The risk is not privilege — every
# branch of the shim runs as the caller — but a published file silently running
# something unprivileged that was meant to run as root, or running more than the
# shape it matched.
#
# The probe therefore checks both directions on a copy of the shim whose
# pass-through line is replaced by a recorder, so no real sudo and no real
# superuser command is ever reached:
#
#   accepted  the four hyprpm shapes, and only when every operand is cached
#   refused   every near miss, which must reach the pass-through
#
# The cache roots are fixed paths (/var/cache/hyprpm and /run/user/<uid>/hyprpm),
# so the probe builds its fixtures under the runtime one and refuses to run at
# all when it cannot, rather than reporting on a home it invented.
#
# Usage: sudo-shim-probe.sh     (reads SUDO_SHIM_PROBE_TOOL when set)
set -eu

shim=${SUDO_SHIM_PROBE_TOOL:-$HOME/.local/bin/sudo}

[ -f "$shim" ] || {
    echo "sudo-shim-probe: $shim is not a file — NOTHING RAN" >&2
    exit 2
}
command -v sed >/dev/null 2>&1 || {
    echo "sudo-shim-probe: sed is not available — NOTHING RAN" >&2
    exit 2
}

uid=$(id -u)
root="/run/user/$uid/hyprpm"
if ! mkdir -p "$root" 2>/dev/null; then
    echo "sudo-shim-probe: cannot build the cache root $root — NOTHING RAN" >&2
    exit 2
fi

work=$(mktemp -d) || exit 2
workroot="$root/sudo-shim-probe-$$"

cleanup() {
    chmod -R u+rwX "$work" "$workroot" 2>/dev/null || true
    rm -rf -- "$work" "$workroot"
}
trap cleanup EXIT INT TERM

mkdir -p "$workroot"
shim_copy="$work/shim"
sed 's#^exec "\$SUDO" "\$@"#printf "PASSTHROUGH %s\\n" "$*"; exit 1#' "$shim" >"$shim_copy"
chmod +x "$shim_copy"
grep -q PASSTHROUGH "$shim_copy" || {
    echo "sudo-shim-probe: the pass-through line of $shim did not match — NOTHING RAN" >&2
    exit 2
}

pass=0
fail=0
ok() {
    pass=$((pass + 1))
    printf 'ok    %s\n' "$1"
}
no() {
    fail=$((fail + 1))
    printf 'FAIL  %s\n        %s\n' "$1" "$2"
}

# run <label> <expect: run|passthrough> <command...>
run() {
    label=$1
    expect=$2
    shift 2
    out=$("$shim_copy" "$@" 2>&1) || true
    case "$out" in
    PASSTHROUGH*)
        got=passthrough
        ;;
    *) got=run ;;
    esac
    if [ "$got" = "$expect" ]; then
        ok "$label"
    else
        no "$label" "expected $expect, got $got ($out)"
    fi
}

# A shape that is refused has to fail, not report success to its caller.
status_check() {
    label=$1
    rc=0
    "$shim_copy" mkdir -p -m 755 "$work/refused" >/dev/null 2>&1 || rc=$?
    if [ "$rc" -ne 0 ]; then
        ok "$label"
    else
        no "$label" "a refused shape exited 0"
    fi
}

# --- the four shapes hyprpm actually calls -------------------------------
run "cacheSudo: echo hyprland runs as the user" run echo hyprland
run "a bare echo is not the cacheSudo shape" passthrough echo other

run "mkdir inside the cache runs" run mkdir -p -m 755 "$workroot/dir"
[ -d "$workroot/dir" ] && ok "mkdir inside the cache created its target" || no "mkdir inside the cache created its target" "$workroot/dir is missing"

run "mkdir outside the cache is passed through" passthrough mkdir -p -m 755 "$work/outside"
[ -d "$work/outside" ] && no "mkdir outside the cache created nothing" "$work/outside exists" || ok "mkdir outside the cache created nothing"

run "mkdir with a cache operand last and an outside one first is passed through" passthrough mkdir -p -m 755 "$work/mixed" "$workroot/dir"
[ -d "$work/mixed" ] && no "a mixed-operand mkdir created the outside path" "$work/mixed exists" || ok "a mixed-operand mkdir created nothing"

printf 'payload\n' >"$workroot/src"
run "install inside the cache runs" run install -m755 -o 0 -g 0 "$workroot/src" "$workroot/installed"
[ -f "$workroot/installed" ] && ok "install inside the cache wrote its target" || no "install inside the cache wrote its target" "missing"
[ "$(stat -c '%u' "$workroot/installed" 2>/dev/null || echo missing)" = "$uid" ] && ok "install kept user ownership" || no "install kept user ownership" "wrong owner"

run "install with --owner=0 is still accepted and stripped" run install -m644 "--owner=0" "--group=0" "$workroot/src" "$workroot/installed2"
[ -f "$workroot/installed2" ] && ok "install --owner=0 wrote its target" || no "install --owner=0 wrote its target" "missing"

run "install with an outside destination is passed through" passthrough install -m644 "$workroot/src" "$work/outside-installed"

run "rm inside the cache runs" run rm -fr "$workroot/installed"
[ -f "$workroot/installed" ] && no "rm inside the cache removed its target" "still there" || ok "rm inside the cache removed its target"

run "rm with a parent segment is passed through" passthrough rm -fr "$workroot/../../etc"
run "rm on the cache root itself is passed through" passthrough rm -fr "$root"

# --- the header install ----------------------------------------------
build="$workroot/build"
hdr="$workroot/headers"
mkdir -p "$build" "$hdr"
printf 'installheaders:\n\t@touch marker\n' >"$build/Makefile"
chain="make -C '$build' PREFIX='$hdr' installheaders && chmod -R 644 '$hdr' && find '$hdr' -type d -exec chmod a+x {} \\;"
run "the header install chain runs" run /bin/sh -c "$chain"
[ -f "$build/marker" ] && ok "the header install chain built" || no "the header install chain built" "no marker"

run "the header chain with a command appended is passed through" passthrough /bin/sh -c "$chain; touch $work/appended"
[ -f "$work/appended" ] && no "an appended command did not run" "$work/appended exists" || ok "an appended command did not run"

run "a header chain naming a path outside the cache is passed through" passthrough /bin/sh -c "make -C '$build' PREFIX='$work/outside-headers' installheaders && chmod -R 644 '$work/outside-headers' && find '$work/outside-headers' -type d -exec chmod a+x {} \\;"
run "a shell string that only mentions the cache is passed through" passthrough /bin/sh -c "hyprpm update"
run "a different shell is passed through" passthrough /bin/bash -c "$chain"
run "an unqualified shell is passed through" passthrough sh -c "$chain"

# --- what must never be altered --------------------------------------
run "-k is passed through" passthrough -k
run "-n -v is passed through" passthrough -n -v
run "no arguments are passed through" passthrough
run "an unrelated root command is passed through" passthrough systemctl restart sshd
status_check "a refused shape exits non-zero"

if [ "$fail" -ne 0 ]; then
    printf '\nsudo-shim-probe: %d passed, %d FAILED\n' "$pass" "$fail"
    exit 1
fi
printf '\nsudo-shim-probe: %d passed\n' "$pass"
