"""Grid ERD renderer: hand/annealed grid placement + channel routing with
right-angle connectors and crow's foot ends attached to the exact FK/PK rows."""
import csv, sys, random, math, json
from collections import defaultdict

COLS_CSV, FKS_CSV, OUT = sys.argv[1], sys.argv[2], sys.argv[3]
LAYOUT = globals().get("LAYOUT_OVERRIDE") or json.load(open(sys.argv[4]))

# ---------- data ----------
import os
UNIQ = set()
_u = os.path.join(os.path.dirname(os.path.abspath(COLS_CSV)), "uniq.csv")
if os.path.exists(_u):
    UNIQ = {tuple(r) for r in csv.reader(open(_u)) if r}
cols = defaultdict(list)
for rel, num, name, typ, notnull, pk, fk in csv.reader(open(COLS_CSV)):
    # show types exactly as Lucidchart's import does (information_schema
    # data_type + character length): numeric has no precision, timestamps
    # keep their full name.
    import re as _re
    typ = _re.sub(r"^numeric\(.*\)$", "numeric", typ)
    flags = []   # Lucidchart-style keys: PK, FK, AK (single-column UNIQUE)
    if pk == "t": flags.append("PK")
    if fk == "t": flags.append("FK")
    if (rel, name) in UNIQ: flags.append("AK")
    cols[rel].append((name, typ, ",".join(flags), pk == "t"))
tables = sorted(cols)
fks = []
for name, child, parent, colnames, notnull, unique in csv.reader(open(FKS_CSV)):
    fks.append(dict(child=child, parent=parent, cols=colnames.split(","),
                    notnull=notnull == "t", unique=unique == "t"))

# ---------- metrics ----------
from PIL import ImageFont
FONT = "Liberation Sans"
FS = 14
_f = ImageFont.truetype("/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf", FS)
tw = lambda s: _f.getlength(s)
RH = 24           # row height
HH = 26           # header height
PAD = 7
def tsize(t):
    """returns width, height, (x of name column divider, x of type column divider)"""
    c = cols[t]
    wk = max([tw(f) for *_, f, _ in c] + [tw("PK")])
    wn = max(tw(n) for n, *_ in c); wt = max(tw(ty) for _, ty, *_ in c)
    d1 = wk + 2 * PAD
    d2 = d1 + wn + 2 * PAD + 4
    w = max(d2 + wt + 2 * PAD + 8, tw(t) + 40)
    return w, HH + len(c) * RH + 4, (d1, d2)
SIZE = {t: tsize(t) for t in tables}

def rowy(t, colname):
    for i, (n, *_) in enumerate(cols[t]):
        if n == colname:
            return HH + 2 + i * RH + RH / 2
    raise KeyError(colname)

def pk_row(t):
    for i, c in enumerate(cols[t]):
        if c[3]:
            return c[0]

# ---------- placement ----------
place = {t: tuple(v) for t, v in LAYOUT["place"].items()}
assert set(place) == set(tables), set(tables) ^ set(place)
assert len(set(place.values())) == len(place), "two tables in one cell"
ncol = max(c for c, r in place.values()) + 1
nrow = max(r for c, r in place.values()) + 1

# ---------- routing plan (lanes) ----------
# gutter g sits left of column g (g = 0..ncol); corridor k sits above row k (k = 0..nrow)
gut_lanes = defaultdict(list)    # g -> list of edge ids
cor_lanes = defaultdict(list)
plans = []
for i, e in enumerate(fks):
    c1, r1 = place[e["child"]]; c2, r2 = place[e["parent"]]
    if e["child"] == e["parent"]:
        g1 = g2 = c1 + 1; s1 = s2 = "R"
    elif c2 > c1:
        g1, s1 = c1 + 1, "R"; g2, s2 = c2, "L"
    elif c2 < c1:
        g1, s1 = c1, "L"; g2, s2 = c2 + 1, "R"
    else:
        # same column: use the side the layout prefers (default right)
        side = LAYOUT.get("sameside", {}).get(f'{e["child"]}>{e["parent"]}', "R")
        g = c1 + 1 if side == "R" else c1
        g1 = g2 = g; s1 = s2 = side
    p = dict(i=i, g1=g1, g2=g2, s1=s1, s2=s2, r1=r1, r2=r2)
    gut_lanes[g1].append(i)
    if g2 != g1:
        k = LAYOUT.get("corridor", {}).get(f'{e["child"]}>{e["parent"]}')
        if k is None:
            lo, hi = sorted((r1, r2))
            k = lo + 1 if hi > lo else r1 + 1
        p["k"] = k
        cor_lanes[k].append(i)
        gut_lanes[g2].append(i)
    plans.append(p)

LANE = 9
GMIN = 50
gw = {g: max(GMIN, (len(gut_lanes[g]) + 1) * LANE + 30) for g in range(ncol + 1)}
cw_ = {k: max(30, (len(cor_lanes[k]) + 1) * LANE + 16) for k in range(nrow + 1)}
colw = [max([SIZE[t][0] for t, (c, r) in place.items() if c == ci] + [150]) for ci in range(ncol)]
rowh = [max([SIZE[t][1] for t, (c, r) in place.items() if r == ri] + [60]) for ri in range(nrow)]
TITLE = 10
colx = []; x = gw[0]
for ci in range(ncol):
    colx.append(x); x += colw[ci] + gw[ci + 1]
W = x
rowy0 = []; y = TITLE + cw_[0]
for ri in range(nrow):
    rowy0.append(y); y += rowh[ri] + cw_[ri + 1]
H = y + 10

def tbox(t):
    c, r = place[t]
    w, h, _ = SIZE[t]
    x0 = colx[c] + (colw[c] - w) / 2 if LAYOUT.get("center", True) else colx[c]
    return x0, rowy0[r], w, h

# gutter x range / corridor y range
def gut_x(g):
    left = colx[g - 1] + colw[g - 1] if g > 0 else 0
    return left
def cor_y(k):
    return rowy0[k - 1] + rowh[k - 1] if k > 0 else TITLE

# endpoints
def endpoint(t, colname, side):
    x0, y0, w, h = tbox(t)
    y = y0 + rowy(t, colname)
    return (x0 + w if side == "R" else x0), y

# order lanes in each gutter by mid y to reduce crossings
def pts_for(p, lane_g1, lane_g2, lane_k):
    e = fks[p["i"]]
    a = endpoint(e["child"], e["cols"][0], p["s1"])
    b = endpoint(e["parent"], pk_row(e["parent"]), p["s2"])
    return a, b

ends = {}
for p in plans:
    e = fks[p["i"]]
    ends[p["i"]] = (endpoint(e["child"], e["cols"][0], p["s1"]),
                    endpoint(e["parent"], pk_row(e["parent"]), p["s2"]))

# Where mandatory (||) and optional (|o) edges arrive at the same PK point,
# split them into two ports a few px apart so the marks don't overlap.
SMALL = set()
from collections import defaultdict as _dd
_grp = _dd(list)
for p in plans:
    _grp[ends[p["i"]][1]].append(p["i"])
for pt, ids in _grp.items():
    kinds = {fks[i]["notnull"] for i in ids}
    if len(kinds) > 1:
        for i in ids:
            dy = -6 if fks[i]["notnull"] else 6
            a, (bx, by) = ends[i]
            ends[i] = (a, (bx, by + dy))
            SMALL.add(i)

lane_of = {}  # (kind, idx, edge) -> coordinate
for g, lst in gut_lanes.items():
    def key(i):
        (ax, ay), (bx, by) = ends[i]
        p = plans[i]
        span = abs(ay - by) if p["g1"] == p["g2"] else 0
        return span
    # shorter spans closer to the tables reduces crossings
    lst.sort(key=key)
    base = gut_x(g)
    width = gw[g]
    n = len(lst)
    start = base + (width - (n - 1) * LANE) / 2
    for j, i in enumerate(lst):
        lane_of[("g", g, i)] = start + j * LANE
for k, lst in cor_lanes.items():
    lst.sort(key=lambda i: min(ends[i][0][0], ends[i][1][0]))
    base = cor_y(k); hgt = cw_[k]; n = len(lst)
    start = base + (hgt - (n - 1) * LANE) / 2
    for j, i in enumerate(lst):
        lane_of[("k", k, i)] = start + j * LANE

STUB = 22  # straight run out of the table so the marks are readable
paths = []
for p in plans:
    i = p["i"]; (ax, ay), (bx, by) = ends[i]
    sa = 1 if p["s1"] == "R" else -1
    sb = 1 if p["s2"] == "R" else -1
    lx1 = lane_of[("g", p["g1"], i)]
    if p["g1"] == p["g2"]:
        pts = [(ax, ay), (lx1, ay), (lx1, by), (bx, by)]
    else:
        lx2 = lane_of[("g", p["g2"], i)]
        ky = lane_of[("k", p["k"], i)]
        pts = [(ax, ay), (lx1, ay), (lx1, ky), (lx2, ky), (lx2, by), (bx, by)]
    paths.append((i, pts, sa, sb))

# ---------- svg ----------
def esc(s):
    return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
out = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{W:.0f}" height="{H:.0f}" '
       f'viewBox="0 0 {W:.0f} {H:.0f}" font-family="{FONT}">',
       f'<rect width="100%" height="100%" fill="white"/>']

# area labels (optional)
for lab in LAYOUT.get("labels", []):
    c, r, text = lab
    x0 = colx[c]; y0 = rowy0[r] - 6
    out.append(f'<text x="{x0:.0f}" y="{y0:.0f}" font-family="DejaVu Sans" font-size="13" '
               f'font-weight="bold" fill="#555">{esc(text)}</text>')

def line(pts, color="#222"):
    d = "M" + " L".join(f"{x:.1f},{y:.1f}" for x, y in pts)
    return f'<path d="{d}" fill="none" stroke="{color}" stroke-width="1.2"/>'

def mark(x, y, s, kind, k=1.0):
    """s = +1 if line leaves to the right of the table edge, -1 to the left."""
    o = []
    s = s * 1.0
    hh = 6 * k if k < 1 else 6
    L = lambda x1, y1, x2, y2: o.append(
        f'<line x1="{x1:.1f}" y1="{y1:.1f}" x2="{x2:.1f}" y2="{y2:.1f}" stroke="#222" stroke-width="1.3"/>')
    C = lambda cx: o.append(f'<circle cx="{cx:.1f}" cy="{y:.1f}" r="{3.2 if k < 1 else 4}" fill="white" stroke="#222" stroke-width="1.3"/>')
    if kind == "one":        # ||
        L(x + s * 7, y - hh, x + s * 7, y + hh); L(x + s * 12, y - hh, x + s * 12, y + hh)
    elif kind == "zone":     # |o
        L(x + s * 7, y - hh, x + s * 7, y + hh); C(x + s * 16)
    elif kind == "zmany":    # o<  crow touching the table
        L(x, y - 6, x + s * 11, y); L(x, y + 6, x + s * 11, y); L(x, y, x + s * 11, y); C(x + s * 16)
    return "".join(o)

for i, pts, sa, sb in paths:
    out.append(line(pts))
for i, pts, sa, sb in paths:
    e = fks[i]
    (ax, ay), (bx, by) = pts[0], pts[-1]
    out.append(mark(ax, ay, sa, "zone" if e["unique"] else "zmany"))
    out.append(mark(bx, by, sb, "one" if e["notnull"] else "zone", 0.6 if i in SMALL else 1.0))

for t in tables:
    x0, y0, w, h = tbox(t)
    _, _, (d1, d2) = SIZE[t]
    out.append(f'<rect x="{x0:.1f}" y="{y0:.1f}" width="{w:.1f}" height="{h:.1f}" rx="5" ry="5" '
               f'fill="white" stroke="#333" stroke-width="1.2"/>')
    out.append(f'<text x="{x0 + w/2:.1f}" y="{y0 + 18:.1f}" text-anchor="middle" font-size="{FS}" fill="#222">{t}</text>')
    out.append(f'<line x1="{x0:.1f}" y1="{y0 + HH:.1f}" x2="{x0 + w:.1f}" y2="{y0 + HH:.1f}" stroke="#333" stroke-width="1.2"/>')
    for dx in (d1, d2):
        out.append(f'<line x1="{x0 + dx:.1f}" y1="{y0 + HH:.1f}" x2="{x0 + dx:.1f}" y2="{y0 + h:.1f}" stroke="#333" stroke-width="1"/>')
    for j, (n, ty, f, ispk) in enumerate(cols[t]):
        yy = y0 + HH + 2 + j * RH + RH / 2 + 5
        out.append(f'<text x="{x0 + d1/2:.1f}" y="{yy:.1f}" text-anchor="middle" font-size="{FS}" fill="#222">{f}</text>')
        out.append(f'<text x="{x0 + d1 + PAD:.1f}" y="{yy:.1f}" font-size="{FS}" fill="#222">{esc(n)}</text>')
        out.append(f'<text x="{x0 + d2 + PAD:.1f}" y="{yy:.1f}" font-size="{FS}" fill="#222">{esc(ty)}</text>')
out.append("</svg>")
if OUT != "-":
    open(OUT, "w").write("\n".join(out))

# stats
def segs(pts):
    return list(zip(pts, pts[1:]))
cross = 0
allsegs = [(i, s) for i, pts, *_ in paths for s in segs(pts)]
for a in range(len(allsegs)):
    for b in range(a + 1, len(allsegs)):
        i, ((x1, y1), (x2, y2)) = allsegs[a]; j, ((x3, y3), (x4, y4)) = allsegs[b]
        if i == j: continue
        h1 = y1 == y2; h2 = y3 == y4
        if h1 and not h2:
            if min(x1, x2) < x3 < max(x1, x2) and min(y3, y4) < y1 < max(y3, y4): cross += 1
        elif h2 and not h1:
            if min(x3, x4) < x1 < max(x3, x4) and min(y1, y2) < y3 < max(y1, y2): cross += 1
# table hits: segment passing through a table box
hits = []
for i, pts, *_ in paths:
    for (x1, y1), (x2, y2) in segs(pts):
        for t in tables:
            bx0, by0, bw, bh = tbox(t)
            if t in (fks[i]["child"], fks[i]["parent"]) and (x1 in (bx0, bx0 + bw) or x2 in (bx0, bx0 + bw)):
                # stubs touching own table edge are fine
                pass
            if (min(x1, x2) < bx0 + bw - 1 and max(x1, x2) > bx0 + 1 and
                    min(y1, y2) < by0 + bh - 1 and max(y1, y2) > by0 + 1):
                hits.append((fks[i]["child"], fks[i]["parent"], t))
LENGTH = sum(abs(x2-x1)+abs(y2-y1) for i, pts, *_ in paths for (x1,y1),(x2,y2) in segs(pts))
STATS = dict(W=W, H=H, cross=cross, hits=len(hits), length=LENGTH)
if not globals().get("QUIET"):
    print(f"size {W:.0f}x{H:.0f}  crossings {cross}  table-hits {len(hits)}  length {LENGTH:.0f}")
    for h in hits: print("  HIT", h)

if globals().get("SHOW_CONFLICTS", True) and not globals().get("QUIET"):
    from collections import defaultdict as _dd
    pe = _dd(set); ce = _dd(list)
    for i, pts, sa, sb in paths:
        e = fks[i]
        pe[(round(pts[-1][0]), round(pts[-1][1]))].add(("one" if e["notnull"] else "zone", e["child"], e["parent"]))
    for k, v in pe.items():
        if len({x[0] for x in v}) > 1: print("CONFLICT", k, v)
