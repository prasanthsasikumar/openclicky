"""OpenClicky for Linux: dictation first (hold a key, speak, the words land where your cursor is)."""

__version__ = "0.16.1"

from . import engine as _engine

_engine.activate()
