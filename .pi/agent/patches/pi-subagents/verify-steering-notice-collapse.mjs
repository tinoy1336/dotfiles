// Offline verification of the steering-notice collapse patch.
// Loads the patched steering module through jiti (the loader pi uses) and drives
// the real collapse helper with synthetic terminal notices, then checks the runner
// settlement ordering on the shipped bytes (the runner itself needs a live child).
import { readFileSync } from "node:fs";
import { createJiti } from "/home/tinoy/.pi/agent/npm/node_modules/jiti/lib/jiti.mjs";

const PKG = process.env.PI_SUBAGENTS_PKG || "/home/tinoy/.pi/agent/npm/node_modules/pi-subagents";
const jiti = createJiti(import.meta.url);

const ok = (label, cond, extra = "") => {
	console.log(`${cond ? "PASS" : "FAIL"}  ${label}${extra ? " :: " + extra : ""}`);
	if (!cond) process.exitCode = 1;
};

const steering = await jiti.import(`${PKG}/src/runs/background/steering.js`);
const collapse = steering.collapseTerminalSteeringNotices;
ok("collapse helper is exported", typeof collapse === "function");

ok("no notices returns undefined", collapse("run-1", "complete", []) === undefined);
ok("non-array returns undefined", collapse("run-1", "complete", undefined) === undefined);

const single = { requestId: "req-a", state: "failed", message: "Steering failed for run run-1: child completed before consuming follow-up." };
const one = collapse("run-1", "complete", [single]);
ok("one notice keeps its own message", one?.requestId === "req-a" && one?.state === "failed" && one?.message === single.message, one?.message ?? "undefined");

const two = collapse("run-1", "complete", [
	{ requestId: "req-a", state: "failed", message: "a" },
	{ requestId: "req-b", state: "failed", message: "b" },
]);
ok("two failed notices collapse to one failed notice", two?.state === "failed" && two?.requestId === "req-a", JSON.stringify(two));
ok("collapsed message names the count and both request ids", typeof two?.message === "string" &&
	two.message.includes("2 queued steering requests") &&
	two.message.includes("req-a") &&
	two.message.includes("req-b") &&
	two.message.includes("complete"), two?.message ?? "undefined");
ok("collapsed message keeps the run id", typeof two?.message === "string" && two.message.includes("run-1"));

const partialOnly = collapse("run-2", "failed", [
	{ requestId: "req-c", state: "partial", message: "c" },
	{ requestId: "req-d", state: "partial", message: "d" },
]);
ok("partial notices collapse to partial", partialOnly?.state === "partial" && typeof partialOnly?.message === "string" && partialOnly.message.includes("Steering partially delivered"), partialOnly?.message ?? "undefined");

const mixed = collapse("run-3", "stopped", [
	{ requestId: "req-e", state: "partial", message: "e" },
	{ requestId: "req-f", state: "failed", message: "f" },
]);
ok("a failed member makes the batch failed", mixed?.state === "failed" && mixed?.message?.includes("Steering failed"), mixed?.message ?? "undefined");

const many = collapse("run-4", "complete", ["1", "2", "3", "4", "5", "6"].map((n) => ({
	requestId: `req-${n}`,
	state: "failed",
	message: n,
})));
ok("long batches cap the shown request ids", typeof many?.message === "string" &&
	many.message.includes("6 queued steering requests") &&
	many.message.includes("+1 more") &&
	many.message.includes("req-5") &&
	!many.message.includes("req-6"), many?.message ?? "undefined");

const runner = readFileSync(`${PKG}/src/runs/background/subagent-runner.js`, "utf8");
ok("runner imports the collapse helper", runner.includes("collapseTerminalSteeringNotices") && runner.includes("from \"./steering.js\""));
ok("runner opens the settlement batch before closeSteerInbox", runner.includes("terminalSettlementOpen = true;") &&
	runner.indexOf("terminalSettlementOpen = true;") < runner.indexOf("closeSteerInbox(asyncDir, statusPayload.state"));
ok("runner flushes the batch after the settlement loop", runner.includes("flushTerminalSteeringNotices();") &&
	runner.indexOf("flushTerminalSteeringNotices();") > runner.indexOf("for (const request of steeringLifecycle.recent)"));
ok("runner suppresses later terminal notices once one was emitted", runner.includes("if (terminalSteeringNoticeSent)") && runner.includes("if (terminalSettlementOpen) {"));

console.log(process.exitCode ? "VERIFY FAILED" : "VERIFY OK");
