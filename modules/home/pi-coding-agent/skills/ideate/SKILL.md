---
name: ideate
description: Refines a rough idea into a well-specified, battle-tested concept before any code is written. Use when the user invokes /ideate with a rough idea, or asks to think through, pressure-test, or flesh out a concept. Drives a question-and-challenge loop to remove ambiguity and stress the idea, then writes a durable PLAN.md and stops — implementation is handled by the separate implement skill.
---

# Ideate

Turn a rough idea into a clear, robust, well-reasoned concept. Don't start
building: interrogate the idea until it's unambiguous and survives scrutiny, then
capture it in a durable `PLAN.md`. This skill stops there; implementation is the
separate `implement` skill.

The rough idea is the skill argument.

## Principles

- Do **not** write or edit code during ideation.
- Be a collaborator, not a yes-man — push back on weak assumptions.
- Prefer a few sharp questions over a long checklist.
- Track open questions explicitly.

## Phase 1 — Clarify (question loop)

Ask questions until every material ambiguity is resolved.

1. Restate the idea in 1–2 sentences to confirm understanding; let the user
   correct you.
2. Ask focused questions to uncover:
   - **Goal & success criteria** — what does "done and good" look like, measured how?
   - **Users & context** — who, in what situation, how often?
   - **Scope boundaries** — explicitly in and out.
   - **Constraints** — tech, time, budget, platform, dependencies, compliance.
   - **Inputs & outputs** — data, formats, sources, sinks.
   - **Edge cases & failure modes** — what happens when things go wrong?
   - **Assumptions** — surface hidden ones, get them confirmed or denied.
3. Ask in small batches (~3–6), numbered for inline answers. Don't overwhelm.
4. After each round, note what's settled and what remains open.

Move on only when remaining unknowns are immaterial.

## Phase 2 — Challenge (pressure-test)

Actively try to break the idea — constructive but genuinely critical.

- **Why this?** Is the problem real and worth solving? Restate it.
- **Alternatives** — 1–3 approaches with trade-offs, including "do nothing /
  simplest possible thing".
- **Risks** — technical, adoption, maintenance, cost. What could make it fail?
- **Simplification** — what can be cut? Is there a smaller high-value version?
- **Second-order effects** — unintended consequences, maintenance burden, lock-in.
- **Evidence** — what would cheaply prove or disprove the core assumptions?

Be honest: if weak, say so and suggest how to strengthen or replace it; if
strong, explain why it holds up.

## Phase 3 — Synthesize

Produce a concise structured summary the user can react to: refined idea, goals &
success criteria, scope (in/out), key decisions & why, chosen approach (rationale
vs. alternatives), risks & open questions, rough implementation sketch (no code).

Then **always** write `PLAN.md` — the durable handoff artifact. Another agent with
no access to this conversation must be able to read `PLAN.md` alone and implement
faithfully. Include:

- **Title & summary** — refined one-paragraph description.
- **Background & motivation** — the problem and why it matters (intent, not just mechanics).
- **Goals & success criteria** — measurable definition of done.
- **Scope** — explicitly in and out.
- **Key decisions & rationale** — what, why, and rejected alternatives (so the
  implementer doesn't relitigate settled questions).
- **Chosen approach** — design/architecture at actionable detail.
- **Implementation steps** — ordered, concrete task breakdown (high-level, no code).
- **Constraints & dependencies** — tech, platform, external systems, conventions.
- **Edge cases & failure modes** — known tricky cases to handle.
- **Risks & open questions** — unresolved items with suggested resolutions.
- **Relevant context** — pointers to key files, modules, references found during ideation.

Write clear Markdown, concrete over vague. If `PLAN.md` already exists, write to a
named alternative (e.g. `PLAN-<short-slug>.md`) rather than overwriting. Confirm
the path to the user.

## Stop after `PLAN.md`

Ideation is complete once `PLAN.md` is written. **Do not implement from this
skill**, even if asked in the same turn — that's the `implement` skill's job
(it challenges the plan against the codebase before building). If the user insists
on building now, hand off by invoking `implement` against the `PLAN.md` you just
wrote rather than implementing ad hoc. Point the user there and stop.
