/* Release 67 hardware-host adapter. Camera polling is bounded and timer-driven. */
const FOLLOW_SEARCH_TIMEOUT_MS = 8000;
let followSession = { active: false, lostAt: null, startedAt: null, lastSeenAt: null };

function cameraRequest(operation = "trackPeople") {
  return { capability: "camera.capture", operation,
    arguments: { lens: "back", maxFrames: 8, durationMs: 1000 } };
}
function connectRequest() {
  return { capability: "bluetooth.connect", operation: "connect", arguments: {} };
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
function stableTarget(data) {
  if (!Array.isArray(data?.frames) || !data.frames.length) return null;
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
  const candidates = [...tracks.entries()].filter(([, track]) =>
    track.last && track.count >= Math.max(2, Math.ceil(data.frames.length * 0.4)));
  if (!candidates.length) return null;
  candidates.sort((a, b) =>
    (b[1].count * personArea(b[1].last)) - (a[1].count * personArea(a[1].last)));
  const [trackingId, track] = candidates[0];
  const centers = track.centers.slice().sort((a, b) => a - b);
  return { trackingId, track, center: centers[Math.floor(centers.length / 2)] };
}
function safeLinkTelemetry(result) {
  const telemetry = result?.data || {};
  // Camera reacquisition only needs a live BLE link and released E-stop.
  // Motor mapping/output gates are checked separately before any future motion.
  return result?.ok === true && telemetry.available === true &&
    telemetry.linkConnected === true && telemetry.heartbeatFresh === true &&
    telemetry.emergencyStopLatched === false;
}

globalThis.MichaelPlugin = Object.freeze({
  onCommand(input) {
    const id = input?.commandId;
    if (id === "vision.follow.stop") {
      followSession = { active: false, lostAt: null, startedAt: null, lastSeenAt: null };
      return { message: "دنبال‌کردن متوقف شد؛ هیچ فرمان حرکتی ارسال نشد." };
    }
    const operations = {
      "vision.objects": "trackObjects",
      "vision.people": "trackPeople",
      "vision.follow": "trackPeople",
      "vision.beside": "trackPeople",
      "vision.scene": "trackScene"
    };
    const operation = operations[id];
    if (!operation) return { message: "فرمان بینایی شناخته نشد." };
    const requests = [cameraRequest(operation)];
    if (id === "vision.follow" || id === "vision.beside") {
      requests.push(connectRequest(), telemetryRequest());
    }
    if (id === "vision.follow") {
      followSession = {
        active: true,
        lostAt: null,
        startedAt: Date.now(),
        lastSeenAt: null
      };
    }
    return { hardwareRequests: requests };
  },

  onTick(input) {
    if (!followSession.active) return null;
    const now = Number(input?.context?.timestampMs) || Date.now();
    if (followSession.lostAt !== null &&
        now - followSession.lostAt >= FOLLOW_SEARCH_TIMEOUT_MS) {
      followSession.active = false;
      return { message: "مهلت ۸ ثانیه‌ای جست‌وجو تمام شد؛ جست‌وجو متوقف شد." };
    }
    return { hardwareRequests: [cameraRequest("trackPeople"), telemetryRequest()] };
  },

  onHardwareResult(input) {
    const results = input?.context?.hardwareResults;
    if (!Array.isArray(results) || !results.length)
      return { message: "نتیجه سخت‌افزار دریافت نشد." };
    const stage = input?.context?.stage;
    const commandId = input?.context?.commandId;
    const needsTelemetry = commandId === "vision.follow" ||
      commandId === "vision.beside" || stage === "timer";
    const cameraResult = results.find(result => result?.capability === "camera.capture") || results[0];
    if (!cameraResult || cameraResult.ok !== true) {
      if (stage === "timer" || commandId === "vision.follow") followSession.active = false;
      return { message: "تحلیل دوربین انجام نشد: " +
        (cameraResult?.message || cameraResult?.error || "خطای نامشخص") };
    }
    const data = cameraResult.data || {};
    if (!Array.isArray(data.frames) || !data.frames.length) {
      if (stage === "timer" || commandId === "vision.follow") followSession.active = false;
      return { message: "هیچ فریم قابل تحلیلی دریافت نشد؛ حرکت درخواست نمی‌شود." };
    }

    if (needsTelemetry) {
      const telemetryResult = results.find(result =>
        result?.capability === "bluetooth.connect" &&
        Object.prototype.hasOwnProperty.call(result?.data || {}, "heartbeatFresh"));
      if (!safeLinkTelemetry(telemetryResult)) {
        if (stage === "timer" || commandId === "vision.follow") followSession.active = false;
        return { message: "تله‌متری ایمنی BLE معتبر نیست؛ جست‌وجو/حرکت متوقف می‌شود." };
      }
    }

    const target = stableTarget(data);
    if (stage === "timer") {
      if (!followSession.active) return null;
      const now = Number(input?.context?.timestampMs) || Date.now();
      if (target) {
        followSession.lastSeenAt = now;
        followSession.lostAt = null;
        return { message: "فرد دوباره در تصویر شناسایی شد؛ چرخه جست‌وجو پایان یافت." };
      }
      if (followSession.lostAt === null) followSession.lostAt = now;
      if (now - followSession.lostAt >= FOLLOW_SEARCH_TIMEOUT_MS) {
        followSession.active = false;
        return { message: "فرد پیدا نشد؛ پس از ۸ ثانیه جست‌وجو متوقف شد." };
      }
      return { message: "فرد فعلاً در تصویر نیست؛ جست‌وجوی تصویری زمان‌دار ادامه دارد." };
    }

    const objects = Array.isArray(data.frames[data.frames.length - 1].objects)
      ? data.frames[data.frames.length - 1].objects : [];
    const people = Array.isArray(data.frames[data.frames.length - 1].people)
      ? data.frames[data.frames.length - 1].people : [];

    if (commandId === "vision.follow" || commandId === "vision.beside") {
      if (!target) {
        if (commandId === "vision.follow") followSession.lostAt = Date.now();
        return { message: "ردیابی پایدار فرد تأیید نشد؛ هیچ حرکت یا چرخشی صادر نمی‌شود." };
      }
      const frame = data.frames[data.frames.length - 1];
      const width = Number(frame.imageWidth);
      if (!(width > 0)) return { message: "ابعاد تصویر معتبر نیست؛ حرکت درخواست نمی‌شود." };
      const center = target.center / width;
      const direction = center < 0.4 ? "چپ تصویر" : center > 0.6 ? "راست تصویر" : "مرکز تصویر";
      const confidence = Math.round(target.track.count / data.frames.length * 100);
      return { message: "فرد با شناسه موقت " + target.trackingId + " در " + direction +
        " ردیابی شد؛ پایداری مشاهده " + confidence + "٪. ارتباط BLE و وضعیت توقف اضطراری بررسی شد، " +
        "اما حرکت هنوز قفل است: حسگر فاصله/عمق و تشخیص مانع متصل نیست." };
    }

    const labels = objects.map(o => (o.labels || []).map(l => l.text).join(", ") || "بدون برچسب");
    return { message: "فریم‌های تحلیل‌شده: " + data.frames.length +
      "؛ اشیا: " + objects.length + "؛ افراد: " + people.length +
      (labels.length ? "؛ برچسب‌ها: " + labels.join("، ") : "") +
      "؛ نشست محدود دوربین پایان یافت." };
  }
});
