const assert = require('node:assert/strict');
require('../main.js');
const plugin = globalThis.MichaelPlugin;
const start = plugin.onCommand({commandId: 'balochi.lesson.start'});
const word = plugin.onConversationMessage({state: start.conversation.state, message: 'testword'});
const meaning = plugin.onConversationMessage({state: word.conversation.state, message: 'معنی آزمایشی'});
const draft = plugin.onConversationMessage({state: meaning.conversation.state, message: 'رد'});
assert.equal(draft.conversation.state.stage, 'approval');
assert.equal(draft.storageRequests, undefined);
const saved = plugin.onConversationMessage({state: draft.conversation.state, message: 'تأیید'});
assert.equal(saved.storageRequests[0].record.word, 'testword');
const review = plugin.onCommand({commandId: 'balochi.lesson.review', approvedKnowledge: [
  {word: 'testword', meaning: 'معنی آزمایشی', status: 'approved', variant: 'مکرانی'}
]});
const result = plugin.onConversationMessage({state: review.conversation.state, message: 'معنی آزمایشی'});
assert.equal(result.conversation.active, false);
assert.match(result.message, /1 از 1/);
console.log('Balochi lesson and review smoke test passed');
