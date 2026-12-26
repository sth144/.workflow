#!/bin/bash
# drop_here.sh — Drop files from Finder onto the terminal to copy them into the cwd.
#
# A terminal pastes the path of a dropped file as text. This script reads that
# text and copies each path into the current directory.
#
# Usage:
#   drop_here.sh        # copy the dropped files
#   drop_here.sh -m     # move the dropped files

set -uo pipefail

case "${1:-}" in
		"") verb=copy ;;
		-m) verb=move ;;
		*)
				echo "Usage: $(basename "$0") [-m]" >&2
				exit 1
				;;
esac

if [ ! -t 0 ]; then
		echo "Error: $(basename "$0") must run in a terminal" >&2
		exit 1
fi

# Read one drop. Block for the first byte, then take all the bytes that arrive
# in the next 0.2 s. Thus a drop does not need the Enter key.
read_drop() {
		local first
		stty -icanon -echo min 1 time 0
		first=$(dd bs=1 count=1 2>/dev/null)
		stty min 0 time 2
		printf '%s%s' "$first" "$(cat)"
}

# Print one path on each line. Terminals paste a drop as a raw path, as
# backslash-escaped paths, or as single-quoted paths.
split_paths() {
		local text=$1
		text=${text%"${text##*[![:space:]]}"}
		if [ -e "$text" ]; then
				printf '%s\n' "$text"
		else
				# xargs removes the quotes and the backslashes, and it does not run the text.
				printf '%s' "$text" | xargs -n 1 printf '%s\n'
		fi
}

take() {
		local src=${1%/}
		local name
		name=$(basename "$src")
		if [ ! -e "$src" ]; then
				echo "  not found: $src"
		elif [ -e "./$name" ]; then
				echo "  skipped, already here: $name"
		elif [ "$verb" = move ]; then
				mv "$src" "./$name" && echo "  moved: $name"
		else
				cp -R "$src" "./$name" && echo "  copied: $name"
		fi
}

saved_tty=$(stty -g)
trap 'stty "$saved_tty"' EXIT

echo "┌──────────────────────────────────────────────"
echo "│ Drop files here to $verb them into:"
echo "│   $PWD"
echo "│ Press q or Enter to close."
echo "└──────────────────────────────────────────────"

while true; do
		drop=$(read_drop)
		case "$drop" in
				"" | q | $'\033') break ;;
		esac
		split_paths "$drop" | while IFS= read -r path; do
				take "$path"
		done
done
