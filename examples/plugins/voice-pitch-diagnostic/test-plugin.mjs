import assert from "node:assert/strict";
import fs from "node:fs";
import vm from "node:vm";

const root = new URL(".", import.meta.url);
const source = fs.readFileSync(new URL("main.js", root), "utf8");
const sandbox = { globalThis: {} };
vm.runInNewContext(source, sandbox);
const plugin = sandbox.globalThis.MichaelPlugin;
assert.equal(typeof plugin.onCommand, "function");

const result = plugin.onCommand({
  context: { settings: { "pitch.semitones": 12, "speech.rate": 0.95 } }
});
assert.equal(result.diagnostic.evidence.pitchSetting.value, 12);
assert.equal(result.diagnostic.evidence.rateSetting.value, 0.95);
assert.equal(result.diagnostic.acousticMeasurement, "not_available_in_host_api");
assert.match(result.message, /PCM/);
assert.match(result.message, /\+۱۲/);

const missing = plugin.onCommand({ context: { settings: {} } });
assert.equal(missing.diagnostic.evidence.pitchSetting.available, false);
assert.equal(missing.diagnostic.acousticMeasurement, "not_available_in_host_api");
console.log("voice-pitch-diagnostic tests passed");
