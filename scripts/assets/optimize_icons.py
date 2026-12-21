#!/usr/bin/env python3
"""Resize and palette-optimize the transport PNG source icons."""

from __future__ import annotations

from io import BytesIO
from pathlib import Path
import sys

try:
    from PIL import Image, ImageOps
except ImportError as error:
    raise SystemExit(
        "Pillow is required. Install it with: python -m pip install Pillow"
    ) from error


ROOT = Path(__file__).resolve().parents[2]
SOURCE_DIR = ROOT / "design_sources" / "transport_originaux"
OUTPUT_DIR = ROOT / "assets" / "images" / "transport"
EXPECTED_NAMES = {"cloboto.png", "kloboto.png", "zemidjan.png"}
MAX_BYTES = 150 * 1024
PALETTE_SIZES = (256, 224, 192, 160, 128, 96, 64, 32)


def optimize(source: Path) -> bytes:
    with Image.open(source) as opened:
        original = opened.convert("RGBA")

    alpha_min, _ = original.getchannel("A").getextrema()
    if alpha_min != 0:
        raise ValueError(f"{source.name} has no transparent pixels")

    contained = ImageOps.contain(
        original,
        (512, 512),
        method=Image.Resampling.LANCZOS,
    )
    canvas = Image.new("RGBA", (512, 512), (0, 0, 0, 0))
    canvas.alpha_composite(
        contained,
        ((512 - contained.width) // 2, (512 - contained.height) // 2),
    )

    for color_count in PALETTE_SIZES:
        indexed = canvas.quantize(
            colors=color_count,
            method=Image.Quantize.FASTOCTREE,
            dither=Image.Dither.FLOYDSTEINBERG,
        )
        output = BytesIO()
        indexed.save(output, format="PNG", optimize=True, compress_level=9)
        encoded = output.getvalue()
        if len(encoded) < MAX_BYTES:
            with Image.open(BytesIO(encoded)) as check:
                if check.size != (512, 512):
                    raise ValueError(f"{source.name} has invalid output dimensions")
                if check.convert("RGBA").getchannel("A").getextrema()[0] != 0:
                    raise ValueError(f"{source.name} lost transparency")
            return encoded

    raise ValueError(f"{source.name} cannot be reduced below {MAX_BYTES} bytes")


def main() -> None:
    sources = {
        path.name: path
        for path in SOURCE_DIR.iterdir()
        if path.is_file() and path.suffix.lower() == ".png"
    }
    if set(sources) != EXPECTED_NAMES:
        missing = sorted(EXPECTED_NAMES - set(sources))
        unexpected = sorted(set(sources) - EXPECTED_NAMES)
        raise ValueError(f"Unexpected source set; missing={missing}, extra={unexpected}")

    optimized = {name: optimize(sources[name]) for name in sorted(EXPECTED_NAMES)}
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    for name, encoded in optimized.items():
        target = OUTPUT_DIR / name
        target.write_bytes(encoded)
        print(f"{target.relative_to(ROOT)}: {len(encoded)} bytes")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError) as error:
        print(f"Asset optimization failed: {error}", file=sys.stderr)
        raise SystemExit(1) from error
