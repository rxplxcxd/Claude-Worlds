"""Builds the construction catalog (data/construction/catalog.json) and the
matching entries of tools/assets/penzilla_selection.json from a curated
choice of Penzilla Giant City Builder buildings (docs/CONSTRUCTION_SYSTEM.md).

Footprint and anchor follow the Penzilla canvas convention (measured):
  canvas width 512 -> 1x1, 768 -> 2x1, 1024 -> 2x2 (grid x = towards screen
  bottom-right, y = bottom-left); the footprint's bottom vertex lies
  149 px above the canvas bottom at x = width * fx / (fx + fy).
Usage: python -I tools/construction/build_catalog.py <GiantCityBuilder.zip>
"""
import json, os, sys, zipfile, io
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
COLOURS = ["Blue", "Brown", "Green", "Grey", "Pink", "Red", "White", "Yellow"]
APT = ["Blue", "Green", "Grey", "Pink", "Red", "Yellow"]


def variants():
    out = {}
    # 20 house types, 3 colours each (cycling): 60 family houses
    for t in range(1, 21):
        for k in range(3):
            c = COLOURS[(t * 3 + k) % 8]
            out.setdefault("house", []).append(("Houses/%s/House_Type%d.png" % (c, t), "house_t%d_%s" % (t, c.lower()), {"style": t}))
    for i, c in enumerate(["Blue", "Pink", "Yellow"]):
        for lv in (1, 2, 3):
            out.setdefault("apartment_s", []).append(("Appartments/Appartment_%s_1x1_Level%d.png" % (c, lv), "apt_s_%s_%d" % (c.lower(), lv), {"level": lv}))
    for c in ["Green", "Red"]:
        for lv in (1, 2, 3):
            out.setdefault("apartment_m", []).append(("Appartments/Appartment_%s_1x2_Level%d.png" % (c, lv), "apt_m_%s_%d" % (c.lower(), lv), {"level": lv}))
    for c in ["Grey", "Blue"]:
        for lv in (1, 2, 3):
            out.setdefault("apartment_l", []).append(("Appartments/Appartment_%s_2x2_Level%d.png" % (c, lv), "apt_l_%s_%d" % (c.lower(), lv), {"level": lv}))
    shops = [("Butcher", "Metzgerei"), ("Clothing", "Modeladen"), ("Fish", "Fischladen"), ("Flowers", "Blumenladen"), ("Kiosk", "Kiosk"),
             ("Music", "Musikladen"), ("Pets", "Tierbedarf"), ("Pharmacy", "Apotheke"), ("Tools", "Eisenwaren"), ("Veggies", "Gemüseladen")]
    for key, label in shops:
        out.setdefault("shop_" + key.lower(), []).append(("Shopping/Shop_%s_OneFloor.png" % key, "shop_%s_1" % key.lower(), {"label": label}))
        if key in ("Clothing", "Pharmacy", "Music", "Pets", "Butcher", "Flowers"):
            out["shop_" + key.lower()].append(("Shopping/Shop_%s_TwoFloors.png" % key, "shop_%s_2" % key.lower(), {"label": label}))
    for f, n in [("Groceries_Store", "grocery_store"), ("Shop_Laundromat", "laundromat")]:
        out.setdefault(n, []).append(("Shopping/%s.png" % f, n, {}))
    out["bank"] = [("Shopping/WorkSpace_Bank.png", "bank", {})]
    out["workplace"] = [("Shopping/Workplace_Electrician_OneFloor.png", "work_electrician", {"label": "Elektrowerkstatt"}),
                        ("Shopping/Workplace_Dentist_OneFloor.png", "work_dentist", {"label": "Zahnarztpraxis"})]
    out["cafe"] = [("Restaurants/Cafe.png", "cafe", {}), ("Restaurants/Restaurant_Cake.png", "cafe_cake", {}), ("Restaurants/Restaurant_Breakfast.png", "cafe_breakfast", {})]
    out["bar"] = [("Restaurants/Bar.png", "bar", {})]
    out["restaurant"] = [("Restaurants/Restaurant_%s.png" % k, "rest_%s" % k.lower(), {}) for k in
                         ["Pizza", "Burger", "Chinese", "French", "Grill", "Indian", "Mexican", "Ramen", "Sandwich", "Sushi", "Veggies", "Chicken"]]
    out["hotel"] = [("Public/Hotel_OneFloor.png", "hotel_1", {}), ("Public/Hotel_TwoFloors.png", "hotel_2", {})]
    for f, n in [("Education_School", "school"), ("Public_Library", "library"), ("PostOffice", "post_office"), ("Emergency_PoliceStation", "police_station"),
                 ("Leasure_Museum", "museum"), ("Leasure_Cinema", "cinema"), ("Leasure_Theater", "theater"), ("Doctor_Hospital", "hospital"),
                 ("Park_Pond", "park_pond"), ("Pool", "public_pool"), ("Carpark_1x1", "carpark_s"), ("Carpark_1x2", "carpark_m"), ("GasStation", "gas_station")]:
        out[n] = [("Public/%s.png" % f, n, {})]
    out["street_stand"] = [("Public/StreetStand_%s.png" % k, "stand_%s" % k.lower(), {"label": l}) for k, l in
                           [("Coffee", "Kaffeestand"), ("Flowers", "Blumenstand"), ("Icecream", "Eisstand"), ("NewsPaper", "Zeitungskiosk")]]
    out["garden"] = [("Houses/Garden_Pool.png", "garden_pool", {}), ("Houses/Garden_Driveway.png", "garden_driveway", {})]
    out["construction"] = [("Public/Construction_1x1.png", "construction_1x1", {}), ("Public/Construction_1x2.png", "construction_2x1", {}), ("Public/Construction_2x2.png", "construction_2x2", {})]
    return out


# kind -> rules (category, building type for the simulation, effects, costs)
RULES = {
    "house": {"label": "Wohnhaus", "category": "wohnen", "type": "house", "housing": 4, "cents": 900000, "materials": 18, "hours": 60, "zone": "wohnen"},
    "apartment_s": {"label": "Stadthaus", "category": "wohnen", "type": "apartment", "housing": [6, 8, 10], "cents": 1500000, "materials": 30, "hours": 100, "zone": "wohnen", "min_population": 30},
    "apartment_m": {"label": "Mehrfamilienhaus", "category": "wohnen", "type": "apartment", "housing": [10, 14, 18], "cents": 2600000, "materials": 50, "hours": 160, "zone": "wohnen", "min_population": 40},
    "apartment_l": {"label": "Wohnblock", "category": "wohnen", "type": "apartment", "housing": [16, 22, 28], "cents": 4200000, "materials": 80, "hours": 260, "zone": "wohnen", "min_population": 60},
    "cafe": {"label": "Café", "category": "gastro", "type": "gastro", "business": "gastro", "cents": 1200000, "materials": 22, "hours": 80, "zone": "gewerbe", "min_population": 32},
    "bar": {"label": "Kneipe", "category": "gastro", "type": "gastro", "business": "gastro", "cents": 1100000, "materials": 20, "hours": 75, "zone": "gewerbe", "min_population": 34},
    "restaurant": {"label": "Restaurant", "category": "gastro", "type": "gastro", "business": "gastro", "cents": 1600000, "materials": 28, "hours": 100, "zone": "gewerbe", "min_population": 40},
    "hotel": {"label": "Pension", "category": "gastro", "type": "gastro", "business": "gastro", "cents": 2400000, "materials": 40, "hours": 140, "zone": "gewerbe", "min_population": 50},
    "grocery_store": {"label": "Lebensmittelmarkt", "category": "laden", "type": "shop", "business": "grocer", "cents": 1500000, "materials": 26, "hours": 90, "zone": "gewerbe", "min_population": 40},
    "laundromat": {"label": "Waschsalon", "category": "laden", "type": "shop", "business": "retail", "cents": 900000, "materials": 16, "hours": 60, "zone": "gewerbe", "min_population": 36},
    "bank": {"label": "Sparkasse", "category": "laden", "type": "shop", "business": "retail", "cents": 1800000, "materials": 30, "hours": 110, "zone": "gewerbe", "min_population": 60},
    "workplace": {"label": "Werkstatt / Praxis", "category": "gewerbe", "type": "workshop", "business": "workshop", "cents": 1200000, "materials": 22, "hours": 80, "zone": "gewerbe", "min_population": 36},
    "school": {"label": "Schule", "category": "oeffentlich", "type": "school", "cents": 3600000, "materials": 60, "hours": 220, "zone": "oeffentlich", "min_population": 40, "attract": 0.12},
    "library": {"label": "Bibliothek", "category": "oeffentlich", "type": "library", "cents": 2200000, "materials": 36, "hours": 140, "zone": "oeffentlich", "min_population": 45, "attract": 0.06},
    "post_office": {"label": "Postamt", "category": "oeffentlich", "type": "post_office", "cents": 1600000, "materials": 26, "hours": 100, "zone": "oeffentlich", "min_population": 38, "attract": 0.04},
    "police_station": {"label": "Polizeiwache", "category": "oeffentlich", "type": "police_station", "cents": 2600000, "materials": 44, "hours": 160, "zone": "oeffentlich", "min_population": 50, "attract": 0.08},
    "museum": {"label": "Museum", "category": "kultur", "type": "museum", "cents": 3000000, "materials": 50, "hours": 180, "zone": "oeffentlich", "min_population": 70, "attract": 0.06},
    "cinema": {"label": "Kino", "category": "kultur", "type": "cinema", "business": "gastro", "cents": 2800000, "materials": 46, "hours": 170, "zone": "gewerbe", "min_population": 70, "attract": 0.06},
    "theater": {"label": "Theater", "category": "kultur", "type": "theater", "cents": 3400000, "materials": 56, "hours": 200, "zone": "oeffentlich", "min_population": 90, "attract": 0.07},
    "hospital": {"label": "Krankenhaus", "category": "oeffentlich", "type": "hospital", "cents": 6000000, "materials": 90, "hours": 320, "zone": "oeffentlich", "min_population": 120, "attract": 0.12},
    "park_pond": {"label": "Park mit Teich", "category": "gruen", "type": "park", "cents": 600000, "materials": 6, "hours": 40, "zone": "gruen", "attract": 0.05, "walkable": True},
    "public_pool": {"label": "Freibad", "category": "gruen", "type": "park", "cents": 1800000, "materials": 24, "hours": 110, "zone": "gruen", "min_population": 50, "attract": 0.06},
    "garden": {"label": "Garten", "category": "gruen", "type": "garden", "cents": 150000, "materials": 2, "hours": 10, "zone": "wohnen", "walkable": True},
    "carpark_s": {"label": "Parkplatz", "category": "verkehr", "type": "carpark", "cents": 200000, "materials": 4, "hours": 12, "zone": "any", "walkable": True},
    "carpark_m": {"label": "Großer Parkplatz", "category": "verkehr", "type": "carpark", "cents": 380000, "materials": 7, "hours": 20, "zone": "any", "walkable": True},
    "gas_station": {"label": "Tankstelle", "category": "gewerbe", "type": "shop", "business": "retail", "cents": 1700000, "materials": 28, "hours": 100, "zone": "gewerbe", "min_population": 45},
    "street_stand": {"label": "Straßenstand", "category": "laden", "type": "stand", "business": "gastro", "cents": 250000, "materials": 4, "hours": 14, "zone": "gewerbe"},
}
for k in ["butcher", "clothing", "fish", "flowers", "kiosk", "music", "pets", "pharmacy", "tools", "veggies"]:
    RULES["shop_" + k] = {"category": "laden", "type": "shop", "business": "grocer" if k in ("butcher", "fish", "veggies") else "retail",
                          "cents": 1000000, "materials": 18, "hours": 70, "zone": "gewerbe", "min_population": 32}


def main():
    zp = sys.argv[1]
    z = zipfile.ZipFile(zp)
    names = set(z.namelist())
    prefix = next(n.split("/")[0] + "/" for n in names if n.endswith("Houses/Blue/House_Type1.png")) if not "Houses/Blue/House_Type1.png" in names else ""
    sel_p = os.path.join(ROOT, "tools", "assets", "penzilla_selection.json")
    sel = json.load(open(sel_p))
    sel["files"] = {k: v for k, v in sel["files"].items() if not k.startswith("catalog/")}
    cat = {"_comment": "Generated by tools/construction/build_catalog.py – the buildable things of Phase 7 (docs/CONSTRUCTION_SYSTEM.md). Sprites: Penzilla Giant City Builder (licensed; imported into assets/penzilla/catalog, never committed). footprint/anchor from the Penzilla canvas convention. Costs in cents, materials in units, hours = builder hours.",
           "kinds": {}, "road": {"label": "Straße", "cents": 60000, "materials": 3, "hours": 8}, "demolish": {"label": "Abreißen", "hours_share": 0.25}}
    for kind, vs in variants().items():
        rule = dict(RULES.get(kind, {}))
        sprites = []
        for inner, name, extra in vs:
            full = prefix + inner
            if full not in names:
                print("missing", inner)
                continue
            im = Image.open(io.BytesIO(z.read(full)))
            w, h = im.size
            fp = {512: [1, 1], 768: [2, 1], 1024: [2, 2]}[w]
            ax = w * fp[0] / (fp[0] + fp[1])
            sprites.append({"name": name, "path": "res://assets/penzilla/catalog/%s.png" % name, "footprint": fp, "anchor_src": [round(ax, 1), h - 149], "size_src": [w, h], **extra})
            sel["files"]["catalog/%s.png" % name] = ["gcb", inner]
        if kind == "construction":
            cat["construction_sites"] = {"%dx%d" % tuple(s["footprint"]): s for s in sprites}
            continue
        rule["label"] = rule.get("label", vs[0][2].get("label", kind))
        rule["variants"] = sprites
        cat["kinds"][kind] = rule
    json.dump(sel, open(sel_p, "w"), ensure_ascii=False, indent=1)
    json.dump(cat, open(os.path.join(ROOT, "data", "construction", "catalog.json"), "w"), ensure_ascii=False, indent=1)
    print("kinds", len(cat["kinds"]), "sprites", sum(len(k["variants"]) for k in cat["kinds"].values()) + len(cat["construction_sites"]))


if __name__ == "__main__":
    main()
