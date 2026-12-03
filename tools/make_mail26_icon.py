import zlib, struct
from PIL import Image, ImageDraw

def make(size, path):
    S = size * 4  # supersample for smooth edges
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    R = S // 2 - 2

    # vertical blue gradient, drawn as horizontal bands
    for y in range(S):
        t = y / S
        r = int(30 + 35 * t)
        g = int(105 + 65 * t)
        b = int(215 + 25 * t)
        d.line([(0, y), (S, y)], fill=(r, g, b, 255))

    # circular mask
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).ellipse([2, 2, S - 2, S - 2], fill=255)
    img.putalpha(mask)

    # envelope: shallow V flap + rounded body outline
    cx, cy = S / 2, S / 2
    w = R * 1.34
    h = R * 0.96
    x0, y0 = cx - w / 2, cy - h / 2
    x1, y1 = cx + w / 2, cy + h / 2
    lw = max(2, int(S * 0.045))
    d.rounded_rectangle([x0, y0, x1, y1], radius=int(h * 0.16),
                        outline=(255, 255, 255, 235), width=lw)
    d.line([(x0, y0), (cx, cy + h * 0.10)], fill=(255, 255, 255, 235), width=lw)
    d.line([(x1, y0), (cx, cy + h * 0.10)], fill=(255, 255, 255, 235), width=lw)

    img = img.resize((size, size), Image.LANCZOS)
    img.save(path, "PNG")
    print("wrote", path, size)

base = "Mail26/layout"
make(120, base + "/usr/share/Mail26/icon.png")
make(29,  base + "/Library/PreferenceLoader/Preferences/Mail26.png")
make(58,  base + "/Library/PreferenceLoader/Preferences/Mail26@2x.png")
make(87,  base + "/Library/PreferenceLoader/Preferences/Mail26@3x.png")
