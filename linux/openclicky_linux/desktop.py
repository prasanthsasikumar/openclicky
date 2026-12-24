"""GTK 3: the clipboard paste and the orb.

The paste is the Mac app's: the words go on the clipboard, the paste keystroke is posted, and the
person's own clipboard text is put back 0.6 s later (only if the clipboard still holds our words,
and only text: an image on the clipboard is replaced, not restored). On X11 the keystroke is XTEST's
ctrl+v (ctrl+shift+v in a terminal); on Wayland it is shift+insert on the virtual keyboard
(`uinput.py`), and the words go in the primary selection too, which is what terminals paste then.
On Wayland the selections are owned through `x_selection.SelectionOwner`, and the keystroke waits
until the compositor has taken the words up: sent any earlier, a Wayland app pasted the clipboard
from before. If it never does, nothing is typed and the words stay on the clipboard.

The orb is a small pill at the bottom of the screen showing the take's phase, as the Mac's: two
dashes at rest, bars and "listening…" while it listens, a spinner, a tick or a warning with a line. It is a popup
(override-redirect) window: it never takes the focus, so the paste still goes to the app in front.
"""

from __future__ import annotations

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, GLib, Gtk  # noqa: E402

import time  # noqa: E402

from . import applog  # noqa: E402
from .controller import FocusedWindow, OrbModel  # noqa: E402
from .x11 import focused_window, send_paste_keystroke  # noqa: E402

CLIPBOARD_RESTORE_DELAY_MILLISECONDS = 600


class ClipboardPaster:
    # Reading the old clipboard normally takes milliseconds; one that takes longer than this (a hung
    # clipboard owner, GTK waits up to 30 s) is not followed by a keystroke: by then the person may be
    # typing somewhere else.
    CLIPBOARD_READ_LIMIT_SECONDS = 2.0

    def __init__(self, xlib_display, before_keystroke=lambda: None, on_paste_problem=lambda _message: None,
                 keyboard=None, focused_window_now=None) -> None:
        self._xlib_display = xlib_display
        # Wayland: the virtual keyboard (`uinput.VirtualKeyboard`) and how to read the window in
        # front (it cannot be told there); None on X11, which uses XTEST and `_NET_ACTIVE_WINDOW`.
        self._keyboard = keyboard
        self._focused_window_now = focused_window_now or (lambda: focused_window(self._xlib_display))
        # Lets the key listener ignore our own keystroke (it would look like a key typed mid-take).
        self._before_keystroke = before_keystroke
        # The take has ended by the time the keystroke goes out: a problem then is reported here, so
        # the orb can say "copied, press ctrl+v" instead of the "moved to text box" it already said.
        self._on_paste_problem = on_paste_problem
        self._clipboard = Gtk.Clipboard.get(Gdk.SELECTION_CLIPBOARD)
        self._primary = Gtk.Clipboard.get(Gdk.SELECTION_PRIMARY)
        self._paste_generation = 0
        # When a paste last changed the clipboard (its words, or the restore): the clipboard history skips those.
        self.last_paste_at = 0.0
        self._selection_owner = None
        if keyboard is not None:
            from .x_selection import SelectionOwner

            self._selection_owner = SelectionOwner(Gdk.Display.get_default().get_name())

    @property
    def _pastes_with_shift_insert(self) -> bool:
        return self._keyboard is not None

    def copy_to_clipboard(self, text: str) -> None:
        if self._selection_owner is not None:
            self._selection_owner.offer(text, selections=("CLIPBOARD",))
            return
        self._clipboard.set_text(text, -1)
        # GDK buffers requests; the selection must be ours on the server before anyone asks for it.
        Gdk.Display.get_default().flush()

    def _can_send_keystroke(self) -> bool:
        return self._keyboard is not None or self._xlib_display.has_extension("XTEST")

    def _send_keystroke(self, window: FocusedWindow | None) -> bool:
        if self._keyboard is not None:
            self._keyboard.paste()
            return True
        return send_paste_keystroke(self._xlib_display, with_shift=bool(window and window.is_terminal))

    def paste(self, text: str, window: FocusedWindow | None, replacing_selection: bool = False) -> bool:
        """Puts `text` on the clipboard, posts the paste keystroke, and puts the person's own clipboard
        text back afterwards. The old clipboard is read asynchronously (`request_text`), never with
        `wait_for_text`: that runs a nested main loop, in which a queued esc or a new key press would
        be handled in the middle of a take's paste. Before the keystroke, the window in front is
        checked again; anything wrong leaves the words on the clipboard and reports it. False when
        no keystroke can be posted at all (no XTEST). `replacing_selection` (a Hey Clicky edit, a
        rewrite in place): the primary selection is left alone, since an app that loses it drops the
        highlight the paste is meant to replace."""
        if not self._can_send_keystroke():
            return False
        self.last_paste_at = time.monotonic()
        self._paste_generation += 1
        this_paste = self._paste_generation
        asked_at = time.monotonic()

        def paste_after_reading_the_old_clipboard(_clipboard, previous_text, previous_primary=None) -> None:
            if this_paste != self._paste_generation:
                # A newer take's paste has started: its words own the clipboard now.
                applog.append("paste: an older take's paste was overtaken; its words were not pasted")
                return
            if self._selection_owner is not None:
                selections = ("CLIPBOARD",) if replacing_selection else ("CLIPBOARD", "PRIMARY")
                self._selection_owner.offer(text, selections=selections,
                                            on_taken_up=lambda taken: keystroke_once_taken_up(taken, previous_text, previous_primary))
                return
            self.copy_to_clipboard(text)
            send_keystroke(previous_text, previous_primary)

        def keystroke_once_taken_up(taken: bool, previous_text, previous_primary) -> None:
            if this_paste != self._paste_generation:
                return
            if not taken:
                # Typed now, the app could paste what was on the clipboard before: never that.
                applog.append("paste: the compositor did not take up the words in time; left on the clipboard")
                self._on_paste_problem("couldn't paste. copied, press ctrl+v")
                return
            send_keystroke(previous_text, previous_primary)

        def send_keystroke(previous_text, previous_primary) -> None:
            if time.monotonic() - asked_at > self.CLIPBOARD_READ_LIMIT_SECONDS:
                self._on_paste_problem("too slow to paste. copied, press ctrl+v")
                return
            window_now = self._focused_window_now()
            if window is not None and (window_now is None or window_now.window_id != window.window_id):
                self._on_paste_problem("the window changed. copied, press ctrl+v")
                return
            self._before_keystroke()
            try:
                sent = self._send_keystroke(window)
            except Exception as failure:  # noqa: BLE001 - an X error must not lose the words
                applog.append(f"paste: the keystroke failed ({type(failure).__name__})")
                sent = False
            if not sent:
                # The words stay on the clipboard (no restore over them) and the orb says so.
                self._on_paste_problem("couldn't paste. copied, press ctrl+v")
                return

            def restore_previous_clipboard() -> bool:
                self.last_paste_at = time.monotonic()
                if self._selection_owner is not None:
                    owner = self._selection_owner
                    # Only while the words are still ours: anything copied since stays.
                    for selection, previous in (("CLIPBOARD", previous_text), ("PRIMARY", previous_primary)):
                        if previous is not None and owner.owns(selection) and owner.text(selection) == text:
                            owner.offer(previous, selections=(selection,))
                    return False

                def restore_if_still_ours(_clipboard, current_text) -> None:
                    # Only if nobody copied anything since: never overwrite what the person copied.
                    if previous_text is not None and current_text == text:
                        self.copy_to_clipboard(previous_text)

                def restore_primary_if_still_ours(_primary, current_text) -> None:
                    if previous_primary is not None and current_text == text:
                        self._primary.set_text(previous_primary, -1)
                        Gdk.Display.get_default().flush()
                self._clipboard.request_text(restore_if_still_ours)
                if self._pastes_with_shift_insert:
                    self._primary.request_text(restore_primary_if_still_ours)
                return False

            GLib.timeout_add(CLIPBOARD_RESTORE_DELAY_MILLISECONDS, restore_previous_clipboard)

        if self._pastes_with_shift_insert:
            # The primary selection is read first, then the clipboard, both without a nested loop.
            self._primary.request_text(lambda _primary, previous_primary: self._clipboard.request_text(
                lambda clipboard, previous_text: paste_after_reading_the_old_clipboard(clipboard, previous_text, previous_primary)))
        else:
            self._clipboard.request_text(paste_after_reading_the_old_clipboard)
        return True


_ORB_CSS = b"""
.openclicky-orb-window { background-color: transparent; }
.openclicky-orb { background-color: #292929; border-radius: 999px; padding: 0 14px; margin: 10px; min-height: 30px;
  border: 1px solid rgba(255,255,255,0.08); box-shadow: 0 3px 8px rgba(0,0,0,0.22); }
.openclicky-orb.expanded { min-width: 192px; }
.openclicky-orb.resting { min-width: 48px; padding: 0 14px; }
.openclicky-orb label { color: rgba(255,255,255,0.92); font-size: 9pt; font-weight: 500; }
.openclicky-orb .orb-mark { color: rgba(255,255,255,0.92); font-size: 9pt; font-weight: 800; }
.openclicky-orb.small { min-height: 20px; padding: 0 10px; }
.openclicky-orb.small.resting { min-width: 18px; }
.openclicky-orb.large { min-height: 36px; padding: 0 18px; }
.openclicky-orb.large label { font-size: 10.5pt; }
.openclicky-orb.coral { background-color: #E35436; }
.openclicky-orb.light { background-color: #EDEDED; border-color: rgba(255,255,255,0.9); }
.openclicky-orb.light label, .openclicky-orb.light .orb-mark { color: #333333; }
.oc-flat .openclicky-orb { margin: 0; box-shadow: none; border-radius: 0; }
"""

_PHASE_MARKS = {"done": "✓", "failed": "!"}


class OrbWindow:
    """The orb, as Settings → The Orb has it: when it shows, where, its size and theme. Resting
    ("always"), it is a small pill with two dashes; the dictation key shows when the pointer is over it."""
    BOTTOM_MARGIN = 18
    TOP_MARGIN = 36
    SIDE_MARGIN = 24

    def __init__(self, orb: OrbModel, settings=None, resting_hint: str = "") -> None:
        provider = Gtk.CssProvider()
        provider.load_from_data(_ORB_CSS)
        Gtk.StyleContext.add_provider_for_screen(Gdk.Screen.get_default(), provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        # Round corners and the shadow need a see-through window, which only a compositor can draw;
        # without one the pill is drawn square (`.oc-flat`), so no white corners show behind it.
        from . import style

        self.window = style.floating_window()
        self._margin = 10 if style.is_composited() else 0
        self._box = Gtk.Box(spacing=8)
        self._box.get_style_context().add_class("openclicky-orb")
        # What leads the line: the resting dashes, the listening bars, the working spinner (all drawn), or a mark.
        self._drawing = Gtk.DrawingArea()
        self._drawing.set_valign(Gtk.Align.CENTER)
        self._drawing.connect("draw", self._draw)
        self._mark = Gtk.Label()
        self._mark.get_style_context().add_class("orb-mark")
        self.label = Gtk.Label()
        self.label.set_ellipsize(3)  # end
        self.label.set_max_width_chars(34)
        self.label.set_xalign(0)
        self._box.pack_start(self._drawing, False, False, 0)
        self._box.pack_start(self._mark, False, False, 0)
        self._box.pack_start(self.label, True, True, 0)
        self.window.add(self._box)
        self.orb = orb
        self.resting_hint = resting_hint
        self._phase = 0.0
        self._ticking: int | None = None
        self.shows, self.position, self.size, self.theme = "whileDictating", "bottom", "normal", "dark"
        if settings is not None:
            self.apply(settings)
        orb.listeners.append(self.update)

    def apply(self, settings) -> None:
        """Settings → The Orb, at once."""
        self.shows, self.position, self.size, self.theme = settings.orb_shows, settings.orb_position, settings.orb_size, settings.orb_theme
        style = self._box.get_style_context()
        for name in ("small", "large", "light", "coral"):
            style.remove_class(name)
        if self.size != "normal":
            style.add_class(self.size)
        if self.theme in ("light", "coral"):
            style.add_class(self.theme)
        self.update(self.orb)

    def _ink(self) -> tuple[float, float, float, float]:
        return (0.2, 0.2, 0.2, 1) if self.theme == "light" else (1, 1, 1, 0.92)

    def _draw(self, area, context) -> bool:
        import math

        width, height = area.get_allocated_width(), area.get_allocated_height()
        context.set_source_rgba(*self._ink())
        phase = self.orb.phase
        if phase == "idle":
            dash = 6 if self.size == "small" else 9
            for index in range(2):
                x = (width - (2 * dash + 6)) / 2 + index * (dash + 6)
                context.rectangle(x, height / 2 - 1.25, dash, 2.5)
            context.fill()
        elif phase == "listening":
            for index in range(5):
                wobble = (math.sin(self._phase * 9 + index * 1.3) + 1) / 2
                bar = max(3.0, 3 + 9 * (0.5 + 0.5 * wobble))
                context.rectangle(index * 6, (height - bar) / 2, 3, bar)
            context.fill()
        elif phase == "working":
            context.set_line_width(2)
            context.set_line_cap(1)
            red, green, blue, _alpha = self._ink()
            for index in range(8):
                angle = self._phase * 8 + index * math.pi / 4
                context.set_source_rgba(red, green, blue, 0.15 + 0.85 * index / 7)
                context.move_to(width / 2 + 3 * math.cos(angle), height / 2 + 3 * math.sin(angle))
                context.line_to(width / 2 + 6 * math.cos(angle), height / 2 + 6 * math.sin(angle))
                context.stroke()
        return False

    def _tick(self) -> bool:
        if self.orb.phase not in ("listening", "working") or not self.window.get_visible():
            self._ticking = None
            return False
        self._phase += 1 / 30
        self._drawing.queue_draw()
        return True

    def update(self, orb: OrbModel) -> None:
        style = self._box.get_style_context()
        for phase in ("listening", "working", "done", "failed", "expanded", "resting"):
            style.remove_class(phase)
        self._mark.set_no_show_all(True)
        self._mark.hide()
        self._drawing.set_no_show_all(False)
        if orb.phase == "idle":
            if self.shows != "always":
                self.window.hide()
                return
            style.add_class("resting")
            self._drawing.set_size_request(2 * (6 if self.size == "small" else 9) + 6, 12)
            self.label.set_text("")
            self.label.set_no_show_all(True)
            self.label.hide()
            self._box.set_tooltip_text(self.resting_hint or None)
            self._show_window()
            return
        style.add_class(orb.phase)
        style.add_class("expanded")
        self._box.set_tooltip_text(None)
        self.label.set_no_show_all(False)
        if orb.phase in ("listening", "working"):
            self._drawing.set_size_request(28 if orb.phase == "listening" else 16, 16)
            self.label.set_text(orb.message or ("listening…" if orb.phase == "listening" else "…"))
            if self._ticking is None:
                self._ticking = GLib.timeout_add(33, self._tick)
        else:
            self._drawing.set_no_show_all(True)
            self._drawing.hide()
            self._mark.set_no_show_all(False)
            self._mark.set_text(_PHASE_MARKS.get(orb.phase, ""))
            self.label.set_text(orb.message or "")
        self._show_window()

    def _show_window(self) -> None:
        # Shrinks to the new line: a window keeps its largest size unless asked for less.
        self.window.resize(1, 1)
        self.window.show_all()
        self._drawing.queue_draw()
        self._place()

    def _place(self) -> None:
        display = Gdk.Display.get_default()
        monitor = display.get_primary_monitor() or display.get_monitor(0)
        area = monitor.get_workarea()
        width, height = self.window.get_size()
        x = {"bottomLeft": area.x + self.SIDE_MARGIN,
             "bottomRight": area.x + area.width - width - self.SIDE_MARGIN}.get(self.position, area.x + (area.width - width) // 2)
        y = area.y + self.TOP_MARGIN if self.position == "top" else area.y + area.height - height - self.BOTTOM_MARGIN
        # The pill, not the see-through room for its shadow, sits at the margins.
        margin = self._margin
        x += {"bottomLeft": -margin, "bottomRight": margin}.get(self.position, 0)
        self.window.move(x, y + (-margin if self.position == "top" else margin))
