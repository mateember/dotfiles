function myip
    if test (count $argv) -eq 0
        curl -fsS --proto '=https' --max-time 10 https://ifconfig.me
    else if test "$argv[1]" = 4 -o "$argv[1]" = 6
        curl -fsS --proto '=https' --max-time 10 -"$argv[1]" https://ifconfig.me
    else
        echo "Usage: myip [4|6]" >&2
        return 1
    end
    echo ""
end

function vencord
    set -l tmp (mktemp)
    if curl -fsSL --proto '=https' --tlsv1.2 -o "$tmp" https://vencord.dev/install.sh
        sh "$tmp"
    end
    rm -f "$tmp"
end

function bat
    if type -q batcat
        batcat $argv
    else
        # `command` avoids recursion with this wrapper function
        command bat $argv
    end
end

function vpn
    set -l argc (count $argv)
    if test $argc -eq 0
        sudo tailscale set --exit-node=
    else if test -- "$argv[1]" = none
        sudo tailscale set --exit-node=
    else if string match -qr '^-' -- "$argv[1]"
        echo "Invalid exit node: $argv[1]" >&2
        return 1
    else
        sudo tailscale up; and sudo tailscale set --exit-node="$argv[1]"
    end
end

# Note: termbin.com only accepts unencrypted raw TCP on port 9999; avoid uploading secrets.
function tb --description 'Upload text, file, or piped input to termbin.com'
    if test (count $argv) -gt 0
        if test (count $argv) -eq 1 -a -f "$argv[1]"
            cat -- "$argv[1]" | nc termbin.com 9999
        else
            printf '%s\n' (string join " " -- $argv) | nc termbin.com 9999
        end
    else
        cat | nc termbin.com 9999
    end
end

function pm
    if test "$argv[1]" = b -o "$argv[1]" = balanced
        echo balanced | sudo tee /sys/firmware/acpi/platform_profile
    else if test "$argv[1]" = l -o "$argv[1]" = lowpower
        echo low-power | sudo tee /sys/firmware/acpi/platform_profile
    else if test "$argv[1]" = p -o "$argv[1]" = performance
        echo performance | sudo tee /sys/firmware/acpi/platform_profile
    else if test "$argv[1]" = c -o "$argv[1]" = check
        cat /sys/firmware/acpi/platform_profile
    else
        echo "Usage: pm [b|balanced] [l|lowpower] [p|performance] [c|check]"
    end
end

function cm
    if test (count $argv) -eq 1; and test -- "$argv[1]" = 0 -o "$argv[1]" = 1
        printf '%s\n' "$argv[1]" | sudo tee /sys/bus/platform/drivers/ideapad_acpi/VPC2004:00/conservation_mode
    else
        echo "Usage: cm <0|1>" >&2
        return 1
    end
end

function screenoff
    set -l current_state (tr -d '[:space:]' < /sys/class/graphics/fb0/blank 2>/dev/null)
    if test -- "$current_state" = 0
        echo 1 | sudo tee /sys/class/graphics/fb0/blank
        echo "Turning screen off"
    else if test -- "$current_state" = 1
        echo 0 | sudo tee /sys/class/graphics/fb0/blank
        echo "Turning screen on"
    else
        echo "Could not read /sys/class/graphics/fb0/blank" >&2
        return 1
    end
end

function nixify --description "Sets NIX_LD variables for the current shell session"
    set -gx NIX_LD (type -p nix-ld)
    set -gx NIX_LD_LIBRARY_PATH /run/current-system/sw/share/nix-ld/lib

    echo "✅ NIX_LD and NIX_LD_LIBRARY_PATH set for this session."
end

function nixrbd --description "Rebuild NixOS, staying in the eac specialisation when booted into the EAC kernel"
    if string match -q '*-cachyos-eac*' (uname -r)
        sudo nixos-rebuild switch --specialisation eac --flake ~/Nix $argv
    else
        sudo nixos-rebuild switch --flake ~/Nix $argv
    end
end
