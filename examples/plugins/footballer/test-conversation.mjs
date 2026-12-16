import fs from "node:fs";
import vm from "node:vm";
import assert from "node:assert/strict";

const source = fs.readFileSync(new URL("./main.js", import.meta.url), "utf8");
const context = vm.createContext({});
vm.runInContext(source, context);
const plugin = context.MichaelPlugin;
assert.equal(typeof plugin.onCommand, "function");
assert.equal(typeof plugin.onConversationMessage, "function");

let result = plugin.onCommand({ commandId: "match.start" });
assert.match(result.message, /منظورت/);
assert.equal(result.conversation.active, true);

const send = message => {
  result = plugin.onConversationMessage({ message, state: result.conversation.state });
  return result;
};
result = send("بله");
assert.match(result.message, /نام تیم/);
for (const [answer, expected] of [
  ["شاهین", /رنگ پیراهن تیم خودت/],
  ["قرمز", /رنگ شورت ورزشی تیم خودت/],
  ["سفید", /نام تیم حریف/],
  ["پرسپولیس", /رنگ پیراهن تیم حریف/],
  ["آبی", /رنگ شورت تیم حریف/],
  ["مشکی", /مدت مسابقه/]
]) {
  result = send(answer);
  assert.match(result.message, expected);
}
result = send("۹۰ دقیقه");
assert.match(result.message, /تأیید می‌کنی/);
assert.equal(result.conversation.active, true);
result = send("تأیید");
assert.equal(result.conversation.active, false);
assert.match(result.message, /هنوز در این افزونه پیاده‌سازی نشده/);

let cancelled = plugin.onCommand({ commandId: "match.start" });
cancelled = plugin.onConversationMessage({ message: "خیر", state: cancelled.conversation.state });
assert.equal(cancelled.conversation.active, false);
assert.match(cancelled.message, /مسابقه‌ای شروع نمی‌کنم/);

console.log("PASS: match start, confirmation, six setup fields, Persian duration, final confirmation, cancellation");
