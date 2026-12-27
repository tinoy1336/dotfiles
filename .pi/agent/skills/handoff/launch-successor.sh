#!/usr/bin/env bash
# launch-successor — start a PLAIN successor pi session with the crew-worker
# environment stripped and PI_FOREMAN cleared, so the successor is neither born
# holding an identity another process owns nor armed for a role it does not hold.
#
# A successor is launched ONLY through spawn-successor.sh, which picks this script
# for `--plain` and ~/.local/bin/pi-foreman for `--foreman`. Never call this script
# for a foreman handoff: it clears PI_FOREMAN, so the successor comes up plain.
#
# Why the strip is needed: a successor spawned through the shell of the session that
# launches it inherits that session's crew binding. Launched from a WORKER's shell,
# the successor carries PI_SUBAGENT_CHILD / PI_SUBAGENT_PARENT_SESSION /
# PI_SUBAGENT_EXTENSION_BINDINGS, io-guard resolves that
# binding to an identity a live process already owns, and every write and edit the
# successor makes is refused for its whole life.
#
# The strip is by ENUMERATED NAME, never by prefix. `PI_SUBAGENT_PI_BINARY` (the
# wrapper a nested launch must keep using) and `PI_SUBAGENT_CACHE_RETENTION` are
# configuration, not identity, and a prefix strip would silently drop them.
#
# `~/.local/bin/pi-foreman` is the foreman-mode launcher and performs the same
# enumerated strip of those four identity names (it THEN exports PI_FOREMAN=1, which is
# what arms foreman mode in the fleet extension). One concept, one list: the four names
# are shared with that script and if the list changes, both must change with it, so they
# stay identical. This script exists for a successor that must NOT be armed as a foreman —
# a handoff into a plain session — so it strips exactly those four names PLUS PI_FOREMAN,
# and nothing else.
#
# Usage: launch-successor.sh [--dry-run] <model> <handoff-path> [cwd]
#   --dry-run print the argv and the environment changes; exec nothing
#   <model>   provider/id, e.g. deepseek/deepseek-flash
#   <handoff> absolute path to the handoff markdown, passed as @file
#   [cwd]     project directory the handoff is about (default: current directory)
set -euo pipefail

die() {
	printf 'launch-successor: %s\n' "$1" >&2
	exit "${2:-2}"
}

usage() {
	printf 'usage: launch-successor.sh [--dry-run] <model> <handoff-path> [cwd]\n' >&2
	exit 2
}

dry_run=0
positional=()
for arg in "$@"; do
	case $arg in
	--dry-run) dry_run=1 ;;
	-h | --help) usage ;;
	-*) die "unknown option: $arg" ;;
	*) positional+=("$arg") ;;
	esac
done

((${#positional[@]} >= 2)) || usage
MODEL=${positional[0]}
HANDOFF=${positional[1]}
CWD=${positional[2]:-$PWD}
((${#positional[@]} <= 3)) || die "too many arguments: expected <model> <handoff-path> [cwd]"

[[ -n $MODEL ]] || die "a model (provider/id) is required"
[[ -n $HANDOFF ]] || die "a handoff path is required"
[[ -f $HANDOFF ]] || die "handoff file not found: $HANDOFF" 5
[[ -r $HANDOFF ]] || die "handoff file is not readable: $HANDOFF" 5

stripped_present=()
for name in PI_SUBAGENT PI_SUBAGENT_CHILD PI_SUBAGENT_PARENT_SESSION PI_SUBAGENT_EXTENSION_BINDINGS PI_FOREMAN; do
	[[ -n ${!name-} ]] && stripped_present+=("$name")
done

unset PI_SUBAGENT
unset PI_SUBAGENT_CHILD
unset PI_SUBAGENT_PARENT_SESSION
unset PI_SUBAGENT_EXTENSION_BINDINGS

# PI_FOREMAN is MODE, not identity, and it is why this line exists: a successor launched
# from a WORKER's shell inherits PI_FOREMAN=1 from the session above it (the workers run
# under that session), and the fleet arms foreman mode from that variable, so the successor
# comes up armed for the wrong role. `PI_SUBAGENT_CHILD` is unset above and does not cover
# it. `pi-foreman` arms foreman mode EXPLICITLY (it exports PI_FOREMAN=1 after its own
# strip), so the inherited value must not decide it.
unset PI_FOREMAN

cd "$CWD"

if ((dry_run == 1)); then
	printf 'launch-successor: dry run — nothing was exec'"'"'d\n'
	printf '  cwd            : %s\n' "$(pwd)"
	printf '  env unset      : PI_SUBAGENT PI_SUBAGENT_CHILD PI_SUBAGENT_PARENT_SESSION PI_SUBAGENT_EXTENSION_BINDINGS PI_FOREMAN\n'
	printf '  env was set    : %s\n' "${stripped_present[*]:-none of them were set}"
	printf '  env never set  : PI_FOREMAN (foreman mode is armed only by pi-foreman)\n'
	printf '  argv           :'
	printf ' %q' pi --model "$MODEL" "@$HANDOFF"
	printf '\n'
	exit 0
fi

# This script does NOT detach. It strips those names and execs pi, and the
# SPAWN FORM (SKILL.md step 4) is what keeps the successor alive: `setsid --fork nohup
# kitty …`, never wrapped in `timeout`. A detach inside this script cannot save a
# successor whose window's pty died, and a `setsid` on the pi invocation below would
# additionally take pi out of the pty's session (no terminal Ctrl-C, no kernel SIGWINCH
# on a resize), so it is not done here.
exec pi --model "$MODEL" "@$HANDOFF"
