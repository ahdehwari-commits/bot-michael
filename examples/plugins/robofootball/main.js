/*
 * Michael RoboFootball plugin v0.3.0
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
    if (/^(بررسی زمین|اسکن زمین|دوربین را فعال کن|زمین را ببین)$/u.test(clean)) {
      state.stage = "vision-scanning";
      return {
        message: "برای یک تصویر ثابت از دوربین پشت گوشی درخواست می‌فرستم؛ تصویر فقط روی گوشی تحلیل می‌شود و هنوز تشخیص تخصصی توپ یا بازیکن آموزش‌دیده نیست.",
        conversation: active(state),
        hardwareRequests: [{ capability: "camera.capture", operation: "analyzeObjects", arguments: { lens: "back" } }]
      };
    }
    const motionCommands = [
      [/^(حرکت به جلو|جلو برو|ربات جلو برو)$/u, { left: 18, right: 18 }, "جلو"],
      [/^(حرکت به عقب|عقب برو)$/u, { left: -15, right: -15 }, "عقب"],
      [/^(حرکت به چپ|به چپ برو|بپیچ چپ)$/u, { left: -12, right: 12 }, "چرخش به چپ"],
      [/^(حرکت به راست|به راست برو|بپیچ راست)$/u, { left: 12, right: -12 }, "چرخش به راست"]
    ];
    const requestedMotion = motionCommands.find(([pattern]) => pattern.test(clean));
    if (requestedMotion) {
      state.stage = "motion-confirm";
      state.pendingMotion = requestedMotion[1];
      state.pendingMotionLabel = requestedMotion[2];
      return { message: "درخواست حرکت کوتاه «" + requestedMotion[2] + "» آماده است. فقط با مسیر خالی و زمین ایمن، دقیقاً بگو «تأیید حرکت».", conversation: active(state) };
    }
    if (/^(توقف|ایست|ربات بایست)$/u.test(clean)) {
      return {
        message: "درخواست توقف به کنترلر ارسال می‌شود.",
        conversation: active(state),
        hardwareRequests: [{ capability: "robot.motion.request", operation: "stop", arguments: {} }]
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
    return { message: "مسابقه تنظیم شده است. فرمان‌ها: «وضعیت ربات»، «بررسی زمین»، «حرکت به جلو/عقب/چپ/راست» یا «توقف».", conversation: active(state) };
  }

  if (state.stage === "motion-confirm") {
    if (!/^تأیید حرکت$|^تایید حرکت$/u.test(clean)) {
      return { message: "حرکت انجام نمی‌شود. اگر مسیر امن است دقیقاً بگو «تأیید حرکت» یا بگو «لغو».", conversation: active({ ...state, stage: "ready", pendingMotion: null }) };
    }
    const motion = state.pendingMotion;
    const motionLabel = state.pendingMotionLabel || "حرکت";
    if (!motion || !Number.isInteger(motion.left) || !Number.isInteger(motion.right)) {
      return { message: "درخواست حرکت معتبر نیست؛ به حالت آماده برگشتم.", conversation: active({ ...state, stage: "ready", pendingMotion: null }) };
    }
    state.stage = "ready";
    state.pendingMotion = null;
    state.pendingMotionLabel = null;
    return {
      message: "فرمان حرکت کوتاه «" + motionLabel + "» به میزبان ایمن مایکل تحویل داده می‌شود.",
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


// Deterministic offline 2D match simulation. It never sends hardware commands.
const SIM = Object.freeze({ width: 100, height: 60, stepSeconds: 1, maxSteps: 10800 });
function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)); }
function newSimulation(options = {}) {
  const mins = Number.isInteger(options.durationMinutes) && options.durationMinutes >= 1 && options.durationMinutes <= 180 ? options.durationMinutes : 5;
  const count = Number.isInteger(options.playersPerTeam) ? clamp(options.playersPerTeam, 2, 5) : 3;
  const makeTeam = (id, name, direction) => ({
    id, name, direction,
    players: Array.from({ length: count }, (_, index) => {
      const role = index === 0 ? "goalkeeper" : index === 1 ? "attacker" : index === 2 ? "defender" : "support";
      const x = id === "home" ? (role === "goalkeeper" ? 8 : 22 + index * 5) : (role === "goalkeeper" ? 92 : 78 - index * 5);
      const y = count === 2 ? (index === 0 ? 30 : 30) : 12 + index * (36 / Math.max(1, count - 1));
      return { id: id[0] + (index + 1), role, x, y };
    })
  });
  return {
    status: "running", elapsedSeconds: 0, durationSeconds: mins * 60,
    score: { home: 0, away: 0 }, field: { width: SIM.width, height: SIM.height, goalWidth: 14 },
    coordination: { mode: "team-support", playersPerTeam: count, assignment: "nearest-player-chases; others-cover-lanes" },
    ball: { x: 50, y: 30, vx: 0, vy: 0 },
    teams: [makeTeam("home", options.homeName || "شاهین", 1), makeTeam("away", options.awayName || "حریف", -1)],
    events: [{ type: "kickoff", at: 0 }]
  };
}
function movePlayer(p, target, speed) {
  const dx = target.x - p.x, dy = target.y - p.y, len = Math.hypot(dx, dy) || 1, d = Math.min(speed, len);
  p.x = clamp(p.x + dx / len * d, 2, 98); p.y = clamp(p.y + dy / len * d, 2, 58);
}
function resetSimBall(s) {
  Object.assign(s.ball, { x: 50, y: 30, vx: 0, vy: 0 });
  for (const t of s.teams) for (const p of t.players) {
    p.x = t.id === "home" ? (p.role === "goalkeeper" ? 8 : 28) : (p.role === "goalkeeper" ? 92 : 72);
    p.y = p.role === "goalkeeper" ? 30 : (p.id.endsWith("2") ? 24 : 40);
  }
}
function advanceSimulation(s) {
  if (!s || s.status !== "running") return s;
  if (s.elapsedSeconds >= s.durationSeconds || s.elapsedSeconds >= SIM.maxSteps) {
    s.status = "finished"; s.events.push({ type: "full-time", at: s.elapsedSeconds }); return s;
  }
  s.elapsedSeconds++;
  const b = s.ball;
  for (const t of s.teams) {
    const fielders = t.players.filter(p => p.role !== "goalkeeper");
    const chaser = fielders.reduce((a, p) => Math.hypot(p.x-b.x,p.y-b.y) < Math.hypot(a.x-b.x,a.y-b.y) ? p : a, fielders[0]);
    movePlayer(chaser, b, 1.15);
    const keeper = t.players.find(p => p.role === "goalkeeper");
    movePlayer(keeper, { x: t.id === "home" ? 7 : 93, y: clamp(b.y, 8, 52) }, 0.55);
    for (const support of fielders) {
      if (support === chaser) continue;
      const lane = Number(support.id.slice(1)) - 2;
      movePlayer(support, {
        x: clamp(b.x - t.direction * (9 + lane * 5), 10, 90),
        y: clamp(b.y + (lane % 2 === 0 ? 8 : -8) * (lane + 1), 5, 55)
      }, 0.65);
    }
    if (Math.hypot(chaser.x-b.x,chaser.y-b.y) < 2.2 && Math.hypot(b.vx,b.vy) < 2.5) {
      b.vx = t.direction * 3.1; b.vy = (30-b.y)*0.06;
      s.events.push({ type: "shot", team: t.id, at: s.elapsedSeconds });
    }
  }
  b.x += b.vx; b.y += b.vy; b.vx *= 0.94; b.vy *= 0.94;
  if (b.y < 1 || b.y > 59) { b.y = clamp(b.y,1,59); b.vy *= -0.75; }
  if (b.x <= 0 && Math.abs(b.y-30) <= 7) {
    s.score.away++; s.events.push({ type: "goal", team: "away", at: s.elapsedSeconds }); resetSimBall(s);
  } else if (b.x >= 100 && Math.abs(b.y-30) <= 7) {
    s.score.home++; s.events.push({ type: "goal", team: "home", at: s.elapsedSeconds }); resetSimBall(s);
  } else if (b.x < 0 || b.x > 100) { b.x = clamp(b.x,0,100); b.vx *= -0.65; }
  if (s.elapsedSeconds >= s.durationSeconds) { s.status = "finished"; s.events.push({ type: "full-time", at: s.elapsedSeconds }); }
  return s;
}
function simulationSummary(s) {
  return "شبیه‌سازی " + (s.status === "running" ? "در حال اجرا" : s.status === "paused" ? "متوقف" : "پایان‌یافته") +
    "\nزمان: " + Math.floor(s.elapsedSeconds/60) + ":" + String(s.elapsedSeconds%60).padStart(2,"0") +
    "\nنتیجه: " + s.teams[0].name + " " + s.score.home + " - " + s.score.away + " " + s.teams[1].name +
    "\nموقعیت توپ: (" + s.ball.x.toFixed(1) + "، " + s.ball.y.toFixed(1) + ")" +
    "\nبازیکنان مجازی: " + s.teams.reduce((n,t)=>n+t.players.length,0) + " | هماهنگی: " + s.coordination.playersPerTeam + " در هر تیم";
}
function simulationMessage(input) {
  const state = { ...(input?.state || {}) }, s = state.simulation, msg = String(input?.message || "").trim();
  if (!s) return { message: "شبیه‌سازی فعال نیست؛ «شروع شبیه‌سازی» را بگو.", conversation: inactive() };
  if (/^(توقف شبیه‌سازی|پایان شبیه‌سازی)$/u.test(msg)) {
    s.status = "paused"; return { message: "شبیه‌سازی متوقف شد.\n"+simulationSummary(s), conversation: active(state) };
  }
  if (/^(ادامه شبیه‌سازی|ادامه بازی)$/u.test(msg) && s.status === "paused") s.status = "running";
  if (/^(گام بعدی|یک ثانیه|یک قدم)$/u.test(msg)) {
    if (s.status !== "running") return { message: "بازی متوقف یا تمام شده است.", conversation: active(state) };
    advanceSimulation(s);
    const ev = s.events[s.events.length-1];
    return { message: simulationSummary(s) + (ev.type==="goal" && ev.at===s.elapsedSeconds ? "\nگل برای "+(ev.team==="home"?s.teams[0].name:s.teams[1].name)+"!" : ""), conversation: active(state) };
  }
  if (/^(وضعیت شبیه‌سازی|نتیجه بازی|نتیجه مسابقه)$/u.test(msg)) return { message: simulationSummary(s), conversation: active(state) };
  if (/^(پایان مسابقه|تمام)$/u.test(msg)) { s.status="finished"; s.events.push({type:"full-time",at:s.elapsedSeconds}); return {message:"مسابقه پایان یافت.\n"+simulationSummary(s),conversation:active(state)}; }
  return { message: "شبیه‌سازی آفلاین فعال است: «گام بعدی»، «وضعیت شبیه‌سازی»، «توقف شبیه‌سازی»، «ادامه شبیه‌سازی» یا «پایان مسابقه».", conversation: active(state) };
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
    if (id === "simulation.start") {
      const simulation = newSimulation(input?.options || {});
      return { message: "مسابقهٔ آزمایشی آفلاین آغاز شد؛ زمین، توپ، دو تیم و ۶ بازیکن مجازی فعال‌اند. برای پیش‌برد زمان بگو «گام بعدی».\\n" + simulationSummary(simulation), conversation: active({ stage: "simulation", simulation }) };
    }
    if (id === "vision.scan") {\n      return { message: "برای تحلیل یک تصویر ثابت از زمین درخواست دوربین می‌فرستم.", conversation: active({ stage: "vision-scanning", setup: {} }), hardwareRequests: [{ capability: "camera.capture", operation: "analyzeObjects", arguments: { lens: "back" } }] };\n    }\n    if (id === "robot.status") {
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
    if (input?.state?.stage === "simulation") return simulationMessage(input);
    return matchConversation(input);
  },
  simulation: Object.freeze({ create: newSimulation, step: advanceSimulation, summary: simulationSummary }),

  onHardwareResult(input) {
    const results = input?.context?.hardwareResults;
    if (!Array.isArray(results)) return { message: "پاسخ سخت‌افزار معتبر نیست." };
    const state = input?.context?.conversationState || null;
    const connection = results.find(x => x?.capability === "bluetooth.connect" && x?.data?.connected === true);
    const telemetry = results.find(x => x?.capability === "bluetooth.connect" && x?.data?.available === true);

    // A match workflow's connection handshake is handled from the persisted state
    // supplied by the host in the follow-up callback. Never infer readiness from
    // a successful scan or a connected flag alone.
    if (input?.context?.workflowStage === "vision-scanning") {
      const camera = results.find(x => x?.capability === "camera.capture");
      if (!camera || camera.ok !== true || !camera.data) {
        return { message: "تصویر زمین دریافت نشد؛ مجوز دوربین، اشغال نبودن دوربین و دسترسی گوشی را بررسی کن. هیچ فرمان حرکتی ارسال نشد.", conversation: active({ stage: "ready", setup: input.context.setup || {} }) };
      }
      const objects = Array.isArray(camera.data.objects) ? camera.data.objects : [];
      const labels = objects.flatMap(object => Array.isArray(object.labels) ? object.labels.map(label => label.text + " (" + Math.round((label.confidence || 0) * 100) + "%)") : []);
      return {
        message: "تحلیل تصویر ثابت انجام شد. اشیای عمومی شناسایی‌شده: " + objects.length +
          (labels.length ? "\\nبرچسب‌ها: " + labels.slice(0, 12).join("، ") : "\\nمدل عمومی برچسب قابل اتکایی ارائه نکرد.") +
          "\\nاین خروجی تشخیص اختصاصی توپ/بازیکن/دروازه نیست؛ برای آن مدل بینایی فوتبال و کالیبراسیون زمین لازم است. تصویر پس از تحلیل از حافظه موقت پاک شد.",
        conversation: active({ stage: "ready", setup: input.context.setup || {} })
      };
    }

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
