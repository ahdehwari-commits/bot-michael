/*
 * Michael Hardware Suite 1.0.0
 * Production-oriented, user-initiated hardware diagnostics for the Android host.
 * No background capture, no network/native APIs, and deliberately no motor commands.
 */
function request(capability, operation, args = {}) {
  return { capability, operation, arguments: args };
}

function summarizeFailure(result, label) {
  return label + ": " + (result?.message || result?.error || "عملیات انجام نشد.");
}

globalThis.MichaelPlugin = Object.freeze({
  onCommand(input) {
    const id = input && typeof input.commandId === "string" ? input.commandId : "";
    switch (id) {
      case "hardware.diagnostics":
        return { hardwareRequests: [
          request("sensors.accelerometer", "sample", { count: 8 }),
          request("sensors.gyroscope", "sample", { count: 8 }),
          request("sensors.magnetometer", "sample", { count: 8 }),
          request("bluetooth.connect", "status")
        ] };
      case "hardware.camera.capture":
        return { hardwareRequests: [
          request("camera.capture", "capture", { lens: "back" })
        ] };
      case "hardware.camera.objects":
        return { hardwareRequests: [
          request("camera.capture", "analyzeObjects", { lens: "back" })
        ] };
      case "hardware.microphone.sample":
        return { hardwareRequests: [
          request("microphone.capture", "capture", { durationMs: 800 })
        ] };
      case "hardware.robot.status":
        return { hardwareRequests: [
          request("bluetooth.connect", "status"),
          request("bluetooth.connect", "telemetry")
        ] };
      default:
        return { message: "فرمان شناخته نشد. از فرمان‌های عیب‌یابی، دوربین، میکروفون یا وضعیت ربات استفاده کن." };
    }
  },

  onHardwareResult(input) {
    const results = input?.context?.hardwareResults;
    if (!Array.isArray(results) || results.length === 0) {
      return { message: "میزبان هیچ نتیجه‌ای از سخت‌افزار برنگرداند." };
    }

    const messages = [];
    for (const result of results) {
      if (!result || result.ok !== true) {
        messages.push(summarizeFailure(result, "خطای سخت‌افزار"));
        continue;
      }
      const data = result.data || {};
      switch (result.capability) {
        case "sensors.accelerometer":
        case "sensors.gyroscope":
        case "sensors.magnetometer":
          messages.push(result.capability + ": " +
            (Number(data.sampleCount) || 0) + " نمونه دریافت شد.");
          break;
        case "camera.capture":
          if (data.analysis === "objects") {
            const objects = Array.isArray(data.objects) ? data.objects : [];
            const labels = [];
            for (const object of objects) {
              for (const label of (Array.isArray(object.labels) ? object.labels : [])) {
                if (label && typeof label.text === "string" && !labels.includes(label.text)) {
                  labels.push(label.text);
                }
              }
            }
            messages.push(objects.length
              ? "تحلیل تصویر انجام شد؛ اشیای شناسایی‌شده: " +
                (labels.length ? labels.join("، ") : objects.length + " مورد بدون برچسب متنی")
              : "تحلیل تصویر انجام شد؛ شیء قابل تشخیصی پیدا نشد.");
          } else {
            messages.push("عکس ثبت شد؛ اندازه فایل " + (Number(data.bytes) || 0) + " بایت است.");
          }
          break;
        case "microphone.capture":
          messages.push("نمونه صوتی " + (Number(data.durationMs) || 0) +
            " میلی‌ثانیه‌ای ثبت شد؛ " + (Number(data.bytes) || 0) + " بایت.");
          break;
        case "bluetooth.connect":
          if (Object.prototype.hasOwnProperty.call(data, "status")) {
            messages.push("وضعیت BLE کنترلر: " +
              (data.connected ? "متصل" : "قطع") + " (" + data.status + ").");
          } else if (data.available === false) {
            messages.push("تله‌متری کنترلر هنوز در دسترس نیست؛ اتصال و روشن‌بودن کنترلر را بررسی کن.");
          } else {
            messages.push("تله‌متری کنترلر دریافت شد؛ heartbeat: " +
              (data.heartbeatFresh ? "تازه" : "نامعتبر/قدیمی") +
              "؛ نگاشت سخت‌افزار: " + (data.hardwareMappingVerified ? "تأییدشده" : "تأییدنشده") +
              "؛ توقف اضطراری: " + (data.emergencyStopLatched ? "فعال" : "آزاد") + ".");
          }
          break;
        default:
          messages.push("یک عملیات سخت‌افزاری با موفقیت انجام شد.");
      }
    }
    return { message: messages.join("\n") };
  }
});
