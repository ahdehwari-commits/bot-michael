module.exports = async function handler(req, res) {
  if (req.method !== "POST") {
    res.setHeader("Allow", "POST");
    return res.status(405).json({ error: "Method not allowed" });
  }

  const apiKey = process.env.GEMINI_API_KEY;
  if (!apiKey) {
    return res.status(503).json({
      error: "کلید گفتار فارسی تنظیم نشده است. باید GEMINI_API_KEY را در تنظیمات Vercel اضافه کنیم."
    });
  }

  const text = typeof req.body?.text === "string" ? req.body.text.trim() : "";
  if (!text || text.length > 3500) {
    return res.status(400).json({ error: "متن باید بین ۱ تا ۳۵۰۰ نویسه باشد." });
  }

  try {
    const upstream = await fetch("https://generativelanguage.googleapis.com/v1beta/interactions", {
      method: "POST",
      headers: {
        "x-goog-api-key": apiKey,
        "Content-Type": "application/json"
      },
      body: JSON.stringify({
        model: process.env.GEMINI_TTS_MODEL || "gemini-3.8-flash-lite-tts",
        input: [{
          type: "user_input",
          content: [{
            type: "text",
            text,
            annotations: [{
              type: "speech_metadata",
              style: "Speak the exact text in clear, natural Iranian Persian (fa-IR). Use a warm, friendly, calm male conversational voice at a moderate pace. Do not translate, summarize, or add words."
            }]
          }]
        }],
        response_format: { type: "audio" },
        generation_config: {
          speech_config: [{ voice: process.env.GEMINI_TTS_VOICE || "Puck" }]
        }
      })
    });

    const data = await upstream.json().catch(() => ({}));
    if (!upstream.ok) {
      const message = data.error?.message || data.message || "سرویس تولید صدای فارسی پاسخ ناموفق داد.";
      return res.status(upstream.status).json({ error: message });
    }

    let audioBase64 = data.output_audio?.data;
    if (!audioBase64 && Array.isArray(data.steps)) {
      for (const step of data.steps) {
        for (const part of (step.content || [])) {
          if (part.type === "audio" && part.data) audioBase64 = part.data;
        }
      }
    }
    if (!audioBase64) {
      return res.status(502).json({
        error: "سرویس پاسخ داد اما فایل صوتی نساخت. دوباره آزمایش کن."
      });
    }

    const audio = Buffer.from(audioBase64, "base64");
    if (!audio.length) {
      return res.status(502).json({ error: "فایل صوتی دریافتی خالی است." });
    }

    res.setHeader("Content-Type", "audio/wav");
    res.setHeader("Content-Length", String(audio.length));
    res.setHeader("Cache-Control", "no-store");
    return res.status(200).send(audio);
  } catch (error) {
    return res.status(502).json({
      error: error?.message || "ارتباط با سرویس گفتار فارسی برقرار نشد."
    });
  }
};
