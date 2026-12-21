#!/bin/bash
# night-agent.sh — launcher and supervisor for the autonomous night agent.
#
# Invoked by com.workflow.night-agent at 17:00. It starts one Claude Code session
# in the shared `claude-forks` tmux session (through fork_session.sh --handoff),
# seeded with night-agent-prompt.md, and then supervises that session until one
# of these is true:
#
#   - the agent created the DONE file (no work left)
#   - the morning cutoff is reached (NIGHT_AGENT_CUTOFF, default 07:00)
#   - the kill switch file exists (~/.claude/routines/state/night-agent/STOP)
#   - the resume or restart budget is spent
#
# How the supervisor reads the session (Claude Code 2.1.234 or later):
#
#   idle   `claude agents --json` lists each interactive session with its pid and
#          a `status` of `busy` or `idle`. The tmux pane pid is the claude pid.
#          Idle on NIGHT_AGENT_IDLE_POLLS polls in a row, with no DONE file,
#          means "idle with work left": the supervisor types a resume message
#          into the pane.
#   limit  When a claude.ai usage limit stops a turn, the CLI itself waits in the
#          open session and continues after the reset. The pane then shows
#          `Usage limit reached · limit resets 3:45pm` and
#          `Continuing automatically at 3:45pm`. A typed prompt CANCELS that
#          wait, so the supervisor reads the pane before each resume and sends
#          nothing while the CLI waits. It acts only in the cases where the CLI
#          does not continue alone: after a long sleep (`Press enter to
#          continue`) it presses Enter, and when no wait is active (the CLI
#          stops after three automatic continuations) it sends a prompt every
#          NIGHT_AGENT_LIMIT_RETRY_SECS, which starts the wait again.
#
# Permission prompts are off: FORK_SESSION_SKIP_PERMS=1 makes fork_session.sh
# start the worker with `claude --dangerously-skip-permissions`.
#
# All settings are environment variables with defaults; see the block below.

set -uo pipefail

ROUTINES_DIR="$HOME/.claude/routines"
CUTOFF="${NIGHT_AGENT_CUTOFF:-07:00}"                   # HH:MM, local time
START="${NIGHT_AGENT_START:-17:00}"                     # HH:MM, must match the plist
POLL_SECS="${NIGHT_AGENT_POLL_SECS:-60}"
IDLE_POLLS="${NIGHT_AGENT_IDLE_POLLS:-2}"               # idle polls in a row before a resume
MAX_RESUMES="${NIGHT_AGENT_MAX_RESUMES:-40}"
MAX_RESTARTS="${NIGHT_AGENT_MAX_RESTARTS:-3}"           # new panes after the session died
LIMIT_RETRY_SECS="${NIGHT_AGENT_LIMIT_RETRY_SECS:-900}"
PROMPT_FILE="${NIGHT_AGENT_PROMPT_FILE:-$ROUTINES_DIR/night-agent-prompt.md}"
SESSION_CWD="${NIGHT_AGENT_CWD:-$HOME}"
OUT_ROOT="${NIGHT_AGENT_OUT_ROOT:-$HOME/Drawer/night-agent}"
STATE_DIR="${NIGHT_AGENT_STATE_DIR:-$ROUTINES_DIR/state/night-agent}"
LOG="${NIGHT_AGENT_LOG:-$ROUTINES_DIR/logs/night-agent.log}"
KILL_FILE="$STATE_DIR/STOP"
LOCK_DIR="$STATE_DIR/lock"
FORK_SESSION="${NIGHT_AGENT_FORK_SESSION:-/usr/local/src/workflow-macos-1095/src/utils/macosx/host_relay/fork_session.sh}"
[ -f "$FORK_SESSION" ] || FORK_SESSION="/usr/local/bin/host_relay/fork_session.sh"
METRICS="${NIGHT_AGENT_METRICS:-$ROUTINES_DIR/night-agent-metrics.py}"

RESUME_MSG="Night agent supervisor: you went idle and the DONE file does not exist. Read plan.md in the output folder and continue with the next item. If no useful work is left, finish the journal note and the Daybook pointer, then create the DONE file."
CUTOFF_MSG="Night agent supervisor: the cutoff is reached. Start no new item. Bring the current item to a safe state, write its journal entry, update the Daybook pointer and plan.md, then stop."

mkdir -p "$ROUTINES_DIR/logs" "$STATE_DIR"

log() {
	printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$LOG"
}

# ---- Environment (launchd gives a minimal PATH and no login profile) ----------
load_env() {
	# source_env_files.sh and nvm.sh are not safe under `set -eu`.
	set +u
	if [ -f /usr/local/bin/os/source_env_files.sh ]; then
		# shellcheck source=/dev/null
		source /usr/local/bin/os/source_env_files.sh
	fi
	if [ -d "$HOME/.nvm" ]; then
		export NVM_DIR="$HOME/.nvm"
		# shellcheck source=/dev/null
		source "$NVM_DIR/nvm.sh"
	fi
	set -u
	export PATH="$HOME/bin:$HOME/.local/bin:/usr/local/bin:/opt/homebrew/bin:$PATH"
	# A claude started from another claude session refuses to list or start.
	unset CLAUDECODE CLAUDE_CODE_ENTRYPOINT
}

# ---- Time window --------------------------------------------------------------
# Epoch of HH:MM ($1) on today's date, shifted by $2 days (BSD date).
epoch_at() {
	date -j -v"${2:-+0}"d -f '%Y-%m-%d %H:%M:%S' "$(date +%Y-%m-%d) $1:00" +%s
}

# Sets START_EPOCH (most recent START), CUTOFF_EPOCH (next CUTOFF), RUN_DATE and
# DAYBOOK_TITLE. Returns 1 when now is outside the START..CUTOFF window, which
# happens when launchd replays a missed 17:00 after the cutoff.
compute_window() {
	local now
	now=$(date +%s)
	START_EPOCH=$(epoch_at "$START")
	[ "$START_EPOCH" -le "$now" ] || START_EPOCH=$(epoch_at "$START" -1)
	CUTOFF_EPOCH=$(epoch_at "$CUTOFF")
	[ "$CUTOFF_EPOCH" -gt "$now" ] || CUTOFF_EPOCH=$(epoch_at "$CUTOFF" +1)
	RUN_DATE=$(date -r "$START_EPOCH" +%Y-%m-%d)
	DAYBOOK_TITLE=$(LC_ALL=C date -r "$START_EPOCH" '+%d %b, %Y')
	# 25 h allows for the long day at the end of daylight saving time.
	[ $((CUTOFF_EPOCH - START_EPOCH)) -lt 90000 ]
}

# ---- Lock ---------------------------------------------------------------------
acquire_lock() {
	local holder
	if mkdir "$LOCK_DIR" 2>/dev/null; then
		echo $$ > "$LOCK_DIR/pid"
		return 0
	fi
	holder=$(cat "$LOCK_DIR/pid" 2>/dev/null || true)
	if [ -n "$holder" ] && kill -0 "$holder" 2>/dev/null; then
		log "another run holds the lock (pid $holder); exit"
		return 1
	fi
	log "remove stale lock (pid ${holder:-unknown})"
	rm -rf "$LOCK_DIR"
	mkdir "$LOCK_DIR" && echo $$ > "$LOCK_DIR/pid"
}

release_lock() {
	[ "$(cat "$LOCK_DIR/pid" 2>/dev/null)" = "$$" ] && rm -rf "$LOCK_DIR"
}

# ---- Session probes -----------------------------------------------------------
pane_alive() {
	local cmd
	cmd=$(tmux display-message -p -t "$PANE" '#{pane_current_command}' 2>/dev/null) || return 1
	case "$cmd" in claude*) return 0 ;; esac
	return 1
}

# Field $1 (status, sessionId) of the session whose pid is the pane pid.
session_field() {
	local pid
	pid=$(tmux display-message -p -t "$PANE" '#{pane_pid}' 2>/dev/null) || return 1
	claude agents --json 2>/dev/null \
		| jq -r --argjson p "$pid" --arg f "$1" '.[] | select(.pid == $p) | .[$f] // empty' 2>/dev/null
}

# Usage-limit state from the last lines of the pane: waiting | stale | limited | none.
limit_state() {
	local tail_text
	tail_text=$(tmux capture-pane -p -t "$PANE" 2>/dev/null | grep -v '^[[:space:]]*$' | tail -n 15)
	if grep -qi 'Press enter to continue' <<< "$tail_text"; then
		echo stale
	elif grep -qiE 'Continuing automatically at|Continuing shortly' <<< "$tail_text"; then
		echo waiting
	elif grep -qiE 'Usage limit reached|hit your (session|weekly) limit|Automatic continue (stopped|cancelled)' <<< "$tail_text"; then
		echo limited
	else
		echo none
	fi
}

send_text() {
	tmux send-keys -t "$PANE" -l -- "$1"
	sleep 1
	tmux send-keys -t "$PANE" Enter
}

# ---- Start and restart --------------------------------------------------------
# Runs fork_session.sh with "$@" and sets PANE to the new pane id.
spawn() {
	local out
	out=$(FORK_SESSION_SKIP_PERMS=1 bash "$FORK_SESSION" "$@" 2>&1)
	log "fork_session: $(tr '\n' ' ' <<< "$out")"
	PANE=$(grep -o 'in pane %[0-9]*' <<< "$out" | grep -o '%[0-9]*' | head -1)
	[ -n "$PANE" ]
}

# The session file appears a few seconds after claude starts.
read_session_id() {
	local i
	for i in $(seq 1 30); do
		SESSION_ID=$(session_field sessionId)
		[ -n "$SESSION_ID" ] && return 0
		sleep 2
	done
	return 1
}

# Record the session id and the usage-window reading for the Metrics section of
# the journal. The agent runs `night-agent-metrics.py report` at the end.
# A failure here must not stop the run.
record_metrics() {
	[ -f "$METRICS" ] || return 0
	[ -z "${SESSION_ID:-}" ] || python3 "$METRICS" session "$OUT_DIR" "$SESSION_ID" 2>> "$LOG" || true
	python3 "$METRICS" start "$OUT_DIR" 2>> "$LOG" || true
}

start_session() {
	local brief
	brief="Run parameters
- Run date: $RUN_DATE
- Daybook note title: $DAYBOOK_TITLE
- Output folder: $OUT_DIR
- DONE file: $DONE_FILE
- Cutoff: $(date -r "$CUTOFF_EPOCH" '+%Y-%m-%d %H:%M')

$(cat "$PROMPT_FILE")"
	spawn --handoff "$SESSION_CWD" "$brief" || return 1
	read_session_id || log "WARN: no session id for pane $PANE"
	record_metrics
	log "started: pane $PANE session ${SESSION_ID:-unknown}"
}

# The pane is gone or no longer runs claude. Branch the dead session into a new
# pane (fork_session.sh fork mode keeps the transcript). Returns 1 to stop.
restart_session() {
	if [ -z "${SESSION_ID:-}" ] || [ "$RESTARTS" -ge "$MAX_RESTARTS" ]; then
		log "session ended in pane $PANE; no restart (restarts=$RESTARTS, session=${SESSION_ID:-unknown})"
		return 1
	fi
	RESTARTS=$((RESTARTS + 1))
	log "session ended in pane $PANE; restart $RESTARTS/$MAX_RESTARTS from session $SESSION_ID"
	spawn "$SESSION_ID" "$SESSION_CWD" "$RESUME_MSG" || return 1
	read_session_id || log "WARN: no session id for pane $PANE"
	record_metrics
	log "restarted: pane $PANE session ${SESSION_ID:-unknown}"
}

# ---- Supervisor steps ---------------------------------------------------------
# Log a state only when it changes, so the log stays short.
note_state() {
	[ "$1" = "$LAST_STATE" ] && return 0
	LAST_STATE="$1"
	log "state: $1"
}

# The session is idle and a usage limit shows. $1 is the limit state.
handle_limit() {
	local now
	IDLE_COUNT=0
	case "$1" in
		waiting)
			note_state "usage limit reached; the CLI waits for the reset and continues alone"
			;;
		stale)
			note_state "usage limit reset during sleep; press Enter"
			tmux send-keys -t "$PANE" Enter
			;;
		limited)
			note_state "usage limit reached; no automatic wait is active"
			now=$(date +%s)
			if [ $((now - LAST_LIMIT_PROBE)) -ge "$LIMIT_RETRY_SECS" ]; then
				LAST_LIMIT_PROBE=$now
				log "send a prompt to continue or to start the wait again"
				send_text "$RESUME_MSG"
			fi
			;;
	esac
}

# The session is idle. Returns 1 when the loop must stop.
handle_idle() {
	local limit
	limit=$(limit_state)
	if [ "$limit" != "none" ]; then
		handle_limit "$limit"
		return 0
	fi
	IDLE_COUNT=$((IDLE_COUNT + 1))
	note_state "idle"
	[ "$IDLE_COUNT" -ge "$IDLE_POLLS" ] || return 0
	if [ "$RESUMES" -ge "$MAX_RESUMES" ]; then
		log "stop: resume budget spent ($MAX_RESUMES)"
		return 1
	fi
	RESUMES=$((RESUMES + 1))
	IDLE_COUNT=0
	log "idle with work left; resume $RESUMES/$MAX_RESUMES"
	send_text "$RESUME_MSG"
	LAST_STATE="resumed"
}

# At the cutoff: cancel a usage-limit wait (so it does not continue in the
# morning), otherwise tell the agent to wrap up.
stop_at_cutoff() {
	if ! pane_alive; then
		log "stop: cutoff reached; session already ended"
	elif [ "$(limit_state)" != "none" ]; then
		log "stop: cutoff reached during a usage-limit wait; cancel the wait"
		tmux send-keys -t "$PANE" Escape
	else
		log "stop: cutoff reached; tell the agent to wrap up"
		send_text "$CUTOFF_MSG"
	fi
}

# One supervisor pass. Returns 1 when the loop must stop.
tick() {
	local status
	if [ -e "$KILL_FILE" ]; then
		log "stop: kill switch $KILL_FILE exists; interrupt the agent"
		tmux send-keys -t "$PANE" Escape 2>/dev/null
		return 1
	fi
	if [ "$(date +%s)" -ge "$CUTOFF_EPOCH" ]; then
		stop_at_cutoff
		return 1
	fi
	if [ -e "$DONE_FILE" ]; then
		log "stop: DONE file exists; the agent finished"
		return 1
	fi
	if ! pane_alive; then
		restart_session
		return $?
	fi
	status=$(session_field status)
	if [ "$status" = "idle" ]; then
		handle_idle
		return $?
	fi
	IDLE_COUNT=0
	note_state "${status:-unknown}"
}

main() {
	load_env
	if ! compute_window; then
		log "outside the $START-$CUTOFF window; exit"
		return 0
	fi
	OUT_DIR="$OUT_ROOT/$RUN_DATE"
	DONE_FILE="$OUT_DIR/DONE"
	if [ -e "$KILL_FILE" ]; then
		log "kill switch $KILL_FILE exists; exit"
		return 0
	fi
	if [ -e "$DONE_FILE" ]; then
		log "run $RUN_DATE is already done; exit"
		return 0
	fi
	if [ ! -f "$PROMPT_FILE" ] || ! command -v claude >/dev/null || ! command -v tmux >/dev/null; then
		log "ERROR: prompt file, claude or tmux is missing; exit"
		return 1
	fi
	acquire_lock || return 0
	trap release_lock EXIT
	mkdir -p "$OUT_DIR"
	# Keep the Mac awake (on AC power also with the display off) while this runs.
	caffeinate -is -w $$ &

	RESUMES=0 RESTARTS=0 IDLE_COUNT=0 LAST_LIMIT_PROBE=0 LAST_STATE="" SESSION_ID="" PANE=""
	log "run $RUN_DATE: start; cutoff $(date -r "$CUTOFF_EPOCH" '+%Y-%m-%d %H:%M'); output $OUT_DIR"
	if ! start_session; then
		log "ERROR: the session did not start; exit"
		return 1
	fi
	while sleep "$POLL_SECS"; do
		tick || break
	done
	log "run $RUN_DATE: end (resumes=$RESUMES, restarts=$RESTARTS, pane $PANE, session ${SESSION_ID:-unknown})"
}

main "$@"
