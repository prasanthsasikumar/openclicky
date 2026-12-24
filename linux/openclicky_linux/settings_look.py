"""The Settings window's look, the same as the Mac's (`SettingsPages.swift`, `SettingsLook`): a grey
sidebar of pages with coloured icon tiles, and pages drawn as grouped forms. Each page opens with a
header card (its icon large, its name, one line on what it holds), then groups of rows on a soft
card: a row's name and a line under it on the left, its control on the right, a hairline between
rows. Light or dark, picked with the sun / moon button in the window's toolbar.

Everything here is drawn by GTK's CSS with OpenClicky's own colours (sampled from the Mac app),
never the desktop theme's, so the window looks the same on GNOME, KDE, Xfce or anything else. The
icons are symbolic SVGs in `assets/icons` (recoloured by GTK like the theme's own).
"""

from __future__ import annotations

from typing import Callable, Iterable

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, GLib, Gtk, Pango  # noqa: E402

from .style import ASSETS  # noqa: E402

LIGHT, DARK = "light", "dark"
APPEARANCE_KEY = "settingsAppearance"  # preferences: "light" or "dark"

# The pages' tile colours (`DictationSettingsPage.tint`) and the feature tiles' beside a row.
TINTS = {
    "blue": ("#3E9BFF", "#0A84FF"),
    "purple": ("#C27BEA", "#AF52DE"),
    "black": ("#3A3A3C", "#1C1C1E"),
    "green": ("#5BD87A", "#34C759"),
    "indigo": ("#7D7BF0", "#5E5CE6"),
    "grey": ("#A5A5AA", "#8E8E93"),
    "red": ("#FF6B6B", "#E5484D"),
    "orange": ("#FFB340", "#FF9500"),
    "yellow": ("#FFD94D", "#F5C400"),
    "teal": ("#5AC8FA", "#32ADE6"),
    "signal": ("#E0694A", "#C2452A"),
}

# Light and dark, as the Mac draws them (sampled from its screenshots).
PALETTES = {
    LIGHT: {
        "sidebar": "#EDEDEE", "selected": "#D7D7D8", "content": "#FFFFFF", "card": "#F7F7F7", "hairline": "#E6E6E6",
        "text": "#1D1D1F", "secondary": "#7A7A7E", "tertiary": "#B0B0B4", "control": "#E4E4E4", "control_hover": "#DADADA",
        "field": "#FFFFFF", "field_border": "#D9D9DB", "keycap": "#FFFFFF", "switch_off": "#E2E2E4", "switch_on": "#4F6AEA",
        "accent": "#B4532F", "accent_text": "#FFFFFF", "danger": "#CB513D", "danger_fill": "#F0D9D5", "good": "#5FAE4A",
        "badge_good": "#E2EFDD", "badge_good_text": "#4E8E3A", "badge": "#E6E6E8", "badge_text": "#6D6D72",
        "search": "#E2E2E3", "round_button": "#F9F9F9", "round_border": "#E0E0E0", "highlight": "rgba(255, 214, 10, 0.38)",
        "segment_on": "#FFFFFF", "segment_shadow": "rgba(0,0,0,0.12)", "link": "#2F63D8", "scrollbar": "rgba(0,0,0,0.38)",
    },
    DARK: {
        "sidebar": "#272528", "selected": "#3A383B", "content": "#202021", "card": "#2A2A2B", "hairline": "#353536",
        "text": "#F2F2F4", "secondary": "#9B9BA0", "tertiary": "#66666B", "control": "#3A3A3B", "control_hover": "#454546",
        "field": "#1C1C1D", "field_border": "#3E3E40", "keycap": "#3A3A3B", "switch_off": "#3E3E40", "switch_on": "#5B74F0",
        "accent": "#C05A39", "accent_text": "#FFFFFF", "danger": "#E0705D", "danger_fill": "#4A2C27", "good": "#6FBF57",
        "badge_good": "#2D4227", "badge_good_text": "#79C35F", "badge": "#3A3A3C", "badge_text": "#A8A8AD",
        "search": "#343235", "round_button": "#2B2B2C", "round_border": "#3A3A3B", "highlight": "rgba(255, 214, 10, 0.30)",
        "segment_on": "#636366", "segment_shadow": "rgba(0,0,0,0.30)", "link": "#6C9BFF", "scrollbar": "rgba(255,255,255,0.38)",
    },
}


def _palette_css(mode: str, colours: dict[str, str]) -> str:
    s = f".oc-settings.{mode}"
    c = colours
    return f"""
{s} {{ background-color: {c['content']}; color: {c['text']}; }}
{s} label {{ color: {c['text']}; }}
{s} .secondary, {s} label.secondary {{ color: {c['secondary']}; }}
{s} .tertiary, {s} label.tertiary {{ color: {c['tertiary']}; }}
{s} .danger-text, {s} label.danger-text {{ color: {c['danger']}; }}
{s} .good-text, {s} label.good-text {{ color: {c['good']}; }}
{s} .sidebar-pane, {s} headerbar.sidebar-bar {{ background-color: {c['sidebar']}; }}
{s} .content-pane, {s} headerbar.content-bar, {s} .content-pane scrolledwindow, {s} .content-pane viewport {{ background-color: {c['content']}; }}
{s} .sidebar-pane list {{ background-color: transparent; }}
{s} .sidebar-pane list row:selected, {s} .sidebar-pane list row.chosen {{ background-color: {c['selected']}; }}
{s} .sidebar-pane list row:hover {{ background-color: alpha({c['selected']}, 0.55); }}
{s} .sidebar-pane list row:selected label, {s} .sidebar-pane list row.chosen label {{ color: {c['text']}; }}
{s} .sidebar-pane list row.no-match {{ opacity: 0.45; }}
{s} .sidebar-foot {{ border-top: 1px solid {c['hairline']}; }}
{s} .avatar {{ background-color: {c['tertiary']}; color: #FFFFFF; }}
{s} .avatar label {{ color: #FFFFFF; }}
{s} entry.search {{ background-color: {c['search']}; color: {c['text']}; border: 1px solid alpha({c['text']}, 0.06); }}
{s} entry.search image {{ color: {c['secondary']}; }}
{s} .card {{ background-color: {c['card']}; }}
{s} .card > .row:not(.first) {{ border-top: 1px solid {c['hairline']}; }}
{s} .divider {{ background-color: {c['hairline']}; }}
{s} button.round {{ background-color: {c['round_button']}; border: 1px solid {c['round_border']}; color: {c['secondary']}; }}
{s} button.round:hover {{ background-color: {c['control']}; }}
{s} button.round:disabled {{ color: {c['tertiary']}; }}
{s} button.plain-button {{ background-color: {c['control']}; color: {c['text']}; }}
{s} button.plain-button:hover {{ background-color: {c['control_hover']}; }}
{s} button.plain-button:disabled label {{ color: {c['tertiary']}; }}
{s} button.accent-button {{ background-color: {c['accent']}; }}
{s} button.accent-button label {{ color: {c['accent_text']}; }}
{s} button.danger-button {{ background-color: {c['danger_fill']}; }}
{s} button.danger-button label {{ color: {c['danger']}; }}
{s} button.oc-link-button label {{ color: {c['accent']}; }}
{s} button.row-button:hover {{ background-color: alpha({c['text']}, 0.035); }}
{s} button.row-button image {{ color: {c['tertiary']}; }}
{s} combobox.popup button, {s} button.popup {{ color: {c['text']}; }}
{s} combobox.popup button:hover {{ background-color: alpha({c['text']}, 0.05); }}
{s} combobox.popup arrow, {s} .updown {{ color: {c['secondary']}; background-color: alpha({c['text']}, 0.07); }}
{s} entry {{ background-color: {c['field']}; color: {c['text']}; border: 1px solid {c['field_border']}; }}
{s} entry.link {{ color: {c['link']}; }}
{s} entry placeholder, {s} entry.placeholder {{ color: {c['tertiary']}; }}
{s} entry selection, {s} textview text selection {{ background-color: alpha({c['switch_on']}, 0.35); }}
{s} switch {{ background-color: {c['switch_off']}; border: 1px solid alpha({c['text']}, 0.08); }}
{s} switch:checked {{ background-color: {c['switch_on']}; border-color: {c['switch_on']}; }}
{s} .segmented {{ background-color: {c['control']}; }}
{s} .segmented button label {{ color: {c['text']}; }}
{s} .segmented button:checked {{ background-color: {c['switch_on']}; box-shadow: 0 1px 1px {c['segment_shadow']}; }}
{s} .segmented button:checked label {{ color: #FFFFFF; }}
{s} .segmented.accent button:checked {{ background-color: {c['accent']}; }}
{s} .keycap {{ background-color: {c['keycap']}; border: 1px solid {c['field_border']}; color: {c['text']}; }}
{s} .badge {{ background-color: {c['badge']}; }}
{s} .badge label {{ color: {c['badge_text']}; }}
{s} .badge.good {{ background-color: {c['badge_good']}; }}
{s} .badge.good label {{ color: {c['badge_good_text']}; }}
{s} .dot {{ background-color: {c['good']}; }}
{s} .dot.bad {{ background-color: {c['danger']}; }}
{s} .dot.off {{ background-color: {c['tertiary']}; }}
{s} radio {{ background-color: {c['field']}; border: 1px solid {c['field_border']}; }}
{s} radio:checked {{ background-color: {c['accent']}; border-color: {c['accent']}; color: #FFFFFF; }}
{s} check {{ background-color: {c['field']}; border: 1px solid {c['field_border']}; }}
{s} check:checked {{ background-color: {c['switch_on']}; border-color: {c['switch_on']}; color: #FFFFFF; }}
{s} levelbar trough, {s} progressbar trough, {s} .meter-track {{ background-color: alpha({c['text']}, 0.09); }}
{s} levelbar block.filled {{ background-color: {c['good']}; }}
{s} progressbar progress, {s} .meter-fill {{ background-color: {c['accent']}; }}
{s} scrollbar slider {{ background-color: {c['scrollbar']}; }}
{s} .toast {{ background-color: alpha({c['text']}, 0.86); }}
{s} .toast label {{ color: {c['content']}; }}
{s} .icon-choice.chosen {{ border-color: {c['accent']}; }}
{s} .key-row label.key-name {{ color: {c['text']}; }}
{s} textview, {s} textview text {{ background-color: transparent; color: {c['text']}; }}
{s} .bar {{ background-color: alpha({c['text']}, 0.12); }}
{s} .bar.today {{ background-color: {c['accent']}; }}
{s} .take-icon {{ background-color: {c['control']}; }}
{s} .plus {{ background-color: {c['accent']}; color: #FFFFFF; }}
{s} .plus label, {s} label.plus, {s} button.oc-link-button label.plus {{ color: #FFFFFF; }}
"""


def _tint_css() -> str:
    rules = []
    for name, (top, bottom) in TINTS.items():
        rules.append(f".oc-settings .tile.{name} {{ background-image: linear-gradient(to bottom, {top}, {bottom}); }}")
    return "\n".join(rules)


_SHAPES = """
.oc-settings { font-size: 13px; }
.oc-settings headerbar { border: none; box-shadow: none; background-image: none; min-height: 50px; padding: 0 10px; }
.oc-settings headerbar.sidebar-bar { padding-left: 16px; }
.oc-settings headerbar .page-title { font-size: 15px; font-weight: 600; }
.oc-settings headerbar button.titlebutton { min-width: 12px; min-height: 12px; padding: 0; margin: 0 4px 0 0; border-radius: 999px;
  border: 1px solid rgba(0,0,0,0.12); box-shadow: none; background-image: none; }
.oc-settings headerbar button.titlebutton image { opacity: 0; -gtk-icon-transform: scale(0.6); color: rgba(0,0,0,0.55); }
.oc-settings headerbar button.titlebutton:hover image { opacity: 1; }
.oc-settings headerbar button.titlebutton.close { background-color: #FF5F57; }
.oc-settings headerbar button.titlebutton.minimize { background-color: #FEBC2E; }
.oc-settings headerbar button.titlebutton.maximize { background-color: #28C840; }
.oc-settings.dark headerbar button.titlebutton { border-color: rgba(0,0,0,0.25); }
.oc-settings button { background-image: none; border: none; box-shadow: none; text-shadow: none; -gtk-icon-shadow: none; outline-width: 0; }
.oc-settings button.round { min-width: 34px; min-height: 34px; padding: 0; border-radius: 999px; }
.oc-settings button.plain-button, .oc-settings button.accent-button, .oc-settings button.danger-button {
  border-radius: 6px; min-height: 22px; padding: 1px 11px; font-size: 13px; }
.oc-settings button.oc-link-button { background-color: transparent; padding: 2px 0; min-height: 0; }
.oc-settings button.row-button { background-color: transparent; border-radius: 0; padding: 0; }
.oc-settings .card > button.row-button.row { padding: 8px 0; }
.oc-settings .titlebar, .oc-settings headerbar { border-bottom: none; }
.oc-settings button.small { font-size: 11px; padding: 0 8px; min-height: 20px; }
.oc-settings .sidebar-pane list row { border-radius: 7px; margin: 1px 10px; padding: 6px 8px; min-height: 26px; }
.oc-settings .sidebar-pane list row label { font-size: 15px; }
.oc-settings .sidebar-foot { padding: 0; }
.oc-settings .sidebar-foot .incognito { padding: 10px 14px 10px 14px; }
.oc-settings .sidebar-foot .who { padding: 10px 14px 12px 14px; }
.oc-settings .avatar { border-radius: 999px; min-width: 28px; min-height: 28px; font-weight: 600; font-size: 12px; }
.oc-settings .who-name { font-weight: 600; font-size: 13px; }
.oc-settings .who-detail { font-size: 11px; }
.oc-settings entry { border-radius: 6px; min-height: 24px; padding: 0 8px; box-shadow: none; background-image: none; font-size: 13px; }
.oc-settings entry.search { border-radius: 8px; min-height: 26px; margin: 0 10px; font-size: 13px; }
.oc-settings .page { padding: 18px 20px 28px 20px; }
.oc-settings .card { border-radius: 11px; padding: 0 10px; }
.oc-settings .hero { padding: 12px 10px; }
.oc-settings .hero-title { font-size: 15px; font-weight: 600; }
.oc-settings .hero-detail { font-size: 12px; }
.oc-settings .row { padding: 8px 0; min-height: 22px; }
.oc-settings .row-title { font-size: 13px; }
.oc-settings .row-detail { font-size: 11px; }
.oc-settings .group-title { font-size: 13px; font-weight: 700; margin: 22px 10px 8px 10px; }
.oc-settings .group-title .count { font-weight: 400; font-size: 11px; }
.oc-settings .group-footer { font-size: 11px; margin: 7px 10px 0 10px; }
.oc-settings .tile { border-radius: 5px; min-width: 22px; min-height: 22px; color: #FFFFFF; }
.oc-settings .tile image { color: #FFFFFF; }
.oc-settings .tile.large { border-radius: 10px; min-width: 40px; min-height: 40px; }
.oc-settings .tile.sidebar { border-radius: 5px; min-width: 20px; min-height: 20px; }
.oc-settings switch { border-radius: 999px; min-width: 40px; min-height: 20px; padding: 0; background-image: none; box-shadow: none; }
.oc-settings switch slider { min-width: 18px; min-height: 18px; margin: 1px; border-radius: 999px; background-image: none;
  background-color: #FFFFFF; border: none; box-shadow: 0 1px 2px rgba(0,0,0,0.28); }
.oc-settings switch image { color: transparent; }
.oc-settings .segmented { border-radius: 7px; padding: 2px; }
.oc-settings .segmented button { background-color: transparent; border-radius: 5px; min-height: 18px; padding: 1px 12px; }
.oc-settings combobox.popup button { background-color: transparent; border: none; padding: 2px 4px 2px 8px; min-height: 22px; border-radius: 6px; }
.oc-settings combobox.popup arrow, .oc-settings .updown { -gtk-icon-source: -gtk-icontheme("oc-updown-grey"); min-width: 18px;
  min-height: 18px; border-radius: 5px; margin-left: 6px; }
.oc-settings combobox.popup box { border: none; }
.oc-settings .keycap { border-radius: 5px; min-width: 24px; min-height: 20px; padding: 0 6px; font-size: 12px; }
.oc-settings .badge { border-radius: 4px; padding: 0 5px; }
.oc-settings .badge label { font-size: 10px; font-weight: 600; }
.oc-settings .dot { border-radius: 999px; min-width: 7px; min-height: 7px; }
.oc-settings radio { min-width: 14px; min-height: 14px; border-radius: 999px; background-image: none; box-shadow: none; -gtk-icon-source: none; }
.oc-settings radio:checked { -gtk-icon-source: -gtk-icontheme("radio-checked-symbolic"); }
.oc-settings radiobutton { padding: 0; }
.oc-settings check { min-width: 14px; min-height: 14px; border-radius: 4px; background-image: none; box-shadow: none; -gtk-icon-source: none; }
.oc-settings check:checked { -gtk-icon-source: -gtk-icontheme("oc-check-white"); }
.oc-settings levelbar trough, .oc-settings progressbar trough { border: none; border-radius: 999px; min-height: 6px; padding: 0; box-shadow: none; background-image: none; }
.oc-settings levelbar block { border: none; border-radius: 999px; min-height: 6px; background-image: none; }
.oc-settings levelbar block.empty { background-color: transparent; }
.oc-settings progressbar progress { border: none; border-radius: 999px; min-height: 6px; background-image: none; }
.oc-settings scrollbar { background-color: transparent; border: none; }
.oc-settings scrollbar slider { border-radius: 999px; min-width: 6px; border: none; }
.oc-settings .toast { border-radius: 999px; padding: 7px 16px; margin: 14px; }
.oc-settings .toast label { font-size: 12px; }
.oc-settings .icon-choice { border: 2px solid transparent; border-radius: 12px; padding: 3px; }
.oc-settings .icon-choice-name { font-size: 11px; }
.oc-settings .icon-choice.chosen .icon-choice-name { font-weight: 700; }
.oc-settings .app-icon { min-width: 42px; min-height: 42px; border-radius: 10px; }
.oc-settings .version-title { font-size: 15px; font-weight: 700; }
.oc-settings .meter-track { border-radius: 999px; min-height: 5px; }
.oc-settings .meter-fill { border-radius: 999px; min-height: 5px; }
.oc-settings .big-number { font-size: 28px; font-weight: 700; }
.oc-settings .bar { border-radius: 2px; min-width: 14px; }
.oc-settings .take-icon { border-radius: 5px; min-width: 18px; min-height: 18px; }
.oc-settings .plus { border-radius: 999px; min-width: 15px; min-height: 15px; font-size: 12px; font-weight: 700; }
.oc-settings .mono { font-family: monospace; font-size: 12px; }
.oc-settings textview { font-size: 13px; }
"""

_installed = False


def install() -> None:
    """The icons and the stylesheet, once for the whole app."""
    global _installed
    if _installed or Gdk.Screen.get_default() is None:
        return
    _installed = True
    Gtk.IconTheme.get_default().append_search_path(str(ASSETS / "icons"))
    provider = Gtk.CssProvider()
    css = _SHAPES + _tint_css() + "".join(_palette_css(mode, colours) for mode, colours in PALETTES.items())
    provider.load_from_data(css.encode())
    Gtk.StyleContext.add_provider_for_screen(Gdk.Screen.get_default(), provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 3)


def add_class(widget: Gtk.Widget, *names: str) -> Gtk.Widget:
    context = widget.get_style_context()
    for name in names:
        if name:
            context.add_class(name)
    return widget


def set_class(widget: Gtk.Widget, name: str, on: bool) -> None:
    (widget.get_style_context().add_class if on else widget.get_style_context().remove_class)(name)


def icon(name: str, pixels: int = 16, colour: str = "grey") -> Gtk.Image:
    """One of OpenClicky's icons (`assets/icons/oc-<name>-<colour>.svg`): white on a tile, grey elsewhere.
    Not symbolic ones: GTK 3 fills every shape of those, and these are drawn with outlines."""
    image = Gtk.Image.new_from_icon_name(f"oc-{name}-{colour}", Gtk.IconSize.MENU)
    image.set_pixel_size(pixels)
    return image


def label(text: str = "", *classes: str, wrap: bool = False, xalign: float = 0.0, markup: bool = False,
          max_width: int | None = None) -> Gtk.Label:
    widget = Gtk.Label(xalign=xalign)
    if markup:
        widget.set_markup(text)
    else:
        widget.set_text(text)
    if wrap:
        widget.set_line_wrap(True)
        widget.set_line_wrap_mode(Pango.WrapMode.WORD_CHAR)
    if max_width:
        widget.set_max_width_chars(max_width)
    add_class(widget, *classes)
    return widget


def tile(symbol: str, tint: str, size: str = "") -> Gtk.Widget:
    """A page's or a feature's icon: white on a small rounded tile of its colour."""
    pixels = {"large": 21, "sidebar": 13}.get(size, 13)
    box = Gtk.Box()
    add_class(box, "tile", tint, size)
    picture = icon(symbol, pixels, "white")
    picture.set_halign(Gtk.Align.CENTER)
    picture.set_valign(Gtk.Align.CENTER)
    box.set_center_widget(picture)
    box.set_valign(Gtk.Align.CENTER)
    box.set_halign(Gtk.Align.CENTER)
    return box


def button(text: str, kind: str = "plain", on_click: Callable[[], None] | None = None, small: bool = False) -> Gtk.Button:
    """A Mac push button: plain (grey), accent (the orange one), danger (pink with red words) or text."""
    widget = Gtk.Button(label=text)
    add_class(widget, "oc-link-button" if kind == "text" else f"{kind}-button", "small" if small else "")
    widget.set_valign(Gtk.Align.CENTER)
    if on_click is not None:
        widget.connect("clicked", lambda _button: on_click())
    return widget


def round_button(symbol: str, tooltip: str, on_click: Callable[[], None]) -> Gtk.Button:
    widget = Gtk.Button()
    widget.add(icon(symbol, 16))
    widget.set_tooltip_text(tooltip)
    add_class(widget, "round")
    widget.set_valign(Gtk.Align.CENTER)
    widget.connect("clicked", lambda _button: on_click())
    return widget


def switch() -> Gtk.Switch:
    widget = Gtk.Switch()
    widget.set_valign(Gtk.Align.CENTER)
    widget.set_halign(Gtk.Align.END)
    return widget


def popup(choices: Iterable[tuple[str, str]] = ()) -> Gtk.ComboBoxText:
    """A Mac pop-up button: the choice's name and the small up-down chevrons, no border."""
    combo = Gtk.ComboBoxText()
    for value, text in choices:
        combo.append(value, text)
    add_class(combo, "popup")
    combo.set_valign(Gtk.Align.CENTER)
    for cell in combo.get_cells():
        cell.set_property("ellipsize", Pango.EllipsizeMode.END)
        cell.set_property("max-width-chars", 26)
    return combo


def entry(placeholder: str = "", secret: bool = False, width: int = 26, link: bool = False) -> Gtk.Entry:
    widget = Gtk.Entry()
    widget.set_placeholder_text(placeholder)
    widget.set_visibility(not secret)
    widget.set_width_chars(width)
    widget.set_valign(Gtk.Align.CENTER)
    if link:
        add_class(widget, "link")
    return widget


def keycaps(keys: Iterable[str], gesture: str | None = None) -> Gtk.Box:
    """One cap per key and the gesture beside them ("⌃ ⌥ hold")."""
    box = Gtk.Box(spacing=4)
    box.set_valign(Gtk.Align.CENTER)
    for key in keys:
        cap = label(key, "keycap", xalign=0.5)
        cap.set_valign(Gtk.Align.CENTER)
        box.pack_start(cap, False, False, 0)
    if gesture:
        words = label(gesture, "secondary")
        words.set_margin_start(4)
        box.pack_start(words, False, False, 0)
    return box


def badge(text: str, good: bool = False) -> Gtk.Box:
    box = Gtk.Box()
    add_class(box, "badge", "good" if good else "")
    box.pack_start(label(text), False, False, 0)
    box.set_valign(Gtk.Align.CENTER)
    return box


def status_dot(text: str, state: str = "good") -> Gtk.Box:
    """A coloured dot and a word: "● Allowed"."""
    box = Gtk.Box(spacing=6)
    dot = Gtk.Box()
    dot.set_valign(Gtk.Align.CENTER)
    add_class(dot, "dot", "" if state == "good" else state)
    box.pack_start(dot, False, False, 0)
    words = label(text, "secondary")
    box.pack_start(words, False, False, 0)
    box.set_valign(Gtk.Align.CENTER)
    box.dot, box.words = dot, words
    return box


class Segmented:
    """A Mac segmented control ("Auto-detect | Pin one"), one choice at a time."""

    def __init__(self, choices: Iterable[tuple[str, str]], accent: bool = False) -> None:
        self.box = Gtk.Box(spacing=0, homogeneous=True)
        add_class(self.box, "segmented", "accent" if accent else "")
        self.box.set_valign(Gtk.Align.CENTER)
        self.buttons: dict[str, Gtk.ToggleButton] = {}
        self._quiet = False
        self.on_change: Callable[[str], None] = lambda _value: None
        for value, text in choices:
            toggle = Gtk.ToggleButton(label=text)
            toggle.connect("toggled", self._toggled, value)
            self.buttons[value] = toggle
            self.box.pack_start(toggle, True, True, 0)
        self.value: str | None = None

    def _toggled(self, toggle: Gtk.ToggleButton, value: str) -> None:
        if self._quiet:
            return
        if not toggle.get_active():
            # Clicking the chosen segment keeps it chosen.
            self._quiet = True
            toggle.set_active(True)
            self._quiet = False
            return
        self.set_active_id(value)
        self.on_change(value)

    def set_active_id(self, value: str | None) -> None:
        self._quiet = True
        for key, toggle in self.buttons.items():
            toggle.set_active(key == value)
        self._quiet = False
        self.value = value

    def get_active_id(self) -> str | None:
        return self.value


class Card:
    """A group's rounded card. Rows are separated by hairlines; the first visible row has none."""

    def __init__(self) -> None:
        self.box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        add_class(self.box, "card")

    def add(self, widget: Gtk.Widget) -> Gtk.Widget:
        add_class(widget, "row")
        self.box.pack_start(widget, False, False, 0)
        widget.connect("notify::visible", lambda *_: self.mark_first())
        self.mark_first()
        return widget

    def mark_first(self) -> None:
        first = True
        for child in self.box.get_children():
            set_class(child, "first", first and child.get_visible())
            if child.get_visible():
                first = False


class Row:
    """A setting: its name and a line on it at the left, its control at the right (`SettingsRow`)."""

    def __init__(self, title: str, detail: str | None = None, control: Gtk.Widget | None = None,
                 leading: Gtk.Widget | None = None, top_aligned: bool = False) -> None:
        self.box = Gtk.Box(spacing=12)
        if leading is not None:
            leading.set_valign(Gtk.Align.START if top_aligned else Gtk.Align.CENTER)
            self.box.pack_start(leading, False, False, 0)
        words = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        words.set_valign(Gtk.Align.CENTER)
        self.title_label = label(title, "row-title", wrap=True)
        words.pack_start(self.title_label, False, False, 0)
        self.detail_label = label(detail or "", "row-detail", "secondary", wrap=True, max_width=58)
        self.detail_label.set_no_show_all(not detail)
        words.pack_start(self.detail_label, False, False, 0)
        self.words = words
        self.box.pack_start(words, True, True, 0)
        self.trailing = Gtk.Box(spacing=8)
        self.trailing.set_valign(Gtk.Align.START if top_aligned else Gtk.Align.CENTER)
        self.box.pack_end(self.trailing, False, False, 0)
        if control is not None:
            self.trailing.pack_end(control, False, False, 0)
        self.title, self.detail = title, detail or ""

    def set_detail(self, detail: str) -> None:
        self.detail = detail
        self.detail_label.set_text(detail)
        self.detail_label.set_no_show_all(not detail)
        self.detail_label.set_visible(bool(detail))

    def add_under(self, widget: Gtk.Widget) -> None:
        """Something under the row's words (a meter, a test's verdict, a second line of buttons)."""
        self.words.pack_start(widget, False, False, 0)

    def highlight(self, words: list[str]) -> None:
        """Marks every word of a search in the row's name and line, as the Mac's search does."""
        for widget, text in ((self.title_label, self.title), (self.detail_label, self.detail)):
            widget.set_markup(highlighted(text, words) if words else GLib.markup_escape_text(text))


def highlighted(text: str, words: list[str]) -> str:
    """`text` as Pango markup with each of `words` (any case) on a yellow highlighter."""
    lowered = text.lower()
    marks = [False] * len(text)
    for word in words:
        start = lowered.find(word)
        while word and start != -1:
            for index in range(start, start + len(word)):
                marks[index] = True
            start = lowered.find(word, start + 1)
    pieces, index = [], 0
    while index < len(text):
        end = index
        while end < len(text) and marks[end] == marks[index]:
            end += 1
        piece = GLib.markup_escape_text(text[index:end])
        pieces.append(f'<span background="#FFE36E" foreground="#1D1D1F">{piece}</span>' if marks[index] else piece)
        index = end
    return "".join(pieces)


def group_title(text: str, count: str | None = None) -> Gtk.Label:
    markup = GLib.markup_escape_text(text)
    if count:
        markup += f"  <span weight='normal' size='small' alpha='65%'>{GLib.markup_escape_text(count)}</span>"
    return label(markup, "group-title", markup=True)


def group_footer(text: str, markup: bool = False) -> Gtk.Label:
    return label(text, "group-footer", "secondary", wrap=True, markup=markup, max_width=80)


def hero(symbol: str, tint: str, title: str, detail: str) -> tuple[Gtk.Widget, Gtk.Label]:
    """A page's header card: its icon large on its colour, its name and one line on what it holds."""
    card = Card()
    box = Gtk.Box(spacing=12)
    add_class(box, "hero")
    box.pack_start(tile(symbol, tint, "large"), False, False, 0)
    words = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
    words.set_valign(Gtk.Align.CENTER)
    words.pack_start(label(title, "hero-title"), False, False, 0)
    detail_label = label(detail, "hero-detail", "secondary", wrap=True)
    words.pack_start(detail_label, False, False, 0)
    box.pack_start(words, True, True, 0)
    card.box.pack_start(box, False, False, 0)
    return card.box, detail_label


def chevron() -> Gtk.Image:
    image = icon("chevron-right", 11)
    add_class(image, "tertiary")
    return image
