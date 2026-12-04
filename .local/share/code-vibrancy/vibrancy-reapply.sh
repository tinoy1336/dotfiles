#!/usr/bin/env bash
# vibrancy-reapply.sh — pacman post-transaction hook action.
# Runs as ROOT. A visual-studio-code-bin upgrade replaces /usr/share/code,
# wiping Vibrancy Continued's install patches (out/main.js markers + electron
# frameless/transparent options + workbench HTML CSP + injected runtime).
# This re-runs VC's own standalone patch modules to restore them.
#
# User home is explicit: pacman hooks run with HOME=/root.
set -u
VC_HOME=/home/tinoy
DRIVER=/home/tinoy/.local/share/code-vibrancy/vibrancy-reapply.js

# Fail silently-but-loudly in the hook log only if the driver is missing
# (extension not installed / never enabled). VC not installed = nothing to do.
if [ ! -f "$DRIVER" ]; then
  echo "vibrancy-reapply: driver missing at $DRIVER — skipping (VC not staged?)"
  exit 0
fi

# Restore user ownership AFTER the driver writes (driver runs as root, so its
# patched files would otherwise land root-owned and a later manual in-app
# "Enable Vibrancy" would need elevation). The hook re-patches as root and then
# hands the tree back to the user.
VIBRANCY_HOME="$VC_HOME" node "$DRIVER"
rc=$?
if [ $rc -ne 0 ]; then
  echo "vibrancy-reapply: FAILED (exit $rc) — run 'VIBRANCY_HOME=$VC_HOME node $DRIVER' manually to diagnose" >&2
  exit $rc
fi

for app_dir in /opt/vscodium-bin /usr/share/code; do
  if [ -d "$app_dir" ]; then
    chown -R tinoy:tinoy "$app_dir" 2>/dev/null || true
  fi
done
exit 0
