# This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
# If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
# Copyright Abdeen Industries.
"""The athlete every statue is made from: a body with a skeleton, posed by saying where hands and feet go.

Units are decimeters. In rest and in every pose x is the figure's left, y is up, and z is where it faces.
"""
import numpy as np
from pathlib import Path
from scipy import sparse
from scipy.spatial.transform import Rotation

X, Y, Z = np.eye(3)
SIDES = {1: "Left", -1: "Right"}
FINGERS = "Index", "Middle", "Ring", "Pinky"


def unit(v):
    v = np.asarray(v, float)
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-9)


def step(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def turn(axis, degrees):
    return Rotation.from_rotvec(np.radians(degrees) * unit(axis)).as_matrix()


def euler(pitch=0, yaw=0, roll=0):
    """Pitch bends forward, yaw turns to the figure's left, roll leans to its left."""
    return turn(Y, yaw) @ turn(X, pitch) @ turn(Z, -roll)


def basis(along, side):
    x = unit(along)
    z = unit(np.cross(x, side))
    return np.stack([x, np.cross(z, x), z], 1)


def qmul(a, b):
    v = a[..., :3] * b[..., 3:] + b[..., :3] * a[..., 3:] + np.cross(a[..., :3], b[..., :3])
    return np.concatenate([v, a[..., 3:] * b[..., 3:] - (a[..., :3] * b[..., :3]).sum(-1, keepdims=True)], -1)


class Body:
    def __init__(self, path):
        d = np.load(path)
        self.v, self.f = d["v"].astype(float), d["f"]
        self.cloth = d["cloth"].astype(float)
        self.names = [str(n) for n in d["names"]]
        self.J = dict(zip(self.names, d["joints"].astype(float)))
        W = np.zeros((len(self.v), len(self.names)))
        W[d["wi"], d["wj"]] = d["ww"]
        W /= np.maximum(W.sum(1, keepdims=True), 1e-9)
        # Turning the hand turns the forearm with it, more toward the wrist.
        for side in SIDES.values():
            i = self.names.index(side + "ForeArm")
            a, b = self.J[side + "ForeArm"][0], self.J[side + "Hand"][0]
            t = np.clip((self.v - a) @ (b - a) / ((b - a) @ (b - a)), 0, 1)
            W = np.c_[W, W[:, i] * step(.05, .95, t)]
            W[:, i] *= 1 - step(.05, .95, t)
            self.names.append(side + "ForeArm2")
        i = self.f.ravel()
        j = np.roll(self.f, 1, 1).ravel()
        A = sparse.csr_matrix((np.ones(len(i)), (i, j)), shape=(len(self.v),) * 2)
        A = ((A + A.T) > 0).astype(float)
        self.adj = sparse.diags(1 / np.maximum(1, np.asarray(A.sum(1)).ravel())) @ A
        for _ in range(8):
            W = .5 * W + .5 * (self.adj @ W)
        self.W = W

    def smooth(self, p, n):
        for _ in range(n):
            p = p + .55 * (self.adj @ p - p)
        return p


class Hold:
    """A hand: where it is, where its fingers point, where its palm faces, and how far it is closed."""
    def __init__(self, at, fingers, palm, curl=1., elbow=None, grip=True, thumb=None):
        self.at, self.fingers, self.palm = np.asarray(at, float), unit(fingers), None
        p = np.asarray(palm, float)
        self.palm = unit(p - (p @ self.fingers) * self.fingers)
        self.curl, self.elbow, self.grip, self.thumb = curl, elbow, grip, curl if thumb is None else thumb


class Aim:
    """An arm or a leg by its directions, without a place it has to reach."""
    def __init__(self, upper, lower, fingers=None, palm=None, curl=.25, thumb=None):
        self.upper, self.lower, self.fingers, self.palm = unit(upper), unit(lower), fingers, palm
        self.curl, self.thumb = curl, curl if thumb is None else thumb


class Foot:
    def __init__(self, at, toes=Z, knee=Z, up=Y):
        """`at` is the ankle, `up` is where the shin side of the foot faces."""
        self.at, self.toes, self.knee, self.up = np.asarray(at, float), unit(toes), unit(knee), unit(up)


ANKLE = .72                         # height of the ankle over the sole
# From the wrist to the middle of a closed fist: along the hand and out of the palm.
REACH, DEEP = 1.0, .34


def pose(body, hips, tilt=None, spine=((0, 0, 0),) * 3, neck=(0, 0, 0), head=(0, 0, 0), hands={}, feet={}, shrug={}):
    """`hands` and `feet` are keyed by side: 1 is left, -1 is right."""
    J, names = body.J, body.names
    R, T = {}, {}
    tilt = np.eye(3) if tilt is None else tilt

    def place(name, rotation, origin):
        R[name], T[name] = rotation, np.asarray(origin, float) - rotation @ J[name.replace("Arm2", "Arm")][0]

    def on(name, point):
        return R[name] @ point + T[name]

    place("Hips", tilt, hips)
    up = "Hips"
    for name, bend in zip(("Spine", "Spine1", "Spine2", "Neck", "Head"), (*spine, neck, head)):
        place(name, R[up] @ euler(*bend), on(up, J[name][0]))
        up = name

    joints = {}
    for s, side in SIDES.items():
        # The arm
        a, b, c = (J[side + k][0] for k in ("Arm", "ForeArm", "Hand"))
        L, K = np.linalg.norm(b - a), np.linalg.norm(c - b)
        hand = hands.get(s) or Aim(R["Spine2"] @ (-Y + .16 * s * X), R["Spine2"] @ (-Y + .22 * Z + .05 * s * X))
        chest = R["Spine2"]
        lift = shrug.get(s, None)
        for _ in range(3):
            raise_, forward = lift if lift else (0, 0)
            place(side + "Shoulder", chest @ turn(Z, s * raise_) @ turn(Y, -s * forward), on("Spine2", J[side + "Shoulder"][0]))
            o = on(side + "Shoulder", a)
            if isinstance(hand, Aim):
                U, F = hand.upper, hand.lower
                H = np.cross(U, F)
                if np.linalg.norm(H) < .05:
                    H = np.cross(U, chest @ Z)
                H = unit(H)
            else:
                f, n = hand.fingers, hand.palm
                wrist = hand.at - (f * REACH + n * DEEP if hand.grip else 0)
                d = wrist - o
                far = np.linalg.norm(d)
                if far > (L + K) * .999:
                    print(f"  {side} hand is {far - L - K:.2f} too far")
                far = np.clip(far, abs(L - K) + .05, (L + K) * .999)
                d = unit(d)
                pole = np.asarray(hand.elbow if hand.elbow is not None else chest @ (-Z - .4 * Y + .5 * s * X), float)
                pole = unit(pole - pole @ d * d)
                q = np.arccos(np.clip((L * L + far * far - K * K) / (2 * L * far), -1, 1))
                U = np.cos(q) * d + np.sin(q) * pole
                F = unit(o + far * d - (o + L * U))
                H = unit(np.cross(pole, d)) if np.linalg.norm(np.cross(U, F)) < .02 else unit(np.cross(U, F))
            if lift:
                break
            # The collarbone follows a raised arm.
            local = chest.T @ U
            high = np.degrees(np.arccos(np.clip(-local[1], -1, 1)))
            new = (.30 * max(0, high - 55), 14 * max(0, local[2]) * step(40, 90, high))
            if lift == new:
                break
            lift = None
            place(side + "Shoulder", chest @ turn(Z, s * new[0]) @ turn(Y, -s * new[1]), on("Spine2", J[side + "Shoulder"][0]))
            lift = new
        U0, F0 = unit(b - a), unit(c - b)
        H0 = unit(np.cross(U0, F0))
        e = o + L * U
        place(side + "Arm", basis(U, H) @ basis(U0, H0).T, o)
        fore = basis(F, H) @ basis(F0, H0).T
        place(side + "ForeArm", fore, e)
        # The hand
        w = e + K * F
        knuckle = J[side + "HandMiddle1"][0]
        f0 = unit(knuckle - c)
        across = J[side + "HandIndex1"][0] - J[side + "HandPinky1"][0]
        n0 = unit(np.cross(f0, across)) * s                 # out of the palm
        if hand.palm is None or hand.fingers is None:
            palm = fore
        else:
            f = unit(hand.fingers)
            n = unit(np.asarray(hand.palm, float) - np.asarray(hand.palm, float) @ f * f)
            palm = basis(f, n) @ basis(f0, n0).T
        place(side + "Hand", palm, w)
        rel = Rotation.from_matrix(palm @ fore.T).as_quat()
        twist = 2 * np.degrees(np.arctan2(rel[:3] @ F, rel[3]))
        twist = (twist + 180) % 360 - 180
        far_ = side + "ForeArm2"
        R[far_] = turn(F, twist) @ fore
        T[far_] = e - R[far_] @ b
        for finger in FINGERS:
            up = side + "Hand"
            axis = unit(np.cross(f0, n0))
            for i, angle in enumerate((78, 98, 62), 1):
                k = f"{side}Hand{finger}{i}"
                place(k, R[up] @ turn(axis, hand.curl * angle), on(up, J[k][0]))
                up = k
        # The thumb closes over the fingers.
        out = unit(across - across @ f0 * f0)
        up, closed = side + "Hand", hand.thumb
        for i, (f_, n_, o_) in enumerate(((.75, .42, .52), (.62, .68, -.20), (.22, .20, -.95)), 1):
            k = f"{side}HandThumb{i}"
            rest = R[up] @ unit(J[k][1] - J[k][0])
            goal = palm @ unit(f_ * f0 + n_ * n0 + o_ * out)
            axis = np.cross(rest, goal)
            angle = np.degrees(np.arctan2(np.linalg.norm(axis), rest @ goal))
            place(k, turn(axis, angle * closed) @ R[up], on(up, J[k][0]))
            up = k

        # The leg
        a, b, c = (J[side + k][0] for k in ("UpLeg", "Leg", "Foot"))
        L, K = np.linalg.norm(b - a), np.linalg.norm(c - b)
        hip = on("Hips", a)
        leg = feet.get(s) or Aim(R["Hips"] @ (-Y + .1 * s * X), R["Hips"] @ (-Y + .1 * s * X))
        if isinstance(leg, Aim):
            U, F = leg.upper, leg.lower
            H = np.cross(U, F)
            pole = unit(U - F) if np.linalg.norm(H) > .05 else R["Hips"] @ Z
            d = unit(L * U + K * F)
            pole = unit(pole - pole @ d * d)
            k = hip + L * U
            toes, sole = leg.fingers, leg.palm
        else:
            d = leg.at - hip
            far = np.linalg.norm(d)
            if far > (L + K) * .9995:
                print(f"  {side} foot is {far - L - K:.2f} too far")
            far = np.clip(far, abs(L - K) + .05, (L + K) * .9995)
            d = unit(d)
            pole = unit(leg.knee - leg.knee @ d * d)
            q = np.arccos(np.clip((L * L + far * far - K * K) / (2 * L * far), -1, 1))
            U = np.cos(q) * d + np.sin(q) * pole
            k = hip + L * U
            F = unit(hip + far * d - k)
            toes, sole = leg.toes, -leg.up
        H = unit(np.cross(pole, d))
        d0 = unit(c - a)
        p0 = unit(Z - Z @ d0 * d0)
        H0 = unit(np.cross(p0, d0))
        place(side + "UpLeg", basis(U, H) @ basis(unit(b - a), H0).T, hip)
        shin = basis(F, H) @ basis(unit(c - b), H0).T
        place(side + "Leg", shin, k)
        ankle = k + K * F
        if toes is None:
            foot = shin
        else:
            t0 = unit(Z + .02 * s * X)
            foot = basis(toes, unit(sole)) @ basis(t0, -Y).T
        place(side + "Foot", foot, ankle)
        place(side + "ToeBase", foot, on(side + "Foot", J[side + "ToeBase"][0]))
        joints[s] = dict(shoulder=o, elbow=e, wrist=w, hip=hip, knee=k, ankle=ankle,
                         grip=w + palm @ (f0 * REACH + n0 * DEEP))

    # Dual quaternions keep the volume of turned joints.
    q = np.array([Rotation.from_matrix(R[n]).as_quat() for n in names])
    t = np.array([T[n] for n in names])
    parents = {"Spine": "Hips", "Spine1": "Spine", "Spine2": "Spine1", "Neck": "Spine2", "Head": "Neck"}
    for side in SIDES.values():
        parents |= {side + "Shoulder": "Spine2", side + "Arm": side + "Shoulder", side + "ForeArm": side + "Arm", side + "ForeArm2": side + "ForeArm",
                    side + "Hand": side + "ForeArm2", side + "UpLeg": "Hips", side + "Leg": side + "UpLeg", side + "Foot": side + "Leg", side + "ToeBase": side + "Foot"}
        for finger in (*FINGERS, "Thumb"):
            parents |= {f"{side}Hand{finger}{i}": f"{side}Hand{finger}{i - 1}" if i > 1 else side + "Hand" for i in (1, 2, 3)}
    for child, parent in parents.items():
        i, k = names.index(child), names.index(parent)
        if q[i] @ q[k] < 0:
            q[i] *= -1
    dual = qmul(np.c_[t, np.zeros(len(t))], q) * .5
    a, b = body.W @ q, body.W @ dual
    size = np.linalg.norm(a, axis=1, keepdims=True)
    a, b = a / size, b / size

    def carry(p):
        u = a[:, :3]
        return p + 2 * (np.cross(u, np.cross(u, p) + a[:, 3:] * p) + qmul(b, np.c_[-u, a[:, 3]])[:, :3])

    # Skin that is evened out around the joints, with the muscles put back on top of it.
    low = body.smooth(body.v, 50)
    even = body.smooth(carry(body.v), 50)
    detail = body.v - low
    u = a[:, :3]
    detail = detail + 2 * np.cross(u, np.cross(u, detail) + a[:, 3:] * detail)
    p = even + detail
    top = (R["Head"], T["Head"])
    return p, top, joints, (R, T)
