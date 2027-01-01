"""Generate the paper textures and placeholder pictures this shell uses. Run: python3 tools/make_assets.py"""
import math, random, os
from PIL import Image, ImageDraw, ImageFilter, ImageChops

OUT = os.path.join(os.path.dirname(__file__), "..", "img")
random.seed(7)

def paper(w, h, base=(238, 228, 206)):
    img = Image.new("RGB", (w, h), base)
    # Coarse blotches: low-frequency noise scaled up.
    for scale, amp in ((64, 10), (16, 6), (4, 5), (1, 7)):
        n = Image.effect_noise((max(1, w // scale), max(1, h // scale)), 40).resize((w, h), Image.BICUBIC)
        n = n.point(lambda v, a=amp: 128 + (v - 128) * a / 40)
        img = ImageChops.add(img, Image.merge("RGB", (n, n, n)), 1, -128)
    # Fibres: short faint strokes.
    d = ImageDraw.Draw(img, "RGBA")
    for _ in range(w * h // 900):
        x, y = random.uniform(0, w), random.uniform(0, h)
        a, l = random.uniform(0, math.pi), random.uniform(3, 14)
        c = random.choice(((150, 130, 100, 28), (255, 255, 245, 40)))
        d.line((x, y, x + l * math.cos(a), y + l * math.sin(a)), fill=c, width=1)
    return img.filter(ImageFilter.GaussianBlur(0.4))

def cover(s):
    """An album-cover placeholder: a pencil-ish circle and lines on paper."""
    img = paper(s, s, (225, 215, 195))
    d = ImageDraw.Draw(img)
    for i in range(9):
        r = s * (0.12 + i * 0.04)
        d.ellipse((s / 2 - r, s / 2 - r, s / 2 + r, s / 2 + r), outline=(90, 80, 70), width=1)
    d.ellipse((s * 0.45, s * 0.45, s * 0.55, s * 0.55), fill=(200, 80, 70))
    return img

def grain(n=512):
    """Tileable grain for shaders/paper.frag: R fine tooth, G soft mottle, B fibres. Periodic by
    construction (filtered in the frequency domain, fibres drawn wrapped), so fract() tiles seamlessly."""
    import numpy as np
    rs = np.random.default_rng(7)
    fy, fx = np.meshgrid(np.fft.fftfreq(n), np.fft.fftfreq(n), indexing="ij")
    f = np.sqrt(fx ** 2 + fy ** 2) + 1e-6
    def band(power, lo=0.0):
        spec = np.fft.fft2(rs.standard_normal((n, n))) / f ** power * (f > lo)
        v = np.real(np.fft.ifft2(spec))
        v = (v - v.mean()) / (v.std() * 6) + 0.5
        return np.clip(v, 0, 1)
    r = band(0.35)
    g = band(1.6)
    img = Image.new("L", (n, n), 128)
    d = ImageDraw.Draw(img)
    for _ in range(1400):
        x, y = random.uniform(0, n), random.uniform(0, n)
        a, l = random.uniform(0, math.pi), random.uniform(4, 22)
        v = random.choice((70, 200, 230))
        for ox in (-n, 0, n):
            for oy in (-n, 0, n):
                d.line((x + ox, y + oy, x + ox + l * math.cos(a), y + oy + l * math.sin(a)), fill=v, width=1)
    b = np.asarray(img.filter(ImageFilter.GaussianBlur(0.5)), dtype=float) / 255
    rgb = (np.stack([r, g, b], -1) * 255).astype("uint8")
    return Image.fromarray(rgb, "RGB")

os.makedirs(OUT, exist_ok=True)
grain().save(f"{OUT}/grain.png")
cover(240).save(f"{OUT}/cover.png")
print("ok")
