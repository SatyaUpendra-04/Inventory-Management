"""Backup port: where the data lives, and a copy of all of it to a local file."""

from __future__ import annotations

from typing import Protocol


class DataLocation(Protocol):
    @property
    def description(self) -> str:
        """Where the data is, in words: "This PC" or "Supabase project abcd"."""
        ...

    @property
    def shared(self) -> bool:
        """True when everyone works on one shared database (backups are then useful)."""
        ...

    @property
    def backup_folder(self) -> str: ...

    def backup(self) -> str:
        """Copies all the data into a new local file; returns the file's path."""
        ...
