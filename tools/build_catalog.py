#!/usr/bin/env python3
"""Builds Data/Catalog.lua: what each gathering profession can gather, the skill it needs, and where.

Herbalism and Mining come from QuestieDB (GPL-3.0, Questie team): every item that drops from a herb node or a
mining vein (chests are left out), with each node's spawns counted per zone. Node skill levels are the classic
values, plus the WoW Forever nodes whose skill is confirmed (Demonsage and Heavy Thorium Vein: 300). Skinning has
no node data anywhere, so it's a hand-made list by creature level; creatures QuestieDB knows (Fel Leather) add
their zones.

Usage:
    python3 -I tools/build_catalog.py [<QuestieDB folder>]
Zone names come from the game's AreaTable (wago.tools, Classic Era), downloaded into build/db2 the first time.
"""
import collections
import csv
import os
import re
import sys
import urllib.request
from datetime import date

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
from questiedb import QuestieDB, lua  # noqa: E402

ADDONS = os.path.expanduser("~/Faugus/battlenet/drive_c/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns")
QDB = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ADDONS, "QuestieDB")
DB2 = os.path.join(ROOT, "build", "db2")
TOP_ZONES = 4

HERBALISM, MINING, SKINNING = 182, 186, 393

# Required skill per node (classic values; Forever nodes where a tooltip confirms it). None = not confirmed.
NODE_SKILL = {
    # herbs
    "Peacebloom": 1, "Silverleaf": 1, "Earthroot": 15, "Mageroyal": 50, "Briarthorn": 70, "Stranglekelp": 85,
    "Bruiseweed": 100, "Wild Steelbloom": 115, "Grave Moss": 120, "Kingsblood": 125, "Liferoot": 150,
    "Fadeleaf": 160, "Goldthorn": 170, "Khadgar's Whisker": 185, "Wintersbite": 195, "Firebloom": 205,
    "Purple Lotus": 210, "Arthas' Tears": 220, "Sungrass": 230, "Blindweed": 235, "Ghost Mushroom": 245,
    "Gromsblood": 250, "Golden Sansam": 260, "Dreamfoil": 270, "Mountain Silversage": 280, "Plaguebloom": 285,
    "Icecap": 290, "Black Lotus": 300, "Demonsage": 300, "Marefoil": None,
    # mining
    "Copper Vein": 1, "Tin Vein": 65, "Incendicite Mineral Vein": 65, "Silver Vein": 75, "Ooze Covered Silver Vein": 75,
    "Lesser Bloodstone Deposit": 75, "Iron Deposit": 125, "Ooze Covered Iron Deposit": 125, "Indurium Mineral Vein": 150, "Gold Vein": 155,
    "Ooze Covered Gold Vein": 155, "Mithril Deposit": 175, "Ooze Covered Mithril Deposit": 175,
    "Truesilver Deposit": 230, "Ooze Covered Truesilver Deposit": 230, "Dark Iron Deposit": 230,
    "Small Thorium Vein": 245, "Ooze Covered Thorium Vein": 245, "Rich Thorium Vein": 275,
    "Ooze Covered Rich Thorium Vein": 275, "Hakkari Thorium Vein": 275, "Small Obsidian Chunk": 305,
    "Large Obsidian Chunk": 305, "Heavy Thorium Vein": 300,
}
MINING_WORDS = ("vein", "deposit", "obsidian chunk")
# The ore each vein gives (QuestieDB doesn't link every node to its item; herb nodes give the herb of the same name).
VEIN_ORE = {
    "Copper Vein": 2770, "Tin Vein": 2771, "Silver Vein": 2775, "Ooze Covered Silver Vein": 2775, "Iron Deposit": 2772,
    "Ooze Covered Iron Deposit": 2772, "Gold Vein": 2776, "Ooze Covered Gold Vein": 2776, "Mithril Deposit": 3858,
    "Ooze Covered Mithril Deposit": 3858, "Truesilver Deposit": 7911, "Ooze Covered Truesilver Deposit": 7911,
    "Dark Iron Deposit": 11370, "Small Thorium Vein": 10620, "Ooze Covered Thorium Vein": 10620, "Rich Thorium Vein": 10620,
    "Ooze Covered Rich Thorium Vein": 10620, "Hakkari Thorium Vein": 10620, "Heavy Thorium Vein": 248815,
    "Incendicite Mineral Vein": 3340, "Indurium Mineral Vein": 5833, "Lesser Bloodstone Deposit": 4278,
    "Small Obsidian Chunk": 22202, "Large Obsidian Chunk": 22203,
}

# Skinning: item, creature level range, what to skin. Skill needed for a creature: level x 5 from level 20,
# (level - 10) x 10 for levels 11-20, 1 below that.
SKINNING_ITEMS = [
    (2934, 1, 20, "Any skinnable beast"), (2318, 1, 20, "Beasts level 1-20"), (783, 1, 20, "Beasts level 1-20"),
    (7286, 13, 20, "Black whelps (Wetlands, Redridge)"), (2319, 20, 30, "Beasts level 20-30"),
    (4232, 20, 30, "Beasts level 20-30"), (4234, 30, 40, "Beasts level 30-40"), (4235, 30, 40, "Beasts level 30-40"),
    (8167, 30, 50, "Turtles (Swamp of Sorrows, Tanaris, Feralas coast)"), (4304, 40, 50, "Beasts level 40-50"),
    (8169, 40, 50, "Beasts level 40-50"), (8154, 40, 55, "Scorpids (Tanaris, Searing Gorge, Blasted Lands)"),
    (8165, 40, 50, "Dragonkin level 40-50 (Swamp of Sorrows, Dustwallow Marsh)"), (8170, 50, 63, "Beasts level 50+"),
    (8171, 50, 63, "Beasts level 50+"), (15412, 50, 60, "Green dragonkin (Swamp of Sorrows, Ashenvale, Feralas)"),
    (15415, 50, 60, "Blue dragonkin (Azshara, Winterspring)"), (15416, 50, 60, "Black dragonkin (Burning Steppes, Blackrock)"),
    (15414, 50, 60, "Red dragonkin (Burning Steppes, Wetlands Grim Batol)"), (15417, 54, 56, "Devilsaurs (Un'Goro Crater)"),
    (15419, 53, 58, "Bears (Winterspring, Felwood)"), (15422, 55, 60, "Frostsabers (Winterspring)"),
    (15423, 48, 60, "Chimaeras (Feralas, Winterspring)"), (17012, 60, 63, "Core hounds (Molten Core)"),
    (248825, 55, 63, "Demons in WoW Forever's new zones"),
]


def skin_skill(level):
    if level >= 20:
        return level * 5
    if level > 10:
        return (level - 10) * 10
    return 1


def table(name):
    path = os.path.join(DB2, name + ".csv")
    if not os.path.exists(path):
        os.makedirs(DB2, exist_ok=True)
        req = urllib.request.Request(f"https://wago.tools/db2/{name}/csv?product=wow_classic_era",
                                     headers={"User-Agent": "Mozilla/5.0 (data builder)"})
        with urllib.request.urlopen(req, timeout=60) as resp, open(path, "wb") as out:
            out.write(resp.read())
    with open(path, encoding="utf-8") as f:
        return list(csv.DictReader(f))


def spawns_by_zone(spawns):
    if isinstance(spawns, list):   # CBOR stores {[1] = ...} as an array
        spawns = {i + 1: v for i, v in enumerate(spawns) if v}
    out = collections.Counter()
    for zone, points in (spawns or {}).items():
        n = sum(1 for p in points or [] if p and p[0] not in (None, -1))
        if n:
            out[int(zone)] += n
    return out


def main():
    q = QuestieDB(os.path.join(QDB, "QuestieDB_Forever.toc"))
    version = re.search(r"## Version: (\S+)", open(os.path.join(QDB, "QuestieDB_Forever.toc")).read(4000)).group(1)
    area_names = {int(r["ID"]): r["AreaName_lang"] for r in table("AreaTable")}

    herb_names = set()
    items = {}
    for i in q.ids("Item"):
        od = q.field("Item", i, "objectDrops")
        cls = q.field("Item", i, "class")
        if od and cls in (7, 3):   # trade goods and gems (not quest items)
            items[i] = od
            if q.field("Item", i, "class") == 7 and q.field("Item", i, "subClass") == 9:
                herb_names.add(q.field("Item", i, "name"))

    # Every node object by name, so each node's own item gets it even when the item doesn't list the node.
    herb_item = {}
    for i in q.ids("Item"):
        if q.field("Item", i, "class") == 7 and q.field("Item", i, "subClass") == 9:
            herb_item[q.field("Item", i, "name")] = i
    node_objects = collections.defaultdict(list)
    for oid in q.ids("Object"):
        name = q.field("Object", oid, "name")
        if name in NODE_SKILL or name in VEIN_ORE or (name in herb_item and name in herb_names):
            node_objects[name].append(oid)
    added = 0
    for name, oids in node_objects.items():
        main = VEIN_ORE.get(name) or herb_item.get(name)
        if not main:
            continue
        have = set(items.get(main, []))
        new = [o for o in oids if o not in have]
        if new:
            items[main] = list(items.get(main, [])) + new
            added += 1
    print(f"Linked {added} items to their own nodes by name")

    nodes = {}   # objectID -> (profession, name, skill, zone counter)
    def node(oid):
        if oid in nodes:
            return nodes[oid]
        name = q.field("Object", oid, "name") or ""
        prof = None
        if name in NODE_SKILL:
            prof = MINING if any(w in name.lower() for w in MINING_WORDS) else HERBALISM
        elif name in herb_names:
            prof = HERBALISM
        elif any(w in name.lower() for w in MINING_WORDS):
            prof = MINING
        nodes[oid] = prof and (prof, name, NODE_SKILL.get(name), spawns_by_zone(q.field("Object", oid, "spawns")))
        return nodes[oid]

    catalog = {HERBALISM: [], MINING: [], SKINNING: []}
    used_areas, unknown_nodes = set(), set()
    for item_id, objects in sorted(items.items()):
        name = q.field("Item", item_id, "name") or "?"
        if name.startswith("Waylaid Supplies"):
            continue
        per_prof = collections.defaultdict(lambda: {"nodes": [], "zones": collections.Counter(), "skills": []})
        for oid in objects:
            n = node(oid)
            if not n:
                continue
            prof, node_name, skill, zones = n
            entry = per_prof[prof]
            if node_name not in entry["nodes"]:
                entry["nodes"].append(node_name)
            entry["zones"].update(zones)
            entry["skills"].append(skill)
            if skill is None:
                unknown_nodes.add(node_name)
        for prof, entry in per_prof.items():
            known = [s for s in entry["skills"] if s is not None]
            top = entry["zones"].most_common(TOP_ZONES)
            used_areas.update(a for a, _ in top)
            # the item's own node ("Peacebloom" from Peacebloom, "Copper Ore" from Copper Vein): main, else a bonus
            main = name in entry["nodes"] or any(nn.split(" ")[0] == name.split(" ")[0] and "Ore" in name for nn in entry["nodes"])
            catalog[prof].append({"item": item_id, "skill": min(known) if known else None, "main": main or None,
                                  "nodes": sorted(entry["nodes"])[:6], "zones": [[a, c] for a, c in top]})

    for item_id, lo, hi, hint in SKINNING_ITEMS:
        zones = collections.Counter()
        # Creature zones only for Forever's new leather: for the classic ones, npcDrops are ordinary loot drops.
        for npc in (q.field("Item", item_id, "npcDrops") or []) if item_id >= 240000 else []:
            zones.update(spawns_by_zone(q.field("Npc", npc, "spawns")))
        top = zones.most_common(TOP_ZONES)
        used_areas.update(a for a, _ in top)
        catalog[SKINNING].append({"item": item_id, "skill": skin_skill(lo), "levels": [lo, hi], "hint": hint,
                                  "zones": [[a, c] for a, c in top] or None})

    def entry_lua(e):
        parts = [f"item = {e['item']}", f"skill = {lua(e['skill'])}"]
        for key in ("main", "levels", "hint", "nodes", "zones"):
            if e.get(key) is not None:
                parts.append(f"{key} = {lua(e[key])}")
        return "        { " + ", ".join(parts) + " },"

    out = [f"""-- Generated by tools/build_catalog.py on {date.today()}. Do not edit by hand: run tools/build_catalog.py.
-- Herbalism and Mining from QuestieDB {version} (GPL-3.0, Questie team): items from herb nodes and mining veins,
-- with node spawns counted per zone. Node skills: classic values plus confirmed WoW Forever ones; nil = not confirmed.
-- Skinning: hand-made list by creature level. Zone names from the game's AreaTable (Classic Era, via wago.tools).
-- [skillLineID] = {{ {{ item, skill, main (the node's own item), nodes, zones = {{ {{ areaID, node spawns }} ... }} }} ... }}
local _, ns = ...
ns.Catalog = {{"""]
    for prof in (HERBALISM, MINING, SKINNING):
        rows = sorted(catalog[prof], key=lambda e: (e["skill"] if e["skill"] is not None else 999, e["item"]))
        out.append(f"    [{prof}] = {{")
        out += [entry_lua(e) for e in rows]
        out.append("    },")
    out.append("}\n\n-- English zone names (fallback when the client doesn't name an area)\nns.AreaNames = {")
    out += [f"    [{a}] = {lua(area_names[a])}," for a in sorted(used_areas) if a in area_names]
    out.append("}\n")
    path = os.path.join(ROOT, "Data", "Catalog.lua")
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(out))
    print(f"Wrote {path}: Herbalism {len(catalog[HERBALISM])}, Mining {len(catalog[MINING])}, Skinning "
          f"{len(catalog[SKINNING])} items. Nodes with unconfirmed skill: {', '.join(sorted(unknown_nodes)) or 'none'}")


if __name__ == "__main__":
    main()
