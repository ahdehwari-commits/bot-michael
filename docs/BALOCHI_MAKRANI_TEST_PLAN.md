# Makrani Balochi Brain — teacher-led evaluation plan

Purpose: validate a compact offline model that helps the user teach Makrani Balochi to Michael. The user is the teacher and Michael is the learner. This is not a student-facing language course.

## Interaction tests

| ID | Teacher workflow | Expected Michael behavior | Teacher verdict |
|---|---|---|---|
| TCH-001 | Start a new teaching session | Ask what topic/word family the teacher wants to teach, or offer one identified knowledge gap | |
| TCH-002 | Ask Michael to learn a new word | Ask for the Makrani equivalent of a clearly stated Persian meaning | |
| TCH-003 | Teacher supplies a Balochi word | Repeat its interpretation and ask for confirmation if ambiguous | |
| TCH-004 | Teacher supplies a phrase | Ask one focused context/usage question only if needed | |
| TCH-005 | Teacher corrects Michael | Acknowledge the correction and preserve the corrected form | |
| TCH-006 | Teacher confirms a record | Save it locally as confirmed and report what was stored | |
| TCH-007 | Teacher gives two variants | Preserve both with context/region/register instead of overwriting | |
| TCH-008 | Michael does not know a word | Ask the teacher; do not fabricate a Makrani answer | |
| TCH-009 | Later ordinary conversation uses a taught word | Retrieve and use the confirmed knowledge appropriately | |
| TCH-010 | App restarts | Confirmed knowledge remains available offline | |
| TCH-011 | Teacher speaks an answer (future ASR phase) | Locally transcribe and request confirmation if recognition is uncertain | |
| TCH-012 | Airplane mode | Complete the text learning workflow without network access | |

## Teacher knowledge record

Store locally:
- dialect/variety label: Makrani (teacher-confirmed);
- script and spelling;
- source Persian meaning or context;
- teacher-supplied Balochi word/phrase;
- Michael's interpretation;
- optional pronunciation and usage notes;
- approval status: pending / confirmed / corrected / superseded;
- timestamp and provenance.

Only confirmed entries enter trusted retrieval/training data. Preserve alternative forms and disagreement history.

## Initial dataset

Start with 100–300 real teacher-approved interactions, not fabricated translations. Split by topic/sentence family for held-out testing. Measure whether Michael asks useful questions, correctly interprets teacher answers, handles ambiguity, requests confirmation, and reuses knowledge accurately.

## Acceptance checks

- Michael is the learner; the user is the teacher.
- No student-facing lessons or quizzes are generated for the user.
- Michael asks useful questions that make teaching him easier.
- Teacher corrections are respected and saved only after confirmation.
- Confirmed knowledge persists across restart.
- Unknowns are surfaced instead of hallucinated.
- All inference and storage work offline.
