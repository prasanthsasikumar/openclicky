import sys

from openclicky_linux import applog, autostart


def test_the_log_is_written_with_times_and_trimmed_when_too_big(tmp_path, monkeypatch):
    monkeypatch.setattr(applog, "_path", None)  # put back after the test, so later tests log nowhere
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path))
    path = applog.log_path()
    path.parent.mkdir(parents=True)
    path.write_bytes(b"old line\n" * (applog.MAXIMUM_BYTES // 9 + 1000))
    assert applog.start() == path
    applog.append("take 3 done: 12 chars, paste=typed")
    content = path.read_text()
    assert len(content.encode()) < applog.MAXIMUM_BYTES
    assert content.startswith("old line\n")
    assert content.splitlines()[-1].endswith(" take 3 done: 12 chars, paste=typed")
    assert "openclicky started" in content


def test_the_log_does_nothing_before_it_is_started(tmp_path, monkeypatch):
    monkeypatch.setattr(applog, "_path", None)
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path))
    applog.append("nothing")
    assert not (tmp_path / "openclicky").exists()


def test_autostart_writes_and_removes_its_desktop_entry(tmp_path, monkeypatch):
    monkeypatch.setenv("XDG_CONFIG_HOME", str(tmp_path))
    assert not autostart.is_enabled()
    autostart.set_enabled(True)
    entry = (tmp_path / "autostart" / "openclicky.desktop").read_text()
    assert "Exec=" in entry and "Name=OpenClicky" in entry
    assert autostart.is_enabled()
    autostart.set_enabled(False)
    assert not autostart.is_enabled()
    autostart.set_enabled(False)  # already off: nothing to do, no error


def test_autostart_starts_this_copy(tmp_path, monkeypatch):
    # The test virtualenv has its own openclicky-linux beside its python (pip install -e).
    command = autostart.launch_command()
    assert "openclicky-linux" in command or "-m openclicky_linux" in command
    assert sys.executable.rsplit("/", 1)[0] in command or "-m openclicky_linux" in command


def test_a_log_folder_that_cannot_be_made_means_no_log_not_no_app(tmp_path, monkeypatch):
    monkeypatch.setattr(applog, "_path", None)
    blocker = tmp_path / "a file, not a folder"
    blocker.write_text("")
    monkeypatch.setenv("XDG_STATE_HOME", str(blocker))
    assert applog.start() is None
    applog.append("ignored")  # and logging later still never raises


def test_an_entry_switched_off_by_the_desktop_counts_as_off(tmp_path, monkeypatch):
    monkeypatch.setenv("XDG_CONFIG_HOME", str(tmp_path))
    autostart.set_enabled(True)
    path = autostart.autostart_path()
    path.write_text(path.read_text() + "Hidden=true\n")
    assert not autostart.is_enabled()
    path.write_text(autostart.desktop_entry("openclicky-linux").replace("enabled=true", "enabled=false"))
    assert not autostart.is_enabled()


def test_the_exec_line_is_quoted_the_desktop_entry_way():
    assert autostart._quoted("/home/maya/.local/openclicky/bin/openclicky-linux") == "/home/maya/.local/openclicky/bin/openclicky-linux"
    assert autostart._quoted("/home/maya/My Apps/openclicky") == '"/home/maya/My Apps/openclicky"'
    assert autostart._quoted('/odd/"$name"') == '"/odd/\\"\\$name\\""'


def test_the_speech_engine_goes_where_this_copy_can_load_it(monkeypatch, tmp_path):
    """A virtualenv copy pips into itself; a packaged copy makes the engine's own virtualenv."""
    import sys

    from openclicky_linux import engine

    monkeypatch.setenv("OPENCLICKY_ENGINE_DIR", str(tmp_path / "engine"))
    commands = []

    class Finished:
        returncode = 0
        stderr = ""

    def run(command, **_options):
        commands.append(command)
        return Finished()

    monkeypatch.setattr(engine, "runs_in_its_own_virtualenv", lambda: True)
    engine.install(run=run)
    assert commands == [[sys.executable, "-m", "pip", "install", "--quiet", engine.ENGINE_REQUIREMENT]]

    commands.clear()
    monkeypatch.setattr(engine, "runs_in_its_own_virtualenv", lambda: False)
    engine.install(run=run)
    assert commands[0] == [sys.executable, "-m", "venv", "--clear", str(tmp_path / "engine")]
    assert commands[1][0] == str(tmp_path / "engine" / "bin" / "python") and commands[1][-1] == engine.ENGINE_REQUIREMENT

    class Failed:
        returncode = 1
        stderr = "no network"

    import pytest

    with pytest.raises(engine.EngineInstallFailed, match="no network"):
        engine.install(run=lambda command, **_options: Failed())


def test_a_packaged_copy_updates_from_the_deb(monkeypatch):
    from openclicky_linux import updater

    def release(version):
        return {"assets": [
            {"name": f"openclicky_linux-{version}-py3-none-any.whl", "browser_download_url": "https://example/wheel"},
            {"name": f"openclicky_{version}_all.deb", "browser_download_url": "https://example/deb"},
            {"name": updater.SUMS_NAME, "browser_download_url": "https://example/sums"},
        ]}

    monkeypatch.setattr(updater, "is_packaged_copy", lambda: True)
    found = updater.newest_update([release("99.0.0")])
    assert found.wheel_name == "openclicky_99.0.0_all.deb" and found.wheel_url == "https://example/deb"
    assert updater.install_command(updater.Path("/tmp/x.deb"))[:1] == ["pkexec"]
    monkeypatch.setattr(updater, "is_packaged_copy", lambda: False)
    assert updater.newest_update([release("99.0.0")]).wheel_name == "openclicky_linux-99.0.0-py3-none-any.whl"
