/* Release 67 hardware-host adapter. Sessions are bounded by the host. */
function cameraRequest(operation) {
  return { capability: "camera.capture", operation,
    arguments: { lens: "back", maxFrames: 24, durationMs: 4000 } };
}
function telemetryRequest() {
  return { capability: "bluetooth.connect", operation: "telemetry", arguments: {} };
}
function validPerson(person) {
  const b = person && person.bounds;
  return person && Number.isFinite(person.trackingId) && b &&
    Number.isFinite(b.left) && Number.isFinite(b.right) &&
    Number.isFinite(b.top) && Number.isFinite(b.bottom) &&
    b.right > b.left && b.bottom > b.top;
}
function personArea(person) {
  return (person.bounds.right - person.bounds.left) *
    (person.bounds.bottom - person.bounds.top);
}
globalThis.MichaelPlugin = Object.freeze({
  onCommand(input) {
    const operations = {
      "vision.objects": "trackObjects",
      "vision.people": "trackPeople",
      "vision.follow": "trackPeople",
      "vision.beside": "trackPeople",
      "vision.scene": "trackScene"
    };
    const operation = operations[input?.commandId];
    if (!operation) return { message: "فرمان بینایی شناخته نشد." };
    const requests = [cameraRequest(operation)];
    // Read-only firmware telemetry preflight. This plugin never sends drive/arm.
    if (input?.commandId === "vision.follow" || input?.commandId === "vision.beside") {
      requests.push(telemetryRequest());
    }
    return { hardwareRequests: requests };
  },
  onHardwareResult(input) {
    const results = input?.context?.hardwareResults;
    if (!Array.isArray(results) || !results.length)
      return { message: "نتیجه سخت‌افزار دریافت نشد." };
    const commandId = input?.context?.commandId;
    const needsTelemetry = commandId === "vision.follow" || commandId === "vision.beside";
    const cameraResult = results[0];
    if (!cameraResult || cameraResult.ok !== true)
      return { message: "تحلیل دوربین انجام نشد: " +
        (cameraResult?.message || cameraResult?.error || "خطای نامشخص") };
    const data = cameraResult.data || {};
    if (!Array.isArray(data.frames) || !data.frames.length)
      return { message: "هیچ فریم قابل تحلیلی دریافت نشد؛ حرکت درخواست نمی‌شود." };
    const frame = data.frames[data.frames.length - 1];
    const objects = Array.isArray(frame.objects) ? frame.objects : [];
    const people = Array.isArray(frame.people) ? frame.people : [];
    if (needsTelemetry) {
      const telemetryResult = results[1];
      if (!telemetryResult || telemetryResult.ok !== true) {
        return { message: "تله‌متری ایمنی BLE دریافت نشد؛ هیچ حرکت یا فرمان موتوری صادر نمی‌شود." };
      }
      const telemetry = telemetryResult.data || {};
      if (telemetry.available !== true || telemetry.linkConnected !== true ||
          telemetry.heartbeatFresh !== true || telemetry.hardwareMappingVerified !== true ||
          telemetry.emergencyStopLatched !== false || telemetry.motorOutputsEnabled !== true) {
        return { message: "پیش‌بررسی کنترلر ناموفق است (اتصال، ضربان، نگاشت سخت‌افزار، توقف اضطراری یا وضعیت خروجی موتور تأیید نشد)؛ حرکت ممنوع است." };
      }
      const width = Number(frame.imageWidth);
      if (!(width > 0)) return { message: "ابعاد تصویر معتبر نیست؛ حرکت درخواست نمی‌شود." };
      const tracks = new Map();
      for (const observedFrame of data.frames) {
        if (!Array.isArray(observedFrame.people)) continue;
        for (const person of observedFrame.people) {
          if (!validPerson(person)) continue;
          const track = tracks.get(person.trackingId) || { count: 0, last: null, centers: [] };
          track.count++;
          track.last = person;
          track.centers.push((person.bounds.left + person.bounds.right) / 2);
          tracks.set(person.trackingId, track);
        }
      }
      const candidates = [...tracks.entries()]
        .filter(([, track]) => track.last &&
          track.count >= Math.max(2, Math.ceil(data.frames.length * 0.4)));
      if (!candidates.length)
        return { message: "ردیابی پایدار فرد تأیید نشد؛ حرکت درخواست نمی‌شود." };
      candidates.sort((a, b) =>
        (b[1].count * personArea(b[1].last)) - (a[1].count * personArea(a[1].last)));
      const [trackingId, target] = candidates[0];
      const sortedCenters = target.centers.slice().sort((a, b) => a - b);
      const medianCenter = sortedCenters[Math.floor(sortedCenters.length / 2)];
      const center = medianCenter / width;
      const direction = center < 0.4 ? "چپ تصویر" : center > 0.6 ? "راست تصویر" : "مرکز تصویر";
      const confidence = Math.round(target.count / data.frames.length * 100);
      const action = commandId === "vision.beside" ? "برای رفتن به کنار فرد" : "برای دنبال‌کردن فرد";
      return { message: "فرد با شناسه موقت " + trackingId + " در " + direction +
        " ردیابی شد؛ پایداری مشاهده " + confidence + "٪ (" + target.count +
        " از " + data.frames.length + " فریم). تله‌متری پایه BLE تأیید شد، اما " +
        action + " هنوز فرمان حرکتی صادر نمی‌شود: فاصله و فضای امن کنار فرد اندازه‌گیری نشده؛ " +
        "حسگر فاصله/عمق و کنترل مانع هنوز به این افزونه متصل نیست." };
    }
    const labels = objects.map(o => (o.labels || []).map(l => l.text).join(", ") || "بدون برچسب");
    return { message: "فریم‌های تحلیل‌شده: " + data.frames.length +
      "؛ اشیا: " + objects.length + "؛ افراد: " + people.length +
      (labels.length ? "؛ برچسب‌ها: " + labels.join("، ") : "") +
      "؛ نشست محدود دوربین پایان یافت." };
  }
});
