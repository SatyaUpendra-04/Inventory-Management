"""Smooth wheel scrolling: a notch becomes an eased glide of small pixel steps."""

from __future__ import annotations

import pytest
from PySide6.QtCore import QElapsedTimer, QEvent, QPoint, QPointF, Qt
from PySide6.QtGui import QGuiApplication, QWheelEvent, QWindow

from ims.ui.smooth_scroll import PIXELS_PER_NOTCH, SmoothWheel


class Recorder(QWindow):
    def __init__(self) -> None:
        super().__init__()
        self.steps: list[int] = []

    def event(self, ev: QEvent) -> bool:
        if isinstance(ev, QWheelEvent):
            self.steps.append(ev.pixelDelta().y())
            return True
        return super().event(ev)


def wheel(
    angle: int = 120,
    pixels: int = 0,
    modifiers: Qt.KeyboardModifier = Qt.KeyboardModifier.NoModifier,
    horizontal: int = 0,
) -> QWheelEvent:
    return QWheelEvent(
        QPointF(10, 10),
        QPointF(10, 10),
        QPoint(0, pixels),
        QPoint(horizontal, angle),
        Qt.MouseButton.NoButton,
        modifiers,
        Qt.ScrollPhase.NoScrollPhase,
        False,
    )


def run_out(smooth: SmoothWheel) -> None:
    clock = QElapsedTimer()
    clock.start()
    while smooth.gliding and clock.elapsed() < 3000:
        QGuiApplication.processEvents()


@pytest.fixture
def window(qapp: QGuiApplication) -> Recorder:
    return Recorder()


def test_a_notch_glides_the_full_distance_easing_out(window: Recorder) -> None:
    smooth = SmoothWheel()
    assert smooth.eventFilter(window, wheel(-120)) is True
    run_out(smooth)
    assert sum(window.steps) == -PIXELS_PER_NOTCH
    assert len(window.steps) > 5
    assert abs(window.steps[0]) > abs(window.steps[-1])  # quick start, soft settle


def test_more_notches_add_up_and_reversing_starts_over(window: Recorder) -> None:
    smooth = SmoothWheel()
    smooth.eventFilter(window, wheel(-120))
    smooth.eventFilter(window, wheel(-120))
    run_out(smooth)
    assert sum(window.steps) == -2 * PIXELS_PER_NOTCH
    window.steps.clear()
    smooth.eventFilter(window, wheel(-120))
    smooth.eventFilter(window, wheel(120))  # change of mind: only the new direction
    run_out(smooth)
    assert window.steps and all(step >= 0 for step in window.steps[1:])


def test_left_alone(window: Recorder) -> None:
    smooth = SmoothWheel()
    assert smooth.eventFilter(window, wheel(pixels=-12)) is False  # trackpad
    assert smooth.eventFilter(window, wheel(horizontal=120, angle=0)) is False
    assert smooth.eventFilter(window, wheel(modifiers=Qt.KeyboardModifier.ControlModifier)) is False
    assert smooth.eventFilter(window, QEvent(QEvent.Type.MouseMove)) is False
    assert SmoothWheel(lambda: True).eventFilter(window, wheel()) is False  # reduced motion
    assert not smooth.gliding and window.steps == []
