#!/bin/bash
# Replaces Joplin's own update check with a reminder every 6 months. The modal of
# that check blocks the Joplin API, so the MCP server and the web clipper stop.
#
#   disable-check   turn off the check (make install runs this)
#   remind          show the reminder (launchd on macOS, cron on Linux)
#
# Each command does nothing on a machine without Joplin.
set -euo pipefail

joplin_installed() {
		local app
		for app in \
				"${JOPLIN_APP:-/Applications/Joplin.app}" \
				"$HOME/Applications/Joplin.app" \
				/usr/local/bin/Joplin/Joplin.AppImage \
				"$HOME/bin/Joplin/Joplin.AppImage" \
				"$HOME/.joplin/Joplin.AppImage"; do
				[ -e "$app" ] && return 0
		done
		return 1
}

disable_check() {
		local settings="$HOME/.config/joplin-desktop/settings.json" updated

		# Joplin has no automatic check on Linux.
		[ "$(uname)" = "Darwin" ] || return 0
		if [ ! -f "$settings" ]; then
				echo "Joplin has no settings file yet. Open it once, then run make install again."
				return 0
		fi
		if jq -e '.autoUpdateEnabled == false' "$settings" >/dev/null; then
				echo "Joplin update check is already off"
				return 0
		fi
		updated=$(jq --tab '.autoUpdateEnabled = false' "$settings")
		printf '%s\n' "$updated" > "$settings"
		echo "Joplin update check is off. Restart Joplin if it is open."
}

remind() {
		local title="Time to update Joplin"
		local message="Open Joplin and use Check for updates in its menu."

		if [ "$(uname)" = "Darwin" ]; then
				osascript -e "display alert \"$title\" message \"$message\""
		else
				# cron does not set the session bus address. Critical notifications
				# stay on screen until the user closes them.
				DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u)/bus" \
						notify-send --urgency=critical "$title" "$message"
		fi
}

joplin_installed || exit 0

case "${1:-}" in
		disable-check) disable_check ;;
		remind) remind ;;
		*)
				echo "usage: $(basename "$0") disable-check|remind" >&2
				exit 2
				;;
esac
