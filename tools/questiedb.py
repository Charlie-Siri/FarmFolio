"""Offline reader for QuestieDB's baked store (GPL-3.0, Questie team).

QuestieDB_Forever.toc keeps every entity as `## X-<Entity>-<id>-<field>: <base64 CBOR>` metadata lines.
`<id>-S` is the scalar row (a CBOR map or list of field index -> value), table fields have their own line,
and a value of `~N~` means the data is split over lines `<key>-1` .. `<key>-N`.
"""
import base64
import re
import zlib

import cbor2

FIELDS = {
    "Item": ["name", "npcDrops", "objectDrops", "itemDrops", "startQuest", "questRewards", "flags", "foodType",
             "itemLevel", "requiredLevel", "ammoType", "class", "subClass", "vendors", "relatedQuests",
             "teachesSpell"],
    "Npc": ["name", "minLevelHealth", "maxLevelHealth", "minLevel", "maxLevel", "rank", "spawns", "waypoints",
            "zoneID", "questStarts", "questEnds", "factionID", "friendlyToFaction", "subName", "npcFlags"],
    "Quest": ["name", "startedBy", "finishedBy", "requiredLevel", "questLevel", "requiredRaces", "requiredClasses",
              "objectivesText", "triggerEnd", "objectives", "sourceItemId", "preQuestGroup", "preQuestSingle",
              "childQuests", "inGroupWith", "exclusiveTo", "zoneOrSort", "requiredSkill", "requiredMinRep",
              "requiredMaxRep", "requiredSourceItems", "nextQuestInChain", "questFlags", "specialFlags",
              "parentQuest", "reputationReward", "breadcrumbForQuestId", "breadcrumbs", "extraObjectives",
              "requiredSpell", "requiredSpecialization", "requiredMaxLevel", "availableUntilCompleted",
              "availableStartingWith", "requiredRanks", "disabledByQuest"],
    "Object": ["name", "questStarts", "questEnds", "spawns", "zoneID", "factionID", "waypoints"],
}


def _plain(v):
    """CBOR strings come back as bytes; make them str, recursively."""
    if isinstance(v, bytes):
        return v.decode("utf-8")
    if isinstance(v, list):
        return [_plain(x) for x in v]
    if isinstance(v, dict):
        return {_plain(k): _plain(x) for k, x in v.items()}
    return v


class QuestieDB:
    def __init__(self, toc_path):
        self.store = {}
        with open(toc_path, encoding="utf-8") as f:
            for line in f:
                if line.startswith("## X-"):
                    key, _, value = line[5:].rstrip("\n").partition(": ")
                    self.store[key] = value
        self._rows = {}

    def _get(self, key):
        value = self.store.get(key)
        if value is None:
            return None
        m = re.fullmatch(r"~(\d+)~", value)
        if m:
            value = "".join(self.store[f"{key}-{i}"] for i in range(1, int(m.group(1)) + 1))
        return value

    def ids(self, entity):
        return _plain(cbor2.loads(zlib.decompress(base64.b64decode(self._get(f"{entity}-IDS")))))

    def row(self, entity, id_):
        key = (entity, id_)
        if key not in self._rows:
            raw = self._get(f"{entity}-{id_}-S")
            row = None
            if raw is not None:
                row = _plain(cbor2.loads(base64.b64decode(raw)))
                if isinstance(row, list):
                    row = {i + 1: v for i, v in enumerate(row) if v is not None}
            self._rows[key] = row
        return self._rows[key]

    def exists(self, entity, id_):
        return self.row(entity, id_) is not None

    def field(self, entity, id_, name):
        index = FIELDS[entity].index(name) + 1
        row = self.row(entity, id_)
        if row is None:
            return None
        if index in row:
            return row[index]
        raw = self._get(f"{entity}-{id_}-{index}")
        return None if raw is None else _plain(cbor2.loads(base64.b64decode(raw)))


def lua(v):
    """Lua literal for JSON-ish data: dicts with identifier keys use key = value, lists stay positional."""
    if v is None:
        return "nil"
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return repr(round(v, 2)) if isinstance(v, float) else str(v)
    if isinstance(v, str):
        return '"' + v.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'
    if isinstance(v, list):
        return "{ " + ", ".join(lua(x) for x in v) + " }"
    if isinstance(v, dict):
        parts = []
        for k, x in v.items():
            key = k if isinstance(k, str) and re.fullmatch(r"[A-Za-z_]\w*", k) else f"[{lua(k)}]"
            parts.append(f"{key} = {lua(x)}")
        return "{ " + ", ".join(parts) + " }"
    raise TypeError(type(v))
