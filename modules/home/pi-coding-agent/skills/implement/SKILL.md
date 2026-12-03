---
name: implement
description: Implements a plan captured in a PLAN.md (such as one produced by the ideate skill). Use when the user invokes /implement, or asks to build/execute a plan from a PLAN.md file. First reconciles the plan against the current codebase — challenging any inconsistencies, stale assumptions, or gaps it finds — and only then implements it, pausing on material conflicts.
---

# Implement

Turn a `PLAN.md` into working, verified code. Don't implement blindly: first
reconcile the plan with the *actual* codebase, surface inconsistencies, resolve
them, then implement faithfully and verify.

Plan path may be given as the skill argument; else default to `PLAN.md` in the
working dir (ask if several plausible plan files exist).

## Principles

- Read the **entire** plan before touching anything.
- Trust the plan's intent, verify every concrete claim against the code.
- The plan is a snapshot; the codebase is truth. On disagreement, code wins
  until the user says otherwise.
- Never silently deviate — surface conflicts, then act on the resolution.

## Phase 1 — Load & understand

Read the plan in full. Extract an explicit checklist:
- **Goal & success criteria** — what "done" means.
- **Scope** — in and out.
- **Concrete changes** — every file, migration, function, snippet, command named.
- **Verification steps** — tests, builds, diagnostics expected to pass.

If the plan is empty, unreadable, or not an implementation plan, stop and tell
the user.

## Phase 2 — Reconcile & challenge (before writing code)

Do **not** edit source yet. For each concrete claim, verify against reality:
- **Files/paths exist** where claimed — open them.
- **Anchors are real** — functions, columns, migration numbers, imports,
  snippets still match current code (e.g. confirm no V25 already exists).
- **Snippets fit** the surrounding code as it exists now.
- **Assumptions hold** — API signatures, types, serialization helpers, columns,
  behaviors are present and behave as described.
- **Internal consistency** — the plan doesn't contradict itself.
- **Gaps** — omitted-but-required steps (wiring, imports, DI, test data, config).

Classify findings as **Blocking** (needs a decision) or **Non-blocking** (safe
to adapt — note and proceed). Present blocking items concisely (numbered, plan
claim vs. actual code) and ask how to proceed; don't edit until resolved.

## Phase 3 — Implement

1. Restate the agreed plan in a sentence.
2. Implement in sensible order (schema/deps → core logic → wiring → tests),
   following the plan and project conventions.
3. Keep edits minimal, targeted, matching existing style.
4. On a **new** ambiguity/conflict mid-implementation, pause and ask.
5. Track progress against the Phase 1 checklist.

## Phase 4 — Verify

- Run the plan's named verification steps. If none, run natural checks for the
  changed code (compile, relevant tests, LSP/lens diagnostics on edited files).
- Fix failures you introduced. If a failure stems from a wrong plan assumption,
  stop and report.
- Summarize what was implemented, what was verified, and any deviations (with
  rationale).

Don't claim done until changed code builds and checks pass — or you've reported
why they can't.

## Phase 5 — Commit

Create a single final commit once implemented and verified. Message summarizes
the work and ends with a `Rev: <id>` footer.

Do **not** commit `PLAN.md` — it's a working artifact. Stage only implementation
files (explicit `git add <paths>`, or `git reset PLAN.md` if already staged);
leave it unstaged if untracked.

`<id>` is the middle slash-segment of the branch name — e.g.
`ojb/ALL-7ZWB9Q/rename_consulting_id` → `Rev: ALL-7ZWB9Q`. Get the branch with
`git rev-parse --abbrev-ref HEAD`; if it lacks an identifiable middle segment,
don't invent an id — ask the user.

Use the project commit format with a `type(scope): subject` header plus the
`Rev: <id>` footer. Deduce the scope from where the majority of code changes
landed (e.g. the dominant module/directory in `git diff --stat`). If the changes
are spread evenly with no clear majority, ask the user for a scope rather than
guessing.

You may make a marked temp commit (e.g. `tmp: verify ci`) to run
`ensure-ci.sh`, but reset it (`git reset HEAD~1`) before the real commit.

## Phase 6 — Follow-up adjustments

Once the Phase 5 commit exists, **never** amend, rebase, or rewrite it. Capture
any further change as a **new, separate** commit whose subject is `fixup! `
followed by the **exact subject line of the Phase 5 commit** (e.g. if the
original subject was `feat(scope): add migration`, the follow-up subject is
`fixup! feat(scope): add migration`). This is git's autosquash marker: a later
`git rebase --autosquash` picks these up and squashes them into the parent
without a trace. Keep the same `Rev: <id>` footer. Multiple adjustments →
multiple `fixup! ` commits (all reusing the original subject); the original
stays untouched.
