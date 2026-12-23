// Run from repository root: node examples/plugins/balochi-brain/tests/task_router.test.js
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const ctx = {};
vm.runInNewContext(fs.readFileSync(path.join(__dirname, "../adapters/task_router.js"), "utf8"), ctx);
const route = ctx.MichaelBalochiRouter.route;
const base = {providerId:"local",modelId:"small",enabled:true,ready:true,local:true,tasks:["grammar"],priority:20};
assert.equal(route("grammar", []), null);
assert.equal(route("grammar", [{...base, ready:false}]), null);
assert.equal(route("grammar", [{...base, local:false}]), null);
assert.equal(route("grammar", [{...base, enabled:false}]), null);
assert.equal(route("translation", [base]), null);
assert.equal(route("grammar", [base, {...base, modelId:"preferred",priority:1}]).modelId, "preferred");
assert.equal(route("grammar", [base, {...base, modelId:"tie"}]).modelId, "small");
assert.throws(() => route("unknown", []));
assert.throws(() => route("grammar", null));
console.log("Task router tests passed");
