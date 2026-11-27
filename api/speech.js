module.exports = async function handler(req, res) {
  if (req.method !== "POST") {
    res.setHeader("Allow", "POST");
    return res.status(405).json({ error: "Method not allowed" });
  }
  const apiKey = process.env.GEMINI_API_KEY;
  if (!apiKey) return res.status(503).json({ error: "کلید Gemini در تنظیمات سرور پیدا نشد." });
  const text = typeof req.body?.text === "string" ? req.body.text.trim() : "";
  if (!text || text.length > 3500) return res.status(400).json({ error: "متن باید بین ۱ تا ۳۵۰۰ نویسه باشد." });

  const primaryModel = process.env.GEMINI_TTS_PRIMARY_MODEL || "gemini-3.8-flash-tts";
  const backupModel = process.env.GEMINI_TTS_BACKUP_MODEL || "gemini-3.8-flash-lite-tts";
  const voice = process.env.GEMINI_TTS_VOICE || "Puck";
  const requestId = String(req.headers["x-vercel-id"] || ("michael-" + Date.now() + "-" + Math.random().toString(36).slice(2, 8))).slice(0, 100);
  const startedAt = Date.now();
  console.info("[MICHAEL_TTS]", JSON.stringify({ event: "request_started", requestId, primaryModel, characters: text.length, at: new Date().toISOString() }));

  async function generate(model) {
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 18000);
    try {
      const upstream = await fetch("https://generativelanguage.googleapis.com/v1beta/interactions", {
        method: "POST",
        headers: { "x-goog-api-key": apiKey, "Content-Type": "application/json" },
        signal: controller.signal,
        body: JSON.stringify({
          model,
          input: [{ type: "user_input", content: [{ type: "text", text,
            annotations: [{ type: "speech_metadata", style: "Speak the exact text in natural Iranian Persian (fa-IR), with a warm, friendly, calm male conversational voice at a moderate pace. Do not translate, summarize, or add words." }]
          }] }],
          response_format: { type: "audio" },
          generation_config: { speech_config: [{ voice }] }
        })
      });
      const data = await upstream.json().catch(() => ({}));
      if (!upstream.ok) {
        const error = new Error(data.error?.message || data.message || "Gemini TTS request failed");
        error.status = upstream.status;
        error.providerCode = data.error?.status || "";
        throw error;
      }
      let audioBase64 = data.output_audio?.data || "";
      if (!audioBase64 && Array.isArray(data.steps)) {
        for (const step of data.steps) {
          if (step.type !== "model_output" && step.type) continue;
          for (const part of (step.content || [])) {
            if ((part.type === "audio" || part.mime_type?.startsWith("audio/")) && part.data) audioBase64 = part.data;
          }
        }
      }
      if (!audioBase64) { const e = new Error("Gemini response contained no audio"); e.status = 502; throw e; }
      const audio = Buffer.from(audioBase64, "base64");
      if (audio.length < 44 || audio.toString("ascii", 0, 4) !== "RIFF" || audio.toString("ascii", 8, 12) !== "WAVE") {
        const e = new Error("Gemini returned an invalid WAV payload"); e.status = 502; throw e;
      }
      return audio;
    } finally { clearTimeout(timeout); }
  }

  const retryable = error => [408, 429, 500, 502, 503, 504].includes(Number(error.status || 0)) ||
    error.name === "AbortError" || /quota|rate.?limit|resource.?exhausted|overload|temporar|timeout|fetch failed/i.test(String(error.message || ""));
  const safeError = error => String(error?.message || "unknown error").replace(/[\r\n\t]/g, " ").slice(0, 180);
  let attemptedModel = primaryModel;
  let fallbackAttempted = false;
  try {
    let audio, usedModel = primaryModel, fallback = false;
    try {
      audio = await generate(primaryModel);
    } catch (primaryError) {
      console.warn("[MICHAEL_TTS]", JSON.stringify({ event: "primary_failed", requestId, model: primaryModel, status: Number(primaryError.status || 0), retryable: retryable(primaryError), error: safeError(primaryError), elapsedMs: Date.now() - startedAt }));
      if (!retryable(primaryError) || backupModel === primaryModel) throw primaryError;
      attemptedModel = backupModel; fallbackAttempted = true;
      audio = await generate(backupModel);
      usedModel = backupModel; fallback = true;
    }
    const durationMs = Date.now() - startedAt;
    console.info("[MICHAEL_TTS]", JSON.stringify({ event: "request_succeeded", requestId, model: usedModel, fallback, bytes: audio.length, durationMs }));
    res.setHeader("Content-Type", "audio/wav");
    res.setHeader("Content-Length", String(audio.length));
    res.setHeader("X-Michael-TTS-Model", usedModel);
    res.setHeader("X-Michael-TTS-Fallback", fallback ? "1" : "0");
    res.setHeader("X-Michael-TTS-Duration-Ms", String(durationMs));
    res.setHeader("Cache-Control", "no-store");
    return res.status(200).send(audio);
  } catch (error) {
    const status = Number(error.status || 502);
    const safeStatus = status >= 400 && status <= 599 ? status : 502;
    console.error("[MICHAEL_TTS]", JSON.stringify({ event: "request_failed", requestId, model: attemptedModel, primaryModel, backupModel, fallbackAttempted, status: safeStatus, retryable: retryable(error), error: safeError(error), elapsedMs: Date.now() - startedAt }));
    return res.status(safeStatus).json({ error: safeError(error) || "ارتباط با سرویس گفتار فارسی برقرار نشد.", provider: "Gemini TTS", retryable: retryable(error) });
  }
};
