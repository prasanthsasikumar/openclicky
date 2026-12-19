"""The first-run setup: the Mac's permission cards and the start of its tour, as one window of four
pages. It runs before the app starts (so Wayland's permission is in place before the keys are
watched), again with `openclicky-linux setup`, and on Wayland whenever the permission is missing.

1. **hello**, with the pointer flying around a small picture of a window (`WelcomeAnimation`)
2. **permissions**, every one on a single checklist, asked one after the other from one button:
   on Wayland **your keys** (the one-time permission, `inputaccess.py`: the Mac's Accessibility) and
   **your screen** (one screenshot through the desktop, which asks once: the Mac's Screen
   Recording); everywhere the **microphone** (pick one; it is tested with a level meter, nothing kept)
3. **answers**: a free account by email (6-digit code for an existing one), or your own key
4. **all set**: the shortcuts, **start at login** (and OpenClicky in the applications menu), and
   whether the **offline** models (Parakeet and Kokoro, about 840 MB) may download

Nothing here waits for a download: the offline models arrive in the background once the app runs
(`auto_download.py`), and dictation uses the account or a key until they have. Every page can be
skipped but the Wayland permission, without which nothing would hear the keys.
The sentences follow the Mac's (`FirstRunTour.swift`, `PermissionPrompt.swift`), lowercase and short.
"""

from __future__ import annotations

import math
import subprocess
import sys
import threading
import time
from typing import Callable

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, GLib, Gtk  # noqa: E402

from . import accounts, applog, auto_download, autostart, inputaccess, offline, preferences, style  # noqa: E402
from .account_form import AccountForm  # noqa: E402
from . import voice as voice_module  # noqa: E402
from .config import load_settings, save_settings  # noqa: E402
from .recorder import MicrophoneRecording, RecorderUnavailable, default_microphone_name, level_of, list_microphones  # noqa: E402

WINDOW_WIDTH = 580
MICROPHONE_TEST_SECONDS = 3.0


def is_first_run() -> bool:
    return not preferences.get(preferences.SETUP_DONE, False)


def key_kind(key: str) -> str | None:
    """Which vendor a pasted key belongs to, by its prefix: "anthropic", "openrouter", "openai"."""
    key = key.strip()
    if key.startswith("sk-ant-"):
        return "anthropic"
    if key.startswith("sk-or-"):
        return "openrouter"
    if key.startswith("sk-"):
        return "openai"
    return None


KEY_FIELDS = {"anthropic": "anthropic_api_key", "openrouter": "openrouter_api_key", "openai": "openai_api_key"}


def answers_source_sentence(settings=None) -> str | None:
    """Where answers come from now, or None when nothing is set up yet (the Mac's order)."""
    settings = settings or load_settings()
    if settings.anthropic_api_key:
        return "your anthropic key"
    if settings.openrouter_api_key:
        return "your openrouter key"
    if settings.openai_api_key:
        return "your openai key"
    if settings.account_token:
        return f"your free account{' (' + settings.account_email + ')' if settings.account_email else ''}"
    return None


def run_in_background(work: Callable[[], object], done: Callable[[object], None]) -> None:
    def run() -> None:
        try:
            outcome = work()
        except Exception as failure:  # noqa: BLE001 - shown on the page
            outcome = failure
        GLib.idle_add(lambda: (done(outcome), False)[1])
    threading.Thread(target=run, daemon=True).start()


class Page:
    def __init__(self, page_id: str, title: str, detail: str, primary: str = "continue", secondary: str | None = "skip") -> None:
        self.page_id = page_id
        self.box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        self.title = Gtk.Label(label=title, xalign=0)
        self.title.set_line_wrap(True)
        self.title.get_style_context().add_class("headline")
        self.detail = Gtk.Label(label=detail, xalign=0)
        self.detail.set_line_wrap(True)
        self.detail.set_max_width_chars(58)
        self.detail.get_style_context().add_class("detail")
        self.box.pack_start(self.title, False, False, 0)
        self.box.pack_start(self.detail, False, False, 0)
        self.body = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        self.body.set_margin_top(10)
        self.box.pack_start(self.body, True, True, 0)
        self.status = Gtk.Label(xalign=0)
        self.status.set_line_wrap(True)
        self.status.set_max_width_chars(58)
        self.status.get_style_context().add_class("small")
        self.box.pack_start(self.status, False, False, 0)
        self.primary_label = primary
        self.secondary_label = secondary
        self.primary_enabled = True

    def say(self, text: str, good: bool | None = None) -> None:
        context = self.status.get_style_context()
        context.remove_class("good")
        context.remove_class("bad")
        if good is True:
            context.add_class("good")
        elif good is False:
            context.add_class("bad")
        self.status.set_text(text)


class PermissionStep:
    """One line of the permissions checklist: a mark (○ waiting, ● being asked, ✓, ✕), what it is and
    a sentence that becomes the outcome."""

    MARKS = {"waiting": "○", "asking": "●", "good": "✓", "bad": "✕"}

    def __init__(self, step_id: str, title: str, detail: str) -> None:
        self.step_id = step_id
        self.state = "waiting"
        self.box = Gtk.Box(spacing=12)
        self.box.get_style_context().add_class("tile")
        self.mark = Gtk.Label(label=self.MARKS["waiting"], yalign=0)
        self.mark.set_valign(Gtk.Align.START)
        self.mark.get_style_context().add_class("step-mark")
        self.box.pack_start(self.mark, False, False, 0)
        column = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=3)
        title_label = Gtk.Label(label=title, xalign=0)
        title_label.get_style_context().add_class("strong")
        self.note = Gtk.Label(label=detail, xalign=0)
        self.note.set_line_wrap(True)
        self.note.set_max_width_chars(54)
        style.add_class(self.note, "dim", "small")
        self.extra = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        column.pack_start(title_label, False, False, 0)
        column.pack_start(self.note, False, False, 0)
        column.pack_start(self.extra, False, False, 0)
        self.box.pack_start(column, True, True, 0)

    @property
    def settled(self) -> bool:
        return self.state in ("good", "bad")

    def show(self, state: str, note: str | None = None) -> None:
        context = self.mark.get_style_context()
        for name in ("asking", "good", "bad"):
            context.remove_class(name)
        if state != "waiting":
            context.add_class(state)
        self.state = state
        self.mark.set_text(self.MARKS[state])
        if note is not None:
            self.note.set_text(note)


def eased(fraction: float) -> float:
    """Slow, fast, slow: the pointer's flight."""
    return 0.5 - math.cos(math.pi * max(0.0, min(1.0, fraction))) / 2


class WelcomeAnimation:
    """The picture on the first page: a small window, and the pointer flying to three things in it
    with a caption at each, as it will on the real screen. Plain widgets moved on a timer (no cairo
    bridge needed); with the desktop's animations switched off it stays on the first one."""

    WIDTH, HEIGHT = 512, 176
    # The pointer's picture has room for its glow around the triangle (`assets/pointer.svg`).
    POINTER_SIZE, POINTER_TIP = (36, 40), 8
    HOME = (30.0, 120.0)
    # where the pointer's tip lands, and what it says there
    STOPS = (((176.0, 34.0), "ask about anything on your screen"),
             ((368.0, 144.0), "i point at the answer"),
             ((300.0, 92.0), "hold a key, talk, and i type it"))
    TICK_MILLISECONDS = 30
    FLIGHT_SECONDS = 0.8
    PAUSE_SECONDS = 1.9

    def __init__(self) -> None:
        self.widget = Gtk.Fixed()
        self.widget.set_size_request(self.WIDTH, self.HEIGHT)
        self.widget.set_halign(Gtk.Align.CENTER)
        self._put(self._block("mock-window", 336, 164), 88, 6)
        for index in range(3):
            self._put(self._block("mock-light", 10, 10), 102 + index * 16, 18)
        self._put(self._block("mock-bar", 150, 12), 160, 28)                  # the address bar
        for row, width in enumerate((260, 228, 176, 244)):
            self._put(self._block("mock-bar", width, 9), 110, 62 + row * 18)  # some text
        save = Gtk.Label(label="Save")
        save.set_size_request(62, 26)
        save.get_style_context().add_class("mock-button")
        self._put(save, 340, 132)
        self.caption = Gtk.Label()
        self.caption.get_style_context().add_class("mock-caption")
        self.caption.set_no_show_all(True)
        self._put(self.caption, 0, 0)
        self.pointer = Gtk.Box()
        self.pointer.set_size_request(*self.POINTER_SIZE)
        self.pointer.get_style_context().add_class("oc-pointer")
        self._put(self.pointer, self.HOME[0] - self.POINTER_TIP, self.HOME[1] - self.POINTER_TIP)
        self._timer: int | None = None
        self._stop_index = 0
        self._from = self.HOME
        self._phase_started = 0.0
        self._flying = True

    def _put(self, widget: Gtk.Widget, x: float, y: float) -> None:
        self.widget.put(widget, int(x), int(y))

    @staticmethod
    def _block(style_class: str, width: int, height: int) -> Gtk.Box:
        block = Gtk.Box()
        block.set_size_request(width, height)
        block.get_style_context().add_class(style_class)
        return block

    def _move_pointer(self, tip_x: float, tip_y: float) -> None:
        self.widget.move(self.pointer, int(tip_x) - self.POINTER_TIP, int(tip_y) - self.POINTER_TIP)

    def caption_position(self, tip: tuple[float, float], caption_width: int, caption_height: int = 24) -> tuple[int, int]:
        """Beside the pointer, kept inside the picture: below and to the right when there is room."""
        x = tip[0] + 22 if tip[0] + 22 + caption_width <= self.WIDTH else tip[0] - caption_width - 4
        y = tip[1] + 20 if tip[1] + 20 + caption_height <= self.HEIGHT else tip[1] - caption_height - 6
        return int(max(0, x)), int(max(0, y))

    def _land(self) -> None:
        tip, words = self.STOPS[self._stop_index]
        self._move_pointer(tip[0], tip[1])
        self.caption.set_text(words)
        self.caption.show()
        width = self.caption.get_preferred_width()[1]
        self.widget.move(self.caption, *self.caption_position(tip, width))

    def start(self) -> None:
        if self._timer is not None:
            return
        settings = Gtk.Settings.get_default()
        if settings is not None and not settings.get_property("gtk-enable-animations"):
            self._land()
            return
        self._stop_index, self._from, self._flying = 0, self.HOME, True
        self._phase_started = time.monotonic()
        self.caption.hide()
        self._timer = GLib.timeout_add(self.TICK_MILLISECONDS, self._tick)

    def stop(self) -> None:
        if self._timer is not None:
            GLib.source_remove(self._timer)
            self._timer = None

    def _tick(self) -> bool:
        elapsed = time.monotonic() - self._phase_started
        tip = self.STOPS[self._stop_index][0]
        if self._flying:
            along = eased(elapsed / self.FLIGHT_SECONDS)
            self._move_pointer(self._from[0] + (tip[0] - self._from[0]) * along, self._from[1] + (tip[1] - self._from[1]) * along)
            if elapsed >= self.FLIGHT_SECONDS:
                self._flying = False
                self._phase_started = time.monotonic()
                self._land()
        elif elapsed >= self.PAUSE_SECONDS:
            self.caption.hide()
            self._from = tip
            self._stop_index = (self._stop_index + 1) % len(self.STOPS)
            self._flying = True
            self._phase_started = time.monotonic()
        return True


class SetupWindow:
    """The setup, page by page. `finished` is True once it reached the end (or was skipped through),
    False when closed on Wayland's permission page without it."""

    def __init__(self, wayland: bool, on_closed: Callable[[bool], None] = lambda _finished: None) -> None:
        self.wayland = wayland
        self.on_closed = on_closed
        self.finished = False
        style.install()
        self.window = Gtk.Window(title="Set up OpenClicky")
        self.window.set_decorated(False)
        self.window.set_resizable(False)
        self.window.set_position(Gtk.WindowPosition.CENTER)
        self.window.connect("delete-event", lambda *_: self.close() or True)
        # The Mac's setup is a black card on the island; here it is a black card in the middle of the
        # screen, dragged by any empty part of it.
        style.see_through(self.window)
        layout = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=16)
        style.add_class(layout, "oc-dark", "oc-card")
        layout.set_size_request(WINDOW_WIDTH, 470)
        self.card = layout
        drag_area = Gtk.EventBox()
        drag_area.set_visible_window(False)
        drag_area.add(layout)
        drag_area.connect("button-press-event", self._drag)
        self.window.add(drag_area)
        top = Gtk.Box(spacing=10)
        top.pack_start(style.mark(22), False, False, 0)
        self.dots = Gtk.Box(spacing=5)
        self.dots.set_valign(Gtk.Align.CENTER)
        top.pack_start(self.dots, False, False, 4)
        close = Gtk.Button()
        close.set_image(style.icon("window-close-symbolic", 14))
        close.set_always_show_image(True)
        close.set_tooltip_text("Close")
        style.add_class(close, "round", "quiet")
        close.connect("clicked", lambda _button: self.close())
        top.pack_end(close, False, False, 0)
        layout.pack_start(top, False, False, 0)
        self.stack = Gtk.Stack()
        self.stack.set_transition_type(Gtk.StackTransitionType.SLIDE_LEFT_RIGHT)
        self.stack.set_transition_duration(220)
        self.stack.set_vhomogeneous(False)
        layout.pack_start(self.stack, True, True, 0)
        buttons = Gtk.Box(spacing=8)
        self.secondary_button = Gtk.Button()
        self.secondary_button.get_style_context().add_class("quiet")
        self.secondary_button.connect("clicked", lambda _button: self._secondary())
        self.primary_button = Gtk.Button()
        self.primary_button.get_style_context().add_class("primary")
        self.primary_button.connect("clicked", lambda _button: self._primary())
        buttons.pack_start(self.secondary_button, False, False, 0)
        buttons.pack_end(self.primary_button, False, False, 0)
        layout.pack_end(buttons, False, False, 0)

        self.pages: list[Page] = []
        self.actions: dict[str, Callable[[], None]] = {}
        self._build_pages()
        for page in self.pages:
            self.stack.add_named(page.box, page.page_id)
            dot = Gtk.Box()
            dot.get_style_context().add_class("dash")
            self.dots.pack_start(dot, False, False, 0)
        self.index = 0
        self._busy = False
        self._microphone_test: MicrophoneRecording | None = None
        self._downloads_cancelled = threading.Event()

    # MARK: pages

    def _build_pages(self) -> None:
        page = Page("hello", "hi, i'm clicky",
                    "your pointer's new sidekick. hold a key and talk: i type what you say, answer questions "
                    "about your screen and point at things. this takes about a minute.",
                    primary="let's go", secondary=None)
        self.animation = WelcomeAnimation()
        page.box.pack_start(self.animation.widget, False, False, 0)
        page.box.reorder_child(self.animation.widget, 0)
        self.pages.append(page)

        # Every permission on one page, asked one after the other from one button.
        self.steps: list[PermissionStep] = []
        self.step_actions: dict[str, Callable[[PermissionStep, Callable[[], None]], None]] = {}
        if self.wayland and not inputaccess.is_granted():
            self._add_step("keys", "your keys",
                           "to notice the key you hold (left ctrl) and type your words for you. linux asks for your "
                           "password once, then never again. i act only on my own keys and never keep or send a keystroke.",
                           self._allow_keys)
        if self.wayland:
            from .portal import uses_grim

            if not uses_grim():
                self._add_step("screen", "your screen",
                               "so i can see what you ask about and point at it. your desktop asks once: choose share. "
                               "i only look when you ask.",
                               self._allow_screen)
        microphone = self._add_step("microphone", "your microphone",
                                    "to hear you. say something when its turn comes; nothing is kept.", self._check_microphone)
        self.microphone_combo = Gtk.ComboBoxText()
        self.test_button = Gtk.Button(label="test")
        self.test_button.connect("clicked", lambda _button: self._test_microphone())
        row = Gtk.Box(spacing=8)
        row.pack_start(self.microphone_combo, True, True, 0)
        row.pack_start(self.test_button, False, False, 0)
        microphone.extra.pack_start(row, False, False, 0)
        self.level = Gtk.LevelBar()
        self.level.set_min_value(0)
        self.level.set_max_value(1)
        microphone.extra.pack_start(self.level, False, False, 0)
        only_the_microphone = len(self.steps) == 1
        page = Page("permissions", "one quick check" if only_the_microphone else "a few things to allow",
                    "press the button and say something, so i know i can hear you." if only_the_microphone else
                    "press allow once: i ask for each of these in turn, and tick it off.",
                    primary="test microphone" if only_the_microphone else "allow",
                    secondary="not now" if "keys" in self.step_actions else "skip")
        for step in self.steps:
            page.body.pack_start(step.box, False, False, 4)
        self.pages.append(page)
        self.actions["permissions"] = self._run_permissions

        page = Page("answers", "ask me anything, free",
                    "you can start right away on openclicky's free credits. add your email to keep them, or paste your own "
                    "anthropic, openai or openrouter key: it goes straight to them.", primary="continue", secondary=None)
        self.account_form = AccountForm(say=lambda text, good, answers_page=page: answers_page.say(text, good))
        page.body.pack_start(self.account_form.box, False, False, 0)
        page.body.pack_start(self._small("or your own key:"), False, False, 0)
        self.key_entry = Gtk.Entry()
        self.key_entry.set_visibility(False)
        self.key_entry.set_placeholder_text("sk-ant-…, sk-…, sk-or-…")
        key_button = Gtk.Button(label="use this key")
        key_button.connect("clicked", lambda _button: self._use_key())
        self.key_entry.connect("activate", lambda _entry: self._use_key())
        key_row = Gtk.Box(spacing=8)
        key_row.pack_start(self.key_entry, True, True, 0)
        key_row.pack_start(key_button, False, False, 0)
        page.body.pack_start(key_row, False, False, 0)
        self.pages.append(page)

        from .windows import shortcut_rows

        page = Page("done", "you're all set",
                    "i live in the bar at the top of your screen: click it for settings. try these:", primary="start", secondary=None)
        grid = Gtk.Grid(column_spacing=14, row_spacing=8)
        rows = shortcut_rows(load_settings().dictation_key)
        first = [row for start in ("Dictate:", "Ask out loud", "Ask by typing", "Stop") for row in rows if row[2].startswith(start)]
        for row_index, (how, keys, what) in enumerate(first):
            combination = Gtk.Box(spacing=5)
            combination.pack_start(self._small(how.lower()), False, False, 0)
            for key in keys:
                cap = Gtk.Label(label=key)
                cap.get_style_context().add_class("key")
                combination.pack_start(cap, False, False, 0)
            grid.attach(combination, 0, row_index, 1, 1)
            description = Gtk.Label(label=what.split(":")[0].split(".")[0].lower(), xalign=0)
            grid.attach(description, 1, row_index, 1, 1)
        page.body.pack_start(grid, False, False, 0)
        self.start_at_login = Gtk.CheckButton(label="start openclicky when i log in")
        self.start_at_login.set_active(True)
        self.start_at_login.set_margin_top(8)
        page.body.pack_start(self.start_at_login, False, False, 0)
        # Never waited for: the models arrive in the background once the app runs (`auto_download.py`).
        self.offline_in_background = Gtk.CheckButton(label="dictate and speak on this computer, nothing sent anywhere")
        self.offline_in_background.set_active(True)
        self.offline_note = self._small("downloads quietly while you get going (about 840 MB, once; never on a metered "
                                        "network). until it is here your account or key hears you. settings can remove it.")
        self.offline_note.set_margin_start(26)
        page.body.pack_start(self.offline_in_background, False, False, 0)
        page.body.pack_start(self.offline_note, False, False, 0)
        self.pages.append(page)

    def _add_step(self, step_id: str, title: str, detail: str,
                  action: Callable[[PermissionStep, Callable[[], None]], None]) -> PermissionStep:
        step = PermissionStep(step_id, title, detail)
        self.steps.append(step)
        self.step_actions[step_id] = action
        return step

    @staticmethod
    def _small(text: str) -> Gtk.Label:
        label = Gtk.Label(label=text, xalign=0)
        label.set_line_wrap(True)
        label.set_max_width_chars(64)
        style.add_class(label, "dim", "small")
        return label

    def _drag(self, _widget, event) -> bool:
        if event.button == 1:
            self.window.begin_move_drag(event.button, int(event.x_root), int(event.y_root), event.time)
        return False

    # MARK: moving between pages

    @property
    def page(self) -> Page:
        return self.pages[self.index]

    def show(self) -> None:
        self.window.show_all()
        self._show_page()
        self.window.present()

    def _show_page(self) -> None:
        page = self.page
        self.stack.set_visible_child_name(page.page_id)
        for index, dot in enumerate(self.dots.get_children()):
            (dot.get_style_context().add_class if index <= self.index else dot.get_style_context().remove_class)("done")
        self.primary_button.set_label(page.primary_label)
        self.primary_button.set_sensitive(page.primary_enabled and not self._busy)
        self.secondary_button.set_visible(page.secondary_label is not None)
        if page.secondary_label:
            self.secondary_button.set_label(page.secondary_label)
        entering = getattr(self, f"_enter_{page.page_id}", None)
        if entering:
            entering()

    def go_to(self, page_id: str) -> None:
        self.index = next(index for index, page in enumerate(self.pages) if page.page_id == page_id)
        self._show_page()

    def next_page(self) -> None:
        self._leave_page()
        if self.index == len(self.pages) - 1:
            self._finish()
            return
        self.index += 1
        self._show_page()

    def _leave_page(self) -> None:
        if self.page.page_id == "hello":
            self.animation.stop()
        if self.page.page_id == "permissions":
            self._stop_microphone_test()
            chosen = self.microphone_combo.get_active_id()
            try:
                save_settings({"microphone": None if chosen in (None, "default") else chosen})
            except (OSError, ValueError) as failure:
                applog.append(f"setup: microphone not saved ({failure})")
        if self.page.page_id == "done":
            try:
                autostart.set_enabled(self.start_at_login.get_active())
                autostart.install_launcher()
                applog.append(f"setup: start at login {'on' if self.start_at_login.get_active() else 'off'}, launcher installed")
            except OSError as failure:
                applog.append(f"setup: launcher not written ({failure})")
            if self.offline_in_background.get_visible():
                # Unticked: the models never download on their own (Settings still can).
                wanted = self.offline_in_background.get_active()
                for asset in (offline.PARAKEET, voice_module.KOKORO):
                    auto_download.set_declined(asset, not wanted)
                applog.append(f"setup: offline models {'download in the background' if wanted else 'declined'}")

    def _primary(self) -> None:
        if self._busy:
            return
        action = self.actions.get(self.page.page_id)
        if action and self.page.primary_label != "continue":
            action()
        else:
            self.next_page()

    def _secondary(self) -> None:
        if self.page.page_id == "permissions":
            keys = next((step for step in self.steps if step.step_id == "keys"), None)
            if keys is not None and keys.state != "good":
                # Without it nothing could hear the keys on Wayland: the setup ends here.
                self.close()
                return
        self.next_page()

    def _set_busy(self, busy: bool) -> None:
        self._busy = busy
        self.primary_button.set_sensitive(not busy and self.page.primary_enabled)

    def _done_with_action(self, label: str = "continue") -> None:
        self.page.primary_label = label
        self.primary_button.set_label(label)
        self._set_busy(False)

    def _finish(self) -> None:
        self.finished = True
        preferences.set_values(**{preferences.SETUP_DONE: True})
        applog.append("setup: finished")
        self.close()

    def close(self) -> None:
        self.animation.stop()
        self._stop_microphone_test()
        self.window.hide()
        self.on_closed(self.finished)

    # MARK: permissions, one after the other

    def _enter_hello(self) -> None:
        self.animation.start()

    def _run_permissions(self) -> None:
        """Asks for the next thing not settled yet; each step calls back and the next one starts by
        itself. Only the keys stop the run when refused: nothing works without them."""
        step = next((step for step in self.steps if not step.settled), None)
        if step is None:
            self.page.say("")
            self.page.secondary_label = None
            self.secondary_button.hide()
            self._done_with_action()
            return
        self._set_busy(True)
        step.show("asking")

        def settled() -> None:
            if step.step_id == "keys" and step.state != "good":
                step.state = "waiting"  # asked again by the same button
                self._done_with_action("try again")
                return
            self._run_permissions()
        self.step_actions[step.step_id](step, settled)

    def _allow_keys(self, step: PermissionStep, settled: Callable[[], None]) -> None:
        self.page.say("waiting for your password…")

        def granted(outcome) -> None:
            self.page.say("")
            if isinstance(outcome, Exception):
                step.show("bad", f"{outcome}")
            else:
                step.show("good", "i can hear my keys now.")
            settled()
        run_in_background(inputaccess.grant, granted)

    def _allow_screen(self, step: PermissionStep, settled: Callable[[], None]) -> None:
        from . import screencast
        from .portal import ScreenshotRefused, take_portal_screenshot

        self.page.say("your desktop is asking: pick every screen, then share…")

        def answered(outcome) -> None:
            self.page.say("")
            if isinstance(outcome, (ScreenshotRefused, screencast.ScreenCastRefused)):
                step.show("bad", f"{outcome}. you can allow it later: ask a question and choose allow.")
            elif isinstance(outcome, Exception):
                step.show("bad", f"the screenshot failed: {outcome}")
            else:
                step.show("good", "thanks. i'll only look when you ask me something.")
            settled()
        # The picture itself is thrown away: this only lets the desktop ask its question now, and keeps
        # the screen cast's token so later questions are not asked about.
        run_in_background(screencast.capture_monitors if screencast.is_available() else take_portal_screenshot, answered)

    def _check_microphone(self, step: PermissionStep, settled: Callable[[], None]) -> None:
        self._test_microphone(on_done=settled)

    # MARK: microphone

    def _enter_permissions(self) -> None:
        self.microphone_combo.remove_all()
        default_name = default_microphone_name()
        microphones = list_microphones()
        default_description = next((microphone.description for microphone in microphones if microphone.name == default_name), None)
        self.microphone_combo.append("default", f"system default ({default_description})" if default_description else "system default")
        for microphone in microphones:
            self.microphone_combo.append(microphone.name, microphone.description)
        self.microphone_combo.set_active_id(load_settings().microphone or "default")
        if not self.microphone_combo.get_active_id():
            self.microphone_combo.set_active_id("default")

    def _test_microphone(self, on_done: Callable[[], None] = lambda: None) -> None:
        """Three seconds of listening with the level shown; the verdict lands on the checklist. Run by
        the checklist in its turn, and again by the test button (another microphone picked)."""
        if self._microphone_test is not None:
            return
        step = next(step for step in self.steps if step.step_id == "microphone")
        chosen = self.microphone_combo.get_active_id()
        try:
            recording = MicrophoneRecording(microphone=None if chosen in (None, "default") else chosen)
        except (RecorderUnavailable, OSError) as problem:
            step.show("bad", f"{problem}")
            on_done()
            return
        self._microphone_test = recording
        self.test_button.set_sensitive(False)
        step.show("asking", "say something…")
        loudest = [0.0]
        started = time.monotonic()

        def tick() -> bool:
            if self._microphone_test is not recording:
                return False
            level = recording.current_level()
            loudest[0] = max(loudest[0], level)
            self.level.set_value(min(1.0, level * 6))
            if time.monotonic() - started < MICROPHONE_TEST_SECONDS:
                return True
            self._microphone_test = None
            self.test_button.set_sensitive(True)
            self.level.set_value(0)
            try:
                heard = recording.stop()
            except RecorderUnavailable as problem:
                step.show("bad", f"{problem}")
                on_done()
                return False
            from .windows import microphone_test_verdict

            verdict = microphone_test_verdict(max(loudest[0], level_of(heard)))
            step.show("good" if verdict.startswith("✓") else "bad", verdict.lstrip("✓✕ ").lower())
            on_done()
            return False

        GLib.timeout_add(100, tick)

    def _stop_microphone_test(self) -> None:
        if self._microphone_test is not None:
            self._microphone_test.cancel()
            self._microphone_test = None
            self.test_button.set_sensitive(True)
            self.level.set_value(0)

    # MARK: answers

    def _enter_answers(self) -> None:
        self.account_form.refresh()
        source = answers_source_sentence()
        if source:
            self.page.say(f"✓ answers come from {source}.", good=True)
            return
        # Nothing to type to get going (the Mac's tour): a guest on OpenClicky's free credits, so
        # asking works right away; the email above keeps them.
        page = self.page

        def started(outcome) -> None:
            if isinstance(outcome, accounts.Outcome) and outcome.kind == "signed_in":
                self.account_form.refresh()
                page.say("✓ ready: answers come from openclicky's free credits.", good=True)

        run_in_background(accounts.start_guest, started)

    def _use_key(self) -> None:
        key = self.key_entry.get_text().strip()
        kind = key_kind(key)
        if kind is None:
            self.page.say("that doesn't look like an anthropic (sk-ant-), openai (sk-) or openrouter (sk-or-) key.", good=False)
            return
        try:
            save_settings({KEY_FIELDS[kind]: key})
        except (OSError, ValueError) as failure:
            self.page.say(f"✕ not saved: {failure}", good=False)
            return
        self.key_entry.set_text("")
        self.page.say(f"✓ saved. answers come from {answers_source_sentence()}.", good=True)

    # MARK: all set

    def _enter_done(self) -> None:
        already_here = offline.is_installed(offline.PARAKEET) and offline.is_installed(voice_module.KOKORO)
        self.offline_in_background.set_visible(not already_here)
        self.offline_note.set_visible(not already_here)


def install_speech_engine() -> None:
    """sherpa-onnx, the engine Parakeet and Kokoro run on: the same pinned version the Mac embeds
    (engine.py says where it goes)."""
    from . import engine

    try:
        engine.install()
    except engine.EngineInstallFailed as failure:
        raise offline.OfflineEngineError(str(failure)) from failure


def run_setup_window(wayland: bool) -> bool:
    """Shows the setup and waits for it (its own main loop, before the app's starts). True when it was
    finished; False when closed early."""
    outcome = {"finished": False}

    def closed(finished: bool) -> None:
        outcome["finished"] = finished
        Gtk.main_quit()

    from .windows import pointer_icon

    Gtk.Window.set_default_icon(pointer_icon(64))
    window = SetupWindow(wayland=wayland, on_closed=closed)
    window.show()
    Gtk.main()
    return outcome["finished"]
