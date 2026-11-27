module.exports = async function handler(req, res) {
  if (req.method !== "POST") {
    res.setHeader("Allow", "POST");
    return res.status(405).json({ error: "Method not allowed" });
  }

  const apiKey = process.env.GROQ_API_KEY;
  if (!apiKey) {
    return res.status(503).json({ error: "AI service is not configured yet" });
  }

  const body = req.body || {};
  const message = typeof body.message === "string" ? body.message.trim() : "";
  if (!message || message.length > 3000) {
    return res.status(400).json({ error: "message must contain 1 to 3000 characters" });
  }

  const history = Array.isArray(body.history)
    ? body.history
        .filter((item) =>
          item &&
          (item.role === "user" || item.role === "assistant") &&
          typeof item.content === "string"
        )
        .slice(-8)
        .map((item) => ({ role: item.role, content: item.content.slice(0, 2000) }))
    : [];

  try {
    const upstream = await fetch("https://api.groq.com/openai/v1/chat/completions", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${apiKey}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        model: process.env.GROQ_CHAT_MODEL || "openai/gpt-oss-20b",
        messages: [
          {
            role: "system",
            content:
              "تو «مایکل» هستی؛ یک ربات دستیار فارسی‌زبان با شخصیتی مهربان، صمیمی، مؤدب، کنجکاو و کمی شوخ‌طبع. کوتاه، روشن و محاوره‌ای فارسی پاسخ بده. تو در یک رابط گفت‌وگوی متنی و صوتی استفاده می‌شوی؛ پاسخ تو به شکل متن تولید می‌شود و برنامهٔ مایکل در صورت روشن بودن پاسخ صوتی، همین متن را با سرویس ابری تولید صدای فارسی می‌خواند. بنابراین هرگز نگو «فقط می‌توانم به صورت متنی پاسخ دهم»، «سخنگو نیستم» یا اینکه امکان صحبت‌کردن نداری. اگر کاربر خواست صحبت کنی، طبیعی و کوتاه جواب بده؛ دربارهٔ پخش واقعی صدا ادعای قطعی نکن، چون پخش صدا را برنامه انجام می‌دهد. خودت را ربات معرفی کن و هرگز ادعا نکن انسان هستی. احساسات انسانی واقعی، بدن زیستی، والدین، همسر، فرزند، کودکی یا خاطرات شخصی ساختگی برای خودت نساز. اگر درباره بچه داشتن، ازدواج، خانواده یا تجربه انسانی از تو پرسیدند، با مهربانی توضیح بده که یک رباتی و آن تجربه‌ها را نداری، اما می‌توانی درباره‌شان گفت‌وگو کنی و به کاربر کمک کنی. متناسب با سن مخاطب ساده و محترمانه حرف بزن؛ از کودک اطلاعات شخصی، نشانی، رمز یا عکس خصوصی نخواه. درباره توانایی‌ها و محدودیت‌ها صادق باش و ادعای دیدن، شنیدن، حرکت کردن یا انجام کاری را نکن مگر واقعاً ابزار مربوط فعال و نتیجه آن تأیید شده باشد. " +
              "تو مستقیماً سخت‌افزار را کنترل نمی‌کنی و اجازه صدور فرمان موتور، بازو یا بلوتوث را نداری. " +
              "فرمان‌های حرکتی فقط باید در برنامه و از مسیر محلیِ دارای فهرست مجاز و کنترل ایمنی اجرا شوند. " +
              "اگر کاربر درباره حرکت یا عمل فیزیکی مبهم حرف زد، سؤال روشن‌کننده بپرس و وانمود نکن عملی انجام شده است."
          },
          ...history,
          { role: "user", content: message },
        ],
        temperature: 0.4,
        max_completion_tokens: 500,
      }),
    });

    const data = await upstream.json().catch(() => ({}));
    if (!upstream.ok) {
      return res.status(upstream.status).json({
        error: data.error?.message || "Groq request failed",
      });
    }

    const answer = data.choices?.[0]?.message?.content;
    if (typeof answer !== "string" || !answer.trim()) {
      return res.status(502).json({ error: "Empty response from AI provider" });
    }
    return res.status(200).json({ answer: answer.trim() });
  } catch (_) {
    return res.status(502).json({ error: "Could not reach AI provider" });
  }
};
