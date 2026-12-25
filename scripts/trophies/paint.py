# This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
# If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
# Copyright Abdeen Industries.
"""Draws the trophies: flat tones with crisp edges, dark contours, and a plinth, in ten materials."""
import sys
import numpy as np
from multiprocessing import Pool
from pathlib import Path
from PIL import Image, ImageDraw
from scipy import ndimage as nd
from scipy.spatial import Delaunay

ROOT = Path(__file__).parents[2]
TRACED = ROOT / "build" / "trophies"
ART = ROOT / "Workouts" / "Resources" / "Trophies"
S = 1920                              # drawn three times as large as it is saved
KEYS = ["line", "deep", "shade", "base", "light", "shine"]
MATERIALS = {
    # contour, deep shadow, shadow, base, light, highlight
    "brick": ("3a120c", "7a2a1c", "9c3d29", "bd5539", "d06f4e", "e08f6c"),
    "iron": ("090b0e", "23282f", "39404a", "545d69", "7a8592", "b3bdc9"),
    "bronze": ("2c1206", "6b3414", "94501f", "bf7434", "dd9c58", "ffd9a6"),
    "silver": ("22262d", "6a727d", "959da8", "c3c9d1", "e4e8ec", "ffffff"),
    "gold": ("4a2503", "b06a08", "dd9411", "ffc02e", "ffdc66", "fffbe0"),
    "diamond": ("123c5e", "4d9bd0", "7cc3ec", "aee0fb", "d9f3ff", "ffffff"),
    "emerald": ("022a17", "04693a", "0a9450", "1fc26c", "63e79b", "d8ffe6"),
    "ruby": ("33020b", "830a1f", "b71530", "e5304a", "ff6f7f", "ffdfe1"),
    "amethyst": ("1c0838", "4d1c94", "6f33c4", "9454ec", "bd8dff", "f1e4ff"),
    "opal": ("3b3566", "8f86d6", "b9b0f2", "e2dcff", "f7f3ff", "ffffff"),
}
GEMS = ("diamond", "emerald", "ruby", "amethyst", "opal")
STARS = {"gold": (62,), "diamond": (92, 62), "emerald": (84, 56), "ruby": (84, 56), "amethyst": (84, 56), "opal": (104, 72, 56)}
GLOW = {"gold": .20, "diamond": .42, "emerald": .42, "ruby": .42, "amethyst": .46, "opal": .60}


def rgb(h):
    return np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)], "f4") / 255


def soft(x, a, b):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def over(img, color, alpha):
    return img + (color - img) * alpha[..., None]


def even(a, mask, sigma):
    """Blur that does not reach across the mask."""
    w = nd.gaussian_filter(mask.astype("f4"), sigma) + 1e-6
    if a.ndim == 3:
        return np.stack([nd.gaussian_filter(np.where(mask, a[..., i], 0), sigma) / w for i in range(a.shape[2])], -1)
    return nd.gaussian_filter(np.where(mask, a, 0), sigma) / w


def ink(groove, near=1., low=.0042, high=.0125, shortest=190):
    """The few long lines where large muscles meet, thicker where the groove is deeper. Small pits get none.

    `near` is how much larger the figure is drawn than one that shows the whole body.
    """
    g = nd.gaussian_filter(groove * near, 8 * near)
    xx, yy = [nd.gaussian_filter(g, 5 * near, order=o) for o in ((0, 2), (2, 0))]
    xy = nd.gaussian_filter(g, 5 * near, order=(1, 1))
    a = .5 * np.arctan2(2 * xy, xx - yy)                        # across the groove
    y, x = np.mgrid[0:S, 0:S]
    dx, dy = np.cos(a), np.sin(a)
    flip = (xx * dx * dx + 2 * xy * dx * dy + yy * dy * dy) > (xx * dy * dy - 2 * xy * dx * dy + yy * dx * dx)
    dx, dy = np.where(flip, -dy, dx), np.where(flip, dx, dy)
    ridge = g > low
    for k in (3.5 * near, -3.5 * near):
        ridge &= g >= nd.map_coordinates(g, [y + k * dy, x + k * dx], order=1, mode="nearest")
    parts, n = nd.label(ridge, np.ones((3, 3)))
    peak = nd.maximum(g, parts, np.arange(n + 1))
    long = np.array([False] + [np.hypot(*(b.stop - b.start for b in box)) > shortest * near for box in nd.find_objects(parts)])
    ridge = (long & (peak > high * .55))[parts]
    if not ridge.any():
        return np.zeros((S, S), "f4")
    far, (i, j) = nd.distance_transform_edt(~ridge, return_indices=True)
    width = nd.gaussian_filter(np.where(far < 40, 5.2 * soft(g, low * .8, high)[i, j], 0), 6)
    # Hairs along a line are narrower than the line, and go.
    return soft(nd.gaussian_filter(soft(width - far, -1, 1), 5), .36, .70).astype("f4")


class Trace:
    """What the drawing needs from a posed statue."""
    def __init__(self, name):
        d = np.load(TRACED / f"{name}.npz")
        self.part, depth = d["part"], d["depth"].astype("f4")
        n = d["normal"].astype("f4")
        self.mask = m = self.part > 0
        self.near = near = float(np.clip(1.7 / d["scale"], 1, 2.2))
        fine, broad = np.zeros_like(n), np.zeros_like(n)
        # Where one part or limb lies in front of another, neither the tones nor the lines run on.
        far = np.where(m, depth, 9.)
        jump = nd.maximum_filter(far, 3) - nd.minimum_filter(far, 3)
        slope = np.sqrt(np.maximum(1 - n[..., 2] ** 2, 0)) / np.maximum(n[..., 2], .06) * 3 / S
        self.edge = m & ((jump > .010 + 1.6 * slope) | (nd.maximum_filter(self.part, 3) != nd.minimum_filter(self.part, 3)))
        for i in np.unique(self.part[m]):
            k = self.part == i
            fine[k] = even(n, k, 3.5 * near if i == 1 else 1.5)[k]
            broad[k] = even(n, k, 13 * near if i == 1 else 2)[k]
        self.fine, self.broad = [a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-6) for a in (fine, broad)]
        parts, count = nd.label(self.edge, np.ones((3, 3)))
        self.edge &= np.bincount(parts.ravel())[parts] > 420            # no dotted lines along a rim
        inside = nd.binary_erosion(m & ~self.edge, iterations=5)
        a = even(n, m & ~self.edge, 5)
        div = nd.gaussian_filter(a[..., 0], 2, order=(0, 1)) - nd.gaussian_filter(a[..., 1], 2, order=(1, 0))
        self.crease = ink(np.where(inside & (self.part == 1), -div, 0), near)
        self.depth = depth


LIGHT = np.array([-.42, .66, .62]) / np.linalg.norm([-.42, .66, .62])


def tones(t):
    """How light each point is, from 0 to 1, before it is cut into flat steps."""
    y = np.linspace(1, 0, S)[:, None]
    n = t.broad * .7 + t.fine * .3
    return .5 + .5 * (n @ LIGHT) + .05 * (y - .5)


def tidy(line, sigma=4.5):
    """Takes the wobble out of a line, and rounds its ends."""
    return soft(nd.gaussian_filter(line.astype("f4"), sigma), .30, .62)


def cut(value, at, width=.012):
    return soft(value, at - width, at + width)


def grow(mask, r):
    return nd.distance_transform_edt(~mask) <= r


def polygon(points):
    im = Image.new("L", (S, S), 0)
    ImageDraw.Draw(im).polygon([(x * S, (1 - y) * S) for x, y in points], fill=255)
    return np.asarray(im) > 127


# The plinth, in parts of the picture
SLAB = [(.110, .186), (.890, .186), (.876, .232), (.124, .232)]
FRONT = [(.040, .028), (.960, .028), (.915, .180), (.085, .180)]


def facets(seed, light, mask, gap, jitter):
    """One tone per facet: how light the form is there, and a little chance."""
    r = np.random.default_rng(seed)
    n = int(S / gap)
    g = np.stack(np.meshgrid(np.arange(-1, n + 2), np.arange(-1, n + 2)), -1).reshape(-1, 2).astype(float)
    g[:, 0] += .5 * (g[:, 1] % 2)
    p = (g + r.uniform(-.36, .36, g.shape)) * gap
    d = Delaunay(p)
    yy, xx = np.mgrid[0:S, 0:S]
    # Which facet each point lies in, worked out on a smaller grid row by row
    f = d.find_simplex(np.c_[xx.ravel(), yy.ravel()]).reshape(S, S)
    m = mask & (f >= 0)
    count = np.bincount(f[m], minlength=len(d.simplices)).astype(float)
    mean = np.bincount(f[m], light[m], minlength=len(count)) / np.maximum(count, 1)
    tone = mean + r.uniform(-jitter, jitter, len(count))
    edge = (nd.maximum_filter(f, 3) != nd.minimum_filter(f, 3))
    return np.where(m, tone[f], light), edge & m


def bricks(u, v, w, h, seed=3):
    """Courses of bricks. Gives the joints, and a number for each brick."""
    wob = nd.gaussian_filter(np.random.default_rng(seed).normal(size=(S, S)), 9)
    wob = wob / wob.std() * 2.2
    v = v + wob
    u = u + np.roll(wob, 300, 1)
    row = np.floor(v / h)
    x = u / w + .5 * (row % 2)
    col = np.floor(x)
    fx, fy = (x - col) * w, (v / h - row) * h
    joint = np.minimum(np.minimum(fx, w - fx), np.minimum(fy, h - fy))
    number = np.modf(np.abs(np.sin(row * 127.1 + col * 311.7) * 43758.5453))[0]
    return joint, number, np.minimum(fx, fy), np.minimum(w - fx, h - fy)


STEPS = {"brick": (.34, .55, .82, .95), "iron": (.28, .50, .78, .925)}


def fill(name, light, colors, width=.010):
    """Cut the light into flat tones."""
    img = np.broadcast_to(colors["deep"], (S, S, 3)).copy()
    for at, tone in zip(STEPS.get(name, (.26, .46, .755, .925)), ("shade", "base", "light", "shine")):
        img = over(img, colors[tone], cut(light, at, width))
    # Half flat, half soft: the muscles come from the tones, not from lines.
    at = np.array([.05, *STEPS.get(name, (.26, .46, .755, .925))]) + .07
    ramp = np.stack([np.interp(light, at, [colors[k][i] for k in KEYS[1:]]) for i in range(3)], -1)
    return img * .6 + ramp * .4


def paint(name, material, t=None):
    t = t or Trace(name)
    c = dict(zip(KEYS, map(rgb, MATERIALS[material])))
    light = tones(t)
    # Darker toward the grooves
    light = light - .12 * np.clip(nd.gaussian_filter(t.crease, 14) * 4, 0, 1) - .10 * np.clip(nd.gaussian_filter(t.edge.astype("f4"), 13) * 9, 0, 1)
    if name == "flame":
        light = np.where(t.part == 2, light * .62 + .40, light * .92 - .04)
    yy, xx = np.mgrid[0:S, 0:S].astype("f4")
    slab, front = polygon(SLAB), polygon(FRONT)
    figure = t.mask
    stand = (slab | front)
    all_ = figure | stand

    # The plinth is flat: its light runs from top to bottom.
    h = 1 - yy / S
    flat = np.where(front, .60 - .30 * soft(.18 - h, 0, .15), .66)
    flat = np.where(slab & (h > .219), .80, flat)
    flat = np.where(front & (h > .168), .80, flat)
    value = np.where(figure, light, flat)

    if material in GEMS:
        gap = 92 if material != "opal" else 110
        a, line = facets(7, light, figure, gap, .11)
        b, line2 = facets(11, flat, stand & ~figure, 120, .13)
        crisp = np.where(figure, a * .74 + light * .26, b)
        ramp = np.array([c[k] for k in KEYS[1:]])
        x = np.clip((crisp - .30) / .70, 0, 1) * 4
        i = np.minimum(x.astype(int), 3)
        img = ramp[i] + (ramp[i + 1] - ramp[i]) * (x - i)[..., None]
        if material == "opal":
            hue = (xx * .62 + yy * .95) / S * 1.55 + .22 * (crisp - .5)
            fire = np.array([rgb(k) for k in ("8ff0ff", "9cc4ff", "d3a2ff", "ff9fdc", "ffc58f", "fff59a", "a9ffd0", "8ff0ff")])
            x = (hue % 1) * 7
            i = np.minimum(x.astype(int), 6)
            pearl = fire[i] + (fire[i + 1] - fire[i]) * (x - i)[..., None]
            img = pearl * (.62 + .44 * np.clip(crisp, 0, 1))[..., None] + .10
            img = over(img, c["shine"], np.clip((crisp - .62) * 1.7, 0, .85))
            img = over(img, c["shade"], np.clip((.40 - crisp) * 2.2, 0, .75))
        thin = nd.gaussian_filter((line | line2).astype("f4"), 1.0)
        img = over(img, c["shine"], np.clip(thin * .20, 0, .20))
        # The clean highlights lie on top of the facets.
        img = over(img, c["shine"], cut(light, .945, .008) * figure * .92)
    else:
        img = fill(material, value, c)

    if material == "brick":
        n = t.broad
        u = np.where(figure, xx + n[..., 0] * 46, xx)
        v = np.where(figure, yy - n[..., 1] * 30, yy)
        ju, num, tl, br = bricks(u, v, 118, 52)
        jf, num2, tl2, br2 = bricks(xx + 34, yy - (1 - .180) * S, 176, 73, 5)
        joint, num = np.where(figure, ju, jf), np.where(figure, num, num2)
        tl, br = np.where(figure, tl, tl2), np.where(figure, br, br2)
        img = img * (.80 + .36 * num)[..., None]
        img = over(img, c["shine"], (tl < 9) * .30 * all_)
        img = over(img, c["line"], (br < 9) * .34 * all_)
        speck = nd.gaussian_filter(np.random.default_rng(2).normal(size=(S, S)), 2.4)
        img = over(img, c["line"], soft(speck / speck.std(), 1.9, 2.3) * .5)
        mortar = np.where(value[..., None] > .43, rgb("d9c3ac"), rgb("9c8270"))
        img = over(img, mortar, soft(5.2 - joint, -.8, .8))
    if material == "iron":
        r = np.random.default_rng(4)
        dent = nd.gaussian_filter(r.normal(size=(S, S)), 20)
        dent /= dent.std()
        img = over(img, c["light"], soft(dent, 1.3, 1.6) * .10)
        img = over(img, c["deep"], soft(-dent, 1.3, 1.6) * .16)
    if material == "bronze":
        r = np.random.default_rng(6)
        age = nd.gaussian_filter(r.normal(size=(S, S)), 30)
        age /= age.std()
        low = np.where(figure, soft(.46 - light, 0, .16), 0)
        img = over(img, rgb("4f9c86"), low * soft(age, -.1, .35) * .62)

    # Two slanted reflections on the polished ones
    slant = xx / S + (yy / S) * .62
    gloss = {"brick": 0, "iron": .16, "bronze": .42}.get(material, .82)
    base = 1.0
    for a, b in ((.0, .050), (.105, .185)):
        band = soft(slant - (base + a), 0, .0016) * soft((base + b) - slant, 0, .0016)
        img = over(img, c["shine"], band * front * gloss)
        img = over(img, c["shine"], band * slab * ~figure * gloss * .8)

    # Shadow of the statue on the plinth, and under the slab
    under = front & (h > .163)
    img = over(img, c["deep"], under * .55)

    rivets = []
    if material == "iron":
        for x, y in ((.122, .146), (.878, .146), (.100, .062), (.900, .062)):
            d = np.hypot(xx / S - x, h - y)
            img = over(img, c["shade"], soft(.0150 - d, -.0006, .0006))
            img = over(img, c["light"], soft(.0108 - np.hypot(xx / S - x + .0022, h - y - .0026), -.0006, .0006))
            img = over(img, c["shine"], soft(.0042 - np.hypot(xx / S - x + .0045, h - y - .0050), -.0006, .0006))
            rivets.append(np.abs(d - .0150) < .0018)

    # Lines inside are a darker tone of the material. Only the outline is ink.
    img = over(img, c["line"] * .28 + c["deep"] * .72, t.crease * .85 * figure)
    img = over(img, c["line"] * .62 + c["deep"] * .38, tidy(nd.distance_transform_edt(~t.edge) <= 5 * t.near ** .5, 4.5 * t.near) * .92 * figure)
    line = np.zeros((S, S), "f4")
    for r in rivets:
        line = np.maximum(line, r.astype("f4"))
    border = figure & (nd.distance_transform_edt(figure) <= 4)
    line = np.maximum(line, border.astype("f4"))
    for p in (slab, front):
        line = np.maximum(line, ((nd.distance_transform_edt(p) <= 5) & p & ~figure).astype("f4"))
    img = over(img, c["line"], np.clip(line, 0, 1))
    outer = grow(all_, 8)
    img = np.where((outer & ~all_)[..., None], c["line"], img)

    alpha = outer.astype("f4")
    if material in STARS:
        # Where the light catches: the brightest spots, away from each other
        spots = nd.gaussian_filter(np.where(figure, light, 0), 14) + .10 * (1 - yy / S)
        for r in STARS[material]:
            y, x = np.unravel_index(np.argmax(spots), spots.shape)
            spots[(yy - y) ** 2 + (xx - x) ** 2 < 420 ** 2] = -1
            dx, dy = np.abs(xx - x), np.abs(yy - y)
            star = (dx / r) ** .55 + (dy / (r * 1.25)) ** .55
            near = np.exp(-(dx ** 2 + dy ** 2) / (r * .62) ** 2) * .45
            a = np.maximum(soft(1.02 - star, 0, .05), near)
            img = over(img, rgb("ffffff"), a)
            alpha = np.maximum(alpha, a)
            img = np.where((a > 0)[..., None] & ~outer[..., None], 1., img)
    out = np.dstack([np.clip(img, 0, 1) * alpha[..., None], alpha])
    small = out.reshape(S // 3, 3, S // 3, 3, 4).mean((1, 3))
    if material in GLOW:
        edge = np.minimum(np.minimum(*np.mgrid[0:S // 3, 0:S // 3]), S // 3 - 1 - np.maximum(*np.mgrid[0:S // 3, 0:S // 3]))
        a = nd.gaussian_filter(small[..., 3], 15) * GLOW[material] * soft(edge.astype("f4"), 0, 22)
        halo = c["light"] if material != "opal" else rgb("d9c8ff")
        a = a * (1 - small[..., 3])
        small = small + np.dstack([halo * a[..., None], a])
    a = small[..., 3:]
    return Image.fromarray((np.dstack([np.where(a > 0, small[..., :3] / np.maximum(a, 1e-6), 0), a]).clip(0, 1) * 255 + .5).astype("u1"), "RGBA")


def sheet(images, columns, size=220, ground=(12, 12, 13)):
    out = Image.new("RGB", (columns * (size + 12) + 12, -(-len(images) // columns) * (size + 12) + 12), ground)
    for i, im in enumerate(images):
        im = im.resize((size, size), Image.LANCZOS)
        out.paste(im, (12 + i % columns * (size + 12), 12 + i // columns * (size + 12)), im)
    return out


def job(name):
    t = Trace(name)
    out = []
    for m in MATERIALS:
        im = paint(name, m, t)
        im.save(ART / f"trophy-{name}-{m}.webp", quality=84, alpha_quality=92, method=6)
        out.append(im.resize((220, 220), Image.LANCZOS))
    return out


if __name__ == "__main__":
    ART.mkdir(parents=True, exist_ok=True)
    names = sys.argv[1:] or sorted(p.stem for p in TRACED.glob("*.npz"))
    with Pool(min(8, len(names))) as pool:
        rows = pool.map(job, names, chunksize=1)
    sheet([im for row in rows for im in row], len(MATERIALS)).save(TRACED / "sheet.png")
