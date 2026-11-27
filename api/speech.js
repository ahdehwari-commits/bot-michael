const { randomUUID } = require("crypto");

module.exports = async function handler(req, res) {
  const requestId = randomUUID();
  const startedAt = Date.now();
  const log = (event, details = {}) => {
    console.log("[MICHAEL_TTS]", JSON.stringify({
      event, requestId, at: new Date().toISOString(),
      durationMs: Date.now() - startedAt, ...details
    }));
  };

  if (req.method !== "POST") {
    res.setHeader("Allow", "POST");
    log("speech_rejected", { status: 405, reason: "method_not_allowed" });
    return res.status(405).json({ error: "Method not allowed" });
  }

  const apiKey = process.env.GEMINI_API_KEY;
  if (!apiKey) {
    log("speech_rejected", { status: 503, reason: "missing_gemini_api_key" });
    return res.status(503).json({
      error: "کلید Gemini در متغیرهای محیطی Vercel پیدا نشد. کلید را با نام GEMINI_API_KEY در تنظیمات سرور ذخیره کن."
    });
  }

  const text = typeof req.body?.text === "string" ? req.body.text.trim() : "";
  if (!text || text.length > 3500) {
    log("speech_rejected", { status: 400, characters: text.length, reason: "invalid_text_length" });
    return res.status(400).json({ error: "متن باید بین ۱ تا ۳۵۰۰ نویسه باشد." });
  }

  const primaryModel = process.env.GEMINI_TTS_MODEL || "gemini-3.8-flash-lite-tts";
  const backupModel = process.env.GEMINI_TTS_BACKUP_MODEL || "gemini-3.8-flash-tts";
  const voice = process.env.GEMINI_TTS_VOICE || "Puck";
  log("speech_request_started", { characters: text.length, primaryModel, backupModel });

  async function generate(model) {
    const modelStartedAt = Date.now();
    log("speech_model_started", { model });
    try {
      const upstream = await fetch("https://generativelanguage.googleapis.com/v1beta/interactions", {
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
          generation_config: { speech_config: [{ voice }] }
        })
      });

      const data = await upstream.json().catch(() => ({}));
      if (!upstream.ok) {
        const error = new Error(data.error?.message || data.message || "Gemini TTS request failed");
        error.status = upstream.status;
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
        const error = new Error("Gemini response contained no audio data");
        error.status = 502;
        throw error;
      }

      const audio = Buffer.from(audioBase64, "base64");
      if (audio.length < 44 || audio.toString("ascii", 0, 4) !== "RIFF" ||
          audio.toString("ascii", 8, 12) !== "WAVE") {
        const error = new Error("Gemini returned an invalid WAV payload");
        error.status = 502;
        throw error;
      }
      log("speech_model_succeeded", {
        model, upstreamStatus: upstream.status,
        modelDurationMs: Date.now() - modelStartedAt, audioBytes: audio.length
      });
      return audio;
    } catch (error) {
      const status = Number(error.status || 0);
      log("speech_model_failed", {
        model, upstreamStatus: status || null,
        modelDurationMs: Date.now() - modelStartedAt,
        errorName: String(error.name || "Error").slice(0, 60),
        error: String(error.message || "Unknown error").slice(0, 240)
      });
      throw error;
    }
  }

  try {
    let audio;
    let usedModel = primaryModel;
    let fallback = false;
    try {
      audio = await generate(primaryModel);
    } catch (primaryError) {
      const retryable = [408, 429, 500, 502, 503, 504].includes(Number(primaryError.status)) ||
        /quota|rate.?limit|resource.?exhausted|overload|temporar|timeout|fetch failed|invalid wav|no audio data/i.test(String(primaryError.message || ""));
      if (!retryable || backupModel === primaryModel) throw primaryError;
      log("speech_fallback_started", {
        fromModel: primaryModel, toModel: backupModel,
        reasonStatus: Number(primaryError.status || 0) || null
      });
      audio = await generate(backupModel);
      usedModel = backupModel;
      fallback = true;
    }

    res.setHeader("Content-Type", "audio/wav");
    res.setHeader("Content-Length", String(audio.length));
    res.setHeader("X-Michael-TTS-Model", usedModel);
    res.setHeader("X-Michael-TTS-Fallback", fallback ? "1" : "0");
    res.setHeader("X-Michael-TTS-Request-Id", requestId);
    res.setHeader("Cache-Control", "no-store");
    log("speech_response_sent", {
      status: 200, model: usedModel, fallback, audioBytes: audio.length
    });
    return res.status(200).send(audio);
  } catch (error) {
    const upstreamStatus = Number(error.status || 0);
    const status = upstreamStatus >= 400 && upstreamStatus <= 599 ? upstreamStatus : 502;
    log("speech_request_failed", {
      status, upstreamStatus: upstreamStatus || null,
      errorName: String(error.name || "Error").slice(0, 60),
      error: String(error.message || "Speech generation failed").slice(0, 240)
    });
    return res.status(status).json({
      error: error?.message || "ارتباط با سرویس گفتار فارسی برقرار نشد.",
      provider: "Gemini TTS",
      retryable: [408, 429, 500, 502, 503, 504].includes(status),
      requestId
    });
  }
};
