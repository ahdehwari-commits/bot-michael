// Run: node --test examples/plugins/live-vision/tests/vision.test.cjs
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const source = fs.readFileSync(path.join(__dirname, '..', 'main.js'), 'utf8');
const sandbox = {};
vm.runInNewContext(source, sandbox);
const plugin = sandbox.MichaelPlugin;
const person = {trackingId:1,bounds:{left:10,right:100,top:10,bottom:200}};
const camera = frames => ({ok:true,capability:'camera.capture',data:{frames}});
const telemetry = overrides => ({ok:true,capability:'bluetooth.connect',data:{
  available:true,linkConnected:true,heartbeatFresh:true,hardwareMappingVerified:true,
  emergencyStopLatched:false,motorOutputsEnabled:true,...overrides
}});
const result = (commandId, frames, telem = telemetry({})) => plugin.onHardwareResult({
  context: { commandId, hardwareResults: [camera(frames), telem] }
}).message;
test('follow requests camera and read-only BLE telemetry, never motor control', () => {
  const r = plugin.onCommand({commandId:'vision.follow'});
  assert.equal(r.hardwareRequests.length, 2);
  assert.equal(r.hardwareRequests[0].capability, 'camera.capture');
  assert.equal(r.hardwareRequests[0].operation, 'trackPeople');
  assert.equal(r.hardwareRequests[1].capability, 'bluetooth.connect');
  assert.equal(r.hardwareRequests[1].operation, 'telemetry');
  assert.equal(r.hardwareRequests.some(x => x.capability === 'robot.motion.request'), false);
});
test('ordinary people scan does not require BLE', () => {
  const r = plugin.onCommand({commandId:'vision.people'});
  assert.equal(r.hardwareRequests.length, 1);
  assert.equal(r.hardwareRequests[0].capability, 'camera.capture');
});
test('missing frames do not trigger movement', () => {
  assert.match(result('vision.follow', []), /هیچ فریم/);
});
test('missing BLE telemetry fails closed', () => {
  const msg = result('vision.follow', [{imageWidth:640,people:[person]},{imageWidth:640,people:[person]}],
    {ok:false,error:'not_connected'});
  assert.match(msg, /تله‌متری ایمنی BLE دریافت نشد/);
});
test('stale heartbeat fails closed', () => {
  const msg = result('vision.follow', [{imageWidth:640,people:[person]},{imageWidth:640,people:[person]}],
    telemetry({heartbeatFresh:false}));
  assert.match(msg, /پیش‌بررسی کنترلر ناموفق/);
});
test('latched emergency stop fails closed', () => {
  const msg = result('vision.beside', [{imageWidth:640,people:[person]},{imageWidth:640,people:[person]}],
    telemetry({emergencyStopLatched:true}));
  assert.match(msg, /پیش‌بررسی کنترلر ناموفق/);
});
test('unstable one-frame target is rejected', () => {
  const msg = result('vision.follow', [
    {imageWidth:640,people:[person]}, {imageWidth:640,people:[]},
    {imageWidth:640,people:[]}, {imageWidth:640,people:[]}
  ]);
  assert.match(msg, /ردیابی پایدار فرد تأیید نشد/);
});
test('invalid boxes are rejected', () => {
  const invalid = {trackingId:2,bounds:{left:90,right:10,top:5,bottom:1}};
  const msg = result('vision.beside', [
    {imageWidth:640,people:[invalid]}, {imageWidth:640,people:[invalid]}
  ]);
  assert.match(msg, /ردیابی پایدار/);
});
test('even valid telemetry and target never issue drive commands without ranging', () => {
  const msg = result('vision.beside', [
    {imageWidth:640,people:[person]}, {imageWidth:640,people:[person]}
  ]);
  assert.match(msg, /تله‌متری پایه BLE تأیید شد/);
  assert.match(msg, /فاصله و فضای امن کنار فرد اندازه‌گیری نشده/);
  assert.match(msg, /فرمان حرکتی صادر نمی‌شود/);
});
test('hardware camera failure is surfaced', () => {
  const r = plugin.onHardwareResult({context:{commandId:'vision.follow',
    hardwareResults:[{ok:false,message:'camera unavailable'}]}});
  assert.match(r.message, /camera unavailable/);
});
