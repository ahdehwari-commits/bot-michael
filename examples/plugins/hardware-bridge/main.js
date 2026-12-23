/*
 * Michael Hardware Bridge example plugin.
 * JavaScript has no native, BLE, filesystem or unrestricted network access.
 * It emits declarative hardware requests for the trusted Android host.
 */
function hardwareRequest(capability, operation, argumentsValue = {}) {
  return { capability, operation, arguments: argumentsValue };
}

globalThis.MichaelPlugin = Object.freeze({
  onCommand(input) {
    if (!input || typeof input.commandId !== "string") {
      return { message: "فرمان افزونه سخت‌افزار معتبر نیست." };
    }
    switch (input.commandId) {
      case "hardware.inspect":
        return { hardwareRequests: [
          hardwareRequest("bluetooth.connect", "telemetry"),
          hardwareRequest("sensors.gyroscope", "sample", { count: 8 }),
          hardwareRequest("sensors.accelerometer", "sample", { count: 8 })
        ] };
      case "hardware.capture":
        return { hardwareRequests: [
          hardwareRequest("camera.capture", "capture", { lens: "back" }),
          hardwareRequest("sensors.gyroscope", "sample", { count: 12 })
        ] };
      case "hardware.audio":
        return { hardwareRequests: [
          hardwareRequest("microphone.capture", "capture", { durationMs: 700 })
        ] };
      case "hardware.track.people":
        return { hardwareRequests: [
          hardwareRequest("camera.capture", "trackPeople", {
            lens: "back", maxFrames: 12, durationMs: 2400
          })
        ] };
      case "hardware.track.scene":
        return { hardwareRequests: [
          hardwareRequest("camera.capture", "trackScene", {
            lens: "back", maxFrames: 12, durationMs: 2400
          }),
          hardwareRequest("camera.capture", "classifyScene", {
            lens: "back", maxFrames: 8, durationMs: 1800
          })
        ] };
      case "aura.show":
        return { hardwareRequests: [
          hardwareRequest("ui.aura.overlay", "show")
        ] };
      case "robot.follow.start":
        return { hardwareRequests: [
          hardwareRequest("bluetooth.connect", "connect"),
          hardwareRequest("camera.capture", "trackPeople", {
            lens: "back", maxFrames: 12, durationMs: 2400
          })
        ] };
      case "robot.follow.stop":
        return { hardwareRequests: [
          hardwareRequest("robot.motion.request", "stop")
        ] };
      case "robot.drive.forward":
        return { hardwareRequests: [
          hardwareRequest("robot.motion.request", "drive", { left: 20, right: 20 })
        ] };
      case "robot.arm.up":
        return { hardwareRequests: [
          hardwareRequest("robot.motion.request", "arm", { speed: 15 })
        ] };
      default:
        return { message: "این فرمان در پل سخت‌افزار تعریف نشده است." };
    }
  },

  onHardwareResult(input) {
    const results = input?.context?.hardwareResults;
    if (!Array.isArray(results) || results.length === 0) {
      return { message: "میزبان نتیجه‌ای از سخت‌افزار برنگرداند." };
    }

    if (input?.context?.stage === "motion") {
      const accepted = results.some(result =>
        result?.ok === true && result.data?.accepted === true
      );
      return { message: accepted
        ? "اصلاح حرکتی محدود اجرا شد؛ برای ادامه، فرمان دنبال کردن را تکرار کن."
        : "فرمان حرکت اجرا نشد؛ وضعیت اتصال و ایمنی ربات را بررسی کن."
      };
    }

    if (input?.context?.commandId !== "robot.follow.start") {
      const lines = results.map(result => {
        if (!result || result.ok !== true) {
          return "درخواست سخت‌افزاری انجام نشد: " +
            (result?.message || result?.error || "خطای نامشخص");
        }
        const data = result.data || {};
        if (result.capability === "camera.capture") {
          return data.analysis === "objects"
            ? "تحلیل عکس انجام شد؛ " + data.count + " شیء پیدا شد."
            : data.bytes
              ? "عکس واقعی ثبت شد (" + data.bytes + " بایت)."
              : "تحلیل دوربین انجام شد.";
        }
        if (result.capability === "ui.aura.overlay") {
          return data.accepted ? "نمایش آورا فعال شد." : "نمایش آورا فعال نشد.";
        }
        if (result.capability === "microphone.capture") {
          return "قطعه صوتی کوتاه ثبت شد (" + data.durationMs + " میلی‌ثانیه).";
        }
        if (result.capability.startsWith("sensors.")) {
          return "از حسگر " + result.capability + " تعداد " + data.sampleCount + " نمونه دریافت شد.";
        }
        if (result.capability === "bluetooth.connect") {
          return data.available
            ? "وضعیت تله‌متری ربات دریافت شد."
            : data.connected ? "اتصال BLE برقرار شد." : "وضعیت اتصال BLE بررسی شد.";
        }
        if (result.capability === "robot.motion.request") {
          return data.accepted ? "فرمان حرکتی به کنترلر ارسال شد." : "کنترلر فرمان را نپذیرفت.";
        }
        return "عملیات سخت‌افزاری انجام شد.";
      });
      return { message: lines.join("\\n") };
    }

    const cameraResult = results.find(result =>
      result?.capability === "camera.capture" &&
      result?.data?.analysis === "person-pose-tracking-stream"
    );
    if (!cameraResult || cameraResult.ok !== true) {
      return {
        hardwareRequests: [
          hardwareRequest("robot.motion.request", "stop")
        ],
        message: "داده معتبر دوربین دریافت نشد؛ درخواست توقف ارسال می‌شود."
      };
    }

    const frames = cameraResult.data.frames || [];
    const latest = frames.length ? frames[frames.length - 1] : null;
    const people = latest?.people || [];
    if (!people.length) {
      return {
        hardwareRequests: [
          hardwareRequest("robot.motion.request", "stop")
        ],
        message: "فردی در آخرین فریم دیده نشد؛ ربات باید متوقف شود."
      };
    }

    // Follow the largest visible person box; keep steering slow and bounded.
    const target = people.reduce((best, person) => {
      const box = person.bounds || {};
      const area = Math.max(0, (box.right - box.left)) *
        Math.max(0, (box.bottom - box.top));
      const bestBox = best.bounds || {};
      const bestArea = Math.max(0, (bestBox.right - bestBox.left)) *
        Math.max(0, (bestBox.bottom - bestBox.top));
      return area > bestArea ? person : best;
    });
    const width = latest.imageWidth || 1;
    const height = latest.imageHeight || 1;
    const box = target.bounds || {};
    const centerX = ((box.left || 0) + (box.right || 0)) / 2 / width;
    const bodyRatio = Math.max(0, (box.bottom || 0) - (box.top || 0)) / height;

    if (bodyRatio > 0.68) {
      return {
        hardwareRequests: [
          hardwareRequest("robot.motion.request", "stop")
        ],
        message: "فرد بیش از حد به دوربین نزدیک است؛ فرمان توقف صادر می‌شود."
      };
    }

    const speed = bodyRatio < 0.18 ? 14 : 9;
    let left = speed;
    let right = speed;
    if (centerX < 0.40) {
      left = Math.max(4, speed - 4);
      right = speed;
    } else if (centerX > 0.60) {
      left = speed;
      right = Math.max(4, speed - 4);
    }

    return {
      hardwareRequests: [
        hardwareRequest("robot.motion.request", "drive", { left, right })
      ],
      message: "فرد شناسایی شد؛ یک اصلاح حرکتی آهسته و محدود محاسبه شد."
    };
  }
});
