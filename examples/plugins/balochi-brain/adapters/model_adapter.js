// Michael model-provider adapter, protocol 1.0.
// Pure JSON transformation; native execution is performed by a registered host driver.
(function () {
  "use strict";
  const tasks = {
    dialogue: "با آموزگار بلوچی مکرانی گفتگو کن و در موارد نامطمئن سؤال بپرس.",
    vocabulary: "معنی، املا و تلفظ را فقط بر اساس داده تأییدشده بررسی کن؛ حدس نزن.",
    grammar: "دستور زبان را فقط از مثال‌های تأییدشده استخراج کن و عدم قطعیت را بگو.",
    translation: "ترجمه را با حفظ معنای متن و بدون ساختن واژه ارائه کن.",
    review: "از آموزگار سؤال مرور بپرس؛ پاسخ را پیشاپیش نشان نده."
  };
  function prepare(input) {
    if (!input || typeof input.modelId !== "string" ||
        typeof input.prompt !== "string" || !input.prompt.trim()) {
      throw new Error("Invalid model request");
    }
    if (input.providerId === "org.michael.balochi.general") {
      return { modelId: input.modelId, prompt: input.prompt,
        options: input.options || { maxTokens: 256, temperature: 0.3 } };
    }
    const match = /^\[task:(dialogue|vocabulary|grammar|translation|review)\]\s*/.exec(input.prompt);
    const task = match ? match[1] : "dialogue";
    const prompt = match ? input.prompt.slice(match[0].length) : input.prompt;
    if (!prompt.trim()) throw new Error("Empty task input");
    const options = input.options || {};
    const maxTokens = typeof options.maxTokens === "number" && Number.isFinite(options.maxTokens)
      ? Math.max(1, Math.min(8192, Math.floor(options.maxTokens))) : 256;
    const temperature = typeof options.temperature === "number" && Number.isFinite(options.temperature)
      ? Math.max(0, Math.min(2, options.temperature)) : 0.3;
    return {
      modelId: input.modelId,
      prompt: "کاربر آموزگار و مایکل زبان‌آموز بلوچی مکرانی است. " +
        "فقط داده‌های تأییدشده در زمینه را معتبر بدان. اگر داده کافی نیست از آموزگار بپرس. " +
        "گونه‌های دیگر را با مکرانی یکی ندان. " + tasks[task] + "\n\n" + prompt,
      options: { maxTokens, temperature }
    };
  }
  globalThis.MichaelModelAdapter = Object.freeze({ prepare });
}());
