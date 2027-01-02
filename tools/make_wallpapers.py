"""Draw the bundled wallpapers: a landscape of torn paper, one file for each time of day and one for rain.
Needs pycairo, numpy and scipy.
Run: python3 -I tools/make_wallpapers.py (about a minute)"""
import math, os

import cairo
import numpy as np
from PIL import Image
from scipy import ndimage as nd

IMG = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "img")
W, H = 3840, 2160
# A 21:9 screen cuts off the top and bottom 275 px.
# Each sheet: height, swing, wavelength and phase of its torn edge.
HILLS = [(1500, 90, 620, 0.4), (1680, 110, 780, 2.2), (1870, 70, 560, 4.0)]
CLOUDS = [(620, 480, 1.25), (1560, 690, 0.9), (1150, 375, 0.7)]
OVERCAST = [(300, 210, 2.1), (1250, 170, 2.0), (2250, 230, 2.2), (3300, 180, 2.1),
            (760, 420, 1.7), (1830, 410, 1.8), (2820, 440, 1.7), (3640, 430, 1.5)]
# Sky from the top down, hills from the back, the sun or moon as (x, y, radius, colour), cloud
# colours in turn, number of stars; then, where they differ, the clouds and the number of raindrops.
SETS = {
    "wallpaper.jpg": (["#8FB4D9", "#AFCBE2", "#D6DCE0", "#F3DCC4"], ["#8FA8A6", "#6F8F86", "#4F7468"],
                      (2050, 1180, 150, "#F4C86A"), ["#F6EEDD"], 0),
    "backgrounds/Morning.jpg": (["#F0B9A6", "#F4C9AE", "#F8DCBD", "#FBEBD0"], ["#B9A7A8", "#8F8A97", "#686C80"],
                                (2050, 1230, 165, "#F2A25C"), ["#FBF1E2"], 0),
    "backgrounds/Lavender.jpg": (["#8E86BE", "#A79CCB", "#C4B3D6", "#E2C7D6"], ["#9285B0", "#6F6796", "#4F4A78"],
                                 (2050, 1180, 150, "#F6DFAF"), ["#EFE6F0"], 0),
    "backgrounds/Night.jpg": (["#1F2A44", "#273653", "#324465", "#415577"], ["#33455E", "#25354B", "#182536"],
                              (2050, 760, 130, "#F1E4C0"), ["#4C5F80"], 26),
    "backgrounds/Rain.jpg": (["#71859E", "#8799AD", "#A3B2C0", "#C3CDD3"], ["#7FA59A", "#5B8F7C", "#3A6E5C"],
                             None, ["#CDD5DA", "#E4E7E6", "#B4BFC9"], 0, OVERCAST, 150),
}


def rgb(code):
    return np.array([int(code[i:i + 2], 16) for i in (1, 3, 5)], np.float32) / 255


def cut(points):
    """The shape of one piece of paper, as its coverage."""
    surface = cairo.ImageSurface(cairo.FORMAT_A8, W, H)
    c = cairo.Context(surface)
    for point in points:
        c.line_to(*point)
    c.close_path()
    c.fill()
    surface.flush()
    return np.frombuffer(surface.get_data(), np.uint8).reshape(H, surface.get_stride())[:, :W].astype(np.float32) / 255


def torn(edge, seed):
    """Everything below the line `edge`, its top torn."""
    r = np.random.default_rng(seed)
    x = np.arange(0, W + 12, 6)
    rough = nd.gaussian_filter1d(r.normal(0, 1, len(x)), 1.3) * 7 + nd.gaussian_filter1d(r.normal(0, 1, len(x)), 14) * 21
    return cut([(a, edge(a) + b) for a, b in zip(x, rough)] + [(W, H), (0, H)])


def grow(small, factor):
    return nd.zoom(small, factor, order=1)[:H, :W]


def lay(im, shape, colour, seed, shadow, rim=True):
    """Lays one piece on the picture: its shadow, its grain and the pale fibres at its edge."""
    dark = grow(nd.gaussian_filter(np.roll(shape, (-10, -4), (0, 1))[::4, ::4], 9), 4)
    im *= 1 - (shadow * dark * (1 - shape))[..., None]
    g = np.random.default_rng(seed)
    grain = grow(nd.gaussian_filter(g.normal(0, 1, (H // 2, W // 2)), 1.1), 2) * 0.03
    mottle = grow(nd.gaussian_filter(g.normal(0, 1, (H // 12, W // 12)), 3), 12) * 0.09
    paper = rgb(colour) + (grain + mottle)[..., None]
    if rim:
        paper += (np.clip(nd.gaussian_filter(1 - shape, 3.2) * 2, 0, 1) * shape * 0.2)[..., None]
    im[:] = im * (1 - shape[..., None]) + paper * shape[..., None]


def draw(sky, hills, sun, shades, stars, clouds=CLOUDS, drops=0):
    im = np.zeros((H, W, 3), np.float32)
    lay(im, np.ones((H, W), np.float32), sky[0], 1, 0, rim=False)
    for i, colour in enumerate(sky[1:]):
        lay(im, torn(lambda x: 420 + i * 300 + 60 * math.sin(x / 700 + i * 1.9), 20 + i), colour, 30 + i, 0.16)
    if sun:
        x, y, r, colour = sun
        lay(im, cut([(x + (r + 5 * math.sin(t * 23) + 3 * math.sin(t * 41)) * math.cos(t), y + (r + 5 * math.sin(t * 19)) * math.sin(t))
                     for t in np.linspace(0, math.tau, 160)]), colour, 50, 0.25)
    random = np.random.default_rng(12)
    for k in range(stars):
        a, b, size, turn = random.uniform(60, W - 60), random.uniform(50, 1000), random.uniform(8, 17), random.uniform(0, 1)
        if abs(a - x) < 260 and abs(b - y) < 260:
            continue
        lay(im, cut([(a + size * (1 if j % 2 else 0.42) * math.cos(turn + j * math.pi / 5),
                      b + size * (1 if j % 2 else 0.42) * math.sin(turn + j * math.pi / 5)) for j in range(10)]),
            sun[3], 200 + k, 0.2, rim=False)
    for k, (x, y, s) in enumerate(clouds):
        shape = np.zeros((H, W), np.float32)
        for dx, dy, r in ((-150, 20, 80), (-50, -30, 110), (70, -10, 95), (160, 30, 70)):
            shape = np.maximum(shape, cut([(x + (dx + (r + 4 * math.sin(t * 17 + k)) * math.cos(t)) * s,
                                            min(y + 40 * s + 4 * math.sin(t * 30), y + (dy + r * math.sin(t)) * s))
                                           for t in np.linspace(0, math.tau, 110)]))
        lay(im, shape, shades[k % len(shades)], 60 + k, 0.22)
    if drops:
        random = np.random.default_rng(5)
        rain = np.zeros((H, W), np.float32)
        for _ in range(drops):
            x, y, fall = random.uniform(40, W - 40), random.uniform(620, 1750), random.uniform(34, 62)
            slant = fall * 0.28
            rain = np.maximum(rain, cut([(x + 4, y), (x + 11, y + 2), (x + 3 - slant, y + fall), (x - 5 - slant, y + fall - 2)]))
        lay(im, rain, "#4F7FC0", 70, 0.22, rim=False)
    for i, ((top, swing, wave, phase), colour) in enumerate(zip(HILLS, hills)):
        lay(im, torn(lambda x: top + swing * math.sin(x / wave + phase) + swing * 0.35 * math.sin(x / wave * 2.3 + phase * 2), 80 + i),
            colour, 90 + i, 0.34)
    return Image.fromarray((np.clip(im, 0, 1) * 255).astype(np.uint8))


for name, look in SETS.items():
    draw(*look).save(f"{IMG}/{name}", quality=95)
