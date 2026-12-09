#!/usr/bin/env bash
# Sunshine virtual monitor for Hyprland (used as Sunshine prep-cmd, see ~/Nix/hosts/*/sunshine.nix).
#
#   start  create headless output REMOTE at the Moonlight client's resolution/FPS, to the right of
#          the rightmost active physical monitor, focus it, and hold a systemd inhibitor
#          (idle/sleep/lid) while streaming
#   stop   re-enable eDP-1 (if present), remove REMOTE, release the inhibitor
#   vnc    like start, without the inhibitor (for manual/VNC use)
#
# Physical monitors stay on while streaming; on laptops, closing the lid only turns off eDP-1 (keybinds.lua).
set -uo pipefail

if [ -z "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
    hypr_dir="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/hypr"
    for sock in "$hypr_dir"/*/.socket.sock; do
        [ -S "$sock" ] || continue
        cand="$(basename "$(dirname "$sock")")"
        if HYPRLAND_INSTANCE_SIGNATURE="$cand" timeout 1 hyprctl version >/dev/null 2>&1; then
            HYPRLAND_INSTANCE_SIGNATURE="$cand"
            export HYPRLAND_INSTANCE_SIGNATURE
            break
        fi
    done
fi

OUTPUT="REMOTE"
WIDTH="${SUNSHINE_CLIENT_WIDTH:-1920}"
HEIGHT="${SUNSHINE_CLIENT_HEIGHT:-1080}"
FPS="${SUNSHINE_CLIENT_FPS:-60}"
[[ "$WIDTH" =~ ^[0-9]+$ ]] || WIDTH=1920
[[ "$HEIGHT" =~ ^[0-9]+$ ]] || HEIGHT=1080
[[ "$FPS" =~ ^[0-9]+$ ]] || FPS=60

# Place REMOTE immediately to the right of the rightmost active physical monitor
# (or eDP-1 if all physical outputs are disabled, fallback 1440x0).
compute_position() {
    local pos=""
    if command -v jq >/dev/null 2>&1; then
        pos=$(timeout 3 hyprctl monitors all -j 2>/dev/null | jq -r '
            def right_edge:
                ((if ((.transform // 0) % 2) == 1 then .height else .width end)
                 / (if (.scale // 1) > 0 then .scale else 1 end) | floor) as $w |
                (.x // 0) + $w;
            (
                [ .[] | select((.disabled | not) and .name != "REMOTE" and (.name | startswith("HEADLESS-") | not)) ]
                | if length > 0 then max_by(right_edge) else null end
            ) // (
                [ .[] | select(.name == "eDP-1") ] | .[0]
            ) // empty |
            "\(right_edge)x\(.y // 0)"
        ' 2>/dev/null || true)
    fi
    if [[ "$pos" =~ ^-?[0-9]+x-?[0-9]+$ ]]; then
        printf '%s\n' "$pos"
    else
        printf '1440x0\n'
    fi
}
POSITION="$(compute_position)"

INHIBIT_PID="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/sunshine-inhibit.pid"

hypr() { timeout 3 hyprctl "$@" >/dev/null; }

output_exists() { timeout 3 hyprctl monitors all | grep -q "^Monitor ${OUTPUT} "; }

has_laptop_panel() {
    compgen -G '/sys/class/drm/card*-eDP-1' >/dev/null ||
        timeout 3 hyprctl monitors all | grep -q "^Monitor eDP-1 "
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
    local pid
    pid="$(cat "$INHIBIT_PID" 2>/dev/null || true)"
    if [[ "$pid" =~ ^[0-9]+$ ]] && [ "$pid" -gt 1 ]; then
        # setsid made the inhibitor a process-group leader: kill it together with its `sleep` child
        kill -- "-$pid" 2>/dev/null || true
    fi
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
        # Re-enable the laptop panel first (when present), even with the lid closed, so Hyprland
        # never has zero outputs. With the lid closed, logind then suspends, and the panel is ready on resume.
        has_laptop_panel && hypr eval 'hcs_enable_laptop_panel()'
        output_exists && hypr output remove "$OUTPUT"
        stop_inhibitor
        echo "Stopped: ${OUTPUT} removed."
        ;;
    *)
        echo "Usage: $0 {start|stop|vnc}" >&2
        exit 1
        ;;
esac
exit 0
