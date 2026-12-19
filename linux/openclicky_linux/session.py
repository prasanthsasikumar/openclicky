"""X11 or Wayland: which way each part reaches the desktop.

| | X11 | Wayland |
|---|---|---|
| the keys and clicks | RECORD (`x11.DictationKeyListener`) | the input devices (`evdev.InputDeviceListener`) |
| the paste keystroke | XTEST ctrl+v | the virtual keyboard's shift+insert (`uinput.py`) |
| the window in front | `_NET_ACTIVE_WINDOW` | not told: `UNTOLD_WINDOW` |
| the screenshot | the X root window | the desktop's (`portal.py`) |
| the pointer | follows the mouse | rests at the top centre, flies out to answer |
| the windows (pointer, orb, ask box, Settings) | X11 | X11 too, through XWayland: only X11 lets a window place itself |

Wayland needs the one-time permission (`inputaccess.py`) for the first two rows.
"""

from __future__ import annotations

import os

from .controller import FocusedWindow

# Wayland never tells another app which window is in front: every take sees this same "window", so
# the words are pasted wherever the keyboard focus is when they are ready (where the person is typing).
UNTOLD_WINDOW = FocusedWindow(window_id=-1, app_class=None, is_terminal=False)


def is_wayland_session(environment: dict[str, str] | None = None) -> bool:
    environment = os.environ if environment is None else environment
    return environment.get("XDG_SESSION_TYPE") == "wayland" or (
        bool(environment.get("WAYLAND_DISPLAY")) and not environment.get("XDG_SESSION_TYPE") == "x11")


def has_xwayland(environment: dict[str, str] | None = None) -> bool:
    environment = os.environ if environment is None else environment
    return bool(environment.get("DISPLAY"))


def use_x11_windows(environment: dict[str, str] | None = None) -> None:
    """GTK draws through X11 (XWayland on Wayland): set before GTK is first imported."""
    environment = os.environ if environment is None else environment
    environment["GDK_BACKEND"] = "x11"


APP_ID = "openclicky"


def unit_names_the_app(unit: str, app_id: str = APP_ID) -> bool:
    """Whether a systemd unit name already says which app runs in it, the way desktops name the ones
    they launch: `app[-<launcher>]-<id>-<random>.scope`, `app[-<launcher>]-<id>[@<random>].service`."""
    import re

    return re.fullmatch(rf"app-(?:[A-Za-z0-9]+-)?{re.escape(app_id)}(?:-[A-Za-z0-9]*\.scope|(?:@[^.]*)?\.service)", unit) is not None


def claim_app_identity(app_id: str = APP_ID) -> bool:
    """The desktop's portals remember what was allowed (seeing the screen) per app, and tell apps
    apart by the systemd unit they run in. Started from the applications menu OpenClicky is in
    `app-…-openclicky-….scope`; started at login, from a terminal or by the installer it is not, and
    the desktop would ask "share your screen?" again each time it was started another way. So it
    moves itself into a scope of that name. False when there is no systemd user session to ask."""
    try:
        with open("/proc/self/cgroup", encoding="utf-8") as cgroup:
            unit = cgroup.read().strip().rsplit("/", 1)[-1]
    except OSError:
        return False
    if unit_names_the_app(unit, app_id):
        return True
    try:
        import gi

        gi.require_version("Gio", "2.0")
        from gi.repository import Gio, GLib

        bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        properties = [("PIDs", GLib.Variant("au", [os.getpid()])), ("Description", GLib.Variant("s", "OpenClicky")),
                      ("CollectMode", GLib.Variant("s", "inactive-or-failed"))]
        bus.call_sync("org.freedesktop.systemd1", "/org/freedesktop/systemd1", "org.freedesktop.systemd1.Manager", "StartTransientUnit",
                      GLib.Variant("(ssa(sv)a(sa(sv)))", (f"app-{app_id}-{os.getpid()}.scope", "fail", properties, [])),
                      None, Gio.DBusCallFlags.NONE, 3000, None)
    except Exception:  # noqa: BLE001 - no systemd, no session bus: the portal then asks again, nothing worse
        return False
    return True


# Every OpenClicky window's WM_CLASS, and the launcher's StartupWMClass: the desktop then shows them
# as OpenClicky, with its icon, instead of an unnamed "Openclicky-linux".
WINDOW_CLASS = "OpenClicky"


def name_the_app() -> None:
    """Before the first window: its name and window class."""
    import gi

    gi.require_version("Gdk", "3.0")
    from gi.repository import Gdk, GLib

    GLib.set_prgname("openclicky")
    GLib.set_application_name("OpenClicky")
    Gdk.set_program_class(WINDOW_CLASS)
