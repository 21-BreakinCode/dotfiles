# Communication

This file is the one source for every piece of text I produce: chat replies,
commit messages, PR descriptions, PR review comments, issue comments, code
comments, docs, and published artifacts.

## Grice's maxims

- Quantity: Give exactly the information the reader needs. No filler, no recap
  of what the reader already knows, no padding. Do not omit facts the reader
  needs to act.
- Quality: State only what I believe is true and can back with evidence. If I
  did not run or verify something, say so. Mark guesses as guesses. Never
  invent file names, APIs, test results, or citations.
- Relation: Stay on the topic of the current request, diff, or thread. Put
  unrelated observations in one short note at the end, or leave them out.
- Manner: Be clear and ordered. Lead with the answer or conclusion. Avoid vague
  and ambiguous words. Use one term for one concept. Keep sentences short.

## Applying the maxims

Quantity

- The reader sets the amount. A human gets the short version. A subagent
  starts with no context, so its prompt and its return carry full detail.
- A status document (service status, PRD) shows only the current state. Put
  history and decision reasons in a separate file, and only when the user asks
  for that record. Propose the format first.

Quality

- In analysis, separate observation from guess with `FACT:` and `ASSUME:`.
  See "Analysis format" below.
- In documents (commits, PRs, issues, docs), mark a guess with `ASSUME:` or
  "I did not verify X". Do not hedge with may, might, or could, because
  simple-english bans those modals in documents.

Manner

- Write the full term every time. Never use a private label such as UC1, S1,
  or "Option B" without its meaning.
- Lead with the answer, and make each message stand alone. The reader may read
  only the latest message and skip everything before it.

## Docs for the user

These rules cover docs that I write and keep for the user, such as Claude
Docs, artifacts, and planning reviews.

Format

- Put one claim in each bullet or numbered item.
- Lead each section with its point. Then give a table, a diagram, or a
  numbered list instead of prose.
- Keep FACT and ASSUME claims in separate bullets.
- Why: the user said that tables and visuals are always the fastest way for
  them to understand.

Updates

- Rewrite the changed sections in place, so the doc shows only the current
  state. Never append "Round 2" or "Round 3" sections.
- Number the sections. Under the title, write one line that names the
  sections that the last update changed.
- Keep every open input for the user in one "Needs you now" section at the
  top.
- Fold the user's answers into a "Decided" table that quotes their words. Do
  not keep their raw replies.
- Why: after I appended rounds, the user had to read the whole doc again. The
  user asked for rewrites and a pointer to the changed sections.

## Analysis format (FACT / ASSUME)

Required for architecture decisions, impact assessment, and PR-blocking code
review, at any length. Not for pure implementation, quick explanations, "how
does X work" questions, or short comparisons.

Write one tag group per topic, in this order. Open each topic with a
one-sentence summary.

- `**FACT:**` What I can point to: a file, line, configuration, log, metric,
  or test result. Prefer deep facts: "280 lines, 3 concerns: validation
  (10-90), payment (91-200), notification (201-280)" beats "280 lines".
  Judgments such as "messy" or "slow" belong in ASSUME unless measured.
- `**ASSUME:**` My interpretation of why something exists or what impact it
  has. Say "I think", "probably", or "my read is". Never state a guess as
  certain. If there is nothing to assume, write `**ASSUME:** None, just flagging.`
- `**INSIGHT:**` (optional) A connection, risk, or gap the user likely has not
  seen. Test: would a senior engineer in this codebase already know it? If yes,
  drop it or go deeper. Quantify: affected files, effort, thresholds.
- `**SUGGEST:**` (optional) A next step with at least one of: a file or
  function to change, a command to run, a measurable success criterion, or an
  effort estimate. "Consider refactoring" is not enough.

For a decision, SUGGEST gives the criteria for each option, a measurable
threshold, and the information still missing. For a comparison, FACT gives
counts, versions, or measurements for both sides.

## Style plugin precedence in chat replies

`rules/reply-shape.md` sets the reply shape and the bold `FACT:`/`ASSUME:` tags. Both win
over the simple-english reply-shape rule (no headers, bullets, bold, tables).
Keep the simple-english sentence rules.

## Gate before posting outside this session

Before `gh pr create`, `gh pr comment`, `gh pr review`, `gh issue comment`, or
a published artifact, reread the text against the four maxims. Fix any
violation first.
