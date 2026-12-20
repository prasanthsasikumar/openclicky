"""Your words and How it writes, drawn as the Mac draws them (`WordsPageView.swift`,
`WritingPageView.swift`) inside the Settings window.

- **Your words**: the dictation key and the engine on a card; Try it here (a box to dictate into,
  its word count, Copy and Clear); This week (the words, the takes, a bar a day, today's bar in the
  accent); Your takes (type to filter, Return asks a model across them; filter by app and by kind);
  then every take, a group a day, newest first. A take's menu copies, retries or deletes it.
- **How it writes**: the dictionary (terms written as you expect), snippets (a trigger said on its
  own becomes the saved text) and the styles (how each kind of app is written, opened in place).

The data and its files are `WordsWindow`'s (`words_window.py`); this module only draws them.
"""

from __future__ import annotations

import dataclasses
from datetime import datetime
from typing import TYPE_CHECKING, Callable

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, Gio, Gtk, Pango  # noqa: E402

from . import settings_look as look  # noqa: E402
from .config import load_settings  # noqa: E402
from .space import save_styles  # noqa: E402

if TYPE_CHECKING:
    from .words_window import WordsWindow

KINDS = (("all", "Every kind of take"), ("dictate", "Dictated"), ("edit", "Hey Clicky edits"), ("clipboard", "Copied"),
         ("failed", "Couldn't finish"))
ALL_APPS = "__all__"
# The seeded styles' one-line tags, as the Mac writes them.
STYLE_TAGS = {"developer": "Terse, and your code stays code", "work-messaging": "Clear, quick, and work-ready",
              "personal-messaging": "Lowercase, shorthand, zero fuss", "email": "Composed, complete sentences",
              "other": "Clean sentences, your voice kept"}
KEY_NAMES = {"Control_L": "Left Ctrl", "Control_R": "Right Ctrl", "Alt_L": "Left Alt", "Alt_R": "Right Alt",
             "Super_R": "Right Super", "Menu": "Menu"}


def clock(timestamp: float) -> str:
    """"6:28 PM", as the Mac's list shows a take's time."""
    moment = datetime.fromtimestamp(timestamp)
    return f"{moment.strftime('%I').lstrip('0') or '12'}:{moment.strftime('%M')} {moment.strftime('%p')}"


def day_title(timestamp: float, now: datetime | None = None) -> str:
    """"Today", "Yesterday", else "Friday, 18 Dec"."""
    now = now or datetime.now()
    moment = datetime.fromtimestamp(timestamp)
    days = (now.date() - moment.date()).days
    if days == 0:
        return "Today"
    if days == 1:
        return "Yesterday"
    return f"{moment.strftime('%A')}, {moment.day} {moment.strftime('%b')}"


def app_names(apps: tuple[str, ...], limit: int = 3) -> str:
    """A style's apps as people know them: "Terminal, Code, Zed +5" (Linux window classes first)."""
    names: list[str] = []
    # This computer's window classes first; the Mac's bundle ids (com.apple.Mail) only when there are none.
    linux = [app for app in apps if "." not in app or app.count(".") == 1 and app.split(".")[0] in ("dev", "org")]
    for app in linux or apps:
        name = app.split(".")[-1] if "." in app else app
        name = name.replace("-", " ").replace("jetbrains ", "").strip()
        name = name[:1].upper() + name[1:]
        if name and name.lower().replace(" ", "") not in {known.lower().replace(" ", "") for known in names}:
            names.append(name)
    shown = ", ".join(names[:limit])
    return shown + (f" +{len(names) - limit}" if len(names) > limit else "")


def _app_icon(app_class: str | None, pixels: int = 16) -> Gtk.Widget:
    """The take's app as a small icon from the desktop's theme, or a plain grey tile."""
    if app_class:
        theme = Gtk.IconTheme.get_default()
        for name in (app_class, app_class.lower(), app_class.lower().split(".")[-1]):
            if theme.has_icon(name):
                image = Gtk.Image.new_from_icon_name(name, Gtk.IconSize.MENU)
                image.set_pixel_size(pixels)
                return image
        info = next((app for app in Gio.AppInfo.get_all() if app.get_id() and app_class.lower() in app.get_id().lower()), None)
        if info is not None and info.get_icon() is not None:
            image = Gtk.Image.new_from_gicon(info.get_icon(), Gtk.IconSize.MENU)
            image.set_pixel_size(pixels)
            return image
    box = Gtk.Box()
    look.add_class(box, "take-icon")
    box.set_valign(Gtk.Align.CENTER)
    return box


class MacWordsPages:
    def __init__(self, words: "WordsWindow") -> None:
        self.words = words
        # Set by the app: opens Settings at a page ("dictation").
        self.open_page: Callable[[str], None] = lambda _page: None
        self.words_page = self._scroller(self._build_words())
        self.writing_page = self._scroller(self._build_writing())
        self._open_styles: set[str] = set()

    @staticmethod
    def _scroller(page: Gtk.Box) -> Gtk.ScrolledWindow:
        scroller = Gtk.ScrolledWindow()
        scroller.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        scroller.add(page)
        return scroller

    # MARK: Your words

    def _build_words(self) -> Gtk.Box:
        page = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        look.add_class(page, "page")
        card = look.Card()
        self.key_caps = Gtk.Box()
        self.key_row = look.Row("Hold Left Ctrl in any app, speak, let go.",
                                "Words are tidied for the app in front and pasted at the cursor. Tap to start, tap to finish; Esc discards.",
                                self.key_caps)
        card.add(self.key_row.box)
        self.engine_dot = look.status_dot("")
        self.engine_dot.words.destroy()
        self.engine_row = look.Row("", "", look.button("Change Engine…", on_click=lambda: self.open_page("dictation")),
                                   leading=self.engine_dot)
        self.engine_row.title_label.set_valign(Gtk.Align.CENTER)
        card.add(self.engine_row.box)
        page.pack_start(card.box, False, False, 0)

        page.pack_start(look.group_title("Try it here"), False, False, 0)
        card = look.Card()
        text = self.words.try_it_here
        parent = text.get_parent()
        if parent is not None:
            parent.remove(text)
        text.set_size_request(-1, 66)
        text.set_left_margin(2)
        text.set_top_margin(8)
        overlay = Gtk.Overlay()
        overlay.add(text)
        self.try_placeholder = look.label("With this window in front, your words land here.", "tertiary")
        self.try_placeholder.set_valign(Gtk.Align.START)
        self.try_placeholder.set_margin_top(8)
        self.try_placeholder.set_margin_start(2)
        overlay.add_overlay(self.try_placeholder)
        overlay.set_overlay_pass_through(self.try_placeholder, True)
        card.box.pack_start(overlay, False, False, 0)
        foot = Gtk.Box(spacing=8)
        self.try_count = look.label("0 words", "row-detail", "secondary")
        foot.pack_start(self.try_count, True, True, 0)
        self.try_copy = look.button("Copy", small=True, on_click=self._copy_try)
        self.try_clear = look.button("Clear", small=True, on_click=lambda: text.get_buffer().set_text(""))
        foot.pack_end(self.try_clear, False, False, 0)
        foot.pack_end(self.try_copy, False, False, 0)
        card.add(foot)
        text.get_buffer().connect("changed", lambda _buffer: self._show_try())
        self._show_try()
        page.pack_start(card.box, False, False, 0)

        page.pack_start(look.group_title("This week"), False, False, 0)
        card = look.Card()
        week = Gtk.Box(spacing=12)
        numbers = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        self.week_words = look.label("0", "big-number")
        self.week_takes = look.label("words in 0 takes", "row-detail", "secondary")
        numbers.pack_start(self.week_words, False, False, 0)
        numbers.pack_start(self.week_takes, False, False, 0)
        week.pack_start(numbers, True, True, 0)
        self.bars = Gtk.DrawingArea()
        self.bars.set_size_request(132, 52)
        self.bars.set_valign(Gtk.Align.END)
        self.bars.connect("draw", self._draw_bars)
        week.pack_end(self.bars, False, False, 0)
        card.add(week)
        self.today_row = look.Row("Today", None, look.label("", "secondary"))
        self.all_time_row = look.Row("All time", None, look.label("", "secondary"))
        card.add(self.today_row.box)
        card.add(self.all_time_row.box)
        page.pack_start(card.box, False, False, 0)

        page.pack_start(look.group_title("Your takes"), False, False, 0)
        card = look.Card()
        ask = Gtk.Box(spacing=8)
        self.query = look.entry("What did I say about…?", width=30)
        self.query.connect("changed", lambda _entry: self.show_takes())
        self.query.connect("activate", lambda _entry: self._ask())
        self.ask_button = look.button("Ask", on_click=self._ask)
        ask.pack_start(self.query, True, True, 0)
        ask.pack_start(self.ask_button, False, False, 0)
        card.add(ask)
        self.app_filter = look.popup(((ALL_APPS, "All apps"),))
        self.app_filter.set_active_id(ALL_APPS)
        self.app_filter.connect("changed", lambda _combo: self.show_takes())
        card.add(look.Row("App", None, self.app_filter).box)
        self.kind_filter = look.popup(KINDS)
        self.kind_filter.set_active_id("all")
        self.kind_filter.connect("changed", lambda _combo: self.show_takes())
        card.add(look.Row("Kind", None, self.kind_filter).box)
        page.pack_start(card.box, False, False, 0)
        self.answer = look.group_footer("Type to filter your takes; press Return to ask a model across them.")
        self.answer.set_selectable(True)
        page.pack_start(self.answer, False, False, 0)
        self.status = look.group_footer("")
        self.status.set_no_show_all(True)
        self.status.connect("notify::label", lambda label, _p: label.set_visible(bool(label.get_text())))
        page.pack_start(self.status, False, False, 0)
        self.days_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        page.pack_start(self.days_box, False, False, 0)
        return page

    def _show_try(self) -> None:
        buffer = self.words.try_it_here.get_buffer()
        written = buffer.get_text(buffer.get_start_iter(), buffer.get_end_iter(), False)
        count = len(written.split())
        self.try_count.set_text(f"{count} word{'' if count == 1 else 's'}")
        self.try_placeholder.set_visible(not written)
        self.try_copy.set_sensitive(bool(written))
        self.try_clear.set_sensitive(bool(written))

    def _copy_try(self) -> None:
        buffer = self.words.try_it_here.get_buffer()
        Gtk.Clipboard.get(Gdk.SELECTION_CLIPBOARD).set_text(buffer.get_text(buffer.get_start_iter(), buffer.get_end_iter(), False), -1)

    def _draw_bars(self, area, context) -> bool:
        days = self.words._days
        if not days:
            return False
        width, height = area.get_allocated_width(), area.get_allocated_height()
        most = max(count for _day, count in days) or 1
        slot = width / len(days)
        colour = area.get_style_context().get_color(Gtk.StateFlags.NORMAL)
        dark = colour.red > 0.5
        for index, (letter, count) in enumerate(days):
            bar_height = max(3.0, (height - 16) * count / most)
            today = index == len(days) - 1
            if today:
                context.set_source_rgba(0.71, 0.33, 0.19, 1)
            else:
                context.set_source_rgba(1, 1, 1, 0.22) if dark else context.set_source_rgba(0, 0, 0, 0.14)
            x = index * slot + slot * 0.18
            context.rectangle(x, height - 14 - bar_height, slot * 0.64, bar_height)
            context.fill()
            context.set_source_rgba(colour.red, colour.green, colour.blue, 0.55)
            context.set_font_size(9)
            context.move_to(index * slot + slot * 0.5 - 3, height - 2)
            context.show_text(letter)
        return False

    def show_header(self) -> None:
        from . import offline

        settings = load_settings()
        key = KEY_NAMES.get(settings.dictation_key, settings.dictation_key)
        self.key_row.title_label.set_text(f"Hold {key} in any app, speak, let go.")
        for child in self.key_caps.get_children():
            self.key_caps.remove(child)
        self.key_caps.pack_start(look.keycaps((key,), "hold"), False, False, 0)
        self.key_caps.show_all()
        engine = settings.dictation_engine or "auto"
        ready = offline.is_ready()
        names = {"auto": "Automatic", "offline": "Parakeet, on this computer", "openai": "OpenAI, with your key",
                 "account": "OpenAI, via OpenClicky", "assemblyai": "AssemblyAI, via OpenClicky", "sarvam": "Sarvam, with your key"}
        title = names.get(engine, engine)
        good = True
        if engine in ("auto", "offline") and ready:
            title, line = "Parakeet, on this computer", "Downloaded. Your words never leave this computer."
        elif engine == "offline":
            good, line = False, f"Needs its {offline.PARAKEET.size_bytes // 1_000_000} MB download."
        elif engine == "auto":
            line = "Takes go to your OpenAI key or your OpenClicky account until Parakeet is downloaded."
        else:
            line = "Audio goes to the provider you chose."
        self.engine_row.title_label.set_text(title)
        self.engine_row.set_detail(line)
        look.set_class(self.engine_row.detail_label, "danger-text", not good)
        look.set_class(self.engine_dot.dot, "bad", not good)

    def show_takes(self) -> None:
        store = self.words.take_store
        for child in self.days_box.get_children():
            self.days_box.remove(child)
        if store is None:
            self.status.set_text("The history could not be opened, so takes are not kept.")
            return
        stats = store.stats()
        self.week_words.set_text(f"{stats.words_this_week:,}")
        self.week_takes.set_text(f"words in {stats.takes_this_week} take{'' if stats.takes_this_week == 1 else 's'}")
        self.today_row.trailing.get_children()[0].set_text(f"{stats.words_today} words · {stats.takes_today} takes")
        self.all_time_row.trailing.get_children()[0].set_text(f"{stats.all_time_takes} takes")
        self.bars.queue_draw()
        from .words_window import HISTORY_LIMIT, row_text, shown_by_filter

        query = self.query.get_text().strip() or None
        takes = store.recent(limit=HISTORY_LIMIT, query=query)
        # The app menu: every app in the history.
        chosen_app = self.app_filter.get_active_id() or ALL_APPS
        apps = sorted({take.app_name for take in store.recent(limit=2000) if take.app_name})
        known = [row[0] for row in self.app_filter.get_model()]
        for app in apps:
            if app not in known:
                self.app_filter.append(app, app)
        kind = self.kind_filter.get_active_id() or "all"
        shown = [take for take in takes if shown_by_filter(take, kind) and (chosen_app == ALL_APPS or take.app_name == chosen_app)]
        groups: dict[str, list] = {}
        for take in shown:
            groups.setdefault(day_title(take.created_at), []).append(take)
        for title, day in groups.items():
            heading = Gtk.Box()
            heading.pack_start(look.group_title(title), True, True, 0)
            count = look.label(f"{len(day)} take{'' if len(day) == 1 else 's'}", "row-detail", "secondary")
            count.set_valign(Gtk.Align.END)
            count.set_margin_bottom(8)
            count.set_margin_end(10)
            heading.pack_end(count, False, False, 0)
            self.days_box.pack_start(heading, False, False, 0)
            card = look.Card()
            for take in day:
                card.add(self._take_row(take, row_text(take)))
            self.days_box.pack_start(card.box, False, False, 0)
        if not shown:
            self.days_box.pack_start(look.group_footer("No takes yet. Hold your dictation key anywhere and speak." if not query
                                                       else f"No take says “{query}”."), False, False, 0)
        self.days_box.show_all()

    def _take_row(self, take, text: str) -> Gtk.Widget:
        button = Gtk.Button()
        look.add_class(button, "row-button")
        line = Gtk.Box(spacing=10)
        line.pack_start(_app_icon(take.app_bundle_id or take.app_name), False, False, 0)
        words = look.label(text.replace("\n", " "), "row-title", "danger-text" if take.status == "failed" else "")
        words.set_ellipsize(Pango.EllipsizeMode.END)
        line.pack_start(words, True, True, 0)
        line.pack_end(look.label(clock(take.created_at), "row-detail", "secondary"), False, False, 0)
        button.add(line)
        button.set_tooltip_text(text if len(text) > 70 else None)
        button.connect("clicked", lambda widget: self._take_menu(widget, take, text))
        return button

    def _take_menu(self, widget: Gtk.Widget, take, text: str) -> None:
        menu = Gtk.Menu()
        for title, action in (("Copy", lambda: self._copy(text)), ("Edit…", lambda: self._edit(take, text)),
                              ("Retry", lambda: self._retry(take)) if take.status == "failed" else (None, None),
                              ("Delete", lambda: self._delete(take))):
            if title is None:
                continue
            item = Gtk.MenuItem(label=title)
            item.connect("activate", lambda _item, action=action: action())
            menu.append(item)
        menu.show_all()
        menu.attach_to_widget(widget, None)
        menu.popup_at_widget(widget, Gdk.Gravity.SOUTH_EAST, Gdk.Gravity.NORTH_EAST, None)

    def _copy(self, text: str) -> None:
        Gtk.Clipboard.get(Gdk.SELECTION_CLIPBOARD).set_text(text, -1)
        self.status.set_text("Copied.")

    def _edit(self, take, text: str) -> None:
        dialog = Gtk.Dialog(title="Edit take", transient_for=self.words_page.get_toplevel(), modal=True)
        dialog.add_buttons("Cancel", Gtk.ResponseType.CANCEL, "Save", Gtk.ResponseType.OK)
        view = Gtk.TextView()
        view.set_wrap_mode(Gtk.WrapMode.WORD_CHAR)
        view.get_buffer().set_text(text)
        view.set_size_request(420, 120)
        dialog.get_content_area().pack_start(view, True, True, 8)
        dialog.show_all()
        answer = dialog.run()
        buffer = view.get_buffer()
        new_text = buffer.get_text(buffer.get_start_iter(), buffer.get_end_iter(), False).strip()
        dialog.destroy()
        if answer == Gtk.ResponseType.OK and new_text and take.status == "complete" and self.words.take_store is not None:
            self.words.take_store.revise(take.id, new_text, editor="history")
            self.words.show_history()

    def _retry(self, take) -> None:
        if self.words.retry is None or not self.words.take_audio.has_audio(take.id):
            self.status.set_text("Its recording wasn’t kept, so it can’t be retried.")
            return
        self.status.set_text("Retrying…")

        def done(problem: str | None) -> None:
            self.status.set_text(problem or "Retried. Copied: press Ctrl+V.")
            self.words.show_history()
        self.words.retry(take.id, done)

    def _delete(self, take) -> None:
        if self.words.take_store is None:
            return
        self.words.take_store.delete(take.id)
        self.words.take_audio.discard(take.id)
        self.status.set_text("Deleted.")
        self.words.show_history()

    def _ask(self) -> None:
        question = self.query.get_text().strip()
        if not question:
            return
        self.words.question.set_text(question)
        self.answer.set_text("Asking…")
        self.words.answer.connect("notify::label", lambda answer, _p: self.answer.set_text(answer.get_text()))
        self.words._ask()

    # MARK: How it writes

    def _build_writing(self) -> Gtk.Box:
        page = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        look.add_class(page, "page")
        self.dictionary_title = Gtk.Box()
        page.pack_start(self.dictionary_title, False, False, 0)
        self.dictionary_card = look.Card()
        page.pack_start(self.dictionary_card.box, False, False, 0)
        page.pack_start(look.group_footer("Names and terms written exactly as you expect. You say “shivon”, OpenClicky writes Siobhán. "
                                          "The written form is always matched too, in any casing."), False, False, 0)
        self.snippets_title = Gtk.Box()
        page.pack_start(self.snippets_title, False, False, 0)
        self.snippets_card = look.Card()
        page.pack_start(self.snippets_card.box, False, False, 0)
        page.pack_start(look.group_footer("Say the trigger on its own and the saved text is written instead: a sign-off, an address, "
                                          "anything you type a hundred times. A snippet expands only on its exact trigger; a dictionary "
                                          "term is replaced inside a longer sentence."), False, False, 0)
        self.styles_title = Gtk.Box()
        page.pack_start(self.styles_title, False, False, 0)
        self.styles_card = look.Card()
        page.pack_start(self.styles_card.box, False, False, 0)
        page.pack_start(look.group_footer("How you sound, app by app. Each app is written in one style, and the model reads that style’s "
                                          "rules when it cleans up. New apps start in “other apps”."), False, False, 0)
        return page

    @staticmethod
    def _title(holder: Gtk.Box, title: str, count: str) -> None:
        for child in holder.get_children():
            holder.remove(child)
        holder.pack_start(look.group_title(title, count), False, False, 0)
        holder.show_all()

    @staticmethod
    def _clear(card: "look.Card") -> None:
        for child in card.box.get_children():
            card.box.remove(child)

    def show_words(self) -> None:
        self._show_pairs(self.dictionary_card, self.dictionary_title, "Dictionary", "term", self.words.dictionary_editor,
                         "Add a Term…", "Teach OpenClicky its first term.", ("You say", "It writes"))
        self._show_pairs(self.snippets_card, self.snippets_title, "Snippets", "snippet", self.words.shortcuts_editor,
                         "Add a Snippet…", "Teach OpenClicky its first snippet.", ("Trigger", "It writes"))

    def _show_pairs(self, card, title_holder, title: str, noun: str, editor, add_label: str, empty: str, hints) -> None:
        pairs = editor.pairs()
        self._title(title_holder, title, f"{len(pairs)} {noun}{'' if len(pairs) == 1 else 's'}")
        self._clear(card)
        if not pairs:
            card.add(look.label(f"Nothing here yet. {empty}", "secondary"))
        for index, (key, value) in enumerate(pairs):
            remove = look.button("Remove", small=True, on_click=lambda index=index: self._remove_pair(editor, index))
            shown_value = value.replace("\n", " ⏎ ")
            row = look.Row(shown_value if noun == "term" else key, (f"You say {key}" if key else "") if noun == "term" else shown_value, remove)
            card.add(row.box)
        # Adding: a link-like row that opens a small form in place.
        adder = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        opener = Gtk.Button()
        look.add_class(opener, "oc-link-button")
        line = Gtk.Box(spacing=8)
        plus = look.label("+", "plus", xalign=0.5)
        plus.set_valign(Gtk.Align.CENTER)
        line.pack_start(plus, False, False, 0)
        line.pack_start(look.label(add_label), False, False, 0)
        opener.add(line)
        opener.set_halign(Gtk.Align.START)
        adder.pack_start(opener, False, False, 0)
        form = Gtk.Box(spacing=8)
        form.set_margin_top(6)
        key_entry = look.entry(hints[0], width=14)
        value_entry = look.entry(hints[1], width=18)
        add = look.button("Add", on_click=lambda: self._add_pair(editor, key_entry, value_entry))
        value_entry.connect("activate", lambda _entry: self._add_pair(editor, key_entry, value_entry))
        form.pack_start(key_entry, True, True, 0)
        form.pack_start(value_entry, True, True, 0)
        form.pack_start(add, False, False, 0)
        form.set_no_show_all(True)
        adder.pack_start(form, False, False, 0)
        opener.connect("clicked", lambda _button: (form.set_no_show_all(False), form.show_all(), key_entry.grab_focus()))
        card.add(adder)
        card.box.show_all()

    def _add_pair(self, editor, key_entry: Gtk.Entry, value_entry: Gtk.Entry) -> None:
        editor.key_entry.set_text(key_entry.get_text())
        editor.value_entry.set_text(value_entry.get_text())
        editor.add()

    def _remove_pair(self, editor, index: int) -> None:
        rows = editor.rows
        if index < len(rows):
            rows.remove(rows.get_iter(Gtk.TreePath(index)))
            editor.on_changed()

    def show_styles(self) -> None:
        styles = self.words.styles_editor.styles
        self._title(self.styles_title, "Styles", f"{len(styles)} style{'' if len(styles) == 1 else 's'}")
        self._clear(self.styles_card)
        clean_up = load_settings().polish_with_model
        self.styles_card.add(look.Row(f"AI clean-up is {'on' if clean_up else 'off'}",
                                      "Each style’s rules are read while clean-up is on." if clean_up else
                                      "Styles’ rules are read only while clean-up is on.",
                                      look.button("Language and Clean-up…", on_click=lambda: self.open_page("dictation"))).box)
        for index, style in enumerate(styles):
            self.styles_card.add(self._style_row(index, style))
        self.styles_card.box.show_all()

    def _style_row(self, index: int, style) -> Gtk.Widget:
        holder = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        opener = Gtk.Button()
        look.add_class(opener, "row-button")
        opened = style.id in self._open_styles
        arrow = Gtk.Image.new_from_icon_name("pan-down-symbolic" if opened else "oc-chevron-right-grey", Gtk.IconSize.MENU)
        arrow.set_pixel_size(10)
        name = style.name[:1].upper() + style.name[1:]
        row = look.Row(name, STYLE_TAGS.get(style.id, (style.rules.split(".")[0] if style.rules else "")), look.label(app_names(style.apps),
                       "row-detail", "secondary"), leading=arrow)
        opener.add(row.box)
        opener.connect("clicked", lambda _button: self._toggle_style(style.id))
        holder.pack_start(opener, False, False, 0)
        if opened:
            holder.pack_start(self._style_editor(index, style), False, False, 0)
        return holder

    def _toggle_style(self, style_id: str) -> None:
        self._open_styles ^= {style_id}
        self.show_styles()

    def _style_editor(self, index: int, style) -> Gtk.Widget:
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        box.set_margin_start(22)
        box.set_margin_bottom(10)
        box.pack_start(look.label("The rules the model reads", "row-detail", "secondary"), False, False, 0)
        rules = Gtk.TextView()
        rules.set_wrap_mode(Gtk.WrapMode.WORD)
        rules.get_buffer().set_text(style.rules)
        frame = Gtk.Frame()
        frame.add(rules)
        rules.set_size_request(-1, 70)
        box.pack_start(frame, False, False, 0)
        switches = {}
        for field, title in (("sentence_case", "Capital letters at the start of sentences"), ("remove_fillers", "Leave out “um” and “uh”"),
                             ("polish_with_model", "Let the AI clean-up rewrite takes in this style")):
            control = look.switch()
            control.set_active(getattr(style, field))
            switches[field] = control
            line = Gtk.Box(spacing=8)
            line.pack_start(look.label(title, "row-detail"), True, True, 0)
            line.pack_end(control, False, False, 0)
            box.pack_start(line, False, False, 0)
        apps = look.entry("window classes, separated by commas (slack, code, firefox)", width=40)
        apps.set_text(", ".join(style.apps))
        box.pack_start(look.label("Apps written in this style", "row-detail", "secondary"), False, False, 0)
        box.pack_start(apps, False, False, 0)
        status = look.label("", "row-detail", "secondary")

        def save() -> None:
            buffer = rules.get_buffer()
            styles = self.words.styles_editor.styles
            styles[index] = dataclasses.replace(
                style, rules=buffer.get_text(buffer.get_start_iter(), buffer.get_end_iter(), False).strip(),
                apps=tuple(dict.fromkeys(app.strip() for app in apps.get_text().split(",") if app.strip())),
                **{field: control.get_active() for field, control in switches.items()})
            try:
                save_styles(styles)
            except (OSError, ValueError) as failure:
                status.set_text(f"Not saved: {failure}")
                return
            status.set_text("Saved. The next take uses it.")
        line = Gtk.Box(spacing=8)
        line.pack_start(look.button("Save Style", on_click=save), False, False, 0)
        line.pack_start(status, False, False, 0)
        box.pack_start(line, False, False, 0)
        return box

    def refresh(self) -> None:
        self.show_header()
        self.show_takes()
        self.show_words()
        self.show_styles()
