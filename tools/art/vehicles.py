"""Own vehicle art for WORLDS in the Penzilla look (no external assets):
a bicycle, rendered with tools/art/isorender.py in the Penzilla City Builder
camera. Scale: one Penzilla ground tile (512 px source) is about 4 m, the
Penzilla cars are 4 m long; the bicycle is 1.75 m.

Output (source resolution x 0.5 like the imported Penzilla files):
  assets/vehicles/bicycle_<colour>_front.png  heading screen down-right (+X)
  assets/vehicles/bicycle_<colour>_back.png   heading screen up-left (-X)
  assets/vehicles/bicycle.json                anchor (ground centre) per file
Mirroring gives the other two directions (as with the Penzilla cars).
Usage: python -I tools/art/vehicles.py
"""
import os, sys, json
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
from PIL import Image
import isorender as ir
import council_materials as cm

PX_PER_M = 512.0 / (4.0 * np.sqrt(2.0)) * 0.5      # source px per metre x file scale 0.5
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "assets", "vehicles")


def tube(p0, p1, w, mat, part, y=0.0, wy=None):
    """Straight round-ish tube between two points of the bicycle plane (x, z)."""
    p0 = np.array([p0[0], y, p0[1]], float)
    p1 = np.array([p1[0], y, p1[1]], float)
    d = p1 - p0
    d /= np.linalg.norm(d)
    n = np.array([-d[2], 0.0, d[0]])
    wy = w if wy is None else wy
    planes = [(d, d @ p1), (-d, -(d @ p0)), (n, n @ p0 + w), (-n, -(n @ p0) + w),
              ((0, 1, 0), y + wy), ((0, -1, 0), -(y - wy))]
    lo = np.minimum(p0, p1) - w - wy
    hi = np.maximum(p0, p1) + w + wy
    return ir.Solid(planes, None, mat, part, (), (lo, hi))


def bicycle(frame_mat, sg=1.0):
    """sg = +1 heading +X, -1 heading -X (mirrored)."""
    s = []
    X = lambda v: v * sg
    R = 0.34
    for i, x in enumerate((X(-0.55), X(0.55))):
        hole = ir.hcyl('y', -0.2, 0.2, x, R, R - 0.09)
        s.append(ir.hcyl('y', -0.06, 0.06, x, R, R, mat='tyre', part=f"wheel{i}", cuts=[hole]))
        s.append(ir.hcyl('y', -0.03, 0.03, x, R, R - 0.09, mat='rim', part=f"rim{i}", cuts=[ir.hcyl('y', -0.2, 0.2, x, R, R - 0.14)]))
        s.append(ir.hcyl('y', -0.07, 0.07, x, R, 0.07, mat='hub', part=f"hub{i}"))
    bb = (0.0, 0.33)
    seat = (X(-0.16), 0.86)
    head = (X(0.42), 0.86)
    s.append(tube(seat, head, 0.055, frame_mat, "frame"))
    s.append(tube(head, bb, 0.06, frame_mat, "frame"))
    s.append(tube(seat, bb, 0.055, frame_mat, "frame"))
    s.append(tube(bb, (X(-0.55), R), 0.045, frame_mat, "frame"))
    s.append(tube((X(-0.16), 0.86), (X(-0.55), R), 0.04, frame_mat, "frame"))
    s.append(tube(head, (X(0.55), R), 0.05, frame_mat, "fork"))
    s.append(tube((X(-0.2), 0.86), (X(-0.2), 0.98), 0.035, 'hub', "post"))
    s.append(ir.box(*sorted((X(-0.32), X(-0.08)))[:1], -0.09, 0.96, *sorted((X(-0.32), X(-0.08)))[1:], 0.09, 1.05, mat='saddle', part="saddle"))
    s.append(tube((X(0.42), 0.86), (X(0.40), 1.04), 0.04, 'hub', "stem"))
    bx = lambda a, b: sorted((X(a), X(b)))
    s.append(ir.box(bx(0.36, 0.44)[0], -0.26, 1.02, bx(0.36, 0.44)[1], 0.26, 1.06, mat='hub', part="bar"))
    s.append(ir.box(bx(0.35, 0.45)[0], -0.30, 1.01, bx(0.35, 0.45)[1], -0.22, 1.07, mat='grip', part="grip0"))
    s.append(ir.box(bx(0.35, 0.45)[0], 0.22, 1.01, bx(0.35, 0.45)[1], 0.30, 1.07, mat='grip', part="grip1"))
    s.append(ir.hcyl('y', -0.09, 0.09, 0.0, 0.33, 0.07, mat='hub', part="crank"))
    s.append(ir.box(bx(0.36, 0.62)[0], -0.12, 0.62, bx(0.36, 0.62)[1], 0.12, 0.66, mat='rack', part="basket"))
    return s


def render_one(colour_hex, heading, out_path):
    sc = ir.Scene()
    solids = bicycle('frame', 1.0 if heading > 0 else -1.0)
    sc.add(solids)
    mats = {'frame': cm.flat(colour_hex), 'tyre': cm.flat('3b2a3f'), 'rim': cm.flat('d9dde0'),
            'hub': cm.flat('9aa3ab'), 'saddle': cm.flat('5a3a2a'), 'grip': cm.flat('2f2733'), 'rack': cm.flat('c9a26b')}
    img, buf = ir.render(sc, mats, PX_PER_M, ss=4, line_px=(1.2, 0.7, 0.45), log=lambda m: None)
    a = np.clip(img * 255.0 + 0.5, 0, 255).astype(np.uint8)
    im = Image.fromarray(a, 'RGBA')
    box = im.getbbox()
    ax, ay = ir.project((0, 0, 0), buf["origin"], PX_PER_M)
    im = im.crop(box)
    im.save(out_path, optimize=True)
    return [round(float(ax) - box[0], 1), round(float(ay) - box[1], 1)], list(im.size)


def main():
    os.makedirs(OUT, exist_ok=True)
    meta = {"_comment": "Own art (tools/art/vehicles.py). anchor = ground centre of the bicycle in file pixels; files are at source scale x 0.5 (like assets/penzilla).", "file_scale": 0.5, "files": {}}
    for name, hexc in (("red", "c8443a"), ("teal", "2f8f8a"), ("yellow", "e2b23c")):
        for side, heading in (("front", 1), ("back", -1)):
            p = os.path.join(OUT, f"bicycle_{name}_{side}.png")
            anchor, size = render_one(hexc, heading, p)
            meta["files"][f"bicycle_{name}_{side}.png"] = {"anchor": anchor, "size": size}
            print(p, size, anchor)
    json.dump(meta, open(os.path.join(OUT, "bicycle.json"), "w"), indent=1)


if __name__ == "__main__":
    main()
