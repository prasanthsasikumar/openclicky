"""The fast lane: the local actions OpenClicky performs itself instead of handing them to the agent,
the Mac's `MacActions.swift` in Linux's terms. Opening an app or making a folder is one answer with a
tool call (about two seconds) rather than a Codex run (about twelve).

Every action takes typed arguments, never a path and never a command: `location` is a closed set,
names that could reach outside it are refused, and only http(s) addresses open. A model can misname
a folder; it cannot widen what this can do. The sentences are the Mac's, with Linux's words.

| Mac | Linux |
|---|---|
| open_app (LaunchServices) | the desktop's applications (`.desktop` entries, by name, id or command) |
| open_url | the default browser (`Gio.AppInfo.launch_default_for_uri`) |
| create_folder, reveal_in_finder | the XDG folders; shown in the file manager (`org.freedesktop.FileManager1`) |
| set_volume (osascript) | `wpctl` (PipeWire) or `pactl` (PulseAudio) |
| media_control (media keys) | MPRIS over D-Bus, the player that is playing first |
| web_search | the site's search page in the default browser |
| open_folder, find_files | the file manager; a bounded walk of the home folder by file name |
| scroll, find_on_page, switch_tab | keys posted to the app in front (Page Up/Down, ctrl+F, ctrl+Tab, alt+1) |
| minimize_all, restore_windows | the desktop's own "hide all windows" key (super+D) |
| check_email, draft_email | the default mail app (`mailto:`), else Gmail in the browser; never sent |
| play_music | Spotify (the app, else its web player), the track looked up through the backend |

The newer ones are the Mac's "do things for me" set. What Linux cannot do the same way is said
plainly: a tab is switched by position (next, previous, first, last), not by name, and windows are
hidden all together (no "keep this one up").
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import time
import urllib.parse
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Callable

LOCATIONS = ("desktop", "downloads", "documents", "workspace", "home")
SPOKEN_LOCATIONS = {"desktop": "your Desktop", "downloads": "your Downloads folder", "documents": "your Documents folder",
                    "workspace": "your OpenClicky folder", "home": "your home folder"}
MEDIA_ACTIONS = ("playpause", "play", "pause", "next", "previous")
SEARCH_SITES = {
    "web": "https://www.google.com/search?q={}",
    "youtube": "https://www.youtube.com/results?search_query={}",
    "wikipedia": "https://en.wikipedia.org/w/index.php?search={}",
    "maps": "https://www.google.com/maps/search/{}",
    "amazon": "https://www.amazon.com/s?k={}",
}
SCROLL_DIRECTIONS = {"down": ("pagedown",), "up": ("pageup",), "top": ("ctrl", "home"), "bottom": ("ctrl", "end")}
TAB_KEYS = {"next": ("ctrl", "tab"), "previous": ("ctrl", "shift", "tab"), "first": ("alt", "1"), "last": ("alt", "9")}
EMAIL_APPS = ("default", "gmail")
MAXIMUM_QUERY_LENGTH = 200
MAXIMUM_RECIPIENT_LENGTH = 80
MAXIMUM_BODY_LENGTH = 2000

TOOLS_INSTRUCTION = ("When the user asks you to open an app, a website or a folder, search the web or their files, make a folder, "
                     "change the volume, control playback or play a song, scroll, find words on the page, switch tabs, hide or bring "
                     "back their windows, or open or draft an email, call the matching tool instead of describing the steps. "
                     "Nothing is ever sent for them. For anything else you can only explain and point.")


@dataclass(frozen=True)
class Outcome:
    sentence: str
    did_something: bool


def folder_name(raw: str) -> str | None:
    """A name the model gave, or None when it could reach outside its location (a separator, a
    hidden name, longer than a filename may be)."""
    name = (raw or "").strip()
    if not name or len(name) > 255 or "/" in name or "\0" in name or name.startswith("."):
        return None
    return name


def web_url(raw: str) -> str | None:
    """An http(s) address with a host, or None: `file:` reads the disk and other schemes launch
    whatever app claimed them, neither of which is "open this page"."""
    url = (raw or "").strip()
    parsed = urllib.parse.urlparse(url)
    if parsed.scheme.lower() not in ("http", "https") or not parsed.netloc:
        return None
    return url


def spoken_query(raw: str, limit: int = MAXIMUM_QUERY_LENGTH) -> str | None:
    """Words to search for or type, or None: nothing, too long, or carrying a control character
    (a new line typed into a search box runs it; a mishearing must never become a command)."""
    query = " ".join((raw or "").split()) if "\n" not in (raw or "") and "\r" not in (raw or "") else ""
    if not query or len(query) > limit or any(ord(character) < 32 or ord(character) == 127 for character in query):
        return None
    return query


def search_url(site: str, query: str) -> str:
    """The site's search page. Encoded by hand so `+` and `&` travel (a bare `+` reads as a space)."""
    return SEARCH_SITES[site].format(urllib.parse.quote(query, safe=""))


def gmail_compose_url(recipient: str, subject: str, body: str) -> str:
    quoted = {name: urllib.parse.quote(value, safe="") for name, value in (("to", recipient), ("su", subject), ("body", body))}
    return f"https://mail.google.com/mail/?view=cm&fs=1&to={quoted['to']}&su={quoted['su']}&body={quoted['body']}"


def mailto_url(recipient: str, subject: str, body: str) -> str:
    fields = "&".join(f"{name}={urllib.parse.quote(value, safe='')}" for name, value in (("subject", subject), ("body", body)) if value)
    return f"mailto:{urllib.parse.quote(recipient, safe='@.+-_')}" + (f"?{fields}" if fields else "")


def file_matches(words: list[str], names: list[str], limit: int = 5) -> list[int]:
    """Which file names hold every spoken word, best first: the name itself, a name starting with
    the words, a word of the name starting with them, then anywhere in it."""
    wanted = [word.lower() for word in words if word]
    if not wanted:
        return []
    phrase = " ".join(wanted)
    ranked = []
    for index, name in enumerate(names):
        lowered = name.lower()
        stem = lowered.rsplit(".", 1)[0] if "." in lowered[1:] else lowered
        if not all(word in lowered for word in wanted):
            continue
        spaced = stem.replace("-", " ").replace("_", " ")
        rank = 0 if spaced == phrase or stem == phrase else 1 if spaced.startswith(phrase) else 2 if any(
            part.startswith(wanted[0]) for part in spaced.split()) else 3
        ranked.append((rank, len(name), index))
    return [index for _rank, _length, index in sorted(ranked)[:limit]]


def tool_definitions() -> list[dict]:
    """The actions as Anthropic tools (the ask lane offers them where the agent lane does not run)."""
    location = {"type": "string", "enum": list(LOCATIONS), "description": "Which folder. Leave it out for OpenClicky's own workspace folder."}
    return [
        {"name": "open_app", "description": "Open or switch to an app by its name, e.g. 'Firefox'. Use this instead of the agent for simply opening an app.",
         "input_schema": {"type": "object", "properties": {"name": {"type": "string", "description": "The app's name as the user said it."}}, "required": ["name"]}},
        {"name": "open_url", "description": "Open a web page in the user's browser. http and https only.",
         "input_schema": {"type": "object", "properties": {"url": {"type": "string", "description": "The full https URL."}}, "required": ["url"]}},
        {"name": "create_folder", "description": "Make a new folder. Use this instead of the agent for a single folder.",
         "input_schema": {"type": "object", "properties": {"name": {"type": "string", "description": "The folder's name, without any slashes."},
                                                          "location": location}, "required": ["name"]}},
        {"name": "reveal_in_files", "description": "Show an existing file or folder in the file manager.",
         "input_schema": {"type": "object", "properties": {"name": {"type": "string", "description": "The file or folder's name."},
                                                          "location": location}, "required": ["name"]}},
        {"name": "set_volume", "description": "Set the computer's output volume.",
         "input_schema": {"type": "object", "properties": {"level": {"type": "integer", "description": "0 to 100."}}, "required": ["level"]}},
        {"name": "media_control", "description": "Play, pause, or skip whatever is playing.",
         "input_schema": {"type": "object", "properties": {"action": {"type": "string", "enum": list(MEDIA_ACTIONS)}}, "required": ["action"]}},
        {"name": "web_search", "description": "Search the web, or one site, and show the results page in the browser. Use it for 'search for…', 'look up…', 'find … on YouTube'.",
         "input_schema": {"type": "object", "properties": {
             "query": {"type": "string", "description": "The words to search for."},
             "site": {"type": "string", "enum": list(SEARCH_SITES), "description": "Where to search. Leave it out for the whole web."}},
             "required": ["query"]}},
        {"name": "open_folder", "description": "Open a folder in the file manager: a whole location ('open downloads'), or a folder inside it.",
         "input_schema": {"type": "object", "properties": {"location": location, "name": {"type": "string", "description": "A folder inside the location. Leave it out for the location itself."}}}},
        {"name": "find_files", "description": "Find files or folders in the user's home folder by name and show the best match in the file manager.",
         "input_schema": {"type": "object", "properties": {"name": {"type": "string", "description": "Words from the file's name."}}, "required": ["name"]}},
        {"name": "scroll", "description": "Scroll the window in front: a page down or up, or to the top or bottom.",
         "input_schema": {"type": "object", "properties": {
             "direction": {"type": "string", "enum": list(SCROLL_DIRECTIONS)},
             "pages": {"type": "integer", "description": "How many pages, 1 to 10. Leave it out for one."}}, "required": ["direction"]}},
        {"name": "find_on_page", "description": "Find words on the page or document in front (the app's own find bar).",
         "input_schema": {"type": "object", "properties": {"text": {"type": "string", "description": "The words to find."}}, "required": ["text"]}},
        {"name": "switch_tab", "description": "Switch the tab of the browser or app in front: the next, previous, first or last one. A tab cannot be picked by its name here.",
         "input_schema": {"type": "object", "properties": {"which": {"type": "string", "enum": list(TAB_KEYS)}}, "required": ["which"]}},
        {"name": "minimize_all", "description": "Hide every window to show the desktop.",
         "input_schema": {"type": "object", "properties": {}}},
        {"name": "restore_windows", "description": "Bring back the windows that minimize_all hid.",
         "input_schema": {"type": "object", "properties": {}}},
        {"name": "check_email", "description": "Open the user's inbox so they (and you, on the next look at the screen) can see what is new.",
         "input_schema": {"type": "object", "properties": {"app": {"type": "string", "enum": list(EMAIL_APPS), "description": "Leave it out unless the user named Gmail."}}}},
        {"name": "draft_email", "description": "Open a new email with the recipient, subject and body filled in. It is never sent: the user reads it and sends it themselves.",
         "input_schema": {"type": "object", "properties": {
             "to": {"type": "string", "description": "The recipient's email address. Leave it out when the user gave only a name."},
             "subject": {"type": "string"}, "body": {"type": "string"},
             "app": {"type": "string", "enum": list(EMAIL_APPS), "description": "Leave it out unless the user named Gmail."}}}},
        {"name": "play_music", "description": "Play a song, artist or album on Spotify.",
         "input_schema": {"type": "object", "properties": {"query": {"type": "string", "description": "The song, artist or album, as said."}}, "required": ["query"]}},
    ]


def openai_tool_definitions() -> list[dict]:
    """The same tools in OpenAI's chat completions shape (OpenAI and OpenRouter keys)."""
    return [{"type": "function", "function": {"name": tool["name"], "description": tool["description"], "parameters": tool["input_schema"]}}
            for tool in tool_definitions()]


TOOL_NAMES = frozenset(tool["name"] for tool in tool_definitions())


# What "hide every window" last did: the desktop's key is a toggle and says nothing back.
_windows_are_hidden = False


# MARK: the desktop's side, injected so the runner is tested without launching anything


@dataclass
class Desktop:
    home: Path
    workspace: Path
    special_folder: Callable[[str], Path | None]  # "desktop" | "downloads" | "documents" → the XDG folder
    find_application: Callable[[str], Any]  # a name → something `launch_application` takes, or None
    launch_application: Callable[[Any], None]
    application_name: Callable[[Any], str]
    open_url: Callable[[str], None]
    reveal: Callable[[Path], None]
    set_volume: Callable[[int], bool]
    media: Callable[[str], bool]
    # The "do things for me" set. Each defaults to "nothing happened", so a test hands in only what it drives.
    press_keys: Callable[[tuple[str, ...]], bool] = lambda _keys: False  # a shortcut to the app in front
    type_text: Callable[[str], bool] = lambda _text: False
    open_folder: Callable[[Path], None] = lambda _path: None
    search_files: Callable[[list[str]], list[Path]] = lambda _words: []
    open_mail: Callable[[str], bool] = lambda _mailto: False  # the default mail app with a mailto: address
    open_inbox: Callable[[], bool] = lambda: False  # the default mail app itself; False when there is none
    find_track: Callable[[str], tuple[str, str] | None] = lambda _query: None  # → (spotify:track:… , "Title by Artist")
    open_spotify: Callable[[str], bool] = lambda _uri: False  # the app; False when it is not installed
    pause_seconds: Callable[[float], None] = lambda _seconds: None


def folder_for(location: str, desktop: Desktop) -> Path:
    if location == "workspace":
        return desktop.workspace
    if location == "home":
        return desktop.home
    return desktop.special_folder(location) or desktop.home / location.capitalize()


def perform(tool_name: str, arguments: dict, desktop: Desktop) -> Outcome:
    """Runs one tool call the model made. The model controls every value: nothing here trusts them
    beyond the closed sets and the checks above."""
    def text(key: str) -> str:
        value = arguments.get(key)
        return value.strip() if isinstance(value, str) else ""

    def location() -> str | None:
        raw = text("location").lower()
        if not raw:
            # Unnamed: the workspace, the one place it is always fine to write.
            return "workspace"
        return raw if raw in LOCATIONS else None

    if tool_name == "open_app":
        name = folder_name(text("name"))
        if name is None:
            return Outcome("That app name has characters an app name can't have.", False)
        application = desktop.find_application(name)
        if application is None:
            return Outcome(f"I couldn't find an app called {name}.", False)
        desktop.launch_application(application)
        return Outcome(f"Opened {desktop.application_name(application)}.", True)
    if tool_name == "open_url":
        url = web_url(text("url"))
        if url is None:
            return Outcome("That doesn't look like a web address I can open.", False)
        desktop.open_url(url)
        return Outcome("Opened it in your browser.", True)
    if tool_name in ("create_folder", "reveal_in_files", "reveal_in_finder"):
        where = location()
        if where is None:
            return Outcome(f"I don't know where {text('location')} is.", False)
        name = folder_name(text("name"))
        if name is None:
            return Outcome("That name has characters a folder can't have.", False)
        target = folder_for(where, desktop) / name
        spoken = SPOKEN_LOCATIONS[where]
        if tool_name == "create_folder":
            if target.exists():
                return Outcome(f"{name} is already on {spoken}.", True)
            try:
                target.mkdir(parents=True)
            except PermissionError:
                return Outcome(f"I'm not allowed to write to {spoken}.", False)
            except OSError as failure:
                return Outcome(f"That didn't work: {failure.strerror or failure}.", False)
            return Outcome(f"Created {name} on {spoken}.", True)
        if not target.exists():
            return Outcome(f"I couldn't find {name} on {spoken}.", False)
        desktop.reveal(target)
        return Outcome(f"Showing {name} on {spoken}.", True)
    if tool_name == "set_volume":
        raw = arguments.get("level")
        try:
            level = int(raw.strip()) if isinstance(raw, str) else int(raw)
        except (TypeError, ValueError):
            return Outcome("That didn't work: the volume has to be a number from 0 to 100.", False)
        level = min(100, max(0, level))
        if not desktop.set_volume(level):
            return Outcome("That didn't work: no sound server answered (wpctl or pactl).", False)
        return Outcome(f"Volume set to {level} percent.", True)
    if tool_name == "media_control":
        action = text("action").lower()
        if action not in MEDIA_ACTIONS:
            return Outcome(f"That didn't work: I don't know how to {action}.", False)
        if not desktop.media(action):
            return Outcome("Nothing is playing that I can control.", False)
        return Outcome("Done.", True)
    if tool_name == "web_search":
        query = spoken_query(text("query"))
        site = text("site").lower() or "web"
        if query is None or site not in SEARCH_SITES:
            return Outcome("That didn't work: I need a few plain words to search for.", False)
        desktop.open_url(search_url(site, query))
        return Outcome(f"Here's what {'the web' if site == 'web' else site.capitalize()} has for {query}.", True)
    if tool_name == "open_folder":
        where = location()
        if where is None:
            return Outcome(f"I don't know where {text('location')} is.", False)
        target = folder_for(where, desktop)
        spoken = SPOKEN_LOCATIONS[where]
        if text("name"):
            name = folder_name(text("name"))
            if name is None:
                return Outcome("That name has characters a folder can't have.", False)
            # "open downloads" sometimes arrives as Downloads inside Downloads: the location itself was meant.
            if name.lower() != target.name.lower():
                target = target / name
                spoken = f"{name} on {spoken}"
        if not target.is_dir():
            return Outcome(f"I couldn't find {spoken}.", False)
        desktop.open_folder(target)
        return Outcome(f"Opened {spoken}.", True)
    if tool_name == "find_files":
        query = spoken_query(text("name"))
        words = [word.strip("\"'*?") for word in (query or "").split()]
        words = [word for word in words if word]
        if not words:
            return Outcome("That didn't work: I need part of the file's name.", False)
        found = desktop.search_files(words)
        if not found:
            return Outcome(f"I couldn't find a file named {' '.join(words)} in your home folder.", False)
        desktop.reveal(found[0])
        more = f" and {len(found) - 1} more" if len(found) > 1 else ""
        return Outcome(f"Found {found[0].name}{more}. It's selected in your files.", True)
    if tool_name == "scroll":
        direction = text("direction").lower()
        if direction not in SCROLL_DIRECTIONS:
            return Outcome(f"That didn't work: I can't scroll {direction or 'that way'}.", False)
        try:
            pages = min(10, max(1, int(arguments.get("pages") or 1)))
        except (TypeError, ValueError):
            pages = 1
        for _page in range(pages if direction in ("up", "down") else 1):
            if not desktop.press_keys(SCROLL_DIRECTIONS[direction]):
                return Outcome("That didn't work: I can't press keys for you on this desktop yet.", False)
            desktop.pause_seconds(0.12)
        return Outcome({"down": "Scrolled down.", "up": "Scrolled up.", "top": "At the top.", "bottom": "At the bottom."}[direction], True)
    if tool_name == "find_on_page":
        query = spoken_query(text("text"))
        if query is None:
            return Outcome("That didn't work: I need a few plain words to find.", False)
        if not desktop.press_keys(("ctrl", "f")):
            return Outcome("That didn't work: I can't press keys for you on this desktop yet.", False)
        # The find bar takes a moment to take the keyboard; typed sooner, the words land in the page.
        desktop.pause_seconds(0.45)
        if not desktop.type_text(query):
            return Outcome(f"The find bar is open; type {query} into it.", True)
        return Outcome(f"Looking for {query} on the page.", True)
    if tool_name == "switch_tab":
        which = text("which").lower()
        if which not in TAB_KEYS:
            return Outcome("I can go to the next, previous, first or last tab, but not to one by its name yet.", False)
        if not desktop.press_keys(TAB_KEYS[which]):
            return Outcome("That didn't work: I can't press keys for you on this desktop yet.", False)
        return Outcome(f"Switched to the {which} tab.", True)
    if tool_name in ("minimize_all", "restore_windows"):
        global _windows_are_hidden
        if tool_name == "restore_windows" and not _windows_are_hidden:
            return Outcome("I haven't hidden any windows, so there is nothing to bring back.", False)
        if tool_name == "minimize_all" and _windows_are_hidden:
            return Outcome("Your windows are already out of the way.", True)
        # The desktop's own "hide all normal windows", a toggle: the same key brings them back.
        if not desktop.press_keys(("super", "d")):
            return Outcome("That didn't work: I can't press keys for you on this desktop yet.", False)
        _windows_are_hidden = tool_name == "minimize_all"
        return Outcome("Everything is out of the way." if _windows_are_hidden else "Your windows are back.", True)
    if tool_name == "check_email":
        if text("app").lower() != "gmail" and desktop.open_inbox():
            return Outcome("Your mail is open.", True)
        desktop.open_url("https://mail.google.com/mail/u/0/#inbox")
        return Outcome("Your Gmail inbox is open.", True)
    if tool_name == "draft_email":
        recipient = text("to")
        if len(recipient) > MAXIMUM_RECIPIENT_LENGTH or any(character in recipient for character in "<>\n\r,;") or (
                recipient and ("@" not in recipient or " " in recipient)):
            recipient = ""  # a name or something odd: the person fills the recipient in
        subject = " ".join(text("subject").split())[:MAXIMUM_QUERY_LENGTH]
        body = text("body")[:MAXIMUM_BODY_LENGTH]
        if text("app").lower() != "gmail" and desktop.open_mail(mailto_url(recipient, subject, body)):
            where = "your mail app"
        else:
            desktop.open_url(gmail_compose_url(recipient, subject, body))
            where = "Gmail"
        closing = "It isn't sent until you send it." if recipient else "Add who it goes to; it isn't sent until you send it."
        return Outcome(f"The draft is open in {where}. {closing}", True)
    if tool_name == "play_music":
        query = spoken_query(text("query"))
        if query is None:
            return Outcome("That didn't work: I need the name of a song or an artist.", False)
        found = desktop.find_track(query)
        if found is not None and found[0].startswith("spotify:track:"):
            uri, title = found
            if desktop.open_spotify(uri):
                return Outcome(f"Playing {title}.", True)
            desktop.open_url("https://open.spotify.com/track/" + urllib.parse.quote(uri.rsplit(":", 1)[-1], safe=""))
            return Outcome(f"Spotify isn't installed, so I opened {title} in your browser.", True)
        if desktop.open_spotify("spotify:search:" + urllib.parse.quote(query, safe="")):
            return Outcome(f"I couldn't look that up, so I opened Spotify's search for {query}.", True)
        desktop.open_url("https://open.spotify.com/search/" + urllib.parse.quote(query, safe=""))
        return Outcome(f"I couldn't look that up, so I opened Spotify's search for {query} in your browser.", True)
    return Outcome("That needs your own key for now.", False)


# MARK: the live desktop


def _special_folder(location: str) -> Path | None:
    from gi.repository import GLib

    directory = {"desktop": GLib.UserDirectory.DIRECTORY_DESKTOP, "downloads": GLib.UserDirectory.DIRECTORY_DOWNLOAD,
                 "documents": GLib.UserDirectory.DIRECTORY_DOCUMENTS}.get(location)
    path = GLib.get_user_special_dir(directory) if directory is not None else None
    # Unset, XDG falls back to the home folder itself: never make "desktop" mean home.
    return Path(path) if path and Path(path) != Path.home() else None


def application_matches(query: str, applications: list[tuple[str, str, str]]) -> int | None:
    """Which of (display name, desktop id, command) best fits what was said: the name exactly, then
    the id or the command ("code" for VS Code), then a name that starts with it; None for none."""
    wanted = query.strip().lower().removesuffix(".desktop")
    if not wanted:
        return None
    for index, (name, _identifier, _command) in enumerate(applications):
        if name.lower() == wanted:
            return index
    for index, (_name, identifier, command) in enumerate(applications):
        identifier = identifier.lower().removesuffix(".desktop")
        if wanted in (identifier, identifier.rsplit(".", 1)[-1], Path(command.split(" ")[0] if command else "").name.lower()):
            return index
    for index, (name, _identifier, _command) in enumerate(applications):
        if name.lower().startswith(wanted) or wanted.replace(" ", "") == name.lower().replace(" ", ""):
            return index
    return None


def _find_application(name: str):
    from gi.repository import Gio

    applications = [application for application in Gio.AppInfo.get_all() if application.should_show()]
    index = application_matches(name, [(application.get_display_name() or "", application.get_id() or "",
                                        application.get_commandline() or "") for application in applications])
    return None if index is None else applications[index]


def _launch_application(application) -> None:
    application.launch([], None)


def _open_url(url: str) -> None:
    from gi.repository import Gio

    Gio.AppInfo.launch_default_for_uri(url, None)


def _reveal(path: Path) -> None:
    """Selected in the file manager (Files, Dolphin, Nemo, Thunar all answer FileManager1), else its folder opened."""
    from gi.repository import Gio, GLib

    try:
        bus = Gio.bus_get_sync(Gio.BusType.SESSION)
        bus.call_sync("org.freedesktop.FileManager1", "/org/freedesktop/FileManager1", "org.freedesktop.FileManager1", "ShowItems",
                      GLib.Variant("(ass)", ([path.as_uri()], "")), None, Gio.DBusCallFlags.NONE, 3000, None)
    except GLib.Error:
        Gio.AppInfo.launch_default_for_uri(path.parent.as_uri(), None)


def volume_command(level: int) -> list[str] | None:
    if shutil.which("wpctl"):
        return ["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", f"{level / 100:.2f}"]
    if shutil.which("pactl"):
        return ["pactl", "set-sink-volume", "@DEFAULT_SINK@", f"{level}%"]
    return None


def _set_volume(level: int) -> bool:
    command = volume_command(level)
    if command is None:
        return False
    try:
        return subprocess.run(command, capture_output=True, timeout=5).returncode == 0
    except (OSError, subprocess.SubprocessError):
        return False


def _media(action: str) -> bool:
    """MPRIS: the player that is playing (else the first one) is told to play/pause, skip or go back."""
    from gi.repository import Gio, GLib

    method = {"playpause": "PlayPause", "play": "Play", "pause": "Pause", "next": "Next", "previous": "Previous"}[action]
    try:
        bus = Gio.bus_get_sync(Gio.BusType.SESSION)
        names = bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "ListNames",
                              None, None, Gio.DBusCallFlags.NONE, 2000, None).unpack()[0]
        players = [name for name in names if name.startswith("org.mpris.MediaPlayer2.")]
        if not players:
            return False

        def is_playing(player: str) -> bool:
            try:
                status = bus.call_sync(player, "/org/mpris/MediaPlayer2", "org.freedesktop.DBus.Properties", "Get",
                                       GLib.Variant("(ss)", ("org.mpris.MediaPlayer2.Player", "PlaybackStatus")),
                                       None, Gio.DBusCallFlags.NONE, 1000, None).unpack()[0]
            except GLib.Error:
                return False
            return status == "Playing"
        player = next((player for player in players if is_playing(player)), players[0])
        bus.call_sync(player, "/org/mpris/MediaPlayer2", "org.mpris.MediaPlayer2.Player", method, None, None,
                      Gio.DBusCallFlags.NONE, 2000, None)
        return True
    except GLib.Error:
        return False


# MARK: keys, files, mail and music on the live desktop

# How keys reach the app in front, set by the app once it knows the session (XTEST on X11, the
# virtual keyboard on Wayland): `press(("ctrl", "f"))` and `type_text("words")`, each True when sent.
key_poster: Callable[[tuple[str, ...]], bool] | None = None
text_typer: Callable[[str], bool] | None = None

# The keys the actions press, by the name used above: the kernel's code (Wayland's virtual keyboard)
# and the X11 keysym's name (XTEST).
SHORTCUT_KEYS = {"ctrl": (29, "Control_L"), "shift": (42, "Shift_L"), "alt": (56, "Alt_L"), "super": (125, "Super_L"),
                 "tab": (15, "Tab"), "pageup": (104, "Prior"), "pagedown": (109, "Next"), "home": (102, "Home"),
                 "end": (107, "End"), "f": (33, "f"), "d": (32, "d"), "1": (2, "1"), "9": (10, "9")}


def virtual_keyboard_poster(virtual_keyboard) -> Callable[[tuple[str, ...]], bool]:
    def press(keys: tuple[str, ...]) -> bool:
        try:
            virtual_keyboard.press(tuple(SHORTCUT_KEYS[key][0] for key in keys))
        except (KeyError, OSError):
            return False
        return True
    return press


def xtest_poster(display_name: str | None) -> Callable[[tuple[str, ...]], bool]:
    """A connection of its own: the actions run off the main loop, and Xlib's is not shared across threads."""
    def press(keys: tuple[str, ...]) -> bool:
        from Xlib import XK, X
        from Xlib import display as xdisplay
        from Xlib.ext import xtest

        try:
            display = xdisplay.Display(display_name)
            try:
                if not display.has_extension("XTEST"):
                    return False
                keycodes = [display.keysym_to_keycode(XK.string_to_keysym(SHORTCUT_KEYS[key][1])) for key in keys]
                if not all(keycodes):
                    return False
                for keycode in keycodes:
                    xtest.fake_input(display, X.KeyPress, keycode)
                for keycode in reversed(keycodes):
                    xtest.fake_input(display, X.KeyRelease, keycode)
                display.sync()
                return True
            finally:
                display.close()
        except Exception:  # noqa: BLE001 - no display, no XTEST: the action says it could not press keys
            return False
    return press


FILE_SEARCH_SECONDS = 2.5
FILE_SEARCH_DEPTH = 6
SKIPPED_FOLDERS = frozenset({"node_modules", "__pycache__", "snap", "venv", "site-packages", "target", "build", "dist"})


def _open_folder(path: Path) -> None:
    from gi.repository import Gio

    Gio.AppInfo.launch_default_for_uri(path.as_uri(), None)


def search_home(words: list[str], home: Path, seconds: float = FILE_SEARCH_SECONDS, depth: int = FILE_SEARCH_DEPTH) -> list[Path]:
    """Files and folders under `home` whose name holds every word: nearest folders first, hidden
    ones and dependency folders skipped, stopped after `seconds` (a home folder can be huge)."""
    deadline = time.monotonic() + seconds
    wanted = [word.lower() for word in words]
    candidates: list[Path] = []
    level = [home]
    for _depth in range(depth):
        next_level: list[Path] = []
        for folder in level:
            if time.monotonic() > deadline:
                break
            try:
                with os.scandir(folder) as entries:
                    for entry in entries:
                        if entry.name.startswith("."):
                            continue
                        if all(word in entry.name.lower() for word in wanted):
                            candidates.append(Path(entry.path))
                        if entry.is_dir(follow_symlinks=False) and entry.name not in SKIPPED_FOLDERS:
                            next_level.append(Path(entry.path))
            except OSError:
                continue
        level = next_level
        if not level or time.monotonic() > deadline or len(candidates) >= 400:
            break
    return [candidates[index] for index in file_matches(wanted, [path.name for path in candidates])]


def _mail_handler():
    from gi.repository import Gio

    return Gio.AppInfo.get_default_for_uri_scheme("mailto")


def _open_mail(mailto: str) -> bool:
    """The default mail app, when it is a mail app: a browser registered for mailto: would open a
    blank page, and Gmail's own compose page is better than that."""
    handler = _mail_handler()
    if handler is None or any(word in (handler.get_id() or "").lower() for word in ("firefox", "chrom", "brave", "edge", "opera", "vivaldi", "epiphany")):
        return False
    try:
        return bool(handler.launch_uris([mailto], None))
    except Exception:  # noqa: BLE001 - GLib.Error and friends: Gmail is the fallback
        return False


def _open_inbox() -> bool:
    handler = _mail_handler()
    if handler is None or any(word in (handler.get_id() or "").lower() for word in ("firefox", "chrom", "brave", "edge", "opera", "vivaldi", "epiphany")):
        return False
    try:
        return bool(handler.launch([], None))
    except Exception:  # noqa: BLE001
        return False


def pick_track(query: str, tracks: list[dict]) -> tuple[str, str] | None:
    """The result sharing the most words (3+ letters) with what was said, else the first; only a
    `spotify:track:` address is ever played. The sentence names the pick, so a wrong one is heard."""
    wanted = {word for word in query.lower().split() if len(word) >= 3}
    best, best_score = None, -1
    for track in tracks:
        artists = track.get("artists") if isinstance(track.get("artists"), list) else [track.get("artist")]
        uri, name, artist = str(track.get("uri") or ""), str(track.get("name") or ""), str(next(iter(artists), None) or "")
        if not uri.startswith("spotify:track:") or not name:
            continue
        score = len(wanted & set(f"{name} {artist}".lower().split()))
        if score > best_score:
            best, best_score = (uri, f"{name} by {artist}" if artist else name), score
    return best


def _find_track(query: str, backend_url: str) -> tuple[str, str] | None:
    """The backend's public lookup: only the words go out, the catalogue comes back."""
    import urllib.request

    try:
        request = urllib.request.Request(f"{backend_url}/music/search?q={urllib.parse.quote(query, safe='')}",
                                         headers={"User-Agent": "openclicky-linux"})
        with urllib.request.urlopen(request, timeout=6) as response:
            data = json.loads(response.read())
    except (OSError, ValueError):
        return None
    tracks = data.get("tracks") if isinstance(data, dict) else data
    return pick_track(query, [track for track in tracks if isinstance(track, dict)] if isinstance(tracks, list) else [])


def _open_spotify(uri: str) -> bool:
    """The Spotify app (a package, a snap or a flatpak registers the spotify: scheme), told to open the address."""
    from gi.repository import Gio

    handler = Gio.AppInfo.get_default_for_uri_scheme("spotify")
    if handler is None:
        return False
    try:
        return bool(handler.launch_uris([uri], None))
    except Exception:  # noqa: BLE001
        return False


def live_desktop(workspace: Path) -> Desktop:
    return Desktop(home=Path.home(), workspace=workspace, special_folder=_special_folder, find_application=_find_application,
                   launch_application=_launch_application, application_name=lambda application: application.get_display_name(),
                   open_url=_open_url, reveal=_reveal, set_volume=_set_volume, media=_media,
                   press_keys=lambda keys: key_poster(keys) if key_poster is not None else False,
                   type_text=lambda text: text_typer(text) if text_typer is not None else False,
                   open_folder=_open_folder, search_files=lambda words: search_home(words, Path.home()),
                   open_mail=_open_mail, open_inbox=_open_inbox, find_track=lambda query: _find_track(query, _backend_url()),
                   open_spotify=_open_spotify, pause_seconds=time.sleep)


def _backend_url() -> str:
    from .config import load_settings

    return load_settings().backend_url
