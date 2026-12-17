/*
 * Michael Model Hub plugin.
 * This plugin owns the declarative UI and orchestration only. Native model
 * execution, verified file installation and device metrics must be supplied
 * by a host capability. Never report a model as installed/running without it.
 */
const clean = (v) => String(v ?? "").trim().slice(0, 500);
function initialState() {
  return { kind:"michael-model-hub", version:1, lastCheck:null, adapter:"local-llm" };
}
function reply(message, state=initialState()) {
  return { message, conversation:{ active:true, state } };
}
function onCommand(input) {
  const id = input && input.commandId;
  const state = { ...initialState(), ...(input && input.state || {}) };
  if (id === "modelhub.test" || id === "modelhub.open") {
    return reply(
      "مرکز هوش مایکل فعال است. رابط این مرکز از خود افزونه تعریف شده؛ اما میزبان هنوز باید API بومیِ فهرست‌کردن مدل‌ها، بررسی امضا، بارگذاری موتور و اجرای استنتاج را ارائه کند. در این نسخه هیچ مدل یا موتور نصب‌شده فرض نمی‌شود و هیچ فایلی دانلود نخواهد شد.",
      state
    );
  }
  return reply("فرمان مرکز هوش شناخته نشد.", state);
}
function onConversationMessage(input) {
  const state = { ...initialState(), ...(input && input.state || {}) };
  const message = clean(input && input.message);
  if (/^(وضعیت|آزمایش|بررسی موتور|مدل‌ها)$/.test(message)) {
    return reply("نتیجه بررسی: افزونه مرکز هوش بارگذاری شده است؛ وضعیت موتور بومی از طریق API میزبان هنوز قابل دریافت نیست. مدل زبانی، ASR و TTS تا زمان گزارش میزبان «نامشخص/نصب‌نشده» محسوب می‌شوند.", state);
  }
  return reply("برای بررسی مرکز هوش بگو «وضعیت موتور». برای مدیریت مدل‌ها، ابتدا باید میزبان مایکل پل بومی مدل را ارائه کند؛ این افزونه به‌تنهایی وزن مدل یا موتور native ایجاد نمی‌کند.", state);
}
globalThis.MichaelPlugin = Object.freeze({ onCommand, onConversationMessage });
