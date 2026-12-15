/*
 * Michael Footballer Plugin 0.2.0
 * Match-scoped player controls, coach overrides and manual match bookkeeping.
 * No autonomous drive loop or physical kicking is enabled in this release.
 */
(() => {
  const DRIVE = Object.freeze({
    forward: Object.freeze({ left: 15, right: 15 }),
    reverse: Object.freeze({ left: -12, right: -12 }),
    left: Object.freeze({ left: -12, right: 12 }),
    right: Object.freeze({ left: 12, right: -12 }),
    stop: Object.freeze({ left: 0, right: 0 })
  });
  const COLORS = Object.freeze({
    blue: "آبی", red: "قرمز", yellow: "زرد", green: "سبز",
    white: "سفید", black: "مشکی", orange: "نارنجی", purple: "بنفش"
  });
  let match = null;
  let controllerReady = false;
  let cameraReady = false;

  function request(capability, operation, args = {}) {
    return { capability, operation, arguments: args };
  }
  function answer(message, extra = {}) {
    return { plugin: "footballer", message, ...extra };
  }
  function movement(direction, label) {
    return {
      hardwareRequests: [request("robot.motion.request", "drive", DRIVE[direction])],
      message: "درخواست حرکت «" + label + "» ارسال شد. برای توقف، فرمان «فوتبالیست توقف» را بگو.",
      action: direction
    };
  }
  function elapsedSeconds() {
    if (!match) return 0;
    const running = match.runningSince == null ? 0 : Math.max(0, Date.now() - match.runningSince);
    return Math.floor((match.elapsedBeforePauseMs + running) / 1000);
  }
  function formatClock(total) {
    const minutes = Math.floor(total / 60);
    const seconds = total % 60;
    return String(minutes).padStart(2, "0") + ":" + String(seconds).padStart(2, "0");
  }
  function matchStatus() {
    if (!match) return "مسابقه‌ای فعال نیست.";
    const own = match.ownColor ? COLORS[match.ownColor] : "تعیین‌نشده";
    const opponent = match.opponentColor ? COLORS[match.opponentColor] : "تعیین‌نشده";
    return "وضعیت مسابقه: " + (match.phase === "setup" ? "تنظیم اولیه" : "در جریان") +
      "؛ لباس تیم خودی: " + own + "؛ لباس حریف: " + opponent +
      "؛ نتیجه " + match.ownScore + " به " + match.opponentScore +
      "؛ زمان " + formatClock(elapsedSeconds()) +
      "؛ دستور تاکتیکی: " + match.tactic + "؛ " +
      (match.paused ? "فرمان مربی: مکث" : "فرمان مربی: فعال");
  }
  function startMatch() {
    if (match) return answer("یک مسابقه از قبل فعال است. برای شروع مسابقه تازه ابتدا مسابقه فعلی را پایان بده.", { ok: false });
    if (!controllerReady) return answer("مسابقه شروع نشد: اتصال کنترلر، تله‌متری تازه، نگاشت موتور و وضعیت توقف اضطراری هنوز همگی تأیید نشده‌اند. ابتدا «کانکت روبو فوتبال» را اجرا و وضعیت را بررسی کن.", { ok: false, blocked: "controller-not-ready" });
    if (!cameraReady) return answer("مسابقه شروع نشد: دوربین آماده نیست یا مجوز آن تأیید نشده است. بینایی و حرکت تا آماده‌شدن دوربین غیرفعال می‌مانند.", { ok: false, blocked: "camera-not-ready" });
    match = {
      phase: "setup", ownColor: null, opponentColor: null,
      ownScore: 0, opponentScore: 0, elapsedBeforePauseMs: 0,
      runningSince: null, paused: true, tactic: "متعادل",
      coachOverride: null, startedAt: Date.now()
    };
    return answer("مسابقه جدید ایجاد شد. اول رنگ پیراهن تیم خودی را مشخص کن؛ مثلاً بگو «رنگ تیم ما آبی است». این انتخاب فقط برای همین مسابقه ذخیره می‌شود.", { match: true, awaiting: "own-team-color" });
  }
  function setColor(side, color) {
    if (!match || match.phase !== "setup") return answer("برای تعیین رنگ، ابتدا مسابقه جدید را شروع کن.", { ok: false });
    if (side === "own") {
      match.ownColor = color;
      return answer("رنگ تیم خودی " + COLORS[color] + " ثبت شد. حالا رنگ پیراهن تیم حریف را مشخص کن.", { awaiting: "opponent-team-color" });
    }
    if (!match.ownColor) return answer("ابتدا رنگ تیم خودی را مشخص کن.");
    if (match.ownColor === color) return answer("رنگ دو تیم یکسان انتخاب شده است. لطفاً رنگ متفاوتی برای حریف تعیین کن.", { ok: false, awaiting: "opponent-team-color" });
    match.opponentColor = color;
    match.phase = "ready";
    return answer("رنگ تیم حریف " + COLORS[color] + " ثبت شد. تنظیم رنگ‌ها فقط در حافظه همین مسابقه است. برای شروع زمان مسابقه بگو «مربی شروع مسابقه».", { awaiting: null });
  }
  function clockStart() {
    if (!match || match.phase === "setup" || !match.ownColor || !match.opponentColor) return answer("ابتدا مسابقه را شروع و رنگ هر دو تیم را مشخص کن.");
    if (!match.paused) return answer("زمان مسابقه از قبل در حال شمارش است.");
    match.paused = false;
    match.runningSince = Date.now();
    match.phase = "playing";
    return answer("زمان مسابقه شروع شد: " + formatClock(elapsedSeconds()) + ".");
  }
  function clockPause() {
    if (!match || match.paused) return answer("مسابقه در حال شمارش زمان نیست.");
    match.elapsedBeforePauseMs += Math.max(0, Date.now() - match.runningSince);
    match.runningSince = null;
    match.paused = true;
    return answer("زمان مسابقه متوقف شد: " + formatClock(elapsedSeconds()) + ".");
  }
  function endMatch() {
    if (!match) return answer("مسابقه فعالی برای پایان‌دادن وجود ندارد.");
    const summary = "مسابقه پایان یافت؛ نتیجه " + match.ownScore + " به " + match.opponentScore +
      "؛ مدت " + formatClock(elapsedSeconds()) + ". رنگ‌های انتخابی و اطلاعات مسابقه پاک شد.";
    match = null;
    return {
      hardwareRequests: [request("robot.motion.request", "drive", DRIVE.stop)],
      message: summary + " فرمان توقف نیز برای ایمنی به کنترلر ارسال می‌شود.",
      match: false,
      cleared: true
    };
  }
  function score(side) {
    if (!match || match.phase === "setup") return answer("ابتدا مسابقه را شروع و رنگ تیم‌ها را تعیین کن.");
    if (side === "own") match.ownScore++;
    else match.opponentScore++;
    return answer("نتیجه به‌روزرسانی شد: " + match.ownScore + " به " + match.opponentScore +
      ". گل فقط با فرمان صریح مربی ثبت شد؛ هنوز تشخیص خودکار گل فعال نیست.");
  }
  function coachTactic(tactic, label) {
    if (!match) return answer("برای دریافت فرمان تاکتیکی، ابتدا مسابقه را شروع کن.");
    match.tactic = tactic;
    match.coachOverride = Date.now();
    if (tactic === "توقف" || tactic === "مکث") {
      if (!match.paused && match.runningSince != null) {
        match.elapsedBeforePauseMs += Math.max(0, Date.now() - match.runningSince);
      }
      match.paused = true;
      match.runningSince = null;
      return movement("stop", label);
    }
    return answer("فرمان مربی ثبت شد: " + label + ". این فرمان بر حالت تاکتیکی قبلی اولویت دارد؛ حرکت خودکار در این نسخه فعال نیست.");
  }

  globalThis.MichaelPlugin = Object.freeze({
    onCommand(input) {
      if (!input || typeof input.commandId !== "string") return answer("فرمان نامعتبر است.", { ok: false });
      const id = input.commandId;
      if (id.startsWith("footballer.match.color.own.")) return setColor("own", id.split(".").pop());
      if (id.startsWith("footballer.match.color.opponent.")) return setColor("opponent", id.split(".").pop());
      switch (id) {
        case "footballer.connect":
          controllerReady = false;
          cameraReady = false;
          return { hardwareRequests: [request("bluetooth.connect", "connect"), request("bluetooth.connect", "telemetry"), request("camera.capture", "prepare")], message: "درخواست اتصال کنترلر و آماده‌سازی دوربین ارسال شد؛ هیچ موتوری روشن نمی‌شود." };
        case "footballer.status":
          return { hardwareRequests: [request("bluetooth.connect", "status"), request("bluetooth.connect", "telemetry")], message: matchStatus() };
        case "footballer.forward": return movement("forward", "حرکت رو به جلو");
        case "footballer.reverse": return movement("reverse", "حرکت رو به عقب");
        case "footballer.left": return movement("left", "چرخش به چپ");
        case "footballer.right": return movement("right", "چرخش به راست");
        case "footballer.stop": return movement("stop", "توقف");
        case "footballer.match.start": return startMatch();
        case "footballer.match.end": return endMatch();
        case "footballer.match.status": return answer(matchStatus());
        case "footballer.match.clock.start": return clockStart();
        case "footballer.match.clock.pause": return clockPause();
        case "footballer.match.score.own": return score("own");
        case "footballer.match.score.opponent": return score("opponent");
        case "footballer.coach.attack": return coachTactic("حمله", "حمله");
        case "footballer.coach.defend": return coachTactic("دفاع", "دفاع");
        case "footballer.coach.hold": return coachTactic("حفظ موقعیت", "حفظ موقعیت");
        case "footballer.coach.pause": return coachTactic("مکث", "مکث");
        case "footballer.coach.resume": return clockStart();
        case "footballer.coach.stop": return coachTactic("توقف", "توقف فوری");
        default: return answer("این فرمان در افزونه ربات فوتبالیست تعریف نشده است.", { ok: false });
      }
    },
    onHardwareResult(input) {
      const results = input && input.context && input.context.hardwareResults;
      if (!Array.isArray(results) || results.length === 0) return answer("میزبان نتیجه‌ای از کنترلر دریافت نکرد.");
      const lines = results.map(result => {
        if (!result || result.ok !== true) return "عملیات انجام نشد: " + (result && (result.message || result.error) || "خطای نامشخص");
        const data = result.data || {};
        if (result.capability === "bluetooth.connect") {
          controllerReady = data.available === true && data.emergencyStopLatched !== true && data.hardwareMappingVerified === true && data.heartbeatFresh === true;
          if (data.emergencyStopLatched === true) return "توقف اضطراری فعال است؛ حرکت ممنوع است.";
          if (controllerReady) return "کنترلر متصل و تله‌متری معتبر است؛ توقف اضطراری فعال نیست.";
          return data.connected === true || data.available === true ? "کنترلر متصل است، اما تله‌متری تازه یا نگاشت موتور تأیید نشده؛ مسابقه و حرکت خودکار مسدود است." : "کنترلر متصل نیست؛ مسابقه و حرکت خودکار مسدود است.";
        }
        if (result.capability === "camera.capture") {
          cameraReady = data.prepared === true && data.permissionGranted === true && data.cameraAvailable === true;
          return cameraReady
            ? "مجوز دوربین تأیید شد و دوربین آماده است؛ تحلیل زمین و بازیکنان و حرکت خودکار هنوز فعال نشده است."
            : "آماده‌سازی دوربین کامل نشد؛ شروع مسابقه و بینایی فوتبالیست مسدود می‌ماند.";
        }
        if (result.capability === "robot.motion.request") return data.accepted === true ? "درخواست حرکت تحویل کنترلر شد؛ این پاسخ، آزمایش فیزیکی موتور نیست." : "کنترلر فرمان حرکت را نپذیرفت.";
        return "وضعیت کنترلر دریافت شد.";
      });
      return answer(lines.join("\n"), { ok: results.every(item => item && item.ok === true), readiness: { controller: controllerReady, camera: cameraReady, canStartMatch: controllerReady && cameraReady } });
    }
  });
})();
