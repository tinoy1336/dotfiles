---
name: pi-tool-burn
description: Analyzes pi session tool-result burn (bytes tools return into context = token cost) by week — repeat file reads, bash file-read bypasses, raw build dumps, ctx-tool adoption, command-guard enforcement. Use when the user asks about tool token usage, context burn, tool efficiency, or to verify optimization rules are working.
---

# pi Tool-Burn Report

Measures how many raw bytes pi tools returned into the conversation over a
period, finds waste patterns, and tracks whether the R1/R2 canon rules and
the `probe`/`build`/command-guard tooling are bending the curve.

## Run

```bash
pi-tool-burn-report          # last 30 days
pi-tool-burn-report 7        # last 7 days
pi-tool-burn-report all      # the whole session store
```

Output is ~30 lines of tables — safe to run via bash directly. Buckets are ISO
weeks (Monday start) with real dates, so two runs are comparable and the trend
line is not confounded by rolling windows.

Each transcript's parsed metrics are cached in
`~/.cache/pi-tool-burn/parse-<version>.json` against that file's size and
modification time, so a repeat run re-parses only transcripts written since the
last run. The metadata is compared rather than hashed: hashing those few
numbers proves no more than comparing them, and a real content check would have
to read the file, which is the cost the cache exists to avoid. The same file
carries a byte cursor into `~/.local/share/pi-hooks/log.jsonl` plus per-day
event counts, so the extension lines cost only the bytes appended since the
previous run; a full scan happens once, or again when the recorded offset no
longer fits the file. `all` is ~4 s cold and ~80 ms warm. The last line reports
how many transcripts were reused. `--no-cache` re-parses everything and leaves
the cache untouched, so it cannot evict history. A session is deduped by keeping
its LARGEST transcript, because a resumed or continued session appends to a copy
that already holds the earlier history.

## Interpretation

- **MB/session** is the headline, not the total. It says what one conversation
  costs in tool output; a big total is usually more sessions, not worse habits.
- **MB/active-day** is the second scale, for judging how much work a day of use
  pulls in. **KB/turn** is the third and the least gameable: it divides by
  assistant turns, so a burst of short sessions cannot read as a win the way a
  per-session average can.
- **sandbox %** is the share of parent bytes that came from `ctx_*` answers
  rather than raw output; it should rise as heavier work moves into the sandbox.
  A flat **MB/session** with a rising sandbox share means the sandbox absorbed
  the work rather than shrinking it — check `read %` and `bash %` falling before
  claiming an efficiency win.
- **children** are delegated runs. Their total against the parent's says whether
  the burn is you or a fleet; MB/run is the per-worker cost.
- **same window twice** is the only real re-read waste: a path read with the
  same offset and limit twice in one session. Windows with different offsets
  are pagination through a long file and are not waste.
- **over 20KB** is whole-file reads large enough that a sandbox call was the
  cheaper route. Some of it is legitimate (a file that has to be in context to
  be edited); read the share, not the total.
- **guard blocks / other-call %** measures whether a refusal changes behaviour.
  A block answered by a different call is working; a block answered by the same
  command is not.
- **trend** compares the older and newer halves of the window, and is the line
  that answers "are we getting better".
- Raw inventories (top files, top commands, first words) are deliberately not
  printed: they show where bytes sit, not whether the spend is efficient.

## Scope

This skill REPORTS and RECOMMENDS — it never autonomously changes model behaviour, canon rules, extensions, or hooking. The only actions taken are: running the report, optionally sampling session logs for detail, and writing the dated report file.

## Follow-ups

These are findings to LIST as recommended steps in the report for the user to decide on — never execute them autonomously (no canon_add, no extension edits, no command-guard changes, no ctx_index-ing):

1. If MB/session grew: the weekly table says in which weeks, and the tool mix
   says which tool. Sample that week's sessions only when the mix points at one
   tool; the report exists so that sampling is the exception.
2. If read share grew: check the same-window-twice and over-20KB lines first.
   Same-window repeats are the case `~/.pi/agent/npm/node_modules/@tinoy/pi-read-staleness`
   covers; over-20KB reads are `ctx_*` candidates.
3. Write findings to a dated report file (`~/pi-tool-burn-<date>.md`), render via preview_export, report key beats inline.
4. If a NEW durable waste pattern appears: describe it in the report with evidence and a proposed rule text — the USER decides whether it becomes a canon rule.
