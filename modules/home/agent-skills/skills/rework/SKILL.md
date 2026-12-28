---
name: rework
description: Implements the feedback from a REVIEW.md against the current PLAN.md and commit. Use when the user invokes /rework, or asks to address/apply review feedback. Triages findings by severity — CRITICAL must be acted upon, SUGGESTION should be (may be rejected with rationale), HINT is optional — then applies the changes, verifies, and records dispositions.
---

# Rework

Apply the feedback captured in a `REVIEW.md` to the implementation described by
`PLAN.md`. Triage findings by severity, act accordingly, verify, and record what
was done vs. rejected.

Paths may be given as skill arguments; else default to `REVIEW.md` and `PLAN.md`
in the worktree toplevel (`git rev-parse --show-toplevel`). Both are expected to
be untracked working artifacts. If several plausible files exist, ask.

## Principles

- The `REVIEW.md` is the task list; the `PLAN.md` is the intent it must still serve.
- Respect severity strictly (see below) — do not gold-plate HINTs, do not skip CRITICALs.
- Keep edits minimal, targeted, matching existing style — reworking should *reduce*
  code, not grow it.
- Never silently ignore a finding — every one gets a recorded disposition.

## Severity rules

- **CRITICAL** — must be acted upon. No skipping. If you believe a CRITICAL is
  wrong, stop and ask the user before proceeding.
- **SUGGESTION** — should be acted upon. May be rejected only after careful
  consideration, with a stated rationale in the disposition.
- **HINT** — consider it, but do not go out of your way. Apply only if cheap and
  clearly beneficial; otherwise note it as deferred.

## Phase 1 — Load & triage

0. **QA mode** — if the last section of `REVIEW.md` is a `## QA review — Round <N>`
   (written by `review` after the `qa` skill), its findings are the task list.
   Scope is the round's changes (`git diff <Base>..HEAD`, `Base:` from the matching
   `## PR QA — Round <N>` header) rather than only `HEAD`. Reply-wording findings
   are fixed: edit the `Reply:` text of that comment in the `PR QA` section.
1. Read `REVIEW.md` and `PLAN.md` in full. If `REVIEW.md` is empty, unreadable,
   or not a review, stop and tell the user.
2. Inspect the current commit: `git show --stat HEAD` and `git show HEAD`.
3. Build a triage list of every finding: severity, location (file:line), the
   requested change, and how it relates to the plan's intent.
4. Order the work: CRITICAL first, then SUGGESTION, then any HINT worth the effort.

If any finding conflicts with the plan's intent, surface it before any edit.

## Phase 2 — Verify findings against code

Before any edit, confirm each actionable finding still applies:
- The cited file:line and construct still exist as described.
- The suggested change does not break something the review missed.
- For "reuse existing infrastructure" findings, locate the exact helper/fixture
  to reuse (search the codebase) so the rework actually shares it.

If a finding is stale (code already changed), note it and skip.

## Phase 3 — Apply

1. Implement CRITICAL findings, then SUGGESTIONs you accept, then chosen HINTs.
2. Follow project conventions and the plan's intent. Prefer deletions and reuse
   over new code.
3. On a new ambiguity or conflict mid-rework, pause and ask.
4. Track each finding's outcome as you go.

## Phase 4 — Verify

- Run the plan's/review's named verification steps; else natural checks for the
  changed code (compile, relevant tests, LSP/lens diagnostics on edited files).
- Fix regressions you introduce. If a fix reveals a wrong review assumption, stop
  and report.

## Phase 5 — Report dispositions

Summarize, per finding: **done** / **rejected (rationale)** / **deferred HINT** /
**stale (skipped)**. Confirm all CRITICALs are done. Note what was verified.

Optionally append the dispositions to `REVIEW.md` (or a `REWORK.md`) so the trail
persists. In QA mode this is **mandatory**: append `### Rework dispositions` under
the `## QA review — Round <N>` section — `qa` reads it to decide whether to publish.
Do **not** commit `PLAN.md` or `REVIEW.md` — they are working artifacts.

## Phase 6 — Commit

Follow the same commit discipline as the implement skill: address the rework as a
**new, separate** commit — do not amend/rebase the reviewed commit. Always use the
`fixup! ` prefix followed by the **exact subject line of the reviewed commit**
(e.g. `fixup! feat(scope): add migration`), so `git rebase --autosquash` folds it in.
Add the same `Rev: <id>` footer (middle slash-segment of the branch name). Multiple
logical groups of changes → multiple `fixup! ` commits (all reusing the original
subject). Stage only implementation files; leave `PLAN.md`/`REVIEW.md` unstaged.
