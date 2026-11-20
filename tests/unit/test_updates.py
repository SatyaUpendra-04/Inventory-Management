"""The update check: version order, reading the announcement, and failing quietly."""

from __future__ import annotations

import io
import json
import urllib.request
from typing import Any

import pytest

from ims.adapters.updates import JsonUpdateSource
from ims.domain.common.versions import is_newer, version_key


def test_versions_compare_as_numbers() -> None:
    assert version_key("v1.10.0+local") == (1, 10, 0)
    assert is_newer("1.10.0", "1.9.2") and not is_newer("1.9.2", "1.10.0")
    assert is_newer("1.2", "1.1.9") and not is_newer("1.2.0", "1.2")
    assert not is_newer("garbage", "1.0.0") and is_newer("0.2.0", "0.0.0+unknown")


class _Reply(io.BytesIO):
    def __enter__(self) -> _Reply:
        return self

    def __exit__(self, *_: Any) -> None:
        return None


def test_reads_the_announcement_and_fails_quietly(monkeypatch: pytest.MonkeyPatch) -> None:
    body = {"version": "1.2.0", "url": "https://example.com/IMS-Setup-1.2.0.exe", "notes": "Faster"}
    monkeypatch.setattr(
        urllib.request, "urlopen", lambda *_a, **_k: _Reply(json.dumps(body).encode())
    )
    info = JsonUpdateSource("https://example.com/latest.json").latest()
    assert info is not None and (info.version, info.notes) == ("1.2.0", "Faster")

    assert JsonUpdateSource("http://example.com/latest.json").latest() is None  # https only
    bad_link = {"version": "9.0.0", "url": "http://evil.example/setup.exe"}
    monkeypatch.setattr(
        urllib.request, "urlopen", lambda *_a, **_k: _Reply(json.dumps(bad_link).encode())
    )
    assert JsonUpdateSource("https://example.com/latest.json").latest() is None

    def offline(*_a: Any, **_k: Any) -> Any:
        raise OSError("no network")

    monkeypatch.setattr(urllib.request, "urlopen", offline)
    assert JsonUpdateSource("https://example.com/latest.json").latest() is None
