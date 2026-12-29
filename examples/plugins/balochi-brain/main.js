(function () {
"use strict";
function clean(v){return String(v==null?"":v).trim().slice(0,1200);}
function reply(message,state,active){return {message:message,conversation:{active:active!==false,state:state||{}}};}
function onCommand(input){
if(clean(input&&input.commandId)==="balochi.lesson.review"){
const rows=input&&Array.isArray(input.approvedKnowledge)?input.approvedKnowledge:(input&&input.context&&Array.isArray(input.context.approvedKnowledge)?input.context.approvedKnowledge:[]);
const items=rows.filter(x=>x&&x.status==="approved"&&x.variant==="مکرانی"&&typeof x.word==="string"&&typeof x.meaning==="string").slice(0,5).map(x=>({word:clean(x.word),meaning:clean(x.meaning)}));
if(!items.length)return reply("هنوز واژه تأییدشده‌ای برای مرور ندارم. ابتدا «شروع آموزش بلوچی» را بگو.",{},false);
return reply("مرور واژگان: معنی «"+items[0].word+"» چیست؟",{workflow:"review",items:items,index:0,correct:0});
}
if(clean(input&&input.commandId)!=="balochi.lesson.start")return null;
return reply("درس بلوچی مکرانی را شروع می‌کنیم. تو آموزگار هستی و من زبان‌آموزم. ابتدا فقط یک واژه یا عبارت بلوچی را بنویس؛ سپس معنی و تلفظ را جداگانه می‌پرسم. تا تأیید تو هیچ موردی را دانش قطعی ثبت نمی‌کنم.",{workflow:"teacher_entry",stage:"collect_entry",dialect:"makrani"});
}
function onConversationMessage(input){
const s=input&&input.state&&typeof input.state==="object"?input.state:{};
if(s.workflow==="review"){
const answer=clean(input&&input.message);
if(answer==="لغو"||answer.toLowerCase()==="cancel")return reply("مرور لغو شد.",{},false);
const items=Array.isArray(s.items)?s.items:[];
const i=Number.isInteger(s.index)?s.index:0;
if(i<0||i>=items.length||!items[i])return reply("جلسه مرور معتبر نیست.",{},false);
const normalize=x=>clean(x).replace(/ي/g,"ی").replace(/ك/g,"ک").replace(/\s+/g," ").toLowerCase();
const ok=normalize(answer)===normalize(items[i].meaning);
const score=(Number.isInteger(s.correct)?s.correct:0)+(ok?1:0);
const feedback=ok?"درست است.":"پاسخ ثبت‌شده آموزگار: "+clean(items[i].meaning);
if(i+1>=items.length)return reply(feedback+"\nمرور تمام شد. امتیاز: "+score+" از "+items.length,{},false);
return reply(feedback+"\nمعنی «"+clean(items[i+1].word)+"» چیست؟",{workflow:"review",items:items,index:i+1,correct:score});
}
if(s.workflow!=="teacher_entry")return null;
const m=clean(input&&input.message);
if(!m)return reply("لطفاً پاسخ متنی بفرست.",s);
if(m==="لغو"||m.toLowerCase()==="cancel")return reply("جلسه لغو شد؛ چیزی ثبت نشد.",{},false);
if(s.stage==="collect_entry")return reply("واژه دریافت شد. حالا فقط معنی فارسی آن را بنویس.",{workflow:"teacher_entry",stage:"collect_meaning",dialect:"makrani",candidate:m});
if(s.stage==="collect_meaning")return reply("تلفظ این واژه را با خط فارسی یا لاتین بنویس؛ اگر فعلاً تلفظی ثبت نمی‌کنی «رد» بنویس.",{workflow:"teacher_entry",stage:"collect_pronunciation",dialect:"makrani",candidate:clean(s.candidate),teacherMeaning:m});
if(s.stage==="collect_pronunciation"){
const pronunciation=(m==="رد"||m.toLowerCase()==="skip")?"":m;
return reply("پیش‌نویس برای بررسی تو:\nبلوچی: "+clean(s.candidate)+"\nمعنی فارسی: "+clean(s.teacherMeaning)+"\nتلفظ: "+(pronunciation||"ثبت نشده")+"\nبرای ثبت تأییدشده «تأیید» یا برای اصلاح «اصلاح» بنویس.",{workflow:"teacher_entry",stage:"approval",dialect:"makrani",candidate:clean(s.candidate),teacherNote:clean(s.teacherMeaning),pronunciation:clean(pronunciation)});
}
if(s.stage==="approval"&&m==="تأیید")return {message:"مورد با تأیید آموزگار به پایگاه دانش محلی افزوده شد. مورد بعدی را بفرست.",storageRequests:[{operation:"upsert",collection:"balochi-knowledge",record:{word:clean(s.candidate),meaning:clean(s.teacherNote),pronunciation:clean(s.pronunciation),variant:"مکرانی"}}],conversation:{active:true,state:{workflow:"teacher_entry",stage:"collect_entry",dialect:"makrani"}}};
if(s.stage==="approval"&&m==="اصلاح")return reply("واژه را دوباره وارد کن؛ سپس معنی و تلفظ را می‌پرسم.",{workflow:"teacher_entry",stage:"collect_entry",dialect:"makrani"});
return reply("برای ادامه «تأیید» یا «اصلاح» بنویس.",s);
}
function onContext(input){
const m=clean(input&&input.message).toLowerCase();
const rows=input&&Array.isArray(input.approvedKnowledge)?input.approvedKnowledge:(input&&input.context&&Array.isArray(input.context.approvedKnowledge)?input.context.approvedKnowledge:[]);
const topicMatch=["بلوچی","بلوچی مکرانی","balochi","makrani","مکرانی"].some(x=>m.indexOf(x)>=0);
const wordMatch=rows.some(x=>x&&typeof x.word==="string"&&x.word.trim().length>=2&&m.indexOf(x.word.trim().toLowerCase())>=0);
if(!topicMatch&&!wordMatch)return null;
const approved=rows.filter(x=>x&&x.status==="approved"&&x.variant==="مکرانی"&&typeof x.word==="string"&&typeof x.meaning==="string").slice(0,40);
const learned=approved.length?"\nواژگان تأییدشده آموزگار:\n"+approved.map(x=>"- "+clean(x.word)+" = "+clean(x.meaning)+(x.pronunciation?" ("+clean(x.pronunciation)+")":"")).join("\n"):"\nهنوز واژه تأییدشده‌ای در پایگاه محلی موجود نیست.";
return {context:"کاربر آموزگار بلوچی و مایکل زبان‌آموز است. فقط گونه مکرانی هدف است. واژه، معنی یا تلفظ تأییدنشده را حقیقت معرفی نکن. اگر داده تأییدشده در دسترس نیست از آموزگار سؤال کن و گونه‌های دیگر را به مکرانی تعمیم نده."+learned};
}
globalThis.MichaelPlugin=Object.freeze({onCommand:onCommand,onConversationMessage:onConversationMessage,onContext:onContext});
}());