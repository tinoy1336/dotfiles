# Local patch: `context-mode` hint honesty

**Two files, eight hunks.** `hint-honesty.patch` patches `context-mode/pi/index.js` and
`context-mode/README.md`.

## What it fixes

The package replaces a large tool result with the best-matching chunks plus one trailer line
that names a retrieval call. The trailer was built from a caller record that defaulted to a
ctx tool being present for every session, because the pi hook payload carried no tool list:
every pi session, parent or child, was told to call a tool its allowlist may not hold. A session
without that tool cannot name the stored handle, so the cut fragment and its hint are
unactionable, and the content the hint points at is unreachable from that session.

The invariant the patch enforces: **a result is trimmed only when the session can act on the
hint, and a session without the named tool receives the whole result.**

- `pi/index.js`: the pi entry reads the session's active tools from
  `before_agent_start` → `event.systemPromptOptions.selectedTools`, carries them on the
  `tool_result` hook payload as `agentTools`, and the pi decoder maps that field onto the
  event. `toolSetForAgentType` became `sessionToolSet`, which honours the reported list before
  the subagent test, so a non-subagent session can report its own set. `postReplace` derives
  `caller.ctx`, `caller.shell` and `caller.read` from that set for every session, and delivers
  the result whole when the set has no ctx tool and the session has neither the wrapper twin
  nor a usable read path.
- `README.md`: the same invariant, stated in the package's own "Run, then replace" step. npm
  owns that file, so the paragraph has to travel in the patch with the code.

Unchanged: the trigger threshold, the chunking, the storage, the trailer text, the caps, the
wrapper twin, and the `tool_call` path with its command guard and focus gate. A session that
does have a ctx tool keeps the shipped behaviour exactly.

## Applied automatically

`apply-patches.sh` in the directory above keeps this patch applied. Its systemd user units
`pi-patch-apply.path` (fires when the npm package tree is rewritten) and
`pi-patch-apply.service` (`WantedBy=default.target`, so it also runs at login) are the
trigger; the entry for this patch is in `../managed-patches.conf` and the mechanism is
described in `../README.md`.

Failure behaviour: the applier never applies anything after a failed dry run. When the target
has moved so a hunk no longer matches exactly (`--fuzz=0` is required), it appends the dry-run
output to `../apply.log`, writes `../FAILED`, sends a critical notification and exits
non-zero, which leaves the systemd run as a failed unit. The package is left byte-identical: a
patch is only ever applied to copies in a staging directory, and each patched copy is renamed
over its original afterwards. Both files of this entry are validated before either is written,
so an upstream release that moves either one leaves the package whole rather than trimming
results without stating the invariant.

## Apply by hand

```
patch -p1 -d /home/tinoy/.pi/agent/npm/node_modules/context-mode < /home/tinoy/.pi/agent/patches/context-mode/hint-honesty.patch
```

Prefer letting `apply-patches.sh` do this: it reads the applied state from the installed
files, requires a clean `--dry-run` before writing, keeps the per-version rollback copy and
records what it did. Running the patch by hand is only for a machine without the units.

## Is it applied?

```
grep -c 'function sessionToolSet(' /home/tinoy/.pi/agent/npm/node_modules/context-mode/pi/index.js
```

`1` = applied · `0` = not applied (or an update replaced the file). The `README.md` half reads
the same way:

```
grep -c 'a hint naming a tool the session does not have' /home/tinoy/.pi/agent/npm/node_modules/context-mode/README.md
```

A dry run confirms it, and the two directions read differently:

```
patch -p1 --dry-run    -d <pkg> < <patch>   # "Reversed (or previously applied) patch detected!" = applied
patch -p1 --dry-run -R -d <pkg> < <patch>   # "Unreversed patch detected!" = not applied
```

`pre-patch/index.js.2.2.25` and `pre-patch/README.md.2.2.25` hold byte-identical copies of
the files as packaged for 2.2.25, for a full revert if a half-applied state ever needs
undoing. Both match the hashes the package's own `SHA256SUMS` names for 2.2.25, so a
reapplication after a restore starts from the same base the patch was written against.
Older version copies stay in the same directory for rollback of an earlier install.

## When it takes effect

At the **next pi session start**. A running session keeps the module it loaded, so a patch
applied mid-session does not change that session's behaviour.
