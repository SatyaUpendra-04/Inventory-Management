"""The user guide's article format, the shipped articles themselves, and help search."""

from __future__ import annotations

from pathlib import Path

import pytest

from ims.ui.help_docs import (
    GROUPS,
    HelpFormatError,
    inline,
    load_topics,
    parse,
    search,
    strip_markup,
)

ARTICLE = """id: sample
title: A sample article
group: Everyday work
order: 3
roles: admin
pages: projects, deployments
summary: What it is for.
keywords: example, demo
---
Opening paragraph that runs
over two lines.

## Steps
1. Press `Save`.
2. Read [the other one](help:other) and [a page](go:projects).

- A point with **bold**.
- Another <point> & more.

> tip: First line of a tip
> continues here.
> warning: A separate warning.

=> go:projects Open Projects
"""


def test_an_article_is_read_into_blocks() -> None:
    t = parse(ARTICLE)
    assert (t.id, t.title, t.group, t.order, t.roles) == (
        "sample", "A sample article", "Everyday work", 3.0, "admin",
    )  # fmt: skip
    assert t.pages == ("projects", "deployments") and t.keywords == "example, demo"
    kinds = [b["type"] for b in t.blocks]
    assert kinds == ["p", "h2", "steps", "bullets", "callout", "callout", "button"]
    assert t.blocks[0]["text"] == "Opening paragraph that runs over two lines."
    assert t.blocks[2]["items"][0] == "Press <b>Save</b>."
    assert '<a href="help:other">the other one</a>' in t.blocks[2]["items"][1]
    assert t.blocks[3]["items"][1] == "Another &lt;point&gt; &amp; more."  # escaped, never markup
    assert t.blocks[4] == {"type": "callout", "tone": "tip",
                           "text": "First line of a tip continues here."}  # fmt: skip
    assert t.blocks[5]["tone"] == "warning"
    assert t.blocks[6] == {"type": "button", "target": "go:projects", "text": "Open Projects"}
    assert "the other one" in t.plain and "<a" not in t.plain
    assert t.visible_to(admin=True) and not t.visible_to(admin=False)


def test_inline_markup() -> None:
    assert inline("**a** `b` [c](go:x)") == '<b>a</b> <b>b</b> <a href="go:x">c</a>'
    assert strip_markup("**a** `b` [c](help:y)") == "a b c"


@pytest.mark.parametrize(
    ("source", "problem"),
    [
        ("id: x\ntitle: T\n", "must end with a line '---'"),
        ("title: T\n---\nbody", "needs 'id'"),
        ("id: x\ntitle: T\ngroup: Nowhere\n---\n", "unknown group"),
        ("id: x\ntitle: T\nroles: pilots\n---\n", "roles must be"),
        ("id: x\ntitle T\n---\n", "header line without ':'"),
        ("id: x\ntitle: T\n---\n=> nowhere Label", "bad button line"),
        ("id: x\ntitle: T\n---\n> just a quote", "callout must start"),
    ],
)
def test_format_mistakes_are_named(source: str, problem: str) -> None:
    with pytest.raises(HelpFormatError, match=problem):
        parse(source, "bad.txt")


def test_broken_links_and_duplicates_are_caught(tmp_path: Path) -> None:
    (tmp_path / "a.txt").write_text("id: a\ntitle: A\n---\nSee [b](help:b).", encoding="utf-8")
    with pytest.raises(HelpFormatError, match="unknown article 'b'"):
        load_topics(tmp_path)
    (tmp_path / "b.txt").write_text("id: a\ntitle: B\n---\n", encoding="utf-8")
    with pytest.raises(HelpFormatError, match="duplicate"):
        load_topics(tmp_path)
    (tmp_path / "b.txt").write_text("id: b\ntitle: B\nnext: zz\n---\n", encoding="utf-8")
    with pytest.raises(HelpFormatError, match="next article 'zz'"):
        load_topics(tmp_path)


def test_the_shipped_guide_is_complete_and_sound() -> None:
    topics = load_topics()  # also checks every link and "next" points somewhere real
    ids = {t.id for t in topics}
    assert len(topics) >= 30
    assert set(GROUPS) == {t.group for t in topics}
    # Every page in the sidebar is explained by at least one article (F1 lands somewhere).
    from ims.ui.viewmodels.shell import SECTIONS

    explained = {p for t in topics for p in t.pages}
    for s in SECTIONS:
        if s.key not in {"gallery", "help"}:
            assert s.key in explained, f"no article explains {s.key}"
    # Pilots and surveyors get a full guide too, not just the admin one.
    crew = [t for t in topics if t.visible_to(admin=False)]
    assert {"my-work", "checkout", "log-flight", "return", "troubleshooting"} <= {
        t.id for t in crew
    }
    assert "people" not in {t.id for t in crew} and "my-work" in ids


@pytest.mark.parametrize(
    ("question", "best"),
    [
        ("return a drone", "return"),
        ("how do I add a person", "people"),
        ("forgot password", "sign-in"),
        ("battery swelling", "batteries"),
        ("what is a kit", "kits"),
        ("print qr labels", "equipment"),
        ("check out drone", "checkout"),
    ],
)
def test_plain_questions_find_the_right_article(question: str, best: str) -> None:
    assert search(load_topics(), question)[0][0].id == best


def test_search_snippets_and_misses() -> None:
    topics = load_topics()
    assert search(topics, "") == [] and search(topics, "xyzzy") == []
    assert search(topics, "the a of") == []  # only filler words: nothing meaningful matches
    _topic, snippet = search(topics, "swelling")[0]
    assert "swelling" in snippet.lower() and len(snippet) < 140
