"""Rebuilds the device art so screens and edges fit exactly.

    python Design/fit_device_art.py <package>/01_devices [preview folder]

From each device's untouched `base.png`:
- finds the painted screen openings (flood fill from inside each screen);
- dev_<id>_frame: clean outer edge, the real openings cut out;
- dev_<id>_mask / _mask2: those openings (2 px larger, hidden by the frame);
- dev_<id>_tile: the frame with its shell carried out to the canvas edges,
  for full-bleed widgets (no bands, no loose corner pixels).
Prints the normalized screen rects for DeviceCatalog.swift.
"""
import json
import os
import sys

import numpy as np
from PIL import Image
from scipy import ndimage as nd

ASSETS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Shared", "Collection.xcassets", "Devices")
# Seed points inside each screen (pixels), and colour tolerance.
SEEDS = {
    "crt_silver": [(512, 450)], "crt_black": [(512, 450)], "pocket_heart_white": [(512, 400)],
    "pocket_pink": [(512, 400)], "arcade_pink": [(512, 470)], "pixel_arcade_white": [(512, 430)],
    "arcade_metal": [(512, 420)], "mp3_classic": [(512, 260)],
    "dual_clear_cyan": [(490, 240), (885, 180)], "dual_clear_pink": [(490, 240), (880, 175)],
    "dual_red_navy": [(490, 235), (870, 120)], "cyber_clear": [(450, 230), (812, 110)],
    "music_deck_silver": [(350, 230), ], "terminal_black": [(512, 190)],
}
TOLERANCE = {"pocket_pink": 34, "arcade_pink": 30, "mp3_classic": 40, "cyber_clear": 30}
# Light specks left outside the shell by the artist's cut-out: anything at
# least this bright and connected to the outside is peeled off.
PEEL = {"crt_black": 110, "pixel_arcade_white": 120, "terminal_black": 110, "dual_red_navy": 150,
        "arcade_metal": 226, "crt_silver": 226, "arcade_pink": 238, "pocket_pink": 244}
# How evenly the carried-out shell is blended (px); see-through shells have
# busy edges, so theirs becomes one calm colour.
EVEN = {"dual_clear_cyan": 110, "dual_clear_pink": 110, "cyber_clear": 110, "music_deck_silver": 60}
TILE_EDGE = 13  # px inside the shell from which a tile's shell is carried outward
STEPPED = {"pixel_arcade_white", "arcade_metal"}
EDGE = 5  # px taken off the outer silhouette: the ragged, light cut-out line


def soft(mask, sigma=0.9):
    return np.clip(nd.gaussian_filter(mask.astype(float), sigma), 0, 1)


def erode(mask, px):
    """Round erosion; the canvas border counts as outside."""
    return nd.distance_transform_edt(np.pad(mask, 1))[1:-1, 1:-1] > px


def outline(rgb, alpha, limit):
    shell = nd.binary_fill_holes(alpha > 128)
    if limit:
        bright = shell & (rgb.min(2) >= limit) & ~erode(shell, 26)
        outside = np.pad(~shell, 1, constant_values=True)
        reach = nd.binary_propagation(outside, mask=outside | np.pad(bright, 1))
        shell &= ~reach[1:-1, 1:-1]
    shell = nd.binary_opening(shell, iterations=4)
    labels, _ = nd.label(shell)
    return nd.binary_fill_holes(labels == labels[shell.shape[0] // 2, 30])


def opening(rgb, seed, tol, stepped):
    blurred = nd.gaussian_filter(rgb, (1, 1, 0))
    x, y = seed
    ref = np.median(blurred[y - 8:y + 9, x - 8:x + 9].reshape(-1, 3), 0)
    near = np.abs(blurred - ref).max(2) < tol
    labels, _ = nd.label(near)
    region = nd.binary_fill_holes(labels == labels[y, x])
    # Drop thin leaks along dark bezels.
    core = nd.binary_opening(region, iterations=6)
    labels, _ = nd.label(core)
    core = labels == labels[y, x]
    region = nd.binary_dilation(core, iterations=3) & region
    # Even out single-pixel nicks along the edge.
    region = nd.binary_closing(region, iterations=4)
    if stepped:  # pixel-art corners stay square
        return nd.median_filter(region, size=9)
    return nd.gaussian_filter(region.astype(float), 5) > 0.5


def save(name, image):
    folder = os.path.join(ASSETS, name + ".imageset")
    os.makedirs(folder, exist_ok=True)
    image.save(os.path.join(folder, name + ".png"), optimize=True)
    contents = os.path.join(folder, "Contents.json")
    if not os.path.exists(contents):
        with open(contents, "w", newline="\n") as f:
            json.dump({"images": [{"filename": name + ".png", "idiom": "universal"}],
                       "info": {"author": "xcode", "version": 1},
                       "properties": {"template-rendering-intent": "original"}}, f, indent=2)


def main(source, preview=None):
    for dev, seeds in SEEDS.items():
        art = np.array(Image.open(os.path.join(source, dev, "base.png")).convert("RGBA")).astype(float)
        rgb, alpha = art[..., :3], art[..., 3]
        h, w = alpha.shape
        shell = outline(rgb, alpha, PEEL.get(dev))
        inner = erode(shell, EDGE)

        holes = [opening(rgb, s, TOLERANCE.get(dev, 22), dev in STEPPED) for s in seeds]
        hole = np.max([soft(m) for m in holes], 0)

        # Frame: clean colour under the soft edge. Tile: the shell colour from
        # a little inside (past the edge highlight) carried to the canvas edges.
        def carried(body, smoothing):
            ring = (body & ~erode(body, 8)).astype(float)
            weight = nd.gaussian_filter(ring, smoothing) + 1e-6
            even = np.dstack([nd.gaussian_filter(rgb[..., c] * ring, smoothing) / weight for c in range(3)])
            distance, (iy, ix) = nd.distance_transform_edt(~body, return_indices=True)
            blend = np.clip(distance / 6, 0, 1)[..., None]
            out = rgb[iy, ix] * (1 - blend) + even[iy, ix] * blend
            soften = nd.gaussian_filter(out, (6, 6, 0))
            return out * (1 - blend) + soften * blend

        def rgba(colour, a):
            return Image.fromarray(np.dstack([colour, a * 255]).round().clip(0, 255).astype(np.uint8), "RGBA")

        frame, tile = rgba(carried(inner, 3), soft(inner) * (1 - hole)), rgba(carried(erode(shell, TILE_EDGE), EVEN.get(dev, 14)), 1 - hole)
        save(f"dev_{dev}_frame", frame)
        save(f"dev_{dev}_tile", tile)
        rects = []
        for i, m in enumerate(holes):
            grown = nd.binary_dilation(m, iterations=2)
            save(f"dev_{dev}_mask" + ("2" if i else ""), Image.fromarray((soft(grown) * 255).astype(np.uint8), "L"))
            ys, xs = np.where(m.any(1))[0], np.where(m.any(0))[0]
            rects.append("rect(%.4f, %.4f, %.4f, %.4f)" % (xs[0] / w, ys[0] / h, (xs[-1] + 1) / w, (ys[-1] + 1) / h))
        rows = np.where(inner[:, w // 2])[0]
        print(dev, ", ".join(rects), f"body {rows[-1] - rows[0] + 1}/{h}")
        if preview:
            for kind, im in (("frame", frame), ("tile", tile)):
                back = Image.new("RGBA", im.size, (0, 255, 0, 255))
                back.alpha_composite(im)
                back.convert("RGB").save(os.path.join(preview, f"{dev}_{kind}.png"))


if __name__ == "__main__":
    main(*sys.argv[1:])
