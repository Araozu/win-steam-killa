#!/usr/bin/env bash
# From linux/: xvfb-run -a dbus-run-session -- bash tests/desktop.sh
set -euo pipefail

bin=$(realpath "${1:-target/release/steamtimer}")
tmp=$(mktemp -d)
export STEAMTIMER_SOCKET="$tmp/offline.sock" GDK_BACKEND=x11 GSK_RENDERER=cairo GTK_A11Y=none
"$bin" --hidden &
primary=$!
trap 'kill "$primary" 2>/dev/null || true; rm -rf "$tmp"' EXIT

tray=org.kde.StatusNotifierItem-$primary-1
item=( "$tray" /StatusNotifierItem org.kde.StatusNotifierItem )
visible() { xdotool search --onlyvisible --name '^Steam Timer$' || true; }
wait_for() {
    for _ in {1..100}; do
        kill -0 "$primary"
        if "$@"; then return; fi
        sleep .05
    done
    echo "Timed out waiting for $*" >&2
    exit 1
}
tray_ready() { busctl --user get-property "${item[@]}" Id 2>/dev/null | grep -q '"steamtimer"'; }
shown() { [[ -n $(visible) ]]; }
hidden() { [[ -z $(visible) ]]; }
same_window() { [[ $(visible) == "$window" ]]; }
close_window() {
    xdotool windowfocus --sync "$window" key ctrl+w
    wait_for hidden
}

wait_for tray_ready
[[ $(busctl --user get-property "${item[@]}" IconPixmap) == 'a(iiay) 1 32 32 4096 '* ]]
timeout 10 "$bin" --hidden
hidden

# Exercise the installed launcher command without installing anything.
desktop=$tmp/dev.araoz.SteamTimer.desktop
sed "s@^Exec=/usr/local/bin/steamtimer@Exec=\"$bin\"@" setup/steamtimer.desktop > "$desktop"
gio launch "$desktop"
wait_for shown
window=$(visible)
[[ $(xdotool getwindowpid "$window") == "$primary" ]]

# Concurrent visible launches must all return to the same window and tray.
pids=()
for _ in {1..4}; do
    timeout 10 "$bin" &
    pids+=("$!")
done
for pid in "${pids[@]}"; do wait "$pid"; done
same_window
close_window
busctl --user call "${item[@]}" Activate ii 0 0
wait_for same_window
close_window
busctl --user call "$tray" /MenuBar com.canonical.dbusmenu Event isvu 1 clicked i 0 0
wait_for same_window
close_window
gio launch "$desktop"
wait_for same_window
[[ $(busctl --user --no-legend list | grep -c '^org.kde.StatusNotifierItem-') == 1 ]]
echo "Single-instance launcher and tray checks passed."
