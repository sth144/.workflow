#!/usr/bin/env bash
set -euo pipefail

SCRIPT=$(CDPATH= cd "$(dirname "$0")/.." && pwd)/notes/joplin_updates.sh
TEST_ROOT=$(mktemp -d)
trap 'rm -rf "$TEST_ROOT"' EXIT

export HOME=$TEST_ROOT/home CALLS=$TEST_ROOT/calls JOPLIN_APP=$TEST_ROOT/none
export PATH=$TEST_ROOT/bin:$PATH
SETTINGS=$HOME/.config/joplin-desktop/settings.json
mkdir -p "$TEST_ROOT/bin" "$(dirname "$SETTINGS")"

# Stubs: choose the OS, and record notifications without showing them.
printf '#!/bin/sh\necho "$FAKE_OS"\n' > "$TEST_ROOT/bin/uname"
printf '#!/bin/sh\necho "osascript $*" >> "$CALLS"\n' > "$TEST_ROOT/bin/osascript"
printf '#!/bin/sh\necho "notify-send $DBUS_SESSION_BUS_ADDRESS $*" >> "$CALLS"\n' > "$TEST_ROOT/bin/notify-send"
chmod +x "$TEST_ROOT"/bin/*

fail() { echo "FAIL: $1" >&2; exit 1; }
reset() { printf '{\n\t"theme": 2,\n\t"locale": "en_GB"\n}\n' > "$SETTINGS"; : > "$CALLS"; }

if [ ! -e /usr/local/bin/Joplin/Joplin.AppImage ]; then
		reset
		before=$(cat "$SETTINGS")
		FAKE_OS=Darwin "$SCRIPT" disable-check
		FAKE_OS=Darwin "$SCRIPT" remind
		[ "$before" = "$(cat "$SETTINGS")" ] || fail "changed settings without Joplin"
		[ ! -s "$CALLS" ] || fail "reminded without Joplin"
fi

mkdir -p "$HOME/bin/Joplin"
touch "$HOME/bin/Joplin/Joplin.AppImage"

reset
FAKE_OS=Darwin "$SCRIPT" disable-check >/dev/null
jq -e '. == {theme: 2, locale: "en_GB", autoUpdateEnabled: false}' "$SETTINGS" >/dev/null || fail "wrong settings"
before=$(cat "$SETTINGS")
FAKE_OS=Darwin "$SCRIPT" disable-check | grep -q "already off" || fail "second run is not a no-op"
[ "$before" = "$(cat "$SETTINGS")" ] || fail "second run changed settings"

printf 'not json' > "$SETTINGS"
if FAKE_OS=Darwin "$SCRIPT" disable-check >/dev/null 2>&1; then fail "accepted invalid JSON"; fi
[ "$(cat "$SETTINGS")" = "not json" ] || fail "overwrote invalid JSON"

reset
FAKE_OS=Linux "$SCRIPT" disable-check
jq -e 'has("autoUpdateEnabled") | not' "$SETTINGS" >/dev/null || fail "changed settings on Linux"
FAKE_OS=Linux "$SCRIPT" remind
grep -q "^notify-send unix:path=/run/user/.*Time to update Joplin" "$CALLS" || fail "no Linux reminder"
FAKE_OS=Darwin "$SCRIPT" remind
grep -q "^osascript .*Time to update Joplin" "$CALLS" || fail "no macOS reminder"

rm "$SETTINGS"
FAKE_OS=Darwin "$SCRIPT" disable-check | grep -q "no settings file" || fail "missing settings file"
[ ! -e "$SETTINGS" ] || fail "created a settings file"

echo "PASS"
