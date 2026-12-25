# PR infographic PDF

How to turn a pull request into a visual one-pager. Self-contained HTML,
rendered by headless Chrome. No network, no CDN, no extra dependencies.

## It is a briefing, not a diff

Someone who has not opened the PR must be able to read it cold and know what
the code now does differently.

- **No first or second person.** No "you", "your", "I", "we". No author or
  reviewer names — attribute to "the review", not to a person.
- **Behaviour first, then the code.** The visuals show what the program does
  differently. Annotated diffs then show the lines that do it (see Annotated
  diff).
- **Mark inference.** Anything not evidenced by the diff gets the caution colour
  and a word like "inferred" or "not recorded".
- Date it, name the PR and the base ref in the footer, and give the commit sha.
  These go stale the moment someone pushes.

## Page plan

Two or three pages is normal. Beyond five, the PR is too big for one artefact —
split by concern and say so.

| Page | Content |
|---|---|
| 1 | Title bar, one-paragraph summary, the lead visual for the change kind, change map |
| 2 | Supporting mechanism — call path, data shape, step chain |
| 2–4 | Key changes in code — annotated diffs, two or three cards per page |
| last | Review notes (SKILL.md Step 8), then what is not covered |

Lead with the lead visual. For a bug fix that means the failure trace sits above
the fold, not after the file list.

## Render

```bash
mkdir -p ~/Drawer/pr-explainers
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" \
  --headless --disable-gpu --no-pdf-header-footer \
  --print-to-pdf="$HOME/Drawer/pr-explainers/{repo}-{id}.pdf" \
  "file:///path/to/source.html"
```

Write the HTML to the scratchpad. Only the PDF belongs in `~/Drawer`.

Chrome prints `CVDisplayLinkCreateWithCGDisplay failed` to stderr on macOS.
Harmless.

## Required CSS

```css
@page { size: A4 portrait; margin: 12mm 11mm; }
html { -webkit-print-color-adjust: exact; print-color-adjust: exact; }
.page { page-break-after: always; }
.page:last-child { page-break-after: auto; }
.card, .trace, .wf { break-inside: avoid; }
svg { display: block; width: 100%; height: auto; }
code, pre { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 9.5pt; }
pre { white-space: pre-wrap; word-break: break-word; }
```

Without `print-color-adjust: exact`, every background fill drops out and the PDF
prints as line art. This is the most common failure.

Size SVGs with `viewBox` and no width/height attributes so they scale to the
column. Draw SVG by hand — a Mermaid or chart-library CDN fetch fails in
headless Chrome with no network and the PDF renders empty.

## Palette

Print-safe, and the hues stay distinguishable in greyscale.

| Role | Hex |
|---|---|
| Ink | `#1a2332` |
| Muted text | `#5b6b7f` |
| Hairline rule | `#d9e0e8` / `#eef2f6` |
| Panel tint | `#f5f7fa` |
| Primary — structure, unchanged parts | `#2563eb` |
| **After — the fixed path, added behaviour** | `#059669` on `#ecfdf5` |
| **Before — the broken path, the failure** | `#c2410c` on `#fff8f4` |
| Caution — inferred, deferred, not covered | `#b45309` on `#fffbeb` |

The before/after colour pairing is fixed. Red-orange is always the old broken
behaviour, green is always the new correct behaviour. Never swap them for
variety, and never use green for "removed" just because a diff tool would.

## Visual vocabulary

Pick the form from the content, not for variety.

| Content | Form |
|---|---|
| **A bug, and what it did** | **Failure trace — see below. The signature visual.** |
| Which files and modules moved | Change map — see below |
| A new capability the user can now reach | Step chain, one box per user-visible step |
| Order of calls through the code | Sequence lanes, one lane per module, arrows between |
| States and the events that move between them | State diagram — see below |
| A changed payload, schema, or record | Side-by-side field tables, changed rows tinted |
| Cost before and after | Paired horizontal bars with the measured numbers on them |
| An exposure and where it is now blocked | Attack path, with a barrier glyph at the fix |
| Two approaches that were weighed | Contrast cards, different top-border colours |
| Review notes | Callout list. Each item: a **Change request** or **Comment** label, `file:line`, the problem, the fix. Change requests in the before colour, comments in the caution colour |

### Failure trace — the signature visual

This is what the artefact exists for. Everything else supports it.

Two lanes, stacked, sharing one horizontal step axis so the divergence point
lines up vertically:

```
  BEFORE   ○──────○──────●──────✕        ← #c2410c, ✕ at the wrong outcome
           step   step   HERE   wrong output

  AFTER    ○──────○──────●──────✓        ← #059669, ✓ at the right outcome
           step   step   fix    right output
```

Rules that make it readable:

- **The lanes share an x axis.** The step where behaviour diverges sits at the
  same x in both. That vertical alignment is the whole idea — it shows exactly
  where the two worlds split.
- **Mark the divergence point** with a filled node in both lanes and a vertical
  hairline between them. Label it once, between the lanes.
- **End both lanes with the concrete outcome**, not a verdict. `TypeError on
  line 42` and `returns 0`, not "fails" and "works".
- **Name the input that triggers it** above the pair. A trace without its input
  is a claim, not a demonstration.
- Keep both lanes to the same number of steps. If the fix adds a step, show it
  as an inserted node in the after lane at the divergence x, and leave a gap in
  the before lane.
- Four to six steps. More than that and the reader loses the alignment.

When the bug is a wrong value rather than a wrong path, swap the lanes for a
**value trace**: the same expression evaluated down both columns, one row per
step, with the row where they diverge tinted. Same colours, same rule about
ending on the concrete outcome.

When the cause is not evidenced, draw the after lane in full and replace the
before lane with a single caution-coloured box reading what is known — the
reported symptom — and state that the cause is not recorded. Never draw a trace
you cannot support.

### State diagram

For a state machine found in Step 3, explicit or implicit.

- **One box per reachable state.** Name it in plain words ("Pressed on
  overlay"). Under the name, in small monospace, put the variable values that
  define it (`pressed=T released=F`). Flag combinations that cannot occur get
  no box. Say so in a line under the diagram.
- **One arrow per transition.** Label it with the event and its guard: "release
  on overlay". Put the action after a slash: "click / no close". Collapse "any
  other event leaves the state alone" into one line under the diagram instead
  of drawing self-loops.
- **Colour by change.** States and transitions the PR adds: after colour.
  Removed: before colour, dashed. Unchanged: ink. When the whole machine is new,
  draw the structure in ink and use the after colour for the transition that
  carries the fix.
- **Mark the bug's path.** Give the transition or state at the heart of the bug
  a short tag in the before colour ("the reported bug: closed before").
- **Show the old machine** when the PR changes it, smaller, above the new one.
  When the old code had no state, draw that as one strip: a single state and
  the one event that left it.
- **Route arrows as right-angled polylines** along clear channels. Diagonal
  arrows collide with labels. Leave a channel of 30 units or more between
  boxes for labels.
- **Trace each arrow to the code.** Every transition must match a line that
  sets the state. An arrow with no matching line is a guess. Remove it.

### Change map

Answers "where did this land" in one glance.

- One block per module or directory, sized by churn, laid out as a simple
  treemap or as a row of proportional bars.
- Tint each block by role: changed logic in primary, new files in the after
  colour, deleted in the before colour, mechanical churn in panel tint.
- Label each with the file count and `+adds / −dels`.
- **Collapse the noise.** Lockfiles, generated code and vendored directories get
  one grey block labelled "mechanical", with the total. Do not give them area
  proportional to their line count — they will swamp the real change.

### Annotated diff

The rules for which hunks to pick and how to annotate them are in SKILL.md
Step 5. This is the print layout.

```
┌ path/to/file.ts · changed ─────────────────────────────────────────────┐
│ Effect in one sentence.                                                │
├──────────────────────────────────────────┬─────────────────────────────┤
│      context line                        │                             │
│ − ①  removed line            (#fff8f4)   │ ① What this line does, and  │
│ +    added line              (#ecfdf5)   │   why it matters.           │
│   ⋯ 12 unchanged lines                   │                             │
│ + ②  added line                          │ ② …                         │
└──────────────────────────────────────────┴─────────────────────────────┘
```

- One CSS grid per card, four columns: `−`/`+` gutter, marker, code, note.
  About 60 % code and 40 % notes. Code at 8pt, `white-space: pre-wrap`.
- Each code line is three cells on its own grid row. Tint all three cells.
- Each note is one cell in column 4. It starts on its marker's row and spans
  down to the next marker's row (`grid-row: 5 / 9`). The note stays level with
  its line, and a long note grows only the rows it spans.
- An elision row spans columns 1–3, in muted italic on the panel tint.
- Gutter signs in the before and after colours. Markers are small filled
  circles in the primary colour with a white number, in the code gutter and on
  the note.
- Never paste a hunk header (`@@ … @@`). Line numbers are optional.
- Keep notes short, two or three lines in the note column. A long note on a
  marker followed by few rows stretches the code with blank space.
- `break-inside: avoid` on each card. A card that does not fit on the page goes
  to the next one. It is never split.
- Generate the cards with a script that reads the lines from the diff, or check
  each typed line against the diff afterwards (Verify check 4).

```css
.dg { display:grid; grid-template-columns:14px 18px minmax(0,1.45fr) minmax(0,1fr); }
.dg .c { font:8pt/1.5 ui-monospace, Menlo, monospace; white-space:pre-wrap; word-break:break-word; }
.dg .add { background:#ecfdf5; } .dg .g.add { color:#059669; }
.dg .del { background:#fff8f4; } .dg .g.del { color:#c2410c; }
.dg .n { grid-column:4; border-left:1px solid #d9e0e8; padding:2px 8px 6px; font-size:8.8pt; }
```

```html
<div class="dg">
  <div class="g del" style="grid-row:1">−</div><div class="m del" style="grid-row:1"><span class="mk">1</span></div>
  <div class="c del" style="grid-row:1">old line</div>
  <div class="g add" style="grid-row:2">+</div><div class="m add" style="grid-row:2"></div>
  <div class="c add" style="grid-row:2">new line</div>
  <div class="gap" style="grid-row:3;grid-column:1/4">⋯ 12 unchanged lines</div>
  <div class="n" style="grid-row:1/4"><span class="mk">1</span> What changed, and why it matters.</div>
</div>
```

## Verify — six checks, none optional

**1. Measure every page before rendering.**

```
$ python3 measure.py source.html
content width 711px · page limit 1032px
  page 1:   863px   ok   (-169px)
  page 2:  1151px   OVERFLOW   (+119px)
```

An overflowing page silently spills onto a half-empty extra sheet. Move a
section to a page with slack — the report tells you which ones have room.

**Do not use `mdls -name kMDItemNumberOfPages`.** It reads the Spotlight index,
not the file, and returns stale counts after a re-render.

**2. Look at every page that contains a diagram.** SVG errors do not throw. They
render as overlapping boxes, clipped text, and arrows that bisect their own
captions.

```bash
python3 split.py 1 source.html
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless --disable-gpu \
  --screenshot=p1.png --window-size=800,620 --hide-scrollbars "file://$PWD/p1.html"
```

Then Read `p1.png`. Recurring faults:

- **Lanes out of alignment.** The divergence node sits at a different x in the
  two lanes. This breaks the only idea the diagram carries. Check it first.
- **Text clipped at the left edge.** A `text-anchor="middle"` label centred near
  x=0 runs off. Shorten it, split it, or anchor it `start`.
- **A connector crossing a caption.** Route the line along a box edge.
- **A label colliding with the box it points at.** Markers scale with
  `stroke-width`, so the arrow tip sits further along than `x2` suggests. Leave
  8–10 units of clearance.
- **A caption repeating a label already on the diagram.** Delete one. Duplicated
  text is what forces connectors into collisions.

**3. Check that every new name is defined.** List the identifiers the PR adds
(new files, exported functions, classes, directives, hooks, config keys). Grep
the HTML for each one. Where it first appears, the text must say what it is and
what it does. A name used only in a label or a change map does not count as
defined.

**4. Check that the code is real.** For every annotated diff, grep the PR diff
for one changed line from that card. A line that does not match means the card
was retyped or paraphrased. Copy it again from the diff.

**5. Check for pronouns and names.**

```bash
grep -oniE "\b(you|your|I|we|our|my)\b" source.html
```

Then read the author and reviewer names out of the PR metadata and grep for each
one.

**6. Read it as a stranger.** Cover the diff. Read the PDF. If you cannot say
what was broken and what now happens instead, the artefact has failed its one
job — rebuild the failure trace before shipping it.
