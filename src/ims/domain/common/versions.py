"""Comparing version numbers such as "1.10.0" and "1.9.2" (numbers, not text)."""

from __future__ import annotations

import re


def version_key(text: str) -> tuple[int, ...]:
    """ "1.10.0" -> (1, 10, 0); anything after the numbers ("+local", "-beta") is ignored."""
    match = re.match(r"^\s*v?(\d+(?:\.\d+)*)", text)
    return tuple(int(p) for p in match.group(1).split(".")) if match else ()


def is_newer(candidate: str, current: str) -> bool:
    """True if ``candidate`` is a later version than ``current`` (1.10 is later than 1.9)."""
    a, b = version_key(candidate), version_key(current)
    if not a:
        return False
    width = max(len(a), len(b))
    return a + (0,) * (width - len(a)) > b + (0,) * (width - len(b))
