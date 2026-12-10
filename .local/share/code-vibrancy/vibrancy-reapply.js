#!/usr/bin/env node
/**
 * vibrancy-reapply.js — re-apply Vibrancy Continued's install-file patches
 * after a `visual-studio-code-bin` update wiped them (pacman post-transaction
 * hook driver, runs as ROOT).
 *
 * Design: mirror VC's own Install() file work by reusing the extension's
 * standalone modules (file-transforms.js / install-paths.js / platform.js /
 * jsonc-settings.js) — the same modules VC's uninstallHook.js already uses
 * OUTSIDE the extension host. No vscode API, no GUI, no window.
 *
 * After the VC patch work it ALSO re-syncs the out/-file checksums in
 * product.json so VSCode's boot integrity check stays quiet. Vibrancy's CSP
 * patch edits workbench.html — one of the files product.json.checksums names —
 * so after every update+re-apply the shipped digest mismatches and the next
 * launch would show the "installation appears corrupt" dialog. Mirroring
 * RimuruChan.vscode-fix-checksums-next's apply(): each listed file is hashed
 * (sha256, base64, '=' padding stripped) and the map is updated in place —
 * only the mismatched digest VALUES are replaced, so the rest of product.json
 * stays byte-identical.
 *
 * It is guarded: any missing expected input aborts with exit!=0 (pacman hook then
 * reports failure) instead of writing a half-patch.
 *
 * Usage: node vibrancy-reapply.js [--ext-dir <vc-ext-dir>] [--dry-run]
 */

'use strict';

const fs = require('fs');
const path = require('path');
const os = require('os');
const crypto = require('crypto');

const HOME = process.env.VIBRANCY_HOME || os.homedir();
// VIBRANCY_CODE_OUT lets a sandbox pass validate transforms against COPIES of
// the real out/ (never touch the live install without explicit clearance).
// The two shipped editors keep their bundle in different places: Microsoft's
// build under /usr/share/code, the AUR VSCodium build under /opt/vscodium-bin.
function firstExisting(candidates) {
  return candidates.find((p) => fs.existsSync(p)) || candidates[0];
}
const CODE_APP_OUT = process.env.VIBRANCY_CODE_OUT || firstExisting([
  '/usr/share/code/resources/app/out',
  '/opt/vscodium-bin/resources/app/out',
]);

// ---- locate the installed Vibrancy Continued extension ---------------------
// Same split on the user side: .vscode for VS Code, .vscode-oss for VSCodium.
const EXTENSIONS_DIR = firstExisting([
  path.join(HOME, '.vscode', 'extensions'),
  path.join(HOME, '.vscode-oss', 'extensions'),
]);
function findVcExtension() {
  if (!fs.existsSync(EXTENSIONS_DIR)) return null;
  const entries = fs.readdirSync(EXTENSIONS_DIR).filter((e) =>
    e.startsWith('illixion.vscode-vibrancy-continued-'));
  entries.sort().reverse(); // highest version suffix last-installed first is not guaranteed; fall back to any
  for (const e of entries) {
    const extRoot = path.join(EXTENSIONS_DIR, e);
    const extDir = path.join(extRoot, 'extension');
    if (fs.existsSync(path.join(extDir, 'index.js'))) return extRoot;
    if (fs.existsSync(path.join(extRoot, 'package.json'))) return extRoot;
  }
  return null;
}

const extRoot = process.argv.includes('--ext-dir')
  ? process.argv[process.argv.indexOf('--ext-dir') + 1]
  : findVcExtension();
if (!extRoot) {
  console.error('vibrancy-reapply: Vibrancy Continued extension not found under ' + EXTENSIONS_DIR);
  process.exit(3);
}
// module dir (file-transforms.js etc.) = extRoot/extension (package.json main:
// ./extension/index.js); themes/, runtime/, runtime-pre-esm/ live at extRoot.
const extDir = fs.existsSync(path.join(extRoot, 'extension', 'index.js'))
  ? path.join(extRoot, 'extension')
  : extRoot;

const DRY_RUN = process.argv.includes('--dry-run');

const fileTransforms = require(path.join(extDir, 'file-transforms.js'));
const installPaths = require(path.join(extDir, 'install-paths.js'));
const osType = require(path.join(extDir, 'platform.js')); // 'unknown' | 'win10' | 'macos'

// ---- read user VC config (settings.json lives outside /usr/share/code and
// survives code updates — this is the source of theme/opacity/windowMode) ----
function readUserConfig() {
  const base = process.env.XDG_CONFIG_HOME || path.join(HOME, '.config');
  // The two products keep separate profiles, and the glass settings live in
  // whichever one is installed, so the profile directory is probed rather than
  // assumed: assuming the old name silently falls back to defaults and bakes a
  // patch with no theme, no opacity and no imported stylesheet.
  const settingsPath = firstExisting([
    path.join(base, 'VSCodium', 'User', 'settings.json'),
    path.join(base, 'Code', 'User', 'settings.json'),
  ]);
  let cfg = {};
  try {
    const raw = fs.readFileSync(settingsPath, 'utf8');
    // The settings file is JSONC: comments and trailing commas are legal there
    // and a value-scoped regex mis-reads a multi-line array, which silently
    // dropped every imported stylesheet from the patch. Strip comments outside
    // strings, drop trailing commas, then parse the document as a whole.
    let out = '';
    let inStr = false;
    let esc = false;
    for (let i = 0; i < raw.length; i++) {
      const ch = raw[i];
      const nxt = raw[i + 1];
      if (inStr) {
        out += ch;
        if (esc) esc = false;
        else if (ch === '\\') esc = true;
        else if (ch === '"') inStr = false;
        continue;
      }
      if (ch === '"') { inStr = true; out += ch; continue; }
      if (ch === '/' && nxt === '/') { while (i < raw.length && raw[i] !== '\n') i++; out += '\n'; continue; }
      if (ch === '/' && nxt === '*') {
        i += 2;
        while (i < raw.length && !(raw[i] === '*' && raw[i + 1] === '/')) i++;
        i += 1;
        continue;
      }
      out += ch;
    }
    const doc = JSON.parse(out.replace(/,(\s*[}\]])/g, '$1'));
    for (const [key, value] of Object.entries(doc)) {
      if (key.startsWith('vscode_vibrancy.')) cfg[key.slice('vscode_vibrancy.'.length)] = value;
    }
  } catch (err) {
    console.warn('vibrancy-reapply: could not read VC settings (' + err.message + '); using defaults');
  }
  return cfg;
}

function loadJson(p) { return JSON.parse(fs.readFileSync(p, 'utf8')); }

// ---- product.json checksum sync (mirror of fix-checksums-next apply) ------
// VSCode verifies file integrity at launch against sha256 digests (base64,
// trailing '=' stripped) stored in product.json.checksums for the listed
// out/ files. Vibrancy's CSP patch rewrites workbench.html — the one listed
// file a re-apply touches — so its shipped digest no longer matches and the
// next launch would show the corruption dialog. This re-syncs after the patch
// work so the two always agree.
function sha256Base64File(p) {
  const h = crypto.createHash('sha256');
  h.update(fs.readFileSync(p));
  return h.digest('base64').replace(/=+$/, '');
}

// Read-only plan: which product.json checksum entries no longer match their
// on-disk file. Throws on a missing/unreadable/unparseable product.json — a
// half-sync would silently re-arm the corruption dialog on the next launch.
function checksumSyncPlan() {
  const productJsonPath = path.join(path.dirname(CODE_APP_OUT), 'product.json');
  if (!fs.existsSync(productJsonPath)) {
    throw new Error('product.json not found at ' + productJsonPath);
  }
  let raw;
  try { raw = fs.readFileSync(productJsonPath, 'utf8'); }
  catch (err) { throw new Error('cannot read ' + productJsonPath + ': ' + err.message); }
  let pj;
  try { pj = JSON.parse(raw); }
  catch (err) { throw new Error('cannot parse ' + productJsonPath + ': ' + err.message); }
  const map = pj && typeof pj === 'object' && !Array.isArray(pj) ? pj.checksums : undefined;
  if (!map || typeof map !== 'object' || Array.isArray(map)) {
    throw new Error('no checksums map in ' + productJsonPath);
  }
  const changed = [];
  const missing = [];
  for (const key of Object.keys(map)) {
    const target = path.join(CODE_APP_OUT, ...key.split('/'));
    if (!fs.existsSync(target)) { missing.push(key); continue; }
    const digest = sha256Base64File(target);
    if (digest === map[key]) continue;
    changed.push({ key, from: map[key], to: digest });
  }
  return { productJsonPath, raw, changed, missing, total: Object.keys(map).length };
}

// Replace the digest VALUE of one checksum entry in the raw product.json text.
// String search (not regex): entry keys/digests are plain tokens, and a
// value-preserving replacement keeps every other byte of the file untouched.
function replaceChecksumValue(raw, key, from, to) {
  const keyToken = '"' + key + '"';
  let pos = 0;
  for (;;) {
    const hit = raw.indexOf(keyToken, pos);
    if (hit === -1) throw new Error('checksum entry not found in product.json: ' + key);
    let i = hit + keyToken.length;
    while (i < raw.length && (raw[i] === ' ' || raw[i] === '\t' || raw[i] === '\n' || raw[i] === '\r')) i++;
    if (raw[i] === ':') {
      i++;
      while (i < raw.length && (raw[i] === ' ' || raw[i] === '\t' || raw[i] === '\n' || raw[i] === '\r')) i++;
      if (raw[i] === '"') {
        const vStart = i + 1;
        const vEnd = raw.indexOf('"', vStart);
        if (vEnd === -1) throw new Error('unterminated checksum value in product.json: ' + key);
        if (raw.slice(vStart, vEnd) !== from) {
          throw new Error('checksum text/parsed divergence for ' + key + ' — aborting sync');
        }
        return raw.slice(0, vStart) + to + raw.slice(vEnd);
      }
    }
    pos = hit + keyToken.length; // same token elsewhere — keep scanning
  }
}

function syncChecksums() {
  const plan = checksumSyncPlan();
  if (plan.changed.length === 0) {
    const missNote = plan.missing.length ? ' (skipped missing out/ targets: ' + plan.missing.join(', ') + ')' : '';
    console.log('vibrancy-reapply: product.json checksums already match patched files' + missNote);
    return;
  }
  let out = plan.raw;
  for (const c of plan.changed) {
    out = replaceChecksumValue(out, c.key, c.from, c.to);
  }
  try { fs.writeFileSync(plan.productJsonPath, out, 'utf8'); }
  catch (err) { throw new Error('cannot write ' + plan.productJsonPath + ': ' + err.message); }
  console.log('vibrancy-reapply: product.json checksums re-synced (' + plan.changed.length + ' of ' + plan.total + ' entries rewritten)');
  for (const c of plan.changed) console.log('  ' + c.key + ': ' + c.from + ' -> ' + c.to);
  // verify after write: re-plan over the written file must come back clean
  const after = checksumSyncPlan();
  if (after.changed.length !== 0) {
    throw new Error('checksum verification failed after rewrite: ' + after.changed.map((c) => c.key).join(', '));
  }
}

// generateNewJS emits its extension-presence guard as
// `if (!import('fs').then(fs => fs.existsSync(base))) return;` — dead code on an
// ESM main (package type: module, VSCode 1.133+): `!promise` is always false, so
// the guard never returns and the vibrancy runtime is imported UNCONDITIONALLY
// on every main-process boot, even with the extension disabled/removed. That
// always-on dynamic import chain runs in the process that answers the Wayland
// ping — its startup wedge is what trips Hyprland's ANR watchdog. Repair: await
// the probe inside an async IIFE so a missing extension truly skips the runtime.
function repairInjectedGuard(js) {
  const brokenOpen = ";(function(){\nif (!import('fs').then(";
  const fixedOpen = ";(async function(){\nif (!await import('fs').then(";
  const start = js.indexOf(brokenOpen);
  if (start === -1) return js; // not injected, or upstream already fixed — no-op
  return js.slice(0, start)
    + fixedOpen
    + js.slice(start + brokenOpen.length);
}

function main() {
  const cfg = readUserConfig();
  const theme = cfg.theme && cfg.theme !== 'Custom theme (use imports)' ? cfg.theme : 'Default Dark';

  // themeConfigPaths/themeStylePaths mirror extension/index.js maps — files at
  // <extRoot>/themes/
  const themeConfigPath = path.join(extRoot, 'themes', theme + '.json');
  const themeStylePath = path.join(extRoot, 'themes', theme + '.css');
  if (!fs.existsSync(themeConfigPath) || !fs.existsSync(themeStylePath)) {
    console.error('vibrancy-reapply: theme files missing for "' + theme + '"');
    process.exit(4);
  }
  const themeConfig = loadJson(themeConfigPath);
  const themeCSS = fs.readFileSync(themeStylePath, 'utf8');

  // ---- resolve the install layout by probing (same as VC) ----
  if (!fs.existsSync(CODE_APP_OUT)) {
    console.error('vibrancy-reapply: ' + CODE_APP_OUT + ' does not exist');
    process.exit(5);
  }
  const paths = installPaths.resolveInstallPaths({
    appDir: CODE_APP_OUT,
    exists: (p) => fs.existsSync(p),
  });

  const { jsFile, windowOptionsFile, htmlFile, runtimeDir, runtimeSrcDir, useEsmRuntime } = paths;
  // VSCode 1.140 split BrowserWindow creation into a sibling mainImpl.js, which
  // resolveInstallPaths reports as windowOptionsFile; on older layouts the two
  // names point at main.js itself.
  const windowOptsFile = windowOptionsFile || jsFile;
  const runtimeSrc = path.join(extDir, runtimeSrcDir);
  if (!fs.existsSync(runtimeSrc)) {
    console.error('vibrancy-reapply: runtime source missing: ' + runtimeSrc);
    process.exit(6);
  }

  // config object in the same shape the extension host would produce
  const isWin11 = false; // Linux
  const resolvedType = cfg.type === 'auto' || !cfg.type
    ? (themeConfig.type && themeConfig.type.linux) || 'transparent'
    : cfg.type;
  const windowMode = resolveWindowModeSafe(cfg.windowMode);
  const electronMajor = 43; // VSCode 1.149 ships Electron 43 — bump when VSCode bumps Electron
  const platformCtx = {
    osType, platform: process.platform, electronMajorVersion: electronMajor,
    appName: 'Visual Studio Code', isWindows11: isWin11,
    transparentType: resolvedType === 'transparent', winOpaqueSafe: true,
  };
  const mode = fileTransforms.resolveWindowMode({ ...platformCtx, windowMode });
  if (!mode.frameless) {
    console.error('vibrancy-reapply: resolved window mode is not frameless on Linux — aborting (would be inert)');
    process.exit(7);
  }

  // custom CSS/JS imports the user configured (settings.json persists across
  // code updates — reproduce them so a re-apply does not silently drop them)
  const imports = { css: '', js: '' };
  const importPaths = Array.isArray(cfg.imports) ? cfg.imports : [];
  for (const imp of importPaths) {
    if (!imp || imp === '/path/to/file') continue;
    try {
      const content = fs.readFileSync(imp, 'utf8');
      if (imp.endsWith('.css')) imports.css += `<style>${content.replace(/<\/style/gi, '<\\/style')}</style>`;
      else imports.js += `<script>${content.replace(/<\/script/gi, '<\\/script')}</script>`;
    } catch (err) {
      console.warn('vibrancy-reapply: could not read custom import ' + imp + ' (' + err.message + '); skipping');
    }
  }

  const injectData = {
    os: osType, win11: isWin11, config: cfg,
    theme: themeConfig, themeCSS, imports,
  };
  const runtimePath = path.join(runtimeDir, useEsmRuntime ? 'index.mjs' : 'index.cjs');

  if (DRY_RUN) {
    console.log('dry-run layout:', JSON.stringify(paths, null, 2));
    console.log('theme:', theme, '| type:', resolvedType, '| frameless:', mode.frameless, '| transparent:', mode.transparent);
    console.log('runtime target:', runtimePath);
    // report which product.json checksum entries would be rewritten (read-only;
    // digests reflect CURRENT file bytes — on an already-patched install that
    // equals the post-apply state)
    try {
      const plan = checksumSyncPlan();
      if (plan.changed.length === 0) {
        console.log('checksums: all ' + plan.total + ' product.json entries already match');
      } else {
        console.log('checksums: would rewrite ' + plan.changed.length + ' of ' + plan.total + ' entries');
        for (const c of plan.changed) console.log('  ' + c.key + ': ' + c.from + ' -> ' + c.to);
      }
      if (plan.missing.length) console.log('  (skipping missing out/ targets: ' + plan.missing.join(', ') + ')');
    } catch (err) {
      console.error('vibrancy-reapply: dry-run checksum probe failed: ' + (err && err.message || err));
      process.exit(11);
    }
    console.log('OK: would copy runtime + patch JS/electron/HTML + sync product.json checksums');
    process.exit(0);
  }

  // ---- apply the file work (same ops as VC Install, non-Windows path) ----
  // 1. runtime dir
  fs.rmSync(runtimeDir, { recursive: true, force: true });
  fs.mkdirSync(runtimeDir, { recursive: true });
  fs.cpSync(runtimeSrc, runtimeDir, { recursive: true });

  // generateNewJS changed arity between extension releases: 1.1.x took the
  // extension's index.js path as its second argument, 1.6.x dropped it because
  // the runtime path already names the file to import.
  const patchJS = (js) => {
    const base = path.join(extDir, 'index.js');
    const out = fileTransforms.generateNewJS.length >= 4
      ? fileTransforms.generateNewJS(js, base, injectData, runtimePath)
      : fileTransforms.generateNewJS(js, injectData, runtimePath);
    return repairInjectedGuard(out);
  };

  // 2. electron window options (mainImpl.js on 1.140+) + workbench JS markers (main.js)
  let eo = fs.readFileSync(windowOptsFile, 'utf8');
  eo = fileTransforms.injectElectronOptions(eo, { frameless: mode.frameless, isMacos: false, transparent: mode.transparent });
  if (windowOptsFile === jsFile) eo = patchJS(eo);
  fs.writeFileSync(windowOptsFile, eo, 'utf8');
  if (windowOptsFile !== jsFile) {
    fs.writeFileSync(jsFile, patchJS(fs.readFileSync(jsFile, 'utf8')), 'utf8');
  }

  // 3. HTML CSP patch
  const html = fs.readFileSync(htmlFile, 'utf8');
  const csp = fileTransforms.patchCSP(html);
  fs.writeFileSync(htmlFile, csp.result, 'utf8');

  // 4. verify markers landed
  const check = fs.readFileSync(jsFile, 'utf8');
  if (!check.includes(fileTransforms.VIBRANCY_START)) {
    console.error('vibrancy-reapply: FAILED — vibrancy markers missing after write');
    process.exit(8);
  }
  if (check.includes("if (!import('fs')")) {
    console.error('vibrancy-reapply: FAILED — broken ESM guard survived the repair');
    process.exit(12);
  }

  // 5. re-sync product.json checksums with the freshly patched files. The VC
  // patch work above is complete, so a checksum-sync failure exits 10 (loud)
  // instead of silently re-arming the corruption dialog at next launch.
  try {
    syncChecksums();
  } catch (err) {
    console.error('vibrancy-reapply: FAILED — checksum sync error: ' + (err && err.message || err));
    process.exit(10);
  }
  console.log('vibrancy-reapply: OK — runtime copied, main.js + HTML patched, product.json checksums synced for VSCode at ' + CODE_APP_OUT);
}

function resolveWindowModeSafe(windowMode) {
  if (windowMode === 'framed' || windowMode === 'frameless' || windowMode === 'frameless-transparent') return windowMode;
  return 'auto';
}

try {
  main();
} catch (err) {
  console.error('vibrancy-reapply: ERROR: ' + (err && err.stack || err));
  process.exit(9);
}
