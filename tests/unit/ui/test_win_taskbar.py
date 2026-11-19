"""Auto-hidden taskbar: a maximised frameless window leaves its edge free."""

from __future__ import annotations

import ctypes
import sys
from ctypes import wintypes

import pytest
from PySide6.QtCore import QByteArray
from PySide6.QtGui import QGuiApplication

from ims.ui import win_taskbar
from ims.ui.win_taskbar import GAP, Edge, Rect, leave_gap

MONITOR = Rect(0, 0, 1920, 1080)


@pytest.mark.parametrize(
    ("edges", "expected"),
    [
        ({Edge.BOTTOM}, Rect(0, 0, 1920, 1080 - GAP)),
        ({Edge.TOP}, Rect(0, GAP, 1920, 1080)),
        ({Edge.LEFT}, Rect(GAP, 0, 1920, 1080)),
        ({Edge.RIGHT, Edge.BOTTOM}, Rect(0, 0, 1920 - GAP, 1080 - GAP)),
    ],
)
def test_gap_on_the_hidden_taskbars_edge(edges: set[Edge], expected: Rect) -> None:
    assert leave_gap(MONITOR, MONITOR, edges) == expected


def test_no_change_without_an_auto_hidden_taskbar() -> None:
    assert leave_gap(MONITOR, MONITOR, set()) is None
    # A taskbar that is not hidden already takes its own space from the work area.
    assert leave_gap(MONITOR, Rect(0, 0, 1920, 1032), {Edge.BOTTOM}) is None
    # Second monitor to the right of the first.
    right = Rect(1920, 0, 3840, 1080)
    assert leave_gap(right, right, {Edge.BOTTOM}) == Rect(1920, 0, 3840, 1080 - GAP)


@pytest.mark.skipif(sys.platform != "win32", reason="Windows only")
def test_filter_installs_once_and_ignores_other_messages(qapp: QGuiApplication) -> None:
    gap = win_taskbar.install(qapp)
    assert gap is not None and win_taskbar.install(qapp) is gap
    msg = wintypes.MSG()
    msg.message = 0x0200  # WM_MOUSEMOVE
    address = ctypes.addressof(msg)
    assert gap.nativeEventFilter(QByteArray(b"windows_generic_MSG"), address) == (False, 0)
    assert gap.nativeEventFilter(QByteArray(b"xcb_generic_event_t"), address) == (False, 0)
    msg.message = 0x0046  # WM_WINDOWPOSCHANGING for a window that is not ours
    msg.hWnd = None
    assert gap.nativeEventFilter(QByteArray(b"windows_generic_MSG"), address) == (False, 0)


def test_no_op_off_windows(qapp: QGuiApplication, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(win_taskbar.sys, "platform", "linux")
    assert win_taskbar.install(qapp) is None
