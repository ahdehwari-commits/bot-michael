/*
 * Michael RoboFootball plugin v0.1.0
 * Main-chat workflow + guarded BLE robot intents.
 * No direct native, BLE, camera, filesystem or network access from JS.
 */

const COLOR_ALIASES = Object.freeze({
  "سرخ": "قرمز", "red": "قرمز", "قرمز": "قرمز",
  "blue": "آبی", "آبی": "آبی",
  "white": "سفید", "سفید": "سفید",
  "black": "مشکی", "سیاه": "مشکی", "مشکی": "مشکی",
  "yellow": "زرد", "زرد": "زرد",
  "green": "سبز", "سبز": "سبز",
  "orange": "نارنجی", "نارنجی": "نارنجی",
  "purple": "بنفش", "بنفش": "بنفش"
});
const FIELDS = Object.freeze([
  ["teamName", "نام تیم شما چیست؟"],
  ["teamJersey", "رنگ پیراهن تیم شما چیست؟"],
  ["teamShorts", "رنگ شورت تیم شما چیست؟"],
  ["opponentName", "نام تیم حریف چیست؟"],
  ["opponentJersey", "رنگ پیراهن تیم حریف چیست؟"],
  ["opponentShorts", "رنگ شورت تیم حریف چیست؟"]
]);

function normalize(value) {
  return String(value || "").trim().toLocaleLowerCase()
    .replace(/[\s\u200c\u200f]/g, "");
}
function colorKey(value) {
  const key = normalize(value);
  return COLOR_ALIASES[key] || key;
}
function isYes(value) {
  return /^(بله|آره|اره|تایید|تأیید|درسته|ادامه|بزن بریم)$/u.test(
    String(value || "").trim().replace(/[،.!؟?]+/g, "")
  );
}
function isNo(value) {
  return /^(نه|خیر|لغو|بیخیال|بی‌خیال)$/u.test(
    String(value || "").trim().replace(/[،.!؟?]+/g, "")
  );
}
function parseMinutes(value) {
  const digits = String(value || "").replace(/[۰-۹]/g, d => "۰۱۲۳۴۵۶۷۸۹".indexOf(d));
  const found = digits.match(/\d{1,3}/);
  const minutes = found ? Number(found[0]) : NaN;
  return Number.isInteger(minutes) && minutes >= 5 && minutes <= 180 ? minutes : null;
}
function active(state) {
  return { active: true, state };
}
function inactive() {
  return { active: false };
}
function connectRequests() {
  return [
    { capability: "bluetooth.connect", operation: "connect", arguments: {} },
    { capability: "bluetooth.connect", operation: "telemetry", arguments: {} }
  ];
}
function robotReady(results) {
  const connection = results.find(x => x?.capability === "bluetooth.connect" && x?.data?.connected === true);
  const telemetry = results.find(x => x?.capability === "bluetooth.connect" && x?.data?.available === true);
  const data = telemetry?.data;
  return Boolean(connection && telemetry && data.linkConnected === true &&
    data.heartbeatFresh === true && data.hardwareMappingVerified === true &&
    data.emergencyStopLatched === false);
}
function matchConversation(input) {
  const state = input?.state && typeof input.state === "object"
    ? { ...input.state, setup: { ...(input.state.setup || {}) } }
    : { stage: "confirm", setup: {} };
  const message = String(input?.message || "").trim();
  const clean = message.replace(/[،.!؟?]+/g, " ").replace(/\s+/g, " ").trim();

  if (isNo(clean)) {
    return { message: "مسابقه لغو شد؛ هیچ فرمان حرکتی ارسال نشد.", conversation: inactive() };
  }

  if (state.stage === "confirm") {
    if (!isYes(clean)) {
      return { message: "برای شروع تنظیمات مسابقه، بگو «بله»؛ برای انصراف بگو «لغو».", conversation: active(state) };
    }
    state.stage = "collect";
    state.fieldIndex = 0;
    state.setup = {};
    return { message: FIELDS[0][1], conversation: active(state) };
  }

  if (state.stage === "collect") {
    const field = FIELDS[state.fieldIndex];
    if (!field) return { message: "اطلاعات مسابقه ناقص است؛ دوباره «شروع مسابقه» را بگو.", conversation: inactive() };
    if (!message || message.length > 80) {
      return { message: "لطفاً یک پاسخ معتبر و کوتاه بده. " + field[1], conversation: active(state) };
    }
    if (field[0] === "opponentJersey" &&
        colorKey(message) === colorKey(state.setup.teamJersey)) {
      return {
        message: "رنگ پیراهن دو تیم نباید یکسان باشد. رنگ متفاوتی برای تیم حریف انتخاب کن.",
        conversation: active(state)
      };
    }
    state.setup[field[0]] = message;
    state.fieldIndex += 1;
    if (state.fieldIndex < FIELDS.length) {
      return { message: FIELDS[state.fieldIndex][1], conversation: active(state) };
    }
    state.stage = "duration";
    return { message: "مدت مسابقه چند دقیقه باشد؟ (۵ تا ۱۸۰ دقیقه)", conversation: active(state) };
  }

  if (state.stage === "duration") {
    const minutes = parseMinutes(clean);
    if (minutes == null) {
      return { message: "مدت مسابقه را به عددی بین ۵ تا ۱۸۰ دقیقه بگو.", conversation: active(state) };
    }
    state.setup.durationMinutes = minutes;
    state.stage = "review";
    const v = state.setup;
    return {
      message: "تنظیمات روبو فوتبال:\n" +
        "تیم شما: " + v.teamName + " | پیراهن: " + v.teamJersey + " | شورت: " + v.teamShorts + "\n" +
        "تیم حریف: " + v.opponentName + " | پیراهن: " + v.opponentJersey + " | شورت: " + v.opponentShorts + "\n" +
        "مدت مسابقه: " + minutes + " دقیقه\n" +
        "آیا تنظیمات را تأیید می‌کنی تا مایکل برای اتصال BLE ربات اقدام کند؟",
      conversation: active(state)
    };
  }

  if (state.stage === "review") {
    if (!isYes(clean)) {
      return { message: "برای تأیید تنظیمات بگو «تأیید» یا برای لغو بگو «لغو».", conversation: active(state) };
    }
    state.stage = "connecting";
    return {
      message: "تنظیمات تأیید شد. اکنون درخواست اتصال BLE و بررسی وضعیت ایمنی کنترلر ارسال می‌شود؛ هنوز هیچ حرکتی به ربات فرمان داده نمی‌شود.",
      conversation: active(state),
      hardwareRequests: connectRequests()
    };
  }

  if (state.stage === "blocked") {
    if (/^(اتصال مجدد|دوباره وصل شو|تلاش دوباره)$/u.test(clean)) {
      state.stage = "connecting";
      return {
        message: "درخواست اتصال مجدد BLE ارسال شد؛ تا تأیید ایمنی هیچ حرکتی انجام نمی‌شود.",
        conversation: active(state),
        hardwareRequests: connectRequests()
      };
    }
    return { message: "ربات هنوز آماده مسابقه نیست. برای تلاش دوباره بگو «اتصال مجدد» یا برای خروج «لغو».", conversation: active(state) };
  }

  if (state.stage === "ready") {
    if (/^(وضعیت|وضعیت ربات|وضعیت مسابقه)$/u.test(clean)) {
      return { message: "ربات متصل و بررسی ایمنی اولیه موفق بوده است. برای حرکت، فرمان مشخص بده؛ هر حرکت نیازمند تأیید جداگانه است.", conversation: active(state) };
    }
    if (/^(حرکت به جلو|جلو برو|ربات جلو برو)$/u.test(clean)) {
      state.stage = "motion-confirm";
      state.pendingMotion = { left: 18, right: 18 };
      return { message: "درخواست حرکت کوتاه رو به جلو آماده است. فقط در صورت خالی بودن مسیر و آماده بودن زمین، بگو «تأیید حرکت».", conversation: active(state) };
    }
    if (/^(توقف|ایست|ربات بایست)$/u.test(clean)) {
      return {
        message: "درخواست توقف به کنترلر ارسال می‌شود.",
        conversation: active(state),
        hardwareRequests: [{ capability: "robot.motion.request", operation: "drive", arguments: { left: 0, right: 0 } }]
      };
    }
    if (/^(اتصال را قطع کن|قطع اتصال)$/u.test(clean)) {
      state.stage = "blocked";
      return {
        message: "درخواست قطع اتصال ربات ارسال شد.",
        conversation: active(state),
        hardwareRequests: [{ capability: "bluetooth.connect", operation: "disconnect", arguments: {} }]
      };
    }
    return { message: "مسابقه تنظیم شده است. بگو «وضعیت ربات»، «حرکت به جلو» یا «توقف».", conversation: active(state) };
  }

  if (state.stage === "motion-confirm") {
    if (!/^تأیید حرکت$|^تایید حرکت$/u.test(clean)) {
      return { message: "حرکت انجام نمی‌شود. اگر مسیر امن است دقیقاً بگو «تأیید حرکت» یا بگو «لغو».", conversation: active({ ...state, stage: "ready", pendingMotion: null }) };
    }
    const motion = state.pendingMotion;
    if (!motion || !Number.isInteger(motion.left) || !Number.isInteger(motion.right)) {
      return { message: "درخواست حرکت معتبر نیست؛ به حالت آماده برگشتم.", conversation: active({ ...state, stage: "ready", pendingMotion: null }) };
    }
    state.stage = "ready";
    state.pendingMotion = null;
    return {
      message: "فرمان حرکت کوتاه به میزبان ایمن مایکل تحویل داده می‌شود.",
      conversation: active(state),
      hardwareRequests: [{
        capability: "robot.motion.request",
        operation: "drive",
        arguments: motion
      }]
    };
  }

  return { message: "وضعیت مسابقه معتبر نیست؛ دوباره «شروع مسابقه» را بگو.", conversation: inactive() };
}

globalThis.MichaelPlugin = Object.freeze({
  onCommand(input) {
    const id = input?.commandId;
    if (id === "match.start") {
      return {
        message: "می‌خواهی مسابقه روبو فوتبال را شروع کنیم؟",
        conversation: active({ stage: "confirm", setup: {} })
      };
    }
    if (id === "robot.status") {
      return {
        message: "وضعیت اتصال ربات بررسی می‌شود.",
        hardwareRequests: [
          { capability: "bluetooth.connect", operation: "status", arguments: {} },
          { capability: "bluetooth.connect", operation: "telemetry", arguments: {} }
        ]
      };
    }
    return { message: "این فرمان در افزونه روبو فوتبال تعریف نشده است." };
  },

  onConversationMessage(input) {
    return matchConversation(input);
  },

  onHardwareResult(input) {
    const results = input?.context?.hardwareResults;
    if (!Array.isArray(results)) return { message: "پاسخ سخت‌افزار معتبر نیست." };
    const state = input?.context?.conversationState || null;
    const connection = results.find(x => x?.capability === "bluetooth.connect" && x?.data?.connected === true);
    const telemetry = results.find(x => x?.capability === "bluetooth.connect" && x?.data?.available === true);

    // A match workflow's connection handshake is handled from the persisted state
    // supplied by the host in the follow-up callback. Never infer readiness from
    // a successful scan or a connected flag alone.
    if (input?.context?.workflowStage === "connecting") {
      if (robotReady(results)) {
        return {
          message: "ربات از طریق BLE متصل شد و ضربان ارتباط، نگاشت سخت‌افزار و وضعیت توقف اضطراری تأیید شد. مسابقه آماده است؛ برای ایمنی هیچ حرکتی خودکار انجام نمی‌دهم. برای حرکت کوتاه بگو «حرکت به جلو» و سپس آن را جداگانه تأیید کن.",
          conversation: active({ stage: "ready", setup: input.context.setup || {} })
        };
      }
      return {
        message: "ربات هنوز آماده مسابقه نیست. اتصال یا تله‌متری معتبر کامل نشد، یا وضعیت ایمنی/نگاشت سخت‌افزار تأیید نشد. موتور را فعال نکردم. پس از بررسی کنترلر بگو «اتصال مجدد».",
        conversation: active({ stage: "blocked", setup: input.context.setup || {} })
      };
    }

    if (connection || telemetry) {
      const connected = connection?.data?.connected === true;
      const safe = telemetry?.data?.available === true &&
        telemetry.data.linkConnected === true &&
        telemetry.data.heartbeatFresh === true &&
        telemetry.data.hardwareMappingVerified === true &&
        telemetry.data.emergencyStopLatched === false;
      return {
        message: connected && safe
          ? "BLE متصل است و تله‌متری ایمنی معتبر است."
          : "اتصال یا وضعیت ایمنی ربات هنوز تأیید نشده است؛ فرمان حرکتی صادر نکن.",
      };
    }

    const motion = results.find(x => x?.capability === "robot.motion.request");
    if (motion) {
      return {
        message: motion.ok === true && motion.data?.accepted === true
          ? "کنترلر فرمان را پذیرفت. اجرای واقعی حرکت باید با مشاهده ربات و کنترل توقف اضطراری تأیید شود."
          : "کنترلر فرمان حرکت را نپذیرفت؛ ربات را آماده فرض نکن."
      };
    }
    return { message: "نتیجه سخت‌افزاری دریافت شد؛ وضعیت ربات را دوباره بررسی کن." };
  },

  onContext(input) {
    const text = String(input?.message || "").toLowerCase();
    if (!["روبو فوتبال", "ربات فوتبال", "مسابقه ربات", "تیم حریف", "زمین فوتبال"].some(topic => text.includes(topic))) return null;
    return {
      context: "راهنمای روبو فوتبال: ابتدا نام دو تیم، رنگ پیراهن و شورت و مدت مسابقه را بگیر. رنگ پیراهن دو تیم باید متفاوت باشد. پیش از هر حرکت، اتصال BLE، تازه بودن heartbeat، صحت نگاشت سخت‌افزار و آزاد بودن توقف اضطراری باید از تله‌متری میزبان تأیید شود. هر حرکت باید فرمان صریح و تأیید جداگانه کاربر داشته باشد. در این نسخه تشخیص زنده توپ، بازیکنان، خطوط زمین، دروازه و داوری خودکار هنوز پیاده‌سازی نشده است؛ هرگز نتیجه زنده یا گل را حدس نزن."
    };
  }
});
