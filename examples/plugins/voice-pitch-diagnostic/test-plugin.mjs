import assert from "node:assert/strict";
import fs from "node:fs";
import vm from "node:vm";

const root = new URL(".", import.meta.url);
const source = fs.readFileSync(new URL("main.js", root), "utf8");
const sandbox = { globalThis: {} };
vm.runInNewContext(source, sandbox);
const plugin = sandbox.globalThis.MichaelPlugin;
assert.equal(typeof plugin.onCommand, "function");

const result = plugin.onCommand({});
assert.equal(result.diagnostic.pluginCommandDispatch, "confirmed");
assert.equal(result.diagnostic.ganjiServiceTelemetry, "not_exposed");
assert.equal(result.diagnostic.pitchShifterExecutionTelemetry, "not_exposed");
assert.equal(result.diagnostic.outputPcm, "not_exposed");
assert.equal(result.diagnostic.acousticMeasurement, "not_available_in_host_api");
assert.match(result.message, /\+۱۲/);
assert.match(result.message, /PCM/);
assert.match(result.message, /فرمان افزونه به میزبان رسید/);
console.log("voice-pitch-diagnostic tests passed");
