#!/usr/bin/env node
/**
 * Offline check for pi-subagents/adoption-alias.patch.
 *
 * Loads the installed run-ownership module with a scratch PI_SUBAGENTS_TEMP_ROOT
 * and asserts the durable successor→predecessor alias is written, read, merged
 * transitively and consumed by ownerSessionIds/ownsRun. Also checks the shipped
 * RPC handler and bundle-entry redirect bytes. Exit 0 = pass.
 */
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { pathToFileURL } from "node:url";

const pkg = process.env.PI_SUBAGENTS_PKG || "/home/tinoy/.pi/agent/npm/node_modules/pi-subagents";
const scratch = mkdtempSync(join(tmpdir(), "pi-subagents-adoption-alias-verify-"));
process.env.PI_SUBAGENTS_TEMP_ROOT = join(scratch, "temp");
let failures = 0;
let checks = 0;
function check(name, condition, detail = "") {
	checks += 1;
	if (condition) {
		console.log(`  ok    ${name}${detail ? ` — ${detail}` : ""}`);
		return;
	}
	failures += 1;
	console.log(`  FAIL  ${name}${detail ? ` — ${detail}` : ""}`);
}

try {
	const ownership = await import(pathToFileURL(join(pkg, "src/runs/shared/run-ownership.js")).href);
	check(
		"a fresh successor owns only itself",
		[...ownership.ownerSessionIds("succ")].join(",") === "succ",
	);
	check(
		"an un-adopted predecessor run is not owned",
		!ownership.ownsRun("succ", "pred") && !ownership.ownsRun("other", "pred"),
	);
	const aliases = ownership.recordSessionAdoption("succ", ["pred", "pred-file", "succ", "  "]);
	check(
		"recordSessionAdoption returns the predecessor aliases without self or blanks",
		aliases.join(",") === "pred,pred-file",
		aliases.join(","),
	);
	check(
		"ownerSessionIds and ownsRun accept adopted predecessor runs",
		ownership.ownerSessionIds("succ").has("pred") &&
			ownership.ownerSessionIds("succ").has("pred-file") &&
			ownership.ownsRun("succ", "pred") &&
			!ownership.ownsRun("other", "pred"),
	);
	const aliasFile = join(process.env.PI_SUBAGENTS_TEMP_ROOT, "session-adoption-aliases.json");
	const stored = JSON.parse(readFileSync(aliasFile, "utf8"));
	check(
		"durable alias file carries version 1 and the successor mapping",
		stored.version === 1 &&
			Array.isArray(stored.aliases?.succ) &&
			stored.aliases.succ.join(",") === "pred,pred-file",
		JSON.stringify(stored.aliases),
	);
	const chained = ownership.recordSessionAdoption("next", ["succ"]);
	check(
		"a later adoption expands the predecessor's alias chain transitively",
		chained.includes("succ") && chained.includes("pred") && chained.includes("pred-file"),
		chained.join(","),
	);
	const merged = ownership.recordSessionAdoption("succ", ["pred-2"]);
	check(
		"re-running adoption merges rather than dropping existing aliases",
		merged.includes("pred") && merged.includes("pred-file") && merged.includes("pred-2"),
		merged.join(","),
	);
	let refused = false;
	try {
		ownership.recordSessionAdoption("", ["pred"]);
	} catch {
		refused = true;
	}
	check("empty successor is refused", refused);

	const rpc = readFileSync(join(pkg, "src/extension/rpc.js"), "utf8");
	const tracker = readFileSync(join(pkg, "src/runs/background/async-job-tracker.js"), "utf8");
	const bundleEntry = readFileSync(join(pkg, "bundle/index.js"), "utf8");
	const ownershipSource = readFileSync(join(pkg, "src/runs/shared/run-ownership.js"), "utf8");
	check(
		"RPC exposes adopt-session and calls recordSessionAdoption plus restore",
		rpc.includes('"adopt-session"') &&
			rpc.includes('request.method === "adopt-session"') &&
			rpc.includes("recordSessionAdoption(successor, predecessors)") &&
			rpc.includes("restoreAdoptedSessionJobs(ctx, options.state)") &&
			rpc.includes("refreshSupervisorAfterAdoption(options.state)"),
	);
	check(
		"async-job-tracker registers and exports the adoption restore hook",
		tracker.includes("export function restoreAdoptedSessionJobs") &&
			tracker.includes("adoptionRestorers().set(state"),
	);
	check(
		"bundle entry redirects to src/extension/index.js",
		bundleEntry.includes("../src/extension/index.js"),
	);
	check(
		"ownerSessionIds consults adoptedSessionIds",
		ownershipSource.includes("...adoptedSessionIds(sessionId)"),
	);
	const supervisorSource = readFileSync(join(pkg, "src/intercom/native-supervisor-channel.js"), "utf8");
	check(
		"supervisor request ownership checks adopted aliases and run ownership",
		supervisorSource.includes("adoptedSessionIds(ownerKey).includes(requestedOwner)") &&
			supervisorSource.includes("ownsRunStartedBeforeReplacement(state.currentSessionId, readStatus") &&
			supervisorSource.includes("export function refreshSupervisorAfterAdoption"),
	);
	check(
		"adoption refresh extends pending adopted request deadlines",
		supervisorSource.includes("const extendAdoptedPendingRequests = () =>") &&
			supervisorSource.includes("writePrivateAtomicJson(requestFile, { ...stored, expiresAt: now + timeoutMs })") &&
			supervisorSource.includes("supervisorAdoptionRefreshRegistry().set(state"),
	);
	console.log("");
	if (failures > 0) {
		console.error(`adoption alias verify failed: ${failures} of ${checks} checks`);
		process.exitCode = 1;
	} else {
		console.log(`adoption alias verify passed: ${checks} checks`);
	}
} finally {
	rmSync(scratch, { recursive: true, force: true });
}
