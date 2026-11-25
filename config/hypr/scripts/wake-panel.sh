#!/bin/sh
# Turn the laptop panel back on if the lid is open. Run after resume (hypridle after_sleep_cmd).
#
# Hyprland can miss the lid-open switch event when the lid opens during suspend/resume, so
# the switch:off bind in keybinds.lua never runs and eDP-1 stays disabled. A DPMS enable
# alone does not re-enable a disabled output, so re-apply the monitor rule here.
for f in /proc/acpi/button/lid/*/state; do
    [ -r "$f" ] || continue
    grep -q open "$f" || exit 0
    break
done
timeout 3 hyprctl eval 'hl.monitor({ output = "eDP-1", disabled = false, mode = "2880x1800@120", position = "0x0", scale = 2, vrr = 1 })' >/dev/null 2>&1
timeout 3 hyprctl dispatch 'hl.dsp.dpms({ action = "enable" })' >/dev/null 2>&1
exec "$(dirname "$0")/reassert-cursor.sh"
