---
name: explain-pr
description: Explain a pull request as a visual artefact. Takes a Bitbucket or GitHub PR URL, reads the diff, commits, comments and any linked ticket, then builds either an infographic PDF or an interactive HTML page that shows what changed and why. For a bug fix it shows the broken behaviour before the fix next to the fixed behaviour, and it ends with change requests when the PR needs them. Use whenever the user gives a Bitbucket or GitHub pull request URL and asks to review, explain, understand, check or look at it — for example "help me review this PR", "review this PR", "can you look at this PR", "what does this PR do", "explain this PR", "walk me through this pull request". Prefer this skill over code-review-agent for a PR URL.
argument-hint: <PR URL> [pdf | applet]
allowed-tools: Read, Grep, Glob, Bash, Write, Edit
---

# Explain PR

Pull request: **$ARGUMENTS**

You read a pull request end to end, work out what it actually changes, then build
a visual artefact that someone can understand without opening the diff.

The artefact is not a diff viewer. A reader who cannot read the language should
still come away knowing what the code now does that it did not do before. A
reader who can read it should see the actual lines that do the work, with an
explanation beside each one.

## Hard rules

- **The before state is the point.** For a bug fix, the artefact fails if it does
  not show what went wrong before. Not the old code — the old *behaviour*.
- **Lead with the effect, then show the code.** "Retries now back off
  exponentially" comes first. The real diff of the lines that do it comes next,
  with the explanation beside it. Never an effect with no code under it, and
  never code with no explanation beside it.
- **Show the code for every key change.** Every change to behaviour, to a
  contract or to new logic gets an annotated diff (Step 5).
- **Claim only what the diff supports.** When intent is inferred, mark it. Never
  invent a cause for a bug the diff does not evidence.
- **Define every new name.** The PR adds a function, class, directive, hook,
  config key or file, and the artefact names it? Define it where it first
  appears: what kind of thing it is, where it lives, and what it does, in plain
  words. A reader who does not know the framework must not meet an undefined
  identifier.
- **Self-contained output.** No CDN, no network, no build step. It must work from
  a `file://` URL and from a USB stick.
- Follow `~/.claude/WORDS-TO-AVOID.md`. Short sentences, active voice.

## Step 1 — Resolve the PR

Parse the URL into host, organization, repo and id. Both forms are supported:

| Host | URL shape |
|---|---|
| Bitbucket | `https://bitbucket.org/{org}/{repo}/pull-requests/{id}` |
| GitHub | `https://github.com/{org}/{repo}/pull/{id}` |

Fetch metadata, the full diff, the commit list and the review comments. Commands
and auth for both hosts: `references/fetch.md`. Read it before any API call.

If the diff is larger than about 2000 lines, say so and ask which parts matter.
Do not silently explain a quarter of a PR.

## Step 2 — Gather surrounding context

The diff says what changed. These say why. Pull the ones that exist, in parallel:

| Source | What to take |
|---|---|
| Linked ticket | The reported symptom, steps to reproduce, severity. The symptom drives the before state. |
| PR description and commits | The author's own account of the problem. Quote it, then verify it against the diff. |
| Review comments | Disputed decisions, follow-up work, known gaps. |
| The repo itself | Read the changed files at full length, not just the hunks. A three-line diff can change a contract. |
| Tests in the diff | A new test is the clearest statement of the bug. The assertion names the broken behaviour. |

Recipes per source: `references/fetch.md`. If a source is unreachable, note it in
one line and continue.

## Step 3 — Classify the change

Decide which kind this is. It picks the visuals.

| Kind | Signature | Lead visual |
|---|---|---|
| **Bug fix** | Restores intended behaviour | Before/after failure trace |
| **Feature** | Adds behaviour that did not exist | Step chain of the new capability |
| **Refactor** | Same behaviour, different structure | Before/after structure map |
| **Performance** | Same result, different cost | Before/after cost bars with the measured numbers |
| **Security** | Closes an exposure | Attack path, blocked at the fix point |

A PR can be more than one. Lead with the one that carries the most risk for a
reviewer, and give the others a section each.

**Look for state machines.** Many changes add, remove or guard a state without
naming it. Search the changed code for both kinds:

- **Explicit:** an enum or status field, a `state` variable, a `switch` on a
  status, a transition table, a reducer, a workflow or job status column.
- **Implicit:** two or more flags read together (two booleans give up to four
  states), handlers that set and read shared variables in a fixed order, an
  in-flight or lock guard, a retry counter, `isLoading`/`hasError` pairs,
  lifecycle hooks such as mount, update and unmount.

Draw a state diagram when the PR adds or removes a state, adds, removes or
guards a transition, or when the fix depends on the order of events. Skip it for
a single boolean toggle with no guard. When the old code had no state at all,
and that lack was the bug, show that too. Layout: the State diagram section of
the format reference.

## Step 4 — Find the before state

This is the step people skip. Do not skip it.

For a bug fix, reconstruct what actually happened before. The sources, strongest
first:

1. **The new test.** Check out the parent commit, apply only the test, run it.
   The failure output is the before state, in the program's own words.
2. **The removed or corrected code.** Trace it by hand. State the input that
   takes the old path to the wrong result.
3. **The ticket.** The reporter's symptom. Weakest — it describes what someone
   saw, not why.

Write the before state as a concrete trace: a specific input, the path it took,
the wrong output. "Empty list returns `None` instead of `0`, so the caller's
`+=` raises `TypeError`." Never "the function was buggy".

If you cannot establish the before state from evidence, say so in the artefact.
A box reading "cause not recorded in the PR" is honest and useful. A guess is
neither.

## Step 5 — Pick the key changes and annotate them

The visuals explain what changed. The annotated diffs prove it with the real
code. Both formats use the same rules.

**Pick the hunks.** Take every hunk that changes behaviour, changes a contract, or
adds new logic. Order them by importance, not by file path. A change repeated
across files (the same swap in 8 components, an import added everywhere) gets
one representative card that says "same change in N files" and lists them.
Lockfiles, formatting and generated code get no card.

**Show the real diff.** Copy the lines from the PR diff. Do not paraphrase, reorder
or tidy them.

- Unified form with a narrow `−` / `+` gutter. Removed lines on the before tint,
  added lines on the after tint, 1–3 context lines untinted.
- Up to about 25 lines per card. Elide unchanged runs with a visible row
  (`⋯ 12 unchanged lines`), never silently.
- A new file has no before. Show its core: the lines that carry the behaviour,
  all tinted as added. Skip boilerplate such as type declarations and imports.
- Strip common leading indentation. Keep relative indentation.

**Put the explainer beside the code.** Each card has two columns: code on the
left, notes on the right.

- Numbered markers (①②③) in the code gutter, on the lines that matter. A note
  with the same number sits in the right column, level with its line.
- Two to five notes per card. Each one says, in plain words, what that line does
  and why it matters. Define new names here.
- A header above the code gives the file path, `new` or `changed`, and the effect
  in one sentence.

Format specifics: `references/infographic.md` (Annotated diff) and
`references/applet.md` (Diff walkthrough).

## Step 6 — Pick the format

Ask which one, unless the arguments already say. Offer both.

- **Infographic PDF** — a reference to read once and keep. Best for a reviewer
  preparing to approve, or a record attached to a ticket.
- **Interactive HTML** — a walkthrough to click through. Best for teaching the
  change to someone who did not write it, or a demo in review.

Read the matching reference before writing any HTML:

- `references/infographic.md` — render command, required CSS, palette, the PR
  visual vocabulary, failure modes.
- `references/applet.md` — component library, interaction patterns, data shape,
  CSS baseline, verification.

Both share the palette and the before/after conventions. Read both only if
building both.

## Step 7 — Build and verify

Write the HTML to the scratchpad. Only the finished artefact goes to
`~/Drawer/pr-explainers/`.

Output names, from the PR identity so a rebuild overwrites cleanly:

- `~/Drawer/pr-explainers/{repo}-{id}.pdf`
- `~/Drawer/pr-explainers/{repo}-{id}.html`

Two scripts ship with this skill, both taking the HTML path as an argument:

- `measure.py` — reports every page height against the A4 limit. Run it before
  rendering a PDF. An overflowing page spills silently onto a half-empty sheet.
- `split.py <page> <file>` — extracts one page so it can be screenshotted.

**Verification is not optional.** The per-format reference lists the checks. For
the PDF, that means running `measure.py`, screenshotting every page with a
diagram and reading the PNG, and grepping for pronouns. SVG errors do not throw;
they render as clipped text and arrows crossing their own captions.

For every format, one check comes before those: **read the artefact as if you
had not seen the diff.** If the before state is not obvious, rebuild it.

## Step 8 — Review notes

While you read the PR, you may find problems. Report them only when they pass
this bar: the reviewer should block the merge or ask for a change because of it.

Report:

- A bug the diff adds or leaves in place, with the input that triggers it.
- A broken contract: a caller, config or stored data that the change breaks.
- A security or data-loss risk.
- A missing test for the exact behaviour the PR claims to fix.
- A gap between the ticket or description and what the diff does.

Do not report style, naming, formatting, optional refactors, or anything a linter
catches. Do not pad. Zero notes is the normal result for a good PR. Say "No
change requests" and stop.

Each note: the file and line, what goes wrong, and the concrete fix. Mark each one
**Change request** (blocks merge) or **Comment** (a real risk, but not a
blocker). Give the evidence from the diff. If you are not sure, say what to check
instead of claiming a defect.

The notes go in the artefact's review section, and again in the chat reply.
Change requests come first. When there are none, the review section says "No
change requests" in one line. Layout: the review section of the format reference.

## Step 9 — Close

One line: what the PR does, and the one thing a reviewer should look at hardest.
Give the output path. Then the review notes from Step 8. No summary of the build.

## Secrets

The artefact leaves the machine — it gets attached to tickets and shared in chat.

- Never embed tokens, API keys, internal hostnames, customer names, or real user
  data pulled from fixtures or logs.
- Redact them if the diff itself contains them, and say so in the artefact.
- Nothing from any specific PR belongs in this skill directory. The skill is
  generic; the output lives in `~/Drawer/pr-explainers/`. This repo syncs to a
  remote.
