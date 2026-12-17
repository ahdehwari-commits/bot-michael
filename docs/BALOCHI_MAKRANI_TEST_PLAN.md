# Makrani Balochi Brain — first user-led test set

Purpose: validate a compact, offline language-teaching model for Persian input, Makrani Balochi output, and Balochi learner replies. General assistant capabilities are out of scope.

## How to use

For each row, the user supplies or approves the expected Makrani wording. The model output is compared against that approved reference. Keep the exact dialect, spelling and script preferences the user confirms.

| ID | Task | Prompt | User-approved Makrani reference | Model output | User verdict |
|---|---|---|---|---|---|
| MKN-001 | Persian to Makrani | سلام، حالت چطور است؟ | (user supplies) | (runtime fills) | |
| MKN-002 | Persian to Makrani | امروز چه کار کردی؟ | (user supplies) | (runtime fills) | |
| MKN-003 | Persian to Makrani | من خسته‌ام، کمی استراحت می‌کنم. | (user supplies) | (runtime fills) | |
| MKN-004 | Persian to Makrani | فردا به بازار می‌رویم؛ تو هم می‌آیی؟ | (user supplies) | (runtime fills) | |
| MKN-005 | Persian to Makrani | چرا دیر کردی؟ | (user supplies) | (runtime fills) | |
| MKN-006 | Balochi reply | (user supplies a Makrani sentence) | (user supplies) | (runtime fills) | |
| MKN-007 | Correction | (learner supplies an intentionally incorrect sentence) | (user supplies corrected form) | (runtime fills) | |
| MKN-008 | Meaning in Persian | (user supplies a Makrani sentence) | (user supplies meaning) | (runtime fills) | |
| MKN-009 | Multi-turn lesson | Continue naturally from the previous approved exchange. | (user supplies) | (runtime fills) | |
| MKN-010 | Simpler wording | این جمله را با زبان ساده‌تر بگو. | (user supplies) | (runtime fills) | |

## Correction record

Every correction must be stored locally with:
- dialect label: Makrani (user-confirmed);
- task type;
- original prompt and any short conversation context;
- model output;
- corrected Makrani response or Persian explanation;
- optional pronunciation/audio note;
- approval timestamp and source (user);
- status: pending / confirmed / superseded.

Only confirmed records may influence response retrieval or future training. Do not silently overwrite earlier variants; preserve them as alternatives with provenance.

## Initial dataset plan

- Start with 100–300 user/native-approved examples, not fabricated translations.
- Include both directions, common learner errors, question/answer turns, and simple lesson explanations.
- Separate training, validation and held-out test examples by topic or sentence family to reduce memorization leakage.
- Expand the dataset only where evaluation finds repeated errors.
- A larger Windows-only teacher may help create draft candidates, but every Makrani reference must be reviewed and approved by the user/native speaker before training.

## Minimum acceptance checks

- Persian input is understood.
- Output is natural Makrani, not Persian/Urdu paraphrase.
- Script and orthography match the user's preference.
- Learner's Balochi reply is understood and answered relevantly.
- A 3-turn lesson remains coherent.
- A correction is available after app restart.
- Offline mode produces no outbound request.
- Text generation passes native review before any ASR/TTS work begins.
