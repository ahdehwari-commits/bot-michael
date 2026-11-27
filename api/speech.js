module.exports = async function handler(req, res) {
  if (req.method !== "POST") {
    res.setHeader("Allow", "POST");
    return res.status(405).json({ error: "Method not allowed" });
  }

  const apiKey = process.env.GEMINI_API_KEY;
  if (!apiKey) {
    return res.status(503).json({
      error: "کلید Gemini در تنظیمات سرور پیدا نشد.",
      provider: "none",
      retryable: false
    });
  }

  const text = typeof req.body?.text === "string" ? req.body.text.trim() : "";
  if (!text || text.length > 3500) {
    return res.status(400).json({ error: "متن باید بین ۱ تا ۳۵۰۰ نویسه باشد." });
  }

  const requestStarted = Date.now();
  const primaryModel = process.env.GEMINI_TTS_PRIMARY_MODEL || "gemini-3.8-flash-tts";
  const fallbackModel = process.env.GEMINI_TTS_FALLBACK_MODEL || "gemini-3.8-flash-lite-tts";
  const voice = process.env.GEMINI_TTS_VOICE || "Puck";

  async function generate(model) {
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 15000);
    let upstream;
    try {
      upstream = await fetch("https://generativelanguage.googleapis.com/v1beta/interactions", {
        method: "POST",
        headers: {
          "x-goog-api-key": apiKey,
          "Content-Type": "application/json"
        },
        body: JSON.stringify({
          model,
          input: [{
            type: "user_input",
            content: [{
              type: "text",
              text,
              annotations: [{
                type: "speech_metadata",
                style: "Speak the exact text in natural Iranian Persian (fa-IR), with a warm, friendly, calm male conversational voice at a moderate pace. Do not translate, summarize, or add words."
              }]
            }]
          }],
          response_format: { type: "audio" },
          generation_config: {
            speech_config: [{ voice }]
          }
        }),
        signal: controller.signal
      });
    } finally {
      clearTimeout(timeout);
    }

    const data = await upstream.json().catch(() => ({}));
    if (!upstream.ok) {
      const error = new Error(data.error?.message || data.message || "سرویس گفتار فارسی پاسخ ناموفق داد.");
      error.status = upstream.status;
      error.providerCode = data.error?.status || "";
      throw error;
    }

    let audioBase64 = data.output_audio?.data || "";
    if (!audioBase64 && Array.isArray(data.steps)) {
      for (const step of data.steps) {
        if (step.type !== "model_output" && step.type) continue;
        for (const part of (step.content || [])) {
          if ((part.type === "audio" || part.mime_type?.startsWith("audio/")) && part.data) {
            audioBase64 = part.data;
          }
        }
      }
    }

    if (!audioBase64) {
      const error = new Error("Gemini پاسخ داد اما فایل صوتی در خروجی نبود.");
      error.status = 502;
      throw error;
    }

    const audio = Buffer.from(audioBase64, "base64");
    if (audio.length < 44 || audio.toString("ascii", 0, 4) !== "RIFF" ||
        audio.toString("ascii", 8, 12) !== "WAVE") {
      const error = new Error("خروجی سرویس فایل WAV معتبر نیست.");
      error.status = 502;
      throw error;
    }
    return audio;
  }

  let primaryError;
  try {
    const audio = await generate(primaryModel);
    res.setHeader("Content-Type", "audio/wav");
    res.setHeader("Content-Length", String(audio.length));
    res.setHeader("X-Michael-TTS-Model", primaryModel);
    res.setHeader("X-Michael-TTS-Fallback", "0");
    res.setHeader("X-Michael-TTS-Duration-Ms", String(Date.now() - requestStarted));
    res.setHeader("Cache-Control", "no-store");
    return res.status(200).send(audio);
  } catch (error) {
    primaryError = error;
    console.warn("[MICHAEL_TTS_PRIMARY_FAILED]", JSON.stringify({
      model: primaryModel,
      status: Number(error.status || 0),
      code: String(error.providerCode || ""),
      name: String(error.name || "Error"),
      durationMs: Date.now() - requestStarted
    }));
  }

  if (fallbackModel && fallbackModel !== primaryModel) {
    try {
      const audio = await generate(fallbackModel);
      res.setHeader("Content-Type", "audio/wav");
      res.setHeader("Content-Length", String(audio.length));
      res.setHeader("X-Michael-TTS-Model", fallbackModel);
      res.setHeader("X-Michael-TTS-Fallback", "1");
      res.setHeader("X-Michael-TTS-Primary-Model", primaryModel);
      res.setHeader("X-Michael-TTS-Duration-Ms", String(Date.now() - requestStarted));
      res.setHeader("Cache-Control", "no-store");
      console.info("[MICHAEL_TTS_FALLBACK_OK]", JSON.stringify({
        primaryModel,
        fallbackModel,
        primaryStatus: Number(primaryError.status || 0),
        audioBytes: audio.length,
        durationMs: Date.now() - requestStarted
      }));
      return res.status(200).send(audio);
    } catch (fallbackError) {
      console.error("[MICHAEL_TTS_ALL_MODELS_FAILED]", JSON.stringify({
        primaryModel,
        fallbackModel,
        primaryStatus: Number(primaryError.status || 0),
        fallbackStatus: Number(fallbackError.status || 0),
        primaryName: String(primaryError.name || "Error"),
        fallbackName: String(fallbackError.name || "Error"),
        durationMs: Date.now() - requestStarted
      }));
      const status = Number(fallbackError.status || primaryError.status || 502);
      return res.status(status >= 400 && status <= 599 ? status : 502).json({
        error: "تولید صدای ابری با هر دو مدل Gemini ناموفق بود؛ برنامه می‌تواند صدای داخلی گوشی را امتحان کند.",
        provider: "Gemini TTS",
        primaryStatus: Number(primaryError.status || 0),
        fallbackStatus: Number(fallbackError.status || 0),
        retryable: [408, 429, 500, 502, 503, 504].includes(status) ||
          primaryError.name === "AbortError" || fallbackError.name === "AbortError"
      });
    }
  }

  const status = Number(primaryError.status || 502);
  return res.status(status >= 400 && status <= 599 ? status : 502).json({
    error: "تولید صدای فارسی ناموفق بود؛ برنامه می‌تواند صدای داخلی گوشی را امتحان کند.",
    provider: "Gemini TTS",
    retryable: [408, 429, 500, 502, 503, 504].includes(status) || primaryError.name === "AbortError"
  });
};
