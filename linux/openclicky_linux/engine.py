"""Where the speech engine (sherpa-onnx, which Parakeet and Kokoro run on) lives.

A copy installed by `install.sh` runs in its own virtualenv, and the engine goes into it with pip.
A copy installed from the `.deb` runs on the distribution's Python, which pip may not write to
(PEP 668), so the engine gets a small virtualenv of its own under the person's data folder,
`$XDG_DATA_HOME/openclicky/engine`, and its packages are added to this Python's path. The package's
`__init__` calls `activate()`, so the helper processes (`python -m openclicky_linux.offline_helper`)
find the engine the same way the app does.
"""

from __future__ import annotations

import importlib
import os
import site
import subprocess
import sys
from pathlib import Path

ENGINE_REQUIREMENT = "sherpa-onnx==1.13.8"


def folder() -> Path:
    """`OPENCLICKY_ENGINE_DIR` moves it (the tests give the app a private data folder, not a private engine)."""
    if os.environ.get("OPENCLICKY_ENGINE_DIR"):
        return Path(os.environ["OPENCLICKY_ENGINE_DIR"])
    data_home = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local" / "share")
    return data_home / "openclicky" / "engine"


def site_packages() -> Path:
    """The engine virtualenv's packages for the Python running now (a wheel built for another
    Python version cannot be loaded, so a distribution upgrade means installing the engine again)."""
    return folder() / "lib" / f"python{sys.version_info.major}.{sys.version_info.minor}" / "site-packages"


def activate() -> None:
    packages = site_packages()
    if packages.is_dir() and str(packages) not in sys.path:
        site.addsitedir(str(packages))


def runs_in_its_own_virtualenv() -> bool:
    return sys.prefix != sys.base_prefix


class EngineInstallFailed(Exception):
    """Carries the sentence to show."""


def install(run=subprocess.run) -> None:
    """Installs the engine where this copy can load it; raises EngineInstallFailed with a sentence."""
    if runs_in_its_own_virtualenv():
        commands = [[sys.executable, "-m", "pip", "install", "--quiet", ENGINE_REQUIREMENT]]
    else:
        engine_python = folder() / "bin" / "python"
        commands = [
            [sys.executable, "-m", "venv", "--clear", str(folder())],
            [str(engine_python), "-m", "pip", "install", "--quiet", ENGINE_REQUIREMENT],
        ]
    for command in commands:
        try:
            finished = run(command, capture_output=True, text=True, timeout=900)
        except (OSError, subprocess.TimeoutExpired) as failure:
            raise EngineInstallFailed(f"the speech engine could not be installed: {failure}") from failure
        if finished.returncode != 0:
            raise EngineInstallFailed(f"the speech engine could not be installed: {(finished.stderr or '').strip()[-200:]}")
    activate()
    importlib.invalidate_caches()
