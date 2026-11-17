#!/usr/bin/env python3
"""compose.py - TONDO's build step: one 3024 x 1964 wallpaper per day of the lunar month.

    python3 compose.py <layers_dir> <out_dir> [days ...] [--prev]
    python3 compose.py <layers_dir> <out_dir> A:140 ...        (a plate at any elongation, for tuning)
    ... key=value                                               (override a design number, for tuning)

Writes <out_dir>/00.png .. 29.png (or only the listed days; --prev adds a 1500 px <name>_prev.jpg).
Needs numpy and Pillow only, reads only <layers_dir>; same layers in, byte-identical images out.

The month.  Day i (0..29) shows the Moon at elongation (i + 0.5) * 12 degrees (0 new, 90 first quarter,
180 full, 270 last quarter; waxing lit on the right, waning on the left) inside the plate
ORDER[i * 7 // 30], ORDER = C E F A D B J (the poem's order): C days 0-4, E 5-8, F 9-12, A 13-17,
D 18-21, B 22-25, J 26-29.

The recipe (all in linear light, per day: ~0.6 s to compose, ~1.7 s more to write the PNG).
  layers   static.json (geometry, palette, the Moon's ruling, design numbers), albedo.png (LROC albedo on
           the disc, low-passed), sea.png (the maria), alpha.png (the anti-aliased disc); per plate <L>.json,
           the states <L>_s<k>.png (paper coverage of the plate printed at threshold offsets deltas[k]) and,
           on a dark-sky plate, <L>_dark.png (its large solid inks).
  light    moon_engraved's light model from the elongation: lam = the sun's cosine on the sphere plus
           rough * (albedo - 0.5) (bright highlands catch the light first: a ragged terminator).
  line     a threshold offset per pixel for the sunlit print: lines thin over the lit limb (and the whole
           lit print opens on a thin crescent); from lam = close_w down to the terminator Dore's lines thicken
           (offset -> dl_close).  The earthshine print uses the constant offset d_night.  Coverage = the
           states interpolated linearly at that offset (an implicit all-ink state sits at dl_full).
  terminator  two impressions of the whole plate: the sunlit one (bone paper, Dore's lines at that offset)
           and the earthshine one (ashen paper, the constant offset d_night).  The Moon's own ruled lines
           (pitch 6, the aureole's lines) carry the one into the other: across the band lam = 0..rule_w the
           sunlit print survives only inside those lines, which taper shut toward the terminator, and the
           earthshine print shows between them and everywhere past it.  Each line has its own span and end
           (a hash of its index: rule_jag, rule_end; never past the terminator), so the ends vary like a
           burin's instead of forming a comb.  The profile falls monotonically from the sunlit print to the
           earthshine print (no seam darker than either), and bone only ever lies inside a ruled line.
  paper    bone on the sunlit side, the ashen light on the night side; the maria tint both a little (alb_k,
           alb_ash, capped at alb_max: a soft tint on bare paper reads as a stain).  The ashen light is one
           smooth curve over the month (ash_curve): ash_g0 x the Earth's phase seen from the Moon x the
           plate's trim (its ash_gain, held within +-ash_tol), slope-limited so no two consecutive days differ
           by more than ash_step; main() prints the check.
  Moon     dark-sky plates only: in the dark mask the Moon's own ruled lines (pitch 6, hand-ruled
           undulation; the very lines of the aureole) are printed over Dore's ink, bone where sunlit with a
           width set by the albedo and the light at each line's centre (moon_engraved 'ruled', exact 1-D box
           overlap per pixel), ashen hair-threads in earthshine.
  ground   an analytic oxblood field, darker at the calm left; on it the aureole: the same ruled lines in
           bone, each line q x pitch wide, q = a thin static ring + tonight's light thrown on the haze (the
           lit disc blurred at three scales) + within a day or so of new Moon a ruled corona; every line
           ends at its own length.
  output   the disc laid on the ground with its alpha; sRGB; +-1 LSB triangular dither from an integer hash
           of the pixel index (deterministic, no RNG state).
"""
from __future__ import annotations

import json
import math
import os
import sys
import time

import numpy as np
from PIL import Image

ORDER = 'CEFADBJ'
NDAYS = 30


def plate_of(day: int) -> str:
    return ORDER[day * 7 // NDAYS]


def elong_of(day: int) -> float:
    return (day + 0.5) * 360.0 / NDAYS


# ---------------------------------------------------------------------------------------------------
# small helpers
# ---------------------------------------------------------------------------------------------------
def s2l(c):
    c = np.asarray(c, np.float32)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4).astype(np.float32)


def l2s(c):
    c = np.clip(np.asarray(c, np.float32), 0.0, 1.0)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * np.power(np.maximum(c, 1e-12), 1 / 2.4) - 0.055).astype(np.float32)


def hexrgb(h):
    return np.array([int(h.lstrip('#')[i:i + 2], 16) for i in (0, 2, 4)], np.float32) / 255.0


def hexlin(h):
    return s2l(hexrgb(h))


def sstep(x):
    x = np.clip(x, 0.0, 1.0)
    return x * x * (3 - 2 * x)


def gauss_np(a, sigma):
    """Separable Gaussian, zero outside (numpy only)."""
    r = max(1, int(3 * sigma))
    k = np.exp(-0.5 * (np.arange(-r, r + 1) / sigma) ** 2).astype(np.float32)
    k /= k.sum()
    a = np.apply_along_axis(lambda v: np.convolve(v, k, mode='same'), 0, a)
    return np.apply_along_axis(lambda v: np.convolve(v, k, mode='same'), 1, a).astype(np.float32)


def hash_uniform(n: int, salt: int) -> np.ndarray:
    """n uniforms in [0, 1) from an integer hash of (index, salt): no RNG state, the same on any numpy."""
    x = np.arange(n, dtype=np.uint32)
    x ^= np.uint32((salt * 0x9E3779B9) & 0xFFFFFFFF)
    x ^= x >> np.uint32(16)
    x *= np.uint32(0x7FEB352D)
    x ^= x >> np.uint32(15)
    x *= np.uint32(0x846CA68B)
    x ^= x >> np.uint32(16)
    return (x >> np.uint32(8)).astype(np.float32) * np.float32(1.0 / (1 << 24))


# ---------------------------------------------------------------------------------------------------
# the layers
# ---------------------------------------------------------------------------------------------------
class Layers:
    def __init__(self, path: str):
        self.path = path
        with open(os.path.join(path, 'static.json')) as f:
            self.st = json.load(f)
        g = self.st['disc']
        self.W, self.H = self.st['canvas']
        self.CX, self.CY, self.RAD, self.D, self.X0, self.Y0 = g['cx'], g['cy'], g['rad'], g['d'], g['x0'], g['y0']
        self._c: dict = {}

    def png(self, name: str) -> np.ndarray:
        """An 8-bit greyscale layer as float 0..1 (convert('L'): oxipng may have stored it as a palette)."""
        if name not in self._c:
            self._c[name] = np.asarray(Image.open(os.path.join(self.path, name)).convert('L'), np.float32) / 255.0
        return self._c[name]

    def plate(self, L: str) -> dict:
        key = 'json:' + L
        if key not in self._c:
            with open(os.path.join(self.path, f'{L}.json')) as f:
                self._c[key] = json.load(f)
        return self._c[key]

    def states(self, L: str) -> np.ndarray:
        """(K + 1, D, D): the plate's states and the implicit all-ink state."""
        key = 'states:' + L
        if key not in self._c:
            pj = self.plate(L)
            S = [np.asarray(Image.open(os.path.join(self.path, f)).convert('L'), np.float32) / 255.0 for f in pj['states']]
            S.append(np.zeros_like(S[0]))
            self._c[key] = np.stack(S)
        return self._c[key]

    def u(self) -> np.ndarray:
        if 'u' not in self._c:
            self._c['u'] = ruling_u(self.st, np.arange(self.H), np.arange(self.W))
        return self._c['u']

    def ground(self):
        if 'ground' not in self._c:
            self._c['ground'] = ground(self)
        return self._c['ground']


def ruling_u(st: dict, rows, cols) -> np.ndarray:
    """The Moon's ruled-line coordinate at canvas pixel centres (integer = a line centre): moon_engraved's
    field_ruled + wave_field for the D x D box at (x0, y0), evaluated analytically from static.json."""
    g, r = st['disc'], st['ruling']
    p, d = r['pitch'], g['d']
    X = (np.asarray(cols, np.float32) + 0.5 - g['x0'])[None, :]
    Y = (np.asarray(rows, np.float32) + 0.5 - g['y0'])[:, None]
    along = X - d / 2
    across = Y - d / 2
    u = np.broadcast_to((Y - r['c0']) / p, (Y.shape[0], X.shape[1])).astype(np.float32).copy()
    for w, lam, gc, ph in r['terms']:
        ka = 2 * math.pi / (lam * p)
        u += np.float32(r['wave'] * p * w / p) * np.sin(np.float32(ka) * along + np.float32(ka * gc) * across
                                                         + np.float32(ph)).astype(np.float32)
    return u


def ground(lay: Layers):
    """Static oxblood field, linear RGB (H, W, 3): dark at the calm left, lifting round the disc; and rr."""
    H, W = lay.H, lay.W
    pal = lay.st['palette']
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    rr = np.hypot(xx + 0.5 - lay.CX, yy + 0.5 - lay.CY) / lay.RAD
    q = np.maximum(rr - 1.0, 0.0)
    corona = 1.0 / (1.0 + (q / 0.6) ** 2.0)
    side = sstep(((xx + 0.5) / W - 0.05) / 0.75)
    t = np.clip(0.55 * corona + 0.45 * side * (0.5 + 0.5 * corona), 0, 1)
    a, b = hexrgb(pal['ground_far']), hexrgb(pal['ground_near'])
    ang = np.arctan2(yy + 0.5 - lay.CY, xx + 0.5 - lay.CX).astype(np.float32)
    return s2l(a + (b - a) * t[..., None]), rr.astype(np.float32), ang


# ---------------------------------------------------------------------------------------------------
# the light
# ---------------------------------------------------------------------------------------------------
def sun_vector(elong):
    a = math.radians(180.0 - elong)
    return math.sin(a), math.cos(a)


def earthshine(elong):
    """The Earth's phase seen from the Moon, with moon_engraved's floor: 1 at new Moon, 0.3 at full."""
    return 0.30 + 0.70 * (1.0 + math.cos(math.radians(elong))) / 2.0


def ash_curve(lay: Layers):
    """The ashen light's brightness (x ASH) for each of the 30 days, as one smooth curve across the month:
    ash_g0 x earthshine(elongation) ** ash_gamma x the plate's trim, where the trim is the plate's ash_gain
    / ash_g0 held within +-ash_tol; then slope-limited (cyclically, day 29 -> day 0 included) so that no two
    consecutive days differ by more than ash_step (excess split between the two days, repeated until it
    holds).  So a plate can lift or lower its own earthshine a little, but never break the curve at a plate
    boundary.  Returns (per-day brightness, per-day request ash_gain x earthshine ** ash_gamma, trims)."""
    if 'ash_curve' in lay._c:
        return lay._c['ash_curve']
    sd = lay.st['des']
    g0, tol, step, gam = sd['ash_g0'], sd['ash_tol'], sd['ash_step'], sd['ash_gamma']
    trims, req, P = {}, [], []
    for L in ORDER:
        try:
            g = float(lay.plate(L).get('ash_gain', g0))
        except OSError:             # a plate not precomputed yet: no trim
            g = g0
        trims[L] = (g, min(max(g / g0, 1.0 - tol), 1.0 + tol))
    for d in range(NDAYS):
        es = earthshine(elong_of(d)) ** gam
        g, t = trims[plate_of(d)]
        req.append(g * es)
        P.append(math.log(g0 * t * es))
    lim = math.log1p(step) - 1e-9
    for _ in range(100000):
        moved = 0.0
        for a in range(NDAYS):
            b = (a + 1) % NDAYS
            r = P[b] - P[a]
            if abs(r) > lim:
                ex = 0.5 * (abs(r) - lim) * (1.0 if r > 0 else -1.0)
                P[a] += ex
                P[b] -= ex
                moved = max(moved, abs(ex))
        if moved < 1e-13:
            break
    lay._c['ash_curve'] = ([math.exp(v) for v in P], req, trims)
    return lay._c['ash_curve']


def ash_level(lay: Layers, L: str, elong: float) -> float:
    """The ashen light for plate L at this elongation: the month's curve on L's own days (scaled by the
    earthshine between day centres), else ash_g0 x L's trim x earthshine ** ash_gamma (tuning off-schedule)."""
    P, _, trims = ash_curve(lay)
    sd = lay.st['des']
    d = int(math.floor((elong % 360.0) / (360.0 / NDAYS))) % NDAYS
    if plate_of(d) == L:
        return P[d] * (earthshine(elong) / earthshine(elong_of(d))) ** sd['ash_gamma']
    return sd['ash_g0'] * trims[L][1] * earthshine(elong) ** sd['ash_gamma']


def ash_report(lay: Layers) -> str:
    """One line: the curve's largest day-to-day change against ash_step (and each plate boundary's), plus
    every plate whose ash_gain was held or slope-limited, and any paper tint above alb_max."""
    P, req, trims = ash_curve(lay)
    sd = lay.st['des']
    steps = [P[(d + 1) % NDAYS] / P[d] - 1.0 for d in range(NDAYS)]
    bnd = [d for d in range(NDAYS) if plate_of(d) != plate_of((d + 1) % NDAYS)]
    worst = max(range(NDAYS), key=lambda d: abs(steps[d]))
    bad = [f'{d}|{(d + 1) % NDAYS} {steps[d]:+.0%}' for d in range(NDAYS) if abs(steps[d]) > sd['ash_step'] + 1e-6]
    out = [f"ash curve: largest day-to-day change {steps[worst]:+.1%} ({worst}|{(worst + 1) % NDAYS}; limit "
           f"{sd['ash_step']:.0%}); boundaries " + ' '.join(f'{d}|{(d + 1) % NDAYS} {steps[d]:+.0%}' for d in bnd)
           + (' VIOLATION ' + ', '.join(bad) if bad else ' ok')]
    held = []
    for L in ORDER:
        g, t = trims[L]
        days = [d for d in range(NDAYS) if plate_of(d) == L]
        eff = [P[d] / earthshine(elong_of(d)) ** sd['ash_gamma'] for d in days]
        if abs(min(eff) - g) > 0.005 or abs(max(eff) - g) > 0.005:
            held.append(f'{L} ash_gain {g:.2f} -> {min(eff):.2f}..{max(eff):.2f}')
    if held:
        out.append(f"held to +-{sd['ash_tol']:.0%} of ash_g0 {sd['ash_g0']} and the {sd['ash_step']:.0%} step: " + ', '.join(held))
    tint = []
    for L in ORDER:
        try:
            pd = lay.plate(L).get('des', {})
        except OSError:
            continue
        for k in ('alb_k', 'alb_ash'):
            if pd.get(k, 0.0) > sd['alb_max']:
                tint.append(f"{L} {k} {pd[k]} -> {sd['alb_max']}")
    if tint:
        out.append('paper tint capped at alb_max: ' + ', '.join(tint))
    return ' | '.join(out)


def sun_factor(lam, mu, des):
    lp = np.maximum(lam, 0.0)
    ls = 2.0 * lp / (lp + np.maximum(mu, 0.0) + 1e-4)
    f = (1.0 - des['limb_dark']) * np.minimum(ls / 1.1, 1.0) + des['limb_dark'] * lp
    return f * sstep(lp / des['term'])


def day_light(lay: Layers, alb, elong, des):
    D, RAD = lay.D, lay.RAD
    g = (np.arange(D, dtype=np.float32) + 0.5) / D * 2 - 1
    x, y = np.meshgrid(g, g)
    r2 = x * x + y * y
    z = np.sqrt(np.clip(1 - r2, 0, 1))
    sx, sz = sun_vector(elong)
    lam = x * sx + z * sz + des['rough'] * (alb - 0.5)
    light = sun_factor(lam, z, des) ** des['shade']
    edge = np.maximum(1 - np.sqrt(r2), 0) * RAD
    return light.astype(np.float32), lam.astype(np.float32), edge.astype(np.float32)


def terminator(lam, light, edge, elong, des):
    """Per pixel: the threshold offset dl of the sunlit print (Dore's lines thin over the lit limb, the whole
    print opens on a thin crescent, and the lines close up from lam = close_w toward the terminator) and the
    crescent factor `shrink` (a thin crescent narrows the closing band and the ruled terminator)."""
    frac = (1.0 - math.cos(math.radians(elong))) / 2.0
    rim_w = des['rim_w'] + des['rim_cres'] * (1.0 - frac) ** 2
    dl_day = -light * (des['k_bleach'] * (1.0 - frac) + des['rim_k'] * np.exp(-edge / rim_w))
    e = elong % 360.0
    lam_max = 1.0 if 90.0 <= e <= 270.0 else abs(math.sin(math.radians(e)))   # the brightest lambda on the disc
    shrink = min(1.0, max(des['close_min'], lam_max / 0.85))   # a thin crescent keeps most of its light
    c = (1.0 - sstep(lam / (des['close_w'] * shrink))) ** des['close_g']
    dl_lit = dl_day + (des['dl_close'] - dl_day) * c
    return dl_lit.astype(np.float32), shrink


def line_hash(i, salt: int) -> np.ndarray:
    """A uniform in [0, 1) per integer line index (integer hash, the same on any machine)."""
    x = (np.asarray(i, np.int64) + (1 << 20)).astype(np.uint32)
    x ^= np.uint32((salt * 0x9E3779B9) & 0xFFFFFFFF)
    x ^= x >> np.uint32(16)
    x *= np.uint32(0x7FEB352D)
    x ^= x >> np.uint32(15)
    x *= np.uint32(0x846CA68B)
    x ^= x >> np.uint32(16)
    return (x >> np.uint32(8)).astype(np.float64) / float(1 << 24)


def ruled_terminator(ub, lam, p, des, shrink):
    """How much of the sunlit print shows (0..1); the earthshine print shows through the rest.  The sunlit
    print is cut by the Moon's own ruled lines (paper lines centred on integer u: the aureole's lines, pitch p)
    which taper shut toward the terminator, each at its own place: line i is fully open above
    lam = end_i + span_i and closes to a point at lam = end_i >= 0 (never past the terminator), with
    end_i = rule_end x rw x h and span_i = rw x (1 + rule_jag x (h' + h'' - 1)), rw = rule_w x shrink, h from a
    hash of the line index (staggered ends, like a burin's; the aureole's jag does the same).  Between the
    lines, and everywhere on the night side, the earthshine print: the profile across the terminator falls
    monotonically from the sunlit print to the earthshine print, with no seam darker than either."""
    rw = des['rule_w'] * shrink
    rs = des.get('rule_shape', 0.0)        # 0: linear taper (straight-sided points), 1: smoothstep
    idx = np.floor(ub + 0.5)
    delta = (ub - idx) * p                  # px from the nearest line centre, across the lines
    sgn = np.where(delta >= 0, 1, -1).astype(np.intp)
    i0 = int(idx.min()) - 2
    ii = np.arange(i0, int(idx.max()) + 3)
    end = (des['rule_end'] * rw * line_hash(ii, 11)).astype(np.float32)
    span = (rw * (1.0 + des['rule_jag'] * (line_hash(ii, 12) + line_hash(ii, 13) - 1.0))).astype(np.float32)
    k = (idx - i0).astype(np.intp)

    def width(kk):
        x = np.clip((lam - end[kk]) / span[kk], 0.0, 1.0)
        x = x + rs * (x * x * (3 - 2 * x) - x)
        w = x * p
        return w * sstep(w / des['rule_point'])        # a line thinner than ~rule_point px ends in a point

    s = overlap(delta, width(k)) + overlap(delta - sgn * p, width(k + sgn))
    return np.clip(s, 0.0, 1.0).astype(np.float32)


def interp_states(S, d, dl):
    """S (K + 1, D, D) at offsets d (K + 1,): linear interpolation at the per-pixel offset dl."""
    d = np.asarray(d, np.float32)
    dlc = np.clip(dl, d[0], d[-1])
    j = np.clip(np.searchsorted(d, dlc) - 1, 0, len(d) - 2)
    t = (dlc - d[j]) / (d[j + 1] - d[j])
    lo = np.take_along_axis(S, j[None], 0)[0]
    hi = np.take_along_axis(S, (j + 1)[None], 0)[0]
    return lo + (hi - lo) * t


def state_at(S, d, x: float):
    """S at one offset x for the whole disc (the earthshine print's constant offset)."""
    d = [float(v) for v in d]
    x = min(max(float(x), d[0]), d[-1])
    j = max(0, min(len(d) - 2, int(np.searchsorted(d, x)) - 1))
    t = np.float32((x - d[j]) / (d[j + 1] - d[j]))
    return S[j] + (S[j + 1] - S[j]) * t


def overlap(delta, w):
    """Exact 1-D overlap of a unit pixel (centre offset delta px from a line centre) with a line w px wide."""
    return np.clip(np.minimum(delta + 0.5, 0.5 * w) - np.maximum(delta - 0.5, -0.5 * w), 0, 1)


def moon_lines(lay: Layers, ub, alb, elong, des):
    """The engraved Moon (moon_engraved 'ruled', use 'ground') on the disc: (lit, ghost) paper coverage.
    Each pixel finds its nearest line centre on the ruling; the line's width there follows the albedo
    and the light at that centre, so a line swells and tapers along its length, never across."""
    D, RAD = lay.D, lay.RAD
    p = lay.st['ruling']['pitch']
    idx = np.floor(ub + 0.5)
    delta = (ub - idx) * p                                   # px from the line centre, across the lines
    yc = (np.arange(D, dtype=np.float32)[:, None] + 0.5) - delta   # the centre's row (box px, continuous)
    r = np.clip(yc - 0.5, 0, D - 1.001)
    r0 = np.floor(r).astype(np.int32)
    t = r - r0
    cols = np.arange(D)[None, :]
    a = alb[r0, cols] * (1 - t) + alb[r0 + 1, cols] * t
    tone = np.power(np.clip(a, 0, 1), des['m_gamma'])
    xn = (np.arange(D, dtype=np.float32)[None, :] + 0.5) / RAD - 1.0
    yn = yc / RAD - 1.0
    zc = np.sqrt(np.clip(1 - xn * xn - yn * yn, 0, 1))
    sx, sz = sun_vector(elong)
    lam = xn * sx + zc * sz + des['rough'] * (tone - 0.5)
    f = sun_factor(lam, zc, des) ** des['shade']
    ce = math.cos(math.radians(elong))
    w_sl = RAD * (1 - ce) if ce > 0 else float('inf')        # a crescent under ~1 pitch cannot be ruled
    k_sl = float(sstep((w_sl - 0.5 * p) / p))
    wl = des['m_qmax'] * (des['m_floor'] + (1 - des['m_floor']) * tone) * f * k_sl * p
    wl = wl * sstep(wl / des['m_point'])                    # thin lines end in a point
    lit = overlap(delta, wl)
    gside = sstep((des['m_ghost_reach'] - lam) / 0.15)
    gw = des['m_ghost_px'] * earthshine(elong) * (0.35 + 0.65 * tone) * gside
    gh = np.minimum(overlap(delta, gw), 1 - lit)
    return lit.astype(np.float32), gh.astype(np.float32)


def halo(lay: Layers, lit_disc):
    """Tonight's light thrown on the haze, (H, W) ~0..1: the lit disc blurred at three scales at 1/8 size."""
    f = 8
    H, W, D = lay.H, lay.W, lay.D
    hw, hh = math.ceil(W / f), math.ceil(H / f)
    big = np.zeros((hh * f, hw * f), np.float32)
    big[lay.Y0:lay.Y0 + D, lay.X0:lay.X0 + D] = lit_disc
    small = big.reshape(hh, f, hw, f).mean((1, 3))
    rp = lay.RAD / f
    h = 0.25 * gauss_np(small, 0.04 * rp) + 0.45 * gauss_np(small, 0.14 * rp) + 0.30 * gauss_np(small, 0.40 * rp)
    h = h / 0.5
    im = Image.fromarray(h.astype(np.float32), mode='F').resize((hw * f, hh * f), Image.BICUBIC)
    return np.clip(np.asarray(im, np.float32)[:H, :W], 0, 1.5)


def hashf(i, seed):
    x = np.sin(i * 12.9898 + seed * 78.233) * 43758.5453
    return x - np.floor(x)


def aureole(lay: Layers, u, rr, hl, des, cor=0.0, ang=None):
    """The ruled aureole: paper coverage (H, W) of the Moon's lines on the ground; line width q x pitch,
    thin lines end in a point, every line has its own reach (staggered ends, like a burin's)."""
    p = lay.st['ruling']['pitch']
    idx = np.floor(u + 0.5)
    delta = (u - idx) * p
    j = 1.0 + des['jag'] * (hashf(idx, 1) + hashf(idx, 2) - 1.0)
    rho = np.maximum(rr - 1.0, 0.0)
    q = des['q0'] / (1 + (rho / des['rho0']) ** 2) * sstep((des['rho1'] * j - rho) / (des['rho1'] * j))
    q = q + des['qh'] * hl * sstep((des['rhoh'] * j - rho) / (0.6 * des['rhoh'] * j))
    if cor > 0:
        jc = 1.0 + des['jag_c'] * (hashf(idx, 3) + hashf(idx, 4) - 1.0)
        reach = des['rhoc1'] * jc * (1.0 + des['c_eq'] * np.cos(2 * ang))
        q = q + cor * des['qc'] / (1 + (rho / des['rhoc0']) ** 1.5) * sstep((reach - rho) / reach)
    w = np.clip(q, 0, des['qmax']) * p
    w = w * sstep(w / 0.9)
    return overlap(delta, w).astype(np.float32)


# ---------------------------------------------------------------------------------------------------
# one day
# ---------------------------------------------------------------------------------------------------
def compose_day(lay: Layers, L: str, elong: float, seed: int = 0, des_over: dict | None = None,
                ash: float | None = None) -> np.ndarray:
    st, pj = lay.st, lay.plate(L)
    des = {**st['des'], **pj.get('des', {}), **(des_over or {})}
    pal = st['palette']
    D, X0, Y0 = lay.D, lay.X0, lay.Y0
    alb, sea1, alpha = lay.png(st['files']['albedo']), lay.png(st['files']['sea']), lay.png(st['files']['alpha'])
    S = lay.states(L)
    p = st['ruling']['pitch']
    light, lam, edge = day_light(lay, alb, elong, des)
    dl, shrink = terminator(lam, light, edge, elong, des)
    d = list(pj['deltas']) + [des['dl_full']]
    U = lay.u()
    ub = U[Y0:Y0 + D, X0:X0 + D]
    sea = sea1[..., None]
    tk, ta = min(des['alb_k'], des['alb_max']), min(des['alb_ash'], des['alb_max'])
    bone = hexlin(pal['bone']) + (hexlin(pal['sea']) - hexlin(pal['bone'])) * tk * sea
    level = ash_level(lay, L, elong) if ash is None else ash
    ash_p = hexlin(pal['ash']) * level * (1 - ta * sea)
    ink = hexlin(pal['ink'])
    # two impressions of the plate: sunlit (bone paper, Dore's lines at dl) and earthshine (ashen paper, the
    # constant offset d_night); the Moon's ruled lines carry the one into the other across the terminator
    lit = ink + (bone - ink) * interp_states(S, d, dl)[..., None]
    night = ink + (ash_p - ink) * state_at(S, d, des['d_night'])[..., None]
    sv = ruled_terminator(ub, lam, p, des, shrink)[..., None]
    disc = night + (lit - night) * sv
    del lit, night, sv
    if pj.get('dark'):
        mk = lay.png(pj['dark'])[..., None]
        lit, gh = moon_lines(lay, ub, alb, elong, des)
        lt = lit[..., None] * mk
        disc = disc * (1 - lt) + bone * lt
        g = np.clip(gh * des['m_ghost_gain'], 0, 1)[..., None] * mk
        disc = disc * (1 - g) + hexlin(pal['ash']) * des['m_ghost_lift'] * g
    gnd, rr, ang = lay.ground()
    sunlit = sstep((lam + 0.01) / 0.03)
    hl = halo(lay, light * sunlit * alpha)
    dn = min(elong % 360.0, 360.0 - elong % 360.0)         # degrees from new
    cor = float(sstep((des['cor_deg'] - dn) / (des['cor_deg'] - 8.0)))
    ac = aureole(lay, U, rr, hl, des, cor=cor, ang=ang)
    can = gnd + (hexlin(pal['bone']) - gnd) * ac[..., None]
    sl = can[Y0:Y0 + D, X0:X0 + D]
    a = alpha[..., None]
    sl[:] = sl * (1 - a) + disc * a
    srgb = l2s(can)
    H, W = srgb.shape[:2]
    out = np.empty(srgb.shape, np.uint8)
    base = int(des['seed']) * 1000 + seed
    for c in range(3):   # +-1 LSB triangular dither per pixel, from a hash
        n = hash_uniform(H * W, base * 8 + 2 * c).reshape(H, W) - hash_uniform(H * W, base * 8 + 2 * c + 1).reshape(H, W)
        out[..., c] = np.clip(np.rint(srgb[..., c] * 255.0 + n), 0, 255).astype(np.uint8)
    return out


def save_prev(img: np.ndarray, path: str, w: int = 1500):
    """1500 px preview, averaged in linear light with a slight blur first (no false moire from the halving)."""
    lin = s2l(img.astype(np.float32) / 255.0)
    k = np.exp(-0.5 * (np.arange(-2, 3) / 0.85) ** 2).astype(np.float32)
    k /= k.sum()
    for ax in (0, 1):
        lin = sum(k[i] * np.roll(lin, i - 2, axis=ax) for i in range(5))
    ph = round(img.shape[0] * w / img.shape[1])
    ch = [np.asarray(Image.fromarray(np.ascontiguousarray(lin[..., c]), mode='F').resize((w, ph), Image.LANCZOS), np.float32)
          for c in range(3)]
    sr = l2s(np.stack(ch, -1))
    Image.fromarray(np.clip(np.rint(sr * 255), 0, 255).astype(np.uint8)).save(path, quality=93)


def main():
    args = sys.argv[1:]
    prev = '--prev' in args
    over = {a.split('=', 1)[0]: float(a.split('=', 1)[1]) for a in args if '=' in a}
    args = [a for a in args if a != '--prev' and '=' not in a]
    if len(args) < 2:
        raise SystemExit(__doc__)
    lay = Layers(args[0])
    for k in ('ash_g0', 'ash_tol', 'ash_step', 'ash_gamma', 'alb_max'):   # month-wide numbers: set them globally
        if k in over:
            lay.st['des'][k] = over[k]
    out = args[1]
    os.makedirs(out, exist_ok=True)
    jobs = args[2:] or [str(i) for i in range(NDAYS)]
    print(ash_report(lay), flush=True)
    for j in jobs:
        t = time.time()
        if ':' in j:
            L, e = j.split(':')
            elong, name, seed = float(e), f'{L}_{e}', int(round(float(e) * 10))
        else:
            day = int(j)
            if not 0 <= day < NDAYS:
                raise SystemExit(f'day {day} out of range')
            L, elong, name, seed = plate_of(day), elong_of(day), f'{day:02d}', day
        img = compose_day(lay, L, elong, seed, over)
        tc = time.time() - t
        path = os.path.join(out, name + '.png')
        Image.fromarray(img).save(path, compress_level=6)
        if prev:
            save_prev(img, os.path.join(out, name + '_prev.jpg'))
        print(f'{path}  plate {L}  elongation {elong:.0f}  ash {ash_level(lay, L, elong):.3f}  composed {tc:.2f}s  '
              f'total {time.time() - t:.2f}s', flush=True)


if __name__ == '__main__':
    main()
