/*
 * Offline policy companion plugin.
 * The host is responsible for enforcing network policy. This plugin never
 * attempts network access and never treats a UI toggle as a security boundary.
 */
function stateOf(input) {
  const s = input && input.state;
  return s && s.kind === "michael-offline" ? s : { kind:"michael-offline", version:1 };
}
function onCommand(input) {
  const id = input && input.commandId;
  const state = stateOf(input);
  if (id === "offline.status") return {
    message:"افزونه سیاست آفلاین فعال است. قفل واقعی درخواست گفت‌وگوی ابری باید در میزبان اعمال شود؛ وضعیت تنظیم «قفل سراسری درخواست‌های ابری» را در تنظیمات افزونه بررسی کن.",
    conversation:{ active:true, state }
  };
  return {
    message:"حالت آفلاین مایکل: هیچ درخواست شبکه‌ای از خود این افزونه ارسال نمی‌شود. برای تأیید قفل در مسیر اصلی هوش مصنوعی، تنظیم سراسری آفلاین را روشن نگه دار.",
    conversation:{ active:true, state }
  };
}
function onConversationMessage(input) {
  const state = stateOf(input);
  const text = String(input && input.message || "").trim();
  if (/^(وضعیت|بررسی|آفلاین)$/.test(text)) return onCommand({commandId:"offline.status",state});
  return {
    message:"سیاست این افزونه آفلاین‌محور است: هیچ fallback ابری یا دانلود خودکار مجاز نیست. فرمان «وضعیت آفلاین» گزارش افزونه را نشان می‌دهد.",
    conversation:{ active:true, state }
  };
}
globalThis.MichaelPlugin = Object.freeze({ onCommand, onConversationMessage });
