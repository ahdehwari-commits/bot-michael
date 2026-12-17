/*
 * Michael Offline Core 0.1.0
 * Runs as the owner of the main-chat conversation while enabled.
 * No network, filesystem, native API, cloud model, or eval access.
 * This is a deterministic local assistant shell, not a bundled LLM.
 */
const MAX_NOTES = 100;
const MAX_NOTE_CHARS = 500;
const clean = value => String(value || "").trim().slice(0, 1200);
const normalize = value => clean(value).toLocaleLowerCase("fa-IR")
  .replace(/[\u064B-\u065F\u0670]/g, "")
  .replace(/[ي]/g, "ی").replace(/[ك]/g, "ک")
  .replace(/[؟?!،,.؛:]/g, " ").replace(/\s+/g, " ").trim();

function start() {
  return {
    message: "حالت آفلاین مایکل فعال شد. از این لحظه پیام‌های عادی این نشست فقط در گوشی و توسط هسته محلی پردازش می‌شوند؛ به API یا مدل ابری فرستاده نمی‌شوند. می‌توانی سؤال‌های محلی بپرسی، یادداشت ذخیره کنی یا محاسبه انجام بدهی. برای راهنما بنویس «راهنما» و برای پایان «خروج از حالت آفلاین». توجه: این نسخه هنوز مدل زبانی مولد داخلی ندارد.",
    conversation: { active: true, state: { kind: "offline-core", version: 1, turns: 0, notes: [] } }
  };
}

function safeCalculate(text) {
  const westernDigits = String(text).replace(/[۰-۹]/g, digit => String("۰۱۲۳۴۵۶۷۸۹".indexOf(digit))).replace(/[٠-٩]/g, digit => String("٠١٢٣٤٥٦٧٨٩".indexOf(digit)));
  const match = westernDigits.match(/^\s*(?:حساب کن\s*[:：]?\s*)?(-?\d+(?:\.\d+)?)\s*([+\-*/×÷])\s*(-?\d+(?:\.\d+)?)\s*\??\s*$/);
  if (!match) return null;
  const a = Number(match[1]), op = match[2], b = Number(match[3]);
  if (!Number.isFinite(a) || !Number.isFinite(b)) return "ورودی محاسبه معتبر نیست.";
  let result;
  if (op === "+") result = a + b;
  else if (op === "-") result = a - b;
  else if (op === "*" || op === "×") result = a * b;
  else if (op === "/" || op === "÷") {
    if (b === 0) return "تقسیم بر صفر تعریف نشده است.";
    result = a / b;
  }
  return Number.isFinite(result) ? "نتیجه محاسبه محلی: " + result : "نتیجه خارج از محدوده معتبر است.";
}

function findNote(notes, query) {
  const words = normalize(query).split(" ").filter(w => w.length > 1);
  if (!words.length) return [];
  return notes.map((note, index) => ({ note, index, score: words.filter(w => normalize(note).includes(w)).length }))
    .filter(item => item.score > 0).sort((a,b) => b.score-a.score || b.index-a.index).slice(0,5);
}

function onCommand(input) {
  const id = input && input.commandId;
  if (id === "offline.mode.start") return start();
  if (id === "offline.mode.status") return {
    message: "برای اطمینان از فعال‌بودن هسته آفلاین، فرمان «مایکل آفلاین شو» را اجرا کن. وقتی نشست آفلاین فعال باشد، پیام‌های عادی در همین افزونه پاسخ می‌گیرند و به API فرستاده نمی‌شوند."
  };
  return { message: "فرمان هسته آفلاین شناخته نشد." };
}

function onConversationMessage(input) {
  const state = input && input.state && input.state.kind === "offline-core"
    ? { ...input.state, notes: Array.isArray(input.state.notes) ? input.state.notes.slice(0, MAX_NOTES) : [] }
    : null;
  if (!state) return { message: "وضعیت نشست آفلاین معتبر نیست؛ برای شروع دوباره «مایکل آفلاین شو» را بگو.", conversation: { active: false } };
  const raw = clean(input.message);
  const text = normalize(raw);
  state.turns = Math.min(1000000, (Number.isInteger(state.turns) ? state.turns : 0) + 1);

  if (/^(خروج از حالت آفلاین|حالت آفلاین را خاموش کن|پایان حالت آفلاین|برگرد به حالت عادی)$/.test(text)) {
    return { message: "نشست آفلاین پایان یافت. پیام‌های بعدی دوباره از مسیر عادی مایکل عبور می‌کنند؛ اگر نمی‌خواهی از API استفاده شود، حالت آفلاین را دوباره فعال کن.", conversation: { active: false } };
  }
  if (/^(راهنما|کمک|چه کار می کنی|چه کارهایی بلدی)$/.test(text)) {
    return { message: "راهنمای هسته آفلاین:\n۱) پرسش درباره قابلیت‌ها و وضعیت همین حالت.\n۲) ذخیره یادداشت با «یادداشت کن: متن».\n۳) جست‌وجوی یادداشت با «یادداشت‌ها» یا یک واژه از متن.\n۴) محاسبه ساده مثل «حساب کن: ۱۲ × ۸».\n۵) پایان با «خروج از حالت آفلاین».\nاین نسخه پاسخ آزاد مولد ندارد و برای پرسش خارج از دانش محلی حدس نمی‌زند.", conversation: { active: true, state } };
  }
  if (/^(سلام|درود|سلام مایکل|خوبی|حالت چطوره)$/.test(text)) {
    return { message: "سلام، من در حالت آفلاین هستم و پیام تو از این نشست به سرویس ابری فرستاده نمی‌شود. چه کاری انجام بدهم؟", conversation: { active: true, state } };
  }
  if (/^(وضعیت|وضعیت آفلاین|مایکل آفلاین هستی|آفلاین هستی)$/.test(text)) {
    return { message: "وضعیت: هسته آفلاین فعال؛ تعداد پیام‌های این نشست: " + state.turns + "؛ یادداشت‌های ذخیره‌شده: " + state.notes.length + "؛ ارتباط API از مسیر این گفت‌وگوی افزونه انجام نمی‌شود.", conversation: { active: true, state } };
  }
  const noteMatch = raw.match(/^یادداشت کن\s*[:：]\s*(.+)$/);
  if (noteMatch) {
    const note = noteMatch[1].trim().slice(0, MAX_NOTE_CHARS);
    if (!note) return { message: "متن یادداشت خالی است.", conversation: { active: true, state } };
    if (state.notes.length >= MAX_NOTES) return { message: "ظرفیت ۱۰۰ یادداشت این نسخه پر شده است.", conversation: { active: true, state } };
    state.notes.push(note);
    return { message: "یادداشت در فضای محلی افزونه ثبت شد. تعداد یادداشت‌ها: " + state.notes.length + ". این داده از گوشی خارج نمی‌شود.", conversation: { active: true, state } };
  }
  if (/^(یادداشت ها|یادداشت‌ها|فهرست یادداشت ها|فهرست یادداشت‌ها)$/.test(text)) {
    return { message: state.notes.length ? "یادداشت‌های محلی:\n" + state.notes.map((n,i)=>(i+1)+") "+n).join("\n") : "هنوز یادداشتی ثبت نشده است.", conversation: { active: true, state } };
  }
  if (text.startsWith("جستجو ")) {
    const found = findNote(state.notes, raw.slice(raw.indexOf(" ")+1));
    return { message: found.length ? "یادداشت‌های مرتبط:\n" + found.map(x=>(x.index+1)+") "+x.note).join("\n") : "در یادداشت‌های محلی مورد مرتبطی پیدا نکردم.", conversation: { active: true, state } };
  }
  const calculation = safeCalculate(raw);
  if (calculation) return { message: calculation, conversation: { active: true, state } };

  if (text.includes("آفلاین") && (text.includes("سهمیه") || text.includes("api") || text.includes("اینترنت"))) {
    return { message: "در نشست فعال هسته آفلاین، متن پیام‌ها به API ارسال نمی‌شود و از سهمیه مدل ابری استفاده نمی‌کند. این تضمین فقط برای پیام‌های متنی‌ای است که همین افزونه دریافت می‌کند؛ مسیر عمومی میکروفون و صدای گفتاری میزبان جداست و ممکن است سرویس شبکه داشته باشد.", conversation: { active: true, state } };
  }
  const found = findNote(state.notes, raw);
  if (found.length) {
    return { message: "این موارد را در یادداشت‌های محلی پیدا کردم:\n" + found.map(x=>(x.index+1)+") "+x.note).join("\n"), conversation: { active: true, state } };
  }
  return {
    message: "این سؤال را دریافت کردم، اما پاسخ قابل اتکایی در دانش محلی این نسخه ندارم. برای حفظ حالت آفلاین، آن را به هوش مصنوعی ابری نمی‌فرستم و حدس هم نمی‌زنم. می‌توانی اطلاعات لازم را با «یادداشت کن: ...» به دانش محلی اضافه کنی یا «راهنما» را بنویسی.",
    conversation: { active: true, state }
  };
}

function onUpgrade(input) {
  const old = input && input.conversationState;
  let conversationState = null;
  if (old && old.kind === "offline-core") {
    conversationState = {
      kind: "offline-core",
      version: 1,
      turns: Number.isInteger(old.turns) ? Math.max(0, old.turns) : 0,
      notes: Array.isArray(old.notes) ? old.notes.filter(x => typeof x === "string").slice(0, MAX_NOTES).map(x => x.slice(0, MAX_NOTE_CHARS)) : []
    };
  }
  return { settings: {}, conversationState };
}

globalThis.MichaelPlugin = Object.freeze({ onCommand, onConversationMessage, onUpgrade, safeCalculate });
