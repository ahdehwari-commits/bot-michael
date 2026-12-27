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
      const labels = objects.map(o => (o.labels || []).map(l => l.text).join(", ") || "بدون برچسب");
      return "فریم‌های تحلیل‌شده: " + data.frames.length +
        "؛ اشیا: " + objects.length + "؛ افراد: " + people.length +
        (labels.length ? "؛ برچسب‌ها: " + labels.join("، ") : "") +
        "؛ نشست محدود دوربین پایان یافت.";
    });
    return { message: messages.join("\n") };
  }
});
