#!/bin/sh
# Builds dist/openclicky_<version>_all.deb: OpenClicky as one package to double-click or
# `sudo apt install ./openclicky_*.deb`. Everything it needs comes with it as dependencies, the
# launcher and icon are in the applications menu, and Wayland's keyboard rule (inputaccess.py) is
# installed by the package, so the first-run setup has no password prompt left.
#
#   sh packaging/build-deb.sh          run from linux/, on a machine with dpkg-deb
set -eu
umask 022

here=$(cd "$(dirname "$0")/.." && pwd)
cd "$here"
version=$(sed -n 's/^version = "\(.*\)"$/\1/p' pyproject.toml)
[ -n "$version" ] || { echo "no version in pyproject.toml" >&2; exit 1; }

root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
chmod 755 "$root"
package="$root/usr/lib/python3/dist-packages/openclicky_linux"
mkdir -p "$package" "$root/DEBIAN" "$root/usr/bin" "$root/usr/share/applications" \
         "$root/usr/lib/udev/rules.d" "$root/usr/lib/modules-load.d" "$root/usr/share/doc/openclicky"

# The package's own files. app_skills and recorded_voice are links into the repository: copied as
# files, and only what pyproject.toml's package-data names.
cp openclicky_linux/*.py "$package/"
mkdir -p "$package/assets" "$package/recorded_voice"
cp -R openclicky_linux/assets/. "$package/assets/"
cp openclicky_linux/recorded_voice/notice-*.mp3 "$package/recorded_voice/" 2>/dev/null || true
for skill in openclicky_linux/app_skills/*/SKILL.md; do
    [ -f "$skill" ] || continue
    name=$(basename "$(dirname "$skill")")
    mkdir -p "$package/app_skills/$name"
    cp "$skill" "$package/app_skills/$name/SKILL.md"
done

cat > "$root/usr/bin/openclicky-linux" <<'LAUNCHER'
#!/usr/bin/python3
import sys

from openclicky_linux.__main__ import main

sys.exit(main())
LAUNCHER
chmod 755 "$root/usr/bin/openclicky-linux"

for size in 64 256 512; do
    mkdir -p "$root/usr/share/icons/hicolor/${size}x${size}/apps"
    cp "openclicky_linux/assets/openclicky-$size.png" "$root/usr/share/icons/hicolor/${size}x${size}/apps/openclicky.png"
done

# One source for the launcher and the rule: the app's own modules write them.
python3 - "$root" <<'PYTHON'
import sys
from pathlib import Path

root = Path(sys.argv[1])

rule = Path("openclicky_linux/inputaccess.py").read_text().split('RULE = """\\\n', 1)[1].split('"""', 1)[0]
rule = rule.replace("Remove with `openclicky-linux setup --remove`.", "Part of the openclicky package.")
(root / "usr/lib/udev/rules.d/70-openclicky-input.rules").write_text(rule)
(root / "usr/lib/modules-load.d/openclicky-uinput.conf").write_text("uinput\n")
(root / "usr/share/applications/openclicky.desktop").write_text("\n".join([
    "[Desktop Entry]",
    "Type=Application",
    "Name=OpenClicky",
    "Comment=Dictation and a pointer that answers questions about your screen",
    "Exec=openclicky-linux",
    "Icon=openclicky",
    "StartupWMClass=OpenClicky",
    "Terminal=false",
    "Categories=Utility;Accessibility;",
    "Keywords=dictation;voice;assistant;pointer;",
    "StartupNotify=false",
    "",
]))
PYTHON

cat > "$root/usr/share/doc/openclicky/copyright" <<'COPYRIGHT'
Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/
Upstream-Name: OpenClicky
Source: https://github.com/prasanthsasikumar/openclicky

Files: *
Copyright: OpenClicky contributors
License: MIT
COPYRIGHT

installed_size=$(du -sk "$root/usr" | cut -f1)
cat > "$root/DEBIAN/control" <<CONTROL
Package: openclicky
Version: $version
Section: utils
Priority: optional
Architecture: all
Maintainer: OpenClicky <hello@openclicky.org>
Installed-Size: $installed_size
Depends: python3 (>= 3.10), python3-gi, python3-gi-cairo, gir1.2-gtk-3.0, python3-xlib, python3-venv,
 pulseaudio-utils | alsa-utils, gstreamer1.0-pipewire, gstreamer1.0-plugins-base, gstreamer1.0-plugins-good,
 gir1.2-gstreamer-1.0, gir1.2-gst-plugins-base-1.0, xdg-desktop-portal, udev
Recommends: gir1.2-atspi-2.0, xwayland, policykit-1 | polkitd
Homepage: https://openclicky.org
Description: Dictation and a pointer that answers questions about your screen
 Hold a key and speak: the words land where your cursor is. Hold another and
 ask about what is on your screen: OpenClicky answers out loud and points.
CONTROL

cat > "$root/DEBIAN/postinst" <<'POSTINST'
#!/bin/sh
set -e
if [ "$1" = "configure" ]; then
    # Wayland's keyboard rule applies to the keyboards already plugged in, now.
    modprobe uinput 2>/dev/null || true
    if command -v udevadm >/dev/null 2>&1; then
        udevadm control --reload-rules 2>/dev/null || true
        udevadm trigger --action=change --subsystem-match=input 2>/dev/null || true
        udevadm trigger --action=change --subsystem-match=misc --sysname-match=uinput 2>/dev/null || true
        udevadm settle --timeout=10 2>/dev/null || true
    fi
    command -v py3compile >/dev/null 2>&1 && py3compile -p openclicky >/dev/null 2>&1 || true
    command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -q -t -f /usr/share/icons/hicolor 2>/dev/null || true
    command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database -q 2>/dev/null || true
fi
POSTINST

cat > "$root/DEBIAN/prerm" <<'PRERM'
#!/bin/sh
set -e
find /usr/lib/python3/dist-packages/openclicky_linux -name __pycache__ -type d -exec rm -rf {} + 2>/dev/null || true
PRERM

cat > "$root/DEBIAN/postrm" <<'POSTRM'
#!/bin/sh
set -e
if [ "$1" = "remove" ] || [ "$1" = "purge" ]; then
    # The rule is gone with the package; tell udev so new devices are no longer tagged.
    if command -v udevadm >/dev/null 2>&1; then
        udevadm control --reload-rules 2>/dev/null || true
        udevadm trigger --action=change --subsystem-match=input 2>/dev/null || true
        udevadm trigger --action=change --subsystem-match=misc --sysname-match=uinput 2>/dev/null || true
    fi
fi
POSTRM
chmod 755 "$root/DEBIAN/postinst" "$root/DEBIAN/prerm" "$root/DEBIAN/postrm"

mkdir -p dist
output="dist/openclicky_${version}_all.deb"
dpkg-deb --root-owner-group --build "$root" "$output" >/dev/null
echo "$output"
