# This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
# If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
# Copyright Abdeen Industries.
"""Draws statues for the trophies with OpenAI's image model, each alone on a transparent ground. place.py puts them on their plinth.

    draw.py change squat "The bar is lower on the back."     the statue again with that change, three tries
    draw.py new boxer "a boxer. The left arm punches."       a new statue from words, three tries
    draw.py materials squat build/trophies/tries/squat-2.png     the try that was picked, in all ten materials

The tries are in emerald and end up in build/trophies/tries, the materials in build/trophies/drawings. With --dry it shows what would be
sent, and sends nothing. For a new statue, --kind says what it is: figure, bust, part (of a body) or thing. --view says from where it is
seen: front, side or back. A statue that is no whole figure also belongs in KINDS, and in RISING in place.py if it has no feet to stand on.

The key is the OPENAI_API_KEY of the shell that starts this, and is never printed or saved. Drawing costs money.
"""
import argparse, base64, os, re, shutil, sys, time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import requests

ROOT = Path(__file__).resolve().parents[2]
TRIES = ROOT / "build" / "trophies" / "tries"
DRAWINGS = ROOT / "build" / "trophies" / "drawings"
URL = "https://api.openai.com/v1/images/"
MODEL = "gpt-image-2.6-sunburst"
FIRST = "emerald"                                         # what every statue is drawn in first
KINDS = {**dict.fromkeys(("back", "core", "curl", "press", "raise", "shoulders", "victory"), "bust"),
         **dict.fromkeys(("calves", "chest", "legs"), "part"),
         **dict.fromkeys(("arms", "barbell", "cable", "dumbbell", "flame", "kettlebell", "machine"), "thing")}
FROM_BEHIND = {"back", "pullup", "pulldown"}

USE = ("Use: one achievement trophy for a fitness app, shown small on a dark screen. Original artwork, in the look of polished 2D "
       "mobile-game reward art.")
FIGURE = ("The figure is stylized like a small award statuette: simplified, athletic and powerful, with the heavy build of a strong man. It "
          "has an egg-shaped head with no face, no ears and no hair; a short, thick neck; wide, square shoulders; a thick, straight waist; "
          "and blocky fists, each one compact block of a few flat facets with no separate fingers. The torso tapers in straight lines from "
          "the wide shoulders to the hips, with no pinched waist and no curve at the hips. The whole figure is angular, like a statue cut "
          "from stone with a chisel: its outline is made of straight segments that meet in clear corners, and its muscles are a few big "
          "shapes made of flat planes with firm edges, never soft, smooth or inflated. ")
# Rounded muscles with a gloss on them gave every chest two shiny balls, so the words insist that it is flat.
VIEW = {"front": ("The chest is two wide, shallow, squared slabs that meet in one straight line down the middle: nothing on the chest is "
                  "round, bulging or ball-shaped. "),
        "side": ("Seen from the side, the chest is one flat, shallow plate that does not stick out: the front of the torso runs in one "
                 "nearly straight line from the neck down to the belly. Seen from the side the figure is still heavy and muscular: its torso "
                 "is deep from the chest to the back, its upper arm is about as thick as its head is wide, and its thighs are thick. "),
        "back": ""}
STATUE = "It is a statue, not a person: no face, no hair, no clothing, no skin color and no small anatomical details."
BODY = {"figure": "Its feet are simple, with no toes. It is sturdy, about six heads tall, never thin and never a caricature. " + STATUE,
        "bust": "It is sturdy, never thin and never a caricature. " + STATUE,
        "part": ("It is stylized like a part of a small award statuette: simplified and powerful. Its muscles are a few big, simple shapes with "
                 "flat planes and firm edges, like carved stone, never inflated like balloons. It is a statue, not a person: no skin color and "
                 "no small anatomical details."),
        "thing": "Its forms are big, simple and rounded, with no small details."}
GROUND = {"figure": "What touches the ground touches one level line at the bottom, as if on an unseen floor.",
          "bust": "The bust ends at the waist in one straight, level cut along the bottom of the statue.",
          "part": "It ends in one straight, level cut along the bottom of the statue.",
          "thing": "It stands on one level line at the bottom, as if on an unseen floor."}

METAL = "Smooth, polished metal with broad, soft reflections: no facets and no texture. The forms stay firm and flat-sided under the polish."
# A gem's name can end up in the picture as a gemstone where the head belongs, so the words say what the head stays.
GEM = ("Cut crystal: large, flat, soft-edged facets in slightly lighter and slightly darker shades lie across the whole statue like the faces "
       "of a cut gem, with a few bright white glints where facets meet. The facets lie on the forms and never replace them{head}.")
HEAD = ": the head is still a smooth egg-shaped head of the same crystal, not a gemstone"
# What it is, the color of its lines, and how it is shown
MATERIALS = {
    "copper": ("polished copper, a warm orange-brown", "a very dark red-brown", METAL),
    "iron": ("dark gray cast iron with a dull sheen", "a near-black blue-gray", METAL),
    "bronze": ("polished bronze, a warm golden brown", "a very dark brown", METAL),
    "silver": ("polished silver, in cool light grays and white", "a dark slate gray", METAL),
    "gold": ("polished gold, in rich warm yellows with amber in the shadows", "a dark brown", METAL),
    "diamond": ("diamond, a clear, icy pale blue that goes to white in the light", "a deep blue", GEM),
    "emerald": ("emerald, a bright, saturated green", "a very dark green", GEM),
    "ruby": ("ruby, a bright, saturated red", "a very dark red", GEM),
    "amethyst": ("amethyst, a bright, saturated purple", "a very dark purple", GEM),
    "opal": ("opal, milky and pearly, its color flowing softly across the statue from warm yellow through pink and lilac to sky blue",
             "a soft, dark violet", "Polished opal with a fine glitter inside: no hard facets."),
}
FROM_FRONT = "seen straight from the front at eye level, with no perspective"
FLAT = "drawn flat at eye level, like a cutout, with no perspective and no foreshortening"
STYLE = ("Style: a flat 2D illustration with a clean vector look, " + FROM_FRONT + ". One bold, "
         "even outline in {ink} runs around the whole silhouette; it is never black. Inside the silhouette there are only a few lines in "
         "that same color: where one part passes in front of another, and where the largest muscle groups meet. No hatching, no fine "
         "anatomy, no veins, no small abdominal boxes. Form comes from smooth cel shading in three or four tones of the material, lit from "
         "the upper left: a broad light side, a soft shadow side, broad soft highlights along the upper left edges of the forms, and two "
         "or three small, crisp white glints. No round, ball-like highlights.")
CLEAR = "The background is fully transparent, with clean alpha edges and no halo or fringe."
WITHOUT = ("\n\nLeave out: any plinth, base, stand or floor; cast shadows; glow, sparkles or rays around the statue; text, numbers and logos; "
           "borders and frames; any second object.")
KEEP = ("Image 1 is this trophy's statue. Draw it again with the changes described below. Everything that is not named there stays exactly "
        "as it is in image 1: the pose, the proportions, the outline, the size and place in the image, the material and the drawing style.")
SAME = ("Image 1 is this trophy's statue. Draw the same statue again: the same pose, the same proportions, the same outline, the same size "
        "and place in the image, and the same drawing style. Change only what it is made of. Where the background shows through between "
        "its parts in image 1, it shows through in the same places: nothing fills those gaps.")
FLAT_CHEST = (" The chest stays flat and squared, as in image 1: shallow plates with straight edges, never rounded pads, and no round "
              "highlight on it.")


def chest(statue):
    kind = KINDS.get(statue, "figure")
    return FLAT_CHEST if statue == "chest" or kind in ("figure", "bust") and statue not in FROM_BEHIND else ""


def material(name, kind):
    stuff, _, shown = MATERIALS[name]
    whole = kind in ("figure", "bust")
    return (f"Material: the whole statue is one solid piece of {stuff}{', and so is everything it holds' if whole else ''}. "
            + shown.format(head=HEAD if whole else ""))


def style(name, view="front"):
    return STYLE.replace(FROM_FRONT, FROM_FRONT if view == "front" else FLAT).format(ink=MATERIALS[name][1])


def new(what, kind, view):
    body = (FIGURE + VIEW[view] if kind in ("figure", "bust") else "") + BODY[kind]
    return "\n\n".join([USE, f"Subject: a statue of {what} {body}", material(FIRST, kind), style(FIRST, view),
                        "Composition: the statue alone, centered in a square image, as large as fits with a small margin on every side. "
                        f"{GROUND[kind]} {CLEAR}{WITHOUT}"])


def change(statue, what):
    return "\n\n".join([USE, KEEP + chest(statue), "Changes: " + what, material(FIRST, KINDS.get(statue, "figure")),
                        style(FIRST, "back" if statue in FROM_BEHIND else "front"), f"Composition: the statue alone, where it is in image 1. {CLEAR}{WITHOUT}"])


def again(statue, name):
    return "\n\n".join([USE, SAME + chest(statue), material(name, KINDS.get(statue, "figure")), style(name),
                        f"Composition: the statue alone, exactly where it is in image 1. {CLEAR}{WITHOUT}"])


def ask(prompt, image, files):
    """Saves the pictures of one request, and returns what is worth saying about it."""
    head = {"Authorization": "Bearer " + os.environ["OPENAI_API_KEY"].strip()}
    body = {"model": MODEL, "prompt": prompt, "size": "1024x1024", "quality": "high", "n": len(files), "background": "transparent", "output_format": "png"}
    problem = ""
    for wait in (0, 15, 30, 60, 120):
        time.sleep(wait)
        try:
            if image:
                r = requests.post(URL + "edits", headers=head, data=body, files=[("image[]", ("statue.png", image, "image/png"))], timeout=(30, 1200))
            else:
                r = requests.post(URL + "generations", headers=head, json=body, timeout=(30, 1200))
        except requests.RequestException as e:
            problem = type(e).__name__
            continue
        if r.status_code == 200:
            for file, one in zip(files, r.json()["data"], strict=True):
                file.write_bytes(base64.b64decode(one["b64_json"]))
            return f"{files[0].stem} is drawn"
        # An answer can repeat the key.
        problem = f"{r.status_code} " + re.sub(r"sk-\S+", "sk-…", r.text)[:300]
        if r.status_code not in (429, 500, 502, 503, 504) or "insufficient_quota" in r.text:
            break
    return f"{files[0].stem} FAILED: {problem}"


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("what", choices=("new", "change", "materials"))
    p.add_argument("statue")
    p.add_argument("how", help="the words, or the picture that was picked")
    p.add_argument("--kind", choices=BODY, default="figure")
    p.add_argument("--view", choices=VIEW, default="front")
    p.add_argument("--dry", action="store_true")
    a = p.parse_args()
    if not re.fullmatch("[a-z]+", a.statue):
        sys.exit("A statue's name is one lowercase word, as in Statue.")
    source = {"new": None, "change": DRAWINGS / f"{a.statue}-{FIRST}.png", "materials": Path(a.how)}[a.what]
    if source and not source.exists():
        sys.exit(f"There is no {source}")
    image = source.read_bytes() if source else None
    if a.what == "materials":
        work = [(again(a.statue, m), image, [DRAWINGS / f"{a.statue}-{m}.png"]) for m in MATERIALS if m != FIRST]
    else:
        # Earlier tries stay, so that they can be compared.
        used = [int(f.stem.split("-")[1]) for f in TRIES.glob(f"{a.statue}-*.png")]
        files = [TRIES / f"{a.statue}-{max(used, default=0) + i}.png" for i in (1, 2, 3)]
        work = [(new(a.how, a.kind, a.view) if a.what == "new" else change(a.statue, a.how), image, files)]
    if a.dry:
        for prompt, _, files in work:
            print(f"{', '.join(f.name for f in files)}\n\n{prompt}\n")
        return
    if not os.environ.get("OPENAI_API_KEY", "").strip():
        sys.exit("OPENAI_API_KEY is not set in this shell.")
    for folder in (TRIES, DRAWINGS):
        folder.mkdir(parents=True, exist_ok=True)
    if a.what == "materials" and source.resolve() != (DRAWINGS / f"{a.statue}-{FIRST}.png").resolve():
        shutil.copyfile(source, DRAWINGS / f"{a.statue}-{FIRST}.png")
    with ThreadPoolExecutor(9) as pool:
        said = list(pool.map(lambda w: ask(*w), work))
    print("\n".join(said))
    if any("FAILED" in s for s in said):
        sys.exit(1)


if __name__ == "__main__":
    main()
