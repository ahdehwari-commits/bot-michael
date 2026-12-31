const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const ctx = {};
vm.runInNewContext(fs.readFileSync(path.join(__dirname, "../adapters/model_adapter.js"), "utf8"), ctx);
const prepare = ctx.MichaelModelAdapter.prepare;
assert.throws(() => prepare(null));
assert.throws(() => prepare({modelId:"small",prompt:"  "}));
assert.throws(() => prepare({modelId:"small",prompt:"[task:grammar] "}));
for (const task of ["dialogue","vocabulary","grammar","translation","review"]) {
  const result = prepare({modelId:"small",prompt:"[task:"+task+"] sample",options:{maxTokens:9000,temperature:3}});
  assert.equal(result.modelId,"small");
  assert.equal(result.options.maxTokens,8192);
  assert.equal(result.options.temperature,2);
  assert.ok(result.prompt.includes("sample"));
  assert.ok(result.prompt.includes("مکرانی"));
}
const defaults = prepare({modelId:"small",prompt:"hello"});
assert.equal(defaults.options.maxTokens,256);
assert.equal(defaults.options.temperature,0.3);
const general = prepare({providerId:"org.michael.balochi.general",modelId:"small",prompt:"hello",options:{maxTokens:100,temperature:0.5}});
assert.equal(general.prompt,"hello");
assert.equal(general.modelId,"small");
assert.equal(general.options.maxTokens,100);
console.log("Balochi model adapter tests passed");
