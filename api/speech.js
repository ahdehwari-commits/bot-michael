module.exports = async function handler(req, res) {
  if (req.method !== "POST") {
    res.setHeader("Allow", "POST");
    return res.status(405).json({ error: "Method not allowed" });
  }

  const apiKey = process.env.GEMINI_API_KEY;
  if (!apiKey) {
    return res.status(503).json({
      error: "کلید Gemini در متغیرهای محیطی Vercel پیدا نشد. کلید را با نام GEMINI_API_KEY در Production ذخیره و دوباره Deploy کن."
    });
  }

  const text = typeof req.body?.text === "string" ? req.body.text.trim() : "";
  if (!text || text.length > 3500) {
    return res.status(400).json({ error: "متن باید بین ۱ تا ۳۵۰۰ نویسه باشد." });
  }

  // The Lite TTS model has exceeded its observed free-tier limits. Prefer the
  // Flash TTS model; the client falls back to device speech synthesis if this fails.
  const primaryModel = process.env.GEMINI_TTS_PRIMARY_MODEL || "gemini-3.8-flash-tts";
  const voice = process.env.GEMINI_TTS_VOICE || "Puck";

  async function generate(model) {
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 12_000);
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
      })
      });
    } finally {
      clearTimeout(timeout);
    }

    const data = await upstream.json().catch(() => ({}));
    if (!upstream.ok) {
      const error = new Error(data.error?.message || data.message || "سرویس گفتار فارسی پاسخ ناموفق داد.");
      error.status = upstream.status;
      throw error;
    }

    // Gemini Interactions REST returns output_audio.data as a convenience
    // in some responses, or audio data in steps[].content[].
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
      const error = new Error("Gemini پاسخ داد اما بخش صوتی در خروجی پیدا نشد.");
      error.status = 502;
      throw error;
    }

    const audio = Buffer.from(audioBase64, "base64");
    // Non-streaming Gemini TTS returns a complete WAV (RIFF) file.
    if (audio.length < 44 || audio.toString("ascii", 0, 4) !== "RIFF" ||
        audio.toString("ascii", 8, 12) !== "WAVE") {
      const error = new Error("خروجی Gemini فایل WAV معتبر نیست؛ از مدل پشتیبان دوباره تلاش می‌کنیم.");
      error.status = 502;
      throw error;
    }
    return audio;
  }

  async function generatePiper() {
    const endpoint = process.env.PIPER_TTS_URL;
    if (!endpoint) {
      const error = new Error("سرویس جایگزین Piper هنوز پیکربندی نشده است.");
      error.status = 503;
      throw error;
    }
    const voiceId = process.env.PIPER_TTS_VOICE || "fa_IR-gyro-medium";
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 25_000);
    let upstream;
    try {
      const headers = { "Content-Type": "application/json" };
      if (process.env.PIPER_TTS_TOKEN) {
        headers.Authorization = "Bearer " + process.env.PIPER_TTS_TOKEN;
      }
      upstream = await fetch(endpoint, {
        method: "POST",
        headers,
        body: JSON.stringify({ text, voice: voiceId, format: "wav" }),
        signal: controller.signal
      });
    } finally {
      clearTimeout(timeout);
    }
    if (!upstream.ok) {
      const error = new Error("سرویس Piper پاسخ ناموفق داد.");
      error.status = upstream.status;
      throw error;
    }
    const bytes = Buffer.from(await upstream.arrayBuffer());
    if (bytes.length < 44 || bytes.toString("ascii", 0, 4) !== "RIFF" ||
        bytes.toString("ascii", 8, 12) !== "WAVE") {
      const error = new Error("سرویس Piper فایل WAV معتبر برنگرداند.");
      error.status = 502;
      throw error;
    }
    return { audio: bytes, voiceId };
  }

  const startedAt = Date.now();
  try {
    const audio = await generate(primaryModel);
    console.log("[MICHAEL_TTS]", JSON.stringify({
      provider: "Gemini", model: primaryModel, status: 200,
      bytes: audio.length, durationMs: Date.now() - startedAt
    }));
    res.setHeader("Content-Type", "audio/wav");
    res.setHeader("Content-Length", String(audio.length));
    res.setHeader("X-Michael-TTS-Model", primaryModel);
    res.setHeader("X-Michael-TTS-Fallback", "0");
    res.setHeader("Cache-Control", "no-store");
    return res.status(200).send(audio);
  } catch (primaryError) {
    const primaryStatus = Number(primaryError.status || 502);
    console.warn("[MICHAEL_TTS]", JSON.stringify({
      provider: "Gemini", model: primaryModel, status: primaryStatus,
      errorName: String(primaryError.name || "Error").slice(0, 40),
      durationMs: Date.now() - startedAt
    }));
    try {
      const alternate = await generatePiper();
      console.log("[MICHAEL_TTS]", JSON.stringify({
        provider: "Piper", voice: alternate.voiceId, status: 200,
        bytes: alternate.audio.length, durationMs: Date.now() - startedAt
      }));
      res.setHeader("Content-Type", "audio/wav");
      res.setHeader("Content-Length", String(alternate.audio.length));
      res.setHeader("X-Michael-TTS-Model", "Piper/" + alternate.voiceId);
      res.setHeader("X-Michael-TTS-Fallback", "1");
      res.setHeader("Cache-Control", "no-store");
      return res.status(200).send(alternate.audio);
    } catch (fallbackError) {
      const status = Number(primaryError.status || fallbackError.status || 502);
      console.warn("[MICHAEL_TTS]", JSON.stringify({
        provider: "Piper", status: Number(fallbackError.status || 502),
        errorName: String(fallbackError.name || "Error").slice(0, 40),
        durationMs: Date.now() - startedAt
      }));
      return res.status(status >= 400 && status <= 599 ? status : 502).json({
        error: primaryStatus === 429
          ? "سهمیه Gemini تمام شده و سرویس جایگزین Piper هنوز در دسترس نیست."
          : (primaryError?.message || "تولید صدای فارسی ناموفق بود."),
        provider: "Gemini TTS + Piper fallback",
        retryable: [408, 429, 500, 502, 503, 504].includes(status) ||
          primaryError.name === "AbortError" || fallbackError.name === "AbortError"
      });
    }
  }
};
