"""Generate the opaque 1024x1024 TuJi app icon (no alpha channel, as App Store requires)."""

from pathlib import Path

from PIL import Image, ImageDraw


BRAND_DARK = "#0A3A33"
BRAND_LIME = "#DDF56B"
BRAND_TEAL = "#0C7C70"
ACCENT = "#F25C3D"


def cubic(p0, p1, p2, p3, steps=160):
    points = []
    for i in range(steps + 1):
        t = i / steps
        u = 1.0 - t
        x = u**3 * p0[0] + 3 * u**2 * t * p1[0] + 3 * u * t**2 * p2[0] + t**3 * p3[0]
        y = u**3 * p0[1] + 3 * u**2 * t * p1[1] + 3 * u * t**2 * p2[1] + t**3 * p3[1]
        points.append((round(x), round(y)))
    return points


def main():
    scale = 2  # draw at 2048, then downscale for smooth rounded edges
    size = 1024 * scale
    image = Image.new("RGB", (size, size), BRAND_DARK)
    draw = ImageDraw.Draw(image)

    def s(value):
        return round(value * scale)

    # Subtle topographic rings behind the logo tile.
    for radius, width, color in [
        (500, 16, "#0E443B"),
        (690, 26, "#0C4038"),
        (880, 40, "#0B3D35"),
    ]:
        center = size // 2
        box = [center - s(radius), center - s(radius), center + s(radius), center + s(radius)]
        draw.arc(box, start=0, end=360, fill=color, width=s(width))

    # Lime rounded tile (mirrors the Android launcher's logo tile).
    tile_left, tile_top, tile_right, tile_bottom = s(242), s(242), s(782), s(782)
    draw.rounded_rectangle(
        [tile_left, tile_top, tile_right, tile_bottom],
        radius=s(136),
        fill=BRAND_LIME,
    )

    # S-shaped route line in the same dark green as the header.
    route = cubic(
        (s(388), s(650)),
        (s(388), s(430)),
        (s(636), s(590)),
        (s(636), s(378)),
    )
    draw.line(route, fill=BRAND_DARK, width=s(48), joint="curve")
    # Round end caps.
    for point in (route[0], route[-1]):
        radius = s(24)
        draw.ellipse(
            [point[0] - radius, point[1] - radius, point[0] + radius, point[1] + radius],
            fill=BRAND_DARK,
        )

    # Start / end nodes: dark ring with a small teal center, like route waypoints.
    for point in ((s(388), s(650)), (s(636), s(378))):
        outer = s(66)
        inner = s(28)
        draw.ellipse(
            [point[0] - outer, point[1] - outer, point[0] + outer, point[1] + outer],
            fill=BRAND_DARK,
        )
        draw.ellipse(
            [point[0] - inner, point[1] - inner, point[0] + inner, point[1] + inner],
            fill=BRAND_TEAL,
        )

    # A small orange position dot at the middle of the route ties the icon to the live marker.
    middle = route[len(route) // 2]
    radius = s(27)
    draw.ellipse(
        [middle[0] - radius, middle[1] - radius, middle[0] + radius, middle[1] + radius],
        fill=ACCENT,
        outline="#FFFFFF",
        width=s(10),
    )

    icon = image.resize((1024, 1024), Image.Resampling.LANCZOS)
    output = Path(__file__).resolve().parent.parent / "TuJi" / "Resources" / "Assets.xcassets" / "AppIcon.appiconset" / "AppIcon-1024.png"
    output.parent.mkdir(parents=True, exist_ok=True)
    icon.save(output, format="PNG", optimize=True)
    print(f"Wrote {output} ({output.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
