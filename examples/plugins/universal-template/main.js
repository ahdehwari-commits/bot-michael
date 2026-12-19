/* Michael Host API 1.2.0 plugin starter.
 * No network, filesystem, native handles, or direct hardware access.
 * Callbacks must be synchronous and return JSON-serializable objects.
 */
globalThis.MichaelPlugin = Object.freeze({
  onCommand(input) {
    if (!input || input.commandId !== "example.start") {
      return { message: "فرمان نمونه شناخته نشد." };
    }

    return {
      message: "افزونه نمونه در گفت‌وگوی اصلی مایکل فعال شد. چه کاری انجام دهیم؟",
      conversation: {
        active: true,
        state: { step: "awaiting-task" }
      }
    };
  },

  onConversationMessage(input) {
    const state = input && input.state ? input.state : {};
    const message = String(input && input.message ? input.message : "").trim();

    if (state.step === "awaiting-task" && message.length > 0) {
      return {
        message: "درخواست دریافت شد: " + message.slice(0, 300),
        conversation: { active: false, state: {} }
      };
    }

    return {
      message: "لطفاً درخواستت را بنویس.",
      conversation: { active: true, state: { step: "awaiting-task" } }
    };
  },

  onUpgrade(input) {
    // Preserve known state only; unknown fields are intentionally discarded.
    const old = input && input.conversationState ? input.conversationState : {};
    return {
      conversationState: old.step === "awaiting-task"
        ? { step: "awaiting-task" }
        : { step: "start" }
    };
  }
});
