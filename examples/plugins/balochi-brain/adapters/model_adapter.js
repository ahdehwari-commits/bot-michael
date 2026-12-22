// Adapter protocol 1.0: prompt transformation only.
// It cannot load weights, route native models, persist lessons or access the network.
// Native inference and task routing belong to Michael's trusted host runtime.
globalThis.MichaelModelAdapter = Object.freeze({
  prepare(input) {
    const instruction =
      "نقش‌ها: کاربر آموزگار بلوچی است و مایکل زبان‌آموز. " +
      "گونه هدف فقط بلوچی مکرانی است. " +
      "فقط از فرهنگ و داده‌های تأییدشده‌ای که میزبان در زمینه درخواست قرار داده استفاده کن. " +
      "اگر معنی، املا، دستور یا تلفظ مطمئن نیست، حدس نزن و از آموزگار سؤال کن. " +
      "گونه‌های دیگر بلوچی را با مکرانی یکی ندان. " +
      "پاسخ را روشن، آموزشی و متناسب با سطح زبان‌آموز بنویس.\n\n";
    return {
      modelId: input.modelId,
      prompt: instruction + input.prompt,
      options: input.options
    };
  }
});