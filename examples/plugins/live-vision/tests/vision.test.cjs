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
const result = (commandId, frames) => plugin.onHardwareResult({
  context: { commandId, hardwareResults: [{ok:true, data:{frames}}] }
}).message;
test('follow requests person tracking only, never motor control', () => {
  const r = plugin.onCommand({commandId:'vision.follow'});
  assert.equal(r.hardwareRequests[0].capability, 'camera.capture');
  assert.equal(r.hardwareRequests[0].operation, 'trackPeople');
});
test('missing frames do not trigger movement', () => {
  assert.match(result('vision.follow', []), /هیچ فریم/);
});
test('lost target does not trigger movement', () => {
  assert.match(result('vision.beside', [{imageWidth:640, people:[]}]), /حرکت درخواست نمی‌شود/);
});
test('target persistence is reported without claiming distance', () => {
  const person = {trackingId:1,bounds:{left:10,right:100,top:10,bottom:200}};
  const msg = result('vision.follow', [
    {imageWidth:640,people:[person]}, {imageWidth:640,people:[person]}
  ]);
  assert.match(msg, /2 از 2/);
  assert.match(msg, /فاصله واقعی اندازه‌گیری نشده/);
});
test('hardware failure is surfaced', () => {
  const r = plugin.onHardwareResult({context:{hardwareResults:[{ok:false,message:'camera unavailable'}]}});
  assert.match(r.message, /camera unavailable/);
});
