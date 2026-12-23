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

fetch_script() {
	local tmp
	tmp="$(mktemp "$CACHE_DIR/fetch.XXXXXX")"
	if curl -fsSL --max-time 20 "$PUBLIC_URL" -o "$tmp" && grep -q '^# VALVEOFF_UPDATE_SH=1$' "$tmp"; then
		mv -f "$tmp" "$CACHE_SH"
		info "Downloaded $PUBLIC_URL"
		return 0
	fi
	rm -f "$tmp"
	if [ -f "$HERE/valveOFFupdate.sh" ] && grep -q '^# VALVEOFF_UPDATE_SH=1$' "$HERE/valveOFFupdate.sh"; then
		cp -f "$HERE/valveOFFupdate.sh" "$CACHE_SH"
		info "Public download unavailable. Using local valveOFFupdate.sh."
		return 0
	fi
	if [ -f "$HERE/../valveOFFupdate.sh" ] && grep -q '^# VALVEOFF_UPDATE_SH=1$' "$HERE/../valveOFFupdate.sh"; then
		cp -f "$HERE/../valveOFFupdate.sh" "$CACHE_SH"
		info "Public download unavailable. Using local valveOFFupdate.sh."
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
