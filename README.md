# dotfiles

The configuration of one Arch Linux machine, versioned so that a rebuild starts
from what the machine runs rather than from memory. The work tree is the home
directory itself; the git metadata lives beside it.

The desktop is Hyprland, configured in Lua. The shell is tinshell, a GTK4/AGS
shell that lives in a separate repository: its live config is tracked here and
its machinery is not. Everything else is hand-written around them — the
compositor config, the units this machine declares, the host declaration, GTK
and terminal theming, the files rendered from the house palette, and the scripts
in `~/.local/bin`.

[![CI](https://github.com/tinoy1336/dotfiles/actions/workflows/ci.yml/badge.svg)](https://github.com/tinoy1336/dotfiles/actions/workflows/ci.yml)

## How the repository is shaped

The metadata lives outside the work tree, because a `.git/` at the home root
would make every other tool treat `$HOME` as a repository:

```text
/home/tinoy/.dotfiles.git        bare metadata
/home/tinoy                      work tree
/home/tinoy/.local/bin/dotfiles  the wrapper that pairs the two
```

Git cannot be aimed at that pair by accident, so the wrapper exports `GIT_DIR`
and `GIT_WORK_TREE` and then execs git. Both values come from `$HOME` and from
nothing else, which is what makes the wrapper usable and also what makes it
dangerous: a command run through it writes the home directory you are logged
into, live application config included. The wrapper refuses the forms that
discard uncommitted work:

```sh
$ dotfiles checkout .
dotfiles: refusing 'checkout (blanket form)' — it acts on the live home directory.
dotfiles: set DOTFILES_ALLOW_DESTRUCTIVE=1 if that is really intended.
```

`clean`, `rm`, `reset --hard`, `reset --merge` and the blanket forms of
`checkout` and `restore` are refused the same way. `checkout` and `restore`
still take a pathspec after `--`, because that touches only what it names, and a
restore runs through `read-tree` and `checkout-index` instead.
`DOTFILES_ALLOW_DESTRUCTIVE=1` is the escape hatch, and it belongs to a restore
into a scratch tree rather than to a problem worth solving another way.

## Commands

```sh
dotfiles status                  # what differs from the recorded set
dotfiles check-ignore -v <path>  # which .gitignore pattern hides <path>
dotfiles add -n -A | head        # dry run: what a blanket stage would add
dotfiles add .config/kitty/kitty.conf
dotfiles commit -m "kitty: raise the window padding"
dotfiles push
```

`dotfiles add` and `dotfiles commit` are the safe pair. A staged set larger than
2000 files or 50 MiB is refused by the pre-commit hook in
`$HOME/.dotfiles.git/hooks/pre-commit`, which exists for the day a loosened
whitelist meets a blanket stage:

```text
pre-commit: refusing this commit — staged set is 3120 files / 61000000 bytes.
pre-commit: check the .gitignore whitelist, or set DOTFILES_ALLOW_BIG_COMMIT=1.
```

## Install it onto a machine

One script populates a home directory from a clone, filling in the two values
that belong to a machine rather than to the repository:

```sh
git clone https://github.com/tinoy1336/dotfiles.git
cd dotfiles
./install.sh "$HOME"
```

It clones into `<target-home>/.dotfiles.git`, writes the tracked configuration
into `<target-home>`, and prints every path it wrote. `./install.sh` only
forwards to `.github/scripts/dotfiles-install.sh`, which is where the behaviour
and the exit codes live:

| Option | What it does |
| --- | --- |
| `--repo URL` | clone or update from `URL`, instead of the default remote |
| `--ref REF` | install a branch, tag or commit instead of the cloned `HEAD` |
| `--hostname NAME` | install under `NAME`, for a machine you are not on |
| `--user NAME` | the user the target home belongs to, for paths that name a user without naming a home |
| `--force` | overwrite a file that exists and differs, printing the md5 of the one it replaced |
| `--no-substitute` | write the tracked content verbatim, placeholders included, and create no link |
| `--quiet` | summary only, no per-path lines |
| `--dry-run` | print the plan and change nothing |
| `-h`, `--help` | the usage text |

The user name is derived from the target home: `/home/<name>` belongs to
`<name>`, and any other target belongs to the user running the script. The
hostname comes from `hostnamectl --static`, falling back to `hostname -s`, and
`HOSTNAME` is refused as a value because it is the placeholder the script
replaces. `--hostname` and `--user` exist for installing onto a machine you are
not on, and a `--user` that disagrees with the home being installed into is
reported and then honoured:

```sh
./install.sh /home/someone --hostname someone-laptop --user someone
dotfiles-install.sh: --user someone disagrees with the user /home/someone names (someone) — using someone
```

What it will not do:

- **Overwrite a file that already exists and differs.** Each one is named and
  left byte for byte as it was, so a distribution `.bashrc` survives the
  install: `skip      .bashrc (exists and differs — --force overwrites it)`.
- **Run as root.** It exits 3 rather than write one user's configuration into
  root's home.
- **Write outside the target home.** The clone belongs in
  `<target-home>/.dotfiles.git`, and the script refuses to proceed when that
  path resolves anywhere else.
- **Run the `dotfiles` wrapper.** Every git call goes through a permitted set
  that holds no `checkout`, `reset`, `clean`, `restore`, `stash` or `read-tree`;
  the target files are written by the script itself, from the cloned commit.
- **Write the repository's own surface into a home.** `.github/`, `README.md`,
  `CONTRIBUTING.md`, `LICENSE` and `install.sh` are skipped, and a successful
  run says so.

Exit `0` means the target home matches the commit, or already did. Exit `3`
means it refused or could not proceed. Running it twice is safe: the second run
reports every path unchanged and writes nothing.

## The two placeholders

Two values are not this repository's to keep: this machine's hostname and the
home path. The tracked set carries the shape of the first and the literal value
of the second, and each is filled in a different way.

| Value | Where the tracked set carries it | Where the machine's value lives |
| --- | --- | --- |
| `HOSTNAME` | the directory `.config/hosts/HOSTNAME/` and its `host.conf` | the link `.config/hosts/<hostname>` → `HOSTNAME`, which git ignores |
| `/home/tinoy` | the compositor config, the systemd user units, the environment snippets | substituted by the installer on the way in; nothing reads it at runtime |

`~/.local/bin/host-apply` opens the directory named by `hostnamectl --static`,
so that link is what makes this machine find its own declaration, and the
declaration stays in the tracked set instead of in a copy that would drift. By
hand the link is one command:

```sh
ln -s HOSTNAME ~/.config/hosts/$(hostnamectl --static)
```

The installer substitutes `/home/tinoy` everywhere it writes, along with a bare
`tinoy` in paths that name a user without naming a home, when the target belongs
to somebody else. `.gitconfig` is the one tracked file written verbatim: its
content is the identity the published history carries, so change it when the
machine is not that author's.

## The tracked set is a whitelist

`.gitignore` starts from `/*`, so every entry at the home root is ignored, and
re-includes the directories and files that carry intent. Adding a file means
adding a `!` line for the narrowest path that carries it.

Three rules in that file are load-bearing, and one further rule decides a whole
class of file:

- **`/backups/` must never be re-included.** It holds repository history whose
  contents were deliberately removed from the tracked set, so a `!/backups/`
  line publishes them in the next commit.
- **The hard-deny section stays.** Credential stores, the auth file, transcripts,
  caches and the generated enablement links are listed again there on purpose,
  because gitignore resolves a path by the last matching pattern and a future
  re-include of a parent would otherwise sweep them back in.
- **The two application profiles stay denied.** `.config/VSCodium/` and
  `.config/YouTube Music/` are denied wholesale and re-included one narrow file
  at a time, for the stylesheets those applications open by name. Every sibling
  — an OSCrypt key blob, cookies, a scrobbling session — stays out.

One more rule decides a whole class of file. **A setting a person chooses is
tracked, and a file a running program rewrites is not.** What a writer leaves
behind — the version it last ran, an association block it regenerated, the page
it was left on — is nobody's choice, so it does not belong in a diff, and a
restore that carried it would install a moment as though it were intent. the test is what the file mostly holds: predominantly a moment, such as window
geometry or a last-selected tab, and it is ignored; predominantly a choice, and
it stays tracked even though the program writes it.

Durable configuration is tracked even when it shares a directory with churn, and
a file is ignored for churning rather than for standing beside a file that does
not. The classification is per file rather than per program, and one file holds
both halves: `.pi/agent/settings.json` carries the default model, the package
list, the theme and the agent overrides that decide which tools a spawned worker
may run, while pi rewrites four bookkeeping keys in it — the version it last ran,
the extension versions it introduced, an intro flag and its notice preferences.
pi reads one settings file per scope, with no include and no settings directory
that could take the choice half on its own, so the whole file is tracked and
those keys ride along in occasional diffs. A file that is mostly bookkeeping —
the shell's generated rule fragments, the canon store — stays ignored, and
churning is the only reason that justifies ignoring a file.

Such a file is ignored as well as untracked. An untracked path here is a path
`git clean` can remove, and the work tree is the running home directory.
`.config/hypr/rules/` and `.pi/agent/canon/` were the first two entries of that
class; its own section of `.gitignore` states the rule and lists the rest.

`.config/git/ignore` is the second, functional ignore for the whole home
directory, named by `core.excludesFile`. It holds one entry,
`**/.claude/settings.local.json`, which keeps that file out of an unrelated
`git add` anywhere under `$HOME`.

## Layout

| Path | What it holds |
| --- | --- |
| `.config/hypr/` | `hyprland.lua`, the compositor config, with `hypridle.conf`, `hyprlock.conf` and `hyprgrass-load.sh` beside it. `rules/` is generated — one Lua fragment per tinshell surface, rendered by the shell's own tooling, ignored here, and mounted by `hyprland.lua` with a wildcard `require` wrapped in `pcall`, because a wildcard that matches nothing raises |
| `.config/tinshell/` | the shell's live config, one JSON file per surface: annotate, clipboard, dock, files, keyboard, launcher, media, notes, notifications |
| `.config/hosts/HOSTNAME/` | this machine's declaration: `host.conf`, and a `root/` tree mirroring the files installed at their absolute paths under `/etc`, `/usr/local`, `/boot` and the EFI partition |
| `.config/systemd/user/` | the units this machine declares: `auto-rotate`, `awww-daemon`, `cli-keys-refresh`, `pi-patch-apply.path` with its service, `shell-mem-probe.service` with its timer, `wallpaper-cycle.service` with its timer, `wallpapers-apply`, and the allocator drop-in for the shell's unit. The shell's own units are templates in the shell's tree, rendered here by its `setup.sh` |
| `.config/wireplumber/` | three drop-ins: any Bluetooth sink takes the default slot, a route with nothing stored starts at one volume, and the stale default-target restore is disabled so those two decide |
| `.config/colourway/` | `palette.json`, the source of every rendered colour, and the KDE carrier beside it |
| `.config/gtk-3.0/`, `.config/gtk-4.0/` | GTK theming, window-decoration assets, and the rendered palette each `gtk.css` imports |
| `.config/` (single files) | terminal, launcher, audio, file-dialog, htop, yad, portal and desktop-entry config, the XDG user directories, and `.config/environment.d/` |
| `.local/bin/` | the wrapper, `host-apply`, `cli-keys`, `inject`, `auto-rotate`, `wallpapers`, `hypr-dpms`, `reload-bluetooth`, `fix-asus-kbd`, `touch-recover`, the sudo shim and the pi wrapper scripts. The promptd clients and the shell's `tinshell-*` links (including `tinshell-perf`) are ignored: that tree's `setup.sh` recreates them, and the removed `shell-mem-probe` path stays ignored so a stale copy cannot be committed |
| `.pi/` | the pi configuration: the provider table, `agent/settings.json` with the default model, the package list, the theme and the agent overrides, the locally authored extensions, the skills, the package patch set with its applier and self test, the test rigs, and the rendered theme. The four bookkeeping keys pi rewrites into `agent/settings.json` ride along in occasional diffs, because pi reads one settings file per scope and offers no include to put them elsewhere |
| `.local/pi/foreman/` | two protocol documents for a supervised pi run |
| shell and identity | `.zshrc`, `.zshenv`, `.bashrc`, `.bash_profile`, `.bash_logout`, `.gitconfig`, `.tmux.conf`, `.gtkrc-2.0` |
| `.github/` | the CI workflow and the eight scripts it runs |

## What is deliberately not tracked

Credential stores and key material — `~/.npmrc`, `~/.config/gh/`, the keyrings,
the pass-cli vault's local key store, `~/.local/share/cli-keys/`; pi state
under `~/.pi/` beyond the narrow config paths above, which excludes `auth.json`,
the sessions, the npm package tree, the canon store and the tariff table;
machine state under `~/.local/state/` and `~/.local/share/`; caches, shell
history, browser profiles; and the shell's own project tree, a separate
repository, whose unit files, promptd clients and helper links are installed by its `setup.sh`.

Four files a running program owns go with that state rather than with the
configuration, each with the moment its writer leaves in it: TLPUI's window
position and last category beside one language choice, EasyEffects' last page,
preset sheet and last devices beside three pipeline choices, and the media
association block an application regenerates into `mimeapps.list` beside four
scheme handlers — most of that file's length is the block. `.config/htop` and
`.config/pavucontrol.ini` are written by their programs too and stay tracked,
because what they hold is predominantly a choice: htop's columns, meters and
hide rules, and pavucontrol's filter preferences.

This is not a backup of the home directory, and not a portable dotfiles setup:
the tracked set is one installed system's configuration, and the installer fills
in the two placeholders and nothing else.

## Restoring this by hand

`./install.sh "$HOME"` is the whole of it — see
[Install it onto a machine](#install-it-onto-a-machine). What follows is the
same work by hand, for a reader who wants to see each step or whose home already
holds files the installer would report and leave alone.

A clone hands over metadata, not a checked-out configuration, and the wrapper
that pairs the metadata with `$HOME` has to exist before anything can be checked
out. It comes from the clone itself:

```sh
git clone --bare <remote> "$HOME/.dotfiles.git"

# the wrapper comes from the clone itself; without it the pair cannot be set
git --git-dir="$HOME/.dotfiles.git" show HEAD:.local/bin/dotfiles > "$HOME/.local/bin/dotfiles"
chmod 0755 "$HOME/.local/bin/dotfiles"

# repo-local settings do not travel with a clone
dotfiles config feature.manyFiles true
dotfiles config core.fileMode true
dotfiles config core.autocrlf false
dotfiles config core.excludesFile "$HOME/.config/git/ignore"

dotfiles read-tree HEAD    # the index from the commit; nothing on disk changes
# writes the tracked set and names any file already in the way instead of
# overwriting it — a distribution .bashrc is left as it is, per path
dotfiles checkout-index -a

ln -s HOSTNAME "$HOME/.config/hosts/$(hostnamectl --static)"
```

Then the shell's own `setup.sh`, which installs its units, its promptd clients
and its links into this home, and after that:

```sh
host-apply
```

`host-apply` follows `setup.sh` and not the other way round: the units
`host.conf` enables include the shell's, and those arrive with `setup.sh`, not
with the checkout above.

The pre-commit hook does not travel either. It lives in the bare directory, and
a restore installs it there by hand.

## The host declaration

`.config/hosts/<machine>/host.conf` is the record of what a rebuild has to
re-enable, because git carries the unit files but not the enablement links. Four
sections, and a full-line `#` or `;` comment is the only comment form:

- `[units-user]` and `[units-system]`: one unit name per line, enabled with
  `systemctl --user enable` and `sudo systemctl enable`.
- `[roots]`: `<path relative to root/> = <octal mode>`, installed at `/<path>`.
  A path that is absolute, climbs out with `..`, or carries a mode that is not
  octal is refused with its line number.
- `[notes]`: free text that `host-apply` prints, with no effect on the plan.

```sh
host-apply --dry-run    # the plan, with nothing installed and no unit enabled
```

`host-apply` never reloads systemd and never starts, stops, disables or unmasks
a unit. An already-enabled unit, and a static or masked one, is skipped; any
other answer from `systemctl is-enabled` stops the run. A machine with no
declaration is refused rather than guessed at:

```text
host-apply: no host declaration for 'laptop' — /home/tinoy/.config/hosts/laptop does not exist
host-apply: declared hosts: HOSTNAME
host-apply: refusing to guess; nothing was changed
```

A declared root file that is missing from the overlay stops the run too:
`host-apply: declared root file is missing from the overlay: …`. `HOST_APPLY_HOST`
overrides the machine name, for exercising a dry run against another
declaration.

The tracked set follows the declaration rather than the directory. A file under
`root/` that a `[roots]` line names is tracked with that line, so the declaration
and the tracked set cannot disagree: `root/etc/tlp.d/10-house-profile.conf`, the
machine's TLP power profile, arrived with
`etc/tlp.d/10-house-profile.conf = 0644` beside it. A file under `root/` that no
line names is a hand-placed override that no restore installs, so it is ignored
with the reason beside the line, and `git clean` in a live home cannot take it.
`root/usr/lib/firefox/` is that case: no package owns its two files, nothing
regenerates them, and no `[roots]` line names them, so they stay out.

## The start-up chain

The compositor starts the session from `hyprland.lua`. On `hyprland.start` it
starts `awww-daemon`, applies the greeter's wallpaper at once so nothing flashes
near-black between the greeter and the wallpaper, starts `auto-rotate`, loads
the hyprgrass gesture plugin at runtime, starts `hypridle` explicitly, starts the
keyring daemon, and merges `Xft.dpi: 192` into the X resources so zero-scaled
X11 clients render at the panel's native resolution. The shell is not started
from there, and neither are its per-app development units: a stray island beside
the shell is a bug.

Wallpaper handling lives in `wallpapers`: `sync` reconciles Proton Drive,
`apply`/`next`/`set` choose an image, `unset` clears the screen with `awww
clear`, `fit [mode]` persists the awww resize mode (`crop`, `fit`, `stretch` or
`no`, default `crop`) at `$XDG_CONFIG_HOME/wallpapers/fit` and reapplies the
currently displayed image immediately when a mode is set, and `timer
on|off|status` controls the 10-minute rotation timer without `set`/`unset`
changing its state.

`hypridle` locks at 300 seconds, blanks the screen at 330, and suspends at 1800.
`graphical-session.target` is inactive here, so its packaged unit needs that
explicit start, and it has no config hot-reload: editing `hypridle.conf` without
restarting leaves the old lock command in memory, and a lid close then never
locks.

## The files rendered from the house palette

Every colour and opacity this home configures comes from one file,
`.config/colourway/palette.json`. The renderer, `colourway`, is a published
package that holds the palette schema and knows no destination, so each
program's values are rendered here by a template that lives beside the file it
produces.

A carrier is three files: the template (`<name>.template.ts`), the rendered file
and the renderer's record of it (`<name>.record.json`). The record names digests
only — template, palette, output — and no path, so it is identical in every
checkout and a gate can compare it.

| Carrier | Template | Rendered file, and what reads it |
| --- | --- | --- |
| terminal | `.config/kitty/palette.house.template.ts` | `.config/kitty/palette.house.conf`, included by `kitty.conf` |
| GTK3 apps | `.config/gtk-3.0/palette.gen.template.ts` | `.config/gtk-3.0/palette.gen.css`, imported by `gtk.css` |
| GTK4 and libadwaita apps | `.config/gtk-4.0/palette.gen.template.ts` | `.config/gtk-4.0/palette.gen.css`, imported by `gtk.css` |
| GTK2 apps | `.config/gtkrc.house.template.ts` | `.config/gtkrc.house`, included by `.gtkrc-2.0` |
| the compositor | `.config/hypr/palette.template.ts` | `.config/hypr/palette.lua`, required by `hyprland.lua` |
| the lock screen | `.config/hypr/hyprlock.colours.template.ts` | `.config/hypr/hyprlock.colours.conf`, sourced by `hyprlock.conf` |
| git | `.config/git/colors.template.ts` | `.config/git/colors.inc`, included by `.gitconfig` |
| tmux | `.config/tmux/colors.template.ts` | `.config/tmux/colors.conf`, sourced by `.tmux.conf` |
| the login shell | `.config/zsh/house-colors.template.ts` | `.config/zsh/house-colors.sh`, sourced by `.zshrc` |
| KDE and Plasma | `.config/colourway/kdeglobals.colours.template.ts` | `.config/colourway/kdeglobals.colours.ini`, merged by hand |
| the chat client | `.config/vesktop/settings/quickCss.template.ts` | `.config/vesktop/settings/quickCss.css`, watched by the client |
| the music player | `.config/YouTube Music/themes/house.template.ts` | `.config/YouTube Music/themes/house.css`, added to the player's theme list by hand |
| pi | `.pi/agent/themes/house.template.ts` | `.pi/agent/themes/house.json`, selected by the `theme` key in `.pi/agent/settings.json`, which the tracked set carries |
| the boot menu | `.config/hosts/HOSTNAME/root/boot/grub/themes/house/theme.template.ts` | `.config/hosts/HOSTNAME/root/boot/grub/themes/house/theme.txt`, installed by `host-apply` and read by `grub-mkconfig`. Its template sits beside it and is never installed, so a palette bump leaves the menu stale until it is rendered again |

Generation is only the first fact about a carrier. The second is whether the
program reads the rendered file at all, and the third is how it comes to. Four
carriers attach through a line the tracked set already carries, so a restore
brings the attachment with them: `.gitconfig` includes `.config/git/colors.inc`,
`.tmux.conf` sources `.config/tmux/colors.conf`, `.zshrc` sources
`.config/zsh/house-colors.sh`, and `.gtkrc-2.0` includes `.config/gtkrc.house`.

Three carriers cannot work that way:

- **KDE and Plasma.** The INI format has no include. `kdeglobals.colours.ini` is
  a fragment, and a machine that installs that desktop merges its sections into
  `~/.config/kdeglobals` by hand, leaving every other section alone and
  re-merging whenever the palette moves.
- **The music player.** The file that would name the theme,
  `.config/YouTube Music/config.json`, is the running player's live session
  state, so naming the stylesheet there is a step taken with the player stopped.
  That file is not tracked, so a rebuild repeats it.
- **GTK2.** No GTK2 package is installed here, so nothing reads
  `.config/gtkrc.house` yet. The include line is in `.gtkrc-2.0`, so the first
  GTK2 application installed here picks the palette up with no edit.

A colour the palette does not name is never invented: a template that needs a
missing token fails loudly, naming the token it could not find.

### Re-rendering

The renderer runs at the version pinned in `.github/scripts/palette-targets.json`,
so nothing is vendored and a local run is the CI run:

```sh
# compare every carrier against a fresh render (the CI job runs exactly this)
.github/scripts/palette-check.sh

# re-render every carrier after a template or palette change
.github/scripts/palette-check.sh --render
```

One carrier takes the renderer's own arguments, which is what the header of each
rendered file repeats:

```sh
npx --yes @tinoy/colourway@0.1.0 \
  --template .config/tmux/colors.template.ts \
  --palette .config/colourway/palette.json \
  --out .config/tmux/colors.conf --record .config/tmux/colors.conf.record.json
```

`COLOURWAY_BIN` names a local executable instead of the pinned package, for a
machine with no network or for work on the renderer itself.

Edit a template, re-render, read the diff, then commit the template, the
rendered file and the record together. A rendered file is never edited by hand:
its first line says it was generated, and the gate reports anything that
disagrees with its template. One carrier cannot carry that line — pi reads its
theme as JSON, which has no comment syntax — so for
`.pi/agent/themes/house.json` the record beside it is the only record of where
it came from.

### The pinned palette

`palette-targets.json` holds the carrier list, the renderer's package and
version, and the palette this home rendered against: its path, its commit and its
digest. Every run passes all three, so a palette that moved fails the run before
any carrier is compared. Taking an upstream palette change stays a deliberate
act — re-render, read the diff of every carrier, commit the files and the new
revision together. A carrier added later takes its own entry in that file and its
own narrow `!` lines in `.gitignore`, in the change that adds it.

### What a failure means

```sh
$ .github/scripts/palette-check.sh
palette: 14 target(s) checked, 0 stale, 0 could not run
```

Exit `0` means every file and record is current. Exit `1` means drift: a
rendered file was edited, a template changed without a re-render, a record was
written against a different template or palette, or the palette is no longer the
pinned digest. Exit `2` means the check could not run at all — no renderer, no
node, or a render the renderer refused. A `2` is never drift, and a gate that
reads it as a clean tree is broken.

## Checks

`.github/workflows/ci.yml` runs eight jobs. Each one is a script under
`.github/scripts/`, so a local run and the CI run are the same command line:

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

| Job | What it decides |
| --- | --- |
| `shellcheck` | every tracked shell script is linted; a finding fails the run unless the same file and check appear in `shellcheck-allowlist.txt`, which holds one recorded entry today, `.local/bin/cli-keys:SC2174` |
| `probes` | three probes run against fixtures they build themselves, each under a timeout: `host-apply`, `cli-keys` and `inject` |
| `secrets` | gitleaks over the tracked files and the whole history, with a match redacted in the log |
| `restore-rehearsal` | a bare clone into a scratch `HOME` really does rebuild the tracked set, with every symlink carrying its committed target and a quiet `status` |
| `installer` | the installer's promises hold against a scratch home, and `./install.sh` reaches the installer it names |
| `portability` | no tracked file names a home, a checkout path or a runtime directory a reader would not have |
| `boundary` | the sixteen shell-owned paths (units, promptd clients and helper links) are not tracked here |
| `palette` | every carrier is current, against the pinned palette |

The tool versions are pinned and their tarballs checked against a digest, so the
local run and the CI run lint with the same shellcheck.

Two probes sit outside that run and are run by hand on a machine that has the
pi install tree: `pi-cost-probe` and `pi-guard-probe`, because both import
installed packages this repository does not carry. The credential probe reads
its fixture with `jq`, which the probe refuses to run without.

## Adapting this to another machine

In rough order of how much they matter:

1. **Paths and user name.** `/home/tinoy` appears in the compositor config, the
   units and the environment snippets. The installer substitutes it; by hand it
   has to be edited.
2. **Units.** These run this machine's own scripts — rotation, the wallpaper
   applier, the key refresher, the patch applier and the memory sampler — plus
   one packaged binary, `awww-daemon`. Drop the ones whose script the new
   machine does not have; the shell's units are not here at all.
3. **Hardware.** The host declaration enables a runtime-power fix for an NVIDIA
   GPU and a Bluetooth-before-sleep service, raises the logind inhibit delay,
   and carries the convertible's rotation and the boot menu. Its `root/` tree
   mirrors files into `/etc`, `/usr/local`, `/boot` and the EFI partition.
   Replace the directory, keep the shape.
4. **Device rules.** Nothing in the tracked set names an audio device: one
   fragment gives any Bluetooth sink the default slot, and one value applies
   wherever a route has no stored volume. The keyboard script targets one ASUS
   model, so it can be deleted on hardware that is not that laptop.
5. **Everything requiring the shell.** The live config in `.config/tinshell/`,
   the shell unit names `host.conf` enables, and the scripts that call
   `tinshell-route` do nothing without that project installed.

## Licence

MIT — see [LICENSE](LICENSE). The rules a change has to satisfy are in
[CONTRIBUTING.md](CONTRIBUTING.md).
