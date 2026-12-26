# This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
# If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
# Copyright Abdeen Industries.
"""Puts the drawings that draw.py made onto our own plinth, and into Workouts/Resources/Trophies.

    place.py                 all of them
    place.py squat bench     only these

A drawing is build/trophies/drawings/<statue>-<material>.png: the statue alone, on a transparent ground. The number after a name is how
much of the picture's height the statue takes up, for Statue.height.
"""
import sys
from functools import cache
from multiprocessing import Pool
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage
from scipy.spatial import Delaunay

ROOT = Path(__file__).resolve().parents[2]
DRAWINGS = ROOT / "build" / "trophies" / "drawings"
ART = ROOT / "Workouts" / "Resources" / "Trophies"
MATERIALS = "copper iron bronze silver gold diamond emerald ruby amethyst opal".split()
GEMS = ("diamond", "emerald", "ruby", "amethyst", "opal")
# These rise out of the plinth. The others stand on it.
RISING = {"arms", "back", "chest", "core", "curl", "press", "raise", "shoulders", "victory"}

SIZE = 640
LARGE = SIZE * 3                                          # the plinth is painted three times as large
SLAB = [(.110, .186), (.890, .186), (.876, .232), (.124, .232)]     # its two steps, in parts of the picture
FRONT = [(.040, .028), (.960, .028), (.915, .180), (.085, .180)]
FLOOR = round(SIZE * (1 - .232)) + 2                      # where a statue meets it
ROOM = 36                                                 # stays free above a statue, for its glow
WIDEST = int(SIZE * .88)

LUMA = np.array([.30, .59, .11])
STRIPES = {"copper": .30, "iron": .22, "bronze": .50}     # how bright the reflections on the front are, .96 on the others
# How strong the glow is, and its color
GLOW = {"gold": (.22, "ffe074"), "diamond": (.45, "dcf1ff"), "emerald": (.40, "86e88a"), "ruby": (.40, "ff7a78"), "amethyst": (.45, "c797ff"), "opal": (.55, "d9c8ff")}
# From its lines to its shine. Only opal has a plinth in colors of its own, the others take theirs from the drawing.
OPAL = ("5a4f9c", "9d92e0", "c4bbf5", "ebe6ff", "faf7ff", "ffffff")
PEARL = ("ffe36a", "ffb38a", "ff8fd4", "c7a0ff", "7fd9f8", "9df0d8", "ffe36a")


def rgb(h):
    return np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)], "f4") / 255


def soft(x, a, b):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def over(image, color, alpha):
    return image + (color - image) * alpha[..., None]


def picture(a):
    return Image.fromarray((a.clip(0, 1) * 255 + .5).astype("u1"), "RGBA")


def polygon(points):
    im = Image.new("L", (LARGE, LARGE), 0)
    ImageDraw.Draw(im).polygon([(x * LARGE, (1 - y) * LARGE) for x, y in points], fill=255)
    return np.asarray(im) > 127


@cache
def facets(gap=170):
    """A few large, uneven facets that are lighter or darker than the stone, and the lines between them."""
    r = np.random.default_rng(11)
    n = int(LARGE / gap)
    p = np.stack(np.meshgrid(np.arange(-1, n + 2), np.arange(-1, n + 2)), -1).reshape(-1, 2).astype(float)
    p[:, 0] += .5 * (p[:, 1] % 2)
    p = (p + r.uniform(-.46, .46, p.shape)) * gap
    p = p[r.uniform(size=len(p)) > .22] * [1, 1.35]
    d = Delaunay(p)
    y, x = np.mgrid[0:LARGE, 0:LARGE]
    f = d.find_simplex(np.c_[x.ravel(), y.ravel()]).reshape(LARGE, LARGE)
    k = len(d.simplices)
    u = r.uniform(size=k)
    light = np.where(u < .38, r.uniform(.4, 1, k), np.where(u > .70, -r.uniform(.4, 1, k), 0))
    return np.where(f >= 0, light[f], 0).astype("f4"), (ndimage.maximum_filter(f, 3) != ndimage.minimum_filter(f, 3)) & (f >= 0)


def pearl(value, x, h):
    """Soft colors that run into each other, pale where the light falls."""
    r = np.random.default_rng(3)
    warp = ndimage.gaussian_filter(r.normal(size=(LARGE, LARGE)), 150)
    u = (((x / LARGE) * .95 - h * .55 + .13 * warp / warp.std() + .52) % 1) * (len(PEARL) - 1)
    colors = np.array([rgb(c) for c in PEARL])
    i = np.minimum(u.astype(int), len(PEARL) - 2)
    image = colors[i] + (colors[i + 1] - colors[i]) * (u - i)[..., None]
    image = over(image, rgb("ffffff"), np.clip(.16 + (value - .50) * 1.25, 0, .80))
    image = over(image, rgb("7a5fc4"), np.clip((.47 - value) * 1.15, 0, .40))
    grain = r.normal(size=(LARGE, LARGE))
    grain = ndimage.gaussian_filter(grain, 1.1) - ndimage.gaussian_filter(grain, 4)
    return image + (grain / grain.std() * .022)[..., None]


def plinth(material, colors):
    line, deep, shade, base, light, shine = map(rgb, colors)
    y, x = np.mgrid[0:LARGE, 0:LARGE].astype("f4")
    h = 1 - y / LARGE
    slab, front = polygon(SLAB), polygon(FRONT)
    both = slab | front

    # Lighter on top, darker toward the floor
    value = np.where(front, .58 - .26 * soft(.18 - h, 0, .15), .70)
    value = np.where(slab & (h > .219), .86, value)
    value = np.where(front & (h > .166), .84, value)
    if material in GEMS:
        facet, seam = facets()
        value = value + facet * .26 * .62 * both
    if material == "opal":
        image = pearl(value, x, h)
    else:
        image = np.stack([np.interp(value, (.04, .28, .55, .86, 1.15), [c[i] for c in (deep, shade, base, light, shine)]) for i in range(3)], -1)
    if material in GEMS:
        image = over(image, shine, np.clip(ndimage.gaussian_filter((seam & both).astype("f4"), 1.2) * .30, 0, .30))

    # Two slanted reflections, and the shadow under the upper step
    slant = x / LARGE + (y / LARGE) * .62
    bright = STRIPES.get(material, .96)
    for a, b in ((.0, .058), (.110, .200)):
        band = soft(slant - (1.0 + a), 0, .0016) * soft((1.0 + b) - slant, 0, .0016)
        image = over(image, shine, band * front * bright)
        image = over(image, shine, band * slab * bright * .85)
    image = over(image, deep, (front & (h > .163)) * .50)
    image = over(image, shine, (front & (h > .152) & (h <= .163)) * .55)

    outline = np.zeros((LARGE, LARGE), "f4")
    for p in (slab, front):
        outline = np.maximum(outline, ((ndimage.distance_transform_edt(p) <= 15 * .55) & p).astype("f4"))
    image = over(image, line, outline)
    outer = ndimage.distance_transform_edt(~both) <= 15
    image = np.where((outer & ~both)[..., None], line, image)

    alpha = outer.astype("f4")
    small = np.dstack([np.clip(image, 0, 1) * alpha[..., None], alpha]).reshape(SIZE, 3, SIZE, 3, 4).mean((1, 3))
    a = small[..., 3:]
    return picture(np.dstack([np.where(a > 0, small[..., :3] / np.maximum(a, 1e-6), 0), a]))


def tones(a):
    """The six tones of a drawing, from its lines to its shine, to paint its plinth with."""
    inside = a[..., 3] > .9
    y, c = (a[..., :3] @ LUMA)[inside], a[..., :3][inside]
    out = []
    for p in (1.5, 10, 30, 58, 86, 99):
        low, high = np.percentile(y, [max(p - 3, 0), min(p + 3, 100)])
        out.append(np.median(c[(y >= low) & (y <= high)], 0))
    return ["%02x%02x%02x" % tuple(int(v * 255 + .5) for v in t) for t in out]


def glow(im, material):
    if material not in GLOW:
        return im
    strength, color = GLOW[material]
    a = np.asarray(im, "f4") / 255
    alpha = a[..., 3]
    y, x = np.mgrid[0:SIZE, 0:SIZE]
    edge = np.minimum(np.minimum(y, x), SIZE - 1 - np.maximum(y, x)).astype("f4")          # it fades before the picture ends
    g = ndimage.gaussian_filter(alpha, 15) * strength * soft(edge, 0, 22) * (1 - alpha)
    return picture(np.dstack([(a[..., :3] * alpha[..., None] + rgb(color) * g[..., None]) / np.maximum(alpha + g, 1e-6)[..., None], alpha + g]))


def trophy(drawing, statue, material):
    a = np.asarray(drawing.convert("RGBA"), "f4") / 255
    solid = a[..., 3] > .5
    # Some drawings have a faint haze behind the statue. Only the statue and the soft edge around it stay.
    a[..., 3] = np.where(ndimage.binary_dilation(solid, iterations=3), a[..., 3], 0)
    ys, xs = np.nonzero(solid)
    top, bottom = ys.min(), ys.max() + 1
    if statue in RISING:
        # Without the line along its lower cut it rises out of the plinth.
        y = a[..., :3] @ LUMA
        dark = ((y < np.percentile(y[solid], 12)) & solid).sum(1) / np.maximum(solid.sum(1), 1)
        while bottom > ys.max() + 1 - (ys.max() - top) * .05 and dark[bottom - 1] > .5:
            bottom -= 1
    a = a[top:bottom, xs.min():xs.max() + 1]
    h, w = a.shape[:2]
    k = min((FLOOR - ROOM) / h, WIDEST / w)
    figure = picture(a).resize((max(round(w * k), 1), max(round(h * k), 1)), Image.LANCZOS)
    out = plinth(material, OPAL if material == "opal" else tones(a))
    out.alpha_composite(figure, ((SIZE - figure.width) // 2, FLOOR - figure.height))
    return glow(out, material)


def place(work):
    """Saves one picture, and returns how much of its height is used."""
    statue, material, to = work
    im = trophy(Image.open(DRAWINGS / f"{statue}-{material}.png"), statue, material)
    im.save(to / f"trophy-{statue}-{material}.webp", quality=84, alpha_quality=92, method=6)
    return statue, 1 - np.nonzero((np.asarray(im)[..., 3] > 8).any(1))[0].min() / SIZE


def main(statues, to=ART):
    statues = statues or sorted({f.stem.split("-")[0] for f in DRAWINGS.glob("*.png")})
    missing = [f"{s}-{m}" for s in statues for m in MATERIALS if not (DRAWINGS / f"{s}-{m}.png").exists()]
    if missing or not statues:
        sys.exit(f"Not in {DRAWINGS}: {', '.join(missing) or 'any drawing'}")
    height = {}
    with Pool() as pool:
        for statue, used in pool.imap_unordered(place, [(s, m, to) for s in statues for m in MATERIALS]):
            height[statue] = max(height.get(statue, 0), used)
    for statue in statues:
        print(f"{statue:12} {height[statue]:.2f}")


if __name__ == "__main__":
    main(sys.argv[1:])
