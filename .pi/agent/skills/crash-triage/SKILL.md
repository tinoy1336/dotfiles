---
name: crash-triage
description: Use when the laptop has reset, powered off, rebooted on its own, frozen, or died while asleep — reconstructing what happened from the journal, the firmware, the drive counters and the battery history. Load this skill whenever the trigger matches; the rules below are binding for that task.
---

# Crash triage

Load this skill whenever the trigger matches; the rules below are binding for that task.

## The one rule that decides the answer

**An unclean filesystem proves that the OS never shut down — it does NOT prove that power was lost.** A board reset produces the identical signature: no shutdown sequence in the journal, an unclean root filesystem next boot, and a fresh boot a minute later. The fact that separates them is the real-time clock: if the next boot reads the correct date, standby power survived and the board reset itself; if it reads `2025-03-18` (the date in this machine's BIOS entry `HN7306WV.316`), the board lost all standby power. Never say "power was cut" from the filesystem evidence alone.

## Walk it in this order

Establish the boundary from the boots, not from the user's description. `journalctl --list-boots --no-pager` plus `last -x -F reboot shutdown crash` shows which boot ended and whether a shutdown was recorded — a crashed boot reads `still running` in `last` forever because nothing ever wrote its end.

Read several boots, not only the newest one, because the same evening can contain more than one event and the user usually reports only the last. For every entry take three fields — its final journal line, whether fsck called the filesystem unclean, and the clock line the kernel printed at startup — and the kind of death falls out of them:

```
for b in $(journalctl --list-boots --no-pager | awk '{print $1}' | tail -12); do
  echo "== $b last: $(journalctl -b $b --no-pager -o short-iso | tail -1)"
  journalctl -b $b --no-pager -o short-iso -g 'setting system clock|Clearing orphaned inode|recovering journal' | head -3
done
```

The start and end columns of `--list-boots` are themselves unreliable for a boot that lost its clock: they show systemd's built-in epoch (`Sat 2026-10-17 01:46:56`), so take the event times from the timestamps printed inside each boot, after the clock has been corrected.

Read the dead boot's tail with the noise removed, because the `auto-rotate` service writes two lines a second and buries everything:

```
journalctl -b -1 --no-pager | grep -Ev 'auto-rotate' | tail -15
```

If the last line is `systemd-journald[PID]: Received SIGTERM ... Journal stopped`, the machine shut down cleanly and the "crash" is a misreport. If the last line is `PM: suspend entry (s2idle)`, it died in sleep — this machine does that repeatedly and there is no S3 to fall back on (`/sys/power/mem_sleep` offers only `[s2idle]`). Anything else means it died awake, mid-activity.

Prove the stop was violent, from the boot that followed:

```
journalctl -b 0 --no-pager | grep -Ei 'fsck|orphan|corrupted or uncleanly'
```

`ROOT: recovering journal`, `ROOT: Clearing orphaned inode …` and `user-1000.journal corrupted or uncleanly shut down` are the receipts.

Read the clock the firmware was holding at the next boot, which is the discriminator above:

```
journalctl -b <boot> -k --no-pager | grep -i 'setting system clock'
```

## The two families this machine produces

Both end without a shutdown record and both leave the filesystem unclean, and they are told apart by the clock and by the last line.

A **sleep death** ends on `PM: suspend entry (s2idle)` with no matching exit, and its following boot often reads the clock at the BIOS date `2025-03-18` because standby power went with it. This machine has produced that repeatedly and has no S3 to fall back to.

An **awake warm reset** ends on ordinary lines — a sampler tick, a scope teardown, a wallpaper timer — with no suspend markers at all, and the next boot reads the correct clock, so the board reset itself while standby power stayed up. It comes back 45 to 60 seconds later. Measured on 2026-11-17: two of them in one evening, 7:37PM and 11:47PM local, each with `recovering journal` and cleared orphaned inodes afterwards, each while the machine was idle on mains at a 50 percent charge limit. Nothing attributing the reset survives — no machine check, no thermal trip, no OOM, no driver fault, no pstore record — and `kernel.panic=0` means a genuine kernel or CPU lockup would have hung the machine instead of rebooting it, so what did restart it acted below Linux. The surviving candidates are an embedded-controller watchdog reset, a power-delivery protection trip and a firmware platform reset, and none of them leaves evidence here.

What was correlated, both times, was electrical and loud in the logs: an AC/DC toggle or a platform-profile change minutes earlier, with `asusd` failing a whole batch of `Failed to emit updated limits` / `Failed to emit armoury updates` messages, and in one case a charge rate near 70 watts. The failures are D-Bus property emissions rather than writes to the embedded controller, so treat that as a watch item, not a cause. The embedded controller also exposes a TCO watchdog (`wdctl` shows the SP5100 timer, `Timeleft: 0` meaning nothing has armed it), which is one way a board-level hang becomes a clean-looking reset.

Then rule out the software causes in one pass, because each of them leaves its own trace: `journalctl -b -1 -p 4`, `journalctl -b -1 -k | grep -Ei 'thermal|trip|amdgpu|NVRM|oom|killed process|EXT4-fs error|I/O error'`, current `sensors`, and the drive with `smartctl -a /dev/nvme0 | sed -n '/SMART DATA SECTION/,$p'` (root; `nvme-cli` is not installed on this machine). Unsafe Shutdowns counts lifetime power removals and is worth quoting.

The shell's own sample series answers "was anything actually wrong at that second". `~/.local/state/tinshell/shell-mem.tsv` gets one row every 30 seconds from `~/.local/bin/shell-mem-probe`, and its first line names every column — shell memory, machine-wide available memory, swap, memory pressure in PSI. A trailing row of NUL bytes is a write that was still in the page cache when the machine went, which is what an instant removal looks like rather than a graceful exit.

Battery and mains history closes the "was it out of juice" question: `/var/lib/upower/history-charge-ASUS_Battery-73.dat` (epoch, percent, state) and `history-rate-…` (epoch, watts, state), both world-readable and tab-separated. Convert with `date -d @<epoch>`. The sampler only writes when the value changes, so a gap in the file is not the moment of death.

## What this hardware can and cannot tell you

Firmware keeps no error record at all: `/sys/firmware/acpi/tables` has no BERT, ERST, HEST or EINJ, and `/sys/fs/pstore/` is empty, so a reset that happens below the kernel leaves nothing to recover. `amd64_edac` refuses this Ryzen AI 9 HX 370 (`modprobe amd64_edac` returns `No such device`, `/sys/devices/system/edac/mc/` stays empty), so per-DIMM counters do not exist here despite the module's family alias. Since 2026-11-17 `rasdaemon` runs and logs `ras:mc_event`, `memory_failure_event` and `non_standard_event` into `/var/lib/rasdaemon` (root only, 0700), and the hard-lockup detector is forced on by `/etc/sysctl.d/99-lockup-detector.conf`. Check what it caught with `journalctl -u rasdaemon` and the database, not with the missing MCE lines in the journal.

`kernel.panic=0` matters when reading the result: a genuine kernel panic hangs this laptop rather than rebooting it, so a machine that rebooted by itself did so from underneath Linux. When nothing at all is logged, the surviving candidates are a firmware platform reset of the kind this board has produced before, an embedded-controller watchdog resetting a hard-locked CPU, and a power-delivery protection trip — for example immediately after a mains reconnect.

## Collateral damage to repair

An instant removal leaves NUL holes in files that were being written, and the shell history is the one the user notices first because zsh refuses to read the file. A run of zero bytes sits exactly where an entry should be: the file's length reached the disk, the data blocks behind it never did. Repair it with a backup and a strip, never by deleting the history:

```
cp -a ~/.zsh_history /tmp/zsh_history.bak-$(date +%s)
python3 -c "p='$HOME/.zsh_history'; d=open(p,'rb').read(); open(p,'wb').write(d.replace(b'\x00',b''))"
```

Verify by reading the file back: zero NUL bytes, and every line either starts with the `: <epoch>:<duration>;` header or is a continuation line of a multi-line command (those are normal, and a few hundred of them is not corruption). Tell the user the backup path.

Check the lockup detector while you are here, because it decides what the next event can tell you: `/etc/sysctl.d/99-lockup-detector.conf` sets `kernel.nmi_watchdog=1` and the boot log prints `NMI watchdog: Enabled`, yet `/proc/sys/kernel/nmi_watchdog` can read `0` an hour later, which leaves the hard-lockup detector unarmed and silences the one trace a hung CPU would otherwise leave. Nothing on disk writes that zero (TLP's `set_nmi_watchdog` returns immediately while `NMI_WATCHDOG` is unset, and its config line is commented out), so a zero means a runtime writer with no obvious owner. Re-arm with `sysctl -w kernel.nmi_watchdog=1` and report the gap rather than trusting a silent death as evidence.

## Pitfalls that cost time

Unprivileged `dmesg` returns nothing because `dmesg_restrict=1`, which looks like an empty log rather than a permission wall; read it through one `sudo_approve` batch together with `/sys/fs/pstore`, the ACPI table listing and `smartctl`. Keep that batch fast: `journalctl --verify` takes minutes and adds nothing once fsck has already shown the stop was unclean.

`journalctl --list-boots` start times lie for the boots that lost their clock — several read `Sat 2026-10-17 01:46:56`, which is systemd's built-in epoch, and `System time advanced to built-in epoch` in the log is that correction happening, not a boot in October. Use the entries' own timestamps from after the clock is set.

Times reported to the user are local first with UTC in parentheses, and the report separates what the logs proved from what is inferred — an unattributable reset is a legitimate verdict on this machine and does not need a cause invented for it.
