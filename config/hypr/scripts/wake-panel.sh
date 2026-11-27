#!/bin/sh
# Turn the laptop panel back on if the lid is open. Run after resume (hypridle after_sleep_cmd).
#
# Hyprland can miss the lid-open switch event when the lid opens during suspend/resume, so
# the switch:off bind in keybinds.lua never runs and eDP-1 stays disabled. A DPMS enable
# alone does not re-enable a disabled output, so re-apply the monitor rule here.
lid_open=0
for f in /proc/acpi/button/lid/*/state; do
    [ -r "$f" ] || continue
    grep -q open "$f" && lid_open=1
    break
done
if [ "$lid_open" -eq 1 ]; then
    timeout 3 hyprctl eval 'hl.monitor({ output = "eDP-1", disabled = false, mode = "2880x1800@120", position = "0x0", scale = 2, vrr = 1 })' >/dev/null 2>&1
fi
timeout 3 hyprctl dispatch 'hl.dsp.dpms({ action = "enable" })' >/dev/null 2>&1
exec "$(dirname "$0")/reassert-cursor.sh"
