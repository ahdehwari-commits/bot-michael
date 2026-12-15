/*
 * Michael Footballer Plugin 0.1.0
 * A robot player controller, NOT a coach or match-analysis assistant.
 * The current robot has differential drive and a lift-only arm.
 * This first version provides deliberate, user-triggered movement controls.
 * It does not claim autonomous ball tracking or ball kicking.
 */
(() => {
  const DRIVE = Object.freeze({
    forward: Object.freeze({ left: 15, right: 15 }),
    reverse: Object.freeze({ left: -12, right: -12 }),
    left: Object.freeze({ left: -12, right: 12 }),
    right: Object.freeze({ left: 12, right: -12 }),
    stop: Object.freeze({ left: 0, right: 0 })
  });

  function request(capability, operation, args = {}) {
    return { capability, operation, arguments: args };
  }

  function answer(message, extra = {}) {
    return { plugin: "footballer", message, ...extra };
  }

  function movement(direction, label) {
    return {
      hardwareRequests: [
        request("robot.motion.request", "drive", DRIVE[direction])
      ],
      message: "درخواست حرکت «" + label + "» به کنترلر ارسال شد. برای توقف، فرمان «فوتبالیست توقف» را بگو.",
      action: direction
    };
  }

  globalThis.MichaelPlugin = Object.freeze({
    onCommand(input) {
      if (!input || typeof input.commandId !== "string") {
        return answer("فرمان ربات فوتبالیست معتبر نیست.", { ok: false });
      }
      switch (input.commandId) {
        case "footballer.connect":
          return {
            hardwareRequests: [
              request("bluetooth.connect", "connect"),
              request("bluetooth.connect", "telemetry")
            ],
            message: "درخواست اتصال کنترلر ربات فوتبالیست ارسال شد."
          };
        case "footballer.status":
          return {
            hardwareRequests: [
              request("bluetooth.connect", "status"),
              request("bluetooth.connect", "telemetry")
            ],
            message: "در حال بررسی اتصال و وضعیت ایمنی ربات فوتبالیست."
          };
        case "footballer.forward": return movement("forward", "حرکت رو به جلو");
        case "footballer.reverse": return movement("reverse", "حرکت رو به عقب");
        case "footballer.left": return movement("left", "چرخش به چپ");
        case "footballer.right": return movement("right", "چرخش به راست");
        case "footballer.stop": return movement("stop", "توقف");
        default:
          return answer("این فرمان در افزونه ربات فوتبالیست تعریف نشده است.", { ok: false });
      }
    },

    onHardwareResult(input) {
      const results = input && input.context && input.context.hardwareResults;
      if (!Array.isArray(results) || results.length === 0) {
        return answer("میزبان نتیجه‌ای از کنترلر ربات دریافت نکرد.");
      }
      const lines = results.map(result => {
        if (!result || result.ok !== true) {
          return "عملیات انجام نشد: " +
            (result && (result.message || result.error) || "خطای نامشخص");
        }
        const data = result.data || {};
        if (result.capability === "bluetooth.connect") {
          if (data.available === true) {
            if (data.emergencyStopLatched === true) return "توقف اضطراری فعال است؛ حرکت ممنوع است.";
            if (data.hardwareMappingVerified !== true || data.heartbeatFresh !== true) {
              return "تله‌متری دریافت شد، اما نگاشت سخت‌افزار یا ضربان ارتباط تأیید نیست؛ حرکت نکن.";
            }
            return "کنترلر متصل و تله‌متری معتبر دریافت شد. توقف اضطراری فعال نیست.";
          }
          if (data.connected === true) return "کنترلر متصل است؛ هنوز تله‌متری معتبر دریافت نشده.";
          return "کنترلر ربات هنوز متصل نیست.";
        }
        if (result.capability === "robot.motion.request") {
          return data.accepted === true
            ? "فرمان حرکتی به کنترلر تحویل شد؛ پاسخ پذیرش به معنی آزمایش فیزیکی موتور نیست."
            : "کنترلر فرمان حرکت را نپذیرفت.";
        }
        return "وضعیت کنترلر: " + (data.status || "دریافت شد");
      });
      return answer(lines.join("\n"), { ok: results.every(item => item && item.ok === true) });
    }
  });
})();
