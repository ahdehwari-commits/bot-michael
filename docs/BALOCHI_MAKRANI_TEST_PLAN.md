# Makrani Balochi Brain — first user-led test set

Purpose: test Persian input -> Makrani Balochi output -> Balochi follow-up, without inventing native reference answers.

## How to use

For each row, the user supplies or approves the expected Makrani wording. The model output is compared against that approved reference. Keep the exact dialect, spelling and script preferences the user confirms.

| ID | Persian prompt | User-approved Makrani reference | Model output | User verdict |
|---|---|---|---|---|
| MKN-001 | سلام، حالت چطور است؟ | (user supplies) | (runtime fills) | |
| MKN-002 | امروز چه کار کردی؟ | (user supplies) | (runtime fills) | |
| MKN-003 | من خسته‌ام، کمی استراحت می‌کنم. | (user supplies) | (runtime fills) | |
| MKN-004 | فردا به بازار می‌رویم؛ تو هم می‌آیی؟ | (user supplies) | (runtime fills) | |
| MKN-005 | چرا دیر کردی؟ | (user supplies) | (runtime fills) | |
| MKN-006 | این جمله را با زبان ساده‌تر بگو. | (user supplies) | (runtime fills) | |
| MKN-007 | اگر باران ببارد، بیرون نمی‌رویم. | (user supplies) | (runtime fills) | |
| MKN-008 | من این واژه را اشتباه گفتم؛ شکل درستش این است: (user teaches). | (user supplies) | (runtime fills) | |
| MKN-009 | حالا به پاسخ قبلی من جواب بده و موضوع را ادامه بده. | (user supplies) | (runtime fills) | |
| MKN-010 | معنی این جملهٔ بلوچی را به فارسی توضیح بده: (user supplies Balochi). | (user supplies) | (runtime fills) | |

## Correction record

Every correction must be stored locally with:
- dialect label: Makrani (user-confirmed);
- original Persian prompt;
- model output;
- corrected Makrani response;
- optional pronunciation/audio note;
- approval timestamp and source (user);
- status: pending / confirmed / superseded.

Only confirmed records may influence the response retrieval layer. Do not silently overwrite earlier variants; preserve them as alternatives with provenance.

## Minimum acceptance checks

- Persian input is understood.
- Output is Balochi, not Persian/Urdu paraphrase.
- Script and orthography match the user's preference.
- A 3-turn conversation remains coherent.
- A correction is available after app restart.
- Offline mode produces no outbound request.
- Voice is tested only after text generation passes; ASR and TTS are separate components.
