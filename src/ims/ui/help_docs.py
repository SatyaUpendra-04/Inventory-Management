"""The in-app user guide: articles written as plain text files, read into blocks to draw.

Each article in ``ui/help/*.txt`` starts with a header of ``key: value`` lines, then a
line ``---``, then the body. Header keys:

* ``id`` (required), ``title`` (required), ``group``, ``order`` (a number for sorting)
* ``roles``: ``all`` (default), ``admin`` or ``crew``: who sees the article
* ``pages``: sidebar keys this article explains; F1 on that page opens it
* ``summary``: one line under the title; ``keywords``: extra words for search
* ``next``: the article to read next

Body lines:

* ``## Heading`` and ``### Smaller heading``
* ``1. Step`` lines (numbered steps; the numbers themselves are ignored)
* ``- Point`` lines (a bulleted list)
* ``> tip: ...``, ``> note: ...``, ``> warning: ...``, ``> admin: ...`` (a callout; more
  ``> `` lines continue it)
* ``=> go:projects Open Projects`` (a button that opens a page) or
  ``=> help:checkout Read: checking equipment out`` (a button to another article)
* anything else is a paragraph; a blank line ends it

Inline: ``**bold**``, `` `Button label` `` (a control's name, shown in bold), and links
``[text](go:page)`` / ``[text](help:article)``.
"""

from __future__ import annotations

import html
import re
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

HELP_DIR = Path(__file__).parent / "help"

GROUPS = (
    "Getting started",
    "Everyday work",
    "Fleet and maintenance",
    "Stock",
    "Organisation",
    "Reports",
    "Answers",
)
CALLOUTS = {"tip", "note", "warning", "admin"}
ROLES = {"all", "admin", "crew"}

_BOLD = re.compile(r"\*\*(.+?)\*\*")
_LABEL = re.compile(r"`([^`]+)`")
_LINK = re.compile(r"\[([^\]]+)\]\(((?:go|help):[a-z0-9_-]+)\)")
_STEP = re.compile(r"^\d+\.\s+")


class HelpFormatError(ValueError):
    """An article could not be read; the message names the file and the problem."""


@dataclass(frozen=True, slots=True)
class Topic:
    id: str
    title: str
    group: str
    order: float
    roles: str
    pages: tuple[str, ...]
    summary: str
    keywords: str
    next: str
    blocks: tuple[dict[str, Any], ...] = field(repr=False)
    plain: str = field(repr=False)  # all the words, for searching
    body: str = field(default="", repr=False)  # the article's own sentences, for snippets

    def visible_to(self, admin: bool) -> bool:
        return self.roles == "all" or (self.roles == "admin") == admin


def inline(text: str) -> str:
    """Plain text with the inline markup turned into Qt's styled text."""
    out = html.escape(text, quote=False)
    out = _LINK.sub(lambda m: f'<a href="{m.group(2)}">{m.group(1)}</a>', out)
    out = _BOLD.sub(r"<b>\1</b>", out)
    return _LABEL.sub(r"<b>\1</b>", out)


def strip_markup(text: str) -> str:
    text = _LINK.sub(r"\1", text)
    return _LABEL.sub(r"\1", _BOLD.sub(r"\1", text))


def parse(source: str, name: str = "article") -> Topic:
    head, sep, body = source.partition("\n---\n")
    if not sep:
        raise HelpFormatError(f"{name}: the header must end with a line '---'")
    meta: dict[str, str] = {}
    for line in head.splitlines():
        if line.strip():
            key, colon, value = line.partition(":")
            if not colon:
                raise HelpFormatError(f"{name}: header line without ':': {line!r}")
            meta[key.strip()] = value.strip()
    for required in ("id", "title"):
        if not meta.get(required):
            raise HelpFormatError(f"{name}: header needs '{required}'")
    group = meta.get("group", GROUPS[0])
    if group not in GROUPS:
        raise HelpFormatError(f"{name}: unknown group {group!r}")
    roles = meta.get("roles", "all")
    if roles not in ROLES:
        raise HelpFormatError(f"{name}: roles must be one of {sorted(ROLES)}")
    blocks = _blocks(body, name)
    text = " ".join(
        strip_markup(t) for b in blocks for t in [b.get("text", ""), *b.get("items", [])] if t
    )
    plain = " ".join([meta["title"], meta.get("summary", ""), meta.get("keywords", ""), text])
    return Topic(
        id=meta["id"],
        title=meta["title"],
        group=group,
        order=float(meta.get("order", "100")),
        roles=roles,
        pages=tuple(p.strip() for p in meta.get("pages", "").split(",") if p.strip()),
        summary=meta.get("summary", ""),
        keywords=meta.get("keywords", ""),
        next=meta.get("next", ""),
        blocks=tuple(_render(b) for b in blocks),
        plain=plain,
        body=text,
    )


def _blocks(body: str, name: str) -> list[dict[str, Any]]:
    blocks: list[dict[str, Any]] = []
    paragraph: list[str] = []
    in_callout = False  # a "> " line continues the callout just above it

    def flush() -> None:
        if paragraph:
            blocks.append({"type": "p", "text": " ".join(paragraph)})
            paragraph.clear()

    def add_item(kind: str, item: str) -> None:
        if blocks and blocks[-1]["type"] == kind and not paragraph:
            blocks[-1]["items"].append(item)
        else:
            flush()
            blocks.append({"type": kind, "items": [item]})

    for raw in body.splitlines():
        line = raw.strip()
        if line.startswith(">"):
            content = line[1:].strip()
            kind, colon, rest = content.partition(":")
            if colon and kind.strip() in CALLOUTS:
                flush()
                blocks.append({"type": "callout", "tone": kind.strip(), "text": rest.strip()})
            elif in_callout:
                blocks[-1]["text"] += " " + content
            else:
                raise HelpFormatError(f"{name}: a callout must start '> tip:' (or note, ...)")
            in_callout = True
            continue
        in_callout = False
        if not line:
            flush()
        elif line.startswith("### "):
            flush()
            blocks.append({"type": "h3", "text": line[4:]})
        elif line.startswith("## "):
            flush()
            blocks.append({"type": "h2", "text": line[3:]})
        elif _STEP.match(line):
            add_item("steps", _STEP.sub("", line))
        elif line.startswith("- "):
            add_item("bullets", line[2:])
        elif line.startswith("=> "):
            flush()
            target, _, label = line[3:].partition(" ")
            if not re.fullmatch(r"(go|help):[a-z0-9_-]+", target) or not label:
                raise HelpFormatError(f"{name}: bad button line {line!r}")
            blocks.append({"type": "button", "target": target, "text": label})
        else:
            paragraph.append(line)
    flush()
    return blocks


def _render(block: dict[str, Any]) -> dict[str, Any]:
    out = dict(block)
    if "text" in out and out["type"] != "button":
        out["text"] = inline(out["text"])
    if "items" in out:
        out["items"] = [inline(i) for i in out["items"]]
    return out


def load_topics(folder: Path = HELP_DIR) -> list[Topic]:
    topics = [parse(p.read_text(encoding="utf-8"), p.name) for p in sorted(folder.glob("*.txt"))]
    ids = [t.id for t in topics]
    duplicates = {i for i in ids if ids.count(i) > 1}
    if duplicates:
        raise HelpFormatError(f"duplicate article ids: {sorted(duplicates)}")
    known = set(ids)
    for t in topics:
        for b in t.blocks:
            for target in re.findall(r"help:([a-z0-9_-]+)", str(b)):
                if target not in known:
                    raise HelpFormatError(f"{t.id}: link to unknown article {target!r}")
        if t.next and t.next not in known:
            raise HelpFormatError(f"{t.id}: next article {t.next!r} does not exist")
    return sorted(topics, key=lambda t: (GROUPS.index(t.group), t.order, t.title))


# ------------------------------------------------------------------------------- search

_WORD = re.compile(r"[a-z0-9]+")
# Words that say nothing about the topic ("how do I return a drone?").
_FILLER = frozenset(
    (
        "a", "an", "and", "are", "can", "do", "does", "for", "from", "how", "i", "in", "is",
        "it", "its", "me", "my", "of", "on", "or", "the", "to", "what", "when", "where",
        "which", "who", "why", "with", "you", "your",
    )
)  # fmt: skip


def _words(text: str) -> list[str]:
    return _WORD.findall(text.lower())


def _stem(word: str) -> str:
    for ending in ("ing", "ed", "es", "s"):
        if len(word) > len(ending) + 2 and word.endswith(ending):
            return word[: -len(ending)]
    return word


def search(topics: list[Topic], query: str, limit: int = 8) -> list[tuple[Topic, str]]:
    """Articles matching every word of ``query`` (by prefix), best first, with a snippet."""
    terms = [_stem(w) for w in _words(query) if w not in _FILLER]
    if not terms:
        return []
    scored: list[tuple[float, int, Topic]] = []
    for index, topic in enumerate(topics):
        fields = (
            (topic.title, 6.0),
            (topic.keywords, 4.0),
            (topic.summary, 2.0),
            (topic.plain, 1.0),
        )
        score = 0.0
        for term in terms:
            best = 0.0
            for text, weight in fields:
                hits = sum(1 for w in _words(text) if w.startswith(term))
                if hits:
                    best = max(best, weight + min(hits, 5) * 0.1)
            if best == 0:
                break
            score += best
        else:
            scored.append((score, index, topic))
    scored.sort(key=lambda s: (-s[0], s[1]))
    return [(t, snippet(t, terms)) for _, _, t in scored[:limit]]


def snippet(topic: Topic, terms: list[str], width: int = 110) -> str:
    """A short piece of the article around the first matching word (plain text)."""
    text = re.sub(r"\s+", " ", topic.body)
    lower = text.lower()
    positions = [lower.find(t) for t in terms if lower.find(t) >= 0]
    if not positions:
        return topic.summary
    start = max(0, min(positions) - width // 3)
    piece = text[start : start + width].strip()
    return ("…" if start else "") + piece + ("…" if start + width < len(text) else "")
