"""Regenerate Android launcher icons from the SV VPN artwork in design/.

Usage (from the project root):
    python tool/make_icons.py

The 1024x1024 masters are rendered from design/app_icon_master.svg (adaptive
foreground, 108dp canvas with the emblem inside the safe zone) and
design/app_icon_legacy.svg (zoomed legacy icon). Requires Pillow.
"""

from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
RES = ROOT / "android" / "app" / "src" / "main" / "res"
DESIGN = ROOT / "design"

DENSITIES = {
    "mdpi": 1.0,
    "hdpi": 1.5,
    "xhdpi": 2.0,
    "xxhdpi": 3.0,
    "xxxhdpi": 4.0,
}


def rounded_legacy(source: Image.Image, radius_ratio: float = 0.225) -> Image.Image:
    image = source.convert("RGBA")
    width, height = image.size
    scale = 4
    mask = Image.new("L", (width * scale, height * scale), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        (0, 0, width * scale - 1, height * scale - 1),
        radius=int(width * scale * radius_ratio),
        fill=255,
    )
    mask = mask.resize((width, height), Image.Resampling.LANCZOS)
    out = Image.new("RGBA", (width, height), (0, 0, 0, 0))
    out.paste(image, (0, 0), mask)
    return out


def main() -> None:
    master = Image.open(DESIGN / "app_icon_master.png").convert("RGBA")
    legacy = rounded_legacy(Image.open(DESIGN / "app_icon_legacy.png"))

    for density, scale in DENSITIES.items():
        folder = RES / f"mipmap-{density}"
        folder.mkdir(parents=True, exist_ok=True)

        foreground_px = round(108 * scale)
        fg = master.resize((foreground_px, foreground_px), Image.Resampling.LANCZOS)
        fg.save(folder / "ic_launcher_foreground.png", optimize=True)

        legacy_px = round(48 * scale)
        icon = legacy.resize((legacy_px, legacy_px), Image.Resampling.LANCZOS)
        icon.save(folder / "ic_launcher.png", optimize=True)

        print(
            f"{density}: ic_launcher.png {legacy_px}x{legacy_px}, "
            f"ic_launcher_foreground.png {foreground_px}x{foreground_px}"
        )


if __name__ == "__main__":
    main()
