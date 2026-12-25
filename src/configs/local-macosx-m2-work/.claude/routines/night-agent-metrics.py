#!/usr/bin/env python3
"""Token and usage-window metrics for one night agent run.

Usage:
    night-agent-metrics.py session <output folder> <session id>
    night-agent-metrics.py start   <output folder>
    night-agent-metrics.py report  <output folder>

`session` adds a session id to `session-ids.txt` in the output folder.
`start` saves the usage-window reading as `usage-start.json`. It keeps a file
that exists, so a resumed run keeps its first reading.
`report` prints a `## Metrics` section in markdown.

The token counts come from the Claude Code transcripts of the recorded sessions
and their subagents. The window readings come from the `ccstatusline` usage
cache, which the status line of a running session keeps up to date.
"""

from __future__ import annotations

import glob
import json
import os
import sys
import time
from datetime import datetime

PROJECTS_DIR = os.path.expanduser("~/.claude/projects")
USAGE_CACHE_GLOB = os.path.expanduser("~/.cache/ccstatusline/usage-*.json")
SESSION_FILE = "session-ids.txt"
START_FILE = "usage-start.json"
TOKEN_KEYS = (
    "input_tokens",
    "cache_creation_input_tokens",
    "cache_read_input_tokens",
    "output_tokens",
)
# (label, key of the percentage, key of the reset time) in the usage cache.
WINDOWS = (
    ("Five-hour window", "sessionUsage", "sessionResetAt"),
    ("Weekly window", "weeklyUsage", "weeklyResetAt"),
    ("Weekly Fable window", "fableUsage", "fableResetAt"),
)
STALE_SECS = 600


def read_usage_cache() -> dict | None:
    """Return the newest usage reading with its age, or None when there is none."""
    paths = [p for p in glob.glob(USAGE_CACHE_GLOB) if not p.endswith(".lock")]
    if not paths:
        return None
    path = max(paths, key=os.path.getmtime)
    try:
        with open(path, encoding="utf-8") as handle:
            data = json.load(handle)
    except (OSError, ValueError):
        return None
    keys = {key for window in WINDOWS for key in window[1:]}
    reading = {key: data.get(key) for key in keys}
    reading["read_at"] = os.path.getmtime(path)
    return reading


def record_session(out_dir: str, session_id: str) -> None:
    """Add a session id to the list for this run, once."""
    path = os.path.join(out_dir, SESSION_FILE)
    known = read_session_ids(out_dir)
    if session_id and session_id not in known:
        with open(path, "a", encoding="utf-8") as handle:
            handle.write(session_id + "\n")


def read_session_ids(out_dir: str) -> list[str]:
    """Return the session ids recorded for this run."""
    try:
        with open(os.path.join(out_dir, SESSION_FILE), encoding="utf-8") as handle:
            return [line.strip() for line in handle if line.strip()]
    except OSError:
        return []


def save_start(out_dir: str) -> None:
    """Save the usage reading at the start of the run, unless one exists."""
    path = os.path.join(out_dir, START_FILE)
    reading = read_usage_cache()
    if os.path.exists(path) or reading is None:
        return
    with open(path, "w", encoding="utf-8") as handle:
        json.dump(reading, handle)


def transcript_paths(session_ids: list[str]) -> tuple[list[str], list[str]]:
    """Return the main transcripts and the subagent transcripts of the sessions."""
    mains: list[str] = []
    subagents: list[str] = []
    for session_id in session_ids:
        mains += glob.glob(os.path.join(PROJECTS_DIR, "*", session_id + ".jsonl"))
        subagents += glob.glob(
            os.path.join(PROJECTS_DIR, "*", session_id, "subagents", "*.jsonl")
        )
    return sorted(mains), sorted(subagents)


def assistant_usage(line: str) -> tuple[str, dict, str] | None:
    """Return (message id, usage, timestamp) for an assistant line, else None."""
    try:
        entry = json.loads(line)
    except ValueError:
        return None
    message = entry.get("message")
    if entry.get("type") != "assistant" or not isinstance(message, dict):
        return None
    usage = message.get("usage")
    if not usage or not message.get("id"):
        return None
    return message["id"], usage, entry.get("timestamp", "")


def collect_calls(paths: list[str], calls: dict) -> None:
    """Add the model calls of the transcripts to `calls`, keyed by message id.

    One message can fill more than one line, and a restarted session repeats
    the lines of the session before it. The key keeps each call once.
    """
    for path in paths:
        try:
            with open(path, encoding="utf-8") as handle:
                for line in handle:
                    found = assistant_usage(line)
                    if found:
                        calls.setdefault(found[0], found[1:])
        except OSError:
            continue


def sum_tokens(calls: dict) -> dict:
    """Sum each token count over the calls."""
    totals = dict.fromkeys(TOKEN_KEYS, 0)
    for usage, _ in calls.values():
        for key in TOKEN_KEYS:
            totals[key] += usage.get(key) or 0
    return totals


def run_minutes(calls: dict) -> int | None:
    """Minutes from the first model call to the last one."""
    stamps = sorted(stamp for _, stamp in calls.values() if stamp)
    if not stamps:
        return None
    first, last = (
        datetime.fromisoformat(stamp.replace("Z", "+00:00"))
        for stamp in (stamps[0], stamps[-1])
    )
    return round((last - first).total_seconds() / 60)


def window_line(label: str, used_key: str, reset_key: str, start, end) -> str:
    """One markdown line for a usage window."""
    if end is None or end.get(used_key) is None:
        return f"- {label}: no reading."
    now_used = end[used_key]
    if start is None or start.get(used_key) is None:
        return f"- {label}: {now_used}% used now. No reading from the start of the run."
    if start.get(reset_key) != end.get(reset_key):
        return (
            f"- {label}: {now_used}% used now. The window reset during the run, "
            "so the amount that the run used is not known."
        )
    used = now_used - start[used_key]
    return (
        f"- {label}: the run used {used}% "
        f"({start[used_key]}% at the start, {now_used}% now). "
        "This includes other sessions that ran at the same time."
    )


def age_note(name: str, reading, reference: float) -> str | None:
    """A line that says a reading was old when it was taken, or None."""
    if reading is None:
        return None
    age = reference - reading["read_at"]
    if age <= STALE_SECS:
        return None
    return f"- The {name} reading was {round(age / 60)} minutes old when it was taken."


def load_start(out_dir: str) -> tuple[dict | None, float]:
    """Return the start reading and the time when it was saved."""
    path = os.path.join(out_dir, START_FILE)
    try:
        with open(path, encoding="utf-8") as handle:
            return json.load(handle), os.path.getmtime(path)
    except (OSError, ValueError):
        return None, 0.0


def report(out_dir: str) -> str:
    """Build the `## Metrics` section."""
    session_ids = read_session_ids(out_dir)
    mains, subagents = transcript_paths(session_ids)
    main_calls: dict = {}
    collect_calls(mains, main_calls)
    all_calls = dict(main_calls)
    collect_calls(subagents, all_calls)
    totals = sum_tokens(all_calls)
    main_out = sum_tokens(main_calls)["output_tokens"]
    minutes = run_minutes(all_calls)
    start, start_saved = load_start(out_dir)
    end = read_usage_cache()

    lines = ["## Metrics", ""]
    if not all_calls:
        lines.append("- Tokens: no transcript found for the recorded sessions.")
    else:
        lines += [
            f"- Run time: {minutes} minutes from the first model call to the last one.",
            f"- Sessions counted: {len(mains)} main and {len(subagents)} subagent. "
            f"Model calls: {len(all_calls)}.",
            f"- Output tokens: {totals['output_tokens']:,} "
            f"({main_out:,} main, {totals['output_tokens'] - main_out:,} subagents).",
            f"- Input tokens: {totals['input_tokens']:,} not cached, "
            f"{totals['cache_creation_input_tokens']:,} written to the cache, "
            f"{totals['cache_read_input_tokens']:,} read from the cache.",
        ]
    lines += [window_line(*window, start, end) for window in WINDOWS]
    notes = (age_note("start", start, start_saved), age_note("end", end, time.time()))
    lines += [note for note in notes if note]
    return "\n".join(lines)


def main(argv: list[str]) -> int:
    """Run one command. Returns the exit status."""
    if len(argv) == 4 and argv[1] == "session":
        record_session(argv[2], argv[3])
    elif len(argv) == 3 and argv[1] == "start":
        save_start(argv[2])
    elif len(argv) == 3 and argv[1] == "report":
        print(report(argv[2]))
    else:
        print(__doc__, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
