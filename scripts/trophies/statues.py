# This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
# If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
# Copyright Abdeen Industries.
"""Every statue: who stands there, and what they hold."""
from trace import *

OUT = Path(__file__).parents[2] / "build" / "trophies"
both = lambda f: {1: f(1), -1: f(-1)}
ALL = {}


def statue(f):
    ALL[f.__name__.strip("_")] = f
    return f


def cut(o, at, normal):
    """Remove what lies beyond a plane, and close the cut. In the figure's decimeters."""
    bm = bmesh.new()
    bm.from_mesh(o.data)
    n = np.asarray(normal, float)
    r = bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=to_blender(at).tolist(), plane_no=(n[0], -n[2], n[1]), clear_outer=True)
    bmesh.ops.holes_fill(bm, edges=[x for x in r["geom_cut"] if isinstance(x, bmesh.types.BMEdge)], sides=0)
    bm.to_mesh(o.data)
    return o


def spot(name, at, **how):
    """Where a point of the resting body ends up in a pose."""
    _, _, _, (R, T) = pose(BODY, **how)
    return R[name] @ np.asarray(at, float) + T[name]


def stand(wide=1.6, out=.3, back=0., height=9.75):
    return dict(hips=(0, height, back), feet=both(lambda s: Foot((s * wide, ANKLE, 0), toes=(s * out, 0, 1), knee=(s * .35, 0, 1))))


# Holding a bar that runs from side to side, or something that runs from front to back
def across(at, wide, fingers, palm, elbow=None):
    return both(lambda s: Hold(np.asarray(at, float) + [s * wide, 0, 0], fingers, palm, elbow=None if elbow is None else (s * elbow[0], *elbow[1:])))


# MARK: Muscle groups

@statue
def chest():
    """Modeled by hand: a torso without arms and head."""
    parts = [lathe([(0, 1.50), (1.2, 1.52), (2.4, 1.85), (3.6, 2.28), (4.8, 2.40), (5.6, 2.0), (6.0, 1.2)], (0, 0, 0), Y)]
    for v in parts[0].data.vertices:
        v.co.y *= .58                                           # flatter from front to back
    for s in (1, -1):
        parts += [box((s * 1.00, 4.62, .98), (2.20, 1.86, 1.05), euler(-8, 0, s * 4), bevel=.42, segments=6), ball((s * 2.02, 4.95, 0), (.80, 1.12, .95), (0, 0, s * 12))]
        parts += [box((s * .50, y, .92), (.98, .74, .50), bevel=.22, segments=5) for y in (3.12, 2.34, 1.56)]
        parts += [box((s * .46, .60, .80), (.88, 1.10, .42), euler(0, 0, s * -12), bevel=.20, segments=5)]
        parts += [ball((s * 1.42, y, .52), (.42, .34, .40), (0, 0, s * 28)) for y in (3.10, 2.45)]
    o = clay(parts, 16)
    cut(o, (0, .12, 0), (0, -1, 0))
    return [(o, 1)], dict(rise=0, wide=.74)


@statue
def back():
    o, _, _ = athlete(flex=(1, -1), hips=(0, 9.9, 0), spine=((-3, 0, 0),) * 3, hands=both(lambda s: Aim((s, .12, -.05), (-s * .30, 1, .12), fingers=(-s * .5, .85, 0), palm=(-s * .85, -.5, 0), curl=1)))
    cut(o, (0, 9.75, 0), (0, -1, 0))
    return [(o, 1)], dict(turn_=180, rise=0)


@statue
def shoulders():
    """Modeled by hand: a bust."""
    v, q = head_shape()
    parts = [lathe([(-.6, 1.9), (1.2, 2.2), (2.6, 2.35), (3.5, 1.9), (3.9, 1.2)], (0, 0, 0), Y)]
    for x in parts[0].data.vertices:
        x.co.y *= .58
    for s in (1, -1):
        parts += [box((s * 1.00, 1.92, .92), (2.20, 1.86, 1.05), euler(-8, 0, s * 4), bevel=.42, segments=6),
                  ball((s * 2.75, 2.35, 0), (1.20, 1.42, 1.18), (0, 0, s * 14)), tube([(s * 2.85, 1.9, 0), (s * 3.10, .5, 0), (s * 3.15, -.8, 0)], [1.02, 1.0, .92]),
                  tube([(s * .30, 4.45, -.1), (s * 1.05, 3.72, -.1), (s * 2.35, 3.02, -.05)], [.55, .62, .60])]
    parts += [tube([(0, 3.0, -.1), (0, 4.1, 0), (0, 5.0, .12)], [1.0, .82, .78]), add("head", v * 1.08 + [0, 4.95, -.1], q)]
    o = clay(parts, 14)
    cut(o, (0, .10, 0), (0, -1, 0))
    return [(o, 1)], dict(rise=0, wide=.80)


@statue
def arms():
    """Modeled by hand: the upper arm lies on the plinth, the fist comes over it."""
    upper = [tube([(3.3, 1.25, 0), (1.6, 1.12, 0), (-.4, 1.0, 0), (-2.05, 1.05, 0)], [1.28, 1.16, 1.02, .92]), ball((.35, 1.95, .12), (1.72, 1.22, 1.06), (0, 0, -4)),
             ball((2.9, 1.65, 0), (1.25, 1.30, 1.12)), ball((-2.05, 1.12, 0), (.98, 1.05, .92))]
    fore = [tube([(-2.15, 1.2, .12), (-2.0, 2.6, .2), (-1.35, 4.1, .25), (-.62, 5.05, .25)], [.92, 1.12, .86, .62]), ball((-2.02, 2.5, .2), (.98, 1.45, .92), (0, 0, -12))]
    hand = [box((.38, 5.18, .30), (1.75, 1.34, 1.30), turn(Z, -16), bevel=.42, segments=5), ball((.05, 4.72, .80), (.78, .34, .38), (0, 0, -20))]
    o = clay([clay(upper, 10), clay(fore, 8), *hand], 7)
    cut(o, (3.35, 0, 0), (1, 0, 0))
    cut(o, (0, .10, 0), (0, -1, 0))
    return [(o, 1)], dict(rise=0, wide=.80)


@statue
def core():
    """Hands behind the head, which shows the stomach best."""
    o, j, _ = athlete(hips=(0, 9.9, 0), spine=((-1, 0, 0),) * 3, neck=(6, 0, 0), hands=both(lambda s: Aim((s * .80, .60, .12), (-s * .72, .42, -.50), fingers=(-s * .9, .1, -.3), palm=(-s * .3, 0, 1), curl=.4)))
    cut(o, (0, 9.05, 0), (0, -1, 0))
    return [(o, 1)], dict(rise=0)


@statue
def legs():
    """One bent leg, the counterpart of the flexed arm."""
    how = dict(hips=(0, 6.9, -3.3), feet={1: Foot((1.2, ANKLE, 0), toes=(.05, 0, 1), knee=(.1, .4, 1)), -1: Aim((-1, .9, -.6), (-1, .9, -.6))},
               hands=both(lambda s: Aim((s, 1, 0), (0, 1, 0))))
    o, j, _ = athlete(**how)
    along = unit(j[1]["knee"] - j[1]["hip"])
    cut(o, j[1]["hip"] + along * 1.15, -along)
    return [(o, 1)], dict(turn_=68, rise=4, wide=.8)


@statue
def calves():
    o, j, _ = athlete(hips=(0, 10.7, 0), feet=both(lambda s: Foot((s * 1.15, 1.75, 0), toes=(s * .22, -.75, .8), knee=(s * .2, 0, 1), up=(0, .8, .75))))
    cut(o, (0, 7.2, 0), (0, 1, 0))
    return [(o, 1)], dict(turn_=152, rise=3, wide=.8)


# MARK: Equipment

@statue
def barbell_():
    return [(join(barbell((0, 2.3, 0), half=4.7, grip=2.75, r=.2, sleeve=.33, plates=((2.3, .62), (2.3, .62), (1.55, .45)))), 2)], dict(turn_=24, rise=7)


@statue
def dumbbell_():
    c = np.array([0, 1.2, 0])
    parts = [lathe([(-1.35, .27), (-.7, .31), (0, .33), (.7, .31), (1.35, .27)], c, X)]
    for s in (1, -1):
        parts.append(lathe([(x, y) for x, y in ((0, .95), (.14, 1.30), (1.45, 1.30), (1.62, 1.08), (1.62, .7), (1.55, .62))], c + [s * 1.15, 0, 0], (s, 0, 0), 6))
    return [(join(parts), 2)], dict(turn_=26, rise=10, wide=.88)


@statue
def kettlebell_():
    return [(join(kettlebell((0, 1, 0), size=1.)), 2)], dict(turn_=20, rise=6)


@statue
def cable():
    """A lat bar hanging from the pulley of its station."""
    frame = [box((s * 3.0, 3.2, 0), (.62, 6.4, .8), bevel=.1) for s in (1, -1)] + [box((0, 6.6, 0), (7.1, .66, 1.0), bevel=.1)] + \
            [box((s * 3.0, .18, 0), (1.3, .36, 1.8), bevel=.08) for s in (1, -1)]
    arm = box((0, 5.95, .52), (.56, 1.3, .18), bevel=.06)
    wheel = lathe([(-.24, .35), (-.24, 1.0), (-.10, .84), (.10, .84), (.24, 1.0), (.24, .35)], (0, 5.4, 0), Z, 72)
    axle = rod((0, 5.4, -.62), (0, 5.4, .78), .2)
    rope = rod((0, 4.7, 0), (0, 3.6, 0), .13)
    link = tube([(0, 3.72, 0), (.30, 3.38, 0), (0, 3.04, 0), (-.30, 3.38, 0)], .13, closed=True)
    bar = [link] + [rod((s * -.05, 2.75, 0), (s * 1.35, 2.75, 0), .19) for s in (1, -1)] + [rod((s * 1.32, 2.76, 0), (s * 2.1, 1.95, 0), .28) for s in (1, -1)] + \
          [box((0, 2.86, 0), (.5, .55, .5), bevel=.08)]
    return [(join(frame), 2), (wheel, 3), (arm, 4), (axle, 5), (rope, 6), (join(bar), 7)], dict(turn_=0, rise=4, wide=.74)


@statue
def machine():
    """A weight stack with its pin."""
    frame = [box((s * 2.05, 3.3, 0), (.34, 6.6, .5), bevel=.06) for s in (1, -1)] + [box((0, 6.5, 0), (4.44, .5, .7), bevel=.08), box((0, .16, 0), (4.44, .32, 1.2), bevel=.06)]
    rods = [rod((s * .95, .3, 0), (s * .95, 6.3, 0), .10) for s in (1, -1)] + [rod((0, 4, 0), (0, 6.3, 0), .09)]
    low = [box((0, .56 + .44 * i, 0), (3.4, .40, 1.3), bevel=.05) for i in range(4)]
    up = [box((0, 3.1 + .44 * i, 0), (3.4, .40, 1.3), bevel=.05) for i in range(4)]
    pin = lathe([(0, .16), (.35, .16), (.35, .28), (.62, .28), (.7, .2)], (0, 3.1, .6), Z, 40)
    return [(join(frame), 2), (join(rods), 3), (join(low), 4), (join(up), 4), (pin, 5)], dict(turn_=0, rise=6, wide=.66)


@statue
def handstand():
    how = dict(hips=(0, 10.35, 0), tilt=turn(Z, 180) @ euler(-3), neck=(-22, 0, 0), head=(-14, 0, 0))
    hands = both(lambda s: Hold((-s * 1.9, .42, .1), (-s * .25, 0, 1), (0, -1, 0), curl=.05, grip=False, elbow=(-s, 0, -.6)))
    feet = {1: Aim((-.75, .72, .12), (.35, 1, -.10), fingers=(.45, .9, .2), palm=(-.8, .4, -.3)), -1: Aim((.62, .8, .10), (.95, .10, -.10), fingers=(.98, .2, .2), palm=(.2, .95, 0))}
    o, _, _ = athlete(**how, hands=hands, feet=feet)
    return [(o, 1)], dict(rise=3)


# MARK: Training as a whole

@statue
def victory():
    how = dict(hips=(0, 9.8, 0), spine=((-3, 0, 0),) * 3, head=(-4, 0, 0))
    o, _, _ = athlete(flex=(1, -1), **how, hands=both(lambda s: Aim((s, .16, .10), (-s * .34, 1, .10), fingers=(-s * .55, .85, .1), palm=(-s * .85, -.5, 0), curl=1)))
    cut(o, (0, 9.75, 0), (0, -1, 0))
    return [(o, 1)], dict(rise=1)


# MARK: Lifts

@statue
def bench():
    t = euler(-90)
    how = dict(hips=(0, 4.9, 0), tilt=t, spine=((-4, 0, 0),) * 3, feet=both(lambda s: Foot((s * 2.0, ANKLE, 4.1), toes=(s * .3, 0, 1), knee=(s * .5, 1, .6))))
    bar = np.array([0, 10.3, -3.75])
    o, _, _ = athlete(**how, hands=across(bar, 3.2, (0, .95, -.3), (0, .3, 1), (1, -.3, .4)))
    seat = [box((0, 3.62, -2.5), (2.6, .62, 9.4), bevel=.2)] + [box((0, 1.7, z), (.5, 3.4, .5), bevel=.05) for z in (.9, -5.6)] + [box((0, .2, z), (3.2, .4, .6), bevel=.06) for z in (.9, -5.6)]
    return [(o, 1), (join(seat), 3), (join(barbell(bar, half=6.0, grip=4.4, plates=((2.2, .55), (2.2, .55)))), 2)], dict(turn_=58, rise=8)


@statue
def pushup():
    how = dict(hips=(0, 4.0, 0), tilt=euler(76), neck=(-14, 0, 0), head=(-12, 0, 0),
               feet=both(lambda s: Foot((s * .9, 1.45, -8.25), toes=(0, -1, .12), knee=(0, -1, .2), up=(0, .12, 1))))
    o, _, _ = athlete(**how, hands=both(lambda s: Hold((s * 2.7, .40, 4.0), (s * .1, 0, 1), (0, -1, 0), curl=.05, grip=False, elbow=(s, .2, -.8))))
    return [(o, 1)], dict(turn_=68, rise=8)


@statue
def squat():
    how = dict(hips=(0, 6.0, -2.0), tilt=euler(18), spine=((2, 0, 0), (0, 0, 0), (0, 0, 0)), neck=(-8, 0, 0), head=(-10, 0, 0),
               feet=both(lambda s: Foot((s * 2.3, ANKLE, 0), toes=(s * .5, 0, 1), knee=(s * .6, 0, 1))))
    bar = spot("Spine2", (0, 14.75, -1.25), **how)
    o, _, _ = athlete(**how, hands=across(bar, 4.1, (0, .8, -.6), (0, .6, .8), (.8, -1, 0)))
    return [(o, 1), (join(barbell(bar, half=6.7, grip=5.0, plates=((2.1, .5), (2.1, .5)))), 2)], dict(rise=3)


@statue
def deadlift():
    how = dict(hips=(0, 5.9, -2.5), tilt=euler(50), spine=((-2, 0, 0),) * 3, neck=(-18, 0, 0), head=(-18, 0, 0),
               feet=both(lambda s: Foot((s * 1.5, ANKLE, 0), toes=(s * .3, 0, 1), knee=(s * .35, 0, 1))))
    bar = np.array([0, 2.75, 1.0])
    o, _, _ = athlete(**how, hands=across(bar, 3.35, (0, -1, 0), (0, 0, -1), (.6, 0, -1)))
    return [(o, 1), (join(barbell(bar, half=6.3, grip=4.3, plates=((2.3, .55), (2.3, .55)))), 2)], dict(rise=6)


@statue
def press():
    how = dict(hips=(0, 9.8, 0), spine=((-3, 0, 0),) * 3, head=(-4, 0, 0))
    bar = np.array([0, 19.0, .35])
    o, _, _ = athlete(**how, hands=across(bar, 3.1, (0, 1, -.15), (0, .15, 1), (1, -.4, .2)))
    cut(o, (0, 9.7, 0), (0, -1, 0))
    return [(o, 1), (join(barbell(bar, half=6.0, grip=4.3, plates=((1.8, .5), (1.8, .5)))), 2)], dict(rise=2)


@statue
def snatch():
    how = dict(hips=(0, 5.6, -1.6), tilt=euler(16), neck=(-6, 0, 0), head=(-8, 0, 0),
               feet=both(lambda s: Foot((s * 2.5, ANKLE, 0), toes=(s * .55, 0, 1), knee=(s * .7, 0, 1))))
    top = spot("Spine2", (0, 14, .2), **how)
    bar = np.array([0, top[1] + 4.7, top[2] - .5])
    o, _, _ = athlete(**how, hands=across(bar, 4.3, (.0, 1, -.3), (0, .3, 1), (1, -.4, -.3)))
    return [(o, 1), (join(barbell(bar, half=6.9, grip=5.3, plates=((2.1, .5), (2.1, .5)))), 2)], dict(rise=3)


@statue
def pullup():
    how = dict(hips=(0, 8.7, 0), tilt=euler(-6), spine=((-3, 0, 0),) * 3, head=(-10, 0, 0),
               feet=both(lambda s: Foot((s * .55, 2.7, -3.6), toes=(0, -1, -.3), knee=(s * .15, 0, 1), up=(0, -.3, 1))))
    bar = np.array([0, 14.9, .75])
    o, _, _ = athlete(**how, hands=across(bar, 3.35, (0, 1, -.1), (0, .1, 1), (.75, -1, 0)))
    frame = [rod((-5.5, bar[1], .75), (5.5, bar[1], .75), .17)] + [box((s * 5.35, bar[1] / 2 - .1, .75), (.42, bar[1] + .9, .5), bevel=.05) for s in (1, -1)] + [box((s * 5.35, .16, .75), (.9, .32, 3.2), bevel=.06) for s in (1, -1)]
    return [(o, 1), (frame[0], 2), (join(frame[1:]), 3)], dict(turn_=180, rise=1)


@statue
def row():
    how = dict(hips=(0, 7.9, -2.0), tilt=euler(58), spine=((-3, 0, 0),) * 3, neck=(-14, 0, 0), head=(-12, 0, 0),
               feet=both(lambda s: Foot((s * 1.5, ANKLE, 0), toes=(s * .25, 0, 1), knee=(s * .3, 0, 1))))
    bar = spot("Spine", (0, 11.9, 1.9), **how)
    o, _, _ = athlete(**how, hands=across(bar, 2.7, (0, -1, 0), (0, 0, -1), (.45, 1, -.3)))
    return [(o, 1), (join(barbell(bar, half=5.6, grip=3.9, plates=((1.95, .5), (1.95, .5)))), 2)], dict(turn_=48, rise=5)


@statue
def curl():
    how = dict(hips=(0, 9.8, 0))
    hold = {1: Hold((2.9, 10.6, 3.0), (.1, .15, 1), (-.05, 1, -.2), elbow=(.5, -1, -.8)), -1: Hold((-2.9, 14.2, 2.4), (.1, 1, -.35), (0, -.35, -1), elbow=(-.3, -1, -.1))}
    o, _, _ = athlete(**how, hands=hold)
    cut(o, (0, 9.3, 0), (0, -1, 0))
    return [(o, 1), *[(join(dumbbell(hold[s].at, (1, 0, 0), 1.2)), 2) for s in (1, -1)]], dict(turn_=16, rise=3)


@statue
def raise_():
    how = dict(hips=(0, 9.8, 0))
    hold = both(lambda s: Hold((s * 6.9, 14.0, 1.6), (s, .02, .15), (0, -1, 0), elbow=(0, .1, -1)))
    o, _, _ = athlete(**how, hands=hold)
    cut(o, (0, 9.3, 0), (0, -1, 0))
    return [(o, 1), *[(join(dumbbell(hold[s].at, (0, 0, 1), 1.35)), 2) for s in (1, -1)]], dict(rise=3)


@statue
def triceps():
    how = dict(hips=(0, 8.0, -1.2), tilt=euler(48), spine=((-2, 0, 0),) * 3, neck=(-14, 0, 0), head=(-10, 0, 0),
               feet={-1: Foot((-1.1, ANKLE, 2.3), toes=(0, 0, 1), knee=(0, .2, 1)), 1: Foot((1.1, .95, -3.4), toes=(.2, -.2, 1), knee=(0, 0, 1), up=(0, 1, .2))})
    chest_ = euler(42)
    far = Aim(chest_ @ np.array([.10, -1, -.16]), chest_ @ np.array([.02, -.93, -.42]), fingers=chest_ @ np.array([0, -.93, -.42]), palm=(-1, 0, 0), curl=1)
    knee = np.array([-1.5, 6.0, 1.9])
    hands = {1: far, -1: Hold(knee, (0, -.8, .5), (.2, -.6, -.9), curl=.3, grip=False, elbow=(-1, .2, -.3))}
    _, _, j, _ = pose(BODY, **how, hands=hands)
    o, _, _ = athlete(**how, hands=hands)
    return [(o, 1), (join(dumbbell(j[1]["grip"], (0, .55, .85), 1.35)), 2)], dict(turn_=72, rise=3)


@statue
def dips():
    how = dict(hips=(0, 8.4, 0), tilt=euler(14), neck=(-6, 0, 0),
               feet=both(lambda s: Foot((s * .55, 3.0, -4.2), toes=(0, -1, -.4), knee=(s * .1, 0, 1), up=(0, -.4, 1))))
    hold = both(lambda s: Hold((s * 2.95, 9.4, 1.0), (s * .35, -.85, .1), (-s * .8, -.45, 0), elbow=(s * .35, .3, -1)))
    o, _, _ = athlete(**how, hands=hold)
    bars = [rod((s * 2.95, 9.4, -3.2), (s * 2.95, 9.4, 3.2), .2) for s in (1, -1)]
    posts = [box((s * 2.95, 4.65, z), (.36, 9.3, .36), bevel=.05) for s in (1, -1) for z in (-2.7, 2.7)] + [box((s * 2.95, .16, 0), (.7, .32, 6.6), bevel=.05) for s in (1, -1)]
    return [(o, 1), (join(bars), 2), (join(posts), 3)], dict(turn_=30, rise=4)


@statue
def lunge():
    how = dict(hips=(0, 6.1, 0), feet={1: Foot((1.1, ANKLE, 3.7), toes=(.05, 0, 1), knee=(.1, .3, 1)), -1: Foot((-1.1, 1.55, -4.2), toes=(0, -.75, .6), knee=(-.1, -.7, 1), up=(0, .6, .75))})
    hold = both(lambda s: Hold((s * 2.95, 4.6, .3), (0, -1, 0), (-s, 0, 0), elbow=(s * .3, 0, -1)))
    o, _, _ = athlete(**how, hands=hold)
    return [(o, 1), *[(join(dumbbell(hold[s].at, (0, 0, 1), 1.3)), 2) for s in (1, -1)]], dict(turn_=62, rise=5)


@statue
def plank():
    how = dict(hips=(0, 3.55, 0), tilt=euler(85), neck=(-10, 0, 0), head=(-8, 0, 0),
               feet=both(lambda s: Foot((s * .8, 1.45, -8.4), toes=(0, -1, .12), knee=(0, -1, .2), up=(0, .12, 1))))
    o, _, _ = athlete(**how, hands=both(lambda s: Aim((s * .05, -1, .05), (-s * .15, -.02, 1), fingers=(-s * .1, 0, 1), palm=(-s, 0, 0), curl=1)))
    return [(o, 1)], dict(turn_=72, rise=8)


@statue
def crunch():
    how = dict(hips=(0, 1.2, 0), tilt=euler(-58), spine=((12, 0, 0), (14, 0, 0), (12, 0, 0)), neck=(4, 0, 0), head=(2, 0, 0),
               feet=both(lambda s: Foot((s * 1.15, ANKLE, 5.4), toes=(s * .1, 0, 1), knee=(s * .15, 1, .2))))
    o, _, _ = athlete(**how, hands=both(lambda s: Aim((s * .80, .30, .55), (-s * .62, .62, -.50), fingers=(-s * .8, .3, -.5), palm=(-s * .3, -.2, -1), curl=.5)))
    return [(o, 1)], dict(turn_=66, rise=7)


@statue
def vsit():
    how = dict(hips=(0, 1.2, 0), tilt=euler(-40), spine=((8, 0, 0), (8, 0, 0), (6, 0, 0)), neck=(4, 0, 0),
               feet=both(lambda s: Foot((s * .7, 6.6, 7.0), toes=(0, .8, .6), knee=(0, 1, -.6), up=(0, .6, -.8))))
    o, _, _ = athlete(**how, hands=both(lambda s: Hold((s * 2.55, 4.7, 3.0), (0, .12, 1), (0, -1, .1), curl=.05, grip=False, elbow=(s * .3, -1, 0))))
    return [(o, 1)], dict(turn_=78, rise=5)


@statue
def hipthrust():
    how = dict(hips=(0, 5.35, 0), tilt=euler(-88), spine=((-2, 0, 0), (2, 0, 0), (6, 0, 0)), neck=(12, 0, 0), head=(10, 0, 0),
               feet=both(lambda s: Foot((s * 1.6, ANKLE, 4.5), toes=(s * .25, 0, 1), knee=(s * .25, 1, .3))))
    bar = np.array([0, 6.75, .15])
    o, _, _ = athlete(**how, hands=across(bar, 2.5, (0, .15, 1), (0, -1, .15), (1, .1, -.5)))
    seat = [box((0, 3.75, -4.3), (5.4, .7, 2.3), bevel=.2)] + [box((s * 2.1, 1.7, -4.3), (.45, 3.4, .45), bevel=.05) for s in (1, -1)] + [box((0, .2, -4.3), (5.0, .4, 1.8), bevel=.06)]
    return [(o, 1), (join(seat), 3), (join(barbell(bar, half=5.5, grip=3.8, plates=((2.0, .5), (2.0, .5)))), 2)], dict(turn_=60, rise=8)


@statue
def swing():
    how = dict(hips=(0, 9.6, -.3), tilt=euler(-3), spine=((-2, 0, 0),) * 3, feet=both(lambda s: Foot((s * 2.0, ANKLE, 0), toes=(s * .35, 0, 1), knee=(s * .35, 0, 1))))
    grip = np.array([0, 13.9, 5.7])
    o, _, _ = athlete(**how, hands=both(lambda s: Hold(grip + [s * .42, 0, 0], (0, -.05, 1), (0, -1, -.05), elbow=(s, -.5, 0))))
    up = unit([0, .12, -1])
    return [(o, 1), (join(kettlebell(grip - up * 2.15, up=up, side=X, size=1.12)), 2)], dict(turn_=58, rise=4)


@statue
def run():
    how = dict(hips=(0, 9.7, 0), tilt=euler(9), spine=((2, 6, 0), (2, 6, 0), (0, 5, 0)), neck=(-6, -10, 0),
               feet={1: Aim((.06, -.22, 1), (0, -1, -.22), fingers=(0, .05, 1), palm=(0, -1, .05)), -1: Aim((-.06, -1, -.30), (0, -.84, -.60), fingers=(0, -.75, .66), palm=(0, -.66, -.75))})
    o, _, _ = athlete(**how, hands={1: Aim((.35, -.72, -.75), (-.10, -.25, 1), fingers=(-.05, -.1, 1), palm=(-1, 0, 0), curl=1), -1: Aim((-.3, -.75, .62), (.35, .85, .75), fingers=(.3, .9, .5), palm=(1, 0, -.3), curl=1)})
    return [(o, 1)], dict(turn_=66, rise=3)


@statue
def carry():
    how = dict(hips=(0, 9.55, 0), feet={1: Foot((1.1, ANKLE, 1.7), toes=(.15, 0, 1), knee=(.1, 0, 1)), -1: Foot((-1.1, 1.05, -2.0), toes=(-.1, -.4, 1), knee=(-.1, 0, 1), up=(0, 1, .4))})
    hold = both(lambda s: Hold((s * 3.0, 8.15, .15), (0, -1, 0), (-s, 0, 0), elbow=(s * .5, 0, -1)))
    o, _, _ = athlete(**how, hands=hold)
    return [(o, 1), *[(join(kettlebell(hold[s].at + [0, -2.3, 0], side=Z, size=1.22)), 2) for s in (1, -1)]], dict(turn_=24, rise=4)


@statue
def stretch():
    how = dict(hips=(0, 1.25, 0), spine=((-1, 0, 0),) * 3)
    feet = {1: Aim((.80, -.06, .60), (-.93, -.10, .30), fingers=(-.8, -.1, .5), palm=(-.35, -.5, -.6)), -1: Aim((-.80, -.06, .60), (.93, .06, .22), fingers=(.8, .1, .5), palm=(.35, -.5, -.6))}
    knee = both(lambda s: np.array([s * 4.2, 1.75, 2.7]))
    o, _, _ = athlete(**how, feet=feet, hands=both(lambda s: Hold(knee[s] + [0, .55, -.75], (s * .35, -.1, .9), (0, -1, .1), curl=.95, grip=False, elbow=(s, -.4, -.8))))
    return [(o, 1)], dict(rise=5)


@statue
def flame():
    """Drawn by hand, and rounded like the others."""
    from scipy import ndimage as nd
    from scipy.interpolate import CubicSpline

    def shape(*runs):
        out = []
        for r in runs:                                          # each run ends in a tip
            r = np.array(r, float)
            t = np.r_[0, np.cumsum(np.linalg.norm(np.diff(r, axis=0), axis=1))]
            out.append(CubicSpline(t, r)(np.linspace(0, t[-1], 80)))
        q = np.concatenate(out) * SIZE
        q[:, 1] = SIZE - q[:, 1]
        yy, xx = np.mgrid[0:SIZE, 0:SIZE] + .5
        # Even-odd fill
        inside = np.zeros((SIZE, SIZE), bool)
        for (x0, y0), (x1, y1) in zip(q, np.roll(q, -1, 0)):
            lo, hi = sorted((y0, y1))
            k = slice(max(0, int(np.ceil(lo - .5))), max(0, int(np.ceil(hi - .5))))
            if k.stop > k.start:
                y = np.arange(k.start, k.stop) + .5
                inside[k] ^= xx[k] > (x0 + (y - y0) / (y1 - y0) * (x1 - x0))[:, None]
        return inside

    outer = shape([(.50, .225), (.355, .25), (.262, .36), (.240, .49), (.275, .665)], [(.275, .665), (.318, .605), (.372, .588)],
                  [(.372, .588), (.392, .73), (.455, .87), (.585, .975)], [(.585, .975), (.566, .865), (.602, .765), (.655, .655)],
                  [(.655, .655), (.700, .665), (.752, .735)], [(.752, .735), (.778, .58), (.768, .43), (.690, .285), (.50, .225)])
    inner = shape([(.505, .235), (.415, .262), (.365, .35), (.378, .455), (.430, .53)], [(.430, .53), (.450, .50), (.470, .488)], [(.470, .488), (.488, .58), (.555, .690)],
                  [(.555, .690), (.560, .60), (.615, .52), (.648, .42), (.625, .30), (.505, .235)])
    part = outer.astype("u1") + inner
    normal = np.zeros((SIZE, SIZE, 3), "f4")
    for i, r in ((1, 150), (2, 110)):
        m = outer if i == 1 else inner
        d = np.minimum(nd.gaussian_filter(nd.distance_transform_edt(m), 9), r) / r
        h = nd.gaussian_filter(np.sqrt(1 - (1 - d) ** 2) * r * .8, 7)
        g = np.stack([-nd.sobel(h, 1) / 8, nd.sobel(h, 0) / 8, np.ones_like(h)], -1)
        k = part == i
        normal[k] = unit(g)[k]
    np.savez_compressed(OUT / "flame.npz", normal=normal.astype("f2"), depth=np.where(outer, 1., 0).astype("f4"), part=part, scale=1.7)


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    if sys.argv[1:] == ["--names"]:
        print(*ALL, sep="\n")
        sys.exit()
    for name in sys.argv[1:] or ALL:
        begin()
        made = ALL[name]()
        if made is None:
            continue
        parts, view = made
        trace(parts, OUT / f"{name}.npz", **view)
