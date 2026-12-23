#!/usr/bin/env bash
# VALVEOFF_UPDATE_SH=1
# Public ValveOFF update script. This file is the only source of truth for the
# Steam pin, the ValveOFF download, and the on-start check.
#
#   curl -fsSL https://raw.githubusercontent.com/dvahana2424-web/sojorepo/main/valveOFFupdate.sh | bash
#
# Change the values below when the working Steam client or ValveOFF payload changes.
# The installed updater client does not need to be rebuilt for that.
VALVEOFF_UPDATE_REV="2026.12.23.13"
VALVEOFF_STEAM_BRANCH="Stable Client"
VALVEOFF_STEAM_VERSION="1797911173"
VALVEOFF_STEAMTRACKING_SHA="c1eecd6ea9df93b31679f641b3e1eab416e8cd8d"
VALVEOFF_STEAMCLIENT_MD5="92f3a763188990be3ff793609c5cbdfc"
VALVEOFF_STEAM_BIN_MD5="2f57457c757fdd8ddbc9ff80a94a7610"
VALVEOFF_HAMMER_MD5="d728731c52d784fa8cf78f168340fd4d"
VALVEOFF_INJECT_MD5="cae5920ce4b55a334646da078baa6fa4"
VALVEOFF_CONFIG_MD5="fcb3d04387679f59bcdf10074f995300"
VALVEOFF_BOOTSTRAP_URL="https://raw.githubusercontent.com/dvahana2424-web/hammerdeckydowngrade/steamrt64-1797451042/bootstrap"
VALVEOFF_PAYLOAD_BASE="https://raw.githubusercontent.com/dvahana2424-web/hammerdeckydowngrade/steamrt64-1797451042"
VALVEOFF_PUBLIC_URL="https://raw.githubusercontent.com/dvahana2424-web/sojorepo/main/valveOFFupdate.sh"
VALVEOFF_ICON_URL="https://raw.githubusercontent.com/dvahana2424-web/sojorepo/main/valveOFFupdater/icons/valveoff-updater.png"

set -euo pipefail

PREFIX="${VALVEOFF_UPDATER_HOME:-$HOME/.local/share/ValveOFF-Updater}"
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/valveoff-updater"
CACHE_SH="$CACHE_DIR/valveOFFupdate.sh"
STAMP="$CACHE_DIR/installed-rev"
START_STAMP="$CACHE_DIR/last-start-check"
LOG="$HOME/.valveoff-updater.log"
ICON="$HOME/.local/share/icons/hicolor/256x256/apps/valveoff-updater.png"

mkdir -p "$CACHE_DIR"

# Watch and other launchers refresh CACHE_SH while a command is running.
# Bash reads a script incrementally, so replacing CACHE_SH mid-run can make a
# successful pin exit with a syntax error. Run from a private snapshot instead.
if [ "${VALVEOFF_SCRIPT_SNAPSHOT:-0}" != "1" ]; then
	_valveoff_src="$0"
	if [ ! -f "$_valveoff_src" ]; then
		_valveoff_src="$CACHE_SH"
	fi
	if [ -f "$_valveoff_src" ]; then
		_valveoff_snap="$CACHE_DIR/valveOFFupdate.run.$$.sh"
		cat "$_valveoff_src" > "$_valveoff_snap"
		chmod +x "$_valveoff_snap"
		export VALVEOFF_SCRIPT_SNAPSHOT=1
		exec bash "$_valveoff_snap" "$@"
	fi
fi
trap 'rm -f "$CACHE_DIR/valveOFFupdate.run.$$.sh"' EXIT

log() { printf '%s %s\n' "$(date -Iseconds)" "$*" >> "$LOG"; }
info() { printf '[valveoff] %s\n' "$*"; }
die() { printf '[valveoff] ERROR: %s\n' "$*" >&2; exit 1; }
ok_init() { printf '[valveoff] SUCCESSFULLY INITIALIZED: %s\n' "$*"; }
ok_done() { printf '[valveoff] SUCCESSFULLY FINISHED: %s\n' "$*"; }

have_display() {
	[ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]
}

script_rev_file() {
	local file="$1"
	grep -m1 '^VALVEOFF_UPDATE_REV=' "$file" 2>/dev/null | sed 's/^VALVEOFF_UPDATE_REV="//;s/"$//'
}

# Return 0 when rev $1 is newer than rev $2. Compare numeric date parts so
# 2026.12.23.13 is newer than 2026.12.23.9.
rev_newer() {
	local left="$1" right="$2"
	local l1 l2 l3 l4 r1 r2 r3 r4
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

keep_newer_cache() {
	local incoming="$1"
	local incoming_rev cache_rev
	[ -f "$incoming" ] || return 1
	grep -q '^# VALVEOFF_UPDATE_SH=1$' "$incoming" || return 1
	incoming_rev="$(script_rev_file "$incoming")"
	if [ -f "$CACHE_SH" ] && grep -q '^# VALVEOFF_UPDATE_SH=1$' "$CACHE_SH"; then
		cache_rev="$(script_rev_file "$CACHE_SH")"
		if rev_newer "$cache_rev" "$incoming_rev"; then
			rm -f "$incoming"
			return 0
		fi
	fi
	mv -f "$incoming" "$CACHE_SH"
	chmod +x "$CACHE_SH"
}

PROGRESS_PID=""
PROGRESS_FIFO=""
progress_start() {
	local title="$1"
	info "$title"
	PROGRESS_FIFO="$CACHE_DIR/progress.fifo"
	rm -f "$PROGRESS_FIFO"
	if have_display && command -v zenity >/dev/null 2>&1; then
		mkfifo "$PROGRESS_FIFO"
		zenity --progress --title="ValveOFF Updater" --text="$title" --percentage=0 --auto-close --width=480 < "$PROGRESS_FIFO" >/dev/null 2>&1 &
		PROGRESS_PID=$!
		exec 3>"$PROGRESS_FIFO"
	fi
}

progress() {
	local pct="$1"
	local text="$2"
	info "[${pct}%] $text"
	if [ -n "$PROGRESS_PID" ]; then
		printf '%s\n' "$pct" >&3 2>/dev/null || true
		printf '# %s\n' "$text" >&3 2>/dev/null || true
	fi
}

progress_end() {
	if [ -n "$PROGRESS_PID" ]; then
		printf '100\n' >&3 2>/dev/null || true
		exec 3>&- || true
		wait "$PROGRESS_PID" >/dev/null 2>&1 || true
		PROGRESS_PID=""
	fi
	rm -f "$PROGRESS_FIFO"
	PROGRESS_FIFO=""
}

human_size() {
	local bytes="${1:-0}"
	awk -v b="$bytes" 'BEGIN {
		if (b >= 1048576) printf "%.1f MB", b / 1048576
		else if (b >= 1024) printf "%.0f KB", b / 1024
		else printf "%d B", b
	}'
}

human_speed() {
	local bps="${1:-0}"
	awk -v b="$bps" 'BEGIN {
		if (b >= 1048576) printf "%.1f MB/s", b / 1048576
		else if (b >= 1024) printf "%.0f KB/s", b / 1024
		else printf "%d B/s", b
	}'
}

download_with_progress() {
	local url="$1"
	local dest="$2"
	local label="$3"
	local pct_base="${4:-0}"
	local pct_span="${5:-100}"
	local tmp total=0 got=0 start now elapsed speed pct
	tmp="${dest}.part"
	mkdir -p "$(dirname "$dest")"
	rm -f "$tmp"
	total="$(curl -fsSLI --max-time 20 "$url" | awk 'BEGIN{IGNORECASE=1} /^content-length:/ {gsub("\r","",$2); print $2}' | tail -n 1)"
	total="${total:-0}"
	start="$(date +%s)"
	curl -fL --retry 3 --retry-delay 2 --silent --show-error -o "$tmp" "$url" &
	local curl_pid=$!
	while kill -0 "$curl_pid" >/dev/null 2>&1; do
		got="$(stat -c%s "$tmp" 2>/dev/null || echo 0)"
		now="$(date +%s)"
		elapsed=$((now - start))
		[ "$elapsed" -lt 1 ] && elapsed=1
		speed=$((got / elapsed))
		if [ "$total" -gt 0 ]; then
			pct=$((pct_base + (got * pct_span / total)))
			[ "$pct" -gt $((pct_base + pct_span)) ] && pct=$((pct_base + pct_span))
			progress "$pct" "$label  $(human_size "$got") / $(human_size "$total")  $(human_speed "$speed")"
		else
			progress "$pct_base" "$label  $(human_size "$got")  $(human_speed "$speed")"
		fi
		sleep 0.4
	done
	if ! wait "$curl_pid"; then
		rm -f "$tmp"
		return 1
	fi
	got="$(stat -c%s "$tmp" 2>/dev/null || echo 0)"
	now="$(date +%s)"
	elapsed=$((now - start))
	[ "$elapsed" -lt 1 ] && elapsed=1
	speed=$((got / elapsed))
	mv -f "$tmp" "$dest"
	progress $((pct_base + pct_span)) "$label  $(human_size "$got")  $(human_speed "$speed")"
}

file_md5() {
	local path="$1"
	[ -f "$path" ] || return 1
	md5sum "$path" | awk '{print $1}'
}

steamrt64_launcher_ok() {
	local root
	root="$(steam_root)"
	[ -x "$root/steam.sh" ] || return 1
	grep -q 'Starting SteamRT3 Steam' "$root/steam.sh" 2>/dev/null
}

steam_pid_state() {
	local pid="$1"
	awk '{print $3}' "/proc/$pid/stat" 2>/dev/null || true
}

# Prefer a live ubuntu12 client if one exists. Otherwise use a live steamrt64
# process. Ignore zombies and processes whose exe cannot be read yet. The
# newest steam pid is often a dying bootstrap or shutdown helper, and treating
# that transient as a pin mismatch made the watcher close Steam after Library.
running_steam_exe() {
	local pid exe steamrt="" ubuntu="" state
	for pid in $(pgrep -x steam || true); do
		state="$(steam_pid_state "$pid")"
		[ "$state" = "Z" ] && continue
		exe="$(readlink -f "/proc/$pid/exe" 2>/dev/null || true)"
		[ -n "$exe" ] || continue
		case "$exe" in
			*/ubuntu12_32/steam) ubuntu="$exe" ;;
			*/steamrt64/steam) steamrt="$exe" ;;
		esac
	done
	if [ -n "$ubuntu" ]; then
		printf '%s\n' "$ubuntu"
		return 0
	fi
	if [ -n "$steamrt" ]; then
		printf '%s\n' "$steamrt"
		return 0
	fi
	return 1
}

running_steam_version() {
	local pid ver
	for pid in $(pgrep -x steamwebhelper || true) $(pgrep -x steam || true); do
		[ -r "/proc/$pid/cmdline" ] || continue
		ver="$(tr '\0' ' ' < "/proc/$pid/cmdline" | grep -oE 'buildid=[0-9]+' | head -1 | cut -d= -f2)"
		# Version 1 is the stale-manifest marker used during pin/downgrade.
		# Steam then reports buildid=1 even though that is not a real client.
		if [ -n "$ver" ] && [ "$ver" != "1" ]; then
			printf '%s\n' "$ver"
			return 0
		fi
	done
	return 1
}

ubuntu12_client_version() {
	local root file
	root="$(steam_root)"
	for file in \
		"$root/package/steam_client_steamdeck_stable_ubuntu12.manifest" \
		"$root/package/steam_client_steamdeck_stable_ubuntu12" \
		"$root/package/steam_client_ubuntu12.manifest"
	do
		if [ -f "$file" ]; then
			grep -m1 '"version"' "$file" | awk -F'"' '{print $4}'
			return 0
		fi
	done
	echo ""
}

client_files_ok() {
	local root steamclient steam_bin exe
	root="$(steam_root)"
	steamrt64_launcher_ok || return 1
	steamclient="$root/steamrt64/steamclient.so"
	steam_bin="$root/steamrt64/steam"
	[ "$(file_md5 "$steamclient" || true)" = "$VALVEOFF_STEAMCLIENT_MD5" ] || return 1
	[ "$(file_md5 "$steam_bin" || true)" = "$VALVEOFF_STEAM_BIN_MD5" ] || return 1
	exe="$(running_steam_exe || true)"
	case "$exe" in
		*/ubuntu12_32/steam) return 1 ;;
		*/steamrt64/steam) return 0 ;;
	esac
	# steamwebhelper can stay up after the main steam process exits, and a
	# starting steam pid can be unreadable for a moment. Hashes already match,
	# so do not treat that transient as a pin mismatch.
	return 0
}

restore_steamrt64_launcher() {
	local root cache zip
	root="$(steam_root)"
	if steamrt64_launcher_ok; then
		return 0
	fi
	cache="$CACHE_DIR/steam_client_steamdeck_stable_steamrt64-$VALVEOFF_STEAM_VERSION"
	zip=""
	if [ -d "$cache" ]; then
		zip="$(find "$cache" -maxdepth 1 -type f -name 'steam_steamrt64.zip.*' ! -name '*.vz.*' | head -1)"
	fi
	if [ -z "$zip" ]; then
		zip="$(find "$CACHE_DIR" -maxdepth 2 -type f -name 'steam_steamrt64.zip.*' ! -name '*.vz.*' | head -1)"
	fi
	[ -n "$zip" ] || return 1
	python3 - "$zip" "$root/steam.sh" << 'PY'
import sys, zipfile
from pathlib import Path
archive, dest = sys.argv[1], Path(sys.argv[2])
with zipfile.ZipFile(archive) as zf:
    dest.write_bytes(zf.read("steam.sh"))
PY
	chmod +x "$root/steam.sh"
	steamrt64_launcher_ok
}

payload_files_ok() {
	[ "$(file_md5 "$HOME/.local/share/Hammer/hammersteam.so" || true)" = "$VALVEOFF_HAMMER_MD5" ] || return 1
	[ "$(file_md5 "$HOME/.local/share/Hammer/library-inject.so" || true)" = "$VALVEOFF_INJECT_MD5" ] || return 1
	[ "$(file_md5 "$HOME/.config/hammersteam/config.yaml" || true)" = "$VALVEOFF_CONFIG_MD5" ] || return 1
	return 0
}

install_icon() {
	local dest256="$ICON"
	local dest48="$HOME/.local/share/icons/hicolor/48x48/apps/valveoff-updater.png"
	local bundled=""
	mkdir -p "$HOME/.local/share/icons/hicolor/256x256/apps" \
		"$HOME/.local/share/icons/hicolor/48x48/apps" \
		"$PREFIX"
	for bundled in \
		"$PREFIX/valveoff-updater.png" \
		"$CACHE_DIR/valveoff-updater.png"
	do
		if [ -f "$bundled" ] && [ -s "$bundled" ]; then
			break
		fi
		bundled=""
	done
	if [ -n "$bundled" ]; then
		cp -f "$bundled" "$dest256"
	elif [ -f "$dest256" ] && [ -s "$dest256" ]; then
		:
	elif curl -fsSL --max-time 20 "$VALVEOFF_ICON_URL" -o "$dest256" && [ -s "$dest256" ]; then
		:
	else
		rm -f "$dest256"
		return 0
	fi
	cp -f "$dest256" "$dest48"
	cp -f "$dest256" "$PREFIX/valveoff-updater.png"
	cp -f "$dest256" "$CACHE_DIR/valveoff-updater.png"
}

notify() {
	local title="$1"
	local body="$2"
	local icon="$ICON"
	log "notify: $title — $body"
	if [ ! -f "$icon" ]; then
		install_icon || true
	fi
	if [ ! -f "$icon" ]; then
		icon="valveoff-updater"
	fi
	if command -v notify-send >/dev/null 2>&1; then
		notify-send --app-name="ValveOFF Updater" --icon="${icon}" "$title" "$body" >/dev/null 2>&1 && return 0
	fi
	if have_display && command -v kdialog >/dev/null 2>&1; then
		kdialog --title "$title" --passivepopup "$body" 8 >/dev/null 2>&1 && return 0
	fi
	if have_display && command -v zenity >/dev/null 2>&1; then
		zenity --notification --text="$title: $body" >/dev/null 2>&1 && return 0
	fi
	printf '%s: %s\n' "$title" "$body"
}

ask() {
	local text="$1"
	if have_display && command -v zenity >/dev/null 2>&1; then
		zenity --question --title="ValveOFF Updater" --width=460 --text="$text"
		return $?
	fi
	if have_display && command -v kdialog >/dev/null 2>&1; then
		kdialog --title "ValveOFF Updater" --yesno "$text"
		return $?
	fi
	printf '%s\n' "$text"
	printf 'Continue? [y/N] '
	local ans=""
	read -r ans || true
	[[ "$ans" == "y" || "$ans" == "Y" ]]
}

online() {
	curl -fsSL --max-time 8 -o /dev/null "$VALVEOFF_PUBLIC_URL"
}

host_kind() {
	if [ -f /etc/os-release ] && grep -q '^ID=steamos$' /etc/os-release; then
		echo steamos
		return 0
	fi
	if [ -f /usr/share/ublue-os/image-info.json ]; then
		if grep -qi 'bazzite' /usr/share/ublue-os/image-info.json && grep -qi 'deck' /usr/share/ublue-os/image-info.json; then
			echo bazzite-deck
			return 0
		fi
		if grep -qi 'bazzite' /usr/share/ublue-os/image-info.json; then
			echo bazzite
			return 0
		fi
	fi
	if [ -x /usr/bin/bazzite-steam ]; then
		echo bazzite
		return 0
	fi
	echo linux
}

steam_root() {
	local root
	while IFS= read -r root; do
		if [ -d "$root/package" ] || [ -x "$root/steam.sh" ]; then
			printf '%s\n' "$root"
			return 0
		fi
	done < <(steam_roots)
	printf '%s\n' "$HOME/.local/share/Steam"
}

deck_client_present() {
	local root
	root="$(steam_root)"
	[ -f "$root/package/steam_client_steamdeck_stable_steamrt64.manifest" ] && return 0
	[ -f "$root/package/steam_client_steamdeck_stable_steamrt64" ] && return 0
	case "$(host_kind)" in
		steamos|bazzite-deck) return 0 ;;
	esac
	return 1
}

require_deck_client() {
	if deck_client_present; then
		return 0
	fi
	die "Detected $(host_kind). This ValveOFF pin is for the Steam Deck steamrt64 client."
}

steam_roots() {
	local root
	for root in \
		"${STEAM_DIR:-}" \
		"$HOME/.local/share/Steam" \
		"$HOME/.steam/steam" \
		"$HOME/.steam/root" \
		"$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam"
	do
		[ -n "$root" ] && [ -d "$root" ] && printf '%s\n' "$root"
	done | awk 'NF && !seen[$0]++'
}

client_version() {
	local root file ver exe
	# The live process is the source of truth. After a SteamOS bootstrap
	# repair, steam.sh can fall back to ubuntu12_32 while leftover steamrt64
	# manifests and hashes still look like the pin.
	if steam_running; then
		ver="$(running_steam_version || true)"
		exe="$(running_steam_exe || true)"
		case "$exe" in
			*/ubuntu12_32/steam)
				if [ -n "$ver" ]; then
					printf '%s\n' "$ver"
					return 0
				fi
				ubuntu12_client_version
				return 0
				;;
			*/steamrt64/steam)
				if [ -n "$ver" ]; then
					printf '%s\n' "$ver"
					return 0
				fi
				;;
		esac
	fi
	if ! steamrt64_launcher_ok; then
		ver="$(ubuntu12_client_version)"
		if [ -n "$ver" ]; then
			printf '%s\n' "$ver"
			return 0
		fi
		echo "ubuntu12"
		return 0
	fi
	while IFS= read -r root; do
		for file in \
			"$root/package/steam_client_steamdeck_stable_steamrt64.manifest" \
			"$root/package/steam_client_steamdeck_stable_steamrt64" \
			"$root/package/steam_client_steamrt64.manifest" \
			"$root/package/steam_client_steamrt64"
		do
			if [ -f "$file" ]; then
				ver="$(grep -m1 '"version"' "$file" | awk -F'"' '{print $4}')"
				[ "$ver" = "1" ] && continue
				printf '%s\n' "$ver"
				return 0
			fi
		done
	done < <(steam_roots)
	echo ""
}

steam_running() {
	pgrep -x steam >/dev/null 2>&1 || pgrep -x steamwebhelper >/dev/null 2>&1
}

stop_steam() {
	local waited=0
	if steam_running; then
		info "Closing Steam"
		steam -shutdown >/dev/null 2>&1 || true
		while steam_running && [ "$waited" -lt 15 ]; do
			sleep 1
			waited=$((waited + 1))
		done
	fi
	if steam_running; then
		info "Steam did not exit. Stopping leftover Steam processes."
		pkill -x steam >/dev/null 2>&1 || true
		pkill -x steamwebhelper >/dev/null 2>&1 || true
		sleep 2
	fi
	if steam_running; then
		die "Steam is still running. Exit Steam and try again."
	fi
}

steam_bin() {
	local launch=""
	# Never exec `steam` or /usr/local/bin/steam here. On Bazzite that path is
	# the Game Mode wrapper and would recurse back into this guard.
	if [ -r "$PREFIX/steam-launch" ]; then
		launch="$(tr -d '\n' < "$PREFIX/steam-launch")"
		case "$launch" in
			""|*valveoff-steam-guard*|/usr/local/bin/steam|steam) launch="" ;;
		esac
	fi
	if [ -n "$launch" ]; then
		echo "$launch"
		return 0
	fi
	if [ -x /usr/bin/bazzite-steam ]; then
		echo /usr/bin/bazzite-steam
		return 0
	fi
	if [ -x /usr/bin/steam ]; then
		echo /usr/bin/steam
	elif command -v flatpak >/dev/null 2>&1 && flatpak info com.valvesoftware.Steam >/dev/null 2>&1; then
		echo "flatpak run com.valvesoftware.Steam"
	else
		echo /usr/bin/steam
	fi
}

launch_steam() {
	local bin kind
	kind="$(host_kind)"
	# SteamOS /usr/bin/steam is steam-jupiter, which re-exports LD_AUDIT.
	# On a pin mismatch, start the inner client directly so hammersteam.so stays unloaded.
	if [ "${VALVEOFF_SKIP_HAMMER:-0}" = "1" ]; then
		unset LD_AUDIT || true
		if [ "$kind" = "steamos" ] && [ -x /usr/lib/steam/steam ]; then
			exec /usr/lib/steam/steam -steamdeck -pipewire "$@"
		fi
	else
		# Desktop Mode must load Hammer even when a SteamOS update wiped the
		# steam-jupiter Game Mode unlock. Set LD_AUDIT here on every host.
		if [ -f "$HOME/.local/share/Hammer/library-inject.so" ] && [ -f "$HOME/.local/share/Hammer/hammersteam.so" ]; then
			export LD_AUDIT="$HOME/.local/share/Hammer/library-inject.so:$HOME/.local/share/Hammer/hammersteam.so"
		fi
	fi
	bin="$(steam_bin)"
	# shellcheck disable=SC2086
	exec $bin "$@"
}

write_pin_py() {
	cat > "$CACHE_DIR/pin_client.py" << 'PY'
#!/usr/bin/env python3
"""Pin the Steam client to the version declared by valveOFFupdate.sh."""
from __future__ import annotations

import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import threading
import time
import urllib.request
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

TARGET = os.environ["VALVEOFF_STEAM_VERSION"]
TRACKING_SHA = os.environ["VALVEOFF_STEAMTRACKING_SHA"]
STEAMCLIENT_MD5 = os.environ["VALVEOFF_STEAMCLIENT_MD5"]
STEAM_BIN_MD5 = os.environ["VALVEOFF_STEAM_BIN_MD5"]
FORCE = os.environ.get("VALVEOFF_FORCE_PIN", "0") == "1"
UPSTREAM_MANIFEST = "steamdeck_stable_steamrt64"
LOCAL_MANIFEST = os.environ.get("VALVEOFF_LOCAL_MANIFEST", "steam_client_steamdeck_stable_steamrt64")
CDN = "http://media.steampowered.com/client/"
TRACKING = "https://raw.githubusercontent.com/SteamTracking/SteamTracking"
PORT = 1667
HOME = Path(os.environ["HOME"])


def steam_dir() -> Path:
    for candidate in (
        os.environ.get("STEAM_DIR", ""),
        str(HOME / ".local" / "share" / "Steam"),
        str(HOME / ".steam" / "steam"),
        str(HOME / ".var" / "app" / "com.valvesoftware.Steam" / ".local" / "share" / "Steam"),
    ):
        if candidate and Path(candidate).is_dir():
            return Path(candidate)
    return HOME / ".local" / "share" / "Steam"


STEAM_DIR = steam_dir()
CACHE = HOME / ".cache" / "valveoff-updater" / f"{LOCAL_MANIFEST}-{TARGET}"


def log(msg: str) -> None:
    print(f"[valveoff-pin] {msg}", flush=True)


def ok_init(msg: str) -> None:
    print(f"[valveoff-pin] SUCCESSFULLY INITIALIZED: {msg}", flush=True)


def ok_done(msg: str) -> None:
    print(f"[valveoff-pin] SUCCESSFULLY FINISHED: {msg}", flush=True)


def die(msg: str) -> None:
    print(f"[valveoff-pin] ERROR: {msg}", file=sys.stderr, flush=True)
    raise SystemExit(1)


def http_get(url: str, timeout: int = 120) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": "valveoff-updater/1.0"})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return resp.read()


def progress(pct: int, msg: str) -> None:
    pct = max(0, min(100, int(pct)))
    print(f"PROGRESS {pct} {msg}", flush=True)
    log(msg)


def file_md5(path: Path) -> str:
    if not path.is_file():
        return ""
    digest = hashlib.md5()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def steamrt64_launcher_ok() -> bool:
    steam_sh = STEAM_DIR / "steam.sh"
    if not steam_sh.is_file():
        return False
    return "Starting SteamRT3 Steam" in steam_sh.read_text(errors="ignore")


def restore_steamrt64_launcher() -> None:
    if steamrt64_launcher_ok():
        return
    candidates = []
    if CACHE.is_dir():
        candidates.extend(sorted(CACHE.glob("steam_steamrt64.zip.*")))
    parent = CACHE.parent
    if parent.is_dir():
        candidates.extend(sorted(parent.glob("*/steam_steamrt64.zip.*")))
    for archive in candidates:
        if ".vz." in archive.name:
            continue
        try:
            import zipfile
            with zipfile.ZipFile(archive) as zf:
                data = zf.read("steam.sh")
        except Exception:
            continue
        dest = STEAM_DIR / "steam.sh"
        dest.write_bytes(data)
        dest.chmod(0o755)
        log(f"Restored SteamRT3 steam.sh from {archive.name}")
        return
    log("SteamRT3 steam.sh is missing and no cached steam_steamrt64.zip was found")


def client_files_ok() -> bool:
    steamclient = STEAM_DIR / "steamrt64" / "steamclient.so"
    steam_bin = STEAM_DIR / "steamrt64" / "steam"
    return (
        steamrt64_launcher_ok()
        and file_md5(steamclient) == STEAMCLIENT_MD5
        and file_md5(steam_bin) == STEAM_BIN_MD5
    )


def steam_running() -> bool:
    for prog in ("steam", "steamwebhelper", "reaper"):
        try:
            out = subprocess.check_output(["pgrep", "-x", prog], text=True)
        except (subprocess.CalledProcessError, FileNotFoundError):
            continue
        for pid_s in out.split():
            try:
                state = Path(f"/proc/{pid_s}/stat").read_text().split()[2]
            except OSError:
                continue
            if state != "Z":
                return True
    return False


def manifest_names() -> list[str]:
    names = []
    for name in (
        LOCAL_MANIFEST,
        "steam_client_steamdeck_stable_steamrt64",
        "steam_client_steamrt64",
    ):
        if name not in names:
            names.append(name)
    return names


def read_version() -> str:
    if not steamrt64_launcher_ok():
        for name in (
            "steam_client_steamdeck_stable_ubuntu12",
            "steam_client_ubuntu12",
        ):
            for path in (
                STEAM_DIR / "package" / f"{name}.manifest",
                STEAM_DIR / "package" / name,
            ):
                if not path.is_file():
                    continue
                match = re.search(r'"version"\s*"(\d+)"', path.read_text(errors="ignore"))
                if match:
                    return match.group(1)
        return "ubuntu12"
    for name in manifest_names():
        manifest = STEAM_DIR / "package" / f"{name}.manifest"
        if not manifest.is_file():
            manifest = STEAM_DIR / "package" / name
        if not manifest.is_file():
            continue
        match = re.search(r'"version"\s*"(\d+)"', manifest.read_text(errors="ignore"))
        if match and match.group(1) != "1":
            return match.group(1)
    return ""


def cfg_paths() -> list[Path]:
    paths = []
    for base in (STEAM_DIR, HOME / ".steam" / "steam", HOME / ".steam" / "root"):
        path = base / "steam.cfg"
        if path not in paths:
            paths.append(path)
    return paths


def remove_steam_cfg() -> None:
    for path in cfg_paths():
        if path.exists() or path.is_symlink():
            path.unlink()
            log(f"Removed {path}")


def write_steam_cfg() -> None:
    text = "BootStrapperInhibitAll=enable\nBootStrapperForceSelfUpdate=disable\n"
    STEAM_DIR.mkdir(parents=True, exist_ok=True)
    target = STEAM_DIR / "steam.cfg"
    target.write_text(text)
    log(f"Wrote {target} (Steam client updates blocked)")


def clear_sentinel() -> None:
    for base in (STEAM_DIR, HOME / ".steam" / "steam", HOME / ".steam" / "root"):
        flag = base / ".steam-disable-steamrt64-client"
        if flag.exists() or flag.is_symlink():
            flag.unlink()
            log(f"Removed 32-bit sentinel {flag}")


def expected_size(name: str) -> int:
    match = re.search(r"_(\d+)$", name)
    return int(match.group(1)) if match else 0


def package_names(text: str) -> list[str]:
    names = []
    seen = set()
    for key in ("file", "zipvz"):
        for name in re.findall(rf'"{key}"\s*"([^"]+)"', text):
            if name not in seen:
                seen.add(name)
                names.append(name)
    return names


def human_size(num: int) -> str:
    if num >= 1048576:
        return f"{num / 1048576:.1f} MB"
    if num >= 1024:
        return f"{num / 1024:.0f} KB"
    return f"{num} B"


def human_speed(bps: float) -> str:
    if bps >= 1048576:
        return f"{bps / 1048576:.1f} MB/s"
    if bps >= 1024:
        return f"{bps / 1024:.0f} KB/s"
    return f"{int(bps)} B/s"


def download_one(name: str, index: int, total: int) -> None:
    dest = CACHE / name
    want = expected_size(name)
    if dest.is_file() and dest.stat().st_size > 0 and (want == 0 or dest.stat().st_size == want):
        progress(5 + int(70 * index / max(total, 1)), f"Steam client {index}/{total} cached")
        return
    url = CDN + name
    req = urllib.request.Request(url, headers={"User-Agent": "valveoff-updater/1.0"})
    tmp = dest.with_name(dest.name + ".part")
    got = 0
    started = time.time()
    with urllib.request.urlopen(req, timeout=180) as resp, tmp.open("wb") as out:
        total_bytes = int(resp.headers.get("Content-Length") or want or 0)
        while True:
            chunk = resp.read(256 * 1024)
            if not chunk:
                break
            out.write(chunk)
            got += len(chunk)
            elapsed = max(time.time() - started, 0.001)
            speed = human_speed(got / elapsed)
            if total_bytes:
                inner = int(100 * got / total_bytes)
                progress(
                    5 + int(70 * ((index - 1) + inner / 100) / max(total, 1)),
                    f"Steam client {index}/{total}  {human_size(got)} / {human_size(total_bytes)}  {speed}",
                )
            else:
                progress(
                    5 + int(70 * (index - 1) / max(total, 1)),
                    f"Steam client {index}/{total}  {human_size(got)}  {speed}",
                )
    if want and tmp.stat().st_size != want:
        tmp.unlink(missing_ok=True)
        die(f"Steam client package {index}/{total} size mismatch")
    tmp.replace(dest)
    progress(5 + int(70 * index / max(total, 1)), f"Steam client {index}/{total} ready")


def stage() -> None:
    CACHE.mkdir(parents=True, exist_ok=True)
    url = f"{TRACKING}/{TRACKING_SHA}/ClientManifest/{UPSTREAM_MANIFEST}"
    progress(2, "Fetching Steam client manifest")
    text = http_get(url, timeout=60).decode("utf-8", errors="ignore")
    match = re.search(r'"version"\s*"(\d+)"', text)
    if not match or match.group(1) != TARGET:
        die(f"Pinned manifest version is {match.group(1) if match else '?'} not {TARGET}")
    (CACHE / "steam_client_steamdeck_stable_steamrt64").write_text(text)
    (CACHE / LOCAL_MANIFEST).write_text(text)
    files = package_names(text)
    if not files:
        die("Pinned manifest has no package files")
    if not any(".zip.vz." in name for name in files):
        die("Pinned manifest has no zipvz packages. Steam would get HTTP 404.")

    progress(5, f"Downloading Steam client  0 / {len(files)} packages")
    failed = []
    # Sequential downloads keep the progress line readable on a slow connection.
    for index, name in enumerate(files, start=1):
        try:
            download_one(name, index, len(files))
        except Exception as exc:
            failed.append(f"{name}: {exc}")
    if failed:
        die("Package download failed:\n  " + "\n  ".join(failed))
    (CACHE / ".pin.json").write_text(json.dumps({"version": TARGET, "sha": TRACKING_SHA}))
    progress(76, "All pinned Steam packages are cached")


class Handler(SimpleHTTPRequestHandler):
    def log_message(self, fmt: str, *args) -> None:
        message = fmt % args
        if " 404 " in message or "code 404" in message:
            log("pkg " + message)


def serve() -> ThreadingHTTPServer:
    class _H(Handler):
        def __init__(self, *args, **kwargs):
            super().__init__(*args, directory=str(CACHE), **kwargs)

    server = ThreadingHTTPServer(("127.0.0.1", PORT), _H)
    server.daemon_threads = True
    threading.Thread(target=server.serve_forever, daemon=True).start()
    log(f"Package server http://127.0.0.1:{PORT}/")
    return server


def steam_sh() -> str:
    for candidate in (
        HOME / ".steam" / "steam" / "steam.sh",
        STEAM_DIR / "steam.sh",
        HOME / ".local" / "share" / "Steam" / "steam.sh",
        Path("/usr/bin/steam"),
        Path("/usr/lib/steam/bin_steam.sh"),
    ):
        if candidate.is_file() and os.access(candidate, os.X_OK):
            return str(candidate)
    die("steam.sh not found")
    return ""


def restore_heal_backups() -> None:
    steamrt64 = STEAM_DIR / "steamrt64"
    for name in ("steam", "steamclient.so"):
        live = steamrt64 / name
        backup = steamrt64 / f"{name}.valveoff-heal"
        if not live.is_file() and backup.is_file():
            backup.replace(live)
            log(f"Restored {live} from {backup.name}")


def require_steamrt64() -> None:
    restore_heal_backups()
    steam_bin = STEAM_DIR / "steamrt64" / "steam"
    if not steam_bin.is_file():
        die(
            "steamrt64/steam is missing. Pin must keep that binary in place so "
            "steam.sh starts the steamrt64 bootstrap, not ubuntu12_32/steam."
        )


def remove_installed() -> None:
    pkg = STEAM_DIR / "package"
    if not pkg.is_dir():
        return
    for path in sorted(pkg.glob("*.installed")):
        path.unlink()
        log(f"Removed {path.name} so Steam reinstalls the client files")


def backup_package(pkg: Path, backup: Path) -> None:
    # package/tmp is Steam's extract scratch. After a downgrade or a failed
    # pin it can contain dangling *_ symlinks. copytree follows those by
    # default and aborts the pin before Steam is reinstalled.
    def ignore(directory: str, names: list[str]) -> list[str]:
        if Path(directory).resolve() == pkg.resolve() and "tmp" in names:
            return ["tmp"]
        return []

    shutil.copytree(
        pkg,
        backup,
        symlinks=True,
        ignore=ignore,
        ignore_dangling_symlinks=True,
    )


def restore_package_manifests(backup: Path) -> None:
    pkg = STEAM_DIR / "package"
    if not backup.is_dir():
        return
    pkg.mkdir(parents=True, exist_ok=True)
    for src in backup.iterdir():
        if not src.is_file():
            continue
        name = src.name
        if name == "beta" or name.endswith(".manifest") or name.endswith(".installed") or name.startswith("steam_client_"):
            shutil.copy2(src, pkg / name)
            log(f"Restored {name} from {backup.name}")


def mark_client_stale() -> None:
    # A false pin can leave the manifest at TARGET while the binaries stay old.
    # Steam then believes it is already current. Mark the installed version stale
    # so the bootstrap downloads and extracts the pinned packages again.
    pkg = STEAM_DIR / "package"
    pkg.mkdir(parents=True, exist_ok=True)
    for name in manifest_names():
        for path in (pkg / name, pkg / f"{name}.manifest"):
            if not path.is_file():
                continue
            text = path.read_text(errors="ignore")
            text = re.sub(r'("version"\s*")\d+(")', r"\g<1>1\2", text, count=1)
            path.write_text(text)
            log(f"Marked {path.name} stale so Steam reinstalls {TARGET}")
    (pkg / "beta").write_text("steamdeck_stable")


def tail_bootstrap(stop: threading.Event) -> None:
    path = STEAM_DIR / "logs" / "bootstrap_log.txt"
    last = 0
    if path.is_file():
        last = path.stat().st_size
    while not stop.is_set():
        try:
            if path.is_file():
                size = path.stat().st_size
                if size < last:
                    last = 0
                if size > last:
                    with path.open("r", errors="ignore") as handle:
                        handle.seek(last)
                        chunk = handle.read()
                        last = handle.tell()
                    for line in chunk.splitlines():
                        if any(
                            key in line
                            for key in (
                                "Downloading update",
                                "Extracting package",
                                "Update complete",
                                "Verifying",
                                "Error:",
                                "missing or incorrect size",
                            )
                        ):
                            log("bootstrap | " + line.split("] ", 1)[-1])
                            match = re.search(r"Downloading update \(([0-9,]+) of ([0-9,]+) KB\)", line)
                            if match:
                                done = int(match.group(1).replace(",", ""))
                                total = int(match.group(2).replace(",", "")) or 1
                                progress(78 + int(16 * done / total), f"Steam client install  {done} / {total} KB")
        except OSError:
            pass
        stop.wait(0.4)


def apply() -> None:
    require_steamrt64()
    restore_steamrt64_launcher()
    if not steamrt64_launcher_ok():
        die("steam.sh is not the SteamRT3 launcher. Pin cannot start steamrt64.")
    pkg = STEAM_DIR / "package"
    pkg.mkdir(parents=True, exist_ok=True)
    backup = STEAM_DIR / f"package.valveoff-backup-{int(time.time())}"
    backed_up = False
    cfg_removed = False
    try:
        if any(pkg.iterdir()):
            backup_package(pkg, backup)
            backed_up = True
            log(f"Backed up package/ to {backup.name}")

        clear_sentinel()
        remove_steam_cfg()
        cfg_removed = True
        # Do not write the target manifest before Steam extracts packages.
        # If the manifest already says TARGET, Steam can skip a real reinstall.
        # Keep steamrt64/steam in place. Removing it makes steam.sh fall back to
        # the old ubuntu12_32 bootstrap, which can report success without writing
        # the real steamrt64 client files.
        if FORCE or read_version() == TARGET or not client_files_ok():
            mark_client_stale()
            remove_installed()

        server = serve()
        stop = threading.Event()
        watcher = threading.Thread(target=tail_bootstrap, args=(stop,), daemon=True)
        watcher.start()
        try:
            env = {
                key: os.environ[key]
                for key in (
                    "HOME", "USER", "LOGNAME", "PATH", "DISPLAY", "WAYLAND_DISPLAY",
                    "XDG_RUNTIME_DIR", "DBUS_SESSION_BUS_ADDRESS", "LANG", "LC_ALL",
                    "XAUTHORITY",
                )
                if key in os.environ
            }
            env["LD_AUDIT"] = ""
            env["LD_PRELOAD"] = ""
            env["VALVEOFF_SKIP_HAMMER"] = "1"
            cmd = [
                steam_sh(),
                "-textmode",
                "-forcesteamupdate",
                "-forcepackagedownload",
                "-overridepackageurl",
                f"http://127.0.0.1:{PORT}/",
                "-exitsteam",
            ]
            progress(78, "Applying Steam client " + TARGET)
            proc = subprocess.Popen(
                cmd,
                env=env,
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
            )
            assert proc.stdout is not None
            for line in proc.stdout:
                line = line.rstrip()
                if line:
                    log("steam | " + line)
            rc = proc.wait()
            log(f"steam.sh exited {rc}")
            if rc != 0:
                log("steam.sh exit is ignored if the pinned client files are present")
        finally:
            stop.set()
            watcher.join(timeout=2)
            server.shutdown()
            server.server_close()

        deadline = time.time() + 60
        got = ""
        while time.time() < deadline:
            got = read_version()
            if got == TARGET and client_files_ok():
                break
            time.sleep(1)

        got = read_version()
        if got != TARGET or not client_files_ok():
            die(
                "Pin did not install the real client files. "
                f"Manifest {got or 'unknown'}, steamclient {file_md5(STEAM_DIR / 'steamrt64' / 'steamclient.so') or 'missing'}, "
                f"steam {file_md5(STEAM_DIR / 'steamrt64' / 'steam') or 'missing'}. Backup: {backup}"
            )
        write_steam_cfg()
        clear_sentinel()
        progress(100, f"Steam client pinned at {TARGET}")
        ok_done(f"pin_client.py Steam {TARGET}")
    except BaseException:
        if backed_up:
            restore_package_manifests(backup)
        if cfg_removed:
            write_steam_cfg()
        raise


def main() -> int:
    ok_init("pin_client.py")
    current = read_version()
    log(f"Installed steamrt64 client: {current or 'unknown'}")
    log(f"ValveOFF target: {TARGET}")
    if FORCE:
        log("Force pin requested. Reinstalling the pinned Steam client.")
    if current == TARGET and client_files_ok() and not FORCE:
        if not steam_running():
            clear_sentinel()
            write_steam_cfg()
        progress(100, "Already on the compatible client. Updates blocked.")
        ok_done("pin_client.py already on the compatible client")
        return 0
    if steam_running():
        die("Close Steam first, then run the pin again.")
    require_steamrt64()
    if current == TARGET and not client_files_ok():
        progress(1, "Manifest matches the pin, but Steam client files are wrong. Reinstalling the same pin.")
    stage()
    restore_steamrt64_launcher()
    apply()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

PY
}

run_pin() {
	local force="${1:-0}"
	local local_manifest="steam_client_steamdeck_stable_steamrt64"
	local root line pct text rc=0
	require_deck_client
	root="$(steam_root)"
	if [ ! -f "$root/package/steam_client_steamdeck_stable_steamrt64.manifest" ] \
		&& [ -f "$root/package/steam_client_steamrt64.manifest" ]; then
		local_manifest="steam_client_steamrt64"
	fi
	write_pin_py
	progress_start "Pinning Steam client to $VALVEOFF_STEAM_VERSION"
	set +e
	STEAM_DIR="$root" \
	VALVEOFF_STEAM_VERSION="$VALVEOFF_STEAM_VERSION" \
	VALVEOFF_STEAMTRACKING_SHA="$VALVEOFF_STEAMTRACKING_SHA" \
	VALVEOFF_STEAMCLIENT_MD5="$VALVEOFF_STEAMCLIENT_MD5" \
	VALVEOFF_STEAM_BIN_MD5="$VALVEOFF_STEAM_BIN_MD5" \
	VALVEOFF_LOCAL_MANIFEST="$local_manifest" \
	VALVEOFF_FORCE_PIN="$force" \
	PYTHONUNBUFFERED=1 \
	python3 "$CACHE_DIR/pin_client.py" | while IFS= read -r line; do
		printf '%s\n' "$line"
		case "$line" in
			PROGRESS\ *)
				pct="${line#PROGRESS }"
				pct="${pct%% *}"
				text="${line#PROGRESS "$pct" }"
				progress "$pct" "$text"
				;;
		esac
	done
	rc=${PIPESTATUS[0]}
	set -e
	progress_end
	[ "$rc" -eq 0 ] || return "$rc"
	restore_steamrt64_launcher || true
	client_files_ok || die "Steam client files still do not match pin $VALVEOFF_STEAM_VERSION."
}

client_matches_pin() {
	local current
	current="$(client_version)"
	[ "$current" = "$VALVEOFF_STEAM_VERSION" ] && client_files_ok
}

# Splash hang from 2026-12-23: pin and hashes already matched, login reached
# Success, CreateMainWindow ran, but GetDesiredSteamUIWindows never ran and
# Steam stayed on the 700x440 splash. After Force Steam Client Heal the same
# pin wrote GetDesiredSteamUIWindows and the desktop window opened.
steam_ui_log() {
	printf '%s\n' "$(steam_root)/logs/steamui_html.txt"
}

steam_ui_splash_stuck() {
	local log timeout
	steam_running || return 1
	log="$(steam_ui_log)"
	[ -f "$log" ] || return 1
	timeout="${VALVEOFF_UI_STUCK_TIMEOUT:-45}"
	python3 - "$log" "$timeout" << 'PY'
import datetime
import re
import sys
from pathlib import Path

log = Path(sys.argv[1])
timeout = int(sys.argv[2])
text = log.read_text(errors="replace")
idx = text.rfind("Client version:")
if idx < 0:
    raise SystemExit(1)
session = text[idx:]
if "GetDesiredSteamUIWindows" in session:
    raise SystemExit(1)
creates = list(re.finditer(r"\[(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2})\] CreateMainWindow:", session))
if not creates:
    raise SystemExit(1)
started = datetime.datetime.strptime(creates[-1].group(1), "%Y-%m-%d %H:%M:%S")
age = (datetime.datetime.now() - started).total_seconds()
raise SystemExit(0 if age >= timeout else 1)
PY
}

steam_ui_status() {
	if ! steam_running; then
		echo "SteamUICheck: Steam is not running"
		return 0
	fi
	if steam_ui_splash_stuck; then
		echo "SteamUICheck: splash hang — CreateMainWindow without GetDesiredSteamUIWindows"
		return 0
	fi
	if python3 - "$(steam_ui_log)" << 'PY'
from pathlib import Path
import sys
text = Path(sys.argv[1]).read_text(errors="replace") if Path(sys.argv[1]).is_file() else ""
idx = text.rfind("Client version:")
session = text[idx:] if idx >= 0 else ""
raise SystemExit(0 if "GetDesiredSteamUIWindows" in session else 1)
PY
	then
		echo "SteamUICheck: desktop UI ready"
		return 0
	fi
	echo "SteamUICheck: Steam is starting"
}

ensure_steam_cfg() {
	local root cfg
	client_matches_pin || return 0
	root="$(steam_root)"
	cfg="$root/steam.cfg"
	if [ -f "$cfg" ] && grep -q 'BootStrapperInhibitAll=enable' "$cfg" && grep -q 'BootStrapperForceSelfUpdate=disable' "$cfg"; then
		return 0
	fi
	printf 'BootStrapperInhibitAll=enable\nBootStrapperForceSelfUpdate=disable\n' > "$cfg"
	info "Restored $cfg so Steam stays on pin $VALVEOFF_STEAM_VERSION."
}

stop_steam_soft() {
	local waited=0
	if steam_running; then
		info "Closing Steam"
		steam -shutdown >/dev/null 2>&1 || true
		while steam_running && [ "$waited" -lt 15 ]; do
			sleep 1
			waited=$((waited + 1))
		done
	fi
	if steam_running; then
		info "Steam did not exit. Stopping leftover Steam processes."
		pkill -x steam >/dev/null 2>&1 || true
		pkill -x steamwebhelper >/dev/null 2>&1 || true
		sleep 2
	fi
	if steam_running; then
		return 1
	fi
	return 0
}

# Same steps as the working AppImage Force Steam Client Heal. Do not change
# that AppImage button. Watch and guard call this path when the splash hang
# is detected.
force_heal_client() {
	local root pin_rc=0
	root="$(steam_root)"
	info "Force Steam Client Heal for pin $VALVEOFF_STEAM_VERSION"
	stop_steam_soft || return 1
	info "Clearing cached Steam client packages for pin $VALVEOFF_STEAM_VERSION"
	rm -rf "$CACHE_DIR"/steam_client_steamdeck_stable_steamrt64-"$VALVEOFF_STEAM_VERSION" \
		"$CACHE_DIR"/steam_client_steamrt64-"$VALVEOFF_STEAM_VERSION" \
		"$CACHE_DIR"/pin_client.py
	rm -f "$root/package/"*.installed
	if [ ! -f "$root/steamrt64/steam" ] && [ -f "$root/steamrt64/steam.valveoff-heal" ]; then
		mv -f "$root/steamrt64/steam.valveoff-heal" "$root/steamrt64/steam"
	fi
	if [ ! -f "$root/steamrt64/steamclient.so" ] && [ -f "$root/steamrt64/steamclient.so.valveoff-heal" ]; then
		mv -f "$root/steamrt64/steamclient.so.valveoff-heal" "$root/steamrt64/steamclient.so"
	fi
	set +e
	(
		run_pin 1
	)
	pin_rc=$?
	set -e
	if [ "$pin_rc" -eq 0 ] || client_matches_pin; then
		ensure_steam_cfg
		return 0
	fi
	return 1
}

relaunch_steam_with_hammer() {
	if steam_running && hammer_maps_loaded && ! steam_ui_splash_stuck; then
		return 0
	fi
	if steam_running; then
		stop_steam_soft || return 1
	fi
	if [ -x "$PREFIX/bin/valveoff-steam-guard" ]; then
		nohup "$PREFIX/bin/valveoff-steam-guard" >/dev/null 2>&1 &
	else
		(
			launch_steam
		) >/dev/null 2>&1 &
	fi
}

auto_force_heal_if_splash_stuck() {
	local now last=0
	client_matches_pin || return 0
	steam_ui_splash_stuck || return 0
	now="$(date +%s)"
	[ -f "$CACHE_DIR/ui-heal-stamp" ] && last="$(cat "$CACHE_DIR/ui-heal-stamp" 2>/dev/null || echo 0)"
	if [ $((now - last)) -lt 600 ]; then
		info "Splash hang detected, but Force Steam Client Heal already ran in the last 10 minutes."
		return 0
	fi
	printf '%s\n' "$now" > "$CACHE_DIR/ui-heal-stamp"
	notify "ValveOFF Updater" "Steam stayed on the splash after pin ${VALVEOFF_STEAM_VERSION}. Running Force Steam Client Heal."
	log "splash hang detected: CreateMainWindow without GetDesiredSteamUIWindows"
	if force_heal_client; then
		notify "ValveOFF Updater" "Force Steam Client Heal finished. Restarting Steam."
		relaunch_steam_with_hammer || notify "ValveOFF Updater" "Force Steam Client Heal finished, but Steam did not restart."
		return 0
	fi
	notify "ValveOFF Updater" "Force Steam Client Heal failed after the splash hang."
	return 1
}

schedule_ui_heal_check() {
	(
		sleep 50
		auto_force_heal_if_splash_stuck || true
	) >/dev/null 2>&1 &
}

auto_pin_client() {
	local current
	restore_steamrt64_launcher || true
	current="$(client_version)"
	if client_matches_pin; then
		info "Steam client already matches pin $VALVEOFF_STEAM_VERSION."
		ensure_steam_cfg
		return 0
	fi
	# Steam start, shutdown, and pin apply can hide the live exe for a moment.
	# Recheck before closing a client that is already on the pin.
	sleep 2
	current="$(client_version)"
	if client_matches_pin; then
		info "Steam client already matches pin $VALVEOFF_STEAM_VERSION."
		ensure_steam_cfg
		return 0
	fi
	info "Steam client is ${current:-unknown}. Restoring pin $VALVEOFF_STEAM_VERSION automatically."
	notify "ValveOFF Updater" "Steam ${current:-unknown} does not match pin ${VALVEOFF_STEAM_VERSION}. Restoring the pin."
	stop_steam || true
	run_pin 1
	restore_steamrt64_launcher || true
	client_matches_pin
}

install_payload_files() {
	local hammer_dir="$HOME/.local/share/Hammer"
	local config_dir="$HOME/.config/hammersteam"
	mkdir -p "$hammer_dir" "$config_dir"
	progress_start "Downloading ValveOFF"
	progress 1 "Downloading ValveOFF"
	download_with_progress "$VALVEOFF_PAYLOAD_BASE/bin/hammersteam.so" "$hammer_dir/hammersteam.so" "hammersteam.so" 1 55 || return 1
	download_with_progress "$VALVEOFF_PAYLOAD_BASE/bin/library-inject.so" "$hammer_dir/library-inject.so" "library-inject.so" 56 30 || return 1
	download_with_progress "$VALVEOFF_PAYLOAD_BASE/config/config.yaml" "$config_dir/config.yaml" "config.yaml" 86 12 || return 1
	chmod 0755 "$hammer_dir/hammersteam.so" "$hammer_dir/library-inject.so"
	chmod 0644 "$config_dir/config.yaml"
	if ! payload_files_ok; then
		progress_end
		return 1
	fi
	printf '%s\n' "$VALVEOFF_UPDATE_REV" > "$STAMP"
	progress 100 "ValveOFF download complete"
	progress_end
}

install_valveoff() {
	install_payload_files || die "ValveOFF download failed. hammersteam.so, library-inject.so, or config.yaml is missing or corrupt."
	ensure_unlocks
}

ensure_payload() {
	if payload_files_ok; then
		info "PayloadCheck: hammersteam.so, library-inject.so, and config.yaml match the pin"
		return 0
	fi
	info "Payload missing or hash mismatch. Downloading ValveOFF again."
	install_payload_files
}

updater_client_ok() {
	[ -x "$PREFIX/bin/valveoff-watch" ] || return 1
	[ -x "$PREFIX/bin/valveoff-steam-guard" ] || return 1
	[ -x "$PREFIX/bin/valveoff-updater" ] || return 1
	[ -f "$HOME/.config/systemd/user/valveoff-watch.service" ] || return 1
	[ -f "$HOME/.config/autostart/valveoff-watch.desktop" ] || return 1
	systemctl --user is-enabled valveoff-watch.service >/dev/null 2>&1 || return 1
	return 0
}

ensure_updater_client() {
	install_icon || true
	if updater_client_ok; then
		systemctl --user enable --now valveoff-watch.service >/dev/null 2>&1 || true
		return 0
	fi
	info "ValveOFF Updater service is missing. Restoring it."
	install_client
}

# Same Game Mode unlock as the ValveOFF button "INSTALL GAMEMODE UNLOCK (bazzite)".
# Bazzite has no steam-jupiter. /usr/local/bin is writable and sits ahead of
# /usr/bin, so Game Mode `steam` launches go through this wrapper.
BAZZITE_STEAM_WRAPPER="/usr/local/bin/steam"
BAZZITE_STEAM_BAK="/usr/local/bin/steam.valveoff.bak"
BAZZITE_MARKER="# >>> valveoff-bazzite-wrapper >>>"

bazzite_host() {
	case "$(host_kind)" in
		bazzite|bazzite-deck) return 0 ;;
	esac
	return 1
}

run_root() {
	if [ "$(id -u)" -eq 0 ]; then
		"$@"
		return
	fi
	# curl | bash leaves stdin as the script, so sudo needs the terminal.
	if have_display && command -v pkexec >/dev/null 2>&1; then
		if pkexec "$@"; then
			return 0
		fi
	fi
	if [ -r /dev/tty ]; then
		sudo "$@" </dev/tty
	else
		sudo "$@"
	fi
}

bazzite_gamemode_install() {
	local tmp
	bazzite_host || return 0
	if [ ! -x /usr/bin/steam ]; then
		info "Bazzite Game Mode wrapper skipped. /usr/bin/steam was not found."
		return 0
	fi
	if [ -f "$BAZZITE_STEAM_WRAPPER" ] \
		&& grep -q "$BAZZITE_MARKER" "$BAZZITE_STEAM_WRAPPER" 2>/dev/null \
		&& grep -q 'valveoff-steam-guard' "$BAZZITE_STEAM_WRAPPER" 2>/dev/null; then
		info "Bazzite Game Mode wrapper already in place at $BAZZITE_STEAM_WRAPPER"
		return 0
	fi
	info "Installing Bazzite Game Mode unlock at $BAZZITE_STEAM_WRAPPER"
	tmp="$(mktemp)"
	cat > "$tmp" << EOF
#!/usr/bin/env bash
$BAZZITE_MARKER
# ValveOFF Updater Game Mode wrapper for Bazzite.
# Same role as ValveOFF INSTALL GAMEMODE UNLOCK (bazzite):
# /usr/local/bin/steam is ahead of /usr/bin, so Game Mode loads this shim.
# The guard checks the public pin and loads hammersteam.so only on a match.
GUARD="\$HOME/.local/share/ValveOFF-Updater/bin/valveoff-steam-guard"
if [ -x "\$GUARD" ]; then
	exec "\$GUARD" "\$@"
fi
exec /usr/bin/steam "\$@"
# <<< valveoff-bazzite-wrapper <<<
EOF
	chmod 0755 "$tmp"
	if [ -f "$BAZZITE_STEAM_WRAPPER" ] && ! grep -q "$BAZZITE_MARKER" "$BAZZITE_STEAM_WRAPPER" 2>/dev/null; then
		if ! run_root cp -a "$BAZZITE_STEAM_WRAPPER" "$BAZZITE_STEAM_BAK"; then
			info "Bazzite Game Mode unlock skipped. sudo was missing or the password was wrong. Desktop Mode still works."
			rm -f "$tmp"
			return 0
		fi
	fi
	if ! run_root mkdir -p /usr/local/bin || ! run_root install -m 0755 "$tmp" "$BAZZITE_STEAM_WRAPPER"; then
		info "Bazzite Game Mode unlock skipped. sudo was missing or the password was wrong. Desktop Mode still works."
		rm -f "$tmp"
		return 0
	fi
	rm -f "$tmp"
	info "Bazzite Game Mode wrapper installed: $BAZZITE_STEAM_WRAPPER"
}

bazzite_gamemode_uninstall() {
	bazzite_host || return 0
	if [ -f "$BAZZITE_STEAM_WRAPPER" ] && grep -q "$BAZZITE_MARKER" "$BAZZITE_STEAM_WRAPPER" 2>/dev/null; then
		if [ -f "$BAZZITE_STEAM_BAK" ]; then
			run_root install -m 0755 "$BAZZITE_STEAM_BAK" "$BAZZITE_STEAM_WRAPPER"
			run_root rm -f "$BAZZITE_STEAM_BAK"
		else
			run_root rm -f "$BAZZITE_STEAM_WRAPPER"
		fi
		info "Removed Bazzite Game Mode wrapper."
	fi
}

payload_needs_update() {
	local installed=""
	payload_files_ok || return 0
	[ -f "$STAMP" ] && installed="$(cat "$STAMP")"
	[ -n "$installed" ] && [ "$installed" != "$VALVEOFF_UPDATE_REV" ]
}

hook_desktop() {
	local guard_path="$PREFIX/bin/valveoff-steam-guard"
	[ -x "$guard_path" ] || return 0
	python3 - "$guard_path" "$PREFIX/steam-launch" << 'PY'
import sys
from pathlib import Path
guard = sys.argv[1]
launch_file = Path(sys.argv[2])
home = Path.home()
candidates = [
    home / ".local/share/applications/steam.desktop",
    home / ".local/share/applications/com.valvesoftware.Steam.desktop",
    Path("/usr/share/applications/steam.desktop"),
    Path("/usr/share/applications/com.valvesoftware.Steam.desktop"),
    Path("/usr/share/applications/bazzite-steam.desktop"),
    Path("/var/lib/flatpak/exports/share/applications/com.valvesoftware.Steam.desktop"),
    home / ".local/share/flatpak/exports/share/applications/com.valvesoftware.Steam.desktop",
]
user_desktop = home / ".local/share/applications/steam.desktop"
source = next((path for path in candidates if path.is_file()), None)
if source is None:
    raise SystemExit(0)
if source != user_desktop:
    user_desktop.parent.mkdir(parents=True, exist_ok=True)
    user_desktop.write_text(source.read_text(errors="ignore"))
backup = Path(str(user_desktop) + ".valveoff-backup")
if not backup.exists():
    backup.write_text(user_desktop.read_text())

def original_launch(text: str) -> str:
    for line in text.splitlines():
        if not line.startswith("Exec=") or "valveoff-steam-guard" in line:
            continue
        parts = line[5:].split()
        cmd = []
        for part in parts:
            if part.startswith("steam://") or part in ("%U", "%u", "%f", "%F"):
                break
            cmd.append(part)
        if cmd:
            return " ".join(cmd)
    if Path("/usr/bin/bazzite-steam").is_file():
        return "/usr/bin/bazzite-steam"
    return "/usr/bin/steam"

launch_file.write_text(original_launch(backup.read_text()) + "\n")
launch_file.chmod(0o755)

def hook(path: Path) -> None:
    text = path.read_text()
    if "valveoff-steam-guard" in text and all(
        (not line.startswith("Exec=")) or "valveoff-steam-guard" in line or "steam" not in line.lower()
        for line in text.splitlines()
    ):
        return
    out = []
    for line in text.splitlines():
        low = line.lower()
        if line.startswith("Exec=") and "valveoff-steam-guard" not in line and ("steam" in low or "bazzite-steam" in low):
            kept = [p for p in line.split()[1:] if p.startswith("steam://") or p in ("%U", "%u")]
            line = "Exec=" + guard + ((" " + " ".join(kept)) if kept else "")
        out.append(line)
    path.write_text("\n".join(out) + "\n")
    print("hooked", path)

hook(user_desktop)
for extra in (
    home / ".local/share/applications/com.valvesoftware.Steam.desktop",
    home / ".local/share/applications/bazzite-steam.desktop",
):
    if extra.is_file() and extra != user_desktop:
        extra_backup = Path(str(extra) + ".valveoff-backup")
        if not extra_backup.exists():
            extra_backup.write_text(extra.read_text())
        hook(extra)
PY
}

STEAMOS_GAMEMODE_WRAPPER="$HOME/devkit-game/devkit-steam"

steamos_user_gamemode_ok() {
	[ -x "$STEAMOS_GAMEMODE_WRAPPER" ] || return 1
	grep -q '# >>> valveoff-steamos-gamemode >>>' "$STEAMOS_GAMEMODE_WRAPPER" 2>/dev/null
}

steamos_jupiter_gamemode_ok() {
	[ -f /usr/bin/steam-jupiter ] || return 1
	grep -q '# >>> hammer-ld-audit >>>' /usr/bin/steam-jupiter 2>/dev/null
}

steamos_gamemode_ok() {
	[ "$(host_kind)" = "steamos" ] || return 0
	steamos_user_gamemode_ok && return 0
	steamos_jupiter_gamemode_ok
}

steamos_user_gamemode_install() {
	local guard_path="$PREFIX/bin/valveoff-steam-guard"
	[ "$(host_kind)" = "steamos" ] || return 0
	[ -x "$guard_path" ] || return 0
	if [ -e "$STEAMOS_GAMEMODE_WRAPPER" ] && ! steamos_user_gamemode_ok; then
		info "SteamOS Game Mode user wrapper skipped. $STEAMOS_GAMEMODE_WRAPPER already exists."
		return 0
	fi
	mkdir -p "$HOME/devkit-game"
	cat > "$STEAMOS_GAMEMODE_WRAPPER" << EOF
#!/usr/bin/env bash
# >>> valveoff-steamos-gamemode >>>
# SteamOS Game Mode starts this file before steam-jupiter.
# The desktop guard still decides whether hammersteam.so loads.
set -euo pipefail
GUARD="$guard_path"
if [ -x "\$GUARD" ]; then
	exec "\$GUARD" "\$@"
fi
exec /usr/bin/steam-jupiter "\$@"
EOF
	chmod +x "$STEAMOS_GAMEMODE_WRAPPER"
}

steamos_user_gamemode_uninstall() {
	if steamos_user_gamemode_ok; then
		rm -f "$STEAMOS_GAMEMODE_WRAPPER"
		rmdir "$HOME/devkit-game" 2>/dev/null || true
	fi
}

steamos_gamemode_install() {
	local tmp helper
	[ "$(host_kind)" = "steamos" ] || return 0
	[ -f /usr/bin/steam-jupiter ] || return 0
	if steamos_jupiter_gamemode_ok; then
		info "SteamOS Game Mode unlock already in place"
		return 0
	fi
	info "Restoring SteamOS Game Mode LD_AUDIT in /usr/bin/steam-jupiter"
	tmp="$(mktemp)"
	python3 - "$tmp" << 'PY'
from pathlib import Path
import sys
src = Path("/usr/bin/steam-jupiter").read_text(errors="ignore").splitlines()
out = []
inserted = False
audit = "$HOME/.local/share/Hammer/library-inject.so:$HOME/.local/share/Hammer/hammersteam.so"
for line in src:
    if (not inserted) and line.strip().startswith("exec /usr/lib/steam/steam") and "-steamdeck" in line:
        out.append("# >>> hammer-ld-audit >>>")
        out.append(f'LD_AUDIT="{audit}"')
        out.append(f'export LD_AUDIT="{audit}"')
        out.append("# <<< hammer-ld-audit <<<")
        inserted = True
    out.append(line)
if not inserted:
    raise SystemExit("steam-jupiter exec line not found")
Path(sys.argv[1]).write_text("\n".join(out) + "\n")
PY
	helper="$(mktemp)"
	cat > "$helper" << EOF
#!/usr/bin/env bash
set -euo pipefail
relock=0
if command -v steamos-readonly >/dev/null 2>&1; then
	if ! touch /usr/bin/.valveoff-write-test 2>/dev/null; then
		steamos-readonly disable
		relock=1
	else
		rm -f /usr/bin/.valveoff-write-test
	fi
fi
if [ ! -f /usr/bin/steam-jupiter.hammer.bak ]; then
	cp -a /usr/bin/steam-jupiter /usr/bin/steam-jupiter.hammer.bak
fi
install -m 0755 "$tmp" /usr/bin/steam-jupiter
if [ "\$relock" = "1" ]; then
	steamos-readonly enable || true
fi
EOF
	chmod 0755 "$helper"
	if run_root bash "$helper"; then
		info "SteamOS Game Mode unlock restored"
	elif steamos_user_gamemode_ok; then
		info "SteamOS steam-jupiter unlock skipped. Game Mode still uses the user wrapper."
	else
		info "SteamOS Game Mode unlock skipped. sudo was missing or the password was wrong. Desktop Mode still works."
		notify "ValveOFF Updater" "Game Mode unlock skipped. Desktop Mode still works. LD_AUDIT will not load in Game Mode."
	fi
	rm -f "$tmp" "$helper"
}

ensure_unlocks() {
	hook_desktop || true
	if [ -x "$PREFIX/bin/valveoff-watch" ]; then
		systemctl --user enable --now valveoff-watch.service >/dev/null 2>&1 || true
	fi
	if [ "$(host_kind)" = "steamos" ]; then
		steamos_user_gamemode_install || true
		if ! steamos_user_gamemode_ok && ! steamos_jupiter_gamemode_ok; then
			local stamp="$CACHE_DIR/gamemode-restore-attempt"
			local now then_
			now="$(date +%s)"
			then_=0
			[ -f "$stamp" ] && then_="$(cat "$stamp" 2>/dev/null || echo 0)"
			if [ $((now - then_)) -ge 1800 ]; then
				printf '%s\n' "$now" > "$stamp"
				steamos_gamemode_install || true
			fi
		fi
	else
		steamos_gamemode_install || true
	fi
	bazzite_gamemode_install || true
}

hammer_maps_loaded() {
	local pid
	for pid in $(pgrep -x steam || true); do
		if grep -q 'hammersteam.so' "/proc/$pid/maps" 2>/dev/null; then
			return 0
		fi
	done
	return 1
}

show_load_error() {
	local body="$1"
	local log_text=""
	if [ -f "$HOME/.Hammer.log" ]; then
		log_text="$(tail -n 80 "$HOME/.Hammer.log")"
	else
		log_text="~/.Hammer.log was not created."
	fi
	notify "ValveOFF Updater" "$body"
	printf '%s\n' "$body"
	printf '%s\n' "$log_text"
	if have_display && command -v zenity >/dev/null 2>&1; then
		printf '%s\n\n%s\n' "$body" "$log_text" | zenity --text-info --title="ValveOFF load error" --width=720 --height=480 || true
	elif have_display && command -v kdialog >/dev/null 2>&1; then
		kdialog --title "ValveOFF load error" --textbox <(printf '%s\n\n%s\n' "$body" "$log_text") 720 480 || true
	fi
}

check_hammer_load() {
	local waited=0
	# Give the client time to write ~/.Hammer.log after start.
	while [ "$waited" -lt 20 ]; do
		if hammer_maps_loaded && grep -q 'Successfully Loaded' "$HOME/.Hammer.log" 2>/dev/null; then
			if grep -q 'CUser::CheckAppOwnership: detour skipped' "$HOME/.Hammer.log" 2>/dev/null; then
				show_load_error "hammersteam.so loaded, but CheckAppOwnership did not hook. Installed games can stay on PURCHASE. See ~/.Hammer.log."
				return 1
			fi
			notify "ValveOFF Updater" "hammersteam.so loaded successfully."
			return 0
		fi
		sleep 1
		waited=$((waited + 1))
	done
	if ! steam_running; then
		show_load_error "Steam exited before the hammersteam.so load check finished."
		return 1
	fi
	show_load_error "hammersteam.so did not load. Desktop Mode unlock or the Steam pin may be broken."
	return 1
}

schedule_hammer_check() {
	(
		sleep 2
		check_hammer_load || true
	) >/dev/null 2>&1 &
}

refresh_self() {
	local tmp
	tmp="$(mktemp "$CACHE_DIR/valveOFFupdate.XXXXXX")"
	if curl -fsSL --max-time 20 "$VALVEOFF_PUBLIC_URL" -o "$tmp" \
		&& grep -q '^# VALVEOFF_UPDATE_SH=1$' "$tmp" \
		&& grep -q '^VALVEOFF_STEAM_VERSION=' "$tmp"; then
		keep_newer_cache "$tmp"
		return 0
	fi
	rm -f "$tmp"
	return 1
}

# If a newer public script was downloaded, continue in that script.
# Never reload an older cached script over the running rev.
reload_if_newer() {
	local cmd="$1"
	local cache_rev
	shift || true
	if [ "${VALVEOFF_RELOADED:-0}" = "1" ]; then
		return 0
	fi
	[ -f "$CACHE_SH" ] || return 0
	cache_rev="$(script_rev_file "$CACHE_SH")"
	if rev_newer "$cache_rev" "$VALVEOFF_UPDATE_REV"; then
		export VALVEOFF_RELOADED=1
		export VALVEOFF_SCRIPT_SNAPSHOT=0
		exec bash "$CACHE_SH" "$cmd" "$@"
	fi
	if [ "$cache_rev" = "$VALVEOFF_UPDATE_REV" ] && ! cmp -s "$CACHE_SH" "$0"; then
		export VALVEOFF_RELOADED=1
		export VALVEOFF_SCRIPT_SNAPSHOT=0
		exec bash "$CACHE_SH" "$cmd" "$@"
	fi
}

pin_if_needed() {
	local current
	current="$(client_version)"
	require_deck_client
	info "Host: $(host_kind)"
	info "Steam Beta Branch: $VALVEOFF_STEAM_BRANCH"
	info "Steam Version: ${current:-unknown}"
	info "ValveOFF pin from valveOFFupdate.sh: $VALVEOFF_STEAM_VERSION"
	if client_matches_pin; then
		if steam_running; then
			info "Steam client files already match pin $VALVEOFF_STEAM_VERSION."
			return 0
		fi
		run_pin
		return 0
	fi
	auto_pin_client || die "Pin failed. Client is $(client_version)."
}

status() {
	local current
	current="$(client_version)"
	echo "Host: $(host_kind)"
	echo "Steam Beta Branch: $VALVEOFF_STEAM_BRANCH"
	echo "Steam Version: ${current:-unknown}"
	echo "ValveOFF pin: $VALVEOFF_STEAM_VERSION"
	echo "ValveOFF update rev: $VALVEOFF_UPDATE_REV"
	if client_matches_pin; then
		echo "ClientCompatCheck: compatible"
	elif [ "$current" = "$VALVEOFF_STEAM_VERSION" ]; then
		echo "ClientCompatCheck: manifest matches pin, but Steam client files or steam.sh are not the pinned steamrt64 build"
	else
		echo "ClientCompatCheck: incompatible — hammersteam.so stays unloaded"
	fi
	if steamrt64_launcher_ok; then
		echo "SteamLauncher: SteamRT3 steam.sh"
	else
		echo "SteamLauncher: ubuntu12 steam.sh fallback"
	fi
	if payload_files_ok; then
		echo "PayloadCheck: hammersteam.so, library-inject.so, and config.yaml match sojorepo"
	else
		echo "PayloadCheck: missing or hash mismatch"
	fi
	if [ "$(host_kind)" = "steamos" ]; then
		if steamos_user_gamemode_ok; then
			echo "GameModeUnlock: SteamOS Game Mode starts valveoff-steam-guard"
		elif steamos_jupiter_gamemode_ok; then
			echo "GameModeUnlock: steam-jupiter LD_AUDIT present"
		else
			echo "GameModeUnlock: steam-jupiter LD_AUDIT missing"
		fi
	fi
	if grep -q 'valveoff-steam-guard' "$HOME/.local/share/applications/steam.desktop" 2>/dev/null; then
		echo "DesktopUnlock: steam.desktop starts valveoff-steam-guard"
	else
		echo "DesktopUnlock: steam.desktop is not hooked"
	fi
	if hammer_maps_loaded; then
		echo "HammerLoad: hammersteam.so is mapped in a running Steam process"
	elif steam_running; then
		echo "HammerLoad: Steam is running, but hammersteam.so is not mapped"
	else
		echo "HammerLoad: Steam is not running"
	fi
	steam_ui_status
}

check_on_start() {
	local current net="offline"
	current="$(client_version)"
	if online; then
		net="online"
		refresh_self || true
	fi
	printf '%s\n' "$(date +%s)" > "$START_STAMP"
	if [ "$net" = "online" ]; then
		notify "ValveOFF Updater" "Online. Steam ${current:-unknown}. Pin ${VALVEOFF_STEAM_VERSION}."
	else
		notify "ValveOFF Updater" "Offline. Using cached pin ${VALVEOFF_STEAM_VERSION}. Steam ${current:-unknown}."
	fi
	if client_matches_pin; then
		notify "ValveOFF Updater" "Steam ${current} matches pin ${VALVEOFF_STEAM_VERSION}."
	elif ! steamrt64_launcher_ok; then
		notify "ValveOFF Updater" "Steam is on the ubuntu12 fallback ${current:-unknown}. Restoring steamrt64 pin ${VALVEOFF_STEAM_VERSION}."
	elif [ "$current" = "$VALVEOFF_STEAM_VERSION" ]; then
		notify "ValveOFF Updater" "Steam manifest is ${current}, but the client files are not the pinned build."
	else
		notify "ValveOFF Updater" "Steam ${current:-unknown} does not match pin ${VALVEOFF_STEAM_VERSION}. Restoring the pin."
	fi
}

guard() {
	check_on_start
	reload_if_newer guard "$@"
	ensure_updater_client
	ensure_unlocks
	if ! client_matches_pin; then
		auto_pin_client || notify "ValveOFF Updater" "Steam self-heal failed."
	fi
	if client_matches_pin; then
		ensure_steam_cfg
		if online && payload_needs_update; then
			if ! payload_files_ok; then
				notify "ValveOFF Updater" "ValveOFF payload is missing, corrupt, or out of date."
			fi
			ensure_payload || notify "ValveOFF Updater" "ValveOFF download failed."
		fi
		unset VALVEOFF_SKIP_HAMMER || true
		schedule_hammer_check
		schedule_ui_heal_check
		launch_steam "$@"
		return 0
	fi
	export VALVEOFF_SKIP_HAMMER=1
	unset LD_AUDIT || true
	launch_steam "$@"
}

watch() {
	local last="" pid ticks=0
	export VALVEOFF_IN_WATCH=1
	notify "ValveOFF Updater" "Watching Steam starts."
	ensure_updater_client
	ensure_unlocks
	if ! client_matches_pin; then
		auto_pin_client || notify "ValveOFF Updater" "Steam self-heal failed."
	fi
	ensure_steam_cfg
	auto_force_heal_if_splash_stuck || true
	while true; do
		pid="$(pgrep -n -x steam || true)"
		ticks=$((ticks + 1))
		# SteamOS updates wipe LD_AUDIT and can drop the updater service.
		if [ $((ticks % 8)) -eq 0 ]; then
			ensure_updater_client
			ensure_unlocks
			ensure_steam_cfg
			if ! client_matches_pin; then
				now="$(date +%s)"
				last_pin=0
				[ -f "$CACHE_DIR/pin-retry" ] && last_pin="$(cat "$CACHE_DIR/pin-retry" 2>/dev/null || echo 0)"
				if [ $((now - last_pin)) -ge 60 ]; then
					printf '%s\n' "$now" > "$CACHE_DIR/pin-retry"
					auto_pin_client || notify "ValveOFF Updater" "Steam self-heal failed."
				fi
			else
				auto_force_heal_if_splash_stuck || true
			fi
		fi
		if ! payload_files_ok; then
			now="$(date +%s)"
			last_try=0
			[ -f "$CACHE_DIR/payload-retry" ] && last_try="$(cat "$CACHE_DIR/payload-retry" 2>/dev/null || echo 0)"
			if [ $((now - last_try)) -ge 15 ]; then
				printf '%s\n' "$now" > "$CACHE_DIR/payload-retry"
				if online; then
					ensure_payload || notify "ValveOFF Updater" "ValveOFF download failed."
				else
					notify "ValveOFF Updater" "hammersteam.so, library-inject.so, or config.yaml is missing or corrupt."
				fi
			fi
		fi
		if [ -n "$pid" ] && [ "$pid" != "$last" ]; then
			last="$pid"
			# Desktop guard already checked this launch.
			if [ -f "$START_STAMP" ]; then
				now="$(date +%s)"
				then_="$(cat "$START_STAMP" 2>/dev/null || echo 0)"
				if [ $((now - then_)) -lt 45 ]; then
					if ! client_matches_pin; then
						auto_pin_client || notify "ValveOFF Updater" "Steam self-heal failed."
					fi
					check_hammer_load || true
					sleep 5
					continue
				fi
			fi
			if online; then
				refresh_self || true
				reload_if_newer watch
			fi
			check_on_start
			if ! client_matches_pin; then
				auto_pin_client || notify "ValveOFF Updater" "Steam self-heal failed."
			else
				ensure_steam_cfg
				schedule_ui_heal_check
			fi
			check_hammer_load || true
		fi
		if [ -z "$pid" ]; then
			last=""
		fi
		sleep 4
	done
}

install_client() {
	local guard_path="$PREFIX/bin/valveoff-steam-guard"
	local watch_path="$PREFIX/bin/valveoff-watch"
	local updater_path="$PREFIX/bin/valveoff-updater"
	mkdir -p "$PREFIX/bin" "$HOME/.local/share/applications" \
		"$HOME/.local/share/icons/hicolor/256x256/apps" \
		"$HOME/.local/share/icons/hicolor/48x48/apps" \
		"$HOME/.config/autostart" "$HOME/.config/systemd/user" "$CACHE_DIR"
	install_icon || true

	# Thin client: only the public URL is local. Pin and update logic stay in valveOFFupdate.sh.
	# Keep the newer cached script if GitHub raw still serves an older rev.
	local fetch_keep
	fetch_keep="$(cat << 'KEEP'
rev_of() {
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
keep_download() {
	local incoming="$1" cache="$2" incoming_rev cache_rev
	[ -f "$incoming" ] || return 1
	grep -q '^# VALVEOFF_UPDATE_SH=1$' "$incoming" || return 1
	incoming_rev="$(rev_of "$incoming")"
	if [ -f "$cache" ] && grep -q '^# VALVEOFF_UPDATE_SH=1$' "$cache"; then
		cache_rev="$(rev_of "$cache")"
		if rev_newer "$cache_rev" "$incoming_rev"; then
			rm -f "$incoming"
			return 0
		fi
	fi
	mv -f "$incoming" "$cache"
	chmod +x "$cache"
}
KEEP
)"

	cat > "$guard_path" << EOF
#!/usr/bin/env bash
set -euo pipefail
URL="$VALVEOFF_PUBLIC_URL"
CACHE="$CACHE_SH"
mkdir -p "$CACHE_DIR"
$fetch_keep
tmp="\$(mktemp "$CACHE_DIR/fetch.XXXXXX")"
if curl -fsSL --max-time 20 "\$URL" -o "\$tmp" && grep -q '^# VALVEOFF_UPDATE_SH=1\$' "\$tmp"; then
	keep_download "\$tmp" "\$CACHE"
else
	rm -f "\$tmp"
fi
if [ ! -f "\$CACHE" ]; then
	echo "ValveOFF update script is unavailable." >&2
	exec /usr/bin/steam "\$@"
fi
exec bash "\$CACHE" guard "\$@"
EOF

	cat > "$watch_path" << EOF
#!/usr/bin/env bash
set -euo pipefail
URL="$VALVEOFF_PUBLIC_URL"
CACHE="$CACHE_SH"
mkdir -p "$CACHE_DIR"
$fetch_keep
tmp="\$(mktemp "$CACHE_DIR/fetch.XXXXXX")"
if curl -fsSL --max-time 20 "\$URL" -o "\$tmp" && grep -q '^# VALVEOFF_UPDATE_SH=1\$' "\$tmp"; then
	keep_download "\$tmp" "\$CACHE"
else
	rm -f "\$tmp"
fi
[ -f "\$CACHE" ] || exit 0
exec bash "\$CACHE" watch
EOF

	cat > "$updater_path" << EOF
#!/usr/bin/env bash
set -euo pipefail
URL="$VALVEOFF_PUBLIC_URL"
CACHE="$CACHE_SH"
mkdir -p "$CACHE_DIR"
$fetch_keep
tmp="\$(mktemp "$CACHE_DIR/fetch.XXXXXX")"
if curl -fsSL --max-time 20 "\$URL" -o "\$tmp" && grep -q '^# VALVEOFF_UPDATE_SH=1\$' "\$tmp"; then
	keep_download "\$tmp" "\$CACHE"
else
	rm -f "\$tmp"
fi
[ -f "\$CACHE" ] || { echo "ValveOFF update script is unavailable." >&2; exit 1; }
exec bash "\$CACHE" "\${1:-update}"
EOF
	chmod +x "$guard_path" "$watch_path" "$updater_path"

	if [ -f "$0" ] && grep -q '^# VALVEOFF_UPDATE_SH=1$' "$0"; then
		local running_copy
		running_copy="$(mktemp "$CACHE_DIR/valveOFFupdate.XXXXXX")"
		cp -f "$0" "$running_copy"
		keep_newer_cache "$running_copy"
		rm -f "$running_copy"
	fi

	cat > "$HOME/.local/share/applications/valveoff-updater.desktop" << EOF
[Desktop Entry]
Version=1.0
Name=ValveOFF Updater
Comment=Checks the Steam pin from the public valveOFFupdate.sh
Exec=$updater_path
Terminal=true
Icon=valveoff-updater
Type=Application
Categories=Utility;
EOF

	cat > "$HOME/.config/autostart/valveoff-watch.desktop" << EOF
[Desktop Entry]
Type=Application
Name=ValveOFF Updater
Comment=Notify and check the ValveOFF pin when Steam starts
Exec=$watch_path
X-GNOME-Autostart-enabled=true
X-KDE-autostart-after=panel
EOF

	cat > "$HOME/.config/systemd/user/valveoff-watch.service" << EOF
[Unit]
Description=ValveOFF Updater Steam start check
After=graphical-session.target

[Service]
ExecStart=$watch_path
Restart=on-failure

[Install]
WantedBy=default.target
EOF
	systemctl --user daemon-reload >/dev/null 2>&1 || true
	systemctl --user enable valveoff-watch.service >/dev/null 2>&1 || true
	# Install / Update must restart the watcher so the new script is the one running.
	# Do not restart from inside the watch loop; that would kill the current check.
	if [ "${VALVEOFF_IN_WATCH:-0}" = "1" ]; then
		systemctl --user enable --now valveoff-watch.service >/dev/null 2>&1 || true
	else
		systemctl --user restart valveoff-watch.service >/dev/null 2>&1 \
			|| systemctl --user enable --now valveoff-watch.service >/dev/null 2>&1 || true
	fi

	python3 - "$guard_path" "$PREFIX/steam-launch" << 'PY'
import sys
from pathlib import Path
guard = sys.argv[1]
launch_file = Path(sys.argv[2])
home = Path.home()
candidates = [
    home / ".local/share/applications/steam.desktop",
    home / ".local/share/applications/com.valvesoftware.Steam.desktop",
    Path("/usr/share/applications/steam.desktop"),
    Path("/usr/share/applications/com.valvesoftware.Steam.desktop"),
    Path("/usr/share/applications/bazzite-steam.desktop"),
    Path("/var/lib/flatpak/exports/share/applications/com.valvesoftware.Steam.desktop"),
    home / ".local/share/flatpak/exports/share/applications/com.valvesoftware.Steam.desktop",
]
user_desktop = home / ".local/share/applications/steam.desktop"
source = next((path for path in candidates if path.is_file()), None)
if source is None:
    raise SystemExit(0)
if source != user_desktop:
    user_desktop.parent.mkdir(parents=True, exist_ok=True)
    user_desktop.write_text(source.read_text(errors="ignore"))
backup = Path(str(user_desktop) + ".valveoff-backup")
if not backup.exists():
    backup.write_text(user_desktop.read_text())

def original_launch(text: str) -> str:
    for line in text.splitlines():
        if not line.startswith("Exec=") or "valveoff-steam-guard" in line:
            continue
        parts = line[5:].split()
        cmd = []
        for part in parts:
            if part.startswith("steam://") or part in ("%U", "%u", "%f", "%F"):
                break
            cmd.append(part)
        if cmd:
            return " ".join(cmd)
    if Path("/usr/bin/bazzite-steam").is_file():
        return "/usr/bin/bazzite-steam"
    return "/usr/bin/steam"

launch_file.write_text(original_launch(backup.read_text()) + "\n")
launch_file.chmod(0o755)

def hook(path: Path) -> None:
    out = []
    for line in path.read_text().splitlines():
        low = line.lower()
        if line.startswith("Exec=") and "valveoff-steam-guard" not in line and ("steam" in low or "bazzite-steam" in low):
            kept = [p for p in line.split()[1:] if p.startswith("steam://") or p in ("%U", "%u")]
            line = "Exec=" + guard + ((" " + " ".join(kept)) if kept else "")
        out.append(line)
    path.write_text("\n".join(out) + "\n")
    print("hooked", path)

hook(user_desktop)
for extra in (
    home / ".local/share/applications/com.valvesoftware.Steam.desktop",
    home / ".local/share/applications/bazzite-steam.desktop",
):
    if extra.is_file() and extra != user_desktop:
        extra_backup = Path(str(extra) + ".valveoff-backup")
        if not extra_backup.exists():
            extra_backup.write_text(extra.read_text())
        hook(extra)
PY

	update-desktop-database "$HOME/.local/share/applications" >/dev/null 2>&1 || true
	info "Installed thin ValveOFF client to $PREFIX"
	info "Host: $(host_kind)"
	info "Pin and updates come from $VALVEOFF_PUBLIC_URL"
	ensure_unlocks
}

uninstall_client() {
	local desktop="$HOME/.local/share/applications/steam.desktop"
	local extra
	for extra in "$desktop" \
		"$HOME/.local/share/applications/com.valvesoftware.Steam.desktop" \
		"$HOME/.local/share/applications/bazzite-steam.desktop"
	do
		if [ -f "$extra.valveoff-backup" ]; then
			cp -a "$extra.valveoff-backup" "$extra"
			rm -f "$extra.valveoff-backup"
		elif [ -f "$extra" ] && grep -q 'valveoff-steam-guard' "$extra"; then
			sed -i "s|$PREFIX/bin/valveoff-steam-guard|/usr/bin/steam|g" "$extra"
		fi
	done
	systemctl --user disable --now valveoff-watch.service >/dev/null 2>&1 || true
	rm -f "$HOME/.config/systemd/user/valveoff-watch.service"
	rm -f "$HOME/.config/autostart/valveoff-watch.desktop"
	rm -f "$HOME/.local/share/applications/valveoff-updater.desktop"
	bazzite_gamemode_uninstall
	steamos_user_gamemode_uninstall
	rm -rf "$PREFIX"
	info "ValveOFF Updater client removed. ValveOFF files and steam.cfg were left in place."
}

usage() {
	cat << EOF
ValveOFF update script
  pin target: $VALVEOFF_STEAM_VERSION
  rev:        $VALVEOFF_UPDATE_REV
  valveOFFupdate.sh              install thin client, pin if needed, download ValveOFF
  valveOFFupdate.sh update       same as above, without reinstalling the thin client
  valveOFFupdate.sh status
  valveOFFupdate.sh pin
  valveOFFupdate.sh heal         Force Steam Client Heal, same path as the AppImage button
  valveOFFupdate.sh install
  valveOFFupdate.sh guard        Steam start check, then launch Steam
  valveOFFupdate.sh watch        notify on every Steam start
  valveOFFupdate.sh install-client
  valveOFFupdate.sh uninstall-client
EOF
}

main() {
	local cmd="${1:-}"
	local label="${cmd:-install}"
	ok_init "valveOFFupdate.sh ${label}"
	case "$cmd" in
		status) status; ok_done "valveOFFupdate.sh status" ;;
		pin) stop_steam; run_pin 1; ok_done "valveOFFupdate.sh pin" ;;
		heal)
			force_heal_client || die "Force Steam Client Heal failed."
			ok_done "valveOFFupdate.sh heal"
			;;
		install) install_valveoff; ok_done "valveOFFupdate.sh install" ;;
		guard) shift; ok_init "valveOFFupdate.sh guard"; guard "$@"; ok_done "valveOFFupdate.sh guard" ;;
		watch) watch; ok_done "valveOFFupdate.sh watch" ;;
		notify-start) check_on_start; ok_done "valveOFFupdate.sh notify-start" ;;
		install-client) install_client; ok_done "valveOFFupdate.sh install-client" ;;
		uninstall-client) uninstall_client; ok_done "valveOFFupdate.sh uninstall-client" ;;
		update)
			if online; then refresh_self || true; reload_if_newer update; fi
			install_client
			ensure_unlocks
			pin_if_needed
			ensure_payload
			notify "ValveOFF Updater" "ValveOFF is installed for Steam ${VALVEOFF_STEAM_VERSION}."
			ok_done "valveOFFupdate.sh update"
			;;
		"" )
			if online; then refresh_self || true; reload_if_newer ""; fi
			install_client
			ensure_unlocks
			pin_if_needed
			ensure_payload
			notify "ValveOFF Updater" "ValveOFF Updater is installed. Pin ${VALVEOFF_STEAM_VERSION}."
			ok_done "valveOFFupdate.sh install"
			;;
		-h|--help|help) usage; ok_done "valveOFFupdate.sh help" ;;
		*) usage; exit 1 ;;
	esac
}

main "$@"
