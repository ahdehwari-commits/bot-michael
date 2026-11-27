module.exports = async function handler(req, res) {
  if (req.method !== "POST") {
    res.setHeader("Allow", "POST");
    return res.status(405).json({ error: "Method not allowed" });
  }

  const apiKey = process.env.GROQ_API_KEY;
  if (!apiKey) {
    return res.status(503).json({ error: "Speech service is not configured yet" });
  }

  const body = req.body || {};
  const encoded = typeof body.audioBase64 === "string" ? body.audioBase64 : "";
  if (!encoded || encoded.length > 4_400_000) {
    return res.status(400).json({ error: "Audio is missing or too large" });
  }

  const allowedTypes = new Set([
    "audio/mp4", "audio/m4a", "audio/aac", "audio/wav",
    "audio/webm", "audio/mpeg", "audio/ogg"
  ]);
  const mimeType = allowedTypes.has(body.mimeType) ? body.mimeType : "audio/mp4";
  const bytes = Buffer.from(encoded, "base64");
  if (!bytes.length || bytes.length > 3_200_000) {
    return res.status(400).json({ error: "Audio size is outside the allowed range" });
  }

  const extension = mimeType === "audio/wav" ? "wav"
    : mimeType === "audio/webm" ? "webm"
    : mimeType === "audio/ogg" ? "ogg"
    : mimeType === "audio/mpeg" ? "mp3"
    : mimeType === "audio/aac" ? "aac"
    : "m4a";

  try {
    const form = new FormData();
    form.append("file", new Blob([bytes], { type: mimeType }), `michael-voice.${extension}`);
    form.append("model", "whisper-large-v3-turbo");
    form.append("language", "fa");
    form.append(
      "prompt",
      "گفتار فارسی محاوره‌ای برای ربات مایکل. کلمهٔ بیدارباش دقیقاً «مایکل» است. فرمان‌های رایج: جلو، عقب، چپ، راست، توقف، دور خودت بچرخ، " +
      "چهل و پنج درجه، نود درجه، بازو بالا، بازو پایین."
    );
    form.append("response_format", "json");

    const upstream = await fetch("https://api.groq.com/openai/v1/audio/transcriptions", {
      method: "POST",
      headers: { Authorization: `Bearer ${apiKey}` },
      body: form,
    });

    const data = await upstream.json().catch(() => ({}));
    if (!upstream.ok) {
      return res.status(upstream.status).json({
        error: data.error?.message || "Speech transcription failed",
      });
    }
    return res.status(200).json({ text: typeof data.text === "string" ? data.text : "" });
  } catch (_) {
    return res.status(502).json({ error: "Could not reach speech service" });
  }
};
