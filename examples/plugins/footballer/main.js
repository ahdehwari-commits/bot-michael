/*
 * Michael Footballer Coach — plugin logic sample v0.3.0
 *
 * Pure functions only. No direct camera, microphone, sensor, network,
 * filesystem, Bluetooth, or robot access. The future Michael sandbox must
 * pass validated user-approved observations into these functions.
 */

let trainingLevel = "مبتدی";
let trainingCameraPreference = true;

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

function applyPluginSettings(settings = {}) {
  if (settings && typeof settings === "object") {
    if (Object.prototype.hasOwnProperty.call(LEVELS, settings["training.level"])) {
      trainingLevel = settings["training.level"];
    }
    if (typeof settings["training.cameraConsent"] === "boolean") {
      trainingCameraPreference = settings["training.cameraConsent"];
    }
  }
}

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


function normalizeJerseyColor(value) {
  const color = String(value || "").toLocaleLowerCase().replace(/[\\s\\u200c\\u200f]/g, "");
  const aliases = {
    "سرخ": "قرمز", "red": "قرمز",
    "blue": "آبی",
    "white": "سفید",
    "black": "مشکی", "سیاه": "مشکی",
    "yellow": "زرد",
    "green": "سبز",
    "orange": "نارنجی",
    "purple": "بنفش"
  };
  return aliases[color] || color;
}

function matchConversation(input) {
  const state = input && input.state && typeof input.state === "object" ? { ...input.state } : { stage: "confirm", setup: {} };
  const text = String(input?.message || "").trim();
  const normalized = text.replace(/[،.!؟?]+/g, " ").replace(/\s+/g, " ").trim();
  const yes = /^(بله|آره|اره|درسته|تایید|تأیید|شروع کن|بزن بریم)$/u.test(normalized);
  const no = /^(نه|خیر|لغو|منظورم این نبود|نه فعلا)$/u.test(normalized);
  const prompts = { teamName:"نام تیم خودت چیست؟", teamJersey:"رنگ پیراهن تیم خودت چیست؟", teamShorts:"رنگ شورت ورزشی تیم خودت چیست؟", opponentName:"نام تیم حریف چیست؟", opponentJersey:"رنگ پیراهن تیم حریف چیست؟", opponentShorts:"رنگ شورت تیم حریف چیست؟" };
  const fields = Object.keys(prompts);
  if (state.stage === "confirm") {
    if (no) return { message:"باشه؛ مسابقه‌ای شروع نمی‌کنم.", conversation:{active:false} };
    if (!yes) return { message:"برای اطمینان، لطفاً بگو بله یا لغو.", conversation:{active:true,state} };
    state.stage="collect"; state.fieldIndex=0; state.setup={};
    return { message:"بسیار خوب. "+prompts.teamName, conversation:{active:true,state} };
  }
  if (no) return { message:"تنظیم مسابقه لغو شد. هر زمان خواستی دوباره «شروع مسابقه» را بگو.", conversation:{active:false} };
  if (state.stage === "collect") {
    const field=fields[state.fieldIndex];
    if (!field) return { message:"اطلاعات تنظیم مسابقه ناقص است؛ از ابتدا شروع کن.", conversation:{active:false} };
    const value=text.trim();
    if (!value || value.length>80) return { message:"لطفاً مقدار معتبر و کوتاه‌تری وارد کن. "+prompts[field], conversation:{active:true,state} };
    if (field === "opponentJersey" &&
        normalizeJerseyColor(value) === normalizeJerseyColor(state.setup.teamJersey)) {
      return {
        message:"رنگ پیراهن دو تیم نباید یکسان باشد. لطفاً رنگ متفاوتی برای تیم حریف انتخاب کن.",
        conversation:{active:true,state}
      };
    }
    state.setup[field]=value; state.fieldIndex++;
    if (state.fieldIndex<fields.length) return { message:prompts[fields[state.fieldIndex]], conversation:{active:true,state} };
    state.stage="duration"; return { message:"مدت مسابقه چند دقیقه است؟", conversation:{active:true,state} };
  }
  if (state.stage === "duration") {
    const digits=normalized.replace(/[۰-۹]/g,digit=>"۰۱۲۳۴۵۶۷۸۹".indexOf(digit));
    const match=digits.match(/\d{1,3}/); const minutes=match?Number(match[0]):NaN;
    if (!Number.isInteger(minutes)||minutes<5||minutes>180) return { message:"مدت مسابقه را به عددی بین ۵ تا ۱۸۰ دقیقه بگو.", conversation:{active:true,state} };
    state.setup.durationMinutes=minutes; state.stage="review"; const v=state.setup;
    return { message:"تنظیمات مسابقه آماده است:\nتیم شما: "+v.teamName+"، پیراهن "+v.teamJersey+"، شورت "+v.teamShorts+"\nحریف: "+v.opponentName+"، پیراهن "+v.opponentJersey+"، شورت "+v.opponentShorts+"\nمدت: "+minutes+" دقیقه\nآیا این تنظیمات را تأیید می‌کنی؟", conversation:{active:true,state} };
  }
  if (state.stage === "review") {
    if (!yes) return { message:"برای ادامه، بگو «تأیید» یا «لغو».", conversation:{active:true,state} };
    return {
      message:"تنظیمات مسابقه تأیید شد. برای بررسی اولیه، اجازه استفاده از دوربین و حسگر را از میزبان می‌گیرم. این نسخه یک تصویر ثابت و نمونه کوتاه حسگر می‌گیرد؛ تحلیل پیوسته و زنده مسابقه هنوز فعال نیست.",
      conversation:{active:true,state:{stage:"initial-analysis",setup:state.setup}},
      hardwareRequests:[
        ...(trainingCameraPreference
          ? [{capability:"camera.capture",operation:"analyzeObjects",arguments:{lens:"back"}}]
          : []),
        {capability:"sensors.gyroscope",operation:"sample",arguments:{count:12}}
      ]
    };
  }
  return { message:"وضعیت مکالمه مسابقه معتبر نیست؛ دوباره «شروع مسابقه» را بگو.", conversation:{active:false} };
}

// The Android host invokes only this narrow, JSON-in/JSON-out command API.
globalThis.MichaelPlugin = Object.freeze({
  onCommand(input) {
    applyPluginSettings(input?.context?.settings);
    if (!input || typeof input.commandId !== "string") {
      return { message: "فرمان افزونه معتبر نیست." };
    }
    if (input.commandId === "match.start") return { message:"منظورت این است که مسابقه فوتبال شروع می‌شود؟", conversation:{active:true,state:{stage:"confirm",setup:{}}} };
    if (input.commandId === "coach.start") {
      const plan = getTrainingPlan(trainingLevel);
      const drills = plan.drills.map((item, index) =>
        (index + 1) + ". " + item.name + " — " + item.minutes + " دقیقه"
      ).join("\n");
      return {
        message: plan.title + " (" + plan.level + ")\n" +
          "گرم‌کردن: " + plan.warmupMinutes + " دقیقه\n" +
          drills + "\nمدت کل: " + plan.totalMinutes + " دقیقه"
      };
    }
    if (input.commandId === "coach.review") {
      return {
        hardwareRequests: [
          ...(trainingCameraPreference
            ? [{
                capability: "camera.capture",
                operation: "analyzeObjects",
                arguments: { lens: "back" }
              }]
            : []),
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

  onContext(input) {
    const text = String(input?.message || "").toLowerCase();
    if (!["فوتبال", "فوتبالیست", "تمرین", "توپ", "مسابقه"].some(topic => text.includes(topic))) return null;
    return { context: "راهنمای تخصصی مربی فوتبال: برای توصیه تمرینی ابتدا سطح، هدف، فضای تمرین و تجهیزات موجود را در نظر بگیر؛ بدون این اطلاعات برنامه عمومی و ایمن بده. هر جلسه را با گرم‌کردن تدریجی آغاز کن و شدت را متناسب با سطح تنظیم کن. تمرین‌های کنترل توپ، پاس، دریبل، تغییر جهت و تصمیم‌گیری را مرحله‌ای و با استراحت کافی ترکیب کن. درد، سرگیجه یا خستگی غیرعادی نشانه توقف تمرین است. از داده ژیروسکوپ گوشی به‌عنوان سنجش قطعی عملکرد بدن یا تکنیک بازیکن یاد نکن. تشخیص توپ و بازیکن از دوربین فقط وقتی معتبر است که سرویس بینایی میزبان واقعاً نتیجه ساختاریافته و تأییدشده ارائه کند؛ در غیر این صورت عدم دسترسی را شفاف اعلام کن." };
  },
  onSettingChanged(input) {
    if (input?.settingId === "training.level") {
      if (!Object.prototype.hasOwnProperty.call(LEVELS, input.value)) {
        return { accepted: false, message: "سطح تمرین انتخاب‌شده معتبر نیست." };
      }
      trainingLevel = input.value;
      return { accepted: true, value: trainingLevel, message: "سطح تمرین مربی فوتبال به‌روزرسانی شد." };
    }
    if (input?.settingId === "training.cameraConsent") {
      if (typeof input.value !== "boolean") {
        return { accepted: false, message: "مقدار اجازه دوربین باید روشن یا خاموش باشد." };
      }
      trainingCameraPreference = input.value;
      return {
        accepted: true,
        value: trainingCameraPreference,
        message: trainingCameraPreference
          ? "ترجیح استفاده از دوربین ثبت شد؛ مجوز سیستم‌عامل و تأیید هر عملیات همچنان جداگانه لازم است."
          : "ترجیح استفاده از دوربین خاموش شد."
      };
    }
    return { accepted: false, message: "این تنظیم توسط افزونه پشتیبانی نمی‌شود." };
  },
  onHomeAction(input) {
    applyPluginSettings(input?.settings);
    if (input?.contributionId !== "training.summary" ||
        input?.source !== "footballer.training.summary" ||
        !["training.summary", "training.summary.refresh"].includes(input?.actionId)) return null;
    const summary = getHomeSummary({ level: trainingLevel });
    const plan = getTrainingPlan(trainingLevel);
    const drills = plan.drills.map((item, index) =>
      (index + 1) + ". " + item.name + " — " + item.minutes + " دقیقه"
    ).join("\n");
    return {
      message: summary.title + "\nسطح: " + summary.subtitle +
        "\nگرم‌کردن: " + plan.warmupMinutes + " دقیقه\n" + drills +
        "\nبرای شروع، در همین گفت‌وگو بگو «تمرین فوتبال را شروع کن»."
    };
  },
  onConversationMessage(input) {
    applyPluginSettings(input?.settings);
    return matchConversation(input);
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
    return { message: lines.join("\n"), conversation: { active: false } };
  }
});
