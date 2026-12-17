import fs from "node:fs";
import vm from "node:vm";
import assert from "node:assert/strict";

const source = fs.readFileSync(new URL("./main.js", import.meta.url), "utf8");
const context = vm.createContext({});
vm.runInContext(source, context);
const plugin = context.MichaelPlugin;
const manifest = JSON.parse(fs.readFileSync(new URL("./manifest.json", import.meta.url), "utf8"));
assert.ok(manifest.permissions.includes("robot.motion.request"));
assert.ok(manifest.permissions.includes("camera.frames.read"));
assert.ok(manifest.hardware.optional.includes("camera.capture"));
assert.ok(manifest.contributions.commands.some(command => command.id === "vision.scan"));
assert.ok(manifest.hardware.optional.includes("robot.motion.request"));
assert.equal(typeof plugin.onCommand, "function");
assert.equal(typeof plugin.onConversationMessage, "function");
assert.equal(typeof plugin.onHardwareResult, "function");

const statusRequest = plugin.onCommand({ commandId: "robot.status" });
assert.equal(statusRequest.hardwareRequests.length, 2);
const statusReply = plugin.onHardwareResult({ context: { hardwareResults: [
  { capability: "bluetooth.connect", ok: true, data: { connected: true } },
  { capability: "bluetooth.connect", ok: true, data: {
    available: true, linkConnected: true, heartbeatFresh: true,
    hardwareMappingVerified: true, emergencyStopLatched: false
  }}
] } });
assert.match(statusReply.message, /BLE متصل است/);

let result = plugin.onCommand({ commandId: "match.start" });
assert.match(result.message, /مسابقه روبو فوتبال/);
assert.equal(result.conversation.active, true);

const send = message => {
  result = plugin.onConversationMessage({ message, state: result.conversation.state });
  return result;
};
result = send("بله");
assert.match(result.message, /نام تیم شما/);
for (const [answer, expected] of [
  ["شاهین", /رنگ پیراهن تیم شما/],
  ["قرمز", /رنگ شورت تیم شما/],
  ["سفید", /نام تیم حریف/],
  ["پرسپولیس", /رنگ پیراهن تیم حریف/]
]) {
  result = send(answer);
  assert.match(result.message, expected);
}
result = send("سرخ");
assert.match(result.message, /رنگ پیراهن دو تیم نباید یکسان باشد/);
assert.equal(result.conversation.state.fieldIndex, 4);
result = send("آبی");
assert.match(result.message, /رنگ شورت تیم حریف/);
result = send("مشکی");
assert.match(result.message, /مدت مسابقه/);
result = send("۹۰ دقیقه");
assert.match(result.message, /تأیید می‌کنی/);
assert.equal(result.hardwareRequests, undefined, "no hardware request before final match approval");
result = send("تأیید");
assert.equal(result.hardwareRequests.length, 2);
assert.ok(result.hardwareRequests.every(request => request.capability === "bluetooth.connect"));
assert.equal(result.conversation.state.stage, "connecting");

const safeResults = [
  { capability: "bluetooth.connect", ok: true, data: { connected: true } },
  { capability: "bluetooth.connect", ok: true, data: {
    available: true, linkConnected: true, heartbeatFresh: true,
    hardwareMappingVerified: true, emergencyStopLatched: false
  }}
];
const ready = plugin.onHardwareResult({
  context: { hardwareResults: safeResults, workflowStage: "connecting", setup: { teamName: "شاهین" } }
});
assert.equal(ready.conversation.state.stage, "ready");
assert.match(ready.message, /هیچ حرکتی خودکار/);

const blocked = plugin.onHardwareResult({
  context: { hardwareResults: safeResults.map(x => x.capability === "bluetooth.connect"
    ? { ...x, data: { ...x.data, heartbeatFresh: false } } : x),
    workflowStage: "connecting", setup: {} }
});
assert.equal(blocked.conversation.state.stage, "blocked");
assert.match(blocked.message, /موتور را فعال نکردم/);

result = plugin.onConversationMessage({
  message: "حرکت به جلو",
  state: { stage: "ready", setup: {} }
});
assert.equal(result.conversation.state.stage, "motion-confirm");
assert.equal(result.hardwareRequests, undefined);
result = plugin.onConversationMessage({
  message: "تأیید حرکت",
  state: result.conversation.state
});
assert.equal(result.hardwareRequests[0].capability, "robot.motion.request");
assert.deepEqual(JSON.parse(JSON.stringify(result.hardwareRequests[0].arguments)), { left: 18, right: 18 });

const reverse = plugin.onConversationMessage({ message: "حرکت به عقب", state: { stage: "ready", setup: {} } });
assert.equal(reverse.conversation.state.stage, "motion-confirm");
const reverseConfirmed = plugin.onConversationMessage({ message: "تأیید حرکت", state: reverse.conversation.state });
assert.deepEqual(JSON.parse(JSON.stringify(reverseConfirmed.hardwareRequests[0].arguments)), { left: -15, right: -15 });

const visionRequest = plugin.onConversationMessage({ message: "بررسی زمین", state: { stage: "ready", setup: { teamName: "شاهین" } } });
assert.equal(visionRequest.conversation.state.stage, "vision-scanning");
assert.equal(visionRequest.hardwareRequests[0].capability, "camera.capture");
assert.equal(visionRequest.hardwareRequests[0].operation, "analyzeObjects");
const visionReply = plugin.onHardwareResult({ context: {
  workflowStage: "vision-scanning", setup: { teamName: "شاهین" },
  hardwareResults: [{ capability: "camera.capture", ok: true, data: {
    analysis: "objects", count: 1, objects: [{ labels: [{ text: "ball", confidence: 0.81 }] }]
  }}]
}});
assert.equal(visionReply.conversation.state.stage, "ready");
assert.match(visionReply.message, /تشخیص اختصاصی توپ/);
assert.match(visionReply.message, /ball/);

const stop = plugin.onConversationMessage({
  message: "توقف", state: { stage: "ready", setup: {} }
});
assert.equal(stop.hardwareRequests[0].operation, "stop");
assert.deepEqual(JSON.parse(JSON.stringify(stop.hardwareRequests[0].arguments)), {});

const cancelled = plugin.onConversationMessage({
  message: "لغو", state: { stage: "ready", setup: {} }
});
assert.equal(cancelled.conversation.active, false);
console.log("PASS: main-chat match setup, Persian numbers, jersey conflict, BLE safety gate, blocked state, explicit motion confirmation and cancellation");

const simStart = plugin.onCommand({ commandId: "simulation.start", options: { durationMinutes: 1, homeName: "شاهین", awayName: "عقاب", playersPerTeam: 5 } });
assert.equal(simStart.conversation.state.stage, "simulation");
assert.equal(simStart.conversation.state.simulation.teams[0].players.length, 5);
assert.equal(simStart.conversation.state.simulation.teams[1].players.length, 5);
assert.equal(simStart.conversation.state.simulation.coordination.playersPerTeam, 5);
assert.equal(simStart.conversation.state.simulation.field.width, 100);
let simState = simStart.conversation.state;
const simStep = plugin.onConversationMessage({ message: "گام بعدی", state: simState });
simState = simStep.conversation.state;
assert.equal(simState.simulation.elapsedSeconds, 1);
assert.match(simStep.message, /نتیجه:/);
const simPause = plugin.onConversationMessage({ message: "توقف شبیه‌سازی", state: simState });
assert.equal(simPause.conversation.state.simulation.status, "paused");
const pausedStep = plugin.onConversationMessage({ message: "گام بعدی", state: simPause.conversation.state });
assert.equal(pausedStep.conversation.state.simulation.elapsedSeconds, 1);
console.log("PASS: offline match simulation, 2 teams, 6 virtual players, deterministic time-step, pause and score state");
