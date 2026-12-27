"""Hikayat launcher icon: a taped photo print with a tape of sound through it.

Drawn once at high resolution, then exported to every Android density.
"""
import argparse
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter

PAPER = (243, 235, 221, 255)
PAPER_DEEP = (232, 220, 199, 255)
PRINT = (255, 253, 247, 255)
INK = (27, 24, 21, 255)
RED = (178, 58, 46, 255)
TAPE = (239, 230, 206, 235)

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_RES = REPO_ROOT / "android" / "app" / "src" / "main" / "res"
S = 1024  # master size


def rounded(draw, box, radius, fill=None, outline=None, width=1):
    draw.rounded_rectangle(box, radius=radius, fill=fill, outline=outline, width=width)


def waveform(draw, cx, cy, width, height, bars, color, accent_index, accent):
    """Vertical bars, symmetric around cy, the shape of a spoken phrase."""
    heights = [0.28, 0.55, 0.85, 0.45, 0.7, 1.0, 0.62, 0.9, 0.4, 0.75, 0.5, 0.3]
    n = bars
    step = width / n
    bar_w = step * 0.46
    for i in range(n):
        h = heights[i % len(heights)] * height
        x = cx - width / 2 + step * i + step / 2
        c = accent if i == accent_index else color
        draw.rounded_rectangle(
            [x - bar_w / 2, cy - h / 2, x + bar_w / 2, cy + h / 2],
            radius=bar_w / 2,
            fill=c,
        )


def print_layer(size, scale=1.0, with_shadow=True, mono=False):
    """The photo print, taped down, tilted, with the sound through it."""
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)

    w = int(size * 0.66 * scale)
    h = int(w * 1.18)
    pad = int(w * 0.085)
    x0 = (size - w) // 2
    y0 = (size - h) // 2

    shadow = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    sd.rounded_rectangle(
        [x0 + 8, y0 + 18, x0 + w + 8, y0 + h + 18],
        radius=int(w * 0.03),
        fill=(27, 24, 21, 90),
    )
    shadow = shadow.filter(ImageFilter.GaussianBlur(size * 0.018))
    if with_shadow:
        layer.alpha_composite(shadow)
        d = ImageDraw.Draw(layer)

    border = max(2, int(w * 0.012))
    rounded(
        d,
        [x0, y0, x0 + w, y0 + h],
        int(w * 0.03),
        fill=PRINT if not mono else None,
        outline=INK,
        width=border,
    )

    # the picture area inside the print
    ix0, iy0 = x0 + pad, y0 + pad
    ix1, iy1 = x0 + w - pad, y0 + h - pad - int(pad * 1.7)
    if not mono:
        d.rectangle([ix0, iy0, ix1, iy1], fill=(232, 220, 199, 255))
        # a faint horizon in the picture, so it reads as a photograph
        d.line(
            [(ix0, iy1 - (iy1 - iy0) * 0.32), (ix1, iy1 - (iy1 - iy0) * 0.42)],
            fill=(214, 197, 166, 255),
            width=max(2, int(w * 0.014)),
        )

    # the tape of sound across the print
    cy = (iy0 + iy1) // 2
    waveform(
        d,
        (ix0 + ix1) // 2,
        cy,
        (ix1 - ix0) * 0.82,
        (iy1 - iy0) * 0.62,
        9,
        INK,
        6,
        RED,
    )

    # a strip of tape holding the print to the paper
    tw = int(w * 0.52)
    th = int(w * 0.14)
    tape = Image.new("RGBA", (tw * 2, th * 2), (0, 0, 0, 0))
    td = ImageDraw.Draw(tape)
    td.rectangle(
        [tw // 2, th // 2, tw // 2 + tw, th // 2 + th],
        fill=TAPE if not mono else (27, 24, 21, 60),
    )
    tape = tape.rotate(-32, resample=Image.BICUBIC, expand=False)
    layer.alpha_composite(tape, (x0 - int(w * 0.10), y0 - int(w * 0.06)))

    if mono:
        # solid ink silhouette for Android 13 themed icons
        alpha = layer.split()[3]
        solid = Image.new("RGBA", layer.size, INK)
        solid.putalpha(alpha)
        layer = solid

    return layer.rotate(-6, resample=Image.BICUBIC, expand=False)


def background(size, round_mask=False):
    img = Image.new("RGBA", (size, size), PAPER)
    if not round_mask:
        # warm paper with a soft vignette, like a sheet lying on a table
        vign = Image.new("RGBA", (size, size), (0, 0, 0, 0))
        vd = ImageDraw.Draw(vign)
        vd.rectangle([0, 0, size - 1, size - 1], fill=(226, 210, 185, 150))
        hole = Image.new("L", (size, size), 255)
        ImageDraw.Draw(hole).ellipse(
            [size * 0.06, size * 0.06, size * 0.94, size * 0.94], fill=0
        )
        hole = hole.filter(ImageFilter.GaussianBlur(size * 0.06))
        vign.putalpha(hole)
        img.alpha_composite(vign)
    return img


def compose(size, round_icon=False, adaptive_foreground=False, mono=False):
    if adaptive_foreground:
        base = Image.new("RGBA", (size, size), (0, 0, 0, 0))
        layer = print_layer(size, scale=0.92, with_shadow=False, mono=mono)
    else:
        base = background(size, round_icon)
        layer = print_layer(size, scale=1.0, with_shadow=True, mono=mono)
    base.alpha_composite(layer)
    if round_icon:
        mask = Image.new("L", (size, size), 0)
        ImageDraw.Draw(mask).ellipse([0, 0, size - 1, size - 1], fill=255)
        base.putalpha(mask)
    return base


def save(img, path: Path, px: int):
    path.parent.mkdir(parents=True, exist_ok=True)
    img.resize((px, px), Image.LANCZOS).save(path, "PNG", optimize=True)


DENSITIES = {
    "mdpi": 1.0,
    "hdpi": 1.5,
    "xhdpi": 2.0,
    "xxhdpi": 3.0,
    "xxxhdpi": 4.0,
}


def main():
    parser = argparse.ArgumentParser(description="Generate Hikayat Android launcher icons.")
    parser.add_argument(
        "--res-dir",
        type=Path,
        default=DEFAULT_RES,
        help="Path to android/app/src/main/res",
    )
    parser.add_argument(
        "--preview-dir",
        type=Path,
        default=None,
        help="Optional directory to write high-res preview PNGs",
    )
    args = parser.parse_args()

    master_square = compose(S)
    master_round = compose(S, round_icon=True)
    master_fg = compose(S, adaptive_foreground=True)
    master_fg_mono = compose(S, adaptive_foreground=True, mono=True)

    for name, mult in DENSITIES.items():
        legacy = int(48 * mult)
        fg = int(108 * mult)
        save(master_square, args.res_dir / f"mipmap-{name}" / "ic_launcher.png", legacy)
        save(master_round, args.res_dir / f"mipmap-{name}" / "ic_launcher_round.png", legacy)
        save(master_fg, args.res_dir / f"mipmap-{name}" / "ic_launcher_foreground.png", fg)
        save(master_fg_mono, args.res_dir / f"mipmap-{name}" / "ic_launcher_monochrome.png", fg)

    if args.preview_dir is not None:
        args.preview_dir.mkdir(parents=True, exist_ok=True)
        master_square.save(args.preview_dir / "hikayat-icon-square.png")
        master_round.save(args.preview_dir / "hikayat-icon-round.png")
        master_fg.save(args.preview_dir / "hikayat-icon-foreground.png")
        save(master_square, args.preview_dir / "hikayat-icon-48.png", 48)
        save(master_square, args.preview_dir / "hikayat-icon-192.png", 192)

    print(f"icons written to {args.res_dir}")


if __name__ == "__main__":
    main()
