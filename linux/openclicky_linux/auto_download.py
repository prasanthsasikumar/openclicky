"""The offline models download on their own once setup is done (the Mac's `startAutomaticModelDownloads`):
Parakeet (dictation) and Kokoro (the voice), one after the other, in the background, a little after
launch. Only on a network that is not metered, only with 2 GB free, and never again for a model the
person skipped in setup or removed in Settings (`preferences.py`, "declined"). The setup never waits
for them; Settings shows how far each has got (`progress_of`).
"""

from __future__ import annotations

import shutil
import threading
from typing import Callable

from . import applog, offline, preferences

DECLINED_KEY = "offlineModelsDeclined"  # a list of model folder names
MINIMUM_FREE_BYTES = 2 * 1024 ** 3
DELAY_SECONDS = 8.0

# folder name -> (bytes received, bytes in all), while a model downloads on its own
_in_progress: dict[str, tuple[int, int]] = {}


def progress_of(asset: offline.ModelAsset) -> tuple[int, int] | None:
    """How far this model's own download has got, or None when it is not downloading."""
    return _in_progress.get(asset.folder_name)


def declined() -> set[str]:
    value = preferences.get(DECLINED_KEY, [])
    return set(value) if isinstance(value, list) else set()


def set_declined(asset: offline.ModelAsset, is_declined: bool) -> None:
    names = declined() - {asset.folder_name} | ({asset.folder_name} if is_declined else set())
    preferences.set_values(**{DECLINED_KEY: sorted(names) or None})


def network_is_metered() -> bool:
    try:
        from gi.repository import Gio

        return Gio.NetworkMonitor.get_default().get_network_metered()
    except Exception:  # noqa: BLE001 - not knowing is treated as not metered, as on the Mac
        return False


def models_to_fetch(assets: list[offline.ModelAsset]) -> list[offline.ModelAsset]:
    """The models that should download now, or none when the conditions are not met."""
    wanted = [asset for asset in assets if not offline.is_installed(asset) and asset.folder_name not in declined()]
    if not wanted or not offline.is_engine_available() or network_is_metered():
        return []
    try:
        directory = offline.models_directory()
        directory.mkdir(parents=True, exist_ok=True)
        if shutil.disk_usage(directory).free < MINIMUM_FREE_BYTES:
            return []
    except OSError:
        return []
    return wanted


def start(assets: list[offline.ModelAsset], on_finished: Callable[[offline.ModelAsset], None] = lambda _asset: None,
          delay_seconds: float = DELAY_SECONDS, install_engine: Callable[[], None] | None = None) -> None:
    """After `delay_seconds`, each model still wanted downloads in turn; failures are only logged.
    `install_engine` is tried first when models are wanted and the engine they run on is missing."""
    def run() -> None:
        # A model already on disk needs the engine too (kept from an earlier install, or the engine's
        # Python went with a distribution upgrade).
        wanted = any(asset.folder_name not in declined() for asset in assets)
        if wanted and install_engine is not None and not offline.is_engine_available() and not network_is_metered():
            applog.append("models: installing the speech engine first")
            try:
                install_engine()
            except Exception as failure:  # noqa: BLE001 - pip, the network: logged, tried again next start
                applog.append(f"models: the speech engine did not install ({failure})")
                return
        for asset in models_to_fetch(assets):
            applog.append(f"models: downloading {asset.folder_name} on its own")
            name = asset.folder_name
            _in_progress[name] = (0, asset.size_bytes)
            try:
                offline.download(asset, on_progress=lambda done, total, name=name: _in_progress.__setitem__(name, (done, total)))
            except (offline.OfflineEngineError, OSError) as failure:
                applog.append(f"models: {asset.folder_name} did not download ({failure})")
                return
            finally:
                _in_progress.pop(name, None)
            on_finished(asset)

    timer = threading.Timer(delay_seconds, run)
    timer.daemon = True
    timer.start()
