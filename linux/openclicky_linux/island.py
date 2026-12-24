"""The island (the Mac's `NotchHUD`): a small black shape at the top centre of the screen, under the
desktop's top bar, or a drawer on the left or right edge (Settings → General → Where OpenClicky
lives; "hidden" shows nothing until a shortcut is used).

- **collapsed**: a thin handle;
- **peek**: hovering shows the pointer's status (or a live coding session, or the track playing)
  and "click to open";
- **busy**: while OpenClicky listens, thinks, speaks, guides or an agent works, a strip says which,
  with a stop button (esc's job);
- **open**: a click shows the band (the pointer's status, the voice on or off, dock the pointer,
  Settings, quit) and under it one component at a time: Shortcuts, Transcript (the last take),
  Agent, and every plugin switched on (`island_plugins.py`), in the order Settings gives.

The black melts into a see-through glass below it, as far as Settings → General → Glass says (0:
all black). On Wayland the island is an XWayland window like the rest of OpenClicky's.
"""

from __future__ import annotations

import threading
import os
import time
from dataclasses import dataclass
from typing import Any, Callable

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("Pango", "1.0")
from gi.repository import Gdk, GLib, Gtk, Pango  # noqa: E402

from . import island_plugins, preferences, style  # noqa: E402
from . import settings_look  # noqa: E402

PLACEMENTS = (("notch", "Top of the screen"), ("left", "Left edge"), ("right", "Right edge"), ("hidden", "Hidden"))
PLACEMENT_DETAILS = {"notch": "Hangs from the top of the screen. Hover to peek, click to open.",
                     "left": "A drawer on the left edge. Hover the handle to open.",
                     "right": "A drawer on the right edge. Hover the handle to open.",
                     "hidden": "Nothing on screen until you use a shortcut. The tray icon opens the panel."}
SHORTCUTS, TRANSCRIPT, AGENT = "shortcuts", "transcript", "agent"
BUILT_IN_TITLES = {SHORTCUTS: "Shortcuts", TRANSCRIPT: "Transcript", AGENT: "Agent"}
PLUGINS_KEY = "islandPlugins"  # the plugins switched on (preferences)
ORDER_KEY = "islandComponentOrder"
DEFAULT_COMPONENT_KEY = "islandDefaultComponent"
DOCKED_KEY = "pointerDocked"
TICK_MILLISECONDS = 400
# How long a transcript stays the moment's component after it landed (the Mac's 8 s).
LANDED_TRANSCRIPT_SECONDS = 8.0
HANDLE_SIZE = (132, 9)
# Flush under the desktop's top bar: the island grows out of it, as the Mac's does out of the notch.
TOP_GAP = 0
# The flares where the island meets the top of the screen (the Mac's notch shape), and its corners.
EAR = 10
BOTTOM_RADIUS = {"peek": 14, "busy": 16, "open": 26}
# Each component's tab in the band: (icon, tooltip). The shelf is a button on the right, as on the Mac.
TAB_ICONS = {SHORTCUTS: ("keyboard", "Shortcuts"), TRANSCRIPT: ("lines", "Transcript"), AGENT: ("scribble", "Agent"),
             island_plugins.SYSTEM: ("gauge", "System"), island_plugins.MEDIA: ("music", "Now playing"),
             island_plugins.AGENTS: ("terminal", "Coding agents"), island_plugins.SHELF: ("tray", "Shelf")}
OPEN_REDRAW_SECONDS = 2.0


@dataclass(frozen=True)
class Moment:
    """What is happening, as the island reads it every tick."""
    dictating: bool = False
    dictation_working: bool = False
    asking_status: str | None = None  # "sending your screen · esc to cancel", a guide's step…
    answering: bool = False
    speaking: bool = False
    agent_activity: str | None = None
    last_take: str | None = None
    last_take_at: float = 0.0
    voice_name: str | None = None
    # Fast voice: its state ("listening", "thinking", "speaking", or "idle") and hands-free.
    fast_voice_state: str | None = None
    hands_free: bool = False


def busy_text(moment: Moment) -> str | None:
    """The busy strip's words (the Mac's `statusText`), or None when nothing is going on."""
    if moment.asking_status:
        return moment.asking_status
    if moment.fast_voice_state in ("listening", "connecting"):
        return "listening · hands-free" if moment.hands_free else "listening"
    if moment.fast_voice_state == "thinking":
        return "looking at your screen"
    if moment.fast_voice_state == "speaking":
        return "speaking · fast voice"
    if moment.dictating:
        return "dictating"
    if moment.dictation_working:
        return "typing it in"
    if moment.answering:
        return "working" if moment.agent_activity else "looking at your screen"
    if moment.speaking:
        return f"speaking · {moment.voice_name}" if moment.voice_name else "speaking"
    if moment.agent_activity:
        return "an agent is working"
    if moment.hands_free:
        return "hands-free · just talk"
    return None


def pointer_status(presence: str, docked: bool, short: bool = False) -> str:
    """The pointer's status in the band (and, shorter, on the peek line)."""
    if docked:
        return "pointer docked" if short else "pointer is docked"
    return {"always": ("pointer follows you", "pointer follows your mouse"),
            "whileMoving": ("pointer while moving", "pointer follows while moving"),
            "onShake": ("shake for the pointer", "shake the mouse for the pointer"),
            "whenAnswering": ("pointer while answering", "pointer shows while answering")}.get(presence, ("pointer", "pointer"))[0 if short else 1]


def enabled_plugins() -> list[str]:
    value = preferences.get(PLUGINS_KEY, [])
    return [plugin for plugin in value if plugin in island_plugins.PLUGIN_TITLES] if isinstance(value, list) else []


def set_plugin_enabled(plugin: str, enabled: bool) -> None:
    plugins = [name for name in enabled_plugins() if name != plugin] + ([plugin] if enabled else [])
    preferences.set_values(**{PLUGINS_KEY: plugins or None})


def components() -> list[str]:
    """The components the capsule offers, in the person's order: the built-ins, then plugins on."""
    available = [SHORTCUTS, TRANSCRIPT, AGENT, *enabled_plugins()]
    order = preferences.get(ORDER_KEY, [])
    ordered = [name for name in order if name in available] if isinstance(order, list) else []
    return ordered + [name for name in available if name not in ordered]


def component_for(moment: Moment, available: list[str], chosen: str | None, now: float) -> str:
    """The person's pick, else the moment's (a take landing, an agent at work, a track playing), else
    the default, else the first."""
    if chosen in available:
        return chosen
    if moment.dictating or (moment.last_take and now - moment.last_take_at < LANDED_TRANSCRIPT_SECONDS):
        return TRANSCRIPT
    if moment.agent_activity:
        return AGENT
    default = preferences.get(DEFAULT_COMPONENT_KEY)
    return default if default in available else available[0]


def glass_css(glass_level: float) -> bytes:
    """Black at the top melting into glass below, as far as `glass_level` (0: all black). The rest of
    the island's look is in `style.py`."""
    bottom_alpha = 1.0 - 0.55 * max(0.0, min(1.0, glass_level))
    return (".oc-island.open { background-color: transparent; background-image: linear-gradient(to bottom, rgba(0,0,0,1) 0%, "
            f"rgba(0,0,0,1) 45%, rgba(16,16,18,{bottom_alpha:.2f}) 100%); }}").encode()


@dataclass
class IslandHooks:
    """What the island can do and read (the app joins these up in `__main__.py`)."""
    moment: Callable[[], Moment]
    stop: Callable[[], None]
    open_settings: Callable[[], None]
    quit: Callable[[], None]
    pointer_presence: Callable[[], str]
    docked: Callable[[], bool]
    set_docked: Callable[[bool], None]
    speak_answers: Callable[[], bool]
    set_speak_answers: Callable[[bool], None]
    shortcut_rows: Callable[[], list]
    copy_text: Callable[[str], None]
    follow_up_agent: Callable[[], None]


class Island:
    def __init__(self, hooks: IslandHooks, placement: str = "notch", glass_level: float = 0.0) -> None:
        self.hooks = hooks
        self.placement = placement
        self.state = "collapsed"  # collapsed | peek | busy | open
        self.chosen_component: str | None = None
        self._leave_timer: int | None = None
        self._css = Gtk.CssProvider()
        Gtk.StyleContext.add_provider_for_screen(Gdk.Screen.get_default(), self._css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        self.set_glass(glass_level)
        style.install()
        settings_look.install()
        self.window = style.floating_window()
        self.window.connect("draw", self._paint)
        self._animation: int | None = None
        self._phase = 0.0
        self.window.add_events(Gdk.EventMask.ENTER_NOTIFY_MASK | Gdk.EventMask.LEAVE_NOTIFY_MASK | Gdk.EventMask.BUTTON_PRESS_MASK
                               | Gdk.EventMask.POINTER_MOTION_MASK)
        self.window.connect("motion-notify-event", self._moved_inside)
        # When the pointer last moved over the island (Wayland: see `mouse_moved_somewhere`).
        self._last_inside_motion = 0.0
        self._clicked_at = 0.0
        self.window.connect("enter-notify-event", self._entered)
        self.window.connect("leave-notify-event", self._left)
        self.window.connect("button-press-event", self._clicked)
        self.body = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        self.body.get_style_context().add_class("oc-dark")
        self.window.add(self.body)
        self.media = island_plugins.MediaPlayers()
        self.system = island_plugins.SystemSampler()
        self.shelf = island_plugins.Shelf()
        self._usage: tuple | None = None
        self._usage_fetched_at = 0.0
        self._sessions: list = []
        self._sessions_read_at = 0.0
        self._track = None
        self._last_drawn: tuple | None = None
        self._drawn_at = 0.0
        self._show()
        GLib.timeout_add(TICK_MILLISECONDS, self._tick)

    # MARK: settings

    def set_glass(self, glass_level: float) -> None:
        self.glass_level = glass_level
        self._css.load_from_data(glass_css(glass_level))

    def set_placement(self, placement: str) -> None:
        self.placement = placement
        self.state = "collapsed"
        self._show(force=True)

    # MARK: the states

    def _entered(self, _window, event) -> bool:
        if event.detail == Gdk.NotifyType.INFERIOR:
            return False
        self._moved_inside()
        self._cancel_leave()
        if self.state in ("collapsed",):
            # A side drawer opens on hover; the top island only peeks.
            self.state = "open" if self.placement in ("left", "right") else "peek"
            self._show(force=True)
        return False

    def _inside(self, event) -> bool:
        """The pointer is still over the island (crossing from one of its buttons to another)."""
        x, y = self.window.get_position()
        width, height = self.window.get_size()
        return x <= event.x_root < x + width and y <= event.y_root < y + height

    def _left(self, _widget, event) -> bool:
        if event.detail == Gdk.NotifyType.INFERIOR or self._inside(event):
            return False
        self._cancel_leave()
        self._leave_timer = GLib.timeout_add(700 if self.state == "open" else 250, self._collapse_after_leaving)
        return False

    def _moved_inside(self, *_arguments) -> bool:
        self._last_inside_motion = time.monotonic()
        return False

    def mouse_moved_somewhere(self) -> None:
        """Wayland: the mouse moved (the input devices say so, never where). XWayland sends no leave
        once the panel was drawn again under the pointer, so a movement the island did not see
        itself means the pointer is elsewhere: it folds, as on leaving."""
        if self.state not in ("peek", "open"):
            return
        moved_at = time.monotonic()
        # Just clicked open: the hand is still settling on the mouse or touchpad.
        if moved_at - self._clicked_at < 1.0:
            return

        def check() -> bool:
            if self._last_inside_motion < moved_at - 0.05 and self.state in ("peek", "open") and self._leave_timer is None:
                self._leave_timer = GLib.timeout_add(700 if self.state == "open" else 250, self._collapse_after_leaving)
            return False

        GLib.timeout_add(250, check)

    def _cancel_leave(self) -> None:
        if self._leave_timer is not None:
            GLib.source_remove(self._leave_timer)
            self._leave_timer = None

    def _collapse_after_leaving(self) -> bool:
        self._leave_timer = None
        if self.state in ("peek", "open"):
            self.state = "collapsed"
            self.chosen_component = None
            self._show(force=True)
        return False

    def _clicked(self, _window, event) -> bool:
        self._clicked_at = time.monotonic()
        self._moved_inside()
        if event.button == 1 and self.state in ("collapsed", "peek"):
            self.state = "open"
            self._show(force=True)
        return False

    def open(self) -> None:
        """The tray's "Open the island"."""
        self.state = "open"
        self._show(force=True)

    def _tick(self) -> bool:
        moment = self.hooks.moment()
        busy = busy_text(moment)
        if busy and self.state == "collapsed":
            self.state = "busy"
        elif not busy and self.state == "busy":
            self.state = "collapsed"
        self._show()
        return True

    # MARK: drawing

    def _show(self, force: bool = False) -> None:
        if self.placement == "hidden" and self.state != "open":
            self.window.hide()
            return
        moment = self.hooks.moment()
        drawn = (self.state, self.placement, busy_text(moment), self.chosen_component, moment.last_take, moment.agent_activity)
        # The open panel's plugins move on their own (the figures, the track): drawn again every few seconds.
        stale = self.state == "open" and time.monotonic() - self._drawn_at > OPEN_REDRAW_SECONDS
        if not force and drawn == self._last_drawn and not stale:
            return
        self._last_drawn = drawn
        self._drawn_at = time.monotonic()
        if os.environ.get("OPENCLICKY_ISLAND_DEBUG"):
            print(f"island: {self.state} (inside motion {time.monotonic() - self._last_inside_motion:.2f} s ago)", flush=True)
        for child in self.body.get_children():
            self.body.remove(child)
        context = self.body.get_style_context()
        for name in ("oc-island", "oc-island-handle", "side-left", "side-right", "peek", "busy", "open", "eared", "pill", "listening"):
            context.remove_class(name)
        if self._animation is not None:
            GLib.source_remove(self._animation)
            self._animation = None
        drawn_shape = self.placement == "notch" and style.is_composited()
        if drawn_shape:
            context.add_class("pill" if self.state == "collapsed" else "eared")
        if self.placement in ("left", "right"):
            context.add_class(f"side-{self.placement}")
        self.body.set_size_request(-1, -1)
        if self.state == "collapsed":
            context.add_class("oc-island-handle")
            handle = Gtk.Box()
            width, height = HANDLE_SIZE if self.placement == "notch" else (HANDLE_SIZE[1], HANDLE_SIZE[0] // 2)
            if drawn_shape:
                width, height = 132, 11
            handle.set_size_request(width, height)
            self.body.pack_start(handle, False, False, 0)
        else:
            context.add_class("oc-island")
            context.add_class(self.state)
            if self.state == "peek":
                self.body.pack_start(self._peek_line(), False, False, 0)
            elif self.state == "busy":
                self.body.set_size_request(style.STRIP_WIDTH, -1)
                self.body.pack_start(self._busy_strip(moment), False, False, 0)
                if busy_text(moment) in ("dictating", "typing it in"):
                    context.add_class("listening")
            else:
                self.body.set_size_request(style.ISLAND_WIDTH, -1)
                self._open_panel(moment)
        self.window.resize(1, 1)
        self.window.show_all()
        self._place()
        # Leaving from over a button, GTK hands the crossing to the button, not the window.
        for button in _buttons_in(self.body):
            button.connect("leave-notify-event", self._left)
            button.connect("motion-notify-event", self._moved_inside)

    def _paint(self, window, context) -> bool:
        """The top island's shape, as on the Mac: black, flaring out where it meets the top of the screen,
        round at the bottom; collapsed, a thin pill with a grey edge. A side drawer is drawn by CSS."""
        if self.placement != "notch" or not style.is_composited():
            return False
        import math

        width, height = window.get_allocated_width(), window.get_allocated_height()
        if self.state == "collapsed":
            x, y, w, h = 1.5, 1.5, width - 3.0, height - 3.0
            radius = h / 2
            context.new_sub_path()
            context.arc(x + w - radius, y + radius, radius, -math.pi / 2, math.pi / 2)
            context.arc(x + radius, y + radius, radius, math.pi / 2, 3 * math.pi / 2)
            context.close_path()
            context.set_source_rgba(0, 0, 0, 1)
            context.fill_preserve()
            context.set_source_rgba(0.62, 0.62, 0.64, 0.9)
            context.set_line_width(1.5)
            context.stroke()
            return False
        island_path(context, width, height, min(BOTTOM_RADIUS.get(self.state, 22), height / 2))
        if self.state == "open":
            import cairo

            bottom_alpha = 1.0 - 0.55 * max(0.0, min(1.0, self.glass_level))
            gradient = cairo.LinearGradient(0, 0, 0, height)
            gradient.add_color_stop_rgba(0, 0, 0, 0, 1)
            gradient.add_color_stop_rgba(0.45, 0, 0, 0, 1)
            gradient.add_color_stop_rgba(1, 16 / 255, 16 / 255, 18 / 255, bottom_alpha)
            context.set_source(gradient)
        else:
            context.set_source_rgba(0, 0, 0, 1)
        context.fill_preserve()
        if self.state == "busy":
            # The glow along the bottom edge: the pointer's orange while listening, amber while thinking.
            import cairo

            listening = "listening" in self.body.get_style_context().list_classes()
            red, green, blue = (1.0, 0.35, 0.24) if listening else (0.95, 0.72, 0.2)
            glow = cairo.LinearGradient(0, height - 12, 0, height)
            glow.add_color_stop_rgba(0, red, green, blue, 0)
            glow.add_color_stop_rgba(1, red, green, blue, 0.55)
            context.set_source(glow)
            context.fill()
        else:
            context.new_path()
        return False

    def _place(self) -> None:
        display = Gdk.Display.get_default()
        area = (display.get_primary_monitor() or display.get_monitor(0)).get_workarea()
        # The size it is about to have (a resize has not reached the window yet).
        natural = self.window.get_preferred_size()[1]
        width, height = natural.width, natural.height
        if self.placement == "left":
            self.window.move(area.x, area.y + (area.height - height) // 2)
        elif self.placement == "right":
            self.window.move(area.x + area.width - width, area.y + (area.height - height) // 2)
        else:
            self.window.move(area.x + (area.width - width) // 2, area.y + TOP_GAP)

    @staticmethod
    def _label(text: str, dim: bool = False, wrap: bool = False, small: bool = False, strong: bool = False) -> Gtk.Label:
        label = Gtk.Label(label=text, xalign=0)
        if dim:
            label.get_style_context().add_class("dim")
        if small:
            label.get_style_context().add_class("small")
        if strong:
            label.get_style_context().add_class("strong")
        if wrap:
            label.set_line_wrap(True)
            label.set_max_width_chars(58)
        return label

    @staticmethod
    def _round_button(icon_name: str, tooltip: str, on: bool = False) -> Gtk.Button:
        button = Gtk.Button()
        button.set_image(style.icon(icon_name))
        button.set_always_show_image(True)
        button.set_tooltip_text(tooltip)
        style.add_class(button, "round", *(("on",) if on else ()))
        button.set_valign(Gtk.Align.CENTER)
        return button

    def _peek_line(self) -> Gtk.Widget:
        now = time.time()
        plugins = enabled_plugins()
        agent_line = island_plugins.peek_line(self._agent_sessions(now), now) if island_plugins.AGENTS in plugins else None
        media_line = self._track.line if island_plugins.MEDIA in plugins and self._track and self._track.playing else None
        status = agent_line or media_line or pointer_status(self.hooks.pointer_presence(), self.hooks.docked(), short=True)
        row = Gtk.Box(spacing=8)
        row.pack_start(style.mark(14), False, False, 0)
        line = self._label(status, small=True, dim=True)
        line.set_ellipsize(Pango.EllipsizeMode.END)
        # An ellipsized label asks for no width at all unless told how many characters to show.
        line.set_width_chars(min(len(status) + 1, 44))
        line.set_max_width_chars(44)
        row.pack_start(line, False, False, 0)
        row.pack_start(self._label("· click to open", dim=True, small=True), False, False, 0)
        return row

    def _busy_strip(self, moment: Moment) -> Gtk.Widget:
        row = Gtk.Box(spacing=10)
        text = busy_text(moment) or ""
        listening = text in ("dictating", "typing it in")
        activity = Gtk.DrawingArea()
        activity.set_size_request(22, 16)
        activity.set_valign(Gtk.Align.CENTER)
        activity.connect("draw", self._draw_activity, listening)
        row.pack_start(activity, False, False, 0)
        words = self._label("listening" if text == "dictating" else text, dim=True)
        words.set_ellipsize(Pango.EllipsizeMode.END)
        words.set_xalign(1.0)
        row.pack_start(words, True, True, 0)
        stop = Gtk.Button()
        stop.add(settings_look.icon("stop", 10, "grey"))
        stop.set_tooltip_text("Stop (esc)")
        stop.set_valign(Gtk.Align.CENTER)
        style.add_class(stop, "band-icon", "small-stop")
        stop.connect("clicked", lambda _button: self.hooks.stop())
        row.pack_end(stop, False, False, 0)

        def tick() -> bool:
            if activity.get_parent() is None:
                return False
            self._phase += 0.09
            activity.queue_draw()
            return True
        if self._animation is None:
            self._animation = GLib.timeout_add(60, tick)
        return row

    def _draw_activity(self, area, context, listening: bool) -> bool:
        """Listening: four small orange bars that rise and fall. Thinking: an amber arc that turns."""
        import math

        height = area.get_allocated_height()
        if listening:
            context.set_source_rgba(1.0, 0.35, 0.24, 1)
            for index in range(4):
                level = 0.35 + 0.65 * abs(math.sin(self._phase * 2.2 + index * 0.9))
                bar = max(3.0, (height - 6) * level)
                context.rectangle(1 + index * 4, (height - bar) / 2, 2, bar)
            context.fill()
        else:
            context.set_line_width(2.2)
            context.set_line_cap(1)  # round
            context.set_source_rgba(0.95, 0.72, 0.2, 0.25)
            context.arc(9, height / 2, 6, 0, 2 * math.pi)
            context.stroke()
            context.set_source_rgba(0.85, 0.45, 0.2, 1)
            start = self._phase * 3
            context.arc(9, height / 2, 6, start, start + 4.2)
            context.stroke()
        return False

    def _icon_button(self, symbol: str, tooltip: str, on: bool = False) -> Gtk.Button:
        button = Gtk.Button()
        button.add(settings_look.icon(symbol, 15, "white"))
        button.set_tooltip_text(tooltip)
        style.add_class(button, "band-icon", *(("on",) if on else ()))
        button.set_valign(Gtk.Align.CENTER)
        return button

    def _open_panel(self, moment: Moment) -> None:
        band = Gtk.Box(spacing=6)
        mark = style.mark(18)
        mark.set_tooltip_text(pointer_status(self.hooks.pointer_presence(), self.hooks.docked()))
        mark.set_margin_end(4)
        band.pack_start(mark, False, False, 0)
        available = components()
        chosen = component_for(moment, available, self.chosen_component, time.time())
        tabs = [name for name in available if name != island_plugins.SHELF]
        if len(tabs) > 1:
            capsule = Gtk.Box(spacing=1)
            capsule.get_style_context().add_class("tabs")
            capsule.set_valign(Gtk.Align.CENTER)
            for name in tabs:
                symbol, title = TAB_ICONS.get(name, ("grid", BUILT_IN_TITLES.get(name) or island_plugins.PLUGIN_TITLES.get(name, name)))
                button = Gtk.Button()
                button.add(settings_look.icon(symbol, 13, "white"))
                button.set_tooltip_text(title)
                if name == chosen:
                    button.get_style_context().add_class("chosen")
                button.connect("clicked", lambda _button, name=name: self._choose(name))
                capsule.pack_start(button, False, False, 0)
            band.pack_start(capsule, False, False, 0)
        band.pack_start(Gtk.Box(), True, True, 0)
        speaking = self.hooks.speak_answers()
        voice = self._icon_button("speaker" if speaking else "speaker-off",
                                  "Answers are spoken: click to mute" if speaking else "Answers are silent: click to hear them")
        voice.connect("clicked", lambda _button: (self.hooks.set_speak_answers(not self.hooks.speak_answers()), self._show(force=True)))
        docked = self.hooks.docked()
        dock = self._icon_button("pin", "The pointer is docked here: click to let it follow you" if docked
                                 else "Dock the pointer here until an answer needs it", on=docked)
        dock.connect("clicked", lambda _button: (self.hooks.set_docked(not self.hooks.docked()), self._show(force=True)))
        buttons = [voice, dock]
        if island_plugins.SHELF in available:
            shelf = self._icon_button("tray", "Shelf", on=chosen == island_plugins.SHELF)
            shelf.connect("clicked", lambda _button: self._choose(island_plugins.SHELF))
            buttons.append(shelf)
        settings = self._icon_button("gear", "Settings")
        settings.connect("clicked", lambda _button: self.hooks.open_settings())
        quit_button = self._icon_button("power", "Quit OpenClicky")
        quit_button.connect("clicked", lambda _button: self.hooks.quit())
        for widget in (*buttons, settings, quit_button):
            band.pack_start(widget, False, False, 0)
        self.body.pack_start(band, False, False, 0)
        busy = busy_text(moment)
        if busy:
            self.body.pack_start(self._busy_strip(moment), False, False, 0)
        component = self._component(chosen, moment)
        component.set_margin_top(2)
        self.body.pack_start(component, False, False, 0)

    def _choose(self, name: str) -> None:
        self.chosen_component = name
        self._show(force=True)

    # MARK: the components

    def _component(self, name: str, moment: Moment) -> Gtk.Widget:
        builder = {SHORTCUTS: self._shortcuts, TRANSCRIPT: self._transcript, AGENT: self._agent, island_plugins.SYSTEM: self._system,
                   island_plugins.MEDIA: self._media, island_plugins.AGENTS: self._coding_agents, island_plugins.SHELF: self._shelf}
        return builder[name](moment)

    def _shortcuts(self, _moment: Moment) -> Gtk.Widget:
        grid = Gtk.Grid(column_spacing=8, row_spacing=8)
        grid.set_column_homogeneous(True)
        rows = self.hooks.shortcut_rows()
        # The four to know first, in this order; the rest are in Settings → Shortcuts.
        first = [row for start in ("Dictate:", "Ask out loud", "Ask by typing", "Stop") for row in rows if row[2].startswith(start)]
        for index, (how, keys, what) in enumerate((first + [row for row in rows if row not in first])[:4]):
            tile = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
            tile.get_style_context().add_class("tile")
            tile.pack_start(self._label(what.split(":")[0].split(".")[0], strong=True), False, False, 0)
            row = Gtk.Box(spacing=5)
            row.pack_start(self._label(how.lower(), dim=True, small=True), False, False, 0)
            for key in keys:
                cap = Gtk.Label(label=key)
                cap.get_style_context().add_class("key")
                row.pack_start(cap, False, False, 0)
            tile.pack_start(row, False, False, 0)
            grid.attach(tile, index % 2, index // 2, 1, 1)
        return grid

    def _transcript(self, moment: Moment) -> Gtk.Widget:
        outer = Gtk.Box(spacing=14)
        outer.pack_start(self._label("this computer", dim=True), False, False, 0)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        outer.pack_start(box, True, True, 0)
        if moment.dictating:
            box.pack_start(self._label("listening…", dim=True), False, False, 0)
        if moment.last_take:
            box.pack_start(self._label(moment.last_take[:400], wrap=True), False, False, 0)
            copy = Gtk.Button(label="copy")
            copy.set_image(settings_look.icon("copy", 12, "white"))
            copy.set_always_show_image(True)
            copy.set_halign(Gtk.Align.START)
            copy.connect("clicked", lambda _button: self.hooks.copy_text(moment.last_take))
            box.pack_start(copy, False, False, 0)
        elif not moment.dictating:
            box.pack_start(self._label("your last take shows here.", dim=True), False, False, 0)
        return outer

    def _agent(self, moment: Moment) -> Gtk.Widget:
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        box.pack_start(self._label(moment.agent_activity or "no agent at work. ask for a task (“make a folder of my screenshots”).",
                                   dim=not moment.agent_activity, wrap=True), False, False, 0)
        follow_up = Gtk.Button(label="give the agent a task")
        follow_up.set_halign(Gtk.Align.START)
        follow_up.connect("clicked", lambda _button: self.hooks.follow_up_agent())
        box.pack_start(follow_up, False, False, 0)
        return box

    def _system(self, _moment: Moment) -> Gtk.Widget:
        row = Gtk.Box(spacing=34)
        row.set_halign(Gtk.Align.CENTER)
        for name, fraction, figure in island_plugins.system_figures(self.system.sample()):
            tile = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=1)
            ring = Gtk.DrawingArea()
            ring.set_size_request(36, 36)
            ring.set_halign(Gtk.Align.CENTER)
            ring.connect("draw", _draw_ring, fraction, island_plugins.is_warning(name, fraction))
            tile.pack_start(ring, False, False, 2)
            title = self._label(name, small=True, strong=True)
            title.set_xalign(0.5)
            tile.pack_start(title, False, False, 0)
            long_figure = self._label(f"{figure} busy" if name == "cpu" else figure, dim=True, small=True)
            long_figure.set_xalign(0.5)
            tile.pack_start(long_figure, False, False, 0)
            row.pack_start(tile, False, False, 0)
        return row

    def _media(self, _moment: Moment) -> Gtk.Widget:
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        track = self._track
        if track is None:
            card = Gtk.Box(spacing=14)
            artwork = Gtk.Box()
            artwork.set_size_request(64, 64)
            style.add_class(artwork, "artwork", "empty")
            artwork.set_center_widget(settings_look.icon("music", 26, "white"))
            card.pack_start(artwork, False, False, 0)
            words = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=3)
            words.set_valign(Gtk.Align.CENTER)
            words.pack_start(self._label("Nothing playing", strong=True), False, False, 0)
            words.pack_start(self._label("Play something in your music player and it shows up here.", dim=True, small=True, wrap=True),
                             False, False, 0)
            card.pack_start(words, True, True, 0)
            box.pack_start(card, False, False, 0)
            return box
        card = Gtk.Box(spacing=14)
        artwork = Gtk.Box()
        artwork.set_size_request(64, 64)
        style.add_class(artwork, "artwork")
        artwork.set_center_widget(settings_look.icon("music", 26, "white"))
        card.pack_start(artwork, False, False, 0)
        words = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        words.set_valign(Gtk.Align.CENTER)
        words.pack_start(self._label(track.title, strong=True), False, False, 0)
        if track.artist:
            words.pack_start(self._label(track.artist, dim=True, small=True), False, False, 0)
        card.pack_start(words, True, True, 0)
        controls = Gtk.Box(spacing=6)
        controls.set_valign(Gtk.Align.CENTER)
        for symbol, method in (("previous", "Previous"), ("pause" if track.playing else "play", "PlayPause"), ("next", "Next")):
            button = Gtk.Button()
            button.add(settings_look.icon(symbol, 12, "white"))
            style.add_class(button, "round-control")
            button.connect("clicked", lambda _button, method=method: self._media_command(track.player, method))
            controls.pack_start(button, False, False, 0)
        card.pack_end(controls, False, False, 0)
        box.pack_start(card, False, False, 0)
        return box

    def _media_command(self, player: str, method: str) -> None:
        def run() -> None:
            self.media.command(player, method)
            self._track = self.media.now_playing()
            GLib.idle_add(lambda: (self._show(force=True), False)[1])
        threading.Thread(target=run, daemon=True).start()

    def _agent_sessions(self, now: float) -> list:
        if now - self._sessions_read_at > 3:
            self._sessions_read_at = now
            self._sessions = island_plugins.agent_sessions(now=now)
        return self._sessions

    def _coding_agents(self, _moment: Moment) -> Gtk.Widget:
        now = time.time()
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        sessions = self._agent_sessions(now)
        for session in sessions[:3]:
            line = Gtk.Label(xalign=0)
            line.set_ellipsize(Pango.EllipsizeMode.END)
            live = session.is_live(now)
            line.set_markup(f"<b>{GLib.markup_escape_text(session.agent)}</b>  <span alpha='60%'>{GLib.markup_escape_text(session.project)}</span>"
                            f"  <span alpha='{'100' if live else '60'}%'>{GLib.markup_escape_text(session.activity.line)}</span>")
            box.pack_start(line, False, False, 0)
            if live:
                bar = Gtk.Box()
                style.add_class(bar, "live-bar")
                box.pack_start(bar, False, False, 0)
        if len(sessions) > 3:
            box.pack_start(self._label(f"+{len(sessions) - 3} more", dim=True), False, False, 0)
        if not sessions:
            box.pack_start(self._label("no claude code or codex session in the last ten minutes", dim=True), False, False, 0)
        if self._usage:
            five, seven = self._usage
            resets = island_plugins.reset_text(five.resets_at)
            box.pack_start(self._label(f"claude plan: {five.fraction:.0%} of 5 h{f' ({resets})' if resets else ''}, "
                                       f"{seven.fraction:.0%} of the week", dim=True), False, False, 0)
        return box

    def _shelf(self, _moment: Moment) -> Gtk.Widget:
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        items = self.shelf.items()
        if not items:
            box.pack_start(self._label("drop files, links or text here to keep them", dim=True), False, False, 0)
        row = Gtk.FlowBox()
        row.set_max_children_per_line(5)
        row.set_selection_mode(Gtk.SelectionMode.NONE)
        for item in items[:10]:
            tile = Gtk.Button()
            face = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
            face.pack_start(settings_look.icon({"file": "doc", "link": "link"}.get(item.kind, "text"), 22, "white"), False, False, 0)
            shown = item.label
            if item.kind == "link":
                from urllib.parse import urlparse

                shown = urlparse(item.value).hostname or shown
            name = self._label(shown if len(shown) <= 14 else shown[:5] + "…" + shown[-6:], dim=True, small=True)
            name.set_xalign(0.5)
            face.pack_start(name, False, False, 0)
            tile.add(face)
            style.add_class(tile, "shelf-item")
            tile.set_tooltip_text(item.value)
            tile.drag_source_set(Gdk.ModifierType.BUTTON1_MASK, [], Gdk.DragAction.COPY)
            tile.drag_source_add_uri_targets() if item.kind == "file" else tile.drag_source_add_text_targets()
            tile.connect("drag-data-get", _give_shelf_item, item)
            tile.connect("drag-end", lambda _tile, _context, item=item: (self.shelf.remove(item), self._show(force=True)))
            tile.connect("clicked", lambda _button, item=item: self.hooks.copy_text(item.value))
            row.add(tile)
        box.pack_start(row, False, False, 0)
        return box

    def take_drops(self) -> None:
        """The whole island takes drops while the shelf is on: they go on the shelf."""
        self.window.drag_dest_set(Gtk.DestDefaults.ALL, [], Gdk.DragAction.COPY)
        self.window.drag_dest_add_uri_targets()
        self.window.drag_dest_add_text_targets()
        self.window.connect("drag-data-received", self._dropped)
        self.window.connect("drag-motion", lambda *_arguments: (self.open(), self._choose(island_plugins.SHELF), False)[-1]
                            if island_plugins.SHELF in enabled_plugins() else False)

    def _dropped(self, _window, _context, _x, _y, data, _info, _time) -> None:
        if island_plugins.SHELF not in enabled_plugins():
            return
        items = island_plugins.shelf_items_from_drop(data.get_uris(), data.get_text())
        if items:
            self.shelf.add(items)
            self._show(force=True)

    def refresh_slow_data(self) -> None:
        """Off the main loop: the track playing and Claude's limits, for the plugins that are on."""
        plugins = enabled_plugins()
        if island_plugins.MEDIA in plugins:
            self._track = self.media.now_playing()
        if island_plugins.AGENTS in plugins and time.time() - self._usage_fetched_at > island_plugins.USAGE_FETCH_SECONDS:
            self._usage_fetched_at = time.time()
            token = island_plugins.claude_access_token()
            self._usage = island_plugins.fetch_usage(token) if token else None


def island_path(context, width: float, height: float, radius: float, ear: float = EAR) -> None:
    """The top island's outline: flaring out at the top corners where it meets the screen's edge (the
    Mac's notch shape), round at the bottom. The tour's card hangs from the top in the same shape."""
    import math

    context.move_to(0, 0)
    context.line_to(width, 0)
    context.arc_negative(width, ear, ear, -math.pi / 2, math.pi)
    context.line_to(width - ear, height - radius)
    context.arc(width - ear - radius, height - radius, radius, 0, math.pi / 2)
    context.line_to(ear + radius, height)
    context.arc(ear + radius, height - radius, radius, math.pi / 2, math.pi)
    context.line_to(ear, ear)
    context.arc_negative(0, ear, ear, 0, -math.pi / 2)
    context.close_path()


def show_caption(text: str) -> Gtk.Window:
    """A line hanging from the top of the screen in the island's shape, with the mark (the Mac's goodbye
    caption). The caller closes it, or the app's exit does."""
    style.install()
    window = style.floating_window()
    drawn = style.is_composited()

    def paint(widget, context) -> bool:
        if drawn:
            island_path(context, widget.get_allocated_width(), widget.get_allocated_height(), 22)
            context.set_source_rgba(0, 0, 0, 1)
            context.fill()
        return False
    window.connect("draw", paint)
    row = Gtk.Box(spacing=14)
    style.add_class(row, "oc-dark", "oc-goodbye", *(() if drawn else ("flat",)))
    row.pack_start(style.mark(16), False, False, 0)
    words = Gtk.Label(label=text, xalign=0)
    words.set_line_wrap(True)
    words.set_width_chars(min(len(text), 50))
    words.set_max_width_chars(50)
    row.pack_start(words, True, True, 0)
    window.add(row)
    window.show_all()
    window.resize(1, 1)
    display = Gdk.Display.get_default()
    area = (display.get_primary_monitor() or display.get_monitor(0)).get_geometry()
    width = window.get_preferred_size()[1].width
    window.move(area.x + (area.width - width) // 2, area.y + TOP_GAP)
    return window


def _buttons_in(container: Gtk.Widget) -> list[Gtk.Widget]:
    found = []
    for child in container.get_children() if isinstance(container, Gtk.Container) else []:
        if isinstance(child, Gtk.Button):
            found.append(child)
        found += _buttons_in(child)
    return found


def _give_shelf_item(_tile, _context, data, _info, _time, item) -> None:
    if item.kind == "file":
        from pathlib import Path

        data.set_uris([Path(item.value).as_uri()])
    else:
        data.set_text(item.value, -1)


def _draw_ring(area, context, fraction: float, warning: bool) -> bool:
    import math

    size = min(area.get_allocated_width(), area.get_allocated_height())
    centre, radius = size / 2, size / 2 - 3
    context.set_line_width(3)
    context.set_source_rgba(1, 1, 1, 0.18)
    context.arc(centre, centre, radius, 0, 2 * math.pi)
    context.stroke()
    context.set_source_rgba(0.95, 0.72, 0.2, 1) if warning else context.set_source_rgba(1, 1, 1, 0.95)
    context.set_line_cap(1)  # round
    if fraction > 0.005:
        context.arc(centre, centre, radius, -math.pi / 2, -math.pi / 2 + 2 * math.pi * max(0.0, min(1.0, fraction)))
        context.stroke()
    # The figure inside the ring, as the Mac's.
    text = f"{round(fraction * 100)}%"
    context.set_source_rgba(1, 1, 1, 1)
    context.select_font_face("sans-serif", 0, 1)
    context.set_font_size(9)
    extents = context.text_extents(text)
    context.move_to(centre - extents.width / 2 - extents.x_bearing, centre - extents.height / 2 - extents.y_bearing)
    context.show_text(text)
    return False


def start_slow_refresh(island: Island, seconds: float = 5.0) -> Any:
    """Every few seconds, off the main loop, the plugins' slower data."""
    def loop() -> None:
        while True:
            try:
                island.refresh_slow_data()
            except Exception:  # noqa: BLE001 - a plugin's hiccup never stops the island
                pass
            time.sleep(seconds)

    thread = threading.Thread(target=loop, daemon=True)
    thread.start()
    return thread
