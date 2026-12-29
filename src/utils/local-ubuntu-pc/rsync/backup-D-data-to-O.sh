#!/bin/bash
# Ubuntu rsync >= 3.2.3. Preview by default. No destination deletions.
set -eu
D=/mnt/D
O=/media/NAS
opts=(-rtx --mkpath --stats)
case "${1:---dry-run}" in
  --dry-run) opts+=(--dry-run); mode=PREVIEW ;;
  --apply) mode=COPY ;;
  *) echo "Usage: $0 [--dry-run|--apply]" >&2; exit 2 ;;
esac
(( $# <= 1 )) || exit 2
fail() { echo "STOP: $*" >&2; exit 1; }
exec 9<"$HOME"
flock -n 9 || fail "Backup already running"
echo "$(date -Is) $mode"
# Trigger the automount, then verify the actual share, not just autofs.
ls -U "$O/" >/dev/null || fail "Cannot open NAS"
check_mounts() {
  findmnt -rn -M "$D" -S /dev/sdb2 -t fuseblk >/dev/null || fail "Unexpected D mount"
  [[ $(findmnt -rn -M "$O" -t cifs -o SOURCE) == //192.168.1.245/NAS ]] ||
    fail "Expected NAS share is not mounted"
}
check_mounts
copy_tree() {
  local src="$D/$1" dst="$O/$2"
  shift 2
  check_mounts
  [[ -d $src && $(realpath -e "$src") == "$src" &&
     $(findmnt -rn -T "$src" -o TARGET) == "$D" ]] || fail "Unexpected source: $src"
  [[ $(realpath -m "$dst") == "$dst" ]] || fail "Unexpected destination: $dst"
  echo "=== $src -> $dst ==="
  rsync "${opts[@]}" "$@" -- "$src/" "$dst/" || fail "rsync failed for $src"
}
# Copy ciphertext and configuration only. Never follow links or traverse nested filesystems.
check_cipher() {
  local cfg="$1/.encfs6.xml"
  [[ -s $cfg && ! -L $cfg && $(realpath -e "$1") == "$1" &&
     $(findmnt -rn -T "$1" -o TARGET) == "$D" ]] || fail "Invalid EncFS backing directory: $1"
}
check_cipher "$D/Volumes/vault"
shopt -s nullglob dotglob
ciphers=("$D"/Volumes/secure-dir/*/cipher)
shopt -u nullglob dotglob
(( ${#ciphers[@]} )) || fail "No secure-dir vaults found"
for cipher in "${ciphers[@]}"; do
  check_cipher "$cipher"
done
# One rsync per storage root. Include every vault's cipher tree and inplace
# marker, excluding staging directories and other portal contents.
copy_tree Volumes/vault Volumes/vault
copy_tree Volumes/secure-dir Volumes/secure-dir \
  --include='/*/' --include='/*/cipher/***' --include='/*/inplace' --exclude='*'
# Reserve Software/Coding on the NAS for the separate D/Coding tree.
copy_tree Software Software --exclude='/Coding'
copy_tree Coding Software/Coding --exclude='node_modules/'
for tree in Archives Documents Amy Audio Images Templates Video Datasets; do
  copy_tree "$tree" "$tree"
done
echo "$(date -Is) $mode completed"

# Remaining TODOs from the original D-to-O backup script
# TODO: Clean up D before enabling live copies. Decide whether to remove Rainmeter.
# TODO: Verify the nightly cron job completes a real backup. It needs --apply.
# No Public directory exists on D. Archives already covers Backups/Images/rpi*.img.gz.
# TODO: Consider weekly compressed archives of Coding if syncing alone is insufficient.
# TODO: Back up committed history for both .workflow and workflow-ubuntu3.
# Avoid copying unlocked git-crypt working trees or .git/git-crypt keys to the share.
# TODO: Clean up old archives.
# TODO: Back up Downloads weekly and decide how to handle files older than a month.
# TODO: Plan a home directory backup.
# TODO: Review and remove old node_modules copies on O separately. New copies are excluded.
# TODO: Decide whether to separate Downloads and Videos from Coding/School.

