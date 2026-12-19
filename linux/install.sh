#!/bin/sh
# OpenClicky for Linux in one command. It asks for your password once (to install), then OpenClicky
# starts and its setup opens: nothing else to type.
#
#   curl -fsSL https://raw.githubusercontent.com/prasanthsasikumar/openclicky/main/linux/install.sh | sh
#   sh install.sh                      from a clone of the repository (this folder): installs that copy
#   sh install.sh openclicky_…_all.deb   a downloaded package (or a .whl)
#
# Ubuntu, Debian, Mint, Pop!_OS: the .deb, with everything it needs and Wayland's keyboard rule in it.
#   Remove: sudo apt remove openclicky
# Fedora, Arch and the rest: a virtualenv in ~/.local/openclicky, the distribution's own packages for
# GTK and sound, and the same keyboard rule on Wayland.
#   Remove: openclicky-linux setup --remove; rm -rf ~/.local/openclicky ~/.local/bin/openclicky-linux \
#           ~/.local/share/applications/openclicky.desktop ~/.config/autostart/openclicky.desktop
#
# OPENCLICKY_NO_START=1 installs without starting it. OPENCLICKY_USE_VENV=1 takes the virtualenv
# route on a Debian-family system too.
set -eu

releases_url="https://api.github.com/repos/prasanthsasikumar/openclicky/releases?per_page=15"
venv="$HOME/.local/openclicky"
given=${1:-}

say() { printf '%s\n' "$*"; }
fail() { say "$*" >&2; exit 1; }

# Run from a clone when pyproject.toml sits beside this file (never when piped from curl).
clone=""
case "$0" in
    */*|install.sh)
        here=$(cd "$(dirname "$0")" 2>/dev/null && pwd || true)
        [ -n "$here" ] && [ -f "$here/pyproject.toml" ] && [ -d "$here/openclicky_linux" ] && clone=$here
        ;;
esac

as_root() {
    if [ "$(id -u)" = 0 ]; then "$@"
    elif command -v sudo >/dev/null 2>&1; then sudo "$@"
    else fail "This step needs root and sudo is not installed. Run it as root: $*"
    fi
}

download() {  # download <url> <file>
    if command -v curl >/dev/null 2>&1; then curl -fsSL "$1" -o "$2"
    elif command -v wget >/dev/null 2>&1; then wget -q "$1" -O "$2"
    else fail "Neither curl nor wget is installed."
    fi
}

# The newest release asset whose name matches a pattern: its URL, or nothing.
release_asset() {
    listing=$(mktemp)
    download "$releases_url" "$listing" 2>/dev/null || { rm -f "$listing"; return 0; }
    grep -o "\"browser_download_url\": *\"[^\"]*$1\"" "$listing" | head -1 | sed 's/.*"\(https[^"]*\)"/\1/'
    rm -f "$listing"
}

start() {
    if [ -n "${OPENCLICKY_NO_START:-}" ]; then
        say "Done. OpenClicky is in your applications menu; or start it with: openclicky-linux"
        exit 0
    fi
    if [ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
        say "Done. Open OpenClicky from your applications menu when you are at the desktop."
        exit 0
    fi
    say "Done. OpenClicky is starting: its setup opens now, and it is in your applications menu from here on."
    # Its own session, so closing this terminal does not close OpenClicky.
    if command -v setsid >/dev/null 2>&1; then
        setsid "$1" >/dev/null 2>&1 </dev/null &
    else
        nohup "$1" >/dev/null 2>&1 </dev/null &
    fi
    exit 0
}

# MARK: the package (Debian family)

install_deb() {  # install_deb <file>
    say "Installing OpenClicky (your password is asked once) …"
    # apt, not dpkg: it brings the dependencies. A copy apt can read whatever folder it came from.
    copy=$(mktemp -d)
    chmod 755 "$copy"
    cp "$1" "$copy/openclicky.deb"
    chmod 644 "$copy/openclicky.deb"
    as_root env DEBIAN_FRONTEND=noninteractive apt-get install --yes --reinstall "$copy/openclicky.deb"
    rm -rf "$copy"
    # An earlier virtualenv install would shadow the package on PATH and in the menu.
    rm -rf "$venv" "$HOME/.local/bin/openclicky-linux" "$HOME/.local/share/applications/openclicky.desktop"
    if [ -f "$HOME/.config/autostart/openclicky.desktop" ]; then
        sed -i 's|^Exec=.*|Exec=openclicky-linux|' "$HOME/.config/autostart/openclicky.desktop"
    fi
    start /usr/bin/openclicky-linux
}

if command -v apt-get >/dev/null 2>&1 && command -v dpkg-deb >/dev/null 2>&1 && [ -z "${OPENCLICKY_USE_VENV:-}" ]; then
    case "$given" in
        *.deb) install_deb "$given" ;;
        *.whl) ;;
        *)
            if [ -n "$clone" ]; then
                say "Building the package from this copy …"
                package=$(sh "$clone/packaging/build-deb.sh")
                install_deb "$clone/$package"
            fi
            url=$(release_asset '_all\.deb')
            if [ -n "$url" ]; then
                say "Downloading OpenClicky …"
                folder=$(mktemp -d)
                download "$url" "$folder/openclicky.deb"
                install_deb "$folder/openclicky.deb"
            fi
            ;;
    esac
fi

# MARK: the virtualenv (everything else)

source_package=$given
[ -z "$source_package" ] && source_package=$clone
if [ -z "$source_package" ]; then
    url=$(release_asset 'py3-none-any\.whl')
    [ -n "$url" ] || fail "No Linux package was found on GitHub's releases. Clone the repository and run linux/install.sh from it."
    say "Downloading OpenClicky …"
    folder=$(mktemp -d)
    source_package="$folder/$(basename "$url")"
    download "$url" "$source_package"
fi

# The distribution's Python, not a conda or pyenv one earlier on PATH: its GTK bindings are what
# the virtualenv borrows.
python=python3
[ -x /usr/bin/python3 ] && python=/usr/bin/python3

missing=""
if command -v "$python" >/dev/null 2>&1; then
    "$python" -c 'import gi; gi.require_version("Gtk", "3.0"); from gi.repository import Gtk' 2>/dev/null || missing="$missing gtk"
    "$python" -c 'import venv, ensurepip' 2>/dev/null || missing="$missing venv"
else
    missing="$missing python3"
fi
command -v parecord >/dev/null 2>&1 || command -v arecord >/dev/null 2>&1 || missing="$missing recorder"
if [ -n "$missing" ]; then
    say "Installing what OpenClicky needs from your distribution (missing:$missing; your password is asked once) …"
    if command -v apt-get >/dev/null 2>&1; then
        as_root apt-get install --yes python3-venv python3-gi python3-gi-cairo gir1.2-gtk-3.0 pulseaudio-utils \
            gstreamer1.0-pipewire gstreamer1.0-plugins-base gstreamer1.0-plugins-good gir1.2-gstreamer-1.0 gir1.2-gst-plugins-base-1.0
    elif command -v dnf >/dev/null 2>&1; then
        as_root dnf install -y python3-gobject gtk3 pulseaudio-utils pipewire-gstreamer gstreamer1-plugins-base gstreamer1-plugins-good
    elif command -v pacman >/dev/null 2>&1; then
        as_root pacman -S --needed --noconfirm python-gobject gtk3 libpulse gst-plugin-pipewire gst-plugins-base gst-plugins-good
    elif command -v zypper >/dev/null 2>&1; then
        as_root zypper --non-interactive install python3-gobject python3-gobject-Gdk typelib-1_0-Gtk-3_0 pulseaudio-utils gstreamer-plugin-pipewire
    else
        fail "Install these first, then run this again: Python 3 with venv, PyGObject with GTK 3, and parecord (pulseaudio-utils) or arecord."
    fi
fi
"$python" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 10) else 1)' || fail "OpenClicky needs Python 3.10 or later."

say "Installing OpenClicky into $venv …"
"$python" -m venv --system-site-packages "$venv"
# Old pips (Ubuntu 22.04 ships 22.0) cannot install a pyproject-only package in place.
"$venv/bin/pip" install --quiet --upgrade pip
"$venv/bin/pip" install --quiet --upgrade "$source_package"
# The speech engine for offline dictation and the voice (Parakeet, Kokoro); the models themselves
# download on their own once the setup is done.
"$venv/bin/pip" install --quiet "sherpa-onnx==1.13.8" || say "(the offline engine could not be installed; keys or the free credits still work)"

mkdir -p "$HOME/.local/bin"
ln -sf "$venv/bin/openclicky-linux" "$HOME/.local/bin/openclicky-linux"

# Wayland: the keyboard rule now, while the terminal can ask for the password, so the setup window
# has nothing left to ask (inputaccess.py explains what the rule allows).
if [ "${XDG_SESSION_TYPE:-}" = "wayland" ] && ! "$venv/bin/python" -c 'import sys; from openclicky_linux import inputaccess; sys.exit(0 if inputaccess.is_granted() else 1)' 2>/dev/null; then
    say "Letting OpenClicky hear its shortcut keys on Wayland (your password may be asked) …"
    "$venv/bin/python" -c 'from openclicky_linux import inputaccess; print(inputaccess.install_script())' | as_root sh \
        || say "(skipped: the setup window will ask instead)"
fi

start "$venv/bin/openclicky-linux"
