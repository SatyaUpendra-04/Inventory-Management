"""Reads the update announcement: a small JSON file at a web address you choose.

    {"version": "1.2.0", "url": "https://.../IMS-Setup-1.2.0.exe", "notes": "What changed"}

Publish it with each release (a GitHub release asset, a SharePoint link, any HTTPS
address the PCs can reach) and set IMS_UPDATE_URL, or "update_url" in settings.json.
A failure to read it never stops the app: the check simply reports nothing.
"""

from __future__ import annotations

import json
import urllib.request

import structlog

from ims.ports.updates import UpdateInfo

log = structlog.get_logger(__name__)


class JsonUpdateSource:
    def __init__(self, url: str, timeout: float = 6.0) -> None:
        self._url = url
        self._timeout = timeout

    def latest(self) -> UpdateInfo | None:
        if not self._url.lower().startswith("https://"):
            return None  # only HTTPS: an installer link must not be tampered with on the way
        try:
            request = urllib.request.Request(self._url, headers={"User-Agent": "IMS-desktop"})  # noqa: S310 (https only, checked above)
            with urllib.request.urlopen(request, timeout=self._timeout) as response:  # noqa: S310
                data = json.loads(response.read(64 * 1024).decode("utf-8"))
            version, url = str(data["version"]), str(data["url"])
        except (OSError, ValueError, KeyError, TypeError) as exc:
            log.info("update_check_failed", error=str(exc))
            return None
        if not url.lower().startswith("https://"):
            return None
        return UpdateInfo(version=version, url=url, notes=str(data.get("notes", ""))[:300])
