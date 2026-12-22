/* Michael Voice Tone Control plugin.
 * Settings are validated here and applied by the trusted native host.
 * Plugin code never receives PCM, file-system, network, or platform access.
 */
const LIMITS = Object.freeze({
  pitch: Object.freeze({ min: -12, max: 12 }),
  rate: Object.freeze({ min: 0.70, max: 1.30 })
});

function validateNumber(value, min, max) {
  return typeof value === "number" && Number.isFinite(value) &&
    value >= min && value <= max;
}

globalThis.MichaelPlugin = Object.freeze({
  onCommand(input) {
    return { message: "برای کنترل دقیق تن صدا، تنظیمات افزونه «کنترل تن صدای مایکل» را باز کن." };
  },
  onTick() { return null; },
  onSettingChanged(input) {
    if (input?.settingId === "pitch.semitones") {
      if (!validateNumber(input.value, LIMITS.pitch.min, LIMITS.pitch.max) ||
          !Number.isInteger(input.value)) {
        return { accepted: false, message: "زیر و بمی باید عدد صحیحی بین ۱۲- تا ۱۲+ باشد." };
      }
      return {
        accepted: true,
        value: input.value,
        message: input.value === 0
          ? "زیر و بمی طبیعی شد؛ مدت گفتار تغییر نمی‌کند."
          : "زیر و بمی مستقل روی " + (input.value > 0 ? "+" : "") +
            input.value + " نیم‌پرده تنظیم شد."
      };
    }
    if (input?.settingId === "speech.rate") {
      if (!validateNumber(input.value, LIMITS.rate.min, LIMITS.rate.max)) {
        return { accepted: false, message: "سرعت گفتار باید بین ۰٫۷۰ تا ۱٫۳۰ باشد." };
      }
      return { accepted: true, value: input.value, message: "سرعت گفتار بدون تغییر زیر و بمی ذخیره شد." };
    }
    return { accepted: false, message: "شناسه تنظیم ناشناخته است." };
  },
  onContext() { return null; }
});
