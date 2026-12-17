/*
 * Balochi Brain: the human is the teacher; Michael is the learner.
 * The plugin asks focused prompts, records the teacher's answer, repeats it
 * for confirmation, and only then stores the pair in local plugin state.
 * It is a workflow/knowledge layer, not an LLM or an ASR/TTS model.
 */
const MAX_ENTRIES = 24;
const MAX_TEXT = 220;
const QUESTIONS = [
  { persian:"آب", prompt:"برای واژه «آب» در بلوچی مکرانی چه می‌گویی؟" },
  { persian:"نان", prompt:"برای واژه «نان» در بلوچی مکرانی چه می‌گویی؟" },
  { persian:"خانه", prompt:"برای واژه «خانه» در بلوچی مکرانی چه می‌گویی؟" },
  { persian:"بیا", prompt:"در بلوچی مکرانی برای فرمان «بیا» چه می‌گویی؟" },
  { persian:"من خوب هستم", prompt:"جمله «من خوب هستم» را در بلوچی مکرانی چگونه می‌گویی؟" },
  { persian:"حالت چطور است؟", prompt:"در گفت‌وگوی روزمره مکرانی، «حالت چطور است؟» را چگونه می‌پرسی؟" }
];
const clean = (v, max=MAX_TEXT) => String(v ?? "").trim().slice(0,max);
const normalize = v => clean(v).toLocaleLowerCase("fa-IR")
  .replace(/[\u064B-\u065F\u0670]/g,"").replace(/[ي]/g,"ی").replace(/[ك]/g,"ک")
  .replace(/[؟?!،,.؛:]/g," ").replace(/\s+/g," ").trim();
function initialState() {
  return {kind:"balochi-brain",version:2,active:true,dialect:"مکرانی",script:"عربی-فارسی",knowledge:[],questionIndex:0,pending:null,turns:0};
}
function validState(value) {
  if (!value || value.kind !== "balochi-brain") return initialState();
  return {...initialState(),...value,knowledge:Array.isArray(value.knowledge)?value.knowledge.filter(x=>x&&typeof x==="object").slice(-MAX_ENTRIES):[]};
}
function askNext(state) {
  const q = QUESTIONS[state.questionIndex % QUESTIONS.length];
  state.pending = {persian:q.persian,kind:"teacher-answer"};
  return {message:q.prompt+"\nپاسخت را به بلوچی مکرانی بنویس یا بگو «رد شو» تا سؤال بعدی را بپرسم.",conversation:{active:true,state}};
}
function start() {
  const state=initialState();
  return {message:"جلسه یادگیری بلوچی مکرانی آغاز شد. تو آموزگار هستی و من یادگیرنده‌ام. من سؤال می‌پرسم؛ تو به بلوچی جواب می‌دهی؛ سپس پاسخ را برای تأییدت بازگو می‌کنم. تا وقتی تأیید نکنی، چیزی ذخیره نمی‌شود.\n\n"+QUESTIONS[0].prompt,conversation:{active:true,state:{...state,pending:{persian:QUESTIONS[0].persian,kind:"teacher-answer"}}}};
}
function status(state) {
  return {message:"وضعیت مغز بلوچی: افزونه فعال؛ گویش "+state.dialect+"؛ دانش تأییدشده در وضعیت محلی این افزونه: "+state.knowledge.length+" نمونه؛ موتور مولد مستقل و مدل‌های صوتی هنوز به میزبان متصل نشده‌اند. هیچ API ابری جایگزین نمی‌شود.",conversation:{active:true,state}};
}
function handleMessage(input) {
  const state=validState(input&&input.state), raw=clean(input&&input.message,160), text=normalize(raw);
  state.turns++;
  if (/^(پایان بلوچی|خروج از حالت بلوچی|برگرد به فارسی)$/.test(text)) return {message:"جلسه بلوچی پایان یافت؛ گفت‌وگوی عادی مایکل ادامه دارد.",conversation:{active:false}};
  if (/^(وضعیت مغز بلوچی|وضعیت افزونه|مدل بلوچی نصب است|چند واژه از من یاد گرفتی)$/.test(text)) return status(state);
  if (/^(رد شو|بعدی|سؤال بعدی|سوال بعدی)$/.test(text)) { state.pending=null; state.questionIndex++; return askNext(state); }
  if (state.pending && state.pending.kind==="confirm") {
    if (/^(تأیید|تایید|درسته|درست است|ثبت کن|بله)$/.test(text)) {
      if (state.knowledge.length>=MAX_ENTRIES) return {message:"ظرفیت دانش محلی این نشست پر شده است؛ مورد تازه ذخیره نشد.",conversation:{active:true,state}};
      const item=state.pending.item;
      const exists=state.knowledge.some(x=>normalize(x.persian)===normalize(item.persian)&&normalize(x.balochi)===normalize(item.balochi));
      if (!exists) state.knowledge.push({...item,confirmedByTeacher:true});
      state.pending=null; state.questionIndex++;
      const next=askNext(state);
      next.message=(exists?"این نمونه قبلاً ثبت شده بود.":"تأیید شد و در دانش محلی افزونه ثبت شد.")+"\n\n"+next.message;
      return next;
    }
    if (/^(لغو|نه|اشتباهه|اشتباه است|اصلاح)$/.test(text)) {
      state.pending=null;
      return {message:"ثبت انجام نشد. پاسخ دیگری بده یا بگو «سؤال بعدی». "+QUESTIONS[state.questionIndex%QUESTIONS.length].prompt,conversation:{active:true,state:{...state,pending:{persian:QUESTIONS[state.questionIndex%QUESTIONS.length].persian,kind:"teacher-answer"}}}};
    }
    return {message:"آیا این پاسخ درست است؟ برای ذخیره «تأیید» و برای رد آن «لغو» را بگو.",conversation:{active:true,state}};
  }
  if (state.pending && state.pending.kind==="teacher-answer") {
    if (!raw) return {message:"پاسخ بلوچی را بنویس؛ یا بگو «رد شو».",conversation:{active:true,state}};
    const item={persian:state.pending.persian,balochi:raw,dialect:state.dialect,script:state.script};
    state.pending={kind:"confirm",item};
    return {message:"پاسخت را این‌طور فهمیدم:\nمعنی فارسی: "+item.persian+"\nبلوچی "+state.dialect+": "+item.balochi+"\n\nدرست فهمیدم؟ فقط پس از تأیید تو ذخیره می‌کنم.",conversation:{active:true,state}};
  }
  const query=normalize(raw);
  const matches=state.knowledge.filter(x=>normalize(x.persian).includes(query)||normalize(x.balochi).includes(query)).slice(0,5);
  if (matches.length) return {message:"از نمونه‌های تأییدشده آموزگار این‌ها را به یاد دارم:\n"+matches.map(x=>x.persian+" = "+x.balochi).join("\n"),conversation:{active:true,state}};
  if (/^(از من بپرس|شروع یادگیری|یادگیری را شروع کن)$/.test(text)) return askNext(state);
  return {message:"من هنوز پاسخ مطمئنی برای این مورد ندارم. اگر می‌خواهی از تو یاد بگیرم، بگو «از من بپرس» تا سؤال بعدی را مطرح کنم. من آموزگار تو نیستم؛ تو آموزگار منی.",conversation:{active:true,state}};
}
function onCommand(input) {
  const id=input&&input.commandId;
  if (id==="balochi.brain.start") return start();
  if (id==="balochi.brain.status") return status(initialState());
  return {message:"فرمان مغز بلوچی شناخته نشد."};
}
function onConversationMessage(input) { return handleMessage(input||{}); }
function onUpgrade(input) {
  const old=input&&input.conversationState;
  return {settings:{},conversationState:old&&old.kind==="balochi-brain"?validState(old):null};
}
globalThis.MichaelPlugin=Object.freeze({onCommand,onConversationMessage,onUpgrade});
