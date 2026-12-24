"""The windows people use directly: the ask box, the Settings window, and the tray icon.

- The ask box (left ctrl tapped twice, or the tray): one line, Enter sends, Esc closes. It takes the
  keyboard while open; when it closes the window manager gives the focus back.
- Settings: the fields in `~/.openclicky/shell.json` that matter on Linux, in groups (dictation, the
  voice, the pointer, privacy, the account, answers, your own keys, another provider or your own
  computer (an address, a model or the first it has, a key if it asks for one), the agent, startup), with a line
  that says where dictation and answers will go as you type. Test asks the source answers would
  come from now (unsaved keys too) about a red square. Save writes them with `config.save_settings` (every
  other key stays). Keys show as dots. The account signs in and out at once (`account_form.py`).
- The tray icon (any system tray: Xfce, KDE, MATE, Cinnamon; GNOME needs an extension): Ask…,
  Your words…, Settings…, Quit.
"""

from __future__ import annotations

import dataclasses
import subprocess
from pathlib import Path
import threading
import time
from typing import Callable

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("GdkX11", "3.0")
gi.require_version("Pango", "1.0")
from gi.repository import Gdk, GdkPixbuf, GdkX11, Gio, GLib, Gtk, Pango  # noqa: E402

from . import style  # noqa: E402
from . import settings_look as look  # noqa: E402
from . import __version__, accessibility, auto_download, island, island_plugins, updater, answers, applog, autostart, languages, lanes, offline, preferences, speech_voices  # noqa: E402
from .account_form import AccountForm  # noqa: E402
from . import voice as voice_module  # noqa: E402
from .recorder import MicrophoneRecording, RecorderUnavailable, default_microphone_name, level_of, list_microphones  # noqa: E402
from .config import HOSTED_BACKEND_URL, LinuxSettings, environment_overrides, load_settings, save_settings  # noqa: E402
from .presence import PRESENCE_LABELS  # noqa: E402
from .session import is_wayland_session  # noqa: E402
from .pointer_view import POINTER_OUTLINE, POINTER_HEIGHT, POINTER_WIDTH  # noqa: E402
from .x11 import polygon_rows  # noqa: E402

DICTATION_KEY_CHOICES = (("Control_L", "left ctrl (where fn is on a Mac)"), ("Control_R", "right ctrl"), ("Alt_R", "right alt"),
                         ("Super_R", "right super"), ("Menu", "menu key"))
POINTER_CHOICES = tuple(PRESENCE_LABELS.items())
ORB_SHOWS_CHOICES = (("whileDictating", "While I dictate"), ("always", "Always, resting as a small pill"))
ORB_POSITION_CHOICES = (("bottom", "Bottom centre"), ("bottomLeft", "Bottom left"), ("bottomRight", "Bottom right"), ("top", "Top centre"))
ORB_SIZE_CHOICES = (("small", "Small"), ("normal", "Normal"), ("large", "Large"))
ORB_THEME_CHOICES = (("dark", "Dark"), ("light", "Light"))
QUIET_CHOICES = (("1", "1 minute of quiet"), ("3", "3 minutes of quiet"), ("5", "5 minutes of quiet"),
                 ("10", "10 minutes of quiet"), ("0", "never"))
AUTOMATIC_SOURCE = "automatic"
ANSWER_SOURCE_CHOICES = ((AUTOMATIC_SOURCE, "Automatic (the first that works)"),
                         *((source.id, source.display_name) for source in answers.SOURCES))
# Whose key a source's key is, where its short name is the model's ("Claude", "Grok").
KEY_VENDORS = {"anthropic": "Anthropic", "xai": "xAI"}
# What a menu shows when shell.json has nothing for it.
CHOICE_DEFAULTS = {"island_placement": "notch", "speech_voice": "automatic", "answer_source": AUTOMATIC_SOURCE, "claude_model": answers.DEFAULT_CLAUDE_MODEL, "language_code": languages.AUTOMATIC,
                   "region": languages.detected_region(), "script": languages.NATIVE}
KEY_NAMES = {"Control_L": "Left Ctrl", "Control_R": "Right Ctrl", "Alt_L": "Left Alt", "Alt_R": "Right Alt",
             "Super_R": "Right Super", "Menu": "Menu"}


def shortcut_rows(dictation_key: str, pointer_presence: str = "always") -> list[tuple[str, tuple[str, ...], str]]:
    """What each key combination does, as Settings shows it: (how, keys, what it does). Follows the
    dictation key picked (left ctrl, shared with the ask box, cannot also be tapped to dictate)."""
    key = KEY_NAMES.get(dictation_key, dictation_key)
    rows = [("Hold", (key,), "Dictate: speak, then let go. Your words are typed where the cursor is.")]
    if dictation_key != "Control_L":
        rows.append(("Tap, then tap again", (key,), "Dictate without holding the key."))
    rows += [
        ("Hold", (key, "Left Alt"), "Ask out loud: the pointer answers, shows you where, and guides you step by step."),
        ("Hold", (key, "Shift"), "Hey Clicky: say how to change the selected text (“make it formal”)."),
        ("Hold Left Alt, tap twice", (key,), "Hands-free on fast voice: just talk, until you do it again."),
        ("Tap twice", ("Left Ctrl",), "Ask by typing."),
        ("Press", ("Esc",), "Stop: cancels dictation, stops a spoken answer, ends a guide."),
    ]
    if pointer_presence == "onShake":
        rows.append(("Shake", ("the mouse",), "Bring the pointer back beside the mouse."))
    return rows
DICTATION_ENGINE_CHOICES = (("auto", "Automatic (offline when downloaded)"), ("offline", "Offline, on this computer"),
                            ("openai", "OpenAI (your key)"), ("account", "OpenClicky account"),
                            ("sarvam", "Sarvam (your key; the Indian languages)"),
                            ("assemblyai", "AssemblyAI, words as you speak (OpenClicky account)"))
# The keys "Add a key" offers: (field, provider, what its key looks like).
KEY_PROVIDERS = (
    ("openai_api_key", "OpenAI", "sk-…"),
    ("anthropic_api_key", "Anthropic", "sk-ant-…"),
    ("gemini_api_key", "Gemini", "AIza…"),
    ("openrouter_api_key", "OpenRouter", "sk-or-…"),
    ("xai_api_key", "xAI", "xai-…"),
    ("mistral_api_key", "Mistral", "Mistral key"),
    ("groq_api_key", "Groq", "gsk_…"),
    ("sarvam_api_key", "Sarvam", "sk_…"),
    ("elevenlabs_api_key", "ElevenLabs", "ElevenLabs key"),
    ("google_cloud_api_key", "Google Cloud", "AIza… (Text-to-Speech on)"),
    ("amazon_polly_credentials", "Amazon Polly", "accessKeyId:secretKey[:region]"),
)
SOURCE_URL = "https://github.com/prasanthsasikumar/openclicky"
MICROPHONE_DEFAULT_ID = "default"
MICROPHONE_TEST_SECONDS = 3.0
# Below this the test heard nothing: room noise on a working microphone is above it, a microphone
# that passes no sound at all (muted, or a virtual machine's with nothing behind it) stays far below.
MICROPHONE_SILENCE_LEVEL = 0.002


def microphone_test_verdict(loudest: float) -> str:
    if loudest < MICROPHONE_SILENCE_LEVEL:
        return ("✕ Heard nothing at all. Pick another microphone, or check it is not muted in your sound "
                "settings. In a virtual machine, the host has to pass the microphone through.")
    if loudest < 0.01:
        return "✓ It hears something, but quietly. Speak closer, or raise its volume in your sound settings."
    return "✓ Heard you. This microphone works."


def present_with_focus(window: Gtk.Window) -> None:
    """Shows the window and asks for the keyboard with the X server's own time: opened from a key
    watched through RECORD there is no GTK event, and without a time window managers refuse focus."""
    window.show_all()
    gdk_window = window.get_window()
    timestamp = GdkX11.x11_get_server_time(gdk_window) if isinstance(gdk_window, GdkX11.X11Window) else Gdk.CURRENT_TIME
    window.present_with_time(timestamp)


class ComposerWindow:
    """The ask box, as the Mac's island composer: it hangs from the top of the screen in the island's
    shape (with a compositor), a text-cursor mark, the question, and an esc keycap."""
    WIDTH = 500
    TOP_MARGIN = 0
    SHADOW_MARGIN = 0

    def __init__(self, on_submit: Callable[[str], None]) -> None:
        # Read by the key watcher's thread when esc arrives (often before GTK has handled that esc
        # itself), so an esc that closes this box is not also taken for "dismiss the answer" or
        # "end the guide". A plain bool, set only on the main thread.
        self.is_open_for_key_watcher = False
        style.install()
        look.install()
        self.window = Gtk.Window(title="Ask OpenClicky")
        self.window.set_decorated(False)
        self.window.set_keep_above(True)
        self.window.set_skip_taskbar_hint(True)
        self.window.set_type_hint(Gdk.WindowTypeHint.DIALOG)
        # A dark bar with round corners and a shadow (the room for it is part of the window).
        self._drawn = style.see_through(self.window)
        self._margin = self.SHADOW_MARGIN
        self.window.set_default_size(self.WIDTH, -1)
        self.window.connect("draw", self._paint)
        self.entry = Gtk.Entry()
        self.entry.set_placeholder_text("ask clicky anything about your screen…")
        self.entry.set_has_frame(False)
        # GTK hides the placeholder once the box has the keyboard, which it has from the start; the Mac
        # keeps it until the first letter, so the same words lie under the empty box.
        placeholder = Gtk.Label(label="ask clicky anything about your screen…", xalign=0)
        style.add_class(placeholder, "placeholder")
        placeholder.set_margin_start(3)
        self.entry.connect("changed", lambda entry: placeholder.set_visible(not entry.get_text()))
        field = Gtk.Overlay()
        field.add(self.entry)
        field.add_overlay(placeholder)
        field.set_overlay_pass_through(placeholder, True)
        hint = Gtk.Label(label="esc")
        hint.set_tooltip_text("enter sends · esc closes")
        hint.set_valign(Gtk.Align.CENTER)
        style.add_class(hint, "esc-cap")
        layout = Gtk.Box(spacing=10)
        style.add_class(layout, "oc-dark", "oc-ask", *(("eared",) if self._drawn else ()))
        layout.pack_start(look.icon("textcursor", 18, "orange"), False, False, 0)
        layout.pack_start(field, True, True, 0)
        layout.pack_start(hint, False, False, 0)
        self.window.add(layout)
        self.entry.connect("activate", lambda entry: on_submit(entry.get_text()))
        self.window.connect("key-press-event", self._on_key)
        self.window.connect("delete-event", lambda *_: self.hide() or True)

    def _paint(self, window, context) -> bool:
        if not self._drawn:
            return False
        from .island import island_path

        island_path(context, window.get_allocated_width(), window.get_allocated_height(), 24)
        context.set_source_rgba(0, 0, 0, 1)
        context.fill()
        return False

    def _on_key(self, _window, event) -> bool:
        if event.keyval == Gdk.KEY_Escape:
            self.hide()
            return True
        return False

    def show(self) -> None:
        self.is_open_for_key_watcher = True
        self.entry.set_text("")
        # On the monitor the mouse is on, not centred across all of them (the seam between two).
        display = Gdk.Display.get_default()
        _screen, mouse_x, mouse_y = display.get_default_seat().get_pointer().get_position()[0:3]
        monitor = display.get_monitor_at_point(mouse_x, mouse_y).get_geometry()
        self.window.move(monitor.x + (monitor.width - self.WIDTH) // 2 - self._margin, monitor.y + self.TOP_MARGIN - self._margin)
        present_with_focus(self.window)
        self.entry.grab_focus()

    def hide(self) -> None:
        self.is_open_for_key_watcher = False
        self.window.hide()

    @property
    def is_open(self) -> bool:
        return self.window.get_visible()


class SettingsWindow:
    """OpenClicky's one window, as on the Mac (`DictationWindow.swift`, `SettingsPages.swift`): a sidebar
    of six pages (Dictation, Clicky, Island, Keys & Account, Privacy, General) with search over every
    row above them and Incognito and the account at their foot; beside it the page, under a toolbar
    with back, the page's name and light / dark. The orb, Your words and How it writes open from a
    row on Dictation and keep it selected in the sidebar. A change is saved as it is made."""

    # (page id, title, icon, tint, header line) in the sidebar's order.
    SIDEBAR = (
        ("dictation", "Dictation", "mic", "blue"),
        ("clicky", "Clicky", "sparkle", "purple"),
        ("island", "Island", "island", "black"),
        ("account", "Keys & Account", "key", "green"),
        ("privacy", "Privacy", "hand", "indigo"),
        ("general", "General", "gear", "grey"),
    )
    # Pages opened from a row: their sidebar page.
    PARENTS = {"orb": "dictation", "words": "dictation", "writing": "dictation"}
    # Page names other parts of the app (and older tours) use.
    ALIASES = {"voice": "clicky", "keyboard": "clicky", "keys": "account", "plugins": "island", "about": "general"}
    SAVE_DELAY_MS = 500

    def __init__(self, on_saved: Callable[[LinuxSettings], None] = lambda _settings: None,
                 on_paste_last: Callable[[], None] = lambda: None) -> None:
        self.on_saved = on_saved
        self.on_paste_last = on_paste_last
        # The tours (set by the app; nothing in the Settings-only window).
        self.on_welcome_tour: Callable[[], None] = lambda: None
        self.on_settings_tour: Callable[[], None] = lambda: None
        style.install()
        look.install()
        self.window = Gtk.Window(title="OpenClicky")
        look.add_class(self.window, "oc-settings")
        self.appearance = preferences.get(look.APPEARANCE_KEY) or look.LIGHT
        look.add_class(self.window, self.appearance)
        self.window.set_default_size(860, 780)
        self.window.connect("delete-event", lambda *_: self.window.hide() or True)
        # A test still recording when the window closes stops: the microphone is never left open.
        self.window.connect("hide", lambda _window: self._on_hide())
        self.fields: dict[str, Gtk.Widget] = {}
        self._loaded_speaker: int | None = None
        self._unset_choices: set[str] = set()
        self._loading = False
        self._save_pending: int | None = None
        self._loaded_dictation_key: str | None = None
        # Every row, for the search: (page id, its words, the row's widget).
        self._searchable: list[tuple[str, str, Gtk.Widget]] = []
        self._search_rows: list[tuple[str, "look.Row"]] = []
        self._page_titles: dict[str, str] = {}
        self._page_heroes: dict[str, Gtk.Label] = {}
        self._history: list[str] = []
        self._current_page = "dictation"
        self._current_card: look.Card | None = None
        self._current_layout: Gtk.Box | None = None
        self._moved_rows: list[tuple[Gtk.Widget, Gtk.Box, int]] = []

        # The toolbar: the sidebar's part (window buttons, the sidebar button) and the page's.
        self.sidebar_bar = Gtk.HeaderBar()
        self.sidebar_bar.set_show_close_button(True)
        self.sidebar_bar.set_decoration_layout("close,minimize,maximize:")
        look.add_class(self.sidebar_bar, "sidebar-bar")
        self.sidebar_bar.pack_end(look.round_button("sidebar", "Show or hide the sidebar", self._toggle_sidebar))
        self.content_bar = Gtk.HeaderBar()
        self.content_bar.set_show_close_button(True)
        self.content_bar.set_decoration_layout(":")
        look.add_class(self.content_bar, "content-bar")
        self.back_button = look.round_button("back", "Back", self.go_back)
        self.back_button.set_sensitive(False)
        self.content_bar.pack_start(self.back_button)
        self.page_title = look.label("Dictation", "page-title")
        self.page_title.set_margin_start(6)
        self.content_bar.pack_start(self.page_title)
        self.appearance_button = look.round_button("sun" if self.appearance == look.LIGHT else "moon",
                                                   "Light or dark", self.toggle_appearance)
        self.content_bar.pack_end(self.appearance_button)
        bars = Gtk.Box()
        self.sidebar_bar.set_size_request(240, -1)
        bars.pack_start(self.sidebar_bar, False, False, 0)
        bars.pack_start(self.content_bar, True, True, 0)
        self.window.set_titlebar(bars)

        # The sidebar: search, the pages, and at its foot Incognito and who is signed in.
        self.sidebar = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        look.add_class(self.sidebar, "sidebar-pane")
        self.sidebar.set_size_request(240, -1)
        self.search = Gtk.SearchEntry()
        self.search.set_placeholder_text("Search settings")
        look.add_class(self.search, "search")
        self.search.set_icon_from_icon_name(Gtk.EntryIconPosition.PRIMARY, "oc-search-grey")
        self.search.connect("search-changed", lambda _entry: self._search())
        self.search.set_margin_top(4)
        self.search.set_margin_bottom(12)
        self.sidebar.pack_start(self.search, False, False, 0)
        self.page_list = Gtk.ListBox()
        self.page_list.set_selection_mode(Gtk.SelectionMode.SINGLE)
        self.page_list.connect("row-activated", lambda _list, row: self.show_page(row.page_id))
        self._sidebar_rows: dict[str, Gtk.ListBoxRow] = {}
        for page_id, title, symbol, tint in self.SIDEBAR:
            row = Gtk.ListBoxRow()
            row.page_id = page_id
            line = Gtk.Box(spacing=9)
            line.pack_start(look.tile(symbol, tint, "sidebar"), False, False, 0)
            line.pack_start(look.label(title), False, False, 0)
            row.add(line)
            self.page_list.add(row)
            self._sidebar_rows[page_id] = row
        self.sidebar.pack_start(self.page_list, True, True, 0)
        foot = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        look.add_class(foot, "sidebar-foot")
        incognito = Gtk.Box(spacing=8)
        look.add_class(incognito, "incognito")
        incognito.pack_start(look.label("Incognito"), True, True, 0)
        self.fields["incognito"] = look.switch()
        self.fields["incognito"].set_tooltip_text("Takes still paste, but nothing is saved to history.")
        incognito.pack_end(self.fields["incognito"], False, False, 0)
        foot.pack_start(incognito, False, False, 0)
        who = Gtk.Box(spacing=10)
        look.add_class(who, "who", "sidebar-foot")
        self.avatar = look.label("?", "avatar", xalign=0.5)
        self.avatar.set_valign(Gtk.Align.CENTER)
        who.pack_start(self.avatar, False, False, 0)
        names = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        self.who_name = look.label("Not signed in", "who-name")
        self.who_name.set_ellipsize(Pango.EllipsizeMode.END)
        self.who_detail = look.label("Personal · no account", "who-detail", "secondary")
        names.pack_start(self.who_name, False, False, 0)
        names.pack_start(self.who_detail, False, False, 0)
        who.pack_start(names, True, True, 0)
        who_button = Gtk.Button()
        look.add_class(who_button, "row-button")
        who_button.add(who)
        who_button.connect("clicked", lambda _button: self.show_page("account"))
        foot.pack_start(who_button, False, False, 0)
        self.sidebar.pack_end(foot, False, False, 0)

        # The pages.
        self.stack = Gtk.Stack()
        self.stack.set_transition_type(Gtk.StackTransitionType.CROSSFADE)
        self.stack.set_transition_duration(120)
        content = Gtk.Overlay()
        look.add_class(content, "content-pane")
        content.add(self.stack)
        self.toast = look.label("", wrap=True, max_width=60)
        toast_box = Gtk.Box()
        look.add_class(toast_box, "toast")
        toast_box.pack_start(self.toast, False, False, 0)
        toast_box.set_halign(Gtk.Align.CENTER)
        toast_box.set_valign(Gtk.Align.END)
        toast_box.set_no_show_all(True)
        self.toast_box = toast_box
        content.add_overlay(toast_box)
        outer = Gtk.Box()
        outer.pack_start(self.sidebar, False, False, 0)
        outer.pack_start(content, True, True, 0)
        self.window.add(outer)

        self._build_dictation()
        self._build_orb()
        self._build_clicky()
        self._build_island()
        self._build_account()
        self._build_privacy()
        self._build_general()

        # Search results: the matching rows themselves, moved here under their page's name while searching.
        self._results = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        look.add_class(self._results, "page")
        results_scroller = Gtk.ScrolledWindow()
        results_scroller.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        results_scroller.add(self._results)
        self.stack.add_named(results_scroller, "search")
        self._page_titles["search"] = "Search Results"

        # Kept for the parts of the app (and the tests) that read them: where dictation and answers go,
        # and what the last save said (shown as a toast when there is more to it than "Saved.").
        self.routes_label = Gtk.Label(xalign=0)
        self.status_label = Gtk.Label(xalign=0)
        self.status_label.connect("notify::label", lambda *_: self._show_status())
        self.save_button = Gtk.Button(label="Save")
        self.save_button.connect("clicked", lambda _button: self.save())

        for field_name, widget in self.fields.items():
            if isinstance(widget, (Gtk.CheckButton, Gtk.Switch)):
                widget.connect("notify::active", lambda *_: (self._update_routes(), self._changed()))
            elif isinstance(widget, Gtk.Scale):
                widget.connect("value-changed", lambda *_: self._changed())
            elif isinstance(widget, Gtk.Entry):
                widget.connect("changed", lambda _widget: self._update_routes())
                widget.connect("activate", lambda _widget: self._changed())
                widget.connect("focus-out-event", lambda *_: (self._changed(), False)[1])
            else:
                widget.connect("changed", lambda _widget: (self._update_routes(), self._changed()))
        for widget in (self.start_at_login, self.read_text_boxes, self.agent_mode, self.default_component, *self.plugin_switches.values()):
            widget.connect("notify::active" if isinstance(widget, Gtk.Switch) else "changed", lambda *_: self._changed())
        self.fields["dictation_key"].connect("changed", lambda _widget: self._show_shortcuts())
        self.fields["pointer_presence"].connect("changed", lambda _widget: self._show_shortcuts())

    # MARK: building blocks

    def _page(self, page_id: str, title: str, hero: tuple[str, str, str] | None = None) -> Gtk.Box:
        """A page: its rows go in the box returned, which scrolls. `hero`: (icon, tint, header line)."""
        layout = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        look.add_class(layout, "page")
        scroller = Gtk.ScrolledWindow()
        scroller.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        scroller.add(layout)
        self.stack.add_named(scroller, page_id)
        self._page_titles[page_id] = title
        self._current_page = page_id
        self._current_layout = layout
        self._current_card = None
        if hero:
            card, line = look.hero(hero[0], hero[1], title, hero[2])
            layout.pack_start(card, False, False, 0)
            self._page_heroes[page_id] = line
            self._group("")
        return layout

    def _group(self, title: str | None, count: str | None = None, layout: Gtk.Box | None = None) -> "look.Card":
        """A group of rows on a card, with its name above it (none for a page's first group)."""
        layout = layout or self._current_layout
        if title:
            layout.pack_start(look.group_title(title, count), False, False, 0)
        card = look.Card()
        if not title:
            card.box.set_margin_top(10)
        layout.pack_start(card.box, False, False, 0)
        self._current_card = card
        return card

    def _footer(self, text: str, markup: bool = False) -> Gtk.Label:
        footer = look.group_footer(text, markup=markup)
        self._current_layout.pack_start(footer, False, False, 0)
        return footer

    def _more(self, title: str = "More") -> "look.Card":
        """The page's folded group at the bottom: a row that opens it in place (`isAdvanced`)."""
        layout = self._current_layout
        opener_card = look.Card()
        opener_card.box.set_margin_top(22)
        opener = Gtk.Button()
        look.add_class(opener, "row-button")
        line = Gtk.Box(spacing=8)
        arrow = look.chevron()
        line.pack_start(arrow, False, False, 0)
        line.pack_start(look.label(title, "row-title"), False, False, 0)
        count = look.label("", "row-detail", "secondary")
        line.pack_end(count, False, False, 0)
        opener.add(line)
        opener_card.add(opener)
        layout.pack_start(opener_card.box, False, False, 0)
        revealer = Gtk.Revealer()
        revealer.set_transition_type(Gtk.RevealerTransitionType.SLIDE_DOWN)
        holder = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        card = look.Card()
        card.box.set_margin_top(8)
        holder.pack_start(card.box, False, False, 0)
        revealer.add(holder)
        layout.pack_start(revealer, False, False, 0)

        def toggle() -> None:
            opened = not revealer.get_reveal_child()
            revealer.set_reveal_child(opened)
            arrow.set_from_icon_name("pan-down-symbolic" if opened else "oc-chevron-right-grey", Gtk.IconSize.MENU)
            count.set_visible(not opened)
        opener.connect("clicked", lambda _button: toggle())
        card.count_label = count
        card.revealer = revealer
        self._current_card = card
        self._current_layout = holder
        return card

    def _add(self, row: "look.Row", words: str = "", card: "look.Card | None" = None) -> "look.Row":
        card = card or self._current_card
        card.add(row.box)
        row.box.oc_row = row
        self._search_rows.append((self._current_page, row))
        self._searchable.append((self._current_page, f"{row.title} {row.detail} {words}", row.box))
        if hasattr(card, "count_label"):
            count = len(card.box.get_children())
            card.count_label.set_text(f"{count} setting{'' if count == 1 else 's'}")
        return row

    def _switch_row(self, title: str, detail: str = "", field: str | None = None, leading: Gtk.Widget | None = None,
                    words: str = "") -> Gtk.Switch:
        control = look.switch()
        if field:
            self.fields[field] = control
        self._add(look.Row(title, detail, control, leading=leading), words)
        return control

    def _popup_row(self, title: str, detail: str, choices, field: str | None = None, words: str = "") -> Gtk.ComboBoxText:
        combo = look.popup(choices)
        if field:
            self.fields[field] = combo
        row = self._add(look.Row(title, detail, combo), words + " " + " ".join(text for _value, text in choices))
        combo.oc_row = row
        return combo

    def _entry_row(self, title: str, detail: str, placeholder: str, field: str, secret: bool = False,
                   link: bool = False) -> Gtk.Entry:
        control = look.entry(placeholder, secret=secret, link=link)
        self.fields[field] = control
        row = self._add(look.Row(title, detail, control))
        control.oc_row = row
        return control

    def _nav_row(self, title: str, detail: str, page_id: str) -> "look.Row":
        """A row that opens another page: its name, a line, and a chevron; the whole row is the button."""
        row = look.Row(title, detail, look.chevron())
        button = Gtk.Button()
        look.add_class(button, "row-button")
        button.add(row.box)
        button.connect("clicked", lambda _button: self.show_page(page_id))
        button.oc_row = row
        card = self._current_card
        card.add(button)
        self._search_rows.append((self._current_page, row))
        self._searchable.append((self._current_page, f"{title} {detail}", button))
        row.box = button  # the widget a search moves
        return row

    @staticmethod
    def _hidden_combo(choices) -> Gtk.ComboBoxText:
        """A field's value with no menu of its own: the radios, segments or switch drawn for it set it."""
        combo = Gtk.ComboBoxText()
        for value, text in choices:
            combo.append(value, text)
        return combo

    # MARK: the pages

    def _build_dictation(self) -> None:
        self._page("dictation", "Dictation", ("mic", "blue", "Hold Left Ctrl, speak, and the words land at your cursor."))
        self.fields["dictation_key"] = combo = look.popup(tuple((value, KEY_NAMES.get(value, label)) for value, label in DICTATION_KEY_CHOICES))
        self.dictation_key_row = self._add(look.Row("Dictation key", "", combo), "hold dictate key shortcut")
        combo.oc_row = self.dictation_key_row

        # Who hears you: one radio row per engine, as on the Mac.
        self.fields["dictation_engine"] = self._hidden_combo(DICTATION_ENGINE_CHOICES)
        self.fields["dictation_engine"].connect("changed", lambda combo: self._show_engine(combo.get_active_id()))
        self.engine_radios: dict[str, Gtk.RadioButton] = {}
        self.engine_states: dict[str, Gtk.Label] = {}
        self.offline_row = ModelRow(self, offline.PARAKEET, needs_player=False,
                                    downloaded_line="Your words never leave this computer.",
                                    not_downloaded_line="Takes go to the next engine that can hear until it is.")
        size = offline.PARAKEET.size_bytes // 1_000_000
        engines = (
            ("auto", "Automatic", None, False, "Parakeet once it’s downloaded, else your OpenAI key, else your OpenClicky account."),
            ("offline", "Parakeet, on this computer", "Private · offline", True,
             f"Accurate and offline: nothing leaves this computer. English and 24 European languages. A {size} MB download."),
            ("openai", "OpenAI, with your key", "Audio goes to OpenAI", False, "Needs your own OpenAI key, under Keys & Account."),
            ("account", "OpenAI, via OpenClicky", "Audio goes to OpenAI", False, "Needs an OpenClicky account or your own OpenAI key."),
            ("assemblyai", "AssemblyAI, via OpenClicky", "Audio goes to AssemblyAI", False, "Words appear as you speak. Needs an OpenClicky account."),
            ("sarvam", "Sarvam, with your key", "Audio goes to Sarvam", False, "Hindi and ten more Indian languages. Needs your own Sarvam key."),
        )
        group_leader = None
        for value, title, badge, private, detail in engines:
            radio = Gtk.RadioButton.new_from_widget(group_leader)
            group_leader = group_leader or radio
            radio.connect("toggled", lambda button, value=value: button.get_active() and not self._loading
                          and self.fields["dictation_engine"].set_active_id(value))
            self.engine_radios[value] = radio
            row = look.Row(title, detail, leading=radio, top_aligned=True)
            if badge:
                row.title_label.set_hexpand(False)
                title_line = Gtk.Box(spacing=8)
                row.words.remove(row.title_label)
                title_line.pack_start(row.title_label, False, False, 0)
                title_line.pack_start(look.badge(badge, good=private), False, False, 0)
                row.words.pack_start(title_line, False, False, 0)
                row.words.reorder_child(title_line, 0)
            state = look.label("", "row-detail", "secondary")
            row.trailing.pack_end(state, False, False, 0)
            self.engine_states[value] = state
            if value == "offline":
                under = Gtk.Box(spacing=10)
                under.set_margin_top(6)
                self.offline_row.status.set_hexpand(True)
                look.add_class(self.offline_row.status, "row-detail", "secondary")
                under.pack_start(self.offline_row.status, True, True, 0)
                look.add_class(self.offline_row.button, "plain-button", "small")
                under.pack_start(self.offline_row.button, False, False, 0)
                row.add_under(under)
                row.add_under(self.offline_row.progress)
            self._add(row, "engine who hears you offline private parakeet openai assemblyai sarvam")
        # The names the tests (and the old row) use.
        self.offline_status, self.offline_button = self.offline_row.status, self.offline_row.button
        self.start_offline_download = self.offline_row.start_download

        # Language: detect it, or pin one.
        self.language_mode = look.Segmented((("auto", "Auto-detect"), ("pin", "Pin one")), accent=True)
        self.language_mode.on_change = self._language_mode_picked
        self.language_segments = self.language_mode.box
        self._add(look.Row("Language", "Pins every engine to one language, or lets it detect.", self.language_mode.box),
                  "language detect pin automatic")
        self.fields["language_code"] = combo = look.popup(())
        combo.connect("changed", lambda _combo: self._show_language())
        self.language_row = self._add(look.Row("Pinned language", "Every engine listens for this one, and answers come in it.", combo),
                                      "language speak pinned")
        combo.oc_row = self.language_row
        self.fields["polish_with_model"] = look.switch()
        self._add(look.Row("Clean up my words with AI",
                           "Adds punctuation and fixes numbers, with your style’s rules. Words are tidied when you let go. "
                           "Off: words type straight in as you speak.", self.fields["polish_with_model"]), "polish ai clean")

        self._group("Your writing")
        self._nav_row("Your words", "Every take, with search. Try dictation here.", "words")
        self._nav_row("How it writes", "Dictionary, snippets and per-app styles.", "writing")

        self._group("Microphone")
        self.fields["microphone"] = self._popup_row("Input", "Automatic follows this computer’s default microphone.", (), words="microphone input")
        self.test_microphone_button = look.button("Speak to Test", on_click=lambda: self.test_microphone())
        test_row = self._add(look.Row("Test your microphone", "Hear whether the chosen input picks you up.", self.test_microphone_button),
                             "microphone test level")
        self.microphone_level = Gtk.LevelBar()
        self.microphone_level.set_min_value(0)
        self.microphone_level.set_max_value(1)
        self.microphone_level.set_margin_top(6)
        self.microphone_test_result = look.label("", "row-detail", "secondary", wrap=True)
        test_row.add_under(self.microphone_level)
        test_row.add_under(self.microphone_test_result)
        self._microphone_test = None

        self._more()
        self.fields["region"] = self._popup_row("Region", "Which languages the language menu lists.", languages.REGIONS, words="india world")
        self.fields["region"].connect("changed", lambda _combo: self._fill_languages())
        self.fields["script"] = self._popup_row("Script for Indian languages", "Same words, written two ways. The AI clean-up writes it.",
                                                languages.SCRIPTS)
        self.script_row = self.fields["script"].oc_row.box
        self.fields["quiet_minutes"] = self._popup_row("End a quiet take after", "A tapped take finishes on its own after this much silence.",
                                                       QUIET_CHOICES)
        paste_last = look.button("Paste Now", on_click=lambda: self.on_paste_last())
        self._add(look.Row("Paste last take", "Put your last take at the cursor again.", paste_last))
        self._switch_row("Sounds", "Tones when a take starts, stops or finishes.", "sounds", words="tone")
        self._switch_row("Clean up offline takes too", "Sends what Parakeet heard to the model that tidies it, so it then leaves this computer.",
                         "polish_offline_takes")
        self._nav_row("The orb", "The small narrator that shows while you dictate.", "orb")

    def _build_orb(self) -> None:
        self._page("orb", "The orb", ("capsule", "blue", "The small narrator that shows while you dictate."))
        self._current_layout.get_children()[-1].destroy()  # no unlabelled first group here
        self._group("Look")
        self.fields["orb_theme"] = self._popup_row("Theme", "", (("dark", "Black"), ("light", "White")))
        self.fields["orb_size"] = self._hidden_combo(ORB_SIZE_CHOICES)
        self.orb_size = look.Segmented((("small", "Mini"), ("normal", "Full"), ("large", "Large")))
        self.orb_size.on_change = lambda value: self.fields["orb_size"].set_active_id(value)
        self.fields["orb_size"].connect("changed", lambda combo: self.orb_size.set_active_id(combo.get_active_id()))
        self._add(look.Row("Size", "", self.orb_size.box), "size mini full large")
        self.fields["orb_position"] = self._popup_row("Where", "", ORB_POSITION_CHOICES, words="position")
        self._group("When it appears")
        self.fields["orb_shows"] = self._hidden_combo(ORB_SHOWS_CHOICES)
        self.orb_hides = look.switch()
        self.orb_hides.connect("notify::active", lambda switch, _p: self.fields["orb_shows"].set_active_id(
            "whileDictating" if switch.get_active() else "always"))
        self.fields["orb_shows"].connect("changed", lambda combo: self.orb_hides.set_active(combo.get_active_id() != "always"))
        self._add(look.Row("Hide when idle", "Appears when a take starts, leaves when it’s done. Off: it rests as a small pill.",
                           self.orb_hides), "idle show always")
        self.orb_box = self._current_layout

    def _build_clicky(self) -> None:
        self._page("clicky", "Clicky", ("sparkle", "purple", "Hold Left Ctrl + Left Alt and ask about what’s on screen."))
        self.talk_keys = Gtk.Box()
        self._add(look.Row("Talk to Clicky", "Ask about anything on screen. It answers out loud and points. Another key pressed "
                           "with them is a shortcut, not a question.", self.talk_keys), "talk ask voice keys")
        self.fields["speech_voice"] = combo = look.popup(tuple((value, speech_voices.TITLES[value])
                                                               for value in (speech_voices.AUTOMATIC, *speech_voices.AUTOMATIC_ORDER)))
        self.test_voice_button = look.button("Preview", on_click=lambda: self.test_voice())
        controls = Gtk.Box(spacing=10)
        controls.pack_start(combo, False, False, 0)
        controls.pack_start(self.test_voice_button, False, False, 0)
        self.voice_row = self._add(look.Row("Voice", "", controls), "voice speak speaks who")
        combo.oc_row = self.voice_row
        self.voice_test_result = look.label("", "row-detail", "secondary", wrap=True)
        self.voice_row.add_under(self.voice_test_result)
        self.fields["kokoro_speaker"] = self._popup_row("Kokoro voice", "Who speaks when Kokoro does.",
                                                        tuple((str(speaker.id), speaker.label) for speaker in voice_module.SPEAKERS),
                                                        words="voice speaker")
        self.kokoro_row = ModelRow(self, voice_module.KOKORO, needs_player=True,
                                   downloaded_line="Answers are spoken on this computer, free and offline.",
                                   not_downloaded_line="An open voice model that runs on this computer, free and offline. About {size} MB.")
        kokoro = look.Row("Kokoro", "", self.kokoro_row.button)
        look.add_class(self.kokoro_row.button, "plain-button")
        kokoro.words.remove(kokoro.detail_label)
        look.add_class(self.kokoro_row.status, "row-detail", "secondary")
        kokoro.add_under(self.kokoro_row.status)
        kokoro.add_under(self.kokoro_row.progress)
        self._add(kokoro, "voice offline download kokoro")
        self._add(look.Row("More voices", "Add an OpenAI, ElevenLabs, Gemini, Google Cloud or Amazon Polly key under Keys & Account, "
                           "and its voice shows up here.", look.button("Add a Key…", on_click=lambda: self.show_page("account"))), "voices")
        self._switch_row("Speak answers", "Off: answers show on the island, and nothing is said out loud.", "speak_answers", words="voice spoken")
        self.fields["speak_answers"].connect("notify::active", lambda *_: self._update_routes())
        self.fields["answer_source"] = combo = look.popup(ANSWER_SOURCE_CHOICES)
        self.test_answers_button = look.button("Test", on_click=lambda: self.test_answers())
        controls = Gtk.Box(spacing=10)
        controls.pack_start(combo, False, False, 0)
        controls.pack_start(self.test_answers_button, False, False, 0)
        self.answer_source_row = self._add(look.Row("Answers come from", "", controls), "answers model provider automatic")
        combo.oc_row = self.answer_source_row
        self.answers_test_result = look.label("", "row-detail", "secondary", wrap=True)
        self.answer_source_row.add_under(self.answers_test_result)

        self._group("Hands-free")
        self.fields["fast_voice"] = look.switch()
        self.fast_add_key = look.button("Add Key…", on_click=lambda: self.show_page("account"))
        for widget in (self.fast_add_key, self.fields["fast_voice"]):
            widget.set_no_show_all(True)
        fast = Gtk.Box(spacing=8)
        fast.pack_start(self.fast_add_key, False, False, 0)
        fast.pack_start(self.fields["fast_voice"], False, False, 0)
        self.fast_row = self._add(look.Row("Fast replies", "", fast), "fast voice realtime hands-free")
        self.always_listening_keys = Gtk.Box()
        self.always_listening_row = self._add(look.Row("Always listening", "", self.always_listening_keys), "hands-free listening")

        self._group("Pointer")
        self.fields["pointer_presence"] = combo = look.popup(tuple((value, text[:1].upper() + text[1:]) for value, text in POINTER_CHOICES))
        self.pointer_row = self._add(look.Row("Show the pointer", "", combo), "pointer follow mouse shake")
        combo.oc_row = self.pointer_row
        combo.connect("changed", lambda _combo: self._show_pointer_detail())
        if is_wayland_session():
            # Wayland never says where the mouse is: there is nothing to follow.
            combo.set_sensitive(False)

        self._more()
        self.type_keys = Gtk.Box()
        self._add(look.Row("Type to Clicky", "A one-line box opens to type a question.", look.keycaps(("Left Ctrl",), "tap twice")), "type ask box")
        self.edit_keys = Gtk.Box()
        self._add(look.Row("Hey Clicky", "Say how to change the selected text (“make it formal”).", self.edit_keys), "edit rephrase")
        self.fields["claude_model"] = self._popup_row("Claude model", "When Claude answers: Sonnet is quicker, Opus thinks harder.",
                                                      answers.CLAUDE_MODELS)
        self.agent_mode = look.switch()
        self.agent_row = self._add(look.Row("Agent mode", "Clicky can hand bigger tasks to Codex (“make a folder of my screenshots and zip it”).",
                                            self.agent_mode), "agent codex tasks")
        self.agent_status = self.agent_row.detail_label
        self.fields["workspace"] = self._entry_row("Workspace", "Where agents keep their files.", "~/OpenClicky", "workspace")
        self.shortcuts_grid = Gtk.Grid(column_spacing=14, row_spacing=6)
        shortcuts = look.Row("Every shortcut", "")
        shortcuts.words.remove(shortcuts.detail_label)
        shortcuts.add_under(self.shortcuts_grid)
        self.keyboard_sketch = KeyboardSketch()
        self.keyboard_sketch.area.set_margin_top(8)
        shortcuts.add_under(self.keyboard_sketch.area)
        self._add(shortcuts, "shortcuts keys keyboard")
        self.shortcuts_box = self.clicky_box = self._current_layout

    def _build_island(self) -> None:
        self._page("island", "Island", ("island", "black", "What lives at the top of the screen."))
        self.fields["island_placement"] = self._popup_row("Where it lives", "", island.PLACEMENTS, words="notch edge hidden")
        self.fields["island_placement"].connect("changed", lambda combo: self.fields["island_placement"].oc_row.set_detail(
            island.PLACEMENT_DETAILS.get(combo.get_active_id() or "notch", "")))
        self.island_detail = self.fields["island_placement"].oc_row.detail_label
        self.default_component = look.popup(tuple((name, title) for name, title in {**island.BUILT_IN_TITLES, **island_plugins.PLUGIN_TITLES}.items()))
        self._add(look.Row("Shows first", "What the open island shows when nothing else is going on.", self.default_component), "default open")
        self.plugin_switches: dict[str, Gtk.Switch] = {}
        self._group("Tiles")
        self.plugin_switches[island_plugins.MEDIA] = self._switch_row(
            "Now playing", "Shows what your music player is playing, with artwork and controls.", leading=look.tile("music", "red"),
            words="media music spotify")
        self.plugin_switches[island_plugins.SYSTEM] = self._switch_row(
            "System", "CPU, memory, disk and battery at a glance, sampled only while the island shows them.", leading=look.tile("gauge", "blue"))
        self._group("Tools")
        self.plugin_switches[island_plugins.SHELF] = self._switch_row(
            "Shelf", "Drop files, text or links on the island to keep them handy. Drag a tile out, or click it to copy.",
            leading=look.tile("tray", "blue"), words="drop files")
        self.plugin_switches[island_plugins.AGENTS] = self._switch_row(
            "Coding agents", "Follows Claude Code and Codex sessions on this computer from their own logs, and your Claude plan’s limits.",
            leading=look.tile("terminal", "black"), words="claude codex")
        self._more()
        self.fields["glass_level"] = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, 0.0, 1.0, 0.05)
        self.fields["glass_level"].set_draw_value(False)
        self.fields["glass_level"].set_size_request(200, -1)
        self._add(look.Row("Glass", "All black, or see-through like glass.", self.fields["glass_level"]), "glass transparent")
        self.general_box = self._current_layout

    def _build_account(self) -> None:
        self._page("account", "Keys & Account", ("key", "green", "Your own keys come first. An account is optional."))
        self.account_avatar = look.label("?", "avatar", xalign=0.5)
        self.account_avatar.set_size_request(40, 40)
        profile = look.Row("Not signed in", "A free account adds AI polish and spoken answers. Dictation on this computer works without one.",
                           leading=self.account_avatar)
        look.add_class(profile.title_label, "hero-title")
        self.profile_row = self._add(profile, "account sign in email")
        self.account_status = look.label("", "row-detail", "secondary", wrap=True)
        self.account_form = AccountForm(say=self._say_about_account, on_changed=lambda: (self._update_routes(), self._show_who()))
        for widget in (self.account_form.email_button, self.account_form.code_button):
            look.add_class(widget, "accent-button")
        look.add_class(self.account_form.sign_out_button, "plain-button")
        look.add_class(self.account_form.signed_in_label, "row-detail", "secondary")
        self.account_form.box.set_margin_top(8)
        profile.add_under(self.account_form.box)
        profile.add_under(self.account_status)
        self.account_box = self._current_layout

        self._group("Your keys")
        self.key_provider = look.popup(tuple((field, name) for field, name, _hint in KEY_PROVIDERS))
        self.key_provider.set_active(0)
        self.add_key_entry = look.entry("sk-…", secret=True, width=16)
        self.key_provider.connect("changed", lambda combo: self.add_key_entry.set_placeholder_text(
            next(hint for field, _name, hint in KEY_PROVIDERS if field == combo.get_active_id())))
        self.add_key_button = look.button("Add", on_click=self._add_key)
        self.add_key_button.set_sensitive(False)
        self.add_key_entry.connect("changed", lambda entry: self.add_key_button.set_sensitive(bool(entry.get_text().strip())))
        self.add_key_entry.connect("activate", lambda _entry: self._add_key())
        controls = Gtk.Box(spacing=8)
        for widget in (self.key_provider, self.add_key_entry, self.add_key_button):
            controls.pack_start(widget, False, False, 0)
        self._add(look.Row("Add a key", "Answers, fast replies, voices and dictation.", controls),
                  "key api openai anthropic gemini openrouter xai mistral groq sarvam elevenlabs google polly")
        # One row per key added; the key itself stays in its field (shown as dots, never in full).
        self.key_rows: dict[str, look.Row] = {}
        for field, name, hint in KEY_PROVIDERS:
            self.fields[field] = look.entry(hint, secret=True)
            remove = look.button("Remove", small=True, on_click=lambda field=field: self._remove_key(field))
            row = look.Row(name, "", remove)
            row.box.set_no_show_all(True)
            self._current_card.add(row.box)
            self.key_rows[field] = row
        self._footer("Your keys go straight to that provider, never through OpenClicky, and are used instead of the free credits. "
                     "Stored in ~/.openclicky/shell.json.")

        self._group("Another provider or your own computer")
        self._entry_row("Address", "Anything that speaks OpenAI’s chat format: Ollama, LM Studio, llama.cpp, Requesty and others.",
                        "http://localhost:11434/v1", "custom_openai_url", link=True)
        self._entry_row("Model", "Pick a model that can see images, or it can’t answer about your screen. Leave empty for the first one it has.",
                        "e.g. llama3.2-vision", "custom_openai_model")
        self._entry_row("Key", "", "Only if it asks for one", "custom_openai_key", secret=True)
        self.custom_test_button = look.button("Test", on_click=self._test_custom)
        custom_remove = look.button("Remove", on_click=self._remove_custom)
        controls = Gtk.Box(spacing=8)
        controls.pack_start(self.custom_test_button, False, False, 0)
        controls.pack_start(custom_remove, False, False, 0)
        self.custom_test_row = self._add(look.Row("Test", "Asks it what colour a red square is.", controls), "custom server test")

        self._group("Plans")
        self.plan_rows = {}
        for field, title, command in (("use_claude_code_plan", "Claude Code (your Claude plan)", "claude"),
                                      ("use_codex_plan", "Codex (your ChatGPT plan)", "codex")):
            control = look.switch()
            self.fields[field] = control
            control.connect("notify::active", lambda *_: self._update_routes())
            self.plan_rows[field] = (self._add(look.Row(title, "", control), "plan subscription " + command), command)
        self._footer("A plan answers questions, points, and does quick actions like opening apps or making folders. Bigger tasks need the "
                     "agent. Each question starts the command afresh, so a plan answers a few seconds after you ask.")

        self._more("Advanced")
        self.fields["backend_url"] = self._entry_row("OpenClicky’s server", "Leave empty for the hosted one.", HOSTED_BACKEND_URL, "backend_url")

    def _build_privacy(self) -> None:
        self._page("privacy", "Privacy", ("hand", "indigo", "What OpenClicky can see, and what it keeps."))
        self._current_layout.get_children()[-1].destroy()
        self._group("Permissions")
        self.permission_rows = {}
        for key, title, detail in (("microphone", "Microphone", "Listens only during a take. With Parakeet as the engine, audio never leaves this computer."),
                                   ("keys", "Keys and typing", "Hears the dictation key in every app, and types your words where the cursor is."),
                                   ("screen", "Screen", "A picture of your screen goes with a question to Clicky, never otherwise.")):
            dot = look.status_dot("Allowed")
            self.permission_rows[key] = dot
            self._add(look.Row(title, detail, dot), "permission allowed")
        self._group("Your screen")
        self.read_text_boxes = self._switch_row(
            "Read nearby text", "Helps spell names and terms on screen right, and writes “rephrase this” in place. Turns on your "
            "desktop’s accessibility; password boxes are never read.", words="accessibility text boxes")
        self._switch_row("Pause before sending my screen", "A moment to press esc before Clicky sends your screen.", "pause_before_sending")
        self._group("What it keeps")
        self._switch_row("Clipboard history", "Capture what you copy, so it shows in history too.", "clipboard_history")
        self._switch_row("Keep failed takes to retry", "A take that couldn’t finish keeps its recording, to try again.", "keep_failed_audio")
        self._add(look.Row("Delete all takes", "Your dictionary and snippets stay.",
                           look.button("Delete History…", "danger", on_click=self._delete_history)), "delete history recordings")
        self._footer("With Parakeet as the engine, what you dictate stays on this computer unless AI clean-up is on (edits need it too). "
                     "The other engines send audio to the provider you chose. Questions to Clicky always go online with a picture of "
                     "your screen, and fast replies send your voice to OpenAI.")
        self._more("Where things live")
        for title, folder in where_things_are():
            self._add(look.Row(title, str(folder).replace(str(Path.home()), "~"), look.button("Open", on_click=lambda folder=folder: _open_folder(folder))),
                      "folder")
        self.privacy_box = self._current_layout

    def _build_general(self) -> None:
        self._page("general", "General", ("gear", "grey", "Startup, appearance and updates."))
        self.start_at_login = self._switch_row("Open at login", "So Left Ctrl always works.", words="startup autostart")
        self.open_at_login_row = self._search_rows[-1][1]
        self._switch_row("Reduce motion", "The pointer jumps instead of flying, and the orb and the island appear without animating.",
                         "reduce_motion", words="animation")
        self._group("Tours")
        self._add(look.Row("Welcome tour", "Clicky shows you dictating, asking and handing over a task, from the island.",
                           look.button("Replay…", on_click=lambda: self.on_welcome_tour())), "tour")
        self.settings_tour_button = look.button("Play", on_click=lambda: self.on_settings_tour())
        self._add(look.Row("Settings tour", "A one-minute look around this window: Clicky points at what matters most.",
                           self.settings_tour_button), "tour")
        self._group("Updates")
        self.fields["auto_update"] = look.switch()
        self.auto_update_row = self._add(look.Row("Check for updates daily", "Updates come from GitHub releases.", self.fields["auto_update"]),
                                         "update automatic")
        app_icon = Gtk.Image.new_from_pixbuf(pointer_icon(42))
        about = look.Row("OpenClicky", f"Version {__version__} for Linux · Open source, MIT", leading=app_icon)
        look.add_class(about.title_label, "version-title")
        self.check_updates_button = look.button("Check Now", on_click=self.check_updates)
        self.install_update_button = look.button("Install and Restart", "accent", on_click=self.install_update)
        self.install_update_button.set_no_show_all(True)
        about.trailing.pack_end(self.check_updates_button, False, False, 0)
        about.trailing.pack_end(self.install_update_button, False, False, 0)
        self.update_status = look.label("", "row-detail", "secondary", wrap=True)
        about.add_under(self.update_status)
        self._add(about, "version about update")
        self.available_update = None
        self._group("Help")
        self._add(look.Row("Source code", "Issues and pull requests welcome.",
                           look.button("GitHub ↗", on_click=lambda: _open_uri(SOURCE_URL))), "github source")
        bug = Gtk.Box(spacing=8)
        bug.pack_start(look.button("Show Log", on_click=lambda: _open_folder(applog.log_path().parent)), False, False, 0)
        bug.pack_start(look.button("Open Issues ↗", on_click=lambda: _open_uri(SOURCE_URL + "/issues")), False, False, 0)
        self._add(look.Row("Report a bug", "Attach the log. It lists what each take did, never what you said.", bug), "bug log issue")
        self._add(look.Row("Website", "openclicky.org", look.button("Open ↗", on_click=lambda: _open_uri("https://openclicky.org"))), "website")
        self.about_box = self._current_layout

    # MARK: the window

    def add_page(self, page_id: str, title: str, content: Gtk.Widget, before: str | None = None, words: str = "") -> None:
        """A page built elsewhere (Your words, How it writes), opened from its row on Dictation."""
        look.add_class(content, "content-pane")
        self.stack.add_named(content, page_id)
        self._page_titles[page_id] = title
        self._searchable.append((page_id, f"{title} {words}", content))
        content.show_all()

    def show_page(self, page_id: str) -> None:
        page_id = self.ALIASES.get(page_id, page_id)
        if self.search.get_text():
            self.search.set_text("")
            self._restore_rows()
        current = self.stack.get_visible_child_name()
        if current and current != page_id and current != "search":
            self._history.append(current)
        self._show(page_id)

    def _show(self, page_id: str) -> None:
        if self.stack.get_child_by_name(page_id) is None:
            return
        self.stack.set_visible_child_name(page_id)
        self.page_title.set_text(self._page_titles.get(page_id, ""))
        self.back_button.set_sensitive(bool(self._history))
        sidebar_page = self.PARENTS.get(page_id, page_id)
        row = self._sidebar_rows.get(sidebar_page)
        if row is not None:
            self.page_list.select_row(row)
        else:
            self.page_list.unselect_all()

    def go_back(self) -> None:
        if self.search.get_text():
            self.search.set_text("")
            return
        if self._history:
            self._show(self._history.pop())
            self.back_button.set_sensitive(bool(self._history))

    def _toggle_sidebar(self) -> None:
        self.sidebar.set_visible(not self.sidebar.get_visible())

    def toggle_appearance(self) -> None:
        context = self.window.get_style_context()
        context.remove_class(self.appearance)
        self.appearance = look.DARK if self.appearance == look.LIGHT else look.LIGHT
        context.add_class(self.appearance)
        self.appearance_button.get_child().set_from_icon_name(f"oc-{'sun' if self.appearance == look.LIGHT else 'moon'}-grey",
                                                              Gtk.IconSize.MENU)
        preferences.set_values(**{look.APPEARANCE_KEY: None if self.appearance == look.LIGHT else self.appearance})

    def _show_status(self) -> None:
        text = self.status_label.get_text()
        if not text or text == "Saved.":
            self.toast_box.hide()
            return
        self.toast.set_text(text)
        self.toast_box.set_no_show_all(False)
        self.toast_box.show_all()
        shown = text

        def fade() -> bool:
            if self.toast.get_text() == shown:
                self.toast_box.hide()
            return False
        GLib.timeout_add_seconds(6, fade)

    def _on_hide(self) -> None:
        self._stop_microphone_test()
        if self._save_pending is not None:
            GLib.source_remove(self._save_pending)
            self._save_pending = None
            self.save()

    def _changed(self) -> None:
        """A change saves itself, a moment later (several changes at once save once)."""
        if self._loading:
            return
        if self._save_pending is not None:
            GLib.source_remove(self._save_pending)

        def save_now() -> bool:
            self._save_pending = None
            self.save()
            return False
        self._save_pending = GLib.timeout_add(self.SAVE_DELAY_MS, save_now)

    # MARK: the search

    def search_results(self, query: str) -> list[tuple[str, str, Gtk.Widget]]:
        """The rows whose words hold every word of `query` (any case), page by page."""
        words = query.lower().split()
        if not words:
            return []
        return [(page_id, text, widget) for page_id, text, widget in self._searchable
                if all(word in f"{self._page_titles.get(page_id, '')} {text}".lower() for word in words)]

    def _restore_rows(self) -> None:
        """Puts the rows a search borrowed back on their pages, where they were."""
        for widget, card, position in self._moved_rows:
            parent = widget.get_parent()
            if parent is not None:
                parent.remove(widget)
            card.pack_start(widget, False, False, 0)
            card.reorder_child(widget, position)
        for _widget, card, _position in self._moved_rows:
            for child in card.get_children():
                look.set_class(child, "first", False)
            first = next((child for child in card.get_children() if child.get_visible()), None)
            if first is not None:
                look.set_class(first, "first", True)
        self._moved_rows = []
        for _page, row in self._search_rows:
            row.highlight([])
        for child in self._results.get_children():
            self._results.remove(child)
        for row in self._sidebar_rows.values():
            look.set_class(row, "no-match", False)

    def _search(self) -> None:
        query = self.search.get_text().strip()
        self._restore_rows()
        if not query:
            if self.stack.get_visible_child_name() == "search":
                self._show(self._history.pop() if self._history else "dictation")
            return
        words = query.lower().split()
        found = {id(widget) for _page, _text, widget in self.search_results(query)}
        pages_found: set[str] = set()
        by_page: dict[str, list] = {}
        for page_id, row in self._search_rows:
            if id(row.box) in found and row.box.get_visible():
                by_page.setdefault(self.PARENTS.get(page_id, page_id), []).append(row)
        if not by_page:
            self._results.pack_start(look.label(f"Nothing in settings matches “{query}”.", "secondary"), False, False, 0)
        for page_id, _title, _symbol, _tint in self.SIDEBAR:
            rows = by_page.get(page_id)
            if not rows:
                continue
            pages_found.add(page_id)
            self._results.pack_start(look.group_title(self._page_titles[page_id]), False, False, 0)
            card = look.Card()
            for row in rows[:30]:
                parent = row.box.get_parent()
                self._moved_rows.append((row.box, parent, parent.get_children().index(row.box)))
                parent.remove(row.box)
                card.add(row.box)
                row.highlight(words)
            self._results.pack_start(card.box, False, False, 0)
        for page_id, row in self._sidebar_rows.items():
            look.set_class(row, "no-match", page_id not in pages_found)
        self._results.show_all()
        current = self.stack.get_visible_child_name()
        if current != "search":
            if current:
                self._history.append(current)
            self.stack.set_visible_child_name("search")
            self.page_title.set_text("Search Results")
            self.back_button.set_sensitive(True)
        self.page_list.unselect_all()

    def _go_to(self, page_id: str, widget: Gtk.Widget) -> None:
        self.show_page(page_id)
        if widget.get_can_focus():
            widget.grab_focus()

    # MARK: rows that follow other rows

    def _show_shortcuts(self) -> None:
        for child in self.shortcuts_grid.get_children():
            self.shortcuts_grid.remove(child)
        dictation_key = self.fields["dictation_key"].get_active_id() or "Control_L"
        presence = self.fields["pointer_presence"].get_active_id() if "pointer_presence" in self.fields else "always"
        self.shortcut_lines = []
        for row_index, (how, keys, what) in enumerate(shortcut_rows(dictation_key, presence)):
            combination = Gtk.Box(spacing=4)
            combination.set_valign(Gtk.Align.START)
            combination.pack_start(look.label(how, "row-detail", "secondary"), False, False, 0)
            combination.pack_start(look.keycaps(keys), False, False, 0)
            description = look.label(what, "row-detail", wrap=True, max_width=40)
            description.set_valign(Gtk.Align.START)
            self.shortcuts_grid.attach(combination, 0, row_index, 1, 1)
            self.shortcuts_grid.attach(description, 1, row_index, 1, 1)
            self.shortcut_lines.append(f"{how} {' + '.join(keys)}: {what}")
        self.shortcuts_grid.show_all()
        if hasattr(self, "keyboard_sketch"):
            self.keyboard_sketch.show_keys(dictation_key)
        key = KEY_NAMES.get(dictation_key, dictation_key)
        self._page_heroes["dictation"].set_text(f"Hold {key}, speak, and the words land at your cursor.")
        self._page_heroes["clicky"].set_text(f"Hold {key} + Left Alt and ask about what’s on screen.")
        self.dictation_key_row.set_detail(f"Hold to talk anywhere. Tap to start a take, tap again to finish. While it is the "
                                          f"dictation key, {key} does nothing else." if dictation_key != "Control_L" else
                                          "Hold to talk anywhere, let go to type it. Esc discards a take.")
        self.open_at_login_row.set_detail(f"So {key} always works.")
        for holder, keys, gesture in ((self.talk_keys, (key, "Left Alt"), "hold"), (self.edit_keys, (key, "Shift"), "hold"),
                                      (self.always_listening_keys, ("Left Alt", key), "tap twice")):
            for child in holder.get_children():
                holder.remove(child)
            holder.pack_start(look.keycaps(keys, gesture), False, False, 0)
            holder.show_all()
        self.always_listening_row.set_detail(f"Hold Left Alt and tap {key} twice to start, again to stop: just talk, no keys. "
                                             "Needs fast replies.")

    def _show_pointer_detail(self) -> None:
        details = {"always": "It rests beside the mouse and flies to what Clicky means.",
                   "whileMoving": "It shows while the mouse moves, and flies to what Clicky means.",
                   "onShake": "Hidden until you shake the mouse, or until Clicky needs it.",
                   "whenAnswering": "Hidden until Clicky answers and points at something."}
        if is_wayland_session():
            self.pointer_row.set_detail("On Wayland it rests at the top of the screen and flies out to what an answer is about. "
                                        "Wayland never tells an app where the mouse is, so it cannot follow it.")
        else:
            self.pointer_row.set_detail(details.get(self.fields["pointer_presence"].get_active_id() or "always", ""))

    def _show_engine(self, engine: str | None) -> None:
        radio = self.engine_radios.get(engine or "auto")
        if radio is not None and not radio.get_active():
            loading, self._loading = self._loading, True
            radio.set_active(True)
            self._loading = loading

    def _language_mode_picked(self, mode: str) -> None:
        combo = self.fields["language_code"]
        if mode == "auto":
            combo.set_active_id(languages.AUTOMATIC)
        elif (combo.get_active_id() or languages.AUTOMATIC) == languages.AUTOMATIC:
            # The region's first language, as a starting point.
            model = combo.get_model()
            if model is not None and len(model) > 1:
                combo.set_active(1)
        self._show_language()

    def _show_language(self) -> None:
        pinned = (self.fields["language_code"].get_active_id() or languages.AUTOMATIC) != languages.AUTOMATIC
        if self.language_mode.get_active_id() != ("pin" if pinned else "auto"):
            self.language_mode.set_active_id("pin" if pinned else "auto")
        self.language_row.box.set_no_show_all(not pinned)
        self.language_row.box.set_visible(pinned)
        if pinned:
            self.language_row.box.show_all()
        self._show_script_row()

    def _show_who(self) -> None:
        """The sidebar's foot and the account card: who is signed in, if anyone."""
        settings = load_settings()
        email = settings.account_email
        signed_in = bool(settings.account_token)
        initial = (email or "?")[:1].upper() if signed_in else "?"
        self.avatar.set_text(initial)
        self.account_avatar.set_text(initial)
        name = email if email else ("Free credits" if signed_in else "Not signed in")
        self.who_name.set_text(name)
        self.who_detail.set_text("Personal · free account" if signed_in else "Personal · no account")
        self.profile_row.title = name
        self.profile_row.title_label.set_text(name)
        self.profile_row.set_detail("Answers, AI polish and spoken answers come from your free account when you have no key of your own."
                                    if signed_in else "A free account adds AI polish and spoken answers. Dictation on this computer works "
                                    "without one. No password: your email, and a code.")

    def _show_keys(self) -> None:
        """A row for each key added, with its last four characters."""
        for field, row in self.key_rows.items():
            key = self.fields[field].get_text().strip()
            row.set_detail(f"{key[:3]}…{key[-4:]}" if len(key) > 10 else "Added" if key else "")
            row.box.set_no_show_all(not key)
            row.box.set_visible(bool(key))
            if key:
                row.box.show_all()

    def _add_key(self) -> None:
        key = self.add_key_entry.get_text().strip()
        field = self.key_provider.get_active_id()
        if not key or not field:
            return
        self.fields[field].set_text(key)
        self.add_key_entry.set_text("")
        self._show_keys()
        self._update_routes()
        self._changed()

    def _remove_key(self, field: str) -> None:
        self.fields[field].set_text("")
        self._show_keys()
        self._update_routes()
        self._changed()

    def _remove_custom(self) -> None:
        for field in ("custom_openai_url", "custom_openai_model", "custom_openai_key"):
            self.fields[field].set_text("")
        self.custom_test_row.set_detail("Asks it what colour a red square is.")
        self._changed()

    def _test_custom(self) -> None:
        settings = self.form_settings()
        source = answers.SOURCES_BY_ID[answers.CUSTOM_OPENAI]
        if not (settings.custom_openai_url or "").strip():
            self.custom_test_row.set_detail("✕ Give its address first.")
            return
        self.custom_test_button.set_sensitive(False)
        self.custom_test_row.set_detail("Asking…")

        def run() -> None:
            verdict = answers.check(source, settings)
            GLib.idle_add(lambda: (self.custom_test_button.set_sensitive(True), self.custom_test_row.set_detail(verdict), False)[-1])

        threading.Thread(target=run, daemon=True).start()

    def _show_plans(self) -> None:
        import shutil

        for field, (row, command) in self.plan_rows.items():
            installed = shutil.which(command) is not None
            row.set_detail(f"Switch on to answer with your plan, through the {command} command." if installed
                           else f"Needs the {command} command, signed in to your plan.")

    def _show_permissions(self) -> None:
        from . import inputaccess

        def show(key: str, allowed: bool | None, words: str | None = None) -> None:
            dot = self.permission_rows[key]
            look.set_class(dot.dot, "bad", allowed is False)
            look.set_class(dot.dot, "off", allowed is None)
            dot.words.set_text(words or ("Allowed" if allowed else "Not allowed"))
        try:
            show("microphone", bool(list_microphones()) or None, None if list_microphones() else "No microphone")
        except Exception:  # noqa: BLE001 - no sound server: said, not raised
            show("microphone", None, "Unknown")
        if is_wayland_session():
            show("keys", True, "Allowed")
        else:
            try:
                show("keys", inputaccess.is_granted())
            except OSError:
                show("keys", None, "Unknown")
        show("screen", True, "Asked each time" if is_wayland_session() else "Allowed")

    # MARK: tests a row runs

    @staticmethod
    def _small_label(text: str) -> Gtk.Label:
        return look.label(text, "row-detail", "secondary", wrap=True, max_width=70)

    def _say_about_account(self, text: str, good: bool | None) -> None:
        self.account_status.set_text(text)
        look.set_class(self.account_status, "danger-text", good is False)
        self._show_who()

    def _show_agent_state(self) -> None:
        from . import agent

        if agent.is_tool_installed():
            self.agent_row.set_detail("The openclicky command-line tool is installed: the gate sends tasks to it, questions to the pointer.")
        else:
            self.agent_row.set_detail("Needs the openclicky command-line tool and Codex (see docs/setup.md, “Run the agent”). Without them, "
                                      "quick actions still work: open an app or a site, make or show a folder, the volume, play and pause.")

    # MARK: values and tests

    def _delete_history(self) -> None:
        from .history import TakeAudioStore, TakeStore

        dialog = Gtk.MessageDialog(transient_for=self.window, modal=True, message_type=Gtk.MessageType.QUESTION,
                                   buttons=Gtk.ButtonsType.OK_CANCEL, text="Delete every take and every kept recording?")
        dialog.format_secondary_text("This cannot be undone. Your keys, dictionary, shortcuts and styles stay.")
        answer = dialog.run()
        dialog.destroy()
        if answer != Gtk.ResponseType.OK:
            return
        try:
            store = TakeStore()
            store.delete_all()
            store.close()
            TakeAudioStore().discard_all()
        except (OSError, ValueError) as failure:
            self.status_label.set_text(f"Not deleted: {failure}")
            return
        self.status_label.set_text("Your history and recordings are deleted.")

    def check_updates(self) -> None:
        """Asks GitHub for a newer Linux package, off the main loop."""
        self.check_updates_button.set_sensitive(False)
        self.update_status.set_text("Checking…")

        def run() -> None:
            try:
                found, problem = updater.check(), None
            except OSError as failure:
                found, problem = None, f"Couldn't check: {failure}"
            GLib.idle_add(lambda: (self.show_update(found, problem), False)[1])

        threading.Thread(target=run, daemon=True).start()

    def show_update(self, update, problem: str | None = None) -> None:
        self.check_updates_button.set_sensitive(True)
        self.available_update = update
        if problem:
            self.update_status.set_text(problem)
        elif update is None:
            self.update_status.set_text("You have the newest version.")
        elif not updater.is_installed_copy():
            self.update_status.set_text(f"Version {update.version} is out. This copy runs from a checkout: update it with git pull.")
        else:
            self.update_status.set_text(f"Version {update.version} is ready.")
            self.install_update_button.show()

    def install_update(self) -> None:
        update = self.available_update
        if update is None:
            return
        self.install_update_button.set_sensitive(False)
        self.update_status.set_text(f"Installing {update.version}…")

        def run() -> None:
            try:
                updater.install(update)
            except OSError as failure:
                problem = f"Not installed: {failure}"
                GLib.idle_add(lambda: (self.update_status.set_text(problem), self.install_update_button.set_sensitive(True), False)[-1])
                return
            GLib.idle_add(lambda: (updater.restart(), False)[1])

        threading.Thread(target=run, daemon=True).start()

    def test_voice(self) -> None:
        """Says one sentence in the voice that would speak now (unsaved keys too)."""
        settings = self.form_settings()
        choice = speech_voices.resolve(settings, voice_module.is_ready(), settings.language_code)
        if choice is None:
            self.voice_test_result.set_text("✕ Nothing can speak yet: download Kokoro, add a voice key, or sign in.")
            return
        self.test_voice_button.set_sensitive(False)
        self.voice_test_result.set_text(f"{speech_voices.TITLES[choice]}…")
        sentence = "hi, this is how i'll sound when i answer you."

        def run() -> None:
            problem = None
            try:
                if choice == speech_voices.SYSTEM:
                    subprocess.run(speech_voices.system_voice_command(sentence, settings.language_code), timeout=20)
                elif choice == speech_voices.KOKORO:
                    test_voice = voice_module.Voice()
                    test_voice.speak(sentence, settings.language_code, settings.kokoro_speaker)
                else:
                    voice_module.Voice().play_audio(speech_voices.audio_for(choice, sentence, settings, settings.language_code), "test")
            except (speech_voices.VoiceError, OSError, subprocess.SubprocessError) as failure:
                problem = str(failure)
            GLib.idle_add(lambda: (self._show_voice_test(choice, problem), False)[1])

        threading.Thread(target=run, daemon=True).start()

    def _show_voice_test(self, choice: str, problem: str | None) -> None:
        self.test_voice_button.set_sensitive(True)
        self.voice_test_result.set_text(f"✕ {problem}" if problem else f"✓ {speech_voices.TITLES[choice]} spoke.")

    def _show_voice_allowance(self) -> None:
        """The free voice's characters left this month, when the account is what speaks."""
        settings = self.form_settings()
        if speech_voices.resolve(settings, voice_module.is_ready(), settings.language_code) != speech_voices.ACCOUNT:
            return

        def run() -> None:
            from . import accounts

            standing = accounts.billing(settings)
            used, limit = (standing or {}).get("ttsCharsMonth"), (standing or {}).get("ttsCharsLimit")
            if isinstance(used, (int, float)) and isinstance(limit, (int, float)) and limit > 0:
                line = f"The free voice has {max(0, int(limit - used)):,} of {int(limit):,} characters left this month."
                GLib.idle_add(lambda: (self.voice_test_result.set_text(line), False)[1])

        threading.Thread(target=run, daemon=True).start()

    def form_settings(self) -> LinuxSettings:
        """The settings as the form has them now, saved or not (a key set in the environment wins, as it will)."""
        current = load_settings()
        values = self.values()
        overridden = set(environment_overrides())
        changes = {}
        for field_name, value in values.items():
            if field_name in overridden or not hasattr(current, field_name) or field_name in ("microphone", "kokoro_speaker", "quiet_minutes"):
                continue
            if isinstance(value, str):
                value = value.strip() or None
            if field_name == "answer_source" and value == AUTOMATIC_SOURCE:
                value = None
            if field_name == "custom_openai_model":
                # Kept in the per-source models (`answerModels.customOpenAI`), beside the other sources' models.
                models = {source: model for source, model in (current.answer_models or {}).items() if source != "customOpenAI"}
                changes["answer_models"] = {**models, "customOpenAI": value} if value else models or None
                continue
            changes[field_name] = value
        return dataclasses.replace(current, **changes)

    def test_answers(self) -> None:
        """Asks the source answers would come from now about a red square, off the main thread."""
        settings = self.form_settings()
        source = answers.answering_source(settings)
        if source is None:
            self.answers_test_result.set_text("✕ Nothing can answer yet: sign in, or add a key.")
            return
        self.test_answers_button.set_sensitive(False)
        self.answers_test_result.set_text(f"Asking {source.short_name}…")

        def run() -> None:
            verdict = answers.check(source, settings)
            GLib.idle_add(lambda: (self._show_answers_test(source, verdict), False)[1])

        threading.Thread(target=run, daemon=True).start()

    def _show_answers_test(self, source: "answers.Source", verdict: str) -> None:
        self.test_answers_button.set_sensitive(True)
        self.answers_test_result.set_text(f"{source.short_name}: {verdict}")

    def _fill_languages(self, chosen: str | None = None) -> None:
        """The languages the region offers, keeping the one picked (an option in use always stays)."""
        combo = self.fields["language_code"]
        chosen = combo.get_active_id() if chosen is None else chosen
        region = self.fields["region"].get_active_id() or languages.detected_region()
        combo.remove_all()
        for code, label in languages.language_choices(region, chosen or None):
            combo.append(code, label)
        combo.set_active_id(chosen or languages.AUTOMATIC)
        self._show_script_row()

    def _show_script_row(self) -> None:
        if "script" not in self.fields:
            return
        region = self.fields["region"].get_active_id() or languages.detected_region()
        self.script_row.set_visible(languages.offers_script(region, self.fields["language_code"].get_active_id(),
                                                            self.fields["script"].get_active_id() or languages.NATIVE))
        self.script_row.set_no_show_all(True)

    def _fill_microphones(self, chosen: str | None) -> None:
        """Asked of the sound server each time Settings opens, so a headset plugged in since shows up."""
        combo = self.fields["microphone"]
        combo.remove_all()
        default_name = default_microphone_name()
        microphones = list_microphones()
        default_description = next((microphone.description for microphone in microphones if microphone.name == default_name), None)
        combo.append(MICROPHONE_DEFAULT_ID, f"System default ({default_description})" if default_description else "System default")
        for microphone in microphones:
            combo.append(microphone.name, microphone.description)
        if chosen and not any(microphone.name == chosen for microphone in microphones):
            # Picked before and not connected now: kept, and said so, rather than silently dropped.
            combo.append(chosen, f"{chosen} (not connected)")
        combo.set_active_id(chosen or MICROPHONE_DEFAULT_ID)

    def test_microphone(self, seconds: float = MICROPHONE_TEST_SECONDS) -> None:
        """Records for a few seconds from the chosen microphone, shows how loud it is as it goes,
        then says whether it heard anything. Nothing is kept or sent."""
        if self._microphone_test is not None:
            return
        chosen = self.fields["microphone"].get_active_id()
        microphone = None if chosen in (None, MICROPHONE_DEFAULT_ID) else chosen
        try:
            recording = MicrophoneRecording(microphone=microphone)
        except (RecorderUnavailable, OSError) as problem:
            self.microphone_test_result.set_text(f"✕ {problem}")
            return
        self._microphone_test = recording
        self.test_microphone_button.set_sensitive(False)
        self.microphone_test_result.set_text("Say something…")
        loudest = [0.0]
        started = time.monotonic()

        def tick() -> bool:
            if self._microphone_test is not recording:
                return False
            level = recording.current_level()
            loudest[0] = max(loudest[0], level)
            # Speech sits low on a linear scale; scaled up so talking fills most of the bar.
            self.microphone_level.set_value(min(1.0, level * 6))
            if time.monotonic() - started < seconds:
                return True
            self._finish_microphone_test(recording, loudest[0])
            return False

        GLib.timeout_add(100, tick)

    def _finish_microphone_test(self, recording, loudest: float) -> None:
        self._microphone_test = None
        self.test_microphone_button.set_sensitive(True)
        self.microphone_level.set_value(0)
        try:
            heard = recording.stop()
        except RecorderUnavailable as problem:
            self.microphone_test_result.set_text(f"✕ {problem}")
            return
        loudest = max(loudest, level_of(heard))
        self.microphone_test_result.set_text(microphone_test_verdict(loudest))

    def _stop_microphone_test(self) -> None:
        if self._microphone_test is not None:
            self._microphone_test.cancel()
            self._microphone_test = None
            self.test_microphone_button.set_sensitive(True)
            self.microphone_level.set_value(0)

    def load(self) -> None:
        # The file's own values: a key or backend given in the environment (OPENCLICKY_*_KEY,
        # BACKEND_URL) is never shown here, so Save never writes it into shell.json, which the
        # Mac app reads too. The window says when the environment wins.
        self._loading = True
        try:
            self._load()
        finally:
            self._loading = False

    def _load(self) -> None:
        settings = load_settings(environment={})
        overridden = environment_overrides()
        self._loaded_dictation_key = settings.dictation_key
        self.microphone_test_result.set_text("")
        self.answers_test_result.set_text("")
        self.voice_test_result.set_text("")
        self._unset_choices = set()
        for field_name, widget in self.fields.items():
            value = getattr(settings, field_name)
            if field_name == "microphone":
                self._fill_microphones(value)
            elif isinstance(widget, Gtk.Scale):
                widget.set_value(float(value))
            elif field_name == "language_code":
                if value is None:
                    self._unset_choices.add(field_name)
                self._fill_languages(value or languages.AUTOMATIC)
            elif isinstance(widget, (Gtk.CheckButton, Gtk.Switch)):
                widget.set_active(bool(value))
            elif field_name == "kokoro_speaker":
                self._loaded_speaker = value
                chosen = voice_module.speaker_for(settings.language_code, value)
                widget.set_active_id(str(chosen.id if chosen else voice_module.SPEAKERS[0].id))
            elif isinstance(widget, Gtk.ComboBoxText):
                value = str(value) if isinstance(value, int) else value
                if value is None and field_name in CHOICE_DEFAULTS:
                    self._unset_choices.add(field_name)
                value = value or CHOICE_DEFAULTS.get(field_name)
                if not widget.set_active_id(value):
                    # A key picked by hand in shell.json that is not in the list is shown, not lost.
                    widget.append(value, value)
                    widget.set_active_id(value)
            elif field_name == "backend_url":
                widget.set_text("" if value == HOSTED_BACKEND_URL else value)
            else:
                widget.set_text(value or "")
        self.start_at_login.set_active(autostart.is_enabled())
        self.read_text_boxes.set_active(accessibility.is_enabled())
        on = island.enabled_plugins()
        for plugin, switch in self.plugin_switches.items():
            switch.set_active(plugin in on)
        self.default_component.set_active_id(preferences.get(island.DEFAULT_COMPONENT_KEY) or island.SHORTCUTS)
        self.account_form.refresh()
        self.account_status.set_text("")
        self.agent_mode.set_active(lanes.agent_mode_is_on())
        self._show_agent_state()
        self.offline_row.show_state()
        self.kokoro_row.show_state()
        self._show_engine(self.fields["dictation_engine"].get_active_id())
        self.orb_size.set_active_id(self.fields["orb_size"].get_active_id())
        self.orb_hides.set_active(self.fields["orb_shows"].get_active_id() != "always")
        self.fields["island_placement"].oc_row.set_detail(island.PLACEMENT_DETAILS.get(self.fields["island_placement"].get_active_id() or "notch", ""))
        self._show_language()
        self._show_pointer_detail()
        self._show_who()
        self._show_keys()
        self._show_plans()
        self._show_permissions()
        self._show_voice_allowance()
        self._show_shortcuts()
        self.status_label.set_text(f"Set in the environment, which wins while it is set: {', '.join(overridden)}." if overridden else "")
        self._update_routes()

    def values(self) -> dict[str, str | None]:
        values = {}
        for field_name, widget in self.fields.items():
            if isinstance(widget, (Gtk.CheckButton, Gtk.Switch)):
                values[field_name] = widget.get_active()
            elif isinstance(widget, Gtk.Scale):
                values[field_name] = widget.get_value()
            elif isinstance(widget, Gtk.ComboBoxText):
                values[field_name] = widget.get_active_id()
            else:
                values[field_name] = widget.get_text()
        # A menu left at what an unset key means writes nothing (the Mac's default may change).
        for field_name in self._unset_choices:
            if values.get(field_name) == CHOICE_DEFAULTS[field_name]:
                values[field_name] = None
        # "System default" is no key at all in shell.json.
        if values.get("microphone") == MICROPHONE_DEFAULT_ID:
            values["microphone"] = None
        # The voice is written only when it was picked: `kokoroSpeaker` is the Mac app's own key too,
        # and the language's own first speaker is what an unset one means anyway.
        default_speaker = voice_module.speaker_for(values.get("language_code"), None)
        if self._loaded_speaker is None and default_speaker and values.get("kokoro_speaker") == str(default_speaker.id):
            values["kokoro_speaker"] = None
        return values

    def _update_routes(self) -> None:
        values = self.values()
        # A key set in the environment counts too: it is what the app uses while it is set.
        from_environment = load_settings()

        def has(field_name: str) -> bool:
            if field_name == "account_token":
                # The account form writes it straight into shell.json.
                return bool(from_environment.account_token)
            return bool((values.get(field_name) or "").strip()) or bool(getattr(from_environment, field_name, None) and
                                                                      field_name.endswith("_api_key"))
        engine = values.get("dictation_engine") or "auto"
        offline_ready = offline.is_ready()
        if engine == "offline" or (engine == "auto" and offline_ready):
            dictation = "this computer (offline)" if offline_ready else "nowhere yet: download the offline engine"
        elif engine == "openai" or (engine == "auto" and has("openai_api_key")):
            dictation = "your OpenAI key" if has("openai_api_key") else "nowhere yet: add an OpenAI key"
        elif engine == "sarvam":
            dictation = "Sarvam, with your key" if has("sarvam_api_key") else "nowhere yet: add a Sarvam key"
        elif engine == "assemblyai":
            dictation = "AssemblyAI, through your OpenClicky account" if has("account_token") else "nowhere yet: sign in to your account"
        elif engine == "account" or (engine == "auto" and has("account_token")):
            dictation = "your OpenClicky account" if has("account_token") else "nowhere yet: sign in to your account"
        else:
            dictation = "nowhere yet: download the offline engine, add an OpenAI key, or sign in"
        source = answers.answering_source(self.form_settings())
        answered_by = ("nothing yet: sign in, or add a key" if source is None else "your OpenClicky account" if source.id == "openClickyAccount"
                       else f"your {source.short_name} plan" if source.id in ("claudeCodePlan", "codexPlan")
                       else "the address you gave in Keys & Plans" if source.id == "customOpenAI"
                       else f"your {KEY_VENDORS.get(source.id, source.short_name)} key")
        speaker = speech_voices.resolve(self.form_settings(), voice_module.is_ready(), values.get("language_code"))
        if not values.get("speak_answers"):
            spoken = "Answers are shown, not spoken."
        elif speaker == speech_voices.KOKORO:
            spoken = "Answers are spoken on this computer, in Kokoro's voice."
        elif speaker == speech_voices.SYSTEM:
            spoken = "Answers are spoken in this computer's voice; download Kokoro for a better one."
        elif speaker is not None:
            spoken = f"Answers are spoken by {speech_voices.TITLES[speaker]}."
        else:
            spoken = "Answers are shown; download the offline voice to hear them."
        self.routes_label.set_text(f"Dictation goes to {dictation}.\nAnswers come from {answered_by}.\n{spoken}")
        self._show_routes_on_rows(values, has, offline_ready, source, speaker)

    def _show_routes_on_rows(self, values, has, offline_ready: bool, source, speaker) -> None:
        """Each row says what it means now, as the Mac's do ("Now: your Anthropic key")."""
        if not hasattr(self, "engine_states"):
            return
        needs = {"offline": "" if offline_ready else "Not downloaded",
                 "openai": "" if has("openai_api_key") else "Needs key",
                 "account": "" if has("account_token") or has("openai_api_key") else "Needs account",
                 "assemblyai": "" if has("account_token") else "Needs account",
                 "sarvam": "" if has("sarvam_api_key") else "Needs key",
                 "auto": ""}
        for engine, state in self.engine_states.items():
            state.set_text(needs.get(engine, ""))
            look.set_class(state, "danger-text", engine == "offline" and not offline_ready)
        if source is None:
            answering = "nothing set up yet"
        elif source.id == "openClickyAccount":
            answering = "the free credits of your OpenClicky account"
        elif source.id in ("claudeCodePlan", "codexPlan"):
            answering = f"your {source.short_name} plan"
        elif source.id == answers.CUSTOM_OPENAI:
            answering = "the server you gave under Keys & Account"
        else:
            answering = f"your {KEY_VENDORS.get(source.id, source.short_name)} key"
        self.answer_source_row.set_detail(f"Now: {answering}")
        if not values.get("speak_answers"):
            speaking = "nothing, answers are shown only"
        elif speaker == speech_voices.KOKORO:
            speaking = "Kokoro, on this computer. Free, offline, nothing counted."
        elif speaker == speech_voices.SYSTEM:
            speaking = "this computer’s voice. Free, offline, nothing counted."
        elif speaker == speech_voices.ACCOUNT:
            speaking = "the free voice of your OpenClicky account."
        elif speaker is not None:
            speaking = f"{speech_voices.TITLES[speaker]}, with your key."
        else:
            speaking = "nothing yet: download Kokoro, add a voice key, or sign in"
        self.voice_row.set_detail(f"Now: {speaking}")
        openai_key = has("openai_api_key")
        self.fast_add_key.set_visible(not openai_key)
        self.fields["fast_voice"].set_visible(openai_key)
        self.fast_row.set_detail("Your OpenAI key makes replies faster: about 2 seconds instead of 7." if openai_key else
                                 "Add an OpenAI key for faster replies: about 2 seconds instead of 7.")

    def save(self) -> None:
        try:
            # An address that cannot be used is said, not saved (plain http to the internet, ftp…).
            answers.custom_chat_completions_url(self.fields["custom_openai_url"].get_text())
        except answers.CustomEndpointError as bad_address:
            self.status_label.set_text(f"Not saved: {str(bad_address)[:1].upper()}{str(bad_address)[1:]}")
            return
        try:
            save_settings(self.values())
            preferences.set_values(**{lanes.AGENT_MODE: None if self.agent_mode.get_active() else False})
        except (OSError, ValueError, RuntimeError) as failure:  # RuntimeError: a symlink loop
            self.status_label.set_text(f"Not saved: {failure}")
            return
        for plugin, switch in self.plugin_switches.items():
            island.set_plugin_enabled(plugin, switch.get_active())
        chosen_component = self.default_component.get_active_id()
        preferences.set_values(**{island.DEFAULT_COMPONENT_KEY: None if chosen_component == island.SHORTCUTS else chosen_component})
        if self.read_text_boxes.get_active() != accessibility.is_enabled():
            accessibility.set_enabled(self.read_text_boxes.get_active())
        try:
            # Only when the box changed: an entry the person edited (arguments, a delay) is kept.
            if self.start_at_login.get_active() != autostart.is_enabled():
                autostart.set_enabled(self.start_at_login.get_active())
        except OSError as failure:
            self.status_label.set_text(f"Saved, but starting at login could not be changed: {failure}")
            self.on_saved(load_settings())
            return
        overridden = environment_overrides()
        new_key = self.fields["dictation_key"].get_active_id()
        restart = new_key != self._loaded_dictation_key and self._loaded_dictation_key is not None
        self.status_label.set_text("Saved." + (" A new dictation key takes effect when OpenClicky restarts." if restart else "")
                                   + (f"\nSet in the environment, which wins while it is set: {', '.join(overridden)}." if overridden else ""))
        self.on_saved(load_settings())

    def show(self, page_id: str | None = None) -> None:
        self.load()
        opened_afresh = not self.window.get_visible()
        present_with_focus(self.window)
        if opened_afresh:
            self._history = []
        if page_id or opened_afresh:
            # Opened afresh: General, as on the Mac (the page stack shows whichever page became
            # visible first, a page added later included). Only a shown page can be picked, so
            # the window is shown first.
            self.show_page(page_id or "dictation")
            self._history = []
            self.back_button.set_sensitive(False)
            # Nothing has the keyboard at first, so the search shows its placeholder (as on the Mac).
            self.window.set_focus(None)


def _ellipsized(combo: Gtk.ComboBoxText) -> Gtk.ComboBoxText:
    """A long choice (a microphone's full name) is cut short with "…" instead of widening the window."""
    for cell in combo.get_cells():
        cell.set_property("ellipsize", Pango.EllipsizeMode.END)
        cell.set_property("width-chars", 30)
    return combo


def where_things_are() -> list[tuple[str, "Path"]]:
    """The folders OpenClicky keeps things in, for the Privacy page."""
    from .config import openclicky_directory
    from .history import TakeAudioStore, default_path
    from .offline import models_directory

    return [("Keys and settings", openclicky_directory()), ("Dictionary, shortcuts, styles", openclicky_directory() / "dictation"),
            ("History", default_path().parent), ("Recordings kept to retry", TakeAudioStore().directory),
            ("Downloaded models", models_directory()), ("The log", applog.log_path().parent)]


def _open_uri(address: str) -> None:
    try:
        Gio.AppInfo.launch_default_for_uri(address, None)
    except GLib.Error as failure:
        applog.append(f"settings: the link could not be opened ({type(failure).__name__})")


def _open_folder(folder) -> None:
    """In the file manager, made first if it is not there yet."""
    try:
        Path(folder).mkdir(parents=True, exist_ok=True)
        Gio.AppInfo.launch_default_for_uri(Path(folder).as_uri(), None)
    except (OSError, GLib.Error) as failure:
        applog.append(f"settings: the folder could not be opened ({type(failure).__name__})")


class KeyboardSketch:
    """The bottom rows of a keyboard with OpenClicky's keys lit (the Mac's `KeyboardSketch`): the
    dictation key, left alt (ask out loud with it), shift (Hey Clicky with it), left ctrl (tapped
    twice, the ask box)."""

    # Each row: (label, width in key units, the X keysym names it stands for).
    ROWS = (
        (("Shift", 2.3, ("Shift_L",)), ("Z", 1, ()), ("X", 1, ()), ("C", 1, ()), ("V", 1, ()), ("B", 1, ()), ("N", 1, ()), ("M", 1, ()),
         (",", 1, ()), (".", 1, ()), ("/", 1, ()), ("Shift", 2.7, ("Shift_R",))),
        (("Ctrl", 1.5, ("Control_L",)), ("Super", 1.25, ("Super_L",)), ("Alt", 1.25, ("Alt_L",)), ("", 6.0, ()),
         ("Alt", 1.25, ("Alt_R",)), ("Super", 1.25, ("Super_R",)), ("Menu", 1.25, ("Menu",)), ("Ctrl", 1.25, ("Control_R",))),
    )
    KEY_HEIGHT = 34
    UNIT = 38

    def __init__(self) -> None:
        self.area = Gtk.DrawingArea()
        self.area.set_size_request(int(self.UNIT * 14.2), self.KEY_HEIGHT * 2 + 34)
        self.area.connect("draw", self._draw)
        self.lit: dict[str, str] = {}

    def lit_keys(self, dictation_key: str) -> dict[str, str]:
        """keysym → what it does, for the legend."""
        lit = {"Alt_L": "ask", "Shift_L": "edit", "Shift_R": "edit", "Control_L": "ask box"}
        lit[dictation_key] = "dictate"
        return lit

    def show_keys(self, dictation_key: str) -> None:
        self.lit = self.lit_keys(dictation_key)
        self.area.queue_draw()

    def _draw(self, area, context) -> bool:
        colour = area.get_style_context().get_color(Gtk.StateFlags.NORMAL)
        for row_index, row in enumerate(self.ROWS):
            x = 2.0
            y = 2 + row_index * (self.KEY_HEIGHT + 4)
            for label, width, keysyms in row:
                pixels = width * self.UNIT - 4
                role = next((self.lit[keysym] for keysym in keysyms if keysym in self.lit), None)
                if role:
                    context.set_source_rgba(0.93, 0.36, 0.2, 0.85 if role.startswith("dictate") else 0.4)
                    context.rectangle(x, y, pixels, self.KEY_HEIGHT)
                    context.fill()
                context.set_source_rgba(colour.red, colour.green, colour.blue, 0.45)
                context.rectangle(x + 0.5, y + 0.5, pixels, self.KEY_HEIGHT)
                context.set_line_width(1)
                context.stroke()
                context.set_source_rgba(colour.red, colour.green, colour.blue, 0.9)
                context.move_to(x + 6, y + 14)
                context.show_text(label)
                if role:
                    context.move_to(x + 6, y + self.KEY_HEIGHT - 6)
                    context.show_text(role)
                x += width * self.UNIT
        return False


class ModelRow:
    """A model's row in Settings (the offline engine, the offline voice): its state, and the one
    action that makes sense now: Download (with its size), Cancel while downloading, or Remove."""

    def __init__(self, window: "SettingsWindow", asset: "offline.ModelAsset", needs_player: bool,
                 downloaded_line: str, not_downloaded_line: str) -> None:
        """Makes the row's pieces (`status`, `button`, `progress`); the page places them."""
        self.window = window
        self.asset = asset
        self.needs_player = needs_player
        self.downloaded_line = downloaded_line
        self.not_downloaded_line = not_downloaded_line
        self.status = Gtk.Label(xalign=0)
        self.status.set_line_wrap(True)
        self.button = Gtk.Button()
        self.button.set_valign(Gtk.Align.CENTER)
        self.button.connect("clicked", lambda _button: self._clicked())
        self.progress = Gtk.ProgressBar()
        self.progress.set_margin_top(6)
        self.progress.set_no_show_all(True)
        self._cancelled: threading.Event | None = None
        self._watching_background = False

    def show_state(self, message: str | None = None) -> None:
        if self._cancelled is not None:
            return  # a download in progress shows its own progress
        on_its_own = auto_download.progress_of(self.asset)
        if on_its_own is not None:
            # Started by itself after the setup: shown here, and looked at again in a second.
            done, total = on_its_own
            self.status.set_text(f"Downloading in the background… {done // 1_000_000} of {total // 1_000_000} MB")
            self.button.set_label("Downloading…")
            self.button.set_sensitive(False)
            self.progress.set_fraction(min(1.0, done / total) if total else 0)
            self.progress.show()
            if not self._watching_background:
                self._watching_background = True

                def look_again() -> bool:
                    self._watching_background = False
                    self.show_state()
                    return False
                GLib.timeout_add_seconds(1, look_again)
            return
        if not offline.is_engine_available():
            self.status.set_text(message or "Needs sherpa-onnx: pip install 'openclicky-linux[offline]'")
            self.button.set_label("Download")
            self.button.set_sensitive(False)
        elif offline.is_installed(self.asset):
            missing_player = self.needs_player and voice_module.find_player() is None
            self.status.set_text(message or (f"Downloaded ({offline.installed_size_bytes(self.asset) // 1_000_000} MB). "
                                             + ("No audio player found: install pipewire or pulseaudio-utils." if missing_player
                                                else self.downloaded_line)))
            self.button.set_label("Remove")
            self.button.set_sensitive(True)
        else:
            self.status.set_text(message or "Not downloaded. " + self.not_downloaded_line.format(size=self.asset.size_bytes // 1_000_000))
            self.button.set_label("Download")
            self.button.set_sensitive(True)
        self.progress.hide()

    def _clicked(self) -> None:
        if self._cancelled is not None:
            self._cancelled.set()
            return
        if offline.is_installed(self.asset):
            offline.remove(self.asset)
            # Removed on purpose: it never downloads on its own again.
            auto_download.set_declined(self.asset, True)
            self.show_state()
            self.window._update_routes()
            return
        self.start_download()

    def start_download(self, asset: "offline.ModelAsset | None" = None) -> None:
        """Downloads in the background; progress and the outcome come back to the main loop."""
        auto_download.set_declined(asset or self.asset, False)
        cancelled = threading.Event()
        self._cancelled = cancelled
        self.button.set_label("Cancel")
        self.progress.set_fraction(0)
        self.progress.show()
        self.status.set_text("Downloading…")

        def progress(done: int, total: int) -> None:
            GLib.idle_add(lambda: (self._show_progress(done, total), False)[1])

        def run() -> None:
            try:
                offline.download(asset or self.asset, on_progress=progress, cancelled=cancelled)
                outcome = None
            except offline.OfflineEngineError as failure:
                outcome = str(failure)
            GLib.idle_add(lambda: (self._finished(outcome), False)[1])

        threading.Thread(target=run, daemon=True).start()

    def _show_progress(self, done: int, total: int) -> None:
        if self._cancelled is None:
            return
        self.progress.set_fraction(min(1.0, done / total) if total else 0)
        self.status.set_text(f"Downloading… {done // 1_000_000} of {total // 1_000_000} MB")

    def _finished(self, problem: str | None) -> None:
        self._cancelled = None
        self.show_state(f"Not downloaded: {problem}." if problem else None)
        self.window._update_routes()


def pointer_icon(size: int = 22) -> GdkPixbuf.Pixbuf:
    """OpenClicky's icon at a size: the app icon for windows and the taskbar, the pointer mark alone
    for the small tray icon (the app icon's detail is lost under 32 pixels)."""
    assets = Path(__file__).with_name("assets")
    try:
        if size >= 32:
            return GdkPixbuf.Pixbuf.new_from_file_at_size(str(assets / "openclicky-256.png"), size, size)
        return GdkPixbuf.Pixbuf.new_from_file_at_size(str(assets / "mark.svg"), size, size)
    except GLib.Error:
        return _drawn_pointer_icon(size)


def _drawn_pointer_icon(size: int) -> GdkPixbuf.Pixbuf:
    """The pointer's triangle drawn pixel by pixel: for a system whose pixbuf loaders cannot read the assets."""
    scale = (size - 4) / max(POINTER_WIDTH, POINTER_HEIGHT)
    outline = [(3 + x * scale, 2 + y * scale) for x, y in POINTER_OUTLINE]
    pixels = bytearray(size * size * 4)
    for x, y, width, _height in polygon_rows(outline, size, size):
        for column in range(x, x + width):
            offset = (y * size + column) * 4
            pixels[offset:offset + 4] = bytes((0xF0, 0x45, 0x2B, 0xFF))
    return GdkPixbuf.Pixbuf.new_from_bytes(GLib.Bytes.new(bytes(pixels)), GdkPixbuf.Colorspace.RGB, True, 8, size, size, size * 4)


class TrayIcon:
    """The Mac's menu bar menu: Agent mode, Open OpenClicky, Ask…, Paste last take, Your words…,
    Settings…, Replay welcome…, Quit."""

    def __init__(self, on_ask: Callable[[], None], on_settings: Callable[[], None], on_quit: Callable[[], None],
                 on_words: Callable[[], None] | None = None, on_paste_last: Callable[[], None] | None = None,
                 on_open: Callable[[], None] | None = None, on_replay_welcome: Callable[[], None] | None = None,
                 on_open_island: Callable[[], None] | None = None, docked: Callable[[], bool] | None = None,
                 set_docked: Callable[[bool], None] | None = None) -> None:
        self.menu = Gtk.Menu()
        self.agent_mode = Gtk.CheckMenuItem(label="Agent mode")
        self.agent_mode.set_active(lanes.agent_mode_is_on())
        self.agent_mode.connect("toggled", lambda item: preferences.set_values(**{lanes.AGENT_MODE: None if item.get_active() else False}))
        self.menu.append(self.agent_mode)
        self.dock = Gtk.CheckMenuItem(label="Dock the pointer")
        if docked is not None and set_docked is not None:
            self.dock.set_active(docked())
            self.dock.connect("toggled", lambda item: set_docked(item.get_active()) if item.get_active() != docked() else None)
            self.menu.append(self.dock)
        self.menu.append(Gtk.SeparatorMenuItem())
        items = ([("Open OpenClicky", on_open)] if on_open else []) + ([("Open the island", on_open_island)] if on_open_island else [])
        items += [("Ask…", on_ask)]
        items += ([("Paste last take", on_paste_last)] if on_paste_last else []) + ([("Your words…", on_words)] if on_words else [])
        items += [("Settings…", on_settings)] + ([("Replay welcome…", on_replay_welcome)] if on_replay_welcome else [])
        items += [(None, None), ("Quit", on_quit)]
        for label, action in items:
            item = Gtk.SeparatorMenuItem() if label is None else Gtk.MenuItem(label=label)
            if action is not None:
                item.connect("activate", lambda _item, action=action: action())
            self.menu.append(item)
        # Agent mode can change in Settings too: read again each time the menu opens.
        self.menu.connect("show", lambda _menu: (self.agent_mode.set_active(lanes.agent_mode_is_on()),
                                                 self.dock.set_active(docked()) if docked is not None else None))
        self.menu.show_all()
        # Gtk.StatusIcon is the X11 system tray protocol: deprecated in GTK, still what Xfce, KDE,
        # MATE and Cinnamon trays show. Where there is no tray, the shortcuts still work.
        self.icon = Gtk.StatusIcon.new_from_pixbuf(pointer_icon())
        self.icon.set_tooltip_text("OpenClicky")
        self.icon.connect("activate", lambda _icon: on_ask())
        self.icon.connect("popup-menu", lambda icon, button, time: self.menu.popup(None, None, Gtk.StatusIcon.position_menu, icon, button, time))
