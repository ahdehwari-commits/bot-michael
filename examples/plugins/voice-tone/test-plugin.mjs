import assert from "node:assert/strict";
import fs from "node:fs";

const manifest = JSON.parse(fs.readFileSync(new URL("./manifest.json", import.meta.url), "utf8"));
assert.equal(manifest.id, "org.michael.plugins.voice-tone");
assert.equal(manifest.contributions.settings.length, 2);

const source = fs.readFileSync(new URL("./main.js", import.meta.url), "utf8");
(0, eval)(source);
const plugin = globalThis.MichaelPlugin;
assert.ok(plugin);
assert.equal(plugin.onSettingChanged({settingId:"pitch.semitones",value:7}).accepted, true);
assert.equal(plugin.onSettingChanged({settingId:"pitch.semitones",value:13}).accepted, false);
assert.equal(plugin.onSettingChanged({settingId:"pitch.semitones",value:1.5}).accepted, false);
assert.equal(plugin.onSettingChanged({settingId:"speech.rate",value:1.2}).accepted, true);
assert.equal(plugin.onSettingChanged({settingId:"speech.rate",value:1.5}).accepted, false);
assert.equal(plugin.onSettingChanged({settingId:"unknown",value:0}).accepted, false);
console.log("Voice Tone plugin settings contract passed.");
