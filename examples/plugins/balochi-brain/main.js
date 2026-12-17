/*
 * Michael Balochi Brain plugin — workflow and local knowledge layer.
 *
 * Important boundary:
 * This JavaScript plugin is NOT itself an LLM and cannot load native model
 * weights. It deliberately never calls the host/cloud LLM. The native host
 * must provide the local inference bridge before generative replies are enabled.
 * Until then, this plugin supports a transparent teacher-confirmed lexicon
 * workflow and clearly reports that the local model runtime is unavailable.
 */
const PLUGIN_ID = "org.michael.plugins.balochibrain";
const MAX_ENTRIES = 5000;
const MAX_TEXT = 1200;

const clean = (value, max = MAX_TEXT) => String(value ?? "").trim().slice(0, max);
const normalize = value => clean(value).toLocaleLowerCase("fa-IR")
  .replace(/[\u064B-\u065F\u0670]/g, "")
  .replace(/[ي]/g, "ی").replace(/[ك]/g, "ک")
  .replace(/[؟?!،,.؛:]/g, " ").replace(/\s+/g, " ").trim();

function initialState() {
  return {
    kind: "balochi-brain",
    version: 1,
    active: true,
    dialect: "مکرانی",
    script: "عربی-فارسی",
    stage: "chat",
    pending: null,
    knowledge: [],
    turns: 0
  };
}

function validState(value) {
  if (!value || value.kind !== "balochi-brain") return initialState();
  return {
    ...initialState(),
    ...value,
    knowledge: Array.isArray(value.knowledge)
      ? value.knowledge.filter(x => x && typeof x === "object").slice(0, MAX_ENTRIES)
      : []
  };
}

function start() {
  const state = initialState();
  return {
    message:
      "حالت بلوچی مکرانی فعال شد. من در این نشست فقط از دانش محلیِ تأییدشده استفاده می‌کنم. " +
      "موتور مولد مستقل هنوز باید از طریق پل بومی اندروید نصب و متصل شود؛ بنابراین وانمود نمی‌کنم که مدل زبانی آماده است. " +
      "می‌توانی بگویی «به من یاد بده: ...» تا یک جمله را برای بررسی و تأیید ثبت کنیم، یا «وضعیت مغز بلوچی» را بپرسی.",
    conversation: { active: true, state }
  };
}

function status(state) {
  return {
    message:
      "وضعیت افزونه مغز بلوچی: فعال؛ گویش: " + state.dialect +
      "؛ خط: " + state.script +
      "؛ داده‌های تأییدشده: " + state.knowledge.length +
      "؛ موتور مولد محلی: هنوز به میزبان متصل نشده است. " +
      "هیچ درخواست ابری یا API برای جبران این کمبود ارسال نمی‌شود.",
    conversation: { active: true, state }
  };
}

function lookup(state, query) {
  const q = normalize(query);
  if (!q) return [];
  return state.knowledge
    .map((entry, index) => ({ entry, index, score:
      [entry.balochi, entry.persian, entry.example]
        .filter(Boolean)
        .reduce((score, value) => score + (normalize(value).includes(q) || q.includes(normalize(value)) ? 1 : 0), 0)
    }))
    .filter(item => item.score > 0)
    .sort((a, b) => b.score - a.score)
    .slice(0, 5);
}

function handleMessage(input) {
  const state = validState(input && input.state);
  const raw = clean(input && input.message);
  const text = normalize(raw);
  state.turns += 1;

  if (/^(پایان بلوچی|خروج از حالت بلوچی|برگرد به فارسی)$/.test(text)) {
    return {
      message: "نشست بلوچی پایان یافت. گفت‌وگوی عادی مایکل ادامه پیدا می‌کند.",
      conversation: { active: false }
    };
  }

  if (/^(وضعیت مغز بلوچی|وضعیت افزونه|مدل بلوچی نصب است)$/.test(text)) {
    return status(state);
  }

  if (state.pending) {
    if (/^(تأیید|تایید|درسته|درست است|ثبت کن)$/.test(text)) {
      const item = state.pending;
      state.pending = null;
      if (state.knowledge.length >= MAX_ENTRIES) {
        return { message: "ظرفیت دانش محلی پر شده است؛ مورد جدید ذخیره نشد.", conversation: { active: true, state } };
      }
      const duplicate = state.knowledge.some(x =>
        normalize(x.persian) === normalize(item.persian) &&
        normalize(x.balochi) === normalize(item.balochi));
      if (!duplicate) state.knowledge.push({ ...item, confirmedAt: Date.now(), source: "teacher-confirmed" });
      return {
        message: duplicate
          ? "این جفت واژه قبلاً در دانش محلی تأیید شده است."
          : "ثبت شد. این نمونه اکنون در دانش محلی همین افزونه ذخیره است و برای بازیابی در نشست‌های بعدی باید میزبان، ذخیره‌سازی پایدار افزونه را فعال کند.",
        conversation: { active: true, state }
      };
    }
    if (/^(لغو|نه|اشتباهه|اشتباه است)$/.test(text)) {
      state.pending = null;
      return { message: "ثبت لغو شد؛ هیچ داده‌ای به دانش اضافه نشد.", conversation: { active: true, state } };
    }
    return {
      message: "برای ذخیره این نمونه «تأیید» و برای رد آن «لغو» را بگو. تا تأیید تو انجام نشود چیزی ذخیره نمی‌شود.",
      conversation: { active: true, state }
    };
  }

  const teach = raw.match(/^به من یاد بده\s*[:：]\s*(.+?)\s*(?:=|→|؛|؛)\s*(.+)$/);
  if (teach) {
    state.pending = {
      persian: clean(teach[1], 160),
      balochi: clean(teach[2], 160),
      dialect: state.dialect,
      script: state.script
    };
    return {
      message: "برای بررسی ثبت، این نمونه را آماده کردم:\nفارسی: " +
        state.pending.persian + "\nبلوچی " + state.dialect + ": " +
        state.pending.balochi + "\nاگر درست است «تأیید» و اگر نه «لغو» را بگو.",
      conversation: { active: true, state }
    };
  }

  const found = lookup(state, raw);
  if (found.length) {
    return {
      message: "در دانش تأییدشده محلی این موارد را پیدا کردم:\n" +
        found.map(x => (x.index + 1) + ") " + x.entry.persian + " = " + x.entry.balochi).join("\n") +
        "\nاین بازیابی از داده‌های تأییدشده است، نه تولید آزاد مدل زبانی.",
      conversation: { active: true, state }
    };
  }

  return {
    message:
      "پیامت را دریافت کردم، اما هنوز موتور زبانی مولدِ مستقل بلوچی به میزبان مایکل متصل نیست و نمونه تأییدشده مرتبطی هم در دانش محلی پیدا نکردم. " +
      "برای حفظ آفلاین‌بودن، سؤال را به API یا مدل ابری نمی‌فرستم و پاسخ ساختگی نمی‌سازم. " +
      "برای آموزش یک نمونه بنویس: «به من یاد بده: فارسی = بلوچی»",
    conversation: { active: true, state }
  };
}

function onCommand(input) {
  const id = input && input.commandId;
  if (id === "balochi.brain.start") return start();
  if (id === "balochi.brain.status") return status(initialState());
  return { message: "فرمان مغز بلوچی شناخته نشد." };
}

function onConversationMessage(input) {
  return handleMessage(input || {});
}

function onUpgrade(input) {
  const old = input && input.conversationState;
  return {
    settings: {},
    conversationState: old && old.kind === "balochi-brain" ? validState(old) : null
  };
}

globalThis.MichaelPlugin = Object.freeze({
  onCommand,
  onConversationMessage,
  onUpgrade
});
