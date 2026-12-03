#!/usr/bin/env python3
"""Generate the original Paste Clone app icon and macOS asset catalog."""
from __future__ import annotations

import json
import math
import subprocess
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
RESOURCES = ROOT / "PasteClone" / "Resources"
ASSETS = RESOURCES / "Assets.xcassets" / "AppIcon.appiconset"
MASTER = ROOT / "docs" / "assets" / "app-icon-1024.png"

S = 4
SIZE = 1024 * S
CENTER = SIZE // 2


def rounded_mask(box, radius):
    mask = Image.new("L", (SIZE, SIZE), 0)
    draw = ImageDraw.Draw(mask)
    draw.rounded_rectangle(box, radius=radius, fill=255)
    return mask


def gradient_background():
    yy, xx = np.mgrid[0:SIZE, 0:SIZE]
    t = (xx / SIZE) * 0.60 + (yy / SIZE) * 0.40
    c1 = np.array([25, 65, 184], dtype=float)    # deep blue
    c2 = np.array([8, 112, 130], dtype=float)    # teal
    rgb = c1[None, None, :] * (1 - t[..., None]) + c2[None, None, :] * t[..., None]

    # Soft top-left light and bottom vignette.
    glow = np.exp(-(((xx - SIZE * 0.28) ** 2 + (yy - SIZE * 0.20) ** 2) / (SIZE * 0.46) ** 2))
    rgb += glow[..., None] * np.array([35, 70, 90], dtype=float)
    vignette = np.clip((xx / SIZE) * 0.35 + (yy / SIZE) * 0.55 - 0.15, 0, 1)
    rgb -= vignette[..., None] * np.array([12, 18, 28], dtype=float)
    rgb = np.clip(rgb, 0, 255).astype(np.uint8)
    return Image.fromarray(rgb, "RGB").convert("RGBA")


def draw_shadow(layer, box, radius, blur, offset_y, opacity):
    shadow = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    draw = ImageDraw.Draw(shadow)
    shifted = (box[0], box[1] + offset_y, box[2], box[3] + offset_y)
    draw.rounded_rectangle(shifted, radius=radius, fill=(0, 0, 0, opacity))
    shadow = shadow.filter(ImageFilter.GaussianBlur(blur))
    layer.alpha_composite(shadow)


def rotated_card(size, radius, fill, angle):
    layer = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    w, h = size
    box = (CENTER - w // 2, CENTER - h // 2, CENTER + w // 2, CENTER + h // 2)
    draw.rounded_rectangle(box, radius=radius, fill=fill)
    return layer.rotate(angle, resample=Image.Resampling.BICUBIC, center=(CENTER, CENTER))


def main():
    ASSETS.mkdir(parents=True, exist_ok=True)
    MASTER.parent.mkdir(parents=True, exist_ok=True)

    canvas = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))

    # Rounded macOS silhouette with a soft drop shadow.
    bg_box = (int(SIZE * 0.085), int(SIZE * 0.075), int(SIZE * 0.915), int(SIZE * 0.905))
    bg_radius = int(SIZE * 0.185)
    draw_shadow(canvas, bg_box, bg_radius, int(SIZE * 0.018), int(SIZE * 0.020), 95)
    bg = gradient_background()
    mask = rounded_mask(bg_box, bg_radius)
    canvas.alpha_composite(Image.composite(bg, Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0)), mask))

    # Inner rim highlight.
    rim = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    rim_draw = ImageDraw.Draw(rim)
    rim_draw.rounded_rectangle(bg_box, radius=bg_radius, outline=(255, 255, 255, 42), width=int(SIZE * 0.003))
    canvas.alpha_composite(rim)

    # Back pages.
    card_w, card_h = int(SIZE * 0.34), int(SIZE * 0.46)
    back1 = rotated_card((card_w, card_h), int(SIZE * 0.045), (186, 230, 253, 220), 11)
    back2 = rotated_card((int(card_w * 0.98), int(card_h * 0.98)), int(SIZE * 0.045), (224, 242, 254, 238), -8)
    # Shadows under back pages.
    for layer in (back1, back2):
        shadow = layer.filter(ImageFilter.GaussianBlur(int(SIZE * 0.014)))
        shadow.putalpha(shadow.getchannel("A").point(lambda v: int(v * 0.42)))
        canvas.alpha_composite(shadow)
        canvas.alpha_composite(layer)

    # Main front clipboard card.
    front_w, front_h = int(SIZE * 0.39), int(SIZE * 0.50)
    front_box = (CENTER - front_w // 2, CENTER - front_h // 2 + int(SIZE * 0.015),
                 CENTER + front_w // 2, CENTER + front_h // 2 + int(SIZE * 0.015))
    front_radius = int(SIZE * 0.050)
    draw_shadow(canvas, front_box, front_radius, int(SIZE * 0.018), int(SIZE * 0.012), 70)
    front = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    fd = ImageDraw.Draw(front)
    fd.rounded_rectangle(front_box, radius=front_radius, fill=(248, 250, 252, 255))
    # Very subtle vertical tint on the card.
    tint = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    td = ImageDraw.Draw(tint)
    td.rounded_rectangle(front_box, radius=front_radius, fill=(255, 255, 255, 18))
    front.alpha_composite(tint)
    canvas.alpha_composite(front)

    # Clipboard clip.
    clip_w, clip_h = int(SIZE * 0.205), int(SIZE * 0.073)
    clip_box = (CENTER - clip_w // 2, front_box[1] - int(SIZE * 0.024),
                CENTER + clip_w // 2, front_box[1] + clip_h - int(SIZE * 0.024))
    draw_shadow(canvas, clip_box, int(SIZE * 0.024), int(SIZE * 0.007), int(SIZE * 0.008), 80)
    clip = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    cd = ImageDraw.Draw(clip)
    cd.rounded_rectangle(clip_box, radius=int(SIZE * 0.024), fill=(15, 118, 110, 255))
    # Clip highlight.
    cd.rounded_rectangle(
        (clip_box[0] + int(SIZE * 0.012), clip_box[1] + int(SIZE * 0.008),
         clip_box[2] - int(SIZE * 0.012), clip_box[1] + int(SIZE * 0.020)),
        radius=int(SIZE * 0.006), fill=(94, 234, 212, 160)
    )
    # Small center notch.
    notch_w = int(SIZE * 0.045)
    cd.rounded_rectangle(
        (CENTER - notch_w // 2, clip_box[1] + int(SIZE * 0.018),
         CENTER + notch_w // 2, clip_box[3] - int(SIZE * 0.012)),
        radius=int(SIZE * 0.010), fill=(13, 78, 74, 255)
    )
    canvas.alpha_composite(clip)

    # Content lines: one highlighted search/result line and three neutral lines.
    line_x0 = front_box[0] + int(SIZE * 0.060)
    line_x1 = front_box[2] - int(SIZE * 0.060)
    line_h = int(SIZE * 0.020)
    line_gap = int(SIZE * 0.055)
    line_y = front_box[1] + int(SIZE * 0.170)
    lines = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    ld = ImageDraw.Draw(lines)
    widths = [0.96, 0.78, 0.86, 0.55]
    for i, frac in enumerate(widths):
        w = int((line_x1 - line_x0) * frac)
        y = line_y + i * line_gap
        color = (14, 165, 233, 255) if i == 0 else (203, 213, 225, 255)
        ld.rounded_rectangle(
            (line_x0, y, line_x0 + w, y + line_h),
            radius=line_h // 2,
            fill=color
        )
    canvas.alpha_composite(lines)

    # Tiny history dots at the bottom of the card.
    dot_r = int(SIZE * 0.010)
    dot_y = front_box[3] - int(SIZE * 0.060)
    dot_x = front_box[0] + int(SIZE * 0.060)
    dots = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    dd = ImageDraw.Draw(dots)
    for i in range(3):
        x = dot_x + i * int(SIZE * 0.034)
        color = (14, 165, 233, 255) if i == 0 else (148, 163, 184, 255)
        dd.ellipse((x, dot_y, x + dot_r * 2, dot_y + dot_r * 2), fill=color)
    canvas.alpha_composite(dots)

    # Downscale once for crisp antialiasing.
    icon = canvas.resize((1024, 1024), Image.Resampling.LANCZOS)
    icon.save(MASTER, "PNG")

    # Asset catalog.
    ASSETS.mkdir(parents=True, exist_ok=True)
    variants = {
        "icon_16.png": 16,
        "icon_16@2x.png": 32,
        "icon_32.png": 32,
        "icon_32@2x.png": 64,
        "icon_128.png": 128,
        "icon_128@2x.png": 256,
        "icon_256.png": 256,
        "icon_256@2x.png": 512,
        "icon_512.png": 512,
        "icon_512@2x.png": 1024,
    }
    for name, size in variants.items():
        icon.resize((size, size), Image.Resampling.LANCZOS).save(ASSETS / name, "PNG")

    contents = {
        "images": [
            {"filename": "icon_16.png", "idiom": "mac", "scale": "1x", "size": "16x16"},
            {"filename": "icon_16@2x.png", "idiom": "mac", "scale": "2x", "size": "16x16"},
            {"filename": "icon_32.png", "idiom": "mac", "scale": "1x", "size": "32x32"},
            {"filename": "icon_32@2x.png", "idiom": "mac", "scale": "2x", "size": "32x32"},
            {"filename": "icon_128.png", "idiom": "mac", "scale": "1x", "size": "128x128"},
            {"filename": "icon_128@2x.png", "idiom": "mac", "scale": "2x", "size": "128x128"},
            {"filename": "icon_256.png", "idiom": "mac", "scale": "1x", "size": "256x256"},
            {"filename": "icon_256@2x.png", "idiom": "mac", "scale": "2x", "size": "256x256"},
            {"filename": "icon_512.png", "idiom": "mac", "scale": "1x", "size": "512x512"},
            {"filename": "icon_512@2x.png", "idiom": "mac", "scale": "2x", "size": "512x512"},
        ],
        "info": {"author": "xcode", "version": 1},
    }
    (ASSETS / "Contents.json").write_text(json.dumps(contents, indent=2) + "\n")
    (RESOURCES / "Assets.xcassets" / "Contents.json").write_text(
        json.dumps({"info": {"author": "xcode", "version": 1}}, indent=2) + "\n"
    )

    # Classic .icns fallback for Info.plist / Finder.
    iconset = RESOURCES / "AppIcon.iconset"
    if iconset.exists():
        import shutil
        shutil.rmtree(iconset)
    iconset.mkdir()
    for size in (16, 32, 128, 256, 512):
        icon.resize((size, size), Image.Resampling.LANCZOS).save(iconset / f"icon_{size}x{size}.png", "PNG")
        icon.resize((size * 2, size * 2), Image.Resampling.LANCZOS).save(
            iconset / f"icon_{size}x{size}@2x.png", "PNG"
        )
    subprocess.run(["iconutil", "-c", "icns", str(iconset), "-o", str(RESOURCES / "AppIcon.icns")], check=True)
    import shutil
    shutil.rmtree(iconset)

    print(f"Wrote {MASTER}")
    print(f"Wrote {ASSETS}")
    print(f"Wrote {RESOURCES / 'AppIcon.icns'}")


if __name__ == "__main__":
    main()
