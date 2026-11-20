"""Draws the IMS Field app icon (option E, "scan frame"): a drone seen from above inside
a scanner's corner brackets, on graphite. Writes every icon the app config uses.

Run from IMS-app:  python scripts/make_icons.py   (needs Pillow)
"""

from pathlib import Path

from PIL import Image, ImageDraw

ASSETS = Path(__file__).resolve().parent.parent / "assets"
GRAPHITE = (44, 44, 42, 255)  # #2C2C2A
TEAL = (93, 202, 165, 255)  # #5DCAA5
BONE = (241, 239, 232, 255)  # #F1EFE8
WHITE = (255, 255, 255, 255)
SS = 4  # draw 4x larger, then shrink: smooth edges


def line(
    d: ImageDraw.ImageDraw,
    a: tuple[float, float],
    b: tuple[float, float],
    w: float,
    colour,
    k: float,
) -> None:
    pa, pb = (a[0] * k, a[1] * k), (b[0] * k, b[1] * k)
    d.line([pa, pb], fill=colour, width=round(w * k))
    for x, y in (pa, pb):  # round caps and joints
        r = w * k / 2
        d.ellipse([x - r, y - r, x + r, y + r], fill=colour)


def art(
    size: int, *, tile: bool, rounded: bool, frame=TEAL, drone=BONE, scale: float = 1.0
) -> Image.Image:
    """The drawing on a 108-unit grid (as the SVG), centred and scaled by `scale`."""
    big = size * SS
    img = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    if tile:
        if rounded:
            d.rounded_rectangle([0, 0, big - 1, big - 1], radius=big * 24 / 108, fill=GRAPHITE)
        else:
            d.rectangle([0, 0, big, big], fill=GRAPHITE)
    k = big / 108 * scale
    off = (big - 108 * k) / 2

    def pt(x: float, y: float) -> tuple[float, float]:
        return ((x * k + off) / k, (y * k + off) / k)

    # the scanner's four corner brackets
    for (cx, cy), (dx, dy) in (
        ((26, 26), (1, 1)),
        ((82, 26), (-1, 1)),
        ((26, 82), (1, -1)),
        ((82, 82), (-1, -1)),
    ):
        line(d, pt(cx, cy), pt(cx + 14 * dx, cy), 6, frame, k)
        line(d, pt(cx, cy), pt(cx, cy + 14 * dy), 6, frame, k)
    # the drone: arms, body and four rotors
    line(d, pt(44, 44), pt(64, 64), 4, drone, k)
    line(d, pt(64, 44), pt(44, 64), 4, drone, k)
    for x, y in ((42, 42), (66, 42), (42, 66), (66, 66)):
        px, py = pt(x, y)
        r = 6.5 * k
        d.ellipse([px * k - r, py * k - r, px * k + r, py * k + r], fill=drone)
    px, py = pt(54, 54)
    d.ellipse([px * k - 4 * k, py * k - 4 * k, px * k + 4 * k, py * k + 4 * k], fill=frame)
    return img.resize((size, size), Image.LANCZOS)


def main() -> None:
    art(1024, tile=True, rounded=False).save(ASSETS / "icon.png")
    # Android adaptive icon: background colour layer + foreground inside the safe zone
    Image.new("RGBA", (1024, 1024), GRAPHITE).save(ASSETS / "android-icon-background.png")
    art(1024, tile=False, rounded=False).save(ASSETS / "android-icon-foreground.png")
    art(1024, tile=False, rounded=False, frame=WHITE, drone=WHITE).save(
        ASSETS / "android-icon-monochrome.png"
    )
    art(1024, tile=True, rounded=True, scale=1.0).save(ASSETS / "splash-icon.png")
    art(48, tile=True, rounded=True).save(ASSETS / "favicon.png")
    art(512, tile=True, rounded=True).save(
        ASSETS.parent.parent / "docs" / "screenshots" / "app-icon.png"
    )
    print("icons written")  # noqa: T201 (a command-line script)


if __name__ == "__main__":
    main()
