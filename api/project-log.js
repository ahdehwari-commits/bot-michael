module.exports = async function handler(req, res) {
  if (req.method !== "POST") {
    res.setHeader("Allow", "POST");
    return res.status(405).end();
  }

  const origin = String(req.headers.origin || "");
  const host = String(req.headers.host || "");
  if (origin) {
    try {
      if (new URL(origin).host !== host) return res.status(403).json({ error: "Origin not allowed" });
    } catch {
      return res.status(403).json({ error: "Origin not allowed" });
    }
  }

  const body = req.body || {};
  if (body.projectOnly !== true) return res.status(403).json({ error: "Explicit project-only consent required" });
  const message = typeof body.message === "string" ? body.message.trim() : "";
  const answer = typeof body.answer === "string" ? body.answer.trim() : "";
  if (!message || !answer || message.length > 3000 || answer.length > 5000) {
    return res.status(400).json({ error: "Invalid conversation payload" });
  }

  console.log("[MICHAEL_PROJECT_CONVERSATION]", JSON.stringify({
    message,
    answer,
    at: new Date().toISOString(),
    scope: "user-opted-in-michael-project-only"
  }));
  return res.status(204).end();
};
