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
    const lines = results.map(result => {
      if (!result || result.ok !== true) {
        return "یک درخواست سخت‌افزاری انجام نشد: " +
          (result?.message || result?.error || "خطای نامشخص");
      }
      const data = result.data || {};
      if (result.capability === "bluetooth.connect") {
        return data.available
          ? "تله‌متری ربات دریافت شد؛ وضعیت اتصال و ایمنی بررسی شد."
          : "تله‌متری ربات هنوز در دسترس نیست.";
      }
      if (result.capability === "camera.capture" && data.analysis === "custom-scene-label-stream") {
        const labels = new Map();
        for (const frame of (data.frames || [])) {
          for (const item of (frame.labels || [])) {
            labels.set(item.label, Math.max(labels.get(item.label) || 0, item.confidence || 0));
          }
        }
        return "طبقه‌بندی صحنه محلی انجام شد؛ برچسب‌ها: " +
          (Array.from(labels.entries()).map(([label, score]) =>
            label + " (" + Math.round(score * 100) + "%)").join("، ") || "هیچ برچسبی") +
          "؛ این خروجی کادر مکانی ندارد.";
      }
      if (result.capability === "camera.capture" && data.analysis === "custom-scene-object-tracking-stream") {
        const labels = new Set();
        for (const frame of (data.frames || [])) {
          for (const object of (frame.objects || [])) {
            for (const label of (object.labels || [])) labels.add(label.text);
          }
        }
        return "مدل محلی صحنه " + data.frameCount +
          " فریم را تحلیل کرد؛ برچسب‌های دیده‌شده: " +
          (Array.from(labels).join("، ") || "هیچ برچسبی") + ".";
      }
      if (result.capability === "camera.capture" && data.analysis === "person-pose-tracking-stream") {
        const ids = new Set();
        for (const frame of (data.frames || [])) {
          for (const person of (frame.people || [])) {
            if (person.trackingId !== null && person.trackingId !== undefined) ids.add(person.trackingId);
          }
        }
        return "ردیابی بدن افراد تمام شد؛ " + data.frameCount +
          " فریم تحلیل شد، حداکثر " + data.personCount + " نفر دیده شدند و " + ids.size + " شناسه رهگیری تقریبی ساخته شد.";
      }
      if (result.capability === "camera.capture") {
        return "عکس واقعی با موفقیت ثبت شد (" + data.bytes + " بایت).";
      }
      if (result.capability === "ui.aura.overlay") {
        return data.accepted ? "نمایش آورا در میزبان مایکل فعال شد." : "نمایش آورا فعال نشد.";
      }
      if (result.capability === "sensors.gyroscope" ||
          result.capability === "sensors.accelerometer") {
        return "از حسگر " + result.capability + " تعداد " +
          data.sampleCount + " نمونه دریافت شد.";
      }
      if (result.capability === "microphone.capture") {
        return "قطعه صوتی کوتاه ثبت شد (" + data.durationMs + " میلی‌ثانیه).";
      }
      if (result.capability === "robot.motion.request") {
        return data.accepted
          ? "درخواست حرکت به کنترلر ارسال شد؛ کنترل‌های ایمنی میزبان و Firmware اعمال شدند."
          : "کنترلر درخواست حرکت را تأیید نکرد.";
      }
      return "عملیات سخت‌افزاری انجام شد.";
    });
    return { message: lines.join("\n") };
  }
});
