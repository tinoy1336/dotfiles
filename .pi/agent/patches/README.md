# Local package patches

Three npm-managed packages under `~/.pi/agent/npm/node_modules` carry local patches:
`@juicesharp/rpiv-todo`, `pi-subagents` and `context-mode`. npm owns those directories and rewrites them on
every install or update, which deletes the patches; this directory is the source of truth and
`apply-patches.sh` restores the patched state afterwards. The applier does not take ownership
of the packages: it re-applies a patch, under a clean dry run, and leaves a rollback copy
behind.

Two entries were retired once their packages published the change themselves:
`@tinoy/pi-deepseek-cost` (0.2.1) and `@tinoy/pi-fleet` (0.2.5, the foreman discipline
section). An entry cannot outlive the need for it: the self-test mirrors the packages the
manifest patches, and a package that already ships the change leaves the mirror nothing to
apply, while the seed for the installed version is never written because the applier only
writes it when it installs a patch. Neither package is watched by the trigger any more, so a
rewrite of one fires nothing.

| Patch | Package | Target files | Effect |
|---|---|---|---|
| `rpiv-todo/external-refresh.patch` | `@juicesharp/rpiv-todo` | `index.ts` | a crew worker's todo mutation reaches the parent's live board instead of waiting for its next session start |
| `pi-subagents/label-display-name.patch` | `pi-subagents` | `src/extension/schemas.js`, `src/runs/foreground/subagent-executor.js`, `src/tui/render.js` | the async-agents rows show the crew name (`alice`) instead of the agent type (`worker`): the spawn `label` is declared, forwarded into the single async run, and read back by the row label, which the package itself carries onto the launch step and the child's own status write |
| `pi-subagents/worker-board-name.patch` | `pi-subagents` | `agents/worker.md` | the worker agent's own definition tells it to name every shared-board todo entry it writes (`<name>: <imperative subject>`) |
| `pi-subagents/resume-label-forward.patch` | `pi-subagents` | `src/extension/rpc.js`, `src/runs/foreground/subagent-executor.js` | a warm-reused (resumed) run keeps its crew name: the resume RPC normaliser forwards the caller's `label` and the revive call puts it on the revived step, so the async-agents row reads `carol` after `fleet assign` instead of the bare agent type |
| `pi-subagents/pause-aware-control.patch` | `pi-subagents` | `src/runs/shared/subagent-control.js`, `src/runs/foreground/execution.js`, `src/runs/background/subagent-runner.js` | a machine-wide pause no longer reads as a hang: while the pause library reports an active pause the control watchdog counts its inactivity signals instead of notifying per run, and reports ONE aggregated line per affected run once the pause is over |
| `pi-subagents/steering-notice-collapse.patch` | `pi-subagents` | `src/runs/background/steering.js`, `src/runs/background/subagent-runner.js` | run completion collapses pending steering failures into one notice instead of waking the parent once per queued follow-up, and later terminal notices for the same run are suppressed |
| `pi-subagents/adoption-alias.patch` | `pi-subagents` | `src/runs/shared/run-ownership.js`, `src/extension/rpc.js`, `src/runs/background/async-job-tracker.js`, `src/intercom/native-supervisor-channel.js`, `bundle/index.js` | the `adopt-session` RPC records a durable successor→predecessor ownership alias used by listings/steer/stop and supervisor requests, restores adopted active runs and pending supervisor requests after adoption, renews adopted request deadlines, and points the bundled package entry at the source entry so the other source patches take effect |
| `context-mode/hint-honesty.patch` | `context-mode` | `pi/index.js`, `README.md` | a trimmed tool result is offered only to a session that can act on the hint: the pi entry reads the session's active tool list and carries it to the `tool_result` hook, so a session with no ctx tool active receives the whole result instead of a cut fragment pointing at `ctx_search`. The `README.md` half states the same invariant in the package's own "Run, then replace" step, and travels in the patch because npm owns that file too |

Each patch directory has its own README (what the patch changes, probes, offline rig) and
`pre-patch/` with byte-identical copies of its targets as packaged, keyed by package version.
A copy must be the packaged bytes of its OWN version: a file that did not change between two
versions may legitimately carry the same bytes, but a copy made by copying the previous
version's — the shortcut for a file assumed unchanged — is a claim `selftest.sh` checks
against the installed tree, so it is written from the tarball the version was installed from
rather than assumed. A stale copy also makes a rollback restore the wrong bytes.

## The applier

`apply-patches.sh` reads `managed-patches.conf` and, per entry:

1. reads the applied state from the **installed** files by grepping the entry's marker
   strings — never from a flag file, so a package rewrite makes the state read as
   "not applied" on its own;
2. if every marker is present: stops there. No patch run, no write to the package, exit 0.
   The run is a no-op safe to repeat on every login;
3. otherwise runs `patch -p1 --batch --fuzz=0 --dry-run` against the package. `--fuzz=0`
   requires an exact context match: a target whose surrounding code moved must fail rather
   than be fuzz-applied. A failure against a package written within the last 90 seconds is
   read as an install still in flight — the trigger fires on the first write of a rewrite,
   while npm is still unpacking the targets — so the entry is retried up to 3 more times,
   15 seconds apart. Only a settled tree can fail. The apply state is read a SECOND time once
   the dry run passes: a tree that now carries the markers is applied, and the run is a
   no-op, and a dry run that reversed against an already-patched file while the markers still
   read absent is CHECKED for whether the patch text is already present (a reverse dry run
   that exits 0): then there is nothing to apply, the entry is listed in the run summary as
   a stale marker spec, and no failure is raised. Only a reversal that cannot be explained
   that way is reported, never applied backwards (retried first while the package is still
   being written). Marker specs name code the patch adds, never documentation the upstream
   package edits freely: a README hunk is what broke the context-mode entry on an update;
4. stages copies of the target files and re-hashes each one against the bytes the dry run
   validated — a copy that differs means the package was rewritten mid-entry, and the patch
   would land on a base it was never checked against, so the entry is read again. It then
   re-checks the markers in the staging directory, copies the current files to
   `<patch-dir>/pre-patch/<name>.<package-version>` (no-clobber, so the first backup of a
   version is kept), and only then renames each patched copy over its original. A failed
   step leaves the package byte-identical, and a concurrent reader never sees a half-written
   file. The version in that name is read from the tree the dry run settled, retried while
   `package.json` is still unreadable, and a version still unreadable then is REPORTED
   instead of being keyed `unknown`: an unknown key both leaves a rollback copy that is not
   its version's packaged bytes and, because the copy is written no-clobber, stops the real
   version's copy from ever being saved.
5. verifies the markers again in the installed files.

The entries re-applied by one run are announced together, in a single notification: an
update rewrites several packages at once, and a popup per patch buries the ones that matter.

Exit status is 0 when every entry is applied (or was already), 1 when any entry failed.
A patch whose text is already in the installed tree while its markers miss is not a
failure: the run says so in its summary and exits 0.

### Failure behaviour

A patch that cannot apply against a settled tree is never forced:
- the exact dry-run output is appended to `apply.log`;
- `FAILED` is written with the entry name, the reason and the log path;
- a critical desktop notification is sent (`notify-send`, app name `pi-patches`);
- the run exits non-zero, so under systemd the service is a **failed unit** — visible in
  `systemctl --user --failed` and in `journalctl --user -u pi-patch-apply.service`;
- the package files are untouched, and the log names the rollback copies for the entries
  that were already applied.

`FAILED` exists only while a failure stands: a later clean run removes it.

### Paths

| Path | Role |
|---|---|
| `apply-patches.sh` | the applier |
| `managed-patches.conf` | which patches to keep applied, and their marker specs |
| `selftest.sh` | self-test: a moved target must fail safely; a patch already present with a stale marker spec must exit 0, name the stale spec in the log and write no `FAILED`; and every entry the manifest registers for the mirrored packages (`@juicesharp/rpiv-todo`, `pi-subagents`, `context-mode`) must patch a pristine mirror to the installed bytes (the mirror's manifest is built from `managed-patches.conf`, the mirror is seeded from the installed version's pre-patch copies, a missing seed stops the test and names the version, and a guard fails when a registered entry is not mirrored); every package directory the manifest names must appear in the watch list the user manager reports for `pi-patch-apply.path` (`systemctl --user show pi-patch-apply.path -p Paths`), so a package registered without a watch entry fails here and names the package instead of being rewritten unpatched; and every directory that holds a file a registered patch targets must appear in that same list, resolved from the patch's `+++ b/` headers rather than from the table above, so a nested target whose directory is unwatched fails here and names the directory and the entries it serves, a target that cannot be resolved fails as unverifiable instead of passing quietly, and a watch list that cannot be read fails rather than skipping the assertion |
| `verify-deepseek-cost.mjs` | installed-bytes check for `@tinoy/pi-deepseek-cost`, kept after its patch retired: loads the installed module in place through jiti (node's type stripping refuses a real path under `node_modules`) and asserts the label shapes and the dropped-zero boundaries against fixed instants. Exit 0 = every case matched |
| `apply.log` | append-only record of every run, with dry-run output on failure (trimmed to the last 1000 lines past 2000) |
| `FAILED` | present only while the last run had a failure |
| `.apply.lock` | `flock` target, so overlapping runs cannot interleave |
| `<patch>/pre-patch/<name>.<version>` | per-version rollback copy of each target file |

### Environment overrides

`PI_PATCH_MANIFEST`, `PI_PATCH_LOG`, `PI_PATCH_FAILED` relocate the manifest and the records,
`PI_PATCH_NO_NOTIFY=1` silences notifications, `PI_PATCH_RETRY_WINDOW`,
`PI_PATCH_RETRY_ATTEMPTS` and `PI_PATCH_RETRY_WAIT` retune the install-in-flight retry (a
window of 0 turns it off, which is how `selftest.sh` keeps a deliberate failure immediate).
`selftest.sh` uses those to keep its run out of the real records. `PI_PATCH_WATCH_UNIT`
points its watch check at another unit, which is how the check is exercised against a
scratch watch list without editing the live unit.

### Rollback

Per entry: `patch -p1 -R -d <package-dir> < <patch>` removes the patch, or copy
`pre-patch/<name>.<version>` back over the target file. Both leave the package exactly as
npm unpacked it.

An entry covers every file its patch names, so restoring one target of a multi-file entry
does not make the entry readable as "not applied" in a useful way: the applier then dry-runs
clean, stages a copy of every target, and refuses (the staged run reports a marker absent)
because the targets that are still patched reverse instead of applying. That refusal is safe
and leaves the package byte-identical, but it is not a repair — restore ALL targets of the
entry (or none of them) from their pre-patch copies, then run the applier once to re-apply it.

## The trigger

Two systemd user units, in `~/.config/systemd/user/`:

- `pi-patch-apply.path` — watches `~/.pi/agent/npm/node_modules`, each scope directory
  whose packages carry a patch, and the containing directory of every file a patch names
  (`PathModified`): `node_modules`, `@juicesharp`, `@juicesharp/rpiv-todo`, `pi-subagents`,
  `context-mode`, `context-mode/pi`, and the six `pi-subagents` subdirectories its patches
  target (`agents`, `src/extension`, `src/runs/foreground`, `src/runs/background`,
  `src/runs/shared`, `src/tui`). npm rewriting a package changes the mtime of that
  directory, which fires the service. A `PathModified` watch fires on the direct
  children of the path it names and on nothing below them, so every directory that holds a
  patched file needs a line of its own: a file rewritten one level down in a subdirectory
  of the package fires nothing at any ancestor, which is why the `context-mode` entry names
  its `pi/` subdirectory alongside the package directory and why the `pi-subagents` patch
  targets each carry their own line. The list has to name every package directory in
  `managed-patches.conf` AND every directory holding a target file: a patched file whose
  directory is not watched is rewritten with nothing to fire the service, and is restored
  only by a hand run of `apply-patches.sh`. `selftest.sh` cross-checks both — it reads the
  package directories and the patch targets out of the manifest and the patch headers, and
  the watch list out of the running unit (`systemctl --user show pi-patch-apply.path -p
  Paths`), so it fails and names the package or the directory when the two disagree.
  Registering a patch is therefore two edits in one change: the manifest line, and a
  `PathModified=` line for the containing directory of every file the patch names (the
  package directory itself covers only the files directly inside it), followed by
  `systemctl --user daemon-reload` and `systemctl --user restart pi-patch-apply.path` — a
  reload rewrites the definition but does not re-arm a path unit that is already running —
  then a run of `selftest.sh`. Retiring a patch is the same two edits in reverse. The scope
  directories do not cover a package: a watch on the parent sees the package directory be
  created or replaced, not the file writes npm makes inside it.
- `pi-patch-apply.service` — `Type=oneshot`, `ExecStart=apply-patches.sh`,
  `WantedBy=default.target` so it also runs at login/boot, `TimeoutStartSec=240` so a run
  has room for the install-in-flight retries while still being unable to
  hang a boot, `PrivateNetwork=yes` (the applier needs no network), `NoNewPrivileges=yes`,
  `Restart=no`, and `StartLimitBurst=20`/`StartLimitIntervalSec=120` so a trigger storm ends
  as a failed unit rather than a loop while still being wide enough that a normal update
  cannot leave the last trigger refused. It depends on `basic.target` only — no graphical
  session is required, and it runs with the user manager (`loginctl show-user tinoy -p
  Linger` → `yes`), so it also fires without an interactive login.

Chosen over the alternatives because it survives a package update, needs no shell profile,
and needs nothing remembered by hand. A session-start hook was rejected: pi loads extension
modules at startup, so a restore that lands during that startup cannot be guaranteed to be
seen by the session that triggered it, and a new extension file would add a second mechanism
to maintain. `pi-patch-apply.path` also covers installs that happen outside pi entirely (a
manual `npm update`).

Enablement and checks:

```
systemctl --user enable --now pi-patch-apply.path pi-patch-apply.service
systemctl --user is-enabled pi-patch-apply.path pi-patch-apply.service
systemctl --user is-active  pi-patch-apply.path pi-patch-apply.service
journalctl --user -u pi-patch-apply.service -n 20 -o cat
```

Applying a patch writes into the watched directories, which fires at most one further run;
that run is a no-op because the markers are present again, so the trigger settles.

## Manual use

```
/home/tinoy/.pi/agent/patches/apply-patches.sh      # apply whatever is missing
/home/tinoy/.pi/agent/patches/selftest.sh           # verify the applier itself
```

## When a patch takes effect

pi loads both packages at session start, so a restore is visible in the next pi session. A
running session keeps the module it loaded: if pi reinstalls a package during startup, that
same session may still run the unpatched module even though the restore lands moments later.
