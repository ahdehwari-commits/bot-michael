function response(message, hardwareRequests) {
  return {
    message,
    hardwareRequests,
    conversation: {
      active: true,
      state: { kind: "esp32-hardware", version: 1 }
    }
  };
}

function onCommand(input) {
  const id = input && input.commandId;
  if (id === "esp32.connect") {
    return response(
      "برای اتصال BLE به ESP32 اجازه دسترسی سخت‌افزاری لازم است.",
      [{ capability: "bluetooth.connect", operation: "connect", arguments: {} }]
    );
  }
  if (id === "esp32.status") {
    return response(
      "در حال بررسی اتصال و تله‌متری کنترلر ESP32 هستم.",
      [{ capability: "bluetooth.connect", operation: "telemetry", arguments: {} }]
    );
  }
  if (id === "esp32.stop") {
    return response(
      "فرمان توقف به کنترلر ارسال می‌شود.",
      [{ capability: "robot.motion.request", operation: "stop", arguments: {} }]
    );
  }
  if (id === "esp32.emergency-stop") {
    return response(
      "قفل توقف اضطراری فعال می‌شود؛ برای آزادسازی آن باید وضعیت فیزیکی ربات بررسی شود.",
      [{ capability: "robot.motion.request", operation: "emergencyStop", arguments: {} }]
    );
  }
  const motion = {
    "esp32.forward": { left: 20, right: 20, label: "حرکت آرام به جلو" },
    "esp32.reverse": { left: -20, right: -20, label: "حرکت آرام به عقب" },
    "esp32.left": { left: -18, right: 18, label: "چرخش آرام به چپ" },
    "esp32.right": { left: 18, right: -18, label: "چرخش آرام به راست" }
  };
  if (motion[id]) {
    const command = motion[id];
    return response(
      command.label + "؛ فقط پس از تأیید telemetry و نگاشت سخت‌افزار اجرا می‌شود.",
      [{
        capability: "robot.motion.request",
        operation: "drive",
        arguments: { left: command.left, right: command.right }
      }]
    );
  }
  if (id === "esp32.arm-up" || id === "esp32.arm-down") {
    return response(
      "فرمان محدود بازو به ESP32 ارسال می‌شود.",
      [{
        capability: "robot.motion.request",
        operation: "arm",
        arguments: { speed: id === "esp32.arm-up" ? 15 : -15 }
      }]
    );
  }
  return response("فرمان سخت‌افزاری شناخته نشد.", []);
}

function onHardwareResult(input) {
  const results = input && input.context && input.context.hardwareResults;
  if (!Array.isArray(results) || results.length === 0) {
    return response("پاسخ سخت‌افزار دریافت نشد.", []);
  }
  const failed = results.find(item => !item || item.ok !== true);
  if (failed) {
    return response(
      "عملیات سخت‌افزاری انجام نشد: " +
      String(failed.message || failed.error || "خطای نامشخص"),
      []
    );
  }
  const first = results[0].data || {};
  if (first.connected === true) {
    return response("اتصال BLE به کنترلر Michael-Robot برقرار شد.", []);
  }
  if (first.available === true) {
    return response(
      "تله‌متری دریافت شد. وضعیت نگاشت سخت‌افزار: " +
      (first.hardwareMappingVerified ? "تأییدشده" : "تأییدنشده") +
      "؛ توقف اضطراری: " +
      (first.emergencyStopLatched ? "فعال" : "غیرفعال") + ".",
      []
    );
  }
  if (first.mode === "emergency_stop") {
    return response("قفل توقف اضطراری توسط کنترلر پذیرفته شد؛ تا بررسی فیزیکی ربات حرکت مجاز نیست.", []);
  }
  if (first.mode === "drive") {
    return response("فرمان حرکت توسط میزبان پذیرفته شد؛ وضعیت telemetry همچنان ملاک ادامه حرکت است.", []);
  }
  if (first.mode === "arm") {
    return response("فرمان بازو توسط میزبان پذیرفته شد.", []);
  }
  if (first.mode === "stop") {
    return response("فرمان توقف توسط میزبان پذیرفته شد.", []);
  }
  if (first.accepted === true) {
    return response("فرمان سخت‌افزاری توسط میزبان پذیرفته شد.", []);
  }
  return response("پاسخ کنترلر دریافت شد.", []);
}

globalThis.MichaelPlugin = Object.freeze({ onCommand, onHardwareResult });
