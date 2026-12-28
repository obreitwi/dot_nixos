---
name: review
description: Reviews the current toplevel commit against an untracked PLAN.md in the worktree root. Use when the user invokes /review, or asks to review/critique an implementation against its plan. Checks that the commit fulfills the plan, then challenges the implementation for verbosity (less code is better — especially in unit tests, which should reuse existing test infrastructure and keep executed test code minimal) and for uniformity with the rest of the codebase. Writes the report to REVIEW.md; read-only on code — does not edit the implementation.
---

# Review

Critically review the current toplevel commit against its `PLAN.md`. Verify the
commit fulfills the plan, then pressure-test the implementation for **verbosity**
(less code is better) and **uniformity** (matches the surrounding codebase).
Read-only — report findings, do not fix.

Plan path may be given as the skill argument; else default to `PLAN.md` in the
worktree toplevel (`git rev-parse --show-toplevel`). The plan is expected to be
untracked. If several plausible plan files exist, ask.

## Principles

- **Do not** edit or fix code during review — report only.
- Be a genuinely critical reviewer, not a rubber stamp.
- Prefer a few sharp, actionable findings over an exhaustive nitpick list.
- Every finding: what, where (file:line), why it matters, concrete suggestion.
- Less code is better — but never at the cost of clarity or correctness.
- Classify **every** finding by severity (see below).

## Severity classification

Tag each finding with exactly one severity so the reworker knows how to act:

- **CRITICAL** — must be acted upon. Plan goal unmet, likely bug, broken build,
  violated hard project rule (e.g. `!!` in production code). Non-negotiable.
- **SUGGESTION** — should be acted upon, but may be rejected after careful
  consideration with a stated rationale. Most verbosity/uniformity findings.
- **HINT** — merely consider during rework; the implementor should not go out of
  their way to fulfill it. Nice-to-have polish, optional simplifications.

## Phase 1 — Load context

0. **QA mode** — check if `REVIEW.md` ends with a `## PR QA — Round <N>` section
   from the `qa` skill. If it has no matching `## QA review — Round <N>` yet,
   review that round instead of the whole commit — see *QA mode* below.
1. Resolve the plan (arg or toplevel `PLAN.md`); read it in full. If empty,
   unreadable, or not an implementation plan, stop and tell the user.
2. Identify the toplevel commit: `git rev-parse --abbrev-ref HEAD`, then inspect
   it with `git show --stat HEAD` and `git show HEAD` for the full diff.
3. Extract the plan's checklist: goal & success criteria, scope (in/out),
   concrete changes (files, functions, migrations, tests), verification steps.

## Phase 2 — Fulfillment check

Compare the commit against the plan:
- **Coverage** — is every in-scope plan item implemented? Note omissions.
- **Scope creep** — does the commit do things the plan excluded or never mentioned?
- **Correctness vs. intent** — does the code do what the plan *intended*, not just
  what it literally said?
- **Verification** — were the plan's named checks/tests actually added and are they
  meaningful?

Tag each gap with a severity: plan goal unmet / likely bug → **CRITICAL**;
meaningful-but-optional deviation → **SUGGESTION**; minor polish → **HINT**.

## Phase 3 — Challenge: verbosity

Push hard on code volume — less code executed and maintained is better.

- **Dead weight** — redundant code, needless abstractions, over-engineering,
  copy-paste, comments restating code.
- **Simplification** — where can N lines become fewer without hurting clarity?
  Point to the specific construct and the leaner form.
- **Unit tests (scrutinize hardest):**
  - Reuse existing test infrastructure — fixtures, builders, helpers, base
    classes, factories. Flag any hand-rolled setup that duplicates what already
    exists in the test suite (search the codebase to confirm).
  - Keep the amount of test code *executed* low — prefer parameterized/table-driven
    tests over near-duplicate cases; collapse repetitive arrange/act blocks.
  - Flag verbose mocks, redundant assertions, and setup that could be shared via
    existing `@BeforeEach`/fixtures.
  - Tests should still assert something meaningful — do not cut coverage to cut lines.

## Phase 4 — Challenge: uniformity

Check the implementation blends with the existing codebase:
- **Conventions** — naming, layout, module structure, errors, logs,
  serialization, DI wiring match sibling code (compare against an established
  reference module).
- **Patterns** — reuses established idioms/helpers instead of inventing new ones
  for solved problems.
- **Project rules** — honors documented conventions (e.g. no `!!` in production,
  SQL/migration style, DTO nullability patterns). Search for the analogous
  existing implementation and diff the approach.
- **Consistency** — same problem solved the same way as elsewhere in the repo.

## Phase 5 — Report

Write the review into `REVIEW.md` in the worktree toplevel (next to `PLAN.md`).
If `REVIEW.md` already exists, write to a named alternative (e.g.
`REVIEW-<short-slug>.md`) rather than overwriting. Confirm the path to the user.
Also surface a short summary in the chat.

`REVIEW.md` is a working artifact like `PLAN.md` — do **not** commit it.

Structure the review so the user can act on it. Prefix every finding with its
severity tag (`CRITICAL` / `SUGGESTION` / `HINT`) so the rework skill can triage:
- **Verdict** — does the commit fulfill the plan? (yes / yes-with-caveats / no)
- **Fulfillment** — coverage gaps and scope creep, each severity-tagged.
- **Verbosity** — ranked findings with severity, file:line, and the leaner
  alternative; unit-test findings called out separately.
- **Uniformity** — severity-tagged deviations from codebase conventions with the
  reference to match.
- **Top recommendations** — the few highest-value changes, ordered.

End with a severity summary count (e.g. `3 CRITICAL, 5 SUGGESTION, 2 HINT`).

Be honest: if the implementation is lean and uniform, say so and why. If not,
be specific about what to change. **Do not** implement the changes — this skill
ends at the report. If the user wants fixes, hand off to the appropriate edit
workflow.

## QA mode

Reviews one round of PR work done by the `qa` skill. Same principles and severity
tags; the scope is the round, not the whole branch.

1. Read `PLAN.md`, all of `REVIEW.md`, the PR and its comments (same `gh` calls as
   `qa` Phase 2). The round's changes are `git diff <Base>..HEAD` and
   `git log <Base>..HEAD`, with `Base:` from the round header.
2. Apply Phases 2–4 to those changes, plus check:
   - every unhandled human comment has a disposition in the round;
   - each fix is correct and complete, keeps earlier asks of its thread, and
     the cited shas exist and contain it;
   - each reply is accurate, matches its fix, polite and concise; rebuttals and
     deferrals have a sound rationale;
   - CI failures are addressed and verification is recorded green;
   - a base merge (if any) is sane; no rewritten history; commits follow the
     `fixup! ` convention.
3. **Append** to `REVIEW.md`; do not overwrite it or create an alternative file.
   Add `## QA review — Round <N>` with verdict, severity-tagged findings (reply
   wording problems cite the comment id), and the severity count. Earlier
   sections stay.

Next step: `rework` if there are findings, else `qa` to publish.
