import fs from "node:fs";
import vm from "node:vm";
import assert from "node:assert/strict";
const source=fs.readFileSync(new URL("./main.js",import.meta.url),"utf8");
const context=vm.createContext({});
vm.runInContext(source,context);
const plugin=context.MichaelPlugin;
assert.equal(typeof plugin.onCommand,"function");
assert.equal(typeof plugin.onConversationMessage,"function");
assert.equal(typeof plugin.onHomeAction,"function");
assert.equal(typeof plugin.onSettingChanged,"function");
const settingUpdate=plugin.onSettingChanged({settingId:"training.level",value:"متوسط"});
assert.equal(settingUpdate.accepted,true);
assert.equal(settingUpdate.value,"متوسط");
assert.equal(plugin.onSettingChanged({settingId:"training.level",value:"خارجی"}).accepted,false);
assert.equal(plugin.onSettingChanged({settingId:"training.cameraConsent",value:false}).accepted,true);
assert.equal(plugin.onSettingChanged({settingId:"training.cameraConsent",value:true}).accepted,true);

const homeSummary=plugin.onHomeAction({contributionId:"training.summary",source:"footballer.training.summary",actionId:"training.summary"});
assert.match(homeSummary.message,/تمرین فوتبال/);
assert.match(homeSummary.message,/گرم‌کردن/);
assert.match(homeSummary.message,/سطح: متوسط/);
assert.equal(plugin.onHomeAction({contributionId:"unknown",source:"unknown",actionId:"unknown"}),null);
assert.equal(plugin.onHomeAction({contributionId:"training.summary",source:"footballer.training.summary",actionId:"not-declared"}),null);
const coachStart=plugin.onCommand({
  commandId:"coach.start",
  context:{settings:{"training.level":"پیشرفته"}}
});
assert.match(coachStart.message,/پیشرفته/);
const manifest=JSON.parse(fs.readFileSync(new URL("./manifest.json",import.meta.url),"utf8"));
assert.equal(manifest.contributions.home[0].components[0].type,"badge");
assert.equal(manifest.contributions.home[0].components[1].settingId,"training.level");
assert.equal(manifest.contributions.home[0].components.at(-1).actionId,"training.summary.refresh");
const matchCommand=manifest.contributions.commands.find(item=>item.id==="match.start");
assert.ok(matchCommand.phrases.includes("فوتبالیست شو"));
assert.ok(matchCommand.phrases.includes("ربات فوتبالیست شو"));
assert.ok(!matchCommand.phrases.includes("توپ رو دنبال کن"));

const expertContext=plugin.onContext({message:"برای تمرین فوتبال چه کنم؟"});assert.match(expertContext.context,/گرم‌کردن/);assert.equal(plugin.onContext({message:"سلام، حالت چطور است؟"}),null);
let result=plugin.onCommand({commandId:"match.start"});
assert.match(result.message,/منظورت/);
assert.equal(result.conversation.active,true);
const send=message=>{result=plugin.onConversationMessage({message,state:result.conversation.state});return result;};
result=send("بله");assert.match(result.message,/نام تیم/);
for(const [answer,expected] of [["شاهین",/رنگ پیراهن تیم خودت/],["قرمز",/رنگ شورت ورزشی تیم خودت/],["سفید",/نام تیم حریف/],["پرسپولیس",/رنگ پیراهن تیم حریف/]]){result=send(answer);assert.match(result.message,expected);}
result=send("سرخ");assert.match(result.message,/رنگ پیراهن دو تیم نباید یکسان باشد/);assert.equal(result.conversation.state.fieldIndex,4);
result=send("آبی");assert.match(result.message,/رنگ شورت تیم حریف/);
result=send("مشکی");assert.match(result.message,/مدت مسابقه/);
result=send("۹۰ دقیقه");assert.match(result.message,/تأیید می‌کنی/);assert.equal(result.conversation.active,true);
result=send("تأیید");assert.equal(result.conversation.active,true);assert.equal(result.hardwareRequests.length,2);
const hardwareSummary=plugin.onHardwareResult({context:{hardwareResults:[{capability:"camera.capture",ok:true,data:{objects:[]}},{capability:"sensors.gyroscope",ok:true,data:{samples:[{x:1,y:0,z:0},{x:2,y:0,z:0}]}}]}});
assert.equal(hardwareSummary.conversation.active,false);assert.match(hardwareSummary.message,/تحلیل تصویر محلی/);
let cancelled=plugin.onCommand({commandId:"match.start"});
cancelled=plugin.onConversationMessage({message:"خیر",state:cancelled.conversation.state});
assert.equal(cancelled.conversation.active,false);assert.match(cancelled.message,/مسابقه‌ای شروع نمی‌کنم/);
console.log("PASS: home contribution, match start, confirmation, six setup fields, Persian duration, final confirmation, cancellation");
