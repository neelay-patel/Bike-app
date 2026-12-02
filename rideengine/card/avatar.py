"""The rider's avatar: a flat, bold head-and-shoulders drawn in code (SVG), in our own look (D).

Built from parts the rider picks (avatar builder in the app). Drawn here so it's the same everywhere:
the builder preview, the rider card, and big and quiet behind the ride card's map (mono=...).

    svg = avatar_svg({"skin": "s3", "hair": "short", "headwear": "helmet", "jersey": "cobalt", ...})
"""
from __future__ import annotations

import html

# Choices, in the order the builder shows them. Colours are named so the app can show swatches.
SKIN = {"s1": "#F5D3B8", "s2": "#E8B48F", "s3": "#C98E66", "s4": "#A0694A", "s5": "#7A4A33", "s6": "#4E2F22"}
HAIR_COLOR = {"black": "#1E1714", "brown": "#5A3A26", "auburn": "#8A4026", "blond": "#D9B26A",
              "grey": "#9C9693", "white": "#E9E4E0"}
KIT = {"cobalt": "#1D3A8C", "wine": "#7C1E3E", "ink": "#1B1618", "sand": "#F1E2B6", "sky": "#4A86E8",
       "red": "#D7263D", "green": "#3A9D4A", "yellow": "#F3C623", "white": "#FBF8F8", "orange": "#E9772E"}
OPTIONS = {
    "skin": list(SKIN),
    "build": ["medium", "slim", "broad"],
    "face": ["oval", "round", "long"],
    "hair": ["short", "buzz", "curly", "afro", "bob", "long", "ponytail", "bun", "braids", "none"],
    "hair_color": list(HAIR_COLOR),
    "earrings": ["none", "studs", "hoops"],
    "beard": ["none", "stubble", "goatee", "short", "full"],
    "moustache": ["none", "moustache", "handlebar"],
    "glasses": ["none", "round", "square", "shades"],
    "headwear": ["helmet", "cap", "none"],
    "helmet_color": list(KIT),
    "jersey": list(KIT),
    "accent": list(KIT),
    "pattern": ["band", "sash", "hoops", "plain"],
}
DEFAULT = {"skin": "s3", "build": "medium", "face": "oval", "hair": "short", "hair_color": "brown",
           "earrings": "none", "beard": "none", "moustache": "none",
           "glasses": "none", "headwear": "helmet", "helmet_color": "white", "jersey": "cobalt",
           "accent": "sand", "pattern": "band"}


def clean(spec: dict | None) -> dict:
    """A complete, valid spec: unknown keys dropped, unknown values replaced by the default.
    Specs saved before beard and moustache were separate (beard "moustache", or a short or full beard
    that always came with one) keep looking the same."""
    spec = dict(spec or {})
    if "moustache" not in spec:
        if spec.get("beard") == "moustache":
            spec["beard"], spec["moustache"] = "none", "moustache"
        elif spec.get("beard") in ("short", "full"):
            spec["moustache"] = "moustache"
    return {k: spec[k] if isinstance(spec.get(k), str) and spec[k] in OPTIONS[k] else DEFAULT[k] for k in OPTIONS}


def _shade(hex_color: str, f: float) -> str:
    """Darker (f < 1) or lighter (f > 1) version of a colour."""
    h = hex_color.lstrip("#")
    rgb = [int(h[i:i + 2], 16) for i in (0, 2, 4)]
    if f < 1:
        rgb = [round(c * f) for c in rgb]
    else:
        rgb = [round(c + (255 - c) * (f - 1)) for c in rgb]
    return "#" + "".join(f"{max(0, min(255, c)):02X}" for c in rgb)


def avatar_svg(spec: dict | None = None, size: int = 200, mono: str | None = None, title: str = "Rider avatar",
               standalone: bool = True, uid: str = "a") -> str:
    """The avatar as SVG (viewBox 200 x 240). mono: draw everything in tints of one colour (for the
    quiet background behind a ride card's map). standalone: include the <svg> wrapper."""
    s = clean(spec)
    skin = SKIN[s["skin"]]
    hair = HAIR_COLOR[s["hair_color"]]
    jersey, accent, lid = KIT[s["jersey"]], KIT[s["accent"]], KIT[s["helmet_color"]]
    ink = "#1B1618"
    if mono:  # tints of one colour, lighter = nearer
        skin, hair, jersey, accent, lid, ink = (_shade(mono, 1.35), _shade(mono, 1.12), _shade(mono, 1.2),
                                                _shade(mono, 1.45), _shade(mono, 1.55), _shade(mono, 1.05))
    skin_dark = _shade(skin, 0.86)
    rx, ry = {"oval": (40, 49), "round": (44, 45), "long": (37, 53)}[s["face"]]
    cx, cy = 100, 112
    top = cy - ry
    parts: list[str] = []
    add = parts.append

    covered = s["headwear"] != "none"
    style = s["hair"]
    # Shoulders: three builds (30 Nov 2026), the neck in proportion.
    body, neck = {"slim": ("M34 240 C36 200 62 182 100 180 C138 182 164 200 166 240 Z", 12),
                  "medium": ("M18 240 C20 196 52 178 100 176 C148 178 180 196 182 240 Z", 14),
                  "broad": ("M6 240 C8 192 44 174 100 172 C156 174 192 192 194 240 Z", 16)}[s["build"]]

    # Hair that sits behind the head goes first: a big round afro, or a bun under a helmet or cap.
    if style == "afro":
        add(f'<circle cx="{cx}" cy="{top + 30}" r="{rx + 20}" fill="{hair}"/>')

    # Shoulders and jersey.
    add(f'<path d="{body}" fill="{jersey}"/>')
    add(f'<clipPath id="kit-{uid}"><path d="{body}"/></clipPath>')
    if s["pattern"] == "band":
        add(f'<rect x="0" y="206" height="14" width="200" fill="{accent}" clip-path="url(#kit-{uid})"/>')
    elif s["pattern"] == "sash":
        add(f'<path d="M40 178 L66 178 L170 240 L140 240 Z" fill="{accent}" clip-path="url(#kit-{uid})"/>')
    elif s["pattern"] == "hoops":
        for y in (196, 214, 232):
            add(f'<rect x="0" y="{y}" height="8" width="200" fill="{accent}" clip-path="url(#kit-{uid})"/>')
    # Collar and zip.
    add(f'<path d="M82 178 Q100 192 118 178 L114 176 Q100 186 86 176 Z" fill="{_shade(jersey, 0.75)}"/>')
    add(f'<line x1="100" y1="188" x2="100" y2="240" stroke="{_shade(jersey, 0.7)}" stroke-width="2"/>')

    # Long hair and a bob fall behind the neck, over the jersey: a rounded fall with soft ends.
    if style == "long":
        add(f'<path d="M{cx - rx - 4} {cy - 20} Q{cx - rx - 16} {cy + 50} {cx - rx - 10} {cy + 96} '
            f'Q{cx - rx + 2} {cy + 106} {cx - rx + 12} {cy + 94} L{cx + rx - 12} {cy + 94} '
            f'Q{cx + rx - 2} {cy + 106} {cx + rx + 10} {cy + 96} Q{cx + rx + 16} {cy + 50} {cx + rx + 4} {cy - 20} Z" '
            f'fill="{hair}"/>')
    elif style == "bob":
        add(f'<path d="M{cx - rx - 6} {cy - 16} Q{cx - rx - 12} {cy + 22} {cx - rx - 6} {cy + 40} '
            f'L{cx + rx + 6} {cy + 40} Q{cx + rx + 12} {cy + 22} {cx + rx + 6} {cy - 16} Z" fill="{hair}"/>')
    elif style == "ponytail":
        # Out the back and over the shoulder, with a band in the kit's accent colour.
        add(f'<path d="M{cx + rx - 10} {cy - 12} Q{cx + rx + 30} {cy + 4} {cx + rx + 22} {cy + 58} '
            f'Q{cx + rx + 16} {cy + 84} {cx + rx + 2} {cy + 92} Q{cx + rx + 10} {cy + 60} {cx + rx - 6} {cy + 20} Z" '
            f'fill="{hair}"/>')
        add(f'<path d="M{cx + rx + 2} {cy - 6} L{cx + rx + 14} {cy - 2}" stroke="{accent}" stroke-width="6" '
            f'stroke-linecap="round"/>')
    elif style == "bun" and covered:
        add(f'<circle cx="{cx + rx - 6}" cy="{cy + 34}" r="15" fill="{hair}"/>')

    # Neck, ears, head.
    add(f'<path d="M{cx - neck} {cy + ry - 14} L{cx - neck} 182 Q{cx} 190 {cx + neck} 182 L{cx + neck} {cy + ry - 14} Z" '
        f'fill="{skin_dark}"/>')
    add(f'<ellipse cx="{cx - rx + 1}" cy="{cy + 6}" rx="7" ry="11" fill="{skin_dark}"/>')
    add(f'<ellipse cx="{cx + rx - 1}" cy="{cy + 6}" rx="7" ry="11" fill="{skin_dark}"/>')
    add(f'<ellipse cx="{cx}" cy="{cy}" rx="{rx}" ry="{ry}" fill="{skin}"/>')

    # Earrings, at the lobes: gold with a thin dark edge, so they show on every skin tone (30 Nov 2026).
    gold, edge = ("#F2C230", ink) if not mono else (ink, ink)
    for ex in (cx - rx, cx + rx):
        if s["earrings"] == "studs":
            add(f'<circle cx="{ex}" cy="{cy + 16}" r="4.6" fill="{gold}" stroke="{edge}" stroke-width="1.4"/>')
        elif s["earrings"] == "hoops":
            add(f'<circle cx="{ex}" cy="{cy + 24}" r="7.5" fill="none" stroke="{edge}" stroke-width="5.2"/>')
            add(f'<circle cx="{ex}" cy="{cy + 24}" r="7.5" fill="none" stroke="{gold}" stroke-width="3"/>')

    # Braids: two plaits over the shoulders, drawn as dots (our dot look), tied in the accent colour.
    if style == "braids":
        for side in (-1, 1):
            bx = cx + side * (rx - 2)
            for k in range(7):
                add(f'<circle cx="{bx + side * (3 if k % 2 else 0):.1f}" cy="{cy + 6 + k * 13}" r="8" fill="{hair}"/>')
            add(f'<rect x="{bx - 6}" y="{cy + 88}" height="5" width="12" rx="2" fill="{accent}"/>')

    # Hair on top (under any headwear, where it shows).
    if style == "curly":
        for i in range(9):
            if covered and 1 < i < 7:
                continue   # under a cap or helmet only the curls at the sides show
            x = cx - rx + 4 + i * (2 * rx - 8) / 8
            y = top + 12 - (12 if 2 <= i <= 6 else 2) + (14 if covered else 0)
            add(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="11" fill="{hair}"/>')
    elif style == "afro":
        if not covered:
            add(f'<path d="M{cx - rx} {cy - 4} Q{cx - rx} {top + 4} {cx} {top + 2} Q{cx + rx} {top + 4} {cx + rx} {cy - 4} '
                f'Q{cx + rx - 10} {top + 22} {cx} {top + 20} Q{cx - rx + 10} {top + 22} {cx - rx} {cy - 4} Z" fill="{hair}"/>')
    elif style == "bob" and not covered:
        # Straight bangs across the forehead.
        add(f'<path d="M{cx - rx - 2} {cy - 4} Q{cx - rx} {top - 4} {cx} {top - 6} Q{cx + rx} {top - 4} {cx + rx + 2} {cy - 4} '
            f'L{cx + rx - 4} {top + 22} L{cx - rx + 4} {top + 22} Z" fill="{hair}"/>')
    elif style in ("short", "long") or (style == "buzz" and not covered):
        thick = 8 if style == "buzz" else 16
        add(f'<path d="M{cx - rx} {cy - 8} Q{cx - rx} {top - 4} {cx} {top - 6} Q{cx + rx} {top - 4} {cx + rx} {cy - 8} '
            f'Q{cx + rx - 6} {top + thick} {cx + 10} {top + thick - 2} Q{cx - 18} {top + thick + 4} {cx - rx} {cy - 8} Z" '
            f'fill="{hair}"/>')
    elif style in ("ponytail", "bun", "braids") and not covered:
        # Pulled back: close to the head, with a parting.
        add(f'<path d="M{cx - rx + 1} {cy - 6} Q{cx - rx} {top - 2} {cx} {top - 4} Q{cx + rx} {top - 2} {cx + rx - 1} {cy - 6} '
            f'Q{cx + rx - 8} {top + 10} {cx + 4} {top + 8} Q{cx - 16} {top + 10} {cx - rx + 1} {cy - 6} Z" fill="{hair}"/>')
        if style == "bun":
            add(f'<circle cx="{cx}" cy="{top - 12}" r="15" fill="{hair}"/>')

    # Beard and moustache: two separate choices, so any combination works (stubble + moustache...).
    jaw = f"M{cx - rx + 4} {cy + 2} Q{cx - rx + 6} {cy + ry} {cx} {cy + ry + 2} Q{cx + rx - 6} {cy + ry} {cx + rx - 4} {cy + 2}"
    if s["beard"] == "stubble":
        add(f'<path d="{jaw} Q{cx} {cy + 26} {cx - rx + 4} {cy + 2} Z" fill="{hair}" opacity="0.28"/>')
    elif s["beard"] in ("short", "full"):
        inner = cy + 20 if s["beard"] == "short" else cy + 16
        add(f'<path d="{jaw} Q{cx + 14} {inner} {cx} {inner + 6} Q{cx - 14} {inner} {cx - rx + 4} {cy + 2} Z" fill="{hair}"/>')
    elif s["beard"] == "goatee":
        add(f'<path d="M{cx - 12} {cy + 32} Q{cx} {cy + 30} {cx + 12} {cy + 32} Q{cx + 12} {cy + ry - 2} {cx} {cy + ry + 3} '
            f'Q{cx - 12} {cy + ry - 2} {cx - 12} {cy + 32} Z" fill="{hair}"/>')
    if s["moustache"] == "moustache":
        add(f'<path d="M{cx - 14} {cy + 22} Q{cx} {cy + 14} {cx + 14} {cy + 22} Q{cx} {cy + 19} {cx - 14} {cy + 22} Z" '
            f'fill="{hair}" stroke="{hair}" stroke-width="3" stroke-linejoin="round"/>')
    elif s["moustache"] == "handlebar":
        add(f'<path d="M{cx} {cy + 17} Q{cx + 12} {cy + 15} {cx + 17} {cy + 22} Q{cx + 22} {cy + 26} {cx + 24} {cy + 18} '
            f'Q{cx + 22} {cy + 30} {cx + 13} {cy + 25} Q{cx + 6} {cy + 22} {cx} {cy + 23} '
            f'Q{cx - 6} {cy + 22} {cx - 13} {cy + 25} Q{cx - 22} {cy + 30} {cx - 24} {cy + 18} '
            f'Q{cx - 22} {cy + 26} {cx - 17} {cy + 22} Q{cx - 12} {cy + 15} {cx} {cy + 17} Z" fill="{hair}"/>')

    # Face: eyes, nose, smile (the brows go on after any glasses, so they sit clear of the frames).
    ey = cy - 2
    for dx in (-15, 15):
        add(f'<ellipse cx="{cx + dx}" cy="{ey}" rx="3.6" ry="4.4" fill="{ink}"/>')
    add(f'<path d="M{cx + 1} {ey + 6} Q{cx + 5} {ey + 16} {cx - 2} {ey + 17}" fill="none" stroke="{skin_dark}" '
        f'stroke-width="2.5" stroke-linecap="round"/>')
    mouth = ink if s["beard"] not in ("short", "full") and s["moustache"] == "none" else _shade(hair, 1.7)
    add(f'<path d="M{cx - 9} {cy + 28} Q{cx} {cy + 34} {cx + 9} {cy + 28}" fill="none" stroke="{mouth}" '
        f'stroke-width="2.5" stroke-linecap="round"/>')

    # Glasses.
    if s["glasses"] in ("round", "square"):
        for dx in (-15, 15):
            if s["glasses"] == "round":
                add(f'<circle cx="{cx + dx}" cy="{ey}" r="10" fill="none" stroke="{ink}" stroke-width="2.5"/>')
            else:
                add(f'<rect x="{cx + dx - 10}" y="{ey - 7}" height="14" width="20" rx="3" fill="none" stroke="{ink}" stroke-width="2.5"/>')
        add(f'<line x1="{cx - 5}" y1="{ey - 1}" x2="{cx + 5}" y2="{ey - 1}" stroke="{ink}" stroke-width="2.5"/>')
    elif s["glasses"] == "shades":
        # One dark wraparound lens, inside the face on every face shape.
        lens, w = ("#2B2528" if not mono else ink), min(rx - 2, 33)
        add(f'<path d="M{cx - w} {ey - 6} Q{cx} {ey - 13} {cx + w} {ey - 6} L{cx + w - 2} {ey + 4} '
            f'Q{cx + 16} {ey + 12} {cx + 3} {ey + 4} L{cx - 3} {ey + 4} Q{cx - 16} {ey + 12} {cx - w + 2} {ey + 4} Z" '
            f'fill="{lens}"/>')
        add(f'<path d="M{cx - 24} {ey - 3} Q{cx - 16} {ey - 7} {cx - 7} {ey - 3}" fill="none" stroke="#FFFFFF" '
            f'stroke-width="2" opacity="0.5" stroke-linecap="round"/>')

    # Brows: higher with glasses on, and over shades, so nothing pokes out from behind the frames.
    lift = 4 if s["glasses"] != "none" else 0
    for dx in (-15, 15):
        add(f'<path d="M{cx + dx - 7} {ey - 10 - lift} Q{cx + dx} {ey - 14 - lift} {cx + dx + 7} {ey - 10 - lift}" '
            f'fill="none" stroke="{hair if not mono else ink}" stroke-width="3" stroke-linecap="round"/>')

    # Headwear.
    if s["headwear"] == "helmet":
        add(f'<path d="M{cx - rx - 8} {cy - 12} Q{cx - rx - 8} {top - 22} {cx} {top - 24} Q{cx + rx + 8} {top - 22} '
            f'{cx + rx + 8} {cy - 12} Q{cx + rx} {cy - 18} {cx + rx - 6} {cy - 16} L{cx - rx + 6} {cy - 16} '
            f'Q{cx - rx} {cy - 18} {cx - rx - 8} {cy - 12} Z" fill="{lid}"/>')
        vent = _shade(lid, 0.7) if lid != KIT["ink"] else "#3A3336"
        for dx, w in ((-24, 9), (-6, 12), (14, 9)):
            add(f'<path d="M{cx + dx} {top - 14} Q{cx + dx + w / 2} {top - 19} {cx + dx + w} {top - 14} L{cx + dx + w - 1} {top + 4} '
                f'L{cx + dx + 1} {top + 4} Z" fill="{vent}"/>')
        add(f'<path d="M{cx - rx - 8} {cy - 12} Q{cx} {cy - 24} {cx + rx + 8} {cy - 12}" fill="none" stroke="{accent}" stroke-width="4"/>')
        add(f'<path d="M{cx - rx + 2} {cy - 10} L{cx - rx + 6} {cy + 30}" stroke="{ink}" stroke-width="2.5" opacity="0.8"/>')
        add(f'<path d="M{cx + rx - 2} {cy - 10} L{cx + rx - 6} {cy + 30}" stroke="{ink}" stroke-width="2.5" opacity="0.8"/>')
    elif s["headwear"] == "cap":
        # A cycling cap: the crown hugs the head, a stripe down the middle, the short peak turned down.
        edge = cy - 14                      # where the cap meets the forehead (at the sides)
        crown = (f"M{cx - rx - 3} {edge + 2} C{cx - rx - 3} {top - 4} {cx - rx * 0.55} {top - 14} {cx} {top - 14} "
                 f"C{cx + rx * 0.55} {top - 14} {cx + rx + 3} {top - 4} {cx + rx + 3} {edge + 2} "
                 f"Q{cx} {edge - 8} {cx - rx - 3} {edge + 2} Z")
        add(f'<clipPath id="cap-{uid}"><path d="{crown}"/></clipPath>')
        add(f'<path d="{crown}" fill="{lid}"/>')
        add(f'<rect x="{cx - 7}" y="{top - 16}" height="{edge - top + 18}" width="14" fill="{accent}" clip-path="url(#cap-{uid})"/>')
        add(f'<path d="M{cx - rx - 3} {edge + 2} Q{cx} {edge - 8} {cx + rx + 3} {edge + 2}" fill="none" '
            f'stroke="{_shade(lid, 0.78)}" stroke-width="3"/>')
        peak = _shade(lid, 0.82)
        add(f'<path d="M{cx - 27} {edge - 3} Q{cx} {edge - 9} {cx + 27} {edge - 3} Q{cx + 24} {edge + 9} {cx} {edge + 10} '
            f'Q{cx - 24} {edge + 9} {cx - 27} {edge - 3} Z" fill="{peak}"/>')
        add(f'<rect x="{cx - 7}" y="{edge - 7}" height="16" width="14" fill="{_shade(accent, 0.85)}" '
            f'clip-path="url(#peak-{uid})"/>')
        add(f'<clipPath id="peak-{uid}"><path d="M{cx - 27} {edge - 3} Q{cx} {edge - 9} {cx + 27} {edge - 3} '
            f'Q{cx + 24} {edge + 9} {cx} {edge + 10} Q{cx - 24} {edge + 9} {cx - 27} {edge - 3} Z"/></clipPath>')

    inner = "".join(parts)
    if not standalone:
        return inner
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 240" width="{size}" height="{round(size * 1.2)}" '
            f'role="img" aria-label="{html.escape(title)}">{inner}</svg>')


def silhouette_svg(size: int = 200, color: str = "#C9D3F2", title: str = "No avatar yet", uid: str = "s") -> str:
    """A plain head-and-shoulders shape for riders who haven't made an avatar (never someone else's face)."""
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 240" width="{size}" height="{round(size * 1.2)}" '
            f'role="img" aria-label="{html.escape(title)}">'
            f'<path d="M18 240 C20 196 52 178 100 176 C148 178 180 196 182 240 Z" fill="{color}"/>'
            f'<path d="M86 150 L86 182 Q100 190 114 182 L114 150 Z" fill="{_shade(color, 0.9)}"/>'
            f'<ellipse cx="100" cy="112" rx="40" ry="49" fill="{color}"/></svg>')



def choices_svg(spec: dict | None, key: str, cols: int = 5, cell_w: int = 100, cell_h: int = 112) -> str:
    """One sheet of every choice for a part, each drawn as the rider's own avatar with that choice (the
    builder's drawn choices, 30 Nov 2026). Cells run left to right in OPTIONS order, `cols` to a row, each
    cropped to head and shoulders. One SVG for the row, so the phone draws one picture, not ten."""
    if key not in OPTIONS:
        raise ValueError(f"unknown part: {key}")
    base = clean(spec)
    opts = OPTIONS[key]
    rows = -(-len(opts) // cols)
    cells = []
    for i, choice in enumerate(opts):
        x, y = (i % cols) * cell_w, (i // cols) * cell_h
        inner = avatar_svg({**base, key: choice}, standalone=False, uid=f"c{key}{i}")
        # px units: the phone's SVG view resizes plain width/height pairs, and these cells must keep theirs.
        cells.append(f'<svg x="{x}" y="{y}" width="{cell_w}px" height="{cell_h}px" viewBox="10 26 180 202">{inner}</svg>')
    w, h = cols * cell_w, rows * cell_h
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}" width="{w}" height="{h}" '
            f'role="img" aria-label="{html.escape(key)} choices">{"".join(cells)}</svg>')
