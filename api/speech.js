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
  const requestStarted = Date.now();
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

  try {
    const audio = await generate(primaryModel);
    const usedModel = primaryModel;
    const fallback = false;

    res.setHeader("Content-Type", "audio/wav");
    res.setHeader("Content-Length", String(audio.length));
    res.setHeader("X-Michael-TTS-Model", usedModel);
    res.setHeader("X-Michael-TTS-Fallback", fallback ? "1" : "0");
    res.setHeader("X-Michael-TTS-Duration-Ms", String(Date.now() - requestStarted));
    res.setHeader("Cache-Control", "no-store");
    return res.status(200).send(audio);
  } catch (error) {
    const status = Number(error.status || 502);
    return res.status(status >= 400 && status <= 599 ? status : 502).json({
      error: error?.message || "ارتباط با سرویس گفتار فارسی برقرار نشد.",
      provider: "Gemini TTS",
      retryable: [408, 429, 500, 502, 503, 504].includes(status) || error.name === "AbortError"
    });
  }
};
