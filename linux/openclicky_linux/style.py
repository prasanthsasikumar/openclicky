"""The look every OpenClicky surface shares: the Mac's `DesignSystem.swift` tokens (the always-dark
island palette, the pointer's orange-red), one stylesheet, and the helpers that make a window that
floats over the desktop.

Everything is drawn by GTK's CSS: round corners, glass, shadows and the pointer's glow need only a
compositor (every Wayland desktop, and most X11 ones). Pictures (the pointer, the mark) are SVG files
in `assets/`, shown as CSS backgrounds so they stay sharp on a HiDPI or fractionally scaled screen.
Without a compositor (a bare X server) the same windows are drawn square: `is_composited()`.
"""

from __future__ import annotations

from pathlib import Path

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, Gtk  # noqa: E402

# The Mac's `DS.Colors.overlayCursorColor` and `DS.HUD`.
POINTER_COLOUR = "#F0452B"
HUD_POINTER = "#FF5A3C"
HUD_ISLAND = "#000000"
HUD_BAND_CONTROL = "#1A1A1A"
HUD_SURFACE = "#262626"
HUD_TEXT = "#FFFFFF"
HUD_TEXT_2 = "#A3A3A3"
HUD_TEXT_3 = "#8A8A8A"
HUD_LIVE = "#34C77B"
ISLAND_RADIUS = 22
ISLAND_WIDTH = 512
STRIP_WIDTH = 380

ASSETS = Path(__file__).parent / "assets"


def asset_url(name: str) -> str:
    return (ASSETS / name).as_uri()


def is_composited() -> bool:
    screen = Gdk.Screen.get_default()
    return screen is not None and screen.is_composited() and screen.get_rgba_visual() is not None


def see_through(window: Gtk.Window) -> bool:
    """Lets the window's corners and shadows show the desktop behind them. False without a compositor
    (the window stays an opaque rectangle; `.oc-flat` rules then square everything off)."""
    screen = window.get_screen()
    if screen.is_composited() and screen.get_rgba_visual() is not None:
        window.set_visual(screen.get_rgba_visual())
        window.set_app_paintable(True)
        window.get_style_context().add_class("oc-clear")
        return True
    window.get_style_context().add_class("oc-flat")
    return False


def floating_window(accepts_focus: bool = False) -> Gtk.Window:
    """A window that places itself over everything and never takes the keyboard: the pointer, its
    caption, the orb, the island."""
    window = Gtk.Window(type=Gtk.WindowType.POPUP)
    window.set_accept_focus(accepts_focus)
    window.set_keep_above(True)
    see_through(window)
    return window


def icon(name: str, pixels: int = 16) -> Gtk.Image:
    """A symbolic icon from the desktop's theme, coloured like the text around it."""
    image = Gtk.Image.new_from_icon_name(name, Gtk.IconSize.MENU)
    image.set_pixel_size(pixels)
    return image


def mark(pixels: int = 16) -> Gtk.Widget:
    """OpenClicky's mark: the orange pointer, as the island and the setup show it."""
    box = Gtk.Box()
    box.set_size_request(pixels, pixels)
    box.set_valign(Gtk.Align.CENTER)
    box.set_halign(Gtk.Align.CENTER)
    box.get_style_context().add_class("oc-mark")
    return box


def add_class(widget: Gtk.Widget, *names: str) -> Gtk.Widget:
    context = widget.get_style_context()
    for name in names:
        context.add_class(name)
    return widget


# The theme's own button and entry look (borders, gradients, shadows) is taken off inside `.oc-dark`
# surfaces, which are always dark whatever the desktop's theme is: they are part of the island.
_CSS = f"""
/* Ordinary windows: the theme's dark variant with OpenClicky's accent instead of the theme's. */
.oc-window stacksidebar row:selected {{ background-color: {POINTER_COLOUR}; color: #ffffff; }}
.oc-window stacksidebar row {{ padding: 5px 6px; border-radius: 8px; margin: 1px 6px; }}
.oc-window stacksidebar list, .oc-window stacksidebar {{ background-color: transparent; border: none; }}
.oc-window button.suggested-action {{ background-image: none; background-color: {POINTER_COLOUR}; color: #ffffff; border-color: transparent; }}
.oc-window button.suggested-action:hover {{ background-color: {HUD_POINTER}; }}
.oc-window checkbutton check:checked, .oc-window radiobutton radio:checked {{ background-image: none; background-color: {POINTER_COLOUR}; border-color: {POINTER_COLOUR}; color: #ffffff; }}
.oc-window scale highlight {{ background-image: none; background-color: {POINTER_COLOUR}; border-color: {POINTER_COLOUR}; }}
.oc-window switch:checked {{ background-image: none; background-color: {POINTER_COLOUR}; }}
.oc-window entry:focus, .oc-window combobox button:focus {{ border-color: {POINTER_COLOUR}; box-shadow: none; }}
window.oc-clear, window.oc-clear > decoration {{ background-color: transparent; background-image: none; box-shadow: none; border: none; }}
.oc-mark {{ background-image: url("{asset_url('mark.svg')}"); background-size: contain; background-repeat: no-repeat; background-position: center; }}
.oc-pointer {{ background-image: url("{asset_url('pointer.svg')}"); background-size: 100% 100%; background-repeat: no-repeat; }}
.oc-flat.oc-pointer, .oc-flat .oc-pointer {{ background-image: none; background-color: {POINTER_COLOUR}; }}

.oc-caption {{ background-color: {POINTER_COLOUR}; border-radius: 13px; padding: 7px 13px 8px 13px; margin: 8px;
  box-shadow: 0 1px 3px rgba(0,0,0,0.35); }}
.oc-caption label {{ color: #ffffff; font-size: 11pt; font-weight: 600; }}
.oc-flat .oc-caption {{ border-radius: 0; margin: 0; box-shadow: none; }}

.oc-dark {{ color: {HUD_TEXT}; }}
.oc-dark label {{ color: {HUD_TEXT}; }}
.oc-dark .dim, .oc-dark label.dim {{ color: {HUD_TEXT_2}; }}
.oc-dark .dimmer, .oc-dark label.dimmer {{ color: {HUD_TEXT_3}; }}
.oc-dark .small {{ font-size: 9.5pt; }}
.oc-dark .strong {{ font-weight: 700; }}
.oc-dark .title {{ font-size: 15pt; font-weight: 800; }}
.oc-dark button {{ color: {HUD_TEXT}; background-image: none; background-color: {HUD_BAND_CONTROL}; border: none; box-shadow: none;
  text-shadow: none; -gtk-icon-shadow: none; outline-width: 0; border-radius: 999px; min-height: 26px; min-width: 0; padding: 0 12px;
  font-size: 9.5pt; font-weight: 600; transition: background-color 120ms ease; }}
.oc-dark button label {{ color: inherit; }}
.oc-dark button:hover {{ background-color: #2E2E2E; }}
.oc-dark button:active {{ background-color: #3A3A3A; }}
.oc-dark button:disabled {{ opacity: 0.45; }}
.oc-dark button.round {{ min-width: 30px; min-height: 30px; padding: 0; }}
.oc-dark button.on {{ color: {HUD_POINTER}; }}
.oc-dark button.primary {{ background-color: {HUD_POINTER}; color: #1a0d09; font-size: 10.5pt; font-weight: 700; min-height: 34px; padding: 0 18px;
  border-radius: 12px; }}
.oc-dark button.primary:hover {{ background-color: #FF6E53; }}
.oc-dark button.primary:active {{ background-color: #E64E33; }}
.oc-dark button.quiet {{ background-color: transparent; color: {HUD_TEXT_2}; font-weight: 500; }}
.oc-dark button.quiet:hover {{ color: {HUD_TEXT}; background-color: rgba(255,255,255,0.08); }}
.oc-dark .capsule {{ background-color: {HUD_BAND_CONTROL}; border-radius: 999px; padding: 3px; }}
.oc-dark .capsule button {{ background-color: transparent; color: {HUD_TEXT_2}; min-height: 24px; padding: 0 12px; }}
.oc-dark .capsule button:hover {{ color: {HUD_TEXT}; }}
.oc-dark .capsule button.chosen {{ background-color: rgba(255,255,255,0.18); color: {HUD_TEXT}; }}
.oc-dark .key {{ background-color: {HUD_SURFACE}; border-radius: 6px; padding: 1px 7px 2px 7px; font-size: 9pt; font-weight: 600;
  color: {HUD_TEXT}; box-shadow: inset 0 -1px 0 rgba(255,255,255,0.10); }}
.oc-dark .key.lit {{ background-color: {HUD_POINTER}; color: #1a0d09; box-shadow: inset 0 -2px 0 rgba(0,0,0,0.18); }}
.oc-dark .tile {{ background-color: #1C1C1C; border-radius: 12px; padding: 9px 12px 10px 12px; border: 1px solid rgba(255,255,255,0.08); }}
.oc-dark .live-dot {{ background-color: {HUD_POINTER}; border-radius: 999px; min-width: 8px; min-height: 8px; }}
.oc-dark .live-dot.green {{ background-color: {HUD_LIVE}; }}
.oc-dark entry {{ background-image: none; background-color: {HUD_BAND_CONTROL}; color: {HUD_TEXT}; border: 1px solid rgba(255,255,255,0.10);
  box-shadow: none; border-radius: 10px; min-height: 34px; padding: 0 12px; caret-color: {HUD_POINTER}; }}
.oc-dark entry:focus {{ border-color: {HUD_POINTER}; }}
.oc-dark entry placeholder, .oc-dark entry.placeholder {{ color: {HUD_TEXT_3}; }}
.oc-dark entry selection {{ background-color: rgba(255,90,60,0.45); color: #ffffff; }}
.oc-dark checkbutton label {{ color: {HUD_TEXT}; }}
.oc-dark checkbutton check {{ background-image: none; background-color: {HUD_SURFACE}; border: 1px solid rgba(255,255,255,0.18); border-radius: 6px;
  min-width: 18px; min-height: 18px; color: #1a0d09; box-shadow: none; -gtk-icon-shadow: none; }}
.oc-dark checkbutton check:checked {{ background-color: {HUD_POINTER}; border-color: {HUD_POINTER}; }}
.oc-dark combobox button {{ border-radius: 10px; min-height: 30px; padding: 0 10px; font-weight: 500; }}
.oc-dark levelbar trough {{ background-color: {HUD_SURFACE}; border: none; border-radius: 999px; min-height: 6px; padding: 0; box-shadow: none; }}
.oc-dark levelbar block {{ border: none; border-radius: 999px; min-height: 6px; background-color: transparent; }}
.oc-dark levelbar block.filled {{ background-color: {HUD_LIVE}; }}
.oc-dark progressbar trough {{ background-color: {HUD_SURFACE}; border: none; border-radius: 999px; min-height: 6px; }}
.oc-dark progressbar progress {{ background-color: {HUD_POINTER}; border: none; border-radius: 999px; min-height: 6px; background-image: none; }}
.oc-dark tooltip {{ color: {HUD_TEXT}; }}

.oc-island {{ background-color: {HUD_ISLAND}; border-radius: 0 0 {ISLAND_RADIUS}px {ISLAND_RADIUS}px; padding: 12px 18px 16px 18px; font-size: 10.5pt; }}
.oc-island.side-left {{ border-radius: 0 {ISLAND_RADIUS}px {ISLAND_RADIUS}px 0; }}
.oc-island.side-right {{ border-radius: {ISLAND_RADIUS}px 0 0 {ISLAND_RADIUS}px; }}
.oc-island.peek {{ padding: 6px 16px 8px 14px; border-radius: 0 0 15px 15px; }}
.oc-island.busy {{ padding: 5px 6px 6px 16px; border-radius: 0 0 18px 18px; }}
.oc-island.side-left.peek, .oc-island.side-left.busy {{ border-radius: 0 15px 15px 0; }}
.oc-island.side-right.peek, .oc-island.side-right.busy {{ border-radius: 15px 0 0 15px; }}
.oc-island-handle {{ background-color: {HUD_ISLAND}; border-radius: 0 0 9px 9px; }}
.oc-island-handle.side-left {{ border-radius: 0 9px 9px 0; }}
.oc-island-handle.side-right {{ border-radius: 9px 0 0 9px; }}
.oc-flat .oc-island, .oc-flat .oc-island-handle {{ border-radius: 0; }}
/* The top island as the Mac draws it: its shape is painted under the children (`Island._paint`), so the
   CSS only makes room for the flares at its top corners. */
.oc-island.eared, .oc-island.eared.open, .oc-island-handle.pill {{ background-color: transparent; background-image: none; border-radius: 0; }}
.oc-island.eared {{ padding-left: 28px; padding-right: 28px; }}
.oc-island.eared.peek {{ padding: 8px 26px 9px 24px; }}
.oc-island.eared.busy {{ padding: 8px 18px 10px 26px; }}
.oc-island.eared.open {{ padding: 10px 34px 22px 34px; }}
.oc-island-handle.pill {{ margin-top: 3px; }}
.oc-dark .tabs {{ background-color: {HUD_BAND_CONTROL}; border-radius: 999px; padding: 3px; }}
.oc-dark .tabs button {{ background-color: transparent; min-width: 26px; min-height: 22px; padding: 0; border-radius: 999px; opacity: 0.62; }}
.oc-dark .tabs button:hover {{ opacity: 1; }}
.oc-dark .tabs button.chosen {{ background-color: rgba(255,255,255,0.16); opacity: 1; }}
.oc-dark button.band-icon {{ background-color: transparent; min-width: 26px; min-height: 26px; padding: 0; border-radius: 999px; }}
.oc-dark button.band-icon:hover, .oc-dark button.band-icon.on {{ background-color: rgba(255,255,255,0.12); }}
.oc-dark button.band-icon.small-stop {{ min-width: 20px; min-height: 20px; opacity: 0.7; }}
.oc-dark button.round-control {{ background-color: rgba(255,255,255,0.14); min-width: 30px; min-height: 30px; padding: 0; border-radius: 999px; }}
.oc-dark .artwork {{ border-radius: 10px; background-image: linear-gradient(to bottom, #D97A4E, #B9583A); }}
.oc-dark .artwork.empty {{ background-image: linear-gradient(to bottom, #4A4A4C, #2C2C2E); }}
.oc-dark .live-bar {{ background-color: {HUD_POINTER}; min-height: 2px; border-radius: 999px; margin: 2px 160px 4px 0; }}
.oc-dark button.shelf-item {{ background-color: transparent; padding: 6px 10px; border-radius: 10px; }}
.oc-dark button.shelf-item:hover {{ background-color: rgba(255,255,255,0.08); }}
.oc-tour {{ padding: 20px 40px 24px 40px; min-width: 430px; }}
.oc-flat .oc-tour {{ background-color: {HUD_ISLAND}; }}
.oc-tour .tour-title {{ font-size: 13.5pt; font-weight: 700; color: {HUD_TEXT}; }}
.oc-tour .tour-detail {{ font-size: 10.5pt; color: {HUD_TEXT_2}; }}
.oc-tour .tour-status {{ font-size: 10.5pt; font-weight: 600; color: #7FD08C; }}
.oc-tour .tour-dash {{ background-color: #2E2E2E; border-radius: 2px; min-width: 18px; min-height: 3px; }}
.oc-tour .tour-dash.done {{ background-color: #E2673F; }}
.oc-tour .tour-key {{ background-color: #1C1C1E; border: 1px solid rgba(255,255,255,0.16); border-radius: 9px; min-width: 34px; min-height: 34px;
  padding: 0 6px; font-size: 11pt; font-weight: 700; color: {HUD_TEXT}; }}
.oc-tour .tour-badge {{ background-color: #2B211D; border-radius: 999px; min-width: 54px; min-height: 54px; }}
.oc-tour .tour-check {{ background-color: #E2673F; border-radius: 999px; min-width: 24px; min-height: 24px; }}
.oc-tour button.primary {{ background-color: #D2613F; color: #1a0d09; border-radius: 9px; min-height: 30px; padding: 0 14px; font-size: 10.5pt; }}
.oc-tour button.quiet {{ font-size: 10pt; min-height: 22px; }}

.oc-ask {{ background-color: rgba(10,10,10,0.96); border-radius: 18px; padding: 10px 14px 10px 16px; margin: 20px;
  border: 1px solid rgba(255,255,255,0.10); box-shadow: 0 3px 8px rgba(0,0,0,0.45); }}
.oc-ask entry {{ background-color: transparent; border: none; min-height: 34px; padding: 0 2px; font-size: 13.5pt; }}
.oc-ask entry:focus {{ border: none; }}
.oc-flat .oc-ask {{ border-radius: 0; margin: 0; box-shadow: none; }}
.oc-ask.eared {{ background-color: transparent; border: none; box-shadow: none; border-radius: 0; margin: 0; padding: 30px 34px 18px 34px; }}
.oc-ask entry {{ font-size: 11.5pt; caret-color: #6E8BFF; }}
.oc-ask .esc-cap {{ background-color: #2A2A2C; border-radius: 5px; padding: 1px 6px; font-size: 8pt; font-weight: 600; color: {HUD_TEXT_2}; }}
.oc-goodbye {{ padding: 30px 40px 24px 40px; }}
.oc-goodbye.flat {{ background-color: {HUD_ISLAND}; }}
.oc-goodbye label {{ color: {HUD_TEXT}; font-size: 10.5pt; font-weight: 600; }}
.oc-ask .placeholder {{ color: {HUD_TEXT_2}; font-size: 11.5pt; }}

.oc-card {{ background-color: {HUD_ISLAND}; border-radius: 26px; padding: 26px 28px 22px 28px; margin: 30px;
  border: 1px solid rgba(255,255,255,0.09); box-shadow: 0 4px 12px rgba(0,0,0,0.45); }}
.oc-flat .oc-card {{ border-radius: 0; margin: 0; box-shadow: none; }}
.oc-card .headline {{ font-size: 19pt; font-weight: 800; }}
.oc-card .detail {{ font-size: 11pt; color: {HUD_TEXT_2}; }}
.oc-card .dash {{ background-color: #2A2A2A; border-radius: 2px; min-width: 22px; min-height: 4px; }}
.oc-card .dash.done {{ background-color: {HUD_POINTER}; }}
.oc-card .step-mark {{ font-size: 13pt; min-width: 24px; color: {HUD_TEXT_3}; }}
.oc-card .step-mark.asking {{ color: {HUD_POINTER}; }}
.oc-card .step-mark.good {{ color: {HUD_LIVE}; }}
.oc-card .step-mark.bad {{ color: #FF6B5E; }}
.oc-card .good {{ color: {HUD_LIVE}; }}
.oc-card .bad {{ color: #FF8A7E; }}
.oc-card .mock-window {{ background-color: #141414; border: 1px solid rgba(255,255,255,0.10); border-radius: 12px; }}
.oc-card .mock-bar {{ background-color: #2A2A2A; border-radius: 4px; }}
.oc-card .mock-light {{ background-color: #3A3A3A; border-radius: 5px; }}
.oc-card .mock-button {{ background-color: #2E2E2E; border-radius: 7px; font-size: 9pt; color: {HUD_TEXT_2}; }}
.oc-card .mock-caption {{ background-color: {POINTER_COLOUR}; color: #ffffff; border-radius: 10px; padding: 3px 10px 4px 10px; font-size: 9.5pt; font-weight: 600; }}
"""

_installed = False


def install() -> None:
    """Loads the stylesheet for the whole app, once."""
    global _installed
    if _installed or Gdk.Screen.get_default() is None:
        return
    _installed = True
    # OpenClicky is dark everywhere, as on the Mac's island: the ordinary windows (Settings, Your
    # words) take the theme's own dark variant, so every stock widget in them matches.
    settings = Gtk.Settings.get_default()
    if settings is not None:
        settings.set_property("gtk-application-prefer-dark-theme", True)
    provider = Gtk.CssProvider()
    provider.load_from_data(_CSS.encode())
    Gtk.StyleContext.add_provider_for_screen(Gdk.Screen.get_default(), provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 2)
