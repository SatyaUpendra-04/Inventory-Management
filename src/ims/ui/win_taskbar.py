"""Keep an auto-hidden Windows taskbar reachable while the window is maximised.

The app draws its own title bar, so a maximised window covers the whole monitor when the
taskbar is set to auto-hide (the work area is then the full monitor). Windows treats a
window that covers the whole monitor as a full-screen app and stops sliding the taskbar
up when the pointer touches that edge. Chrome and VS Code solve this the same way: the
maximised window stops a couple of pixels short of the edge where the hidden taskbar
lives, which is enough for Windows to show it again.

True full screen (F11) is left alone: there the taskbar should stay hidden.
"""

from __future__ import annotations

import ctypes
import sys
from ctypes import wintypes
from dataclasses import dataclass
from enum import IntEnum
from typing import Any

from PySide6.QtCore import QAbstractNativeEventFilter, QCoreApplication, Qt
from PySide6.QtGui import QGuiApplication, QWindow

GAP = 2  # pixels left free for the hidden taskbar to be summoned
# Windows DLLs (absent elsewhere; nothing here runs off Windows).
_WINDLL: Any = getattr(ctypes, "windll", None)


class Edge(IntEnum):  # ABE_* values
    LEFT = 0
    TOP = 1
    RIGHT = 2
    BOTTOM = 3


@dataclass(frozen=True, slots=True)
class Rect:
    left: int
    top: int
    right: int
    bottom: int


def leave_gap(monitor: Rect, work: Rect, edges: set[Edge]) -> Rect | None:
    """The maximised rectangle, short of each auto-hidden taskbar's edge by ``GAP``.

    None when nothing needs to change: no auto-hidden taskbar on this monitor, or the work
    area already leaves room (a taskbar that is not hidden takes its own space).
    """
    if not edges or work != monitor:
        return None
    return Rect(
        work.left + (GAP if Edge.LEFT in edges else 0),
        work.top + (GAP if Edge.TOP in edges else 0),
        work.right - (GAP if Edge.RIGHT in edges else 0),
        work.bottom - (GAP if Edge.BOTTOM in edges else 0),
    )


# ------------------------------------------------------------------------- Windows calls


class _RECT(ctypes.Structure):
    _fields_ = (
        ("left", wintypes.LONG),
        ("top", wintypes.LONG),
        ("right", wintypes.LONG),
        ("bottom", wintypes.LONG),
    )


class _MONITORINFO(ctypes.Structure):
    _fields_ = (
        ("cbSize", wintypes.DWORD),
        ("rcMonitor", _RECT),
        ("rcWork", _RECT),
        ("dwFlags", wintypes.DWORD),
    )


class _APPBARDATA(ctypes.Structure):
    _fields_ = (
        ("cbSize", wintypes.DWORD),
        ("hWnd", wintypes.HWND),
        ("uCallbackMessage", wintypes.UINT),
        ("uEdge", wintypes.UINT),
        ("rc", _RECT),
        ("lParam", wintypes.LPARAM),
    )


_ABM_GETSTATE = 0x4
_ABM_GETAUTOHIDEBAREX = 0xB
_ABS_AUTOHIDE = 0x1
_MONITOR_DEFAULTTONEAREST = 0x2


def _as_rect(r: _RECT) -> Rect:
    return Rect(r.left, r.top, r.right, r.bottom)


def _monitor_of(hwnd: int) -> tuple[Rect, Rect]:
    user32 = _WINDLL.user32
    user32.MonitorFromWindow.restype = wintypes.HMONITOR
    user32.MonitorFromWindow.argtypes = (wintypes.HWND, wintypes.DWORD)
    monitor = user32.MonitorFromWindow(hwnd, _MONITOR_DEFAULTTONEAREST)
    info = _MONITORINFO()
    info.cbSize = ctypes.sizeof(_MONITORINFO)
    user32.GetMonitorInfoW(monitor, ctypes.byref(info))
    return _as_rect(info.rcMonitor), _as_rect(info.rcWork)


def _autohide_edges(monitor: Rect) -> set[Edge]:
    shell32 = _WINDLL.shell32
    shell32.SHAppBarMessage.restype = ctypes.c_size_t
    shell32.SHAppBarMessage.argtypes = (wintypes.DWORD, ctypes.POINTER(_APPBARDATA))
    data = _APPBARDATA()
    data.cbSize = ctypes.sizeof(_APPBARDATA)
    if not shell32.SHAppBarMessage(_ABM_GETSTATE, ctypes.byref(data)) & _ABS_AUTOHIDE:
        return set()
    edges: set[Edge] = set()
    for edge in Edge:
        query = _APPBARDATA()
        query.cbSize = ctypes.sizeof(_APPBARDATA)
        query.uEdge = edge
        query.rc = _RECT(monitor.left, monitor.top, monitor.right, monitor.bottom)
        if shell32.SHAppBarMessage(_ABM_GETAUTOHIDEBAREX, ctypes.byref(query)):
            edges.add(edge)
    return edges


class _WINDOWPOS(ctypes.Structure):
    _fields_ = (
        ("hwnd", wintypes.HWND),
        ("hwndInsertAfter", wintypes.HWND),
        ("x", ctypes.c_int),
        ("y", ctypes.c_int),
        ("cx", ctypes.c_int),
        ("cy", ctypes.c_int),
        ("flags", wintypes.UINT),
    )


_WM_WINDOWPOSCHANGING = 0x0046
_SWP_NOSIZE = 0x0001
_SWP_NOMOVE = 0x0002


class AutoHideTaskbarGap(QAbstractNativeEventFilter):
    """Trims a maximised frameless window so an auto-hidden taskbar can still appear.

    Windows announces every move or resize with WM_WINDOWPOSCHANGING before it happens.
    When the window is maximised ("zoomed") on a monitor whose taskbar auto-hides, the
    new rectangle is trimmed by ``GAP`` pixels on the taskbar's edge. Catching the resize
    itself covers every way of maximising: the zoom button, double-clicking the toolbar,
    Win+Up, dragging to the top, opening maximised, and moving between monitors. A window
    in true full screen (F11) is not zoomed, so it is left alone.
    """

    def __init__(self) -> None:
        super().__init__()
        self.last: Rect | None = None  # last rectangle given (for diagnostics and tests)

    def nativeEventFilter(self, event_type: Any, message: Any) -> tuple[bool, int]:  # noqa: N802
        if bytes(event_type) != b"windows_generic_MSG":
            return False, 0
        msg = wintypes.MSG.from_address(int(message))
        if msg.message != _WM_WINDOWPOSCHANGING or not msg.hWnd or not msg.lParam:
            return False, 0
        hwnd = int(msg.hWnd)
        user32 = _WINDLL.user32
        if not user32.IsZoomed(wintypes.HWND(hwnd)) or _frameless_window(hwnd) is None:
            return False, 0
        pos = _WINDOWPOS.from_address(msg.lParam)
        if pos.flags & _SWP_NOSIZE and pos.flags & _SWP_NOMOVE:
            return False, 0
        monitor, work = _monitor_of(hwnd)
        rect = leave_gap(monitor, work, _autohide_edges(monitor))
        if rect is None:
            return False, 0
        pos.x, pos.y = rect.left, rect.top
        pos.cx, pos.cy = rect.right - rect.left, rect.bottom - rect.top
        pos.flags &= ~(_SWP_NOSIZE | _SWP_NOMOVE)
        self.last = rect
        return False, 0  # let Qt and Windows carry on with the trimmed rectangle


def _frameless_window(hwnd: int) -> QWindow | None:
    for window in QGuiApplication.topLevelWindows():
        if window.flags() & Qt.WindowType.FramelessWindowHint and int(window.winId()) == hwnd:
            return window
    return None


_installed: list[AutoHideTaskbarGap] = []


def install(app: QCoreApplication) -> AutoHideTaskbarGap | None:
    """Installs the fix on Windows (once, before windows are shown); a no-op elsewhere."""
    if sys.platform != "win32":
        return None
    if not _installed:
        gap = AutoHideTaskbarGap()
        app.installNativeEventFilter(gap)
        _installed.append(gap)
    return _installed[0]
