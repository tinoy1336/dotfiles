#!/usr/bin/env bash
# spawn-successor — the ONE command a handoff spawns its successor through.
#
# A crew handoff must come up armed as a foreman (PI_FOREMAN=1), and a plain handoff
# must not. Two launchers own those two environments — ~/.local/bin/pi-foreman arms
# foreman mode and launch-successor.sh clears it — and picking between them by prose
# let a foreman handoff spawn through launch-successor.sh, which strips PI_FOREMAN and
# leaves the successor a plain session. This script makes the role an explicit
# argument: it execs the launcher that matches it and refuses to guess.
#
#   --foreman  crew handoff: exec ~/.local/bin/pi-foreman, which exports
#              PI_FOREMAN=1 and strips the four identity names
#   --plain    plain handoff: exec launch-successor.sh, which strips the four
#              identity names and unsets PI_FOREMAN
#
# Passing neither or both is refused: the role decides which environment is armed,
# so there is no default to inherit.
#
# Usage: spawn-successor.sh (--foreman | --plain) [--dry-run] <model> <handoff-path> [cwd]
#   --foreman    crew handoff (foreman successor)
#   --plain      plain handoff (not a foreman)
#   --dry-run    print the exact command and the launcher's resolved environment;
#                launch nothing
#   <model>      provider/id, e.g. deepseek/deepseek-flash
#   <handoff>    absolute path to the handoff markdown
#   [cwd]        project directory the handoff is about (default: current directory)
set -euo pipefail

PROG=${0##*/}
SELF_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
FOREMAN_BIN=$HOME/.local/bin/pi-foreman
PLAIN_BIN=$SELF_DIR/launch-successor.sh

die() {
	printf '%s: %s\n' "$PROG" "$1" >&2
	exit "${2:-2}"
}

usage() {
	printf 'usage: %s (--foreman | --plain) [--dry-run] <model> <handoff-path> [cwd]\n' "$PROG" >&2
	exit 2
}

foreman=0
plain=0
dry_run=0
positional=()
for arg in "$@"; do
	case $arg in
	--foreman) foreman=1 ;;
	--plain) plain=1 ;;
	--dry-run) dry_run=1 ;;
	-h | --help) usage ;;
	-*) die "unknown option: $arg" ;;
	*) positional+=("$arg") ;;
	esac
done

if ((foreman == 1 && plain == 1)); then
	die "ambiguous call: give exactly one of --foreman or --plain, not both"
fi
if ((foreman == 0 && plain == 0)); then
	die "ambiguous call: give a role — --foreman for a crew handoff, --plain for a plain session; this launcher never guesses one"
fi

((${#positional[@]} >= 2)) || usage
MODEL=${positional[0]}
HANDOFF=${positional[1]}
CWD=${positional[2]:-$PWD}
((${#positional[@]} <= 3)) || die "too many arguments: expected <model> <handoff-path> [cwd]"

[[ -n $MODEL ]] || die "a model (provider/id) is required"
[[ -n $HANDOFF ]] || die "a handoff path is required"
[[ -f $HANDOFF ]] || die "handoff file not found: $HANDOFF" 5
[[ -r $HANDOFF ]] || die "handoff file is not readable: $HANDOFF" 5
[[ -d $CWD ]] || die "cwd is not a directory: $CWD" 4

if ((foreman == 1)); then
	[[ -x $FOREMAN_BIN ]] || die "no executable foreman launcher at $FOREMAN_BIN" 4
	cmd=("$FOREMAN_BIN" --cwd "$CWD" --model "$MODEL" --brief "$HANDOFF")
	role=foreman
else
	[[ -x $PLAIN_BIN ]] || die "no executable plain launcher at $PLAIN_BIN" 4
	cmd=("$PLAIN_BIN" "$MODEL" "$HANDOFF" "$CWD")
	role=plain
fi

if ((dry_run == 1)); then
	printf '%s: dry run — nothing was exec'"'"'d\n' "$PROG"
	printf '  role : %s\n' "$role"
	printf '  exec :'
	printf ' %q' "${cmd[@]}"
	printf '\n'
	# Delegate to the launcher's own --dry-run so the strip list and the arming
	# marker come from the script that owns them, never from a copy here.
	exec "${cmd[@]}" --dry-run
fi

exec "${cmd[@]}"
