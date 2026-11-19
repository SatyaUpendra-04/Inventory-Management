"""Small wording helpers for messages people read."""

from __future__ import annotations


def plural(count: int, one: str, many: str | None = None) -> str:
    """``"1 request"`` / ``"3 requests"``: the count with the right form of the noun.

    ``many`` defaults to ``one`` + "s"; give it for irregular words ("person", "people").
    """
    return f"{count} {one if count == 1 else (many if many is not None else one + 's')}"
