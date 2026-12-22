#!/bin/bash

# get the base directory
BASE_ABS=$(cd "$(dirname $0)/.." && pwd)
BUILD_CONFIG=$(cat $BASE_ABS/admin/config/settings.json | jq .build)
OS=$(uname)
CP=cp
if [ "$OS" = "Darwin" ]; then
	CP=gcp
fi

reset_stage() {
	rm -rf "$BASE_ABS/stage"
	mkdir -p "$BASE_ABS/stage"
}

copy_layer_contents() {
	local src="$1"
	local dest="$2"

	[ -d "$src" ] || return 0
	mkdir -p "$dest"
	$CP -r "$src"/. "$dest"/
}

copy_layer_dir() {
	local src="$1"
	local dest="$2"

	[ -d "$src" ] || return 0
	mkdir -p "$dest"
	$CP -r "$src" "$dest"/
}

copy_utils_layer() {
	mkdir -p "$BASE_ABS/stage/bin"
	rsync -a \
		--exclude='.venv/' \
		--exclude='__pycache__/' \
		--exclude='*.pyc' \
		"$1"/ "$BASE_ABS/stage/bin"/
}

# a vault layer is locked when its files still carry the git-crypt header
vault_is_locked() {
	local file
	file=$(find "$BASE_ABS"/src/*/"$1" -type f ! -name .keep -print -quit 2>/dev/null)
	[ -n "$file" ] && head -c 10 "$file" | LC_ALL=C grep -qa GITCRYPT
}

# echo each layer followed by its <layer>-vault sibling, if one exists and is unlocked
expand_vault_layers() {
	local layer vault
	for layer in "$@"; do
		echo "$layer"
		vault="$layer-vault"
		compgen -G "$BASE_ABS/src/*/$vault" >/dev/null || continue
		if vault_is_locked "$vault"; then
			echo "WARN: skipping $vault (locked; run git-crypt unlock)" >&2
			continue
		fi
		echo "$vault"
	done
}

replace_in_staged_text_files() {
	local search="$1"
	local replace="$2"
	local file

	while IFS= read -r -d '' file; do
		grep -Iq . "$file" || continue
		WORKFLOW_SEARCH="$search" WORKFLOW_REPLACE="$replace" perl -0pi -e '
			s/\Q$ENV{WORKFLOW_SEARCH}\E/$ENV{WORKFLOW_REPLACE}/g
		' "$file"
	done < <(find "$BASE_ABS/stage" -type f -print0)
}

echo "BASE_ABS ${BASE_ABS}"

stage() {
	reset_stage

	echo "emptied stage/"
	ls -lA $BASE_ABS/stage/

	EXTRA_INCLUDES=$(echo $BUILD_CONFIG | jq .include | jq -r '.[]')
	USE_SHARED=$(echo $BUILD_CONFIG | jq .useShared)

	# shared is copied before the include loops, so shared-vault leads the includes
	if [ "$USE_SHARED" == "true" ]; then
		EXTRA_INCLUDES=$(expand_vault_layers shared $EXTRA_INCLUDES | tail -n +2)
	else
		EXTRA_INCLUDES=$(expand_vault_layers $EXTRA_INCLUDES)
	fi
	echo "layers: $(echo $EXTRA_INCLUDES)"

	if [ "$USE_SHARED" == "true" ]; then
		copy_layer_contents "$BASE_ABS/src/configs/shared" "$BASE_ABS/stage"
	fi

	echo "copied dotfiles"
	ls -lA $BASE_ABS/stage/

	for include in $EXTRA_INCLUDES; do
		if [ -d $BASE_ABS/src/configs/$include ]; then
			copy_layer_contents "$BASE_ABS/src/configs/$include" "$BASE_ABS/stage"
		fi
	done
	copy_layer_contents "$BASE_ABS/src/configs/local" "$BASE_ABS/stage"

	echo "staging utils (with preference for local utils)"

	if [ "$USE_SHARED" == "true" ]; then
		copy_utils_layer "$BASE_ABS/src/utils/shared"
	fi
	for include in $EXTRA_INCLUDES; do
		if [ -d $BASE_ABS/src/utils/$include ]; then
			echo "Include $BASE_ABS/src/utils/$include"
			copy_utils_layer "$BASE_ABS/src/utils/$include"
		fi
	done
	copy_utils_layer "$BASE_ABS/src/utils/local"

	echo "staging cron jobs (with preference for local)"
	mkdir -p $BASE_ABS/stage/cronjobs
	if [ "$USE_SHARED" == "true" ]; then
		copy_layer_contents "$BASE_ABS/src/cronjobs/shared" "$BASE_ABS/stage/cronjobs"
	fi
	for include in $EXTRA_INCLUDES; do
		if [ -d $BASE_ABS/src/cronjobs/$include ]; then
			copy_layer_contents "$BASE_ABS/src/cronjobs/$include" "$BASE_ABS/stage/cronjobs"
		fi
	done
	copy_layer_contents "$BASE_ABS/src/cronjobs/local" "$BASE_ABS/stage/cronjobs"

	echo "staging systemd services (with preference for local)"

	if [ "$USE_SHARED" == "true" ]; then
		copy_layer_contents "$BASE_ABS/src/systemd/shared" "$BASE_ABS/stage/systemd"
	fi
	for include in $EXTRA_INCLUDES; do
		if [ -d $BASE_ABS/src/systemd/$include ]; then
			copy_layer_contents "$BASE_ABS/src/systemd/$include" "$BASE_ABS/stage/systemd"
		fi
	done
	copy_layer_contents "$BASE_ABS/src/systemd/local" "$BASE_ABS/stage/systemd"

	echo "staging docker-compose.yml files for starting docker services"
	if [ "$USE_SHARED" == "true" ]; then
		copy_layer_dir "$BASE_ABS/src/docker/shared" "$BASE_ABS/stage/docker"
	fi
	for include in $EXTRA_INCLUDES; do
		if [ -d $BASE_ABS/src/docker/$include ]; then
			copy_layer_dir "$BASE_ABS/src/docker/$include" "$BASE_ABS/stage/docker"
		fi
	done
	copy_layer_dir "$BASE_ABS/src/docker/local" "$BASE_ABS/stage/docker"

	echo "staging root"
	mkdir -p $BASE_ABS/stage/root
	if [ "$USE_SHARED" == "true" ]; then
		copy_layer_contents "$BASE_ABS/src/root/shared" "$BASE_ABS/stage/root"
	fi
	for include in $EXTRA_INCLUDES; do
		if [ -d $BASE_ABS/src/root/$include ]; then
			copy_layer_contents "$BASE_ABS/src/root/$include" "$BASE_ABS/stage/root"
		fi
	done
	copy_layer_contents "$BASE_ABS/src/root/local" "$BASE_ABS/stage/root"

	# preprocess staged output
	# change <USER> tag to $USER wherever it appears in files

	if [[ $(uname) == "Darwin" ]]; then
		replace_in_staged_text_files "/home/<USER>" "/Users/<USER>"
	fi

	replace_in_staged_text_files "<USER>" "$USER"

	# change <WORKFLOW_BASE> tag to this machine's checkout path, so the staged
	# .bashrc exports a WORKFLOW_BASE that exists on the machine being installed to
	replace_in_staged_text_files "<WORKFLOW_BASE>" "$BASE_ABS"

	# change <DAYBOOK_NOTEBOOK> tag to the per-machine Joplin daybook notebook
	# name (e.g. "Journal" on m4, "Daybook" on m2-work). Defaults to "Journal".
	DAYBOOK_NOTEBOOK=$(echo "$BUILD_CONFIG" | jq -r '.daybookNotebook // "Journal"')
	replace_in_staged_text_files "<DAYBOOK_NOTEBOOK>" "$DAYBOOK_NOTEBOOK"

	# inject local secrets: replace <KEY> placeholders in staged files with values
	# from the gitignored secrets.yaml (simple "KEY: value" lines). Keeps real secret
	# values out of the tracked source, which only ever contains the <KEY> placeholder.
	SECRETS_FILE="$BASE_ABS/secrets.yaml"
	if [ -f "$SECRETS_FILE" ]; then
		while IFS= read -r line; do
			case "$line" in \#*|"") continue ;; esac
			key=$(printf '%s' "$line" | sed -n 's/^\([A-Za-z0-9_]*\)[[:space:]]*:.*/\1/p')
			val=$(printf '%s' "$line" | sed -n 's/^[A-Za-z0-9_]*[[:space:]]*:[[:space:]]*//p')
			[ -n "$key" ] || continue
			val="${val%\"}"; val="${val#\"}"
			replace_in_staged_text_files "<${key}>" "$val"
		done < "$SECRETS_FILE"
	fi

	find "$BASE_ABS/stage" -type f -name '*-e' -exec rm -f {} +
}

update_home() {
	echo "WARNING: If the following files exist, they will be overwritten"

	find ./stage -type f -name '*-e' -delete

	find "$BASE_ABS/stage" -type f | sed 's/.*stage/\~/g' |
		grep -v ".keep" |
		grep -v "cronjobs/" |
		grep -v "systemd/" |
		grep -v "README.md"

	read -p "Proceed? (y/n) " RESPONSE

	if [ $RESPONSE = "y" ]; then
		# NOTE: make sure you copy staged cronjobs and systemd services before running
		#		this function!
		rm -rf $BASE_ABS/stage/README.md
		rm -rf $BASE_ABS/stage/.keep

		# unlock immutable files before overwriting
		[ "$OS" = "Darwin" ] && chflags nouchg ~/.claude/settings.json 2>/dev/null

		# copy config build and utils to ~
		$CP -rT $BASE_ABS/stage/docker/ ~/.config/docker
		rm -rf $BASE_ABS/stage/docker
		$CP -r $BASE_ABS/stage/ ~/
		$CP -r $BASE_ABS/stage/.[^.]* ~/
		$CP $BASE_ABS/stage/.bashrc ~/
		$CP -rT $BASE_ABS/stage/.config ~/.config
		sudo $CP -rT $BASE_ABS/stage/bin/ /usr/local/bin/

		# lock settings.json to prevent Open Island.app from overwriting it
		[ "$OS" = "Darwin" ] && chflags uchg ~/.claude/settings.json

		rm ~/.keep
		rm ~/README.md
		sudo rm -rf ~/stage
		sudo rm -rf ~/cronjobs
		sudo rm -rf ~/systemd
		echo "Creating workflow cache and log directories"
		mkdir -p ~/.cache/.workflow
		mkdir -p ~/.claude/routines/logs
		echo "Enabling executables"
		find ~/bin/ -type f -exec chmod u+x {} \;
		sudo find /usr/local/bin/ -type f \( -name "*.sh" -o -name "*.py" \) -exec chmod +x {} \;
	fi
}

update_root() {
	if [[ $(uname) == "Darwin" ]]; then
		sudo rsync -avh ./stage/root/etc/ /private/etc/
	fi
	sudo rsync -avh ./stage/root/ /
	echo ""
}

update_cronjobs() {
	sudo $CP -r $BASE_ABS/stage/cronjobs/* /etc/cron.d/
	if [[ $(uname) == "Darwin" ]]; then
		TMP_CRON="/tmp/workflow_crontab.tmp"
		COMBINED="/etc/cron.d/workflow_crontab"
		# Combine, strip comments/blanks, and remove the "user" field (6th field)

		ALL_CRON=$(find /etc/cron.d -type f ! -name 'workflow_crontab' -exec cat {} + | grep -vE '^($|#)')
		# Variable assignments (PATH=, SHELL=, etc.) go first
		echo "$ALL_CRON" | grep -E '^[A-Z_]+=' | sort -u > "$TMP_CRON"
		# Then cron entries with the user field stripped
		echo "$ALL_CRON" | grep -vE '^[A-Z_]+=' |
			awk 'NF >= 6 { cmd=""; for(i=7;i<=NF;i++) cmd=cmd (i>7?" ":"") $i; print $1,$2,$3,$4,$5,cmd }' |
			sort -u >> "$TMP_CRON"

		# Optional: Save the combined version
		sudo cp "$TMP_CRON" "$COMBINED"
		# Load into current user's crontab
		crontab "$TMP_CRON"
		# Clean up
		rm "$TMP_CRON"
		echo "Crontab updated from /etc/cron.d/*"
	fi
}

update_launchagents() {
	if [[ $(uname) != "Darwin" ]]; then
		echo "Skipping LaunchAgents (not macOS)"
		return
	fi

	AGENTS_DIR="$HOME/Library/LaunchAgents"
	mkdir -p "$AGENTS_DIR"

	for plist in "$BASE_ABS/stage/Library/LaunchAgents/com.workflow."*; do
		[ -f "$plist" ] || continue
		label=$(basename "$plist" .plist)
		# bootout stops a running job (it killed the night agent supervisor
		# mid-run), so reload only a plist that changed.
		if cmp -s "$plist" "$AGENTS_DIR/$(basename "$plist")" &&
			launchctl print "gui/$(id -u)/$label" >/dev/null 2>&1; then
			echo "  unchanged: $label"
			continue
		fi
		# Unload if already loaded (ignore errors for agents not yet registered)
		launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
		cp "$plist" "$AGENTS_DIR/"
		launchctl bootstrap "gui/$(id -u)" "$AGENTS_DIR/$(basename "$plist")"
		echo "  loaded: $label"
	done

	echo "LaunchAgents updated"
}

# Install and load /Library/LaunchDaemons/com.workflow.* — the root-domain
# counterpart to update_launchagents.
#
# This exists because there was previously no way to schedule anything as root:
# update_root rsyncs the plists into place but nothing ever bootstrapped them, so
# src/root/macosx/Library/LaunchDaemons/*.plist were dead files. The icon-cache
# cleanup was worked around as a LaunchAgent + user crontab entry, neither of
# which runs as root, so it silently no-op'd until the cache filled the disk.
#
# The plists are installed here rather than relying on update_root's rsync
# because rsync -a preserves the repo's seanhinds:admin ownership, and launchd
# refuses to load a daemon that is writable by anyone but root.
update_launchdaemons() {
	if [[ $(uname) != "Darwin" ]]; then
		echo "Skipping LaunchDaemons (not macOS)"
		return
	fi

	DAEMONS_SRC="$BASE_ABS/stage/root/Library/LaunchDaemons"
	DAEMONS_DIR="/Library/LaunchDaemons"

	if [ ! -d "$DAEMONS_SRC" ]; then
		echo "Skipping LaunchDaemons (no $DAEMONS_SRC)"
		return
	fi

	for plist in "$DAEMONS_SRC/com.workflow."*; do
		[ -f "$plist" ] || continue
		label=$(basename "$plist" .plist)
		# Unload first; ignore errors for daemons not yet registered.
		sudo launchctl bootout "system/$label" 2>/dev/null || true
		# root:wheel 0644 is mandatory or launchd rejects the job.
		sudo install -o root -g wheel -m 644 "$plist" "$DAEMONS_DIR/$(basename "$plist")"
		if sudo launchctl bootstrap system "$DAEMONS_DIR/$(basename "$plist")"; then
			echo "  loaded: $label"
		else
			echo "  WARN: failed to bootstrap $label"
		fi
	done

	echo "LaunchDaemons updated"
}

SCRATCHPAD_KEYCHAIN="$HOME/Library/Keychains/workflow-signing.keychain-db"
SCRATCHPAD_SIGN_CN="Workflow Scratchpad Signing"
SCRATCHPAD_SIGN_PASS="$HOME/.config/.workflow-signing-keychain-pass"

# Make the self-signed code-signing certificate the scratchpad bundles are signed
# with. TCC stores the signature in each grant: for an ad-hoc signature that is the
# cdhash, which changes on every rebuild, so Full Disk Access and the Downloads /
# Desktop / Screen Recording approvals die and macOS asks for them again. A
# certificate gives the bundle the designated requirement
#   identifier "com.workflow.scratchpad.X" and certificate leaf = H"<cert>"
# which does not change when the bundle is rebuilt, so the grants survive.
# The certificate lives in its own keychain with a random password on disk, so no
# step here needs the login keychain or can block on a GUI prompt.
create_scratchpad_identity() {
	local pw tmp legacy=()
	command -v openssl >/dev/null 2>&1 || return 1
	openssl version | grep -q '^OpenSSL 3' && legacy=(-legacy -macalg sha1)

	pw="$(openssl rand -hex 24)"
	tmp="$(mktemp -d)" || return 1
	mkdir -p "$(dirname "$SCRATCHPAD_SIGN_PASS")"
	(umask 077 && printf '%s' "$pw" >"$SCRATCHPAD_SIGN_PASS") || return 1

	security create-keychain -p "$pw" "$SCRATCHPAD_KEYCHAIN" || return 1
	security set-keychain-settings "$SCRATCHPAD_KEYCHAIN"  # no auto-lock
	security unlock-keychain -p "$pw" "$SCRATCHPAD_KEYCHAIN" || return 1

	openssl req -x509 -newkey rsa:2048 -nodes -days 7300 \
		-keyout "$tmp/key.pem" -out "$tmp/cert.pem" -subj "/CN=$SCRATCHPAD_SIGN_CN" \
		-addext "basicConstraints=critical,CA:false" \
		-addext "keyUsage=critical,digitalSignature" \
		-addext "extendedKeyUsage=critical,codeSigning" >/dev/null 2>&1 &&
		# Apple's importer rejects the OpenSSL 3 defaults, hence the legacy flags.
		openssl pkcs12 -export "${legacy[@]}" -inkey "$tmp/key.pem" -in "$tmp/cert.pem" \
			-out "$tmp/id.p12" -passout pass:"$pw" -name "$SCRATCHPAD_SIGN_CN" >/dev/null 2>&1 &&
		security import "$tmp/id.p12" -k "$SCRATCHPAD_KEYCHAIN" -P "$pw" -T /usr/bin/codesign >/dev/null 2>&1 &&
		# Let codesign use the key without a keychain password prompt on every run.
		security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$pw" \
			"$SCRATCHPAD_KEYCHAIN" >/dev/null 2>&1
	local rc=$?

	rm -rf "$tmp"
	return $rc
}

# Echo the SHA-1 of the signing identity, creating it on first run. Empty output
# means no identity was available and the caller should fall back to ad-hoc.
scratchpad_identity_hash() {
	if [ ! -f "$SCRATCHPAD_KEYCHAIN" ] || [ ! -f "$SCRATCHPAD_SIGN_PASS" ]; then
		create_scratchpad_identity >&2 || return 1
	fi
	security unlock-keychain -p "$(cat "$SCRATCHPAD_SIGN_PASS")" "$SCRATCHPAD_KEYCHAIN" 2>/dev/null || return 1
	security find-identity "$SCRATCHPAD_KEYCHAIN" |
		awk -v cn="$SCRATCHPAD_SIGN_CN" 'index($0, cn) { print $2; exit }'
}

# Build per-scratchpad Alacritty app bundles in ~/Applications so every scratchpad
# gets its own Dock/Cmd-Tab identity. A shell wrapper is not sufficient: once it
# execs Alacritty, macOS re-identifies the process as org.alacritty and replaces the
# custom icon. Instead, clone the small Alacritty bundle, customize its metadata and
# icon, then ad-hoc sign it. APFS clone-copy keeps the additional disk use minimal.
update_scratchpad_apps() {
	if [[ $(uname) != "Darwin" ]]; then
		echo "Skipping scratchpad apps (not macOS)"
		return 0
	fi

	local alacritty="/Applications/Alacritty.app"
	local icons="$HOME/.config/scratchpad-icons"
	local apps_dir="$HOME/Applications"

	[ -d "$alacritty" ]  || { echo "scratchpad apps: Alacritty not installed; skipping"; return 0; }
	[ -d "$icons" ]      || { echo "scratchpad apps: no icons at $icons; skipping"; return 0; }
	mkdir -p "$apps_dir"

	# Each clone is its own TCC identity (unique bundle id), so Full Disk Access and the
	# per-folder approvals have to be granted to it by hand. Stamp every clone with a
	# hash of its inputs and rebuild only when an input changed, and sign with the
	# certificate from scratchpad_identity_hash so a rebuild keeps those grants.
	# Ad-hoc signatures change on every rebuild, so macOS also forgets Local Network
	# and Automation grants. If the dedicated keychain identity is unavailable, fall
	# back to the stable self-signed identity in the login keychain when it exists.
	local uuid_tool="$(dirname "$0")/macho_set_uuid.py"
	local stable_id="workflow-macm4 Code Signing"
	local src_hash sign_id sign_args
	src_hash="$(/usr/bin/shasum -a 256 "$alacritty/Contents/MacOS/alacritty" "$uuid_tool" | /usr/bin/shasum -a 256 | cut -d' ' -f1)"
	sign_id="$(scratchpad_identity_hash)"
	if [ -n "$sign_id" ]; then
		sign_args=(--sign "$sign_id" --keychain "$SCRATCHPAD_KEYCHAIN")
	elif security find-certificate -c "$stable_id" >/dev/null 2>&1; then
		sign_id="$stable_id"
		sign_args=(--sign "$sign_id")
	else
		echo "  WARN: no stable signing identity; signing ad-hoc (TCC grants will not survive a rebuild)"
		sign_args=(--sign -)
	fi
	local rebuilt=0

	# "<icns-basename>:<display name>" — wrapper is built as "[Scratchpad] <display name>.app".
	# That bundle filename is what macOS shows in the Dock/Cmd-Tab for these exec wrappers,
	# so it doubles as the label. Hammerspoon's scratchApp() must resolve the same name.
	local specs=( "terminal:Terminal" "ranger:Ranger" "calc:Calculator" "forks:Forks" "claude-yolo:Claude YOLO" "daybook:Daybook" "cad-tutor:CAD Tutor" "screen-tutor:Screen Tutor" )
	for spec in "${specs[@]}"; do
		local name="${spec%%:*}"
		local display="${spec##*:}"
		local label="[Scratchpad] $display"
		local icns="$icons/$name.icns"
		local app="$apps_dir/$label.app"
		local bundle_id="com.workflow.scratchpad.$name"
		if [ ! -f "$icns" ]; then
			echo "  skip $name (no $icns)"
			continue
		fi

		local stamp current was_adhoc=0
		stamp="$src_hash:$(/usr/bin/shasum -a 256 "$icns" | cut -d' ' -f1):${sign_id:-adhoc}"
		current="$(/usr/libexec/PlistBuddy -c "Print :WorkflowScratchpadStamp" "$app/Contents/Info.plist" 2>/dev/null || true)"
		if [ "$current" = "$stamp" ] && codesign --verify "$app" >/dev/null 2>&1; then
			echo "  keep $label.app (unchanged)"
			continue
		fi

		# An ad-hoc predecessor left TCC entries keyed to a cdhash this build cannot
		# match. Clear them so the bundle starts from one clean set of prompts.
		codesign -d --verbose=2 "$app" 2>&1 | grep -q 'Signature=adhoc' && was_adhoc=1

		rm -rf "$app"
		if ! cp -cR "$alacritty" "$app" 2>/dev/null; then
			cp -R "$alacritty" "$app" || { echo "  WARN: could not clone $label.app"; continue; }
		fi
		/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $bundle_id" "$app/Contents/Info.plist"
		/usr/libexec/PlistBuddy -c "Set :CFBundleName $label" "$app/Contents/Info.plist"
		/usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName $label" "$app/Contents/Info.plist"
		cp "$icns" "$app/Contents/Resources/alacritty.icns"
		/usr/libexec/PlistBuddy -c "Add :WorkflowScratchpadStamp string $stamp" "$app/Contents/Info.plist"
		# Must run before codesign: it rewrites the binary the signature covers.
		"$uuid_tool" "$app/Contents/MacOS/alacritty" "$bundle_id" \
			|| echo "  WARN: could not set a unique binary UUID for $label.app"

		if codesign --force --deep "${sign_args[@]}" "$app" >/dev/null 2>&1; then
			xattr -dr com.apple.quarantine "$app" 2>/dev/null || true
			/usr/bin/touch "$app"
			[ "$was_adhoc" = 1 ] && [ -n "$sign_id" ] && tccutil reset All "$bundle_id" >/dev/null 2>&1
			rebuilt=1
			echo "  built $label.app"
		else
			echo "  WARN: failed to sign $label.app (will fall back to plain Alacritty)"
		fi
	done
	echo "Scratchpad apps updated"
	if [ "$rebuilt" = 1 ] && [ -z "$sign_id" ]; then
		echo "  NOTE: ad-hoc bundles lose Full Disk Access on every rebuild. Re-add them"
		echo "        under System Settings > Privacy & Security > Full Disk Access."
	elif [ "$rebuilt" = 1 ]; then
		echo "  NOTE: a bundle that moved off its old ad-hoc signature asks for its"
		echo "        permissions once more. Later rebuilds keep what you grant now."
	fi
}

update_workflow_apps() {
	if [[ $(uname) != "Darwin" ]]; then
		echo "Skipping workflow apps (not macOS)"
		return 0
	fi

	local appwrap="/usr/local/bin/os/appwrap.sh"
	local apps_dir="$HOME/Applications"

	[ -f "$appwrap" ] || { echo "workflow apps: $appwrap missing; skipping"; return 0; }
	mkdir -p "$apps_dir"

	# Resource Monitor — floating widget for CPU/mem/disk charts
	local resmon_icon="/System/Applications/Utilities/Activity Monitor.app/Contents/Resources/AppIcon.icns"
	if [ -f "$resmon_icon" ]; then
		if bash "$appwrap" -b "/usr/local/bin/resmon" -t "Resource Monitor" -i "$resmon_icon" \
			--out "$apps_dir" --name "Resource Monitor" --build-only >/dev/null; then
			xattr -dr com.apple.quarantine "$apps_dir/Resource Monitor.app" 2>/dev/null || true
			echo "  built Resource Monitor.app"
		else
			echo "  WARN: failed to build Resource Monitor.app"
		fi
	else
		echo "  skip Resource Monitor (no Activity Monitor icon found)"
	fi

	echo "Workflow apps updated"
}

update_systemd_services() {
	if [ -d /etc/systemd ]; then

		sudo $CP -r $BASE_ABS/stage/systemd/* /etc/systemd/system/

		SERVICES=$(ls -lA $BASE_ABS/stage/systemd | awk '{print $9}' | grep -v ".keep")

		for service in $SERVICES; do
			sudo systemctl enable $service
			sudo systemctl start $service
		done

		sudo systemctl daemon-reload
	fi
}

# start_docker_services() {
# 	# TODO: start docker services and call this function

#}

refresh() {

	if [ -d $BASE_ABS/stage/.config/i3/config ]; then
		i3-msg restart
	fi

	# Reload Hammerspoon config if running (macOS)
	if command -v hs >/dev/null 2>&1; then
		hs -c "hs.reload()" 2>/dev/null || true
	fi
}

update_claude_mcp() {
	# Propagate the repo source-of-truth MCP servers (~/.claude/mcp.json, deployed
	# by update_home) into ~/.claude.json's top-level mcpServers — the config that
	# EVERY launch surface (terminal, VS Code extension, desktop app) reads. Without
	# this, servers present only in mcp.json (e.g. trello, 1password) never load in
	# plain sessions, which is why Trello "fails" outside the workflow repo.
	#
	# Repo definitions win on conflict; servers present only in ~/.claude.json (e.g.
	# the claude.ai Microsoft 365 server the desktop app adds) are preserved. Also
	# drops the stale project-scoped trello entry that was a workaround for the gap.
	#
	# An optional per-machine fragment (~/.claude/mcp.macm4.json, deployed only from
	# the local-macosx-m4 layer) is merged last so this host can add MCP servers that
	# make no sense elsewhere (e.g. blender/freecad/qgis, which need local GUI apps) without
	# duplicating the shared server list. Fragment wins on conflict.
	SRC="$HOME/.claude/mcp.json"
	FRAG="$HOME/.claude/mcp.macm4.json"
	DST="$HOME/.claude.json"
	for f in "$SRC" "$DST"; do
		if [ ! -f "$f" ]; then
			echo "skip update_claude_mcp: $f not found"
			return
		fi
	done
	if ! jq empty "$SRC" >/dev/null 2>&1 || ! jq empty "$DST" >/dev/null 2>&1; then
		echo "skip update_claude_mcp: invalid JSON in $SRC or $DST"
		return
	fi

	# Optional machine fragment: use it only if present and valid, else an empty set.
	FRAG_TMP=$(mktemp)
	if [ -f "$FRAG" ] && jq empty "$FRAG" >/dev/null 2>&1; then
		cp "$FRAG" "$FRAG_TMP"
	else
		echo '{"mcpServers":{}}' > "$FRAG_TMP"
	fi

	cp "$DST" "$DST.bak"
	TMP=$(mktemp)
	jq --slurpfile mcp "$SRC" --slurpfile frag "$FRAG_TMP" '
		.mcpServers = ((.mcpServers // {}) + $mcp[0].mcpServers + ($frag[0].mcpServers // {}))
		| if (.projects["/usr/local/src/workflow-macos-1095"].mcpServers.trello)
		  then del(.projects["/usr/local/src/workflow-macos-1095"].mcpServers.trello)
		  else . end
	' "$DST" > "$TMP"
	rm -f "$FRAG_TMP"

	# Only replace if jq produced valid, non-empty output (guard against clobbering).
	if [ -s "$TMP" ] && jq empty "$TMP" >/dev/null 2>&1; then
		mv "$TMP" "$DST"
		echo "merged $(jq -r '.mcpServers | keys | length' "$SRC") shared + $(jq -r '.mcpServers | keys | length' "$FRAG" 2>/dev/null || echo 0) machine MCP servers into ~/.claude.json (backup: $DST.bak)"
	else
		rm -f "$TMP"
		echo "update_claude_mcp: jq merge failed, left ~/.claude.json unchanged"
		return 1
	fi
}

$1 "${@:2}"
