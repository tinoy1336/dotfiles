---
name: practice-exam
description: Use when the user asks for practice exams, practice papers, mock midterms/finals, drills, or another round of questions for a course (biology, physics, chemistry, and any later subject). Covers scoping, source ingestion, the HTML paper contract, headless verification and coverage audits. Load this skill whenever the trigger matches; the rules below are binding for that task.
---

# Practice exams

Load this skill whenever the trigger matches; the rules below are binding for that task.

The user has asked for these repeatedly (bio midterm 1, bio midterm 2, bio final). The standing instructions below are the ones they gave, recovered verbatim in spirit from those rounds — do not make them repeat themselves, and do not re-litigate them.

## Standing instructions

- **One self-contained HTML file per paper.** Dark theme, no network, no CDN, no build step, opens straight from disk. Files sit beside the source material with a predictable name: `<subject>-practice-<scope>-<n>.html`, e.g. `/home/tinoy/bio/bio-practice-final-1.html` through `-5.html`.
- **Mixed question types in every paper.** Never a single format. The working mix is multiple choice, fill-in-the-blank, true/false and short answer (matching exists in the renderer if a chapter suits it).
- **No long-form / essay questions on the page.** Long answers are graded in chat, so the page stays fully auto-gradable. This was explicit: "don't need long form questions this time".
- **Every question carries an explanation** that states why the answer is right and what each distractor gets wrong.
- **A blank answer is never revealed by grading.** When an item is graded with nothing in it, the correct answer, the explanation and any model answer stay hidden behind a per-item button (`Show answer` / `Hide answer`) that the user reveals one question at a time. Only an answered item gets its feedback straight away, right or wrong. This applies to every type that can come back empty: multiple choice, true/false, fill-in-the-blank, short answer and a fully blank matching block. A skipped item shows only `Skipped.` plus the button, so the answer line, the explanation and the model answer all live inside the collapsed block. The reveal state is per card and resets with the paper.
- **A short answer needs the whole word, not a hinted one.** A blank short answer hides its model answer the same way; an attempt that falls short of the keyword threshold was answered, so it shows its key-point count and model answer at once.
- **An attempt autosaves and resumes.** There is no save button: typing or picking an option stores the answers about half a second later, grading and revealing store those flags too, and the served question order is stored with them, all under a key built from the file name, so reopening the same paper puts the attempt back in the same order with a `Progress saved <date, time> · Clear saved` line. Restoring must not scroll the summary into view. `Reset & reshuffle` discards the saved copy, so a reset is always a fresh attempt in a new order.
- **Options shuffle on every load; the correct answer must never be guessable from shape.** No multiple-choice item may have the correct option as the unique longest or wordiest. Write distractors to comparable length. This defect has shipped twice and been caught twice (49 of 117 items once, 60 items another time) — check it every round. The question sequence is part of the saved attempt, so a resumed paper keeps the order it was served in; only a reset reshuffles it.
- **Each round is entirely new questions.** No prompt repeats across a set, exact or by opening words.
- **Roughly 90 questions per paper** with an explicit per-chapter weighting tied to the exam's own split, e.g. 24 / 24 / 26 / 16 across four chapters. Say the split out loud in the reply so the user can check it.

## Workflow

1. **Scope before building.** Confirm chapters covered, number of papers, allowed question types, per-chapter weighting. Present the plan and wait for the greenlight. The user's pattern is: build paper 1, they check it, then "do the rest". Do not build the whole set unasked.
2. **Ingest every source fully, not sampled.** The slides (including non-text pages — render them and read the images, tables and plates), the notes PDF, and the chapter assignments (their scenario style is the application style to lean on). Say in the reply what was read.
3. **Reconcile contradictions openly.** Where notes and slides disagree, follow the course version (slides), and surface the discrepancy in the reply as something to raise in class. Two real cases: essential amino acids 8 vs 9, and notes calling cells a closed system where the slide says open.
4. **Draft the bank as JSON in a scratch directory**, verify it there, then build the page. Keep drafts out of the study directory until they pass.
5. **Verify headless, never by eye.** See the checks below; every paper is proven by script before it is handed over.
6. **Audit coverage, then close holes by replacement.** Adding a sixth paper is the wrong fix; replace weaker items inside the existing papers so the paper count and per-paper split stay fixed.

## Paper contract

Data shape (stored inline in the page, so it grades locally with no server):

```
QUIZ = [ { chapter: 23, title: "Circulation", accent: "#b81d5b", questions: [ ... ] } ]
```

Question shapes:

- `{type:"mc", prompt, options:[4], answer: 0, explain}` — store the correct index as 0 and shuffle on render, which is how the ordering stays honest.
- `{type:"tf", prompt, answer: true|false, explain}`
- `{type:"fill", prompt:"... @@ ...", accept:["...","..."], explain}` — `@@` marks each blank; grading normalises case, punctuation and whitespace and accepts any listed variant.
- `{type:"short", prompt, kw:[[variants],[variants],[variants]], need:3, model:"..."}` — graded on how many keyword groups are hit, with `model` as the reference answer.
- `{type:"match", ...}` — available in the renderer if a chapter suits it.

Renderer helpers to keep intact: `shuffle`, `norm`, `gradeFill`, `gradeShort`, `build`, `renderQuestion`, `grade`, `markOk/markBad/markBlank`, `showSummary`. The summary block shows a big score, a per-type breakdown and per-chapter bars.

Structural rule learned the hard way: build the page with a slice or template that keeps the grading functions. A bad slice once cut them out and the page would have graded silently wrong.

## Checks that must pass before handing over

- Every question answered correctly through the page's own stored keys scores 100%; a blank paper scores 0 and marks all items blank; no console error in either run.
- On the same blank run, no card leaks its answer: every skipped card shows `Skipped.` and a `Show answer` button with the answer line, explanation and model answer collapsed, and clicking that button reveals them for that card only while its neighbours stay collapsed.
- Autosave round-trip: type an answer of each type, wait for the note, reload, and the answers come back in the same order; grade and reveal one blank, reload again, and the score, the feedback and that one revealed block return while the rest stay collapsed and the page does not scroll itself. Reset leaves nothing stored and reshuffles, and a second paper sharing the browser sees none of the first paper's state.
- For short answers: typing the `model` text always clears its own `need` threshold.
- No prompt repeats across the whole set.
- No multiple-choice item where the correct option is the unique longest (compare lengths on the stored options, not the rendered ones).
- Coverage, term level: every key term in the notes for the covered chapters appears somewhere in the set, chapter by chapter, with the count reported (e.g. 37 of 37, 60 of 61).
- Coverage, sentence level — this is the check that finds real holes: split the notes into sentences and measure how much of each one any question touches. Watch for splitting artifacts (" - ", "a.k.a.") that look uncovered but are tested; report the genuine misses as a short list.
- Drive Chromium headless for all of it, e.g. `chromium --headless --dump-dom` against a temp copy with the answers injected, or a `--headless=new --screenshot` render to confirm layout. Never ask the user to eyeball a paper you can prove yourself.

## Other courses (physics, chemistry, biology, anything later)

The page contract and all the checks carry over unchanged; only the question material differs.

- **Ask for the shape per course.** 90 questions and the 24/24/26/16 split came from that bio course's exam, not from a universal rule. Physics or chemistry may want 40 questions, different types, or a numeric-heavy mix.
- **Maths without dependencies.** No MathJax, no CDN. Use Unicode (`Δ`, `×`, `10³⁰`, `→`, subscripts) and superscript carets, and keep expressions in plain text so they read correctly in any browser offline.
- **Numeric answers need tolerance, not string match.** For a numeric fill, accept the value with unit variants and a stated tolerance rather than a single literal; for short answers, keyword groups cover symbol names and unit forms (`ΔU`, `delta U`, `change in internal energy`).
- **Chemistry and physics multi-step work** usually lands as short answer with ordered keyword groups (concept, equation, result) plus the model answer, since a page cannot judge algebra.
- **Watch for the same content contradiction pattern**: worked examples versus textbook body, or two chapters that count a constant differently. Flag it in the reply the same way.

## Reporting

Reply with the file paths, the per-paper structure (chapters, counts, type split), what the checks returned, and the one or two content judgements worth the user's attention (a contested figure, a slide/notes mismatch). No paper dumps into the chat, and no unsolicited report file.

If a job would be easier with a package that is not installed, ask the user to install it rather than building a workaround.
