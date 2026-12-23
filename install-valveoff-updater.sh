#!/usr/bin/env bash
# Shell installer for the ValveOFF Updater client.
# Pin and update logic stay in the public valveOFFupdate.sh.
#
#   bash install-valveoff-updater.sh
#   curl -fsSL https://raw.githubusercontent.com/dvahana2424-web/sojorepo/main/install-valveoff-updater.sh | bash
set -euo pipefail

PUBLIC_RAW="${VALVEOFF_PUBLIC_RAW:-https://raw.githubusercontent.com/dvahana2424-web/sojorepo/main}"
PUBLIC_URL="${VALVEOFF_PUBLIC_URL:-$PUBLIC_RAW/valveOFFupdate.sh}"
ICON_URL="$PUBLIC_RAW/valveOFFupdater/icons/valveoff-updater.png"
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/valveoff-updater"
CACHE_SH="$CACHE_DIR/valveOFFupdate.sh"
ICONDIR="$HOME/.local/share/icons/hicolor/256x256/apps"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"

info() { printf '[valveoff-updater-install] %s\n' "$*"; }
die() { printf '[valveoff-updater-install] ERROR: %s\n' "$*" >&2; exit 1; }
info "SUCCESSFULLY INITIALIZED: install-valveoff-updater.sh"

need() { command -v "$1" >/dev/null 2>&1 || die "Missing $1"; }
need curl
need bash
need python3
if [ -f /etc/os-release ]; then
	# shellcheck disable=SC1091
	. /etc/os-release
	info "Detected OS: ${PRETTY_NAME:-$ID}"
fi
if [ -x /usr/bin/bazzite-steam ] || [ -f /usr/share/ublue-os/image-info.json ]; then
	info "Bazzite Steam launcher detected."
fi

mkdir -p "$CACHE_DIR" "$ICONDIR" "$HOME/.local/share/icons/hicolor/48x48/apps"

install_icon() {
	local dest256="$ICONDIR/valveoff-updater.png"
	local dest48="$HOME/.local/share/icons/hicolor/48x48/apps/valveoff-updater.png"
	if [ -f "$HERE/icons/valveoff-updater.png" ]; then
		cp -f "$HERE/icons/valveoff-updater.png" "$dest256"
	elif [ -f "$HERE/valveOFFupdater/icons/valveoff-updater.png" ]; then
		cp -f "$HERE/valveOFFupdater/icons/valveoff-updater.png" "$dest256"
	elif curl -fsSL --max-time 20 "$ICON_URL" -o "$dest256"; then
		:
	else
		info "Icon download skipped."
		return 0
	fi
	cp -f "$dest256" "$dest48"
}

script_rev() {
	grep -m1 '^VALVEOFF_UPDATE_REV=' "$1" 2>/dev/null | sed 's/^VALVEOFF_UPDATE_REV="//;s/"$//'
}

rev_newer() {
	local left="$1" right="$2" l1 l2 l3 l4 r1 r2 r3 r4
	[ -n "$left" ] || return 1
	[ -n "$right" ] || return 0
	[ "$left" = "$right" ] && return 1
	IFS=. read -r l1 l2 l3 l4 _ <<< "$left"
	IFS=. read -r r1 r2 r3 r4 _ <<< "$right"
	l1="${l1:-0}"; l2="${l2:-0}"; l3="${l3:-0}"; l4="${l4:-0}"
	r1="${r1:-0}"; r2="${r2:-0}"; r3="${r3:-0}"; r4="${r4:-0}"
	[ "$l1" -gt "$r1" ] && return 0
	[ "$l1" -lt "$r1" ] && return 1
	[ "$l2" -gt "$r2" ] && return 0
	[ "$l2" -lt "$r2" ] && return 1
	[ "$l3" -gt "$r3" ] && return 0
	[ "$l3" -lt "$r3" ] && return 1
	[ "$l4" -gt "$r4" ]
}

use_script_if_newer() {
	local src="$1" src_rev cache_rev
	[ -f "$src" ] && grep -q '^# VALVEOFF_UPDATE_SH=1$' "$src" || return 1
	src_rev="$(script_rev "$src")"
	if [ -f "$CACHE_SH" ] && grep -q '^# VALVEOFF_UPDATE_SH=1$' "$CACHE_SH"; then
		cache_rev="$(script_rev "$CACHE_SH")"
		if rev_newer "$cache_rev" "$src_rev"; then
			return 0
		fi
	fi
	cp -f "$src" "$CACHE_SH"
	chmod +x "$CACHE_SH"
}

fetch_script() {
	local tmp
	tmp="$(mktemp "$CACHE_DIR/fetch.XXXXXX")"
	if curl -fsSL --max-time 20 "$PUBLIC_URL" -o "$tmp" && grep -q '^# VALVEOFF_UPDATE_SH=1$' "$tmp"; then
		use_script_if_newer "$tmp"
		rm -f "$tmp"
		info "Downloaded $PUBLIC_URL"
	else
		rm -f "$tmp"
		info "Public download unavailable."
	fi
	use_script_if_newer "$HERE/valveOFFupdate.sh" || true
	use_script_if_newer "$HERE/../valveOFFupdate.sh" || true
	if [ -f "$CACHE_SH" ] && grep -q '^# VALVEOFF_UPDATE_SH=1$' "$CACHE_SH"; then
		info "Using valveOFFupdate.sh rev $(script_rev "$CACHE_SH")"
		return 0
	fi
	die "Could not download $PUBLIC_URL"
}

gamemode_unlock_installed() {
	if [ -f /etc/os-release ] && grep -q '^ID=steamos$' /etc/os-release; then
		if [ -x "$HOME/devkit-game/devkit-steam" ] \
			&& grep -q '# >>> valveoff-steamos-gamemode >>>' "$HOME/devkit-game/devkit-steam" 2>/dev/null; then
			return 0
		fi
		grep -q '# >>> hammer-ld-audit >>>' /usr/bin/steam-jupiter 2>/dev/null
		return
	fi
	if [ -f /usr/local/bin/steam ] \
		&& grep -q '# >>> valveoff-bazzite-wrapper >>>' /usr/local/bin/steam 2>/dev/null; then
		return 0
	fi
	return 1
}

updater_client_installed() {
	[ -x "$HOME/.local/share/ValveOFF-Updater/bin/valveoff-watch" ]
}

install_icon
fetch_script
chmod +x "$CACHE_SH"
if ! bash "$CACHE_SH" install-client; then
	if updater_client_installed; then
		info "Updater client is installed. Continuing even if Game Mode unlock failed."
	else
		die "ValveOFF Updater client install failed."
	fi
fi
info "ValveOFF Updater client and watch service installed."
info "Checking the Steam pin, client files, and downloading hammersteam.so, library-inject.so, and config.yaml."
info "Download progress, size, and speed are printed below."
if ! bash "$CACHE_SH" update; then
	if updater_client_installed; then
		info "Updater client is installed. Continuing even if Game Mode unlock failed."
	else
		die "ValveOFF update failed."
	fi
fi
if gamemode_unlock_installed; then
	info "Game Mode unlock is installed."
else
	info "Game Mode unlock was skipped or is missing. Desktop Mode still works."
	info "LD_AUDIT will not load in Game Mode until Game Mode unlock is installed with sudo."
fi
info "Steam start checks read the pin from $PUBLIC_URL"
info "Uninstall with: bash uninstall-valveoff-updater.sh"
info "SUCCESSFULLY FINISHED: install-valveoff-updater.sh"
