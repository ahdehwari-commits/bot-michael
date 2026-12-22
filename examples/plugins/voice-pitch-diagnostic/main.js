/* Michael voice pitch diagnostic.
 * This plugin deliberately reports only evidence available to API 1.2.
 * It never invents PCM measurements or claims that audio was captured.
 */
(function () {
  "use strict";

  const clampPitch = (value) =>
    Number.isInteger(value) && value >= -12 && value <= 12;

  const clampRate = (value) =>
    typeof value === "number" && Number.isFinite(value) &&
    value >= 0.70 && value <= 1.30;

  function readEvidence(input) {
    const settings = input && input.context && input.context.settings &&
      typeof input.context.settings === "object"
      ? input.context.settings : {};
    const pitch = settings["pitch.semitones"];
    const rate = settings["speech.rate"];
    return {
      pitchSetting: clampPitch(pitch)
        ? { available: true, value: pitch }
        : { available: false, reason: "تنظیم pitch.semitones در زمینهٔ فرمان موجود نیست." },
      rateSetting: clampRate(rate)
        ? { available: true, value: rate }
        : { available: false, reason: "تنظیم speech.rate در زمینهٔ فرمان موجود نیست." }
    };
  }

  globalThis.MichaelPlugin = Object.freeze({
    onCommand(input) {
      const evidence = readEvidence(input || {});
      const lines = [
        "آزمایش عیب‌یابی زیر و بمی گنجی آغاز شد.",
        "",
        "۱) وضعیت داده‌ای که افزونه واقعاً دریافت کرده:"
      ];
      if (evidence.pitchSetting.available) {
        lines.push("مقدار تنظیم زیر و بمی افزونه: " + evidence.pitchSetting.value + " نیم‌پرده.");
      } else {
        lines.push(evidence.pitchSetting.reason);
      }
      if (evidence.rateSetting.available) {
        lines.push("مقدار سرعت گفتار افزونه: " + evidence.rateSetting.value + ".");
      } else {
        lines.push(evidence.rateSetting.reason);
      }
      lines.push(
        "",
        "۲) آزمون شنیداری کنترل‌شده:",
        "یک جملهٔ ثابت را با صدای Ganji در حالت ۰، سپس +۱۲، سپس -۱۲ نیم‌پرده پخش کن؛ سرعت را در هر سه اجرا روی ۰٫۹۵ ثابت نگه دار.",
        "جملهٔ آزمون: «امروز مایکل صدای خود را برای آزمایش زیر و بمی پخش می‌کند.»",
        "",
        "۳) نتیجه را فقط بر اساس تفاوت واقعی صدای شنیده‌شده ثبت کن:",
        "اگر سرعت تغییر می‌کند ولی زیر و بمی در +۱۲ و -۱۲ یکسان است، مسیر تنظیمات احتمالاً ثبت می‌شود اما خروجی شنیداری تغییر نکرده است.",
        "اگر صدای موتور غیر از Ganji باشد، این آزمایش برای گنجی معتبر نیست؛ ابتدا موتور فعال را تأیید کن.",
        "",
        "محدودیت اندازه‌گیری: API افزونهٔ فعلی به PCM خروجی یا ضبط loopback بلندگوی دستگاه دسترسی نمی‌دهد؛ بنابراین این افزونه فرکانس صدای واقعی را جعل یا ادعا نمی‌کند. برای اندازه‌گیری عددی فرکانس، میزبان باید نمونهٔ صوتی قبل و بعد از پردازش را به افزونه ارائه کند."
      );
      return {
        message: lines.join("\n"),
        diagnostic: {
          plugin: "org.michael.plugins.voice-pitch-diagnostic",
          apiVersion: "1.2.0",
          evidence: evidence,
          acousticMeasurement: "not_available_in_host_api",
          status: "guided_test_ready"
        }
      };
    },
    onTick() { return null; },
    onContext() { return null; }
  });
})();
