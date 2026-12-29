const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const context = vm.createContext({});
vm.runInContext(fs.readFileSync(path.join(__dirname, '../adapters/model_adapter.js'), 'utf8'), context);
const adapter = context.MichaelModelAdapter;
const request = (prompt, options) => adapter.prepare({modelId: 'local-test', prompt, options});
for (const task of ['dialogue', 'vocabulary', 'grammar', 'translation', 'review']) {
  const result = request('[task:' + task + '] hello');
  assert.equal(result.modelId, 'local-test');
  assert.ok(result.prompt.includes('hello'));
  assert.ok(result.prompt.includes('مکرانی'));
  assert.equal(result.options.maxTokens, 256);
}
assert.equal(request('hello', {maxTokens: 99999, temperature: -2}).options.maxTokens, 8192);
assert.equal(request('hello', {maxTokens: 0, temperature: 9}).options.temperature, 2);
assert.throws(() => request('[task:review] '));
assert.throws(() => adapter.prepare({prompt: 'hello'}));
console.log('Balochi adapter checks passed');
