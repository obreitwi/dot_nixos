---
name: qa
description: Reacts to reviewer comments and failing CI on the open PR of the current branch. Use when the user invokes /qa, or asks to address/answer PR comments. Reads PLAN.md/REVIEW.md for context, fixes change requests in local fixup! commits, drafts a reply per comment, and appends the round to REVIEW.md so /review re-checks it and /rework picks up its findings. Never pushes or posts without explicit user confirmation.
---

# QA

Last step of the `ideate` → `implement` → `review` → `rework` loop, once a PR is
open: answer the humans. Collect unhandled PR comments and CI failures. Fix what
is requested and draft a reply per comment. Record everything in `REVIEW.md` so
`review` can check the work and `rework` can act on its findings. Repeatable —
one **round** per invocation.

Paths may be given as skill arguments; else default to `PLAN.md` and `REVIEW.md`
in the worktree toplevel (`git rev-parse --show-toplevel`). Both are untracked
working artifacts. If several plausible files exist, ask.

## Principles

- `PLAN.md` is the intent; PR comments may refine it, not silently replace it.
  A comment contradicting the plan's key decisions → surface it to the user.
- Read every comment with its **whole thread**: a fix keeps what earlier
  comments of the thread asked for.
- Every unhandled comment gets a recorded disposition — never silently skip.
- Keep fixes minimal and in project style, like `rework`.
- **Do not push, reply, or resolve threads** during a round. Publishing is a
  separate, user-confirmed step (Phase 7).

## Phase 0 — Find PR & state

1. Branch: `git rev-parse --abbrev-ref HEAD`. PR:
   `gh pr view --json number,url,baseRefName,headRefName,title,body,state`.
   No open PR → report and stop.
2. Read `PLAN.md` and `REVIEW.md` in full (if present). Missing `PLAN.md` → use
   the PR title/body as intent and say so. Missing `REVIEW.md` → create it.
3. Determine the state from the last `## PR QA — Round N` section of `REVIEW.md`:
   - none → new pass, `Round 1`.
   - followed by a `## QA review — Round N` with open findings not yet
     dispositioned by `rework` → stop; next step is `rework`.
   - not yet followed by `## QA review — Round N` → stop; next step is `review`
     (unless the user explicitly wants to redo the round).
   - reviewed, all CRITICALs done, every SUGGESTION done or rejected with
     rationale, replies not yet `Published:` → offer Phase 7 (publish).
     If new comments have arrived since, start `Round N+1` instead/afterwards.
   - `Published:` and no new comments/failures → report "nothing to do" and stop.

## Phase 1 — Sync with base

`git fetch origin`. If `git merge-base --is-ancestor origin/<baseRefName> HEAD`
fails, report how far the branch is behind and whether `gh pr view --json
mergeable` reports conflicts. **Ask** before integrating; if agreed, merge
(`git merge origin/<base>`), never rebase or force-push. Resolve conflicts only if
confident and verified; else `git merge --abort` and report.

## Phase 2 — Collect comments

Gather all human feedback:
- review comments (inline): `gh api repos/{owner}/{repo}/pulls/<n>/comments --paginate`
- reviews (summary bodies, state): `gh api repos/{owner}/{repo}/pulls/<n>/reviews --paginate`
- issue comments: `gh api repos/{owner}/{repo}/issues/<n>/comments --paginate`
- thread resolution: `gh api graphql` on `reviewThreads { isResolved comments { databaseId } }`

Skip these comments: bots/CI; prefixed `🤖 qa:` (our own replies); already
answered by a `🤖 qa:` reply; in resolved threads. Also skip comments already
recorded by id in an earlier round of `REVIEW.md`. Keep the comment id and URL
for each remaining one.

## Phase 3 — Triage & fix

Classify each remaining comment, checking it against the code and `PLAN.md`:
- **fix** — change request: implement it; reply `Fixed in <sha> — <what>`.
- **answer** — question: draft an accurate answer (verify in code, do not guess).
- **rebut** — disagreement: draft a reply with a sound rationale. Material
  disagreements or ones that touch plan decisions → ask the user first.
- **defer** — valid but out of scope: propose a follow-up (ticket/issue) in the reply.

Commit discipline follows `implement` Phase 6: **new** commits only, never amend,
rebase or rewrite. Subject `fixup! ` + the **exact subject of the branch's
original (non-fixup) commit** (`git log --reverse origin/<base>..HEAD`), footer
`Rev: <id>` (middle slash-segment of the branch name). One commit per logical fix
so replies can cite distinct shas. Stage only implementation files; never
`PLAN.md`/`REVIEW.md`.

## Phase 4 — CI

`gh pr checks`. For failures read the logs (`gh run view <run-id> --log-failed`),
investigate, fix in `fixup! ` commits as above. Flag suspected flakes or failures
also present on the base branch instead of "fixing" them.

## Phase 5 — Verify

Run the plan's verification steps, else natural checks for the changed code
(compile, relevant tests, LSP/lens diagnostics; `ensure-ci.sh` if the project
has one). Record results. Do not claim done on red checks.

## Phase 6 — Record in `REVIEW.md`

**Append** (never overwrite earlier sections) to `REVIEW.md`:

```markdown
## PR QA — Round <N>

PR: <url> · Base: <sha of HEAD before this round> · Head: <sha after>
Status: READY | BLOCKED (<reason>)

### Comments

#### <comment id> — <url>
- Author: <login> · Thread: <file:line or "issue comment">
- Excerpt: > <short quote>
- Disposition: fix | answer | rebut | defer
- Commits: <sha(s)> (fix only)
- Reply: <proposed reply text, without the `🤖 qa:` prefix>

### CI
<failing checks, cause, fix sha or flake/base-branch note>

### Base sync
<up to date | merged <sha> | behind, not merged (reason)>

### Verification
<commands run and results>
```

The `Base:` sha delimits the round's changes (`git diff <Base>..HEAD`) for `review`.

Report what was fixed and proposed; next step `review` (it reviews the round and
appends `## QA review — Round <N>`), then `rework`, then `qa` again to publish.

## Phase 7 — Publish (only after review/rework, with confirmation)

Preconditions: latest round reviewed, all CRITICALs done, SUGGESTIONs done or
rejected with rationale, verification green. Show the user the commits to push
and the final replies, including `rework` corrections. **Ask for explicit
confirmation** — these are externally visible actions.

1. `git push` (never `--force`). Failure → report, post nothing.
2. Post each reply prefixed `🤖 qa: ` — thread reply for inline review comments
   (`gh api repos/{owner}/{repo}/pulls/<n>/comments/<id>/replies -f body=...`),
   else an issue comment (`gh pr comment <n> --body ...`). After each post record
   the posted comment id next to the entry in `REVIEW.md`; on a re-run skip
   entries already recorded. A failed post → stop and report.
3. Do not resolve threads — leave that to the reviewers.
4. Add `Published: <ISO-8601 timestamp>` under the round's header.

`REVIEW.md` and `PLAN.md` stay uncommitted.
