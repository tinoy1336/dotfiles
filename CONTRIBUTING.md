# Contributing

This repository is one machine's configuration. What follows is what a change
has to satisfy, and how to check it before it lands.

## The workflow

There is no `npm install` and no build. Every tracked file is one an application
on this machine reads, edited in place and committed through the wrapper that
pairs the metadata directory with `$HOME`:

```sh
dotfiles status                   # what differs from the recorded set
dotfiles add .config/kitty/kitty.conf
dotfiles commit -m "kitty: raise the window padding"
dotfiles push
```

The wrapper refuses the blanket forms of `checkout`, `restore`, `reset --hard`,
`reset --merge`, `clean` and `rm`, because the work tree is the running system. A
restore is the pair it allows — `dotfiles read-tree HEAD` to build the index from
the commit, then `dotfiles checkout-index -a` to write the tracked set, naming any
file already in the way rather than overwriting it.
`DOTFILES_ALLOW_DESTRUCTIVE=1` is the escape hatch for the forms that do
overwrite, and nothing in a normal change needs it.

### The wrapper acts on the live home directory

The wrapper sets `GIT_DIR="$HOME/.dotfiles.git"` and `GIT_WORK_TREE="$HOME"`
itself, whatever the environment already says. That is what makes it usable —
git cannot be aimed at that pair by accident — and it is also the hazard: any
command run through it that writes the work tree writes the home directory you
are logged into, live application config included.

```sh
$ dotfiles checkout .
dotfiles: refusing 'checkout (blanket form)' — it acts on the live home directory.
dotfiles: set DOTFILES_ALLOW_DESTRUCTIVE=1 if that is really intended.
```

The guards lower the odds of that accident. They do not make a blanket form
safe, and they do not confine the damage: the work tree is the whole home
directory, so a discard reaches files nobody was working on.

What follows from that, before the first command:

- **A rehearsal gets its own pair.** Run `git` directly, with `GIT_DIR` and
  `GIT_WORK_TREE` pointing at a scratch tree, for anything that exercises the
  work tree. `.github/scripts/restore-rehearsal.sh` does exactly that and
  refuses to continue unless the wrapper it drives resolves its git directory
  inside the scratch directory.
- **A copied wrapper still lands on the real home.** Overriding the environment
  does not redirect the wrapper, because it derives both values from `$HOME`.
  Only a wrapper whose own home is the scratch tree stays inside it.
- **`add` and `commit` are the safe pair.** They are the only wrapper calls a
  change to this repository needs, and `status` and `check-ignore` are read-only.

## Adding a file

`.gitignore` is a whitelist. Every entry at the home root is ignored unless a `!`
line re-includes it, so a new file needs a line of its own, for the narrowest path
that carries it.

Find out which pattern is hiding a path before adding anything:

```sh
dotfiles check-ignore -v .config/kitty/kitty.conf
```

Never add `!` for a cache, an application profile, a credential store or a
transcript directory. The hard-deny section lists those again on purpose, because
gitignore resolves a path by the last matching pattern and a re-include of a
parent would otherwise sweep them back in.

Five shapes are worth copying, and a sixth decides a whole class of file:

- **A symlink into another tree.** The `.local/bin/tinshell-*` lines name the
  shell-owned links so they are never committed: the shell's `setup.sh`
  recreates them, and the removed `.local/bin/shell-mem-probe` path stays
  ignored.
- **A generated file the machine needs.** `.config/hypr/rules/` is ignored rather
  than left untracked, so `git clean` in this work tree cannot delete it.
- **A profile that must stay denied.** `.config/VSCodium/` and
  `.config/YouTube Music/` are denied wholesale and re-opened for one stylesheet
  each, by name.
- **A palette carrier.** A template, its rendered file and its record take three
  narrow lines, and the record is committed beside the file.
- **A root file the host declaration installs.** A file under
  `.config/hosts/HOSTNAME/root/` that a `[roots]` line in `host.conf` names is
  tracked with that line, so the declaration and the tracked set cannot
  disagree: `root/etc/tlp.d/10-house-profile.conf` and
  `etc/tlp.d/10-house-profile.conf = 0644` are one change. A file under `root/`
  that no line names is a hand-placed override no restore installs, so it is
  ignored rather than left untracked, with its reason beside the line —
  `.config/hosts/HOSTNAME/root/usr/lib/firefox/` is that case.

A sixth shape is the one to reach for before adding any file a program writes.
**A setting a person chooses is tracked, and a file a running program rewrites is
not.** What a writer leaves in its own config file — the version it last ran, an
association block it regenerated, the page it was left on — is not a value
anybody chose, so it does not belong in a diff. The test is what the file mostly
holds. Predominantly a moment, such as window geometry or a last-selected tab,
and the file is ignored rather than left untracked, so `git clean` cannot delete
it. Predominantly a choice and it stays tracked even though the program writes
it: `.config/htop/htoprc` carries a person's columns, meters and hide rules above
its sort keys, so it is tracked, and TLPUI's `tlpui.cfg` carries a window
position, a last category and two sizes, so it is not.

Durable configuration stays tracked even when it shares a directory with churn,
and a file is ignored for churning rather than for standing beside a file that
does not. One file can hold both halves: `.pi/agent/settings.json` is a person's
default model, package list, theme and agent overrides, including the tool
allowlist a spawned worker runs under, and pi rewrites four bookkeeping keys into
it. pi reads one settings file per scope — the agent directory's and, when
working inside a project, that project's — with no include, no second file name
and no settings directory, so the halves cannot be split and the whole file is
tracked with those keys arriving in occasional diffs.

`/backups/` is hidden by the root `/*` rule and must stay that way. It holds
repository history whose contents were deliberately removed from the tracked
set, so a `!/backups/` line publishes them in the next commit.

A file under `.github/` needs no `.gitignore` line, because `!/.github/`
re-includes the directory. A new script there needs no registration to be
linted, because `shellcheck.sh` reads `git ls-files` rather than a list. To make
one run in CI, add its step to `.github/workflows/ci.yml`.

## Commits

Conventional Commits: a type, a scope naming the area, an imperative subject, and
a body that says why in terms of the configuration rather than what the diff does.

```text
fix(hypr): give Xwayland clients the panel's native resolution

Xwayland was handed a 1440x900 logical screen that the compositor then
stretched to the panel's 2880x1800, so every X11 client rendered at half
resolution with doubled pixels. Zero scaling hands them the real pixel count.

X11 clients read their scale from the X server's Xft.dpi resource rather than
from the compositor, so the start hook merges 192 into it.

Co-Authored-By: Pi (deepseek-flash)
```

One attribution trailer, on its own line at the end.

House style for anything a reader sees — comments, README text, commit bodies:
technical fact only, in Canadian English. A comment that explains a constraint is
worth its lines. A comment that records the history of the change is not: no
dates, no account of how a value was found, no reference to a plan document.

## The installer

`./install.sh <target-home>` populates a home directory from a clone. The
implementation is `.github/scripts/dotfiles-install.sh`, the root `install.sh`
only forwards to it, and `.github/scripts/installer-smoke.sh` holds both to what
they promise.

Four rules a change to the installer has to keep:

- **It never runs the `dotfiles` wrapper.** Every git call goes through
  `git_permitted`, whose permitted set holds no `checkout`, `reset`, `clean`,
  `restore`, `stash` or `read-tree`. The target files are written by the script
  itself, from the cloned commit, which removes the wrapper hazard above by
  construction.
- **A file that exists and differs is never overwritten without `--force`.** It
  is named under `skipped` in the summary and left byte for byte as it was.
- **The placeholder set stated in the README stays complete.** A new placeholder
  is a row in that table and a step in the installer, in the same change.
  `.gitconfig` is the one tracked file written verbatim, because its content is
  the identity the published history carries.
- **The repository's own surface is not installed.** `install.sh` skips
  `.github/`, `README.md`, `CONTRIBUTING.md`, `LICENSE` and `install.sh` itself,
  and names the same set in its summary. A file that must not land in a home
  belongs in that skip, not in a new exclusion somewhere else.

## Before pushing

Run what CI runs. Each job is a script, so a green local run and a green CI run
are the same run:

```sh
export GIT_DIR="$HOME/.dotfiles.git" GIT_WORK_TREE="$HOME"
.github/scripts/shellcheck.sh
.github/scripts/probes.sh
.github/scripts/secrets-scan.sh
.github/scripts/restore-rehearsal.sh "$HOME/.dotfiles.git"
.github/scripts/installer-smoke.sh .
.github/scripts/portability.sh
.github/scripts/boundary-check.sh
.github/scripts/palette-check.sh
```

Read each exit code, not the last line printed. A check that could not run exits
`2`, and an empty report from a check that never ran reads exactly like a clean
tree.

**`shellcheck.sh`** lints every tracked shell script, with the tool resolved
before anything else so a missing checker cannot pass for a clean tree. A finding
fails the run unless the same file and check appear in
`shellcheck-allowlist.txt`, which records what the tree already carries — one
entry, `.local/bin/cli-keys:SC2174`. Fix anything else; never add a line for a
script written after the check existed.

**`probes.sh`** runs three probes — `host-apply`, `cli-keys` and `inject` —
against fixtures each builds for itself, under a timeout so a probe that waits on
a device fails the run instead of holding it. With no `timeout` command it exits
`2` and runs nothing. `pi-cost-probe` and `pi-guard-probe` are not here: both
import packages this repository does not carry, and are run by hand where the
pi tree exists.

**`secrets-scan.sh`** runs gitleaks over the tracked files and the whole history,
with matches redacted. gitleaks exit `1` is a leak, which is the answer the job
exists for.

**`restore-rehearsal.sh`** clones the repository bare into a scratch directory,
restores the tracked set into a scratch `HOME` through a wrapper whose own home is
that directory, then verifies the result: the index matches the commit, the file
count matches, every tracked symlink carries its committed target, no path
outside the tracked set appears, and `status` comes back quiet. It is the check
that catches a file which is in the index but can no longer be produced from a
clone. Name the repository as the argument — `"$HOME/.dotfiles.git"` here, `.`
in a plain checkout.

**`installer-smoke.sh`** installs into a scratch directory under
`${TMPDIR:-/tmp}` and checks what came out: the home path substituted into the
tracked files, the machine's name linked to the tracked declaration, no tracked
wireplumber fragment naming a device, a second run writing nothing and changing
nothing, a differing file named and left alone, the root refusal firing, and
`./install.sh --help` reaching the installer. A host that cannot exercise one of
those announces the skip rather than passing over it in silence, so a summary
that reads clean when a check was skipped is a summary to distrust.

**`portability.sh`** reads the tracked files, prose included, for references a
reader would not have: a home directory that is not this machine's, a checkout
path, or a runtime directory named by a fixed uid. An accepted reference is
recorded in `portability-allow.txt` with its detector and a reason on the same
line:

```text
.config/some/file:12|foreign-home|the example home the reader substitutes
```

A record that matches nothing is reported as stale, so an excused reference that
moved leaves a line to delete. Exit `2` means the check did not run.

**`boundary-check.sh`** reads membership rather than content. The shell's
repository owns the unit files its `setup.sh` renders, the promptd clients it
links into `~/.local/bin` and its helper links; sixteen such paths are listed in
the script, and one appearing in the tracked set again fails the run:

```text
boundary-check: .local/bin/prompt is tracked again
boundary-check:   the shell repository owns that path and installs it with its setup.sh
```

Every other job reads a tracked file for what it says and would pass.

**`palette-check.sh`** re-renders every carrier in `palette-targets.json` and
compares it with the committed file and record, against the pinned palette
revision and digest. Exit `1` is drift, and exit `2` is a run that could not
happen; the two are never folded together.

## What a reviewer applies

- **The diff carries the change and nothing else.** A change to two files does
  not stage a third, and an unrelated modification left in the work tree stays
  out of the commit.
- **A `!` line is narrow, and the file needs it.** A widened negation that
  re-includes a directory is the shape that lets a credential or a cache into the
  next stage.
- **A runtime-written file is ignored, and its classification matches what it
  holds.** A file a program rewrites stays out unless the content is mostly a
  person's choice, and the choice half is tracked even when the same file also
  carries bookkeeping, because pi merges no second settings file over a
  machine-wide one. Whichever way it goes the reason is recorded beside the line
  rather than left to the next reader.
- **Nothing from the boundary list is tracked,** whether by `add -f`, a widened
  negation or a copy placed in one of those directories.
- **A rendered file, its template and its record move together,** and the pinned
  palette revision moves only in a change that re-renders every carrier and
  includes the diff.
- **A new placeholder is a README row and an installer step.** A value the
  machine reads at runtime belongs in a local artifact — the machine's own name
  as a link to the tracked declaration — rather than in the tracked file.
- **An allowlist entry carries a reason and still matches something.** A stale
  entry is deleted with the reference it excused.
- **A new shell script is written to pass shellcheck as it stands,** rather than
  arriving with a line in `shellcheck-allowlist.txt`.
- **A claim in the prose matches the tree.** A command, path, unit name or exit
  code in `README.md` or this file is one the repository still proves; when the
  tree changes, the sentence changes with it.

## Adapting this to another machine

`./install.sh` creates the machine's own artifacts on the way in: it writes every
tracked file with the target home's path substituted, and links this machine's
name to the host declaration. Past that, drop the units whose script the new
machine does not have, and replace or delete the device rules that name hardware
it does not have.

Keep the whitelist direction of `.gitignore` and the wrapper. Both exist because
the work tree is a live system, and both stop working the moment the git
directory moves inside it.
