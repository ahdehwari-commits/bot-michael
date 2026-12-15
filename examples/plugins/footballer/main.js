/*
 * Michael Footballer Coach — plugin logic sample v0.1.0
 *
 * Pure functions only. No direct camera, microphone, sensor, network,
 * filesystem, Bluetooth, or robot access. The future Michael sandbox must
 * pass validated user-approved observations into these functions.
 */

const LEVELS = Object.freeze({
  مبتدی: Object.freeze({
    warmupMinutes: 8,
    drills: Object.freeze([
      { name: "کنترل توپ درجا", minutes: 8, rounds: 3 },
      { name: "پاس کوتاه به هدف", minutes: 8, rounds: 3 },
      { name: "دریبل بین موانع", minutes: 6, rounds: 3 }
    ])
  }),
  متوسط: Object.freeze({
    warmupMinutes: 10,
    drills: Object.freeze([
      { name: "کنترل توپ با هر دو پا", minutes: 10, rounds: 4 },
      { name: "پاس و حرکت", minutes: 10, rounds: 4 },
      { name: "دریبل سرعتی", minutes: 8, rounds: 4 }
    ])
  }),
  پیشرفته: Object.freeze({
    warmupMinutes: 12,
    drills: Object.freeze([
      { name: "کنترل جهت‌دار تحت فشار", minutes: 12, rounds: 4 },
      { name: "پاس یک‌ضرب و تغییر جهت", minutes: 12, rounds: 4 },
      { name: "شتاب و تغییر مسیر", minutes: 10, rounds: 5 }
    ])
  })
});

function getTrainingPlan(level = "مبتدی") {
  const selected = LEVELS[level] || LEVELS["مبتدی"];
  const totalMinutes = selected.warmupMinutes +
    selected.drills.reduce((sum, drill) => sum + drill.minutes, 0);
  return {
    title: "برنامه تمرین فوتبال",
    level: LEVELS[level] ? level : "مبتدی",
    warmupMinutes: selected.warmupMinutes,
    drills: selected.drills.map(drill => ({ ...drill })),
    totalMinutes
  };
}

/*
 * samples are host-sanitized gyroscope readings:
 * [{x, y, z, timestampMs}, ...]
 * This is a movement-intensity indicator, not a medical or professional
 * biomechanics assessment.
 */
function summarizeMotion(samples) {
  if (!Array.isArray(samples) || samples.length < 2) {
    return { available: false, reason: "برای تحلیل حرکت، داده کافی وجود ندارد." };
  }

  const valid = samples.filter(sample =>
    sample &&
    Number.isFinite(sample.x) &&
    Number.isFinite(sample.y) &&
    Number.isFinite(sample.z)
  );

  if (valid.length < 2) {
    return { available: false, reason: "نمونه‌های حسگر معتبر نیستند." };
  }

  const magnitudes = valid.map(sample =>
    Math.sqrt(sample.x * sample.x + sample.y * sample.y + sample.z * sample.z)
  );
  const mean = magnitudes.reduce((sum, value) => sum + value, 0) / magnitudes.length;
  const variance = magnitudes.reduce((sum, value) =>
    sum + Math.pow(value - mean, 2), 0) / magnitudes.length;

  return {
    available: true,
    sampleCount: valid.length,
    averageAngularSpeed: Number(mean.toFixed(3)),
    movementVariation: Number(Math.sqrt(variance).toFixed(3)),
    note: "شاخص تقریبی حرکت گوشی است و به‌تنهایی کیفیت تکنیک فوتبالیست را تعیین نمی‌کند."
  };
}

/*
 * cameraObservation must be a structured result produced by a future
 * host-owned vision service after the user explicitly requests capture.
 * Raw image bytes are never accepted by this plugin function.
 */
function summarizeBallControl(cameraObservation) {
  if (!cameraObservation || typeof cameraObservation !== "object") {
    return { available: false, reason: "تحلیل تصویری تأییدشده‌ای دریافت نشده است." };
  }

  const allowed = ["ballVisible", "playerVisible", "frameQuality"];
  if (!allowed.every(key => Object.prototype.hasOwnProperty.call(cameraObservation, key))) {
    return { available: false, reason: "داده تحلیل تصویر ناقص است." };
  }

  return {
    available: true,
    ballVisible: Boolean(cameraObservation.ballVisible),
    playerVisible: Boolean(cameraObservation.playerVisible),
    frameQuality: ["low", "medium", "high"].includes(cameraObservation.frameQuality)
      ? cameraObservation.frameQuality
      : "low",
    note: "این نسخه فقط نتیجه ساختاریافته را نمایش می‌دهد؛ تشخیص بینایی هنوز به سرویس میزبان نیاز دارد."
  };
}

function getHomeSummary(settings = {}) {
  const plan = getTrainingPlan(settings.level);
  return {
    title: "تمرین فوتبال",
    subtitle: plan.level + " · " + plan.totalMinutes + " دقیقه",
    action: "footballer.training.start"
  };
}


// The Android host invokes only this narrow, JSON-in/JSON-out command API.
globalThis.MichaelPlugin = Object.freeze({
  onCommand(input) {
    if (!input || typeof input.commandId !== "string") {
      return { message: "فرمان افزونه معتبر نیست." };
    }
    if (input.commandId === "coach.start") {
      const plan = getTrainingPlan("مبتدی");
      const drills = plan.drills.map((item, index) =>
        (index + 1) + ". " + item.name + " — " + item.minutes + " دقیقه"
      ).join("\\n");
      return {
        message: plan.title + " (" + plan.level + ")\\n" +
          "گرم‌کردن: " + plan.warmupMinutes + " دقیقه\\n" +
          drills + "\\nمدت کل: " + plan.totalMinutes + " دقیقه"
      };
    }
    if (input.commandId === "coach.review") {
      return {
        hardwareRequests: [
          {
            capability: "camera.capture",
            operation: "analyzeObjects",
            arguments: { lens: "back" }
          },
          {
            capability: "sensors.gyroscope",
            operation: "sample",
            arguments: { count: 12 }
          }
        ]
      };
    }
    return { message: "این فرمان در نسخه فعلی افزونه پشتیبانی نمی‌شود." };
  },

  onHardwareResult(input) {
    const results = input?.context?.hardwareResults;
    if (!Array.isArray(results)) {
      return { message: "نتیجه‌ای از سخت‌افزار دریافت نشد." };
    }
    const camera = results.find(item => item?.capability === "camera.capture");
    const motion = results.find(item => item?.capability === "sensors.gyroscope");
    const lines = [];

    if (camera?.ok) {
      const objects = Array.isArray(camera.data?.objects) ? camera.data.objects : [];
      const labels = objects.flatMap(object =>
        Array.isArray(object.labels)
          ? object.labels.map(label => String(label.text || "").toLowerCase())
          : []
      );
      const ballVisible = labels.some(label => label.includes("ball"));
      const personVisible = labels.some(label => label.includes("person"));
      lines.push("تحلیل تصویر محلی: " + objects.length + " شیء پیدا شد؛ " +
        (ballVisible ? "نشانه‌ای از توپ دیده شد." : "توپ با اطمینان کافی شناسایی نشد.") +
        (personVisible ? " فردی نیز در تصویر دیده شد." : ""));
    } else {
      lines.push("تحلیل دوربین انجام نشد: " +
        (camera?.message || "دسترسی یا دوربین در دسترس نیست."));
    }

    if (motion?.ok) {
      const summary = summarizeMotion(motion.data?.samples || []);
      lines.push(summary.available
        ? "شاخص حرکت گوشی: میانگین سرعت زاویه‌ای " + summary.averageAngularSpeed +
          " و تغییرات " + summary.movementVariation + "؛ این شاخص ارزیابی پزشکی یا بیومکانیکی نیست."
        : summary.reason);
    } else {
      lines.push("نمونه‌برداری ژیروسکوپ انجام نشد: " +
        (motion?.message || "حسگر در دسترس نیست."));
    }
    return { message: lines.join("\\n") };
  }
});
