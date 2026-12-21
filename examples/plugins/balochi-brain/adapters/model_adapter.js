// Adapter protocol 1.0: synchronous JSON transformation only.
// This file does not load weights or execute a model. The host's trusted
// native runtime driver performs inference after compatibility/readiness checks.
globalThis.MichaelModelAdapter = Object.freeze({
  prepare(input) {
    const instruction =
      "نقش‌ها: کاربر آموزگار بلوچی است و مایکل زبان‌آموز. " +
      "گونه هدف بلوچی مکرانی است. فقط از داده‌های تأییدشده استفاده کن؛ " +
      "اگر داده کافی نیست، از آموزگار سؤال کن و واژه یا قاعده نساز.\n\n";
    return {
      modelId: input.modelId,
      prompt: instruction + input.prompt,
      options: input.options
    };
  }
});
