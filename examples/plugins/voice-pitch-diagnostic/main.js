/* Michael voice pitch diagnostic for the existing API 1.2 host.
 * The plugin can prove its own command was dispatched. It cannot inspect
 * Ganji's native service state or capture speaker PCM on this host API.
 */
(function () {
  "use strict";

  globalThis.MichaelPlugin = Object.freeze({
    onCommand(input) {
      const context = input && input.context ? input.context : {};
      const hostReport = typeof context.voiceDiagnostic === "string"
        ? context.voiceDiagnostic
        : "هنوز گزارش پردازش PCM از میزبان دریافت نشده است.";
      return {
        message: [
          "افزونهٔ سنجش اجرا شد؛ فرمان افزونه به میزبان رسید.",
          "",
          "گزارش واقعی آخرین پردازش صدای محلی:",
          hostReport,
          "",
          "نتیجهٔ بررسی امکانات نسخهٔ فعلی مایکل:",
          "• اجرای خود فرمان افزونه: تأیید شد.",
          "• خواندن مقدار زندهٔ pitch از سرویس Ganji: در API افزونه ارائه نشده است.",
          "• تأیید اجرای MichaelPitchShifter روی صدای تولیدشده: در API افزونه ارائه نشده است.",
          "• دریافت PCM خروجی یا ضبط loopback بلندگو برای سنجش فرکانس: در API افزونه ارائه نشده است.",
          "",
          "آزمون شنیداری کنترل‌شده:",
          "یک جملهٔ ثابت را با صدای Ganji و سرعت ۰٫۹۵ در سه حالت ۰، +۱۲ و -۱۲ نیم‌پرده پخش کن:",
          "«امروز مایکل صدای خود را برای آزمایش زیر و بمی پخش می‌کند.»",
          "",
          "اگر سرعت تغییر می‌کند اما صدای +۱۲ و -۱۲ تفاوت محسوسی با حالت صفر ندارد، مسیر تنظیمات یا پردازش صوت باید در میزبان بررسی شود. اگر موتور فعال Ganji نیست، نتیجه را به Ganji نسبت نده.",
          "",
          "این گزارش عمداً فرکانس ساختگی نمایش نمی‌دهد. برای اندازه‌گیری عددی، میزبان باید نتیجهٔ پردازش یا نمونهٔ PCM را از سرویس بومی به افزونه تحویل دهد؛ افزونهٔ JavaScript به‌تنهایی نمی‌تواند این دسترسی را به نسخهٔ نصب‌شده اضافه کند."
        ].join("\n"),
        diagnostic: {
          plugin: "org.michael.plugins.voice-pitch-diagnostic",
          apiVersion: "1.2.0",
          pluginCommandDispatch: "confirmed",
          ganjiServiceTelemetry: "not_exposed",
          pitchShifterExecutionTelemetry: "not_exposed",
          outputPcm: "not_exposed",
          acousticMeasurement: "not_available_in_host_api",
          status: "host_api_limit_identified"
        }
      };
    },
    onTick() { return null; },
    onContext() { return null; }
  });
})();
