/* Release 67 hardware-host adapter. Sessions are bounded by the host. */
function request(operation) {
  return { capability: "camera.capture", operation,
    arguments: { lens: "back", maxFrames: 24, durationMs: 4000 } };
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
    return { hardwareRequests: [request(operation)] };
  },
  onHardwareResult(input) {
    const results = input?.context?.hardwareResults;
    if (!Array.isArray(results) || !results.length)
      return { message: "نتیجه دوربین دریافت نشد." };
    const messages = results.map(result => {
      if (!result || result.ok !== true)
        return "تحلیل دوربین انجام نشد: " + (result?.message || result?.error || "خطای نامشخص");
      const data = result.data || {};
      if (!Array.isArray(data.frames) || !data.frames.length)
        return "هیچ فریم قابل تحلیلی دریافت نشد.";
      const frame = data.frames[data.frames.length - 1];
      const objects = Array.isArray(frame.objects) ? frame.objects : [];
      const people = Array.isArray(frame.people) ? frame.people : [];
      if (input?.context?.commandId === "vision.follow" || input?.context?.commandId === "vision.beside") {
        const width = Number(frame.imageWidth);
        if (!(width > 0)) return "ابعاد تصویر معتبر نیست؛ حرکت درخواست نمی‌شود.";
        const valid = p => p && p.bounds && Number.isFinite(p.trackingId) &&
          Number.isFinite(p.bounds.left) && Number.isFinite(p.bounds.right) &&
          p.bounds.right > p.bounds.left;
        const candidates = people.filter(valid);
        if (!candidates.length) return "فردی در آخرین فریم دیده نشد؛ حرکت درخواست نمی‌شود.";
        const area = p => Math.max(0, p.bounds.right - p.bounds.left) *
          Math.max(0, p.bounds.bottom - p.bounds.top);
        const target = candidates.reduce((a, b) => area(b) > area(a) ? b : a);
        const observations = data.frames.filter(f => Array.isArray(f.people) &&
          f.people.some(p => valid(p) && p.trackingId === target.trackingId)).length;
        const center = (target.bounds.left + target.bounds.right) / 2 / width;
        const direction = center < 0.4 ? "چپ تصویر" : center > 0.6 ? "راست تصویر" : "مرکز تصویر";
        return "فرد در " + direction + " دیده شد؛ شناسه موقت " + target.trackingId +
          "؛ حضور در " + observations + " از " + data.frames.length +
          " فریم؛ شناسه تخمینی است. حرکت خودکار فعال نیست؛ فاصله واقعی اندازه‌گیری نشده است.";
      }
      const labels = objects.map(o => (o.labels || []).map(l => l.text).join(", ") || "بدون برچسب");
      return "فریم‌های تحلیل‌شده: " + data.frames.length +
        "؛ اشیا: " + objects.length + "؛ افراد: " + people.length +
        (labels.length ? "؛ برچسب‌ها: " + labels.join("، ") : "") +
        "؛ نشست محدود دوربین پایان یافت.";
    });
    return { message: messages.join("\n") };
  }
});
