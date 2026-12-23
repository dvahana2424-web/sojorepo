#!/usr/bin/env bash
# Shell uninstaller for the ValveOFF Updater client.
# Leaves ValveOFF / Hammer files and steam.cfg in place.
#
#   bash uninstall-valveoff-updater.sh
#   curl -fsSL https://raw.githubusercontent.com/dvahana2424-web/sojorepo/main/uninstall-valveoff-updater.sh | bash
set -euo pipefail

PREFIX="${VALVEOFF_UPDATER_HOME:-$HOME/.local/share/ValveOFF-Updater}"
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/valveoff-updater"
CACHE_SH="$CACHE_DIR/valveOFFupdate.sh"
DESKTOP="$HOME/.local/share/applications/steam.desktop"

info() { printf '[valveoff-updater-uninstall] %s\n' "$*"; }
info "SUCCESSFULLY INITIALIZED: uninstall-valveoff-updater.sh"

restore_steam_desktop() {
	local desktop
	for desktop in "$DESKTOP" \
		"$HOME/.local/share/applications/com.valvesoftware.Steam.desktop" \
		"$HOME/.local/share/applications/bazzite-steam.desktop"
	do
		if [ -f "$desktop.valveoff-backup" ]; then
			cp -a "$desktop.valveoff-backup" "$desktop"
			rm -f "$desktop.valveoff-backup"
			info "Restored $desktop"
		fi
	done
	if [ -f "$DESKTOP.valveoff-backup" ]; then
		return 0
	fi
	if [ -f "$DESKTOP" ] && grep -q 'valveoff-steam-guard' "$DESKTOP"; then
		python3 - "$DESKTOP" << 'PY'
import sys
from pathlib import Path
path = Path(sys.argv[1])
out = []
for line in path.read_text().splitlines():
    if line.startswith("Exec=") and "valveoff-steam-guard" in line:
        kept = [p for p in line.split()[1:] if p.startswith("steam://") or p in ("%U", "%u")]
        line = "Exec=/usr/bin/steam" + ((" " + " ".join(kept)) if kept else "")
    out.append(line)
path.write_text("\n".join(out) + "\n")
PY
		info "Removed the Steam start guard from $DESKTOP"
	fi
}

if [ -f "$CACHE_SH" ] && grep -q '^# VALVEOFF_UPDATE_SH=1$' "$CACHE_SH"; then
	bash "$CACHE_SH" uninstall-client || true
fi

systemctl --user disable --now valveoff-watch.service >/dev/null 2>&1 || true
rm -f "$HOME/.config/systemd/user/valveoff-watch.service"
systemctl --user daemon-reload >/dev/null 2>&1 || true
rm -f "$HOME/.config/autostart/valveoff-watch.desktop"
rm -f "$HOME/.local/share/applications/valveoff-updater.desktop"
restore_steam_desktop
if [ -f /usr/local/bin/steam ] && grep -q 'valveoff-bazzite-wrapper' /usr/local/bin/steam 2>/dev/null; then
	if [ -f /usr/local/bin/steam.valveoff.bak ]; then
		if [ "$(id -u)" -eq 0 ]; then
			install -m 0755 /usr/local/bin/steam.valveoff.bak /usr/local/bin/steam
			rm -f /usr/local/bin/steam.valveoff.bak
		elif [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] && command -v pkexec >/dev/null 2>&1; then
			pkexec install -m 0755 /usr/local/bin/steam.valveoff.bak /usr/local/bin/steam || true
			pkexec rm -f /usr/local/bin/steam.valveoff.bak || true
		elif [ -r /dev/tty ]; then
			sudo install -m 0755 /usr/local/bin/steam.valveoff.bak /usr/local/bin/steam </dev/tty || true
			sudo rm -f /usr/local/bin/steam.valveoff.bak </dev/tty || true
		fi
	elif [ "$(id -u)" -eq 0 ]; then
		rm -f /usr/local/bin/steam
	elif [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] && command -v pkexec >/dev/null 2>&1; then
		pkexec rm -f /usr/local/bin/steam || true
	elif [ -r /dev/tty ]; then
		sudo rm -f /usr/local/bin/steam </dev/tty || true
	fi
	info "Removed Bazzite Game Mode wrapper."
fi
if [ -x "$HOME/devkit-game/devkit-steam" ] \
	&& grep -q '# >>> valveoff-steamos-gamemode >>>' "$HOME/devkit-game/devkit-steam" 2>/dev/null; then
	rm -f "$HOME/devkit-game/devkit-steam"
	rmdir "$HOME/devkit-game" 2>/dev/null || true
	info "Removed SteamOS Game Mode user wrapper."
fi
rm -rf "$PREFIX"
rm -f "$HOME/.local/share/icons/hicolor/256x256/apps/valveoff-updater.png"
rm -f "$HOME/.local/share/icons/hicolor/48x48/apps/valveoff-updater.png"
update-desktop-database "$HOME/.local/share/applications" >/dev/null 2>&1 || true

info "ValveOFF Updater removed."
info "ValveOFF / Hammer files and steam.cfg were left in place."
info "SUCCESSFULLY FINISHED: uninstall-valveoff-updater.sh"
