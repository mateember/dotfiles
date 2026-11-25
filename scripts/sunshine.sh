#!/usr/bin/env bash
# Sunshine virtual monitor for Hyprland (used as Sunshine prep-cmd, see ~/Nix/hosts/matevono/sunshine.nix).
#
#   start  create headless output REMOTE at the Moonlight client's resolution/FPS, to the right of
#          the laptop panel, focus it, and hold a systemd inhibitor (idle/sleep/lid) while streaming
#   stop   remove REMOTE, restore the laptop panel if the lid is open, release the inhibitor
#   vnc    like start, without the inhibitor (for manual/VNC use)
#
# The laptop panel stays on while streaming; closing the lid only turns it off (keybinds.lua).
set -uo pipefail

if [ -z "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
    hypr_dir="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/hypr"
    for sock in "$hypr_dir"/*/.socket.sock; do
        [ -S "$sock" ] || continue
        HYPRLAND_INSTANCE_SIGNATURE="$(basename "$(dirname "$sock")")"
        export HYPRLAND_INSTANCE_SIGNATURE
        break
    done
fi

OUTPUT="REMOTE"
WIDTH="${SUNSHINE_CLIENT_WIDTH:-1920}"
HEIGHT="${SUNSHINE_CLIENT_HEIGHT:-1080}"
FPS="${SUNSHINE_CLIENT_FPS:-60}"
[[ "$WIDTH" =~ ^[0-9]+$ ]] || WIDTH=1920
[[ "$HEIGHT" =~ ^[0-9]+$ ]] || HEIGHT=1080
[[ "$FPS" =~ ^[0-9]+$ ]] || FPS=60

# Right of the laptop panel (2880x1800 @ scale 2 = 1440 logical px wide, at 0x0).
POSITION="1440x0"
LAPTOP_MONITOR='hl.monitor({ output = "eDP-1", mode = "2880x1800@120", position = "0x0", scale = 2, vrr = 1 })'

INHIBIT_PID="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/sunshine-inhibit.pid"

hypr() { timeout 3 hyprctl "$@" >/dev/null; }

output_exists() { timeout 3 hyprctl monitors all | grep -q "^Monitor ${OUTPUT} "; }

lid_open() {
    local f
    for f in /proc/acpi/button/lid/*/state; do
        [ -r "$f" ] || continue
        grep -q open "$f"
        return
    done
    return 0 # no lid info: assume open
}

create_output() {
    output_exists && hypr output remove "$OUTPUT"
    hypr output create headless "$OUTPUT"
    sleep 0.2
    hypr eval "hl.monitor({ output = \"${OUTPUT}\", mode = \"${WIDTH}x${HEIGHT}@${FPS}\", position = \"${POSITION}\", scale = 1 })"
    hypr dispatch "hl.dsp.focus({ monitor = \"${OUTPUT}\" })"
}

start_inhibitor() {
    stop_inhibitor
    # handle-lid-switch: logind must not suspend on lid close; idle: hypridle won't lock/suspend.
    # Falls back to idle:sleep if polkit refuses handle-lid-switch.
    local what
    for what in idle:sleep:handle-lid-switch idle:sleep; do
        setsid systemd-inhibit --what="$what" --who=Sunshine --why="Moonlight stream active" \
            --mode=block sleep infinity </dev/null >/dev/null 2>&1 &
        local pid=$!
        sleep 0.3
        if kill -0 "$pid" 2>/dev/null; then
            echo "$pid" >"$INHIBIT_PID"
            return
        fi
    done
    echo "Warning: could not take a systemd inhibitor" >&2
}

stop_inhibitor() {
    [ -f "$INHIBIT_PID" ] || return 0
    # setsid made the inhibitor a process-group leader: kill it together with its `sleep` child
    kill -- "-$(cat "$INHIBIT_PID")" 2>/dev/null
    rm -f "$INHIBIT_PID"
}

case "${1:-}" in
    start)
        create_output
        start_inhibitor
        echo "Started: ${OUTPUT} ${WIDTH}x${HEIGHT}@${FPS} at ${POSITION}."
        ;;
    vnc)
        create_output
        echo "Started: ${OUTPUT} ${WIDTH}x${HEIGHT}@${FPS} at ${POSITION} (no inhibitor)."
        ;;
    stop)
        output_exists && hypr output remove "$OUTPUT"
        lid_open && hypr eval "$LAPTOP_MONITOR"
        stop_inhibitor
        echo "Stopped: ${OUTPUT} removed."
        ;;
    *)
        echo "Usage: $0 {start|stop|vnc}" >&2
        exit 1
        ;;
esac
exit 0
