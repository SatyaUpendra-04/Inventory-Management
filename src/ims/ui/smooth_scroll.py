"""Smooth mouse-wheel scrolling for the whole app, like scrolling on a Mac.

A mouse wheel moves in notches, and Qt scrolls by a fixed jump per notch. This filter
takes each notch and replays it as a short glide: a stream of small pixel-delta wheel
events, one per frame, each covering a share of the distance still to go, so the
movement starts quickly and settles softly. Scroll views handle pixel-delta events the
way they handle a trackpad, so every list, sheet and page scrolls smoothly with no
change to the pages themselves.

Trackpads (which already send pixel deltas), horizontal and modified (Ctrl/Shift)
wheel events pass through untouched, as does everything when reduced motion is on.
"""

from __future__ import annotations

from collections.abc import Callable

from PySide6.QtCore import QEvent, QObject, QPoint, QPointF, Qt, QTimer
from PySide6.QtGui import QWheelEvent, QWindow

NOTCH = 120  # angle delta of one wheel notch
PIXELS_PER_NOTCH = 110.0  # distance one notch scrolls
SHARE_PER_FRAME = 0.22  # share of the remaining distance covered each frame
FRAME_MS = 8  # ~120 steps a second; drawing is still paced by the display
MIN_STEP = 0.5  # finish once a frame would move less than this


class SmoothWheel(QObject):
    """Event filter that turns notched wheel scrolling into an eased glide."""

    def __init__(
        self, reduced_motion: Callable[[], bool] = lambda: False, parent: QObject | None = None
    ) -> None:
        super().__init__(parent)
        self._reduced = reduced_motion
        self._window: QWindow | None = None
        self._position = QPointF()
        self._global = QPointF()
        self._remaining = 0.0
        self._carry = 0.0  # fractions of a pixel not yet sent
        self._replaying = False
        self._timer = QTimer(self)
        self._timer.setInterval(FRAME_MS)
        self._timer.timeout.connect(self._step)

    @property
    def gliding(self) -> bool:
        return self._timer.isActive()

    def eventFilter(self, watched: QObject, event: QEvent) -> bool:  # noqa: N802 (Qt API)
        if self._replaying or event.type() != QEvent.Type.Wheel:
            return False
        if not isinstance(watched, QWindow) or not isinstance(event, QWheelEvent):
            return False
        if not self._wants(event):
            return False
        delta = event.angleDelta().y()
        if (
            self._timer.isActive()
            and self._window is watched
            and (delta > 0) != (self._remaining > 0)
        ):
            self._remaining = 0.0  # reversing direction stops the glide first
        self._window = watched
        self._position = event.position()
        self._global = event.globalPosition()
        self._remaining += delta / NOTCH * PIXELS_PER_NOTCH
        if not self._timer.isActive():
            self._step()
            self._timer.start()
        return True

    def _wants(self, event: QWheelEvent) -> bool:
        if self._reduced():
            return False
        if not event.pixelDelta().isNull():  # a trackpad: already smooth
            return False
        if event.angleDelta().x() != 0 or event.angleDelta().y() == 0:
            return False
        return event.modifiers() == Qt.KeyboardModifier.NoModifier

    def _step(self) -> None:
        window = self._window
        if window is None:
            self.stop()
            return
        move = self._remaining * SHARE_PER_FRAME
        if abs(move) < MIN_STEP:
            move = self._remaining  # land exactly on the target
        self._remaining -= move
        self._carry += move
        finishing = abs(self._remaining) < 1e-9
        # Whole pixels only; the last step rounds off what is left, so nothing is lost.
        pixels = round(self._carry) if finishing else int(self._carry)
        self._carry -= pixels
        if finishing:
            self.stop()
        if pixels == 0:
            return
        angle = round(pixels * NOTCH / PIXELS_PER_NOTCH)
        replay = QWheelEvent(
            self._position,
            self._global,
            QPoint(0, pixels),
            QPoint(0, angle),
            Qt.MouseButton.NoButton,
            Qt.KeyboardModifier.NoModifier,
            Qt.ScrollPhase.NoScrollPhase,
            False,
        )
        self._replaying = True
        try:
            window.event(replay)  # deliver straight to the window, past this filter
        finally:
            self._replaying = False

    def stop(self) -> None:
        self._timer.stop()
        self._remaining = 0.0
        self._carry = 0.0
