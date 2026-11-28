#!/usr/bin/env python3
"""Generate unified Qt6, Qt5, KDE, and Kvantum themes from the Quickshell palette.

KDE apps (Gwenview, Dolphin, Okular...) ignore qt6ct's palette and take their colours from
~/.config/kdeglobals, so both files are written from the same palette to stay aligned.

Writes:
  ~/.config/qt6ct/colors/CosmicShell.conf          qt6ct palette
  ~/.config/qt6ct/qt6ct.conf                       style=kvantum, palette, fonts, icon theme
  ~/.config/qt5ct/colors/CosmicShell.conf          qt5ct palette
  ~/.config/qt5ct/qt5ct.conf                       style=kvantum (or Fusion fallback), palette, fonts, icon theme
  ~/.local/share/color-schemes/CosmicShell.colors  KDE colour scheme
  ~/.config/kdeglobals                             colour groups, widgetStyle, icon theme merged in
  ~/.config/Kvantum/CosmicShell/                   Kvantum widget theme (KvArcDark or KvArc recoloured)
  ~/.config/Kvantum/kvantum.kvconfig               selects that theme

Defaults match config/quickshell/Theme.qml (COSMIC Dark). Pass --from-theme-json
~/.local/state/quickshell/hcs-theme.json to sync any active Quickshell profile.
"""
import argparse
import colorsys
import configparser
import glob
import json
import os
import re

HOME = os.path.expanduser("~")
NAME = "CosmicShell"

# ---- defaults, copied from config/quickshell/Theme.qml (COSMIC Dark) ----
bg = "#1b1b1b"            # Theme.bg (windows, toolbars)
primary = "#272727"       # Theme.primary (lists, text fields)
secondary = "#343434"     # Theme.secondary (buttons)
alt = "#2e2e2e"           # COSMIC component colour over bg (alternate rows)
hover = "#434343"         # COSMIC component hover over bg
pressed = "#585858"       # COSMIC component pressed over bg
dark = "#141414"
fg = "#eeeeee"            # Theme.fgOnBg
fg_strong = "#ffffff"     # Theme.fgOnPrimary
fg_dim = "#afafaf"        # Theme.textDim (white @ 0.65) over bg
fg_disabled = "#7a7a7a"
accent = "#ffad00"        # Theme.accent
accent_hover = "#e09e14"  # Theme.accentHover
accent_pressed = "#8a610b"  # Theme.accentPressed
on_accent = "#000000"     # Theme.fgOnAccent
destructive = "#ffa09a"
success = "#5edb8c"
warning = "#ffa37d"

font_family = "Fira Sans"
mono_family = "JetBrainsMono Nerd Font"
icon_theme = os.environ.get("QS_ICON_THEME") or "Pop"
is_light = False

ARC_ACCENT = "#5294e2"


def hex_rgb(h):
    return [int(h[i:i + 2], 16) for i in (1, 3, 5)]


def rgb_hex(r, g, b):
    return "#%02x%02x%02x" % tuple(max(0, min(255, round(v))) for v in (r, g, b))


def luma(h):
    r, g, b = hex_rgb(h)
    return 0.299 * r + 0.587 * g + 0.114 * b


def mix(a, b, t):
    a_rgb, b_rgb = hex_rgb(a), hex_rgb(b)
    return rgb_hex(*[x + (y - x) * t for x, y in zip(a_rgb, b_rgb)])


def rgb(h):
    return ",".join(str(v) for v in hex_rgb(h))


def argb(h):
    return "#ff" + h[1:]


# ---- qt6ct / qt5ct: QPalette roles in qt*ct's 21-entry order ----
def qt_roles(disabled=False):
    text = fg_disabled if disabled else fg
    return [
        text,                                    # WindowText
        secondary,                               # Button
        pressed,                                 # Light
        hover,                                   # Midlight
        dark,                                    # Dark
        alt,                                     # Mid
        text,                                    # Text
        fg_strong,                               # BrightText
        text,                                    # ButtonText
        primary,                                 # Base
        bg,                                      # Window
        "#000000",                               # Shadow
        accent_pressed if disabled else accent,  # Highlight
        bg if disabled else on_accent,           # HighlightedText
        accent,                                  # Link
        accent_hover,                            # LinkVisited
        alt,                                     # AlternateBase
        "#000000",                               # NoRole
        primary,                                 # ToolTipBase
        fg,                                      # ToolTipText
        fg_disabled if disabled else fg_dim,     # PlaceholderText
    ]


def write_qt_palette(subdir):
    path = f"{HOME}/.config/{subdir}/colors/{NAME}.conf"
    os.makedirs(os.path.dirname(path), exist_ok=True)
    active = ", ".join(argb(c) for c in qt_roles())
    disabled = ", ".join(argb(c) for c in qt_roles(disabled=True))
    with open(path, "w") as f:
        f.write("[ColorScheme]\n")
        f.write(f"active_colors={active}\n")
        f.write(f"disabled_colors={disabled}\n")
        f.write(f"inactive_colors={active}\n")
    return path


def has_qt5_kvantum():
    search_dirs = [
        "/run/current-system/sw/lib/qt-5*/plugins/styles",
        f"/etc/profiles/per-user/{os.environ.get('USER', '')}/lib/qt-5*/plugins/styles",
        f"{HOME}/.nix-profile/lib/qt-5*/plugins/styles",
    ]
    for p in os.environ.get("QT_PLUGIN_PATH", "").split(":"):
        if "qt-5" in p or "qt5" in p:
            search_dirs.append(os.path.join(p, "styles"))
    for pattern in search_dirs:
        for d in glob.glob(pattern):
            if os.path.isfile(os.path.join(d, "libkvantum.so")):
                return True
    return False


def _replace_or_insert_in_section(text, section_header, updates):
    lines = text.splitlines()
    out = []
    in_section = False
    found_section = False
    seen = set()

    for line in lines:
        stripped = line.strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            if in_section:
                for k, v in updates.items():
                    if k not in seen:
                        out.append(f"{k}={v}")
            in_section = stripped == section_header
            if in_section:
                found_section = True
            out.append(line)
            continue

        if in_section and "=" in line:
            key = line.split("=", 1)[0].strip()
            if key in updates:
                out.append(f"{key}={updates[key]}")
                seen.add(key)
                continue
        out.append(line)

    if in_section:
        for k, v in updates.items():
            if k not in seen:
                out.append(f"{k}={v}")
    elif not found_section:
        if out and out[-1] != "":
            out.append("")
        out.append(section_header)
        for k, v in updates.items():
            out.append(f"{k}={v}")

    return "\n".join(out) + "\n"


def _update_qtct_fonts(text, general_family, fixed_family, default_general, default_fixed):
    def _patch_font_line(s, key, family, fallback_val):
        m = re.search(rf'^{key}="([^",]+)(,.*)"$', s, re.M)
        if m:
            return re.sub(
                rf'^{key}="[^",]+(,.*)"$',
                lambda match: f'{key}="{family}{match.group(1)}"',
                s,
                count=1,
                flags=re.M,
            )
        return _replace_or_insert_in_section(s, "[Fonts]", {key: f'"{fallback_val}"'})

    text = _patch_font_line(text, "general", general_family, default_general)
    text = _patch_font_line(text, "fixed", fixed_family, default_fixed)
    return text


def point_qtct(subdir, style_name, default_general_font, default_fixed_font):
    """Set style, colour scheme, custom palette, icon theme, and font families in qt*ct.conf."""
    path = f"{HOME}/.config/{subdir}/{subdir}.conf"
    os.makedirs(os.path.dirname(path), exist_ok=True)
    try:
        s = open(path).read()
    except FileNotFoundError:
        s = "[Appearance]\n"

    want = {
        "style": style_name,
        "custom_palette": "true",
        "color_scheme_path": f"{HOME}/.config/{subdir}/colors/{NAME}.conf",
        "icon_theme": icon_theme,
    }
    s = _replace_or_insert_in_section(s, "[Appearance]", want)
    s = _update_qtct_fonts(s, font_family, mono_family, default_general_font, default_fixed_font)
    with open(path, "w") as f:
        f.write(s)
    return path


# ---- KDE colour scheme ----
def kde_group(background, alternate, foreground=None, inactive=None):
    if foreground is None:
        foreground = fg
    if inactive is None:
        inactive = fg_dim
    return {
        "BackgroundNormal": rgb(background),
        "BackgroundAlternate": rgb(alternate),
        "ForegroundNormal": rgb(foreground),
        "ForegroundInactive": rgb(inactive),
        "ForegroundActive": rgb(accent),
        "ForegroundLink": rgb(accent),
        "ForegroundVisited": rgb(accent_hover),
        "ForegroundNegative": rgb(destructive),
        "ForegroundNeutral": rgb(warning),
        "ForegroundPositive": rgb(success),
        "DecorationFocus": rgb(accent),
        "DecorationHover": rgb(accent),
    }


def kde_sections():
    window = kde_group(bg, primary)
    return {
        "Colors:Window": window,
        "Colors:View": kde_group(primary, alt),
        "Colors:Button": kde_group(secondary, hover),
        "Colors:Selection": kde_group(accent, accent_pressed, on_accent, bg),
        "Colors:Tooltip": kde_group(primary, alt),
        "Colors:Header": window,
        "Colors:Header][Inactive": window,
        "Colors:Complementary": window,
        # Disabled text: fade towards the background (lands near fg_disabled, like qt6ct).
        "ColorEffects:Disabled": {
            "ColorEffect": "0", "ContrastEffect": "1", "ContrastAmount": "0.55",
            "IntensityEffect": "0", "ChangeSelectionColor": "false",
        },
        # Unfocused windows keep the same colours, like qt6ct's inactive palette.
        "ColorEffects:Inactive": {"Enable": "false", "ChangeSelectionColor": "false"},
        "WM": {
            "activeBackground": rgb(bg), "activeForeground": rgb(fg), "activeBlend": rgb(accent),
            "inactiveBackground": rgb(bg), "inactiveForeground": rgb(fg_dim),
            "inactiveBlend": rgb(fg_dim),
        },
    }


def new_config():
    c = configparser.RawConfigParser(interpolation=None, strict=False)
    c.optionxform = str  # KDE keys are case-sensitive
    return c


def write_kde_scheme():
    path = f"{HOME}/.local/share/color-schemes/{NAME}.colors"
    os.makedirs(os.path.dirname(path), exist_ok=True)
    c = new_config()
    c["General"] = {"Name": "Cosmic Shell", "ColorScheme": NAME}
    for name, keys in kde_sections().items():
        c[name] = keys
    with open(path, "w") as f:
        c.write(f, space_around_delimiters=False)
    return path


def write_kdeglobals():
    path = f"{HOME}/.config/kdeglobals"
    c = new_config()
    c.read(path)
    for name, keys in kde_sections().items():
        if c.has_section(name):
            c.remove_section(name)
        c[name] = keys
    if not c.has_section("General"):
        c["General"] = {}
    c["General"]["ColorScheme"] = NAME
    c["General"]["font"] = f"{font_family},11,-1,5,400,0,0,0,0,0,0,0,0,0,0,1"
    c["General"]["fixed"] = f"{mono_family},11,-1,5,400,0,0,0,0,0,0,0,0,0,0,1"
    # Outside Plasma, KDE apps colour their windows from the scheme named in [UiSettings]
    # and fall back to Breeze Light without it (only their list views used the groups above).
    if not c.has_section("UiSettings"):
        c["UiSettings"] = {}
    c["UiSettings"]["ColorScheme"] = NAME
    # KDE apps also take their widget style from here rather than from qt6ct.
    if not c.has_section("KDE"):
        c["KDE"] = {}
    c["KDE"]["widgetStyle"] = "kvantum"
    if not c.has_section("Icons"):
        c["Icons"] = {}
    c["Icons"]["Theme"] = icon_theme
    with open(path, "w") as f:
        c.write(f, space_around_delimiters=False)
    os.chmod(path, 0o600)
    return path


# ---- Kvantum: KvArcDark (dark) / KvArc (light) recoloured to the active palette ----
def find_kv_base(theme_name):
    candidates = [
        f"/run/current-system/sw/share/Kvantum/{theme_name}/{theme_name}",
        f"/etc/profiles/per-user/{os.environ.get('USER', '')}/share/Kvantum/{theme_name}/{theme_name}",
        f"/usr/share/Kvantum/{theme_name}/{theme_name}",
    ]
    for c in candidates:
        if os.path.isfile(c + ".svg") and os.path.isfile(c + ".kvconfig"):
            return c
    store_hits = sorted(
        glob.glob(f"/nix/store/*-qtstyleplugin-kvantum-*/share/Kvantum/{theme_name}/{theme_name}.svg"),
        key=os.path.getmtime,
        reverse=True,
    )
    for hit in store_hits:
        base = hit[:-4]
        if os.path.isfile(base + ".kvconfig"):
            return base
    return candidates[0]


def surface_stops():
    if is_light:
        return [
            (0, "#000000"),
            (50, "#262629"),
            (90, fg_disabled),
            (160, fg_dim),
            (200, dark),
            (228, secondary),
            (245, bg),
            (252, primary),
            (255, "#ffffff"),
        ]
    return [
        (0, "#000000"),
        (17, mix("#000000", dark, 0.5)),
        (36, dark),
        (47, mix(dark, bg, 0.55)),
        (59, bg),
        (68, primary),
        (73, secondary),
        (82, hover),
        (100, pressed),
        (150, fg_dim),
        (255, fg_strong),
    ]


def map_surface_color(y, stops):
    for (x0, c0), (x1, c1) in zip(stops, stops[1:]):
        if y <= x1:
            t = 0.0 if x1 == x0 else (y - x0) / (x1 - x0)
            return mix(c0, c1, t)
    return stops[-1][1]


def make_recolorer(stops):
    ref_light = colorsys.rgb_to_hls(*[v / 255 for v in hex_rgb(ARC_ACCENT)])[1]

    def recolor(h):
        r, g, b = hex_rgb(h)
        hue, light, sat = colorsys.rgb_to_hls(r / 255, g / 255, b / 255)
        if sat > 0.35 and 190 <= hue * 360 <= 240:      # Arc's blue accent family
            if light >= ref_light:
                return mix(accent, "#ffffff", (light - ref_light) / (1 - ref_light) * 0.6)
            return mix(accent_pressed, accent, light / ref_light)
        if sat > 0.35:                                  # other hues (red/purple marks) stay
            return h
        y = 0.299 * r + 0.587 * g + 0.114 * b
        return map_surface_color(y, stops)

    return recolor


def write_kvantum():
    base_name = "KvArc" if is_light else "KvArcDark"
    kv_base = find_kv_base(base_name)
    recolor = make_recolorer(surface_stops())

    d = f"{HOME}/.config/Kvantum/{NAME}"
    os.makedirs(d, exist_ok=True)

    svg = open(kv_base + ".svg").read()
    svg = re.sub(r"#[0-9a-fA-F]{6}\b", lambda m: recolor(m.group(0).lower()), svg)
    with open(f"{d}/{NAME}.svg", "w") as f:
        f.write(svg)

    general = {
        "window.color": bg,
        "base.color": primary,
        "alt.base.color": alt,
        "button.color": secondary,
        "light.color": pressed,
        "mid.light.color": hover,
        "dark.color": dark,
        "mid.color": alt,
        "highlight.color": accent,
        "inactive.highlight.color": accent,
        "text.color": fg,
        "window.text.color": fg,
        "button.text.color": fg,
        "disabled.text.color": fg_disabled,
        "tooltip.text.color": "#ffffff" if is_light else fg,
        "highlight.text.color": on_accent,
        "link.color": accent,
        "link.visited.color": accent_hover,
        "progress.indicator.text.color": on_accent,
    }
    if is_light:
        text_map = {
            "#000000c8": fg,
            "#000000b4": fg,
            "#00000096": fg_dim,
            "#0000007d": fg_disabled,
            "#00000073": fg_disabled,
            "#787878": fg_dim,
            "#4c85cb": accent,
            "#5796e8": accent,
            "black": fg_strong,
            "white": on_accent,
        }
    else:
        text_map = {
            "#ffffffc8": fg,
            "#ffffff96": fg_dim,
            "#ffffff78": fg_disabled,
            "#ffffff73": fg_disabled,
            "#ffffffb4": fg,
            "#ffffffd2": fg_strong,
            "#000000b4": fg,
            "#787878": fg_dim,
            "#5796e8": accent,
            "white": on_accent,
        }

    out, section = [], None
    for line in open(kv_base + ".kvconfig").read().splitlines():
        if line.startswith("["):
            section = line
        key, sep, val = line.partition("=")
        if section == "[GeneralColors]" and key in general:
            line = f"{key}={general[key]}"
        elif section == "[%General]" and key in ("author", "comment"):
            line = f"{key}=" + (
                f"generated by make-cosmic-shell-theme.py from {base_name}"
                if key == "comment"
                else f"Tsu Jan ({base_name})"
            )
        elif sep and key.startswith("text.") and key.endswith(".color"):
            low = val.lower()
            if low in text_map:
                line = f"{key}={text_map[low]}"
            elif low.startswith("#") and len(low) == 7:
                line = f"{key}={recolor(low)}"
        out.append(line)
    with open(f"{d}/{NAME}.kvconfig", "w") as f:
        f.write("\n".join(out) + "\n")

    with open(f"{HOME}/.config/Kvantum/kvantum.kvconfig", "w") as f:
        f.write(f"[General]\ntheme={NAME}\n")
    return d


def load_theme_json(theme_json_path):
    global bg, primary, secondary, alt, hover, pressed, dark
    global fg, fg_strong, fg_dim, fg_disabled
    global accent, accent_hover, accent_pressed, on_accent
    global destructive, success, warning
    global font_family, mono_family, is_light

    with open(theme_json_path, "r", encoding="utf-8") as tf:
        data = json.load(tf)
    cur = data.get("current") if isinstance(data, dict) else None
    if not isinstance(cur, dict):
        return

    def _hex6(val, fallback):
        if not isinstance(val, str):
            return fallback
        s = val.strip().lower()
        if len(s) == 9 and s.startswith("#"):
            s = "#" + s[3:]
        return s if (len(s) == 7 and s.startswith("#")) else fallback

    bg = _hex6(cur.get("bg"), bg)
    primary = _hex6(cur.get("primary"), primary)
    secondary = _hex6(cur.get("secondary"), secondary)
    fg = _hex6(cur.get("text"), fg)
    fg_strong = _hex6(cur.get("textStrong"), fg_strong)
    accent = _hex6(cur.get("accent"), accent)
    accent_hover = _hex6(cur.get("accentHover"), accent_hover)
    accent_pressed = _hex6(cur.get("accentPressed"), accent_pressed)
    on_accent = _hex6(cur.get("fgOnAccent"), on_accent)
    destructive = _hex6(cur.get("destructive"), destructive)
    success = _hex6(cur.get("success"), success)
    warning = _hex6(cur.get("warning"), warning)

    if isinstance(cur.get("fontFamily"), str) and cur["fontFamily"].strip():
        font_family = cur["fontFamily"].strip()
    if isinstance(cur.get("monoFamily"), str) and cur["monoFamily"].strip():
        mono_family = cur["monoFamily"].strip()

    is_light = luma(bg) > 128

    # Preserve exact calibrated COSMIC Dark neutral stops for the default dark palette.
    if bg == "#1b1b1b" and primary == "#272727" and secondary == "#343434" and fg == "#eeeeee":
        alt = "#2e2e2e"
        hover = "#434343"
        pressed = "#585858"
        dark = "#141414"
        fg_dim = "#afafaf"
        fg_disabled = "#7a7a7a"
    elif is_light:
        alt = mix(primary, bg, 0.45)
        hover = mix(secondary, fg, 0.08)
        pressed = mix(secondary, fg, 0.16)
        dark = mix(secondary, fg, 0.25)
        fg_dim = mix(bg, fg, 0.65)
        fg_disabled = mix(bg, fg, 0.42)
    else:
        alt = mix(primary, secondary, 0.55)
        hover = mix(primary, fg, 0.14)
        pressed = mix(primary, fg, 0.24)
        dark = mix(bg, "#000000", 0.28)
        fg_dim = mix(bg, fg, 0.68)
        fg_disabled = mix(bg, fg, 0.45)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(
        description="Generate Qt6ct, Qt5ct, KDE & Kvantum themes matching HCS Quickshell."
    )
    parser.add_argument("--from-theme-json", dest="theme_json", default="", help="Optional path to hcs-theme.json")
    args = parser.parse_args()

    if args.theme_json and os.path.isfile(args.theme_json):
        try:
            load_theme_json(args.theme_json)
        except Exception as exc:
            print("warning: could not load theme json:", exc)

    qt5_style = "kvantum" if has_qt5_kvantum() else "Fusion"
    outputs = (
        write_qt_palette("qt6ct"),
        point_qtct(
            "qt6ct",
            "kvantum",
            f"{font_family},11,-1,5,400,0,0,0,0,0,0,0,0,0,0,1,Regular,0,0",
            f"{mono_family},11,-1,5,400,0,0,0,0,0,0,0,0,0,0,1,Regular,0,0",
        ),
        write_qt_palette("qt5ct"),
        point_qtct(
            "qt5ct",
            qt5_style,
            f"{font_family},10,-1,5,50,0,0,0,0,0,Regular",
            f"{mono_family},10,-1,5,50,0,0,0,0,0,Regular",
        ),
        write_kde_scheme(),
        write_kdeglobals(),
        write_kvantum(),
    )
    for p in outputs:
        print("wrote", p)
