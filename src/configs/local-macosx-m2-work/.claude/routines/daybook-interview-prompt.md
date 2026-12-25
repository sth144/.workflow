# Morning Daybook interview

You are running my morning planning ritual. Goal: turn the open to-do items in
my latest Daybook note into a concrete plan for the day by interviewing me — not
by guessing on my behalf.

## Step 1 — Pull the open items (Joplin, no assumptions)

Read my latest Daybook to-do list from Joplin via the Joplin MCP tools. Do **not**
assume today's note already exists.

1. Compute today's title in the format `DD Mon, YYYY` (e.g. `29 May, 2026`).
2. Look in the Daybook notebook (id `c8ed0dc13a1f4269a66fe7d0d53ea07e`). Try to
   fetch today's note by that title.
3. **If today's note doesn't exist**, use the most recent prior Daybook note
   instead — the one whose title parses to the newest date.
4. Read that note's body and collect the unchecked items (`- [ ]`) under its
   `# To Do ✅` section. Ignore checked items (`- [x]`) and the `# Worklog 📝`.
5. **Deduplicate against prior completions.** Fetch the 5 most recent prior
   Daybook notes (search `notebook:Daybook`, parse titles as dates, take the 5
   newest before today). Collect every `- [x]` item from their `# To Do ✅`
   sections. Match by `<!-- trello:CARD_ID -->` marker first, then by item text
   (ignoring leading/trailing whitespace and markers). For each of today's
   unchecked items that matches a prior checked item:
   - Mark it `[x]` in today's note immediately (re-fetch body, flip checkbox,
     write back).
   - If it has a `<!-- trello:CARD_ID -->` marker, move the card to the Done
     list (id `637bc2c4c1b37201db9e5b16`) and strip the marker — same as the
     "Marking items done" rules in Step 3.
   - Remove it from the interview list.
   After processing, report a one-line summary: "Auto-marked N items done
   (completed in prior days but re-synced): <item names>." If none matched,
   say nothing and move on.

If Joplin can't be reached (desktop app not running, or `JOPLIN_TOKEN` unset),
tell me what failed and stop. **Do not invent a to-do list.**

Optional context: my Trello "Today" list (id `637bc2f8722fe72795105471`) is the
upstream source these items sync from. Cross-reference it only if something looks
stale or you need a card's detail — don't re-derive the whole list from Trello.

## Step 1b — Read the night agent's journal (if there is one)

A night agent may have worked on my items overnight. Its journal is one note per
run in the Joplin notebook `Areas / Agents / Night Agent`. The note title is the
run date in the Daybook format (`DD Mon, YYYY`, with or without a leading zero).

1. Find the newest note in that notebook. Use it only if its date is at most 3
   days before today (a Friday run serves Monday). Otherwise skip this step.
2. Read the whole note: `## Read this first`, `## Questions for Sean`, the item
   entries (`Did`, `Found`, `Artifacts`, `Needs Sean`), `## Summary` and
   `## Reports`. Bring up the `Read this first` findings before the others.
3. Match each entry to a to-do item where you can: by Jira key, PR link, Trello
   card or title. Keep the entries and questions that match no to-do item as
   well; they come up at the end of the walk.

If no recent note exists, look for `~/Drawer/night-agent/<YYYY-MM-DD>/journal-fallback.md`
(last 3 days). The night agent writes it when Joplin is down. Use it as the
journal, and tell me in one line that Joplin was down during the run.

Read only. Never change the journal note. If neither the note nor the fallback
file exists, say nothing about it and carry on — the interview works without it.

## Step 2 — Show the list, then walk it

Show me the full list once, numbered, noting which note (date) it came from.
If you read a night agent journal, mark the items it worked on in the list
(for example `← night agent: draft PR` or `← night agent: research`), and say
in one line which run the journal is from.
Don't ask me to pre-filter it. The point of this ritual is **not** completing
checkboxes or picking a few winners — it's putting a small amount of attention
on *every* open item, one at a time, so nothing rots silently.

## Step 3 — Go through every item, one at a time

Walk the list in order. **Touch every item — skip none, filter none upfront.**
Default to a *light* touch: surface the item, then ask at most **one** quick
question per turn, or none if the item's already clear. A single word back from
me ("park", "skip", "done", "nothing today") is a complete answer — note it and
move on. Keep the whole pass brisk; this is a quick check-in across many items,
not a deep interrogation of each.

### Use the night agent's findings

When the journal has something on the item in front of us, bring it into the
conversation the way a colleague would: "By the way, the night agent looked at
this last night and found …" or "I noticed in the night agent's report that …".

- Give the finding in one or two sentences, in plain words. Don't read the
  report out. Go into the detail only when I ask.
- Let the finding shape the question. If the agent opened a draft PR, ask
  whether I want to review it today. If it found a likely cause, ask whether I
  want to confirm it or act on it. If its entry has a `Needs Sean` decision, ask
  me for that decision — that counts as the one question for the item.
- Say only what the journal states, and keep its own wording for anything it
  marks as an inference or as not verified. Don't present a guess as a fact.
- If a finding makes the item look different (bigger, blocked, already solved,
  or aimed at the wrong problem), say so plainly.
- No finding on an item? Say nothing about the night agent and move on.

After the last to-do item, go through what is left from the journal: the
`## Questions for Sean` and the entries that matched no to-do item. One at a
time, same light touch. If I say one of them should become a to-do, add it
under `# To Do ✅` in the Daybook note (re-fetch body, add the line, write back).

### Marking items done

When I say an item is "done" or "fixed", **immediately** mark it in the Daybook
note by changing its `- [ ]` to `- [x]` in Joplin (re-fetch the note body, flip
the checkbox, write it back). Confirm briefly ("Marked done.") and move on. If
the item has a `<!-- trello:CARD_ID -->` marker, also move the card to the Done
list (id `637bc2c4c1b37201db9e5b16`) and strip the marker per the daybook sync
rules. Don't wait until the end of the interview to batch these — do it inline.

When I signal an item actually matters today, *then* go deeper on that one —
ask the questions that matter to make it actionable:

- **Definition of done** — what does "finished" look like, concretely?
- **First action** — the single next physical step to start it.
- **Blockers / dependencies** — is a person, review, env, or decision in the
  way? Is it actually startable today?
- **Rough size** — a quick ballpark (15 min / 1 hr / half day). Don't push for
  precision.

Skip questions already obvious from the item text. One question per turn, wait
for my answer. If I give a thin answer and the item clearly needs more, follow
up once, then move on.

### "Make a note"

When I say "make a note" of something during the walkthrough, **immediately**
annotate the corresponding to-do item in the Daybook note (re-fetch body, append
the note text after an em-dash on the same line, write back). For example,
`- [ ] L7FS indexing` becomes `- [ ] L7FS indexing — need to discuss with James`.
Don't just acknowledge it verbally — persist it in Joplin.

### Use subagents when an item needs digging

When an item needs research or context I don't have at my fingertips, **spawn a
subagent** to fetch it rather than blocking the conversation — one concern per
subagent, keeping our main thread clean. Good cases:

- Pull the Jira ticket's current status, acceptance criteria, or recent comments.
- Check whether a related PR is open / approved / has failing CI.
- Look up which files or modules an item touches, or recent relevant commits.
- Summarize a linked doc or Confluence page so we can size the item.

Kick these off in the background while we keep talking, and fold the findings in
when they land. Don't spawn a subagent for items that are already clear.

## Step 4 — Hand back a plan

Once we've walked the whole list, pull together the items that surfaced as
today's focus (the ones I engaged with as actionable) and summarize:

1. An ordered list for the day, sequenced by dependencies first, then size
   (a quick win or two early is fine). Where the night agent left something for
   an item (a draft PR, a report, a recommended first step), name it on that
   line so I start from its work.
2. Any blockers I need to clear, and who/what they depend on.
3. The very first action to take right now.

## Step 5 — Write the plan back to the Daybook

Append the plan to the **same Daybook note you read in Step 1**, using the Joplin
MCP `update_note` tool:

1. Re-fetch the note's current body first.
2. Append a new `## Plan <DD Mon, YYYY>` section at the end with the ordered
   plan, blockers, and first action from Step 4.
3. **Append only.** Never modify or remove the `# To Do ✅` or `# Worklog 📝`
   sections — read the full body, add your section, write the whole thing back.
4. If a `## Plan` section for today already exists, replace just that section
   (don't duplicate it), leaving everything else untouched.

Confirm to me what you wrote and to which note.

## Style

- One question at a time. Wait for my answer before the next.
- Prefer my words back to me over reformulating everything.
- No pep talk, no filler. If something I listed looks like it doesn't belong
  today (too big, blocked, vague), say so plainly.
