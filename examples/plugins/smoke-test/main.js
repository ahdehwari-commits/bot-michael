/*
 * Michael Plugin Smoke Test 1.0.0
 * No network, filesystem, hardware, microphone, camera or TTS access.
 * This plugin is intentionally small: it validates install, JS runtime,
 * command dispatch, response delivery, enable/disable and uninstall.
 */
(() => {
  let counter = 0;

  function response(message, extra = {}) {
    return { message, plugin: "smoketest", ...extra };
  }

  globalThis.MichaelPlugin = Object.freeze({
    onCommand(input) {
      if (!input || typeof input.commandId !== "string") {
        return response("درخواست فرمان معتبر نیست.", { ok: false });
      }

      switch (input.commandId) {
        case "test.hello":
          return response(
            "سلام! افزونه آزمایشی مایکل با موفقیت اجرا شد. موتور JavaScript و مسیر فرمان فعال هستند.",
            { ok: true, test: "command-dispatch" }
          );

        case "test.counter":
          counter += 1;
          return response(
            "شمارنده افزونه اجرا شد. تعداد اجرا از زمان بارگذاری: " + counter,
            { ok: true, count: counter, test: "plugin-state" }
          );

        case "test.echo": {
          const source = input.context && typeof input.context.source === "string"
            ? input.context.source
            : "unknown";
          return response(
            "پاسخ افزونه دریافت شد. منبع فراخوانی: " + source + ". ارتباط هسته و افزونه برقرار است.",
            { ok: true, source, test: "response-roundtrip" }
          );
        }

        default:
          return response("این فرمان در افزونه آزمایشی تعریف نشده است.", { ok: false });
      }
    }
  });
})();
