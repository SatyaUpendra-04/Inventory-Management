"""Update check port: where the newest version of the desktop app is announced."""

from __future__ import annotations

from dataclasses import dataclass
from typing import Protocol


@dataclass(frozen=True, slots=True)
class UpdateInfo:
    version: str  # e.g. "1.2.0"
    url: str  # where to download the installer
    notes: str = ""  # one or two lines on what changed


class UpdateSource(Protocol):
    def latest(self) -> UpdateInfo | None:
        """The newest published version, or None if it cannot be read right now."""
        ...
