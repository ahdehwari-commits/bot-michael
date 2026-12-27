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
const person = {trackingId:1,bounds:{left:100,right:260,top:10,bottom:220}};
const camera = frames => ({ok:true,capability:'camera.capture',data:{frames}});
const telemetry = overrides => ({ok:true,capability:'bluetooth.connect',data:{
  available:true,linkConnected:true,heartbeatFresh:true,hardwareMappingVerified:true,
  emergencyStopLatched:false,motorOutputsEnabled:true,...overrides
}});
const stableFrames = [
  {imageWidth:640,people:[person]}, {imageWidth:640,people:[person]},
  {imageWidth:640,people:[person]}, {imageWidth:640,people:[person]}
];
const deliver = (stage, frames, telem = telemetry({}), commandId = 'vision.follow', timestampMs = Date.now()) =>
  plugin.onHardwareResult({context:{stage,commandId,timestampMs,hardwareResults:[camera(frames),telem]}});

test('follow-me phrase command starts a bounded camera and BLE session', () => {
  const r = plugin.onCommand({commandId:'vision.follow'});
  assert.equal(r.hardwareRequests.length,3);
  assert.equal(r.hardwareRequests[0].capability,'camera.capture');
  assert.equal(r.hardwareRequests[0].operation,'trackPeople');
  assert.equal(r.hardwareRequests[0].arguments.maxFrames,8);
  assert.equal(r.hardwareRequests[0].arguments.durationMs,1000);
  assert.equal(r.hardwareRequests[1].capability,'bluetooth.connect');
  assert.equal(r.hardwareRequests[1].operation,'connect');
  assert.equal(r.hardwareRequests[2].capability,'bluetooth.connect');
  assert.equal(r.hardwareRequests[2].operation,'telemetry');
});

test('timer ticks repeatedly request bounded camera and read-only telemetry', () => {
  plugin.onCommand({commandId:'vision.follow'});
  const tick = plugin.onTick({context:{timestampMs:Date.now()}});
  assert.equal(tick.hardwareRequests.length,2);
  assert.equal(tick.hardwareRequests[0].operation,'trackPeople');
  assert.equal(tick.hardwareRequests[1].operation,'telemetry');
  assert.equal(tick.hardwareRequests.some(x=>x.capability==='robot.motion.request'),false);
});

test('lost target starts an eight-second reacquisition deadline', () => {
  plugin.onCommand({commandId:'vision.follow'});
  const now = Date.now();
  const missing = [{imageWidth:640,people:[]},{imageWidth:640,people:[]}];
  deliver('analysis',missing,telemetry({}),'vision.follow',now);
  const expired = plugin.onTick({context:{timestampMs:now+8001}});
  assert.equal(expired.hardwareRequests,undefined);
  assert.match(expired.message,/۸ ثانیه‌ای/);
  assert.equal(plugin.onTick({context:{timestampMs:now+9000}}),null);
});

test('reacquiring the person clears the search timer', () => {
  plugin.onCommand({commandId:'vision.follow'});
  const now = Date.now();
  deliver('analysis',[{imageWidth:640,people:[]},{imageWidth:640,people:[]}],telemetry({}),'vision.follow',now);
  const reacquired = deliver('timer',stableFrames,telemetry({}),'vision.follow',now+2500);
  assert.match(reacquired.message,/دوباره در تصویر/);
  const next = plugin.onTick({context:{timestampMs:now+12000}});
  assert.equal(next.hardwareRequests.length,2);
});

test('BLE telemetry failure cancels background follow loop', () => {
  plugin.onCommand({commandId:'vision.follow'});
  const r = deliver('timer',stableFrames,telemetry({heartbeatFresh:false}));
  assert.match(r.message,/تله‌متری ایمنی/);
  assert.equal(plugin.onTick({context:{timestampMs:Date.now()+1000}}),null);
});

test('camera reacquisition continues when firmware motor outputs are locked off', () => {
  plugin.onCommand({commandId:'vision.follow'});
  const r = deliver('timer',stableFrames,telemetry({
    hardwareMappingVerified:false,motorOutputsEnabled:false
  }));
  assert.match(r.message,/دوباره در تصویر/);
  assert.notEqual(plugin.onTick({context:{timestampMs:Date.now()+1000}}),null);
});

test('BLE telemetry failure during initial follow command cancels the loop', () => {
  plugin.onCommand({commandId:'vision.follow'});
  const r = deliver('analysis',stableFrames,telemetry({heartbeatFresh:false}));
  assert.match(r.message,/تله‌متری ایمنی/);
  assert.equal(plugin.onTick({context:{timestampMs:Date.now()+1000}}),null);
});

test('camera failure during initial follow command cancels the loop', () => {
  plugin.onCommand({commandId:'vision.follow'});
  const r = plugin.onHardwareResult({context:{stage:'analysis',commandId:'vision.follow',
    hardwareResults:[{ok:false,message:'camera unavailable'}]}});
  assert.match(r.message,/camera unavailable/);
  assert.equal(plugin.onTick({context:{timestampMs:Date.now()+1000}}),null);
});

test('explicit stop-follow command cancels the loop immediately', () => {
  plugin.onCommand({commandId:'vision.follow'});
  const r = plugin.onCommand({commandId:'vision.follow.stop'});
  assert.match(r.message,/متوقف شد/);
  assert.equal(plugin.onTick({context:{timestampMs:Date.now()+1000}}),null);
});

test('unstable one-frame target is rejected', () => {
  plugin.onCommand({commandId:'vision.follow'});
  const msg = deliver('analysis',[
    {imageWidth:640,people:[person]},{imageWidth:640,people:[]},
    {imageWidth:640,people:[]},{imageWidth:640,people:[]}
  ]).message;
  assert.match(msg,/ردیابی پایدار/);
});

test('invalid boxes are rejected', () => {
  plugin.onCommand({commandId:'vision.beside'});
  const invalid = {trackingId:2,bounds:{left:90,right:10,top:5,bottom:1}};
  const msg = deliver('analysis',[
    {imageWidth:640,people:[invalid]},{imageWidth:640,people:[invalid]}
  ],telemetry({}),'vision.beside').message;
  assert.match(msg,/ردیابی پایدار/);
});

test('valid telemetry and target still do not issue drive commands without ranging', () => {
  plugin.onCommand({commandId:'vision.beside'});
  const msg = deliver('analysis',stableFrames).message;
  assert.match(msg,/ارتباط BLE و وضعیت توقف اضطراری بررسی شد/);
  assert.match(msg,/حرکت هنوز قفل است/);
});

test('ordinary people scan does not require BLE', () => {
  const r = plugin.onCommand({commandId:'vision.people'});
  assert.equal(r.hardwareRequests.length,1);
  assert.equal(r.hardwareRequests[0].capability,'camera.capture');
});

test('no hardware frames never result in a motion request', () => {
  plugin.onCommand({commandId:'vision.follow'});
  const msg = deliver('analysis',[],telemetry({})).message;
  assert.match(msg,/هیچ فریم/);
});

test('no plugin path emits a drive or arm hardware request', () => {
  plugin.onCommand({commandId:'vision.follow'});
  const tick = plugin.onTick({context:{timestampMs:Date.now()}});
  assert.equal(tick.hardwareRequests.some(x=>x.capability==='robot.motion.request'),false);
  assert.equal(plugin.onCommand({commandId:'vision.follow.stop'}).hardwareRequests,undefined);
});
