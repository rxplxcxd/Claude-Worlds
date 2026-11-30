"""Renders the theodd1in voxel vehicles (CC BY-SA 4.0, see
assets/vehicles/vox/LICENSE.md) in the Penzilla look with the own renderer:
voxels -> merged boxes -> Penzilla camera, flat 3-tone shading, plum contour
between colour areas. Same scale as the Penzilla cars (1 voxel = 0.1 m on the Penzilla scale).
Adaptation for the Penzilla look: glass light blue, tyres plum grey,
body colours slightly brighter (listed in assets/vehicles/vox/LICENSE.md).
The source .vox files stay outside the repository; only the renders (an
adaptation, shared under the same licence) are committed.

Usage: python -I tools/art/voxel_vehicles.py <dir with the extracted packs>
Output: assets/vehicles/vox/<name>_front.png / _back.png + vox.json (anchors)
"""
import os, sys, json
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
from PIL import Image
import isorender as ir
import council_materials as cm
import voxel

VOX_M = 0.1
PX_PER_M = 512.0 / (4.0 * np.sqrt(2.0)) * 0.5
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "assets", "vehicles", "vox")

# name -> (relative .vox path, label, family)
SELECTION = {
    "pickup_blue": ("simple/Pickup truck/pickuptruck_blue.vox", "Pick-up", "pickup"),
    "pickup_green": ("simple/Pickup truck/pickuptruck_green.vox", "Pick-up", "pickup"),
    "pickup_orange": ("simple/Pickup truck/pickuptruck_orange.vox", "Pick-up", "pickup"),
    "pickup_white": ("simple/Pickup truck/pickuptruck_white.vox", "Pick-up", "pickup"),
    "sports_blue": ("simple/Sports/sports_blue.vox", "Sportwagen", "sports"),
    "sports_orange": ("simple/Sports/sports_orange.vox", "Sportwagen", "sports"),
    "sedan_brown": ("simple/Standard/standard_brown.vox", "Limousine", "sedan"),
    "sedan_purple": ("simple/Standard/standard_purple.vox", "Limousine", "sedan"),
    "sedan_orange": ("simple/Standard/standard_orange.vox", "Limousine", "sedan"),
    "micro_yellow": ("v2/Cars/Micro/vox/yellow.vox", "Kleinstwagen", "micro"),
    "micro_green": ("v2/Cars/Micro/vox/green.vox", "Kleinstwagen", "micro"),
    "micro_purple": ("v2/Cars/Micro/vox/purple.vox", "Kleinstwagen", "micro"),
    "estate_grey": ("v2/Cars/Standard/vox/grey.vox", "Kombi", "estate"),
    "estate_blue": ("v2/Cars/Standard/vox/blue.vox", "Kombi", "estate"),
    "van_brown": ("v2/Vans/vox/van style3 brown.vox", "Transporter", "van"),
    "van_white_blue": ("v2/Vans/vox/van style2 white-blue.vox", "Transporter", "van"),
    "van_small_white": ("more/Small Vans/van_small_white.vox", "Kastenwagen", "van_small"),
    "flatbed_van_grey": ("more/Flatbed Van/van_flat_grey.vox", "Pritschenwagen", "van_flat"),
    "ice_cream_pink": ("more/Ice Cream Van/van_ice_cream_1_pink.vox", "Eiswagen", "ice_cream"),
    "ice_cream_blue": ("more/Ice Cream Van/van_ice_cream_2_blue.vox", "Eiswagen", "ice_cream"),
    "tanker_light": ("more/Tanker Truck/truck_tanker_light.vox", "Tankwagen", "tanker"),
    "flatbed_truck_dark": ("more/Flatbed Truck/truck_flat_dark.vox", "Pritschen-Lkw", "truck_flat"),
}


def scene_for(boxes, sx, sy, heading):
    """vox x = lateral, y = length, z = up. heading +1: vehicle front to +X
    (screen down-right), -1: to -X. The model's front is at vox y = 0."""
    sc = ir.Scene()
    for (x0, y0, z0, x1, y1, z1, c) in boxes:
        # centre the model on the ground origin
        ax0, ax1 = (sy / 2 - y1) * VOX_M, (sy / 2 - y0) * VOX_M
        if heading < 0:
            ax0, ax1 = -ax1, -ax0
        b0, b1 = (x0 - sx / 2) * VOX_M, (x1 - sx / 2) * VOX_M
        sc.add(ir.box(ax0, b0, z0 * VOX_M, ax1, b1, z1 * VOX_M, mat=f"c{c}", part=f"c{c}"))
    return sc


def penzilla_tone(r, g, b, zrel):
    """Pulls voxel colours towards the Penzilla vehicle look."""
    mx, mn = max(r, g, b), min(r, g, b)
    lum = (0.3 * r + 0.59 * g + 0.11 * b) / 255.0
    neutral = mx - mn < 24
    if neutral and lum < 0.3:
        return "5ec4f2" if zrel > 0.45 else "3b2f42"      # glass above, tyres below
    if neutral and lum < 0.45 and zrel <= 0.45:
        return "8a8496"                                     # hubs, undercarriage
    f = 1.12 if lum < 0.75 else 1.0
    return "%02x%02x%02x" % tuple(min(255, int(v * f + 6)) for v in (r, g, b))


def render(path, heading):
    size, vox, pal = voxel.read_vox(path)
    boxes = voxel.merge_boxes(vox)
    sc = scene_for(boxes, size[0], size[1], heading)
    mats = {}
    zs = {}
    for bx in boxes:
        zs.setdefault(bx[6], []).append((bx[2] + bx[5]) * 0.5)
    for c in set(b[6] for b in boxes):
        r, g, b, a = pal[(c - 1) % 256]
        mats[f"c{c}"] = cm.flat(penzilla_tone(r, g, b, float(np.mean(zs[c])) / max(1, size[2])))
    img, buf = ir.render(sc, mats, PX_PER_M, ss=3, line_px=(1.6, 0.9, 0.0), log=lambda m: None)
    a = np.clip(img * 255.0 + 0.5, 0, 255).astype(np.uint8)
    im = Image.fromarray(a, 'RGBA')
    bb = im.getbbox()
    ax, ay = ir.project((0, 0, 0), buf["origin"], PX_PER_M)
    return im.crop(bb), [round(float(ax) - bb[0], 1), round(float(ay) - bb[1], 1)]


def main():
    src = os.path.abspath(sys.argv[1])
    os.makedirs(OUT, exist_ok=True)
    meta = {"_comment": "Renders of the theodd1in voxel vehicles (CC BY-SA 4.0) by tools/art/voxel_vehicles.py. anchor = ground centre in file px; file scale 0.5 like assets/penzilla.", "files": {}, "kinds": {}}
    only = sys.argv[2:] or list(SELECTION)
    for name in only:
        rel, label, fam = SELECTION[name]
        p = os.path.realpath(os.path.join(src, rel))
        if not p.startswith(src + os.sep):
            raise SystemExit("unsafe path " + rel)
        for side, h in (("front", 1), ("back", -1)):
            im, anchor = render(p, h)
            fn = f"{name}_{side}.png"
            im.save(os.path.join(OUT, fn), optimize=True)
            meta["files"][fn] = {"anchor": anchor, "size": list(im.size)}
        meta["kinds"][name] = {"label": label, "family": fam, "source": rel}
        print(name, "ok", flush=True)
    old = {}
    mp = os.path.join(OUT, "vox.json")
    if os.path.exists(mp) and sys.argv[2:]:
        old = json.load(open(mp))
        old["files"].update(meta["files"])
        old["kinds"].update(meta["kinds"])
        meta = old
    json.dump(meta, open(mp, "w"), indent=1, ensure_ascii=False)


if __name__ == "__main__":
    main()
