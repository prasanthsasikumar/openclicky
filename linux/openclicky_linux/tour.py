"""The welcome tour (the Mac's `FirstRunTour`) and the one-minute Settings tour (`SettingsTour`).

**The welcome tour** runs once, after the first-run setup, in a card under the island: hello, then
dictate, ask, and hand over a task, each step waiting for proof that it worked (a take with words,
a spoken answer, an agent task or a quick action) and offering a skip; a note about the free
account's credits when that is what answers; then "you're all set". Each card is said in the
answering voice (the Mac's recordings name Mac keys, so Linux says its own). Tray → Replay
welcome… plays it again.

**The Settings tour** plays the first time Settings opens after the welcome tour (and from General
→ Settings tour): the pointer flies to the rows that matter, page by page, saying what each is for.
Esc, closing the window or a new question ends either.
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Callable

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, GLib, Gtk  # noqa: E402

from . import applog, preferences, settings_look, style  # noqa: E402

DONE_KEY = "welcomeTourDone"
SETTINGS_TOUR_DONE_KEY = "settingsTourDone"
POLL_MILLISECONDS = 500
CARD_TOP = 0  # it hangs from the top of the screen, as the island does
# The steps that prove something, shown as dashes under the card.
PROVING_STEPS = ("dictate", "talk", "act")


@dataclass(frozen=True)
class Card:
    step: str
    title: str
    detail: str
    keys: tuple[str, ...] = ()
    primary: str | None = None
    secondary: str | None = None


def cards(key_name: str, can_ask: bool, on_free_account: bool) -> dict[str, Card]:
    """Every card, for the dictation key in use and what can answer."""
    ask_keys = (key_name, "Left Alt")
    return {
        "meet": Card("meet", "hi, i'm clicky", "your pointer's new sidekick. i'll show you three things. it takes about a minute.",
                     primary="let's go", secondary="skip tour"),
        "dictate": Card("dictate", f"hold {key_name.lower()} and say something",
                        "try “hello openclicky, this is my first take”, then let go. your words are typed where the cursor is.",
                        keys=(key_name,), secondary="skip"),
        "talk": Card("talk", "your turn: ask me something" if can_ask else "you can ask me things too",
                     ("hold " + " and ".join(key.lower() for key in ask_keys) + " and ask “what's this?” about anything on your "
                      "screen. i answer out loud and point.") if can_ask else
                     "about anything on your screen, out loud, and i'll point at it. add your email in settings to switch it on, free.",
                     keys=ask_keys, primary="next", secondary="skip"),
        "act": Card("act", "hand me a task" if can_ask else "i can do things for you too",
                    ("hold " + " and ".join(key.lower() for key in ask_keys) + " and say “make a folder on my desktop called hello "
                     "clicky”, or “open firefox”.") if can_ask else
                    "open apps, make folders, and more, just by asking. add your email in settings to switch it on, free.",
                    keys=ask_keys, primary="next", secondary="skip"),
        "account": Card("account", "you're on a free account",
                        "it has a limited number of free credits. if you already pay for openai, claude or another ai, add that key "
                        "in settings and use it right here.", primary="add my key", secondary="continue"),
        "done": Card("done", "you're all set",
                     "hover the top of the screen any time. keys, microphone and the rest live in settings.",
                     primary="open settings", secondary="done"),
    }


def step_order(on_free_account: bool) -> list[str]:
    return ["meet", "dictate", "talk", "act", *(["account"] if on_free_account else []), "done"]


def proves_dictation(text: str) -> bool:
    """A real first take: a sentence, not one word (what silence turns into)."""
    return len(text.split()) >= 2


@dataclass
class TourHooks:
    key_name: Callable[[], str]
    can_ask: Callable[[], bool]
    on_free_account: Callable[[], bool]
    say: Callable[[str], None]
    stop_saying: Callable[[], None]
    # What has happened so far: counts that grow (takes with words, answers, tasks or quick actions).
    takes: Callable[[], list[str]]
    answers_given: Callable[[], int]
    tasks_done: Callable[[], int]
    open_settings: Callable[[str], None]


class WelcomeTour:
    def __init__(self, hooks: TourHooks, on_finished: Callable[[], None] = lambda: None) -> None:
        self.hooks = hooks
        self.on_finished = on_finished
        self.step: str | None = None
        self._baseline = (0, 0, 0)
        self._poll: int | None = None
        style.install()
        settings_look.install()
        # The card is drawn like the open island (`island.island_path`): black, flaring out at the top.
        self.window = style.floating_window(accepts_focus=False)
        self.window.connect("draw", self._paint)
        card = Gtk.Box(spacing=18)
        style.add_class(card, "oc-dark", "oc-tour")
        self.badge = Gtk.Box()
        self.badge.set_valign(Gtk.Align.CENTER)
        card.pack_start(self.badge, False, False, 0)
        words = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        words.set_valign(Gtk.Align.CENTER)
        self.title = Gtk.Label(xalign=0)
        style.add_class(self.title, "tour-title")
        self.detail = Gtk.Label(xalign=0)
        self.detail.set_line_wrap(True)
        # One width for every card: wrapping lines otherwise shrink it to their shortest.
        self.detail.set_width_chars(40)
        self.detail.set_max_width_chars(40)
        style.add_class(self.detail, "tour-detail")
        self.status = Gtk.Label(xalign=0)
        self.status.set_line_wrap(True)
        self.status.set_max_width_chars(40)
        style.add_class(self.status, "tour-status")
        self.dashes = Gtk.Box(spacing=4)
        self.dashes.set_margin_top(4)
        # The keys the step uses (kept for the tests and the narration; drawn as the badge).
        self.keys = Gtk.Box(spacing=4)
        for widget in (self.title, self.detail, self.status, self.dashes):
            words.pack_start(widget, False, False, 0)
        card.pack_start(words, True, True, 0)
        buttons = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        buttons.set_valign(Gtk.Align.CENTER)
        self.primary = Gtk.Button()
        style.add_class(self.primary, "primary")
        self.primary.connect("clicked", lambda _button: self._primary())
        self.secondary = Gtk.Button()
        style.add_class(self.secondary, "quiet")
        self.secondary.connect("clicked", lambda _button: self._secondary())
        buttons.pack_start(self.primary, False, False, 0)
        buttons.pack_start(self.secondary, False, False, 0)
        card.pack_end(buttons, False, False, 0)
        self.window.add(card)

    def _paint(self, window, context) -> bool:
        if not style.is_composited():
            return False
        from .island import island_path

        width, height = window.get_allocated_width(), window.get_allocated_height()
        island_path(context, width, height, 26)
        context.set_source_rgba(0, 0, 0, 1)
        context.fill()
        return False

    def _show_badge(self, card: Card) -> None:
        """The card's mark at its left: the keys it asks for, or an icon in a dark round badge."""
        for child in self.badge.get_children():
            self.badge.remove(child)
        if card.keys:
            for key in card.keys if len(card.keys) > 1 else card.keys[:1]:
                cap = Gtk.Label(label=key if len(key) <= 5 else key[:4] + "…")
                style.add_class(cap, "tour-key")
                cap.set_valign(Gtk.Align.CENTER)
                self.badge.pack_start(cap, False, False, 3)
            return
        symbol = {"meet": "waving", "account": "envelope", "done": "check"}.get(card.step, "waving")
        holder = Gtk.Box()
        style.add_class(holder, "tour-badge", "done" if card.step == "done" else "")
        if card.step == "done":
            inner = Gtk.Box()
            style.add_class(inner, "tour-check")
            inner.set_center_widget(settings_look.icon("check", 14, "dark"))
            inner.set_halign(Gtk.Align.CENTER)
            inner.set_valign(Gtk.Align.CENTER)
            holder.set_center_widget(inner)
        else:
            holder.set_center_widget(settings_look.icon(symbol, 26, "orange"))
        self.badge.pack_start(holder, False, False, 0)

    def _show_dashes(self, step: str) -> None:
        for child in self.dashes.get_children():
            self.dashes.remove(child)
        self.dashes.set_no_show_all(step not in PROVING_STEPS)
        self.dashes.set_visible(step in PROVING_STEPS)
        if step not in PROVING_STEPS:
            return
        reached = PROVING_STEPS.index(step)
        for index in range(len(PROVING_STEPS)):
            dash = Gtk.Box()
            style.add_class(dash, "tour-dash", "done" if index <= reached else "")
            self.dashes.pack_start(dash, False, False, 0)
        self.dashes.show_all()

    @property
    def is_running(self) -> bool:
        return self.step is not None

    def start(self) -> None:
        applog.append("tour: started")
        self._go("meet")
        if self._poll is None:
            self._poll = GLib.timeout_add(POLL_MILLISECONDS, self._watch)

    def _snapshot(self) -> tuple[int, int, int]:
        return (len(self.hooks.takes()), self.hooks.answers_given(), self.hooks.tasks_done())

    def _go(self, step: str) -> None:
        self.step = step
        self._baseline = self._snapshot()
        card = cards(self.hooks.key_name(), self.hooks.can_ask(), self.hooks.on_free_account())[step]
        self.title.set_text(card.title)
        self.detail.set_text(card.detail)
        self._show_badge(card)
        self._show_dashes(step)
        self.status.set_text("")
        self.status.set_no_show_all(True)
        self.status.hide()
        for child in self.keys.get_children():
            self.keys.remove(child)
        for key in card.keys:
            self.keys.pack_start(Gtk.Label(label=key), False, False, 0)
        self.primary.set_label(card.primary or "")
        self.primary.set_visible(bool(card.primary))
        self.primary.set_no_show_all(not card.primary)
        self.secondary.set_label(card.secondary or "")
        self.window.resize(1, 1)
        self.window.show_all()
        self._place()
        self.hooks.stop_saying()
        self.hooks.say(f"{card.title}. {card.detail}")

    def _place(self) -> None:
        display = Gdk.Display.get_default()
        area = (display.get_primary_monitor() or display.get_monitor(0)).get_workarea()
        natural = self.window.get_preferred_size()[1]
        self.window.move(area.x + (area.width - natural.width) // 2, area.y + CARD_TOP)

    def _watch(self) -> bool:
        if self.step is None:
            self._poll = None
            return False
        takes, answers, tasks = self._snapshot()
        if self.step == "dictate" and takes > self._baseline[0]:
            words = self.hooks.takes()[-1]
            if proves_dictation(words):
                self._succeed(f"✓ heard you: “{words[:60]}{'…' if len(words) > 60 else ''}”")
            else:
                self._say_status(f"i only got “{words}”. say a whole sentence, like the one above.")
                self._baseline = (takes, answers, tasks)
        elif self.step == "talk" and answers > self._baseline[1]:
            self._succeed("✓ that's asking. i'll point whenever it helps.")
        elif self.step == "act" and tasks > self._baseline[2]:
            self._succeed("✓ done. bigger jobs go to an agent while you keep working.")
        return True

    def _say_status(self, status: str) -> None:
        self.status.set_text(status)
        self.status.set_visible(bool(status))

    def _succeed(self, status: str) -> None:
        self._say_status(status)
        step = self.step
        GLib.timeout_add(1600, lambda: (self._advance() if self.step == step else None, False)[1])

    def _advance(self) -> None:
        order = step_order(self.hooks.on_free_account())
        position = order.index(self.step) if self.step in order else len(order) - 1
        if position + 1 >= len(order):
            self.finish()
        else:
            self._go(order[position + 1])

    def _primary(self) -> None:
        if self.step == "account":
            self.hooks.open_settings("keys")
            self._advance()
        elif self.step == "done":
            self.finish()
            self.hooks.open_settings("general")
        else:
            self._advance()

    def _secondary(self) -> None:
        if self.step in ("meet", "done"):
            self.finish()
        else:
            self._advance()

    def finish(self) -> None:
        if self.step is None:
            return
        applog.append(f"tour: finished at {self.step}")
        self.step = None
        self.hooks.stop_saying()
        self.window.hide()
        preferences.set_values(**{DONE_KEY: True})
        self.on_finished()


def tour_is_done() -> bool:
    return preferences.get(DONE_KEY) is True


# MARK: the Settings tour

@dataclass(frozen=True)
class TourStop:
    page: str
    widget_name: str  # a field of the Settings window, or an attribute holding a widget
    line: str


def settings_tour_stops(key_name: str) -> list[TourStop]:
    """The Mac's stops, in its order (`SettingsTourStep.all`), with the Linux keys."""
    return [
        TourStop("dictation", "page_list", "Here's a one-minute tour of settings. Everything is on six pages; esc stops the tour."),
        TourStop("dictation", "dictation_key", "On Dictation, this is the key you hold, anywhere, to type with your voice."),
        TourStop("dictation", "language_segments", "Here you choose the language you speak, and just below, whether AI tidies up "
                                                   "your words."),
        TourStop("words", "", "Your words keeps everything you've dictated, so you can always find it again."),
        TourStop("clicky", "speech_voice", "On Clicky, you choose how I sound. There's a free voice, so you don't need a key."),
        TourStop("clicky", "pointer_presence", "And when I follow your mouse. If I'm hiding, shake the mouse and I'll come back."),
        TourStop("clicky", "talk_keys", f"Hold {key_name.lower()} and left alt to talk to me. Every shortcut is on this page."),
        TourStop("account", "add_key_entry", "If you have your own AI key, or a Claude or ChatGPT plan, add it here. You don't need one "
                                             "to start."),
        TourStop("general", "settings_tour_button", "That's it! You can watch this tour again from here, any time."),
    ]


def seconds_to_say(line: str) -> float:
    """About how long a line takes to say (about 2.6 words a second), and a moment to look."""
    return max(3.0, len(line.split()) / 2.6 + 1.0)


class SettingsTour:
    def __init__(self, settings_window, fly_to: Callable[[int, int], None], show_caption: Callable[[str, float], None],
                 say: Callable[[str], None], stop: Callable[[], None], key_name: Callable[[], str]) -> None:
        self.settings_window = settings_window
        self.fly_to = fly_to
        self.show_caption = show_caption
        self.say = say
        self.stop_pointer = stop
        self.key_name = key_name
        self._stops: list[TourStop] = []
        self._timer: int | None = None
        settings_window.window.connect("hide", lambda _window: self.cancel())

    @property
    def is_running(self) -> bool:
        return bool(self._stops) or self._timer is not None

    def start(self) -> None:
        self._stops = settings_tour_stops(self.key_name())
        applog.append("settings tour: started")
        self._next()

    def cancel(self) -> None:
        if self._timer is not None:
            GLib.source_remove(self._timer)
            self._timer = None
        if self._stops:
            self._stops = []
            self.stop_pointer()

    def _next(self) -> bool:
        self._timer = None
        if not self._stops:
            preferences.set_values(**{SETTINGS_TOUR_DONE_KEY: True})
            self.stop_pointer()
            return False
        stop = self._stops.pop(0)
        self.settings_window.show_page(stop.page)
        GLib.timeout_add(250, lambda: (self._point_at(stop), False)[1])
        self._timer = GLib.timeout_add(int(seconds_to_say(stop.line) * 1000), self._next)
        return False

    def _point_at(self, stop: TourStop) -> None:
        widget = self.settings_window.fields.get(stop.widget_name) or getattr(self.settings_window, stop.widget_name, None)
        target = widget if isinstance(widget, Gtk.Widget) else self.settings_window.stack.get_visible_child()
        place = widget_on_screen(target)
        if place is not None:
            self.fly_to(*place)
        self.show_caption(stop.line, seconds_to_say(stop.line))
        self.say(stop.line)


def widget_on_screen(widget: Gtk.Widget) -> tuple[int, int] | None:
    """The middle of a widget's left part, in desktop pixels (where the pointer's tip goes)."""
    toplevel = widget.get_toplevel()
    window = toplevel.get_window() if toplevel is not None else None
    if window is None or not widget.get_realized():
        return None
    translated = widget.translate_coordinates(toplevel, 0, 0)
    if translated is None:
        return None
    _found, origin_x, origin_y = window.get_origin()
    allocation = widget.get_allocation()
    return origin_x + translated[0] + min(40, allocation.width // 2), origin_y + translated[1] + allocation.height // 2
