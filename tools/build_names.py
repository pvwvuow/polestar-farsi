#!/usr/bin/env python3
"""Build Persian (faIR) Polestar names from WoWFA data.

Persian names are WoWFA's verbatim. WoWFA name rows are keyed by lowercase
English name (no numeric id), except quests, which are keyed by quest id.
English id -> name indexes come from the Polestar upstream clone:
  forever-db/data/{npc,item,object,quest}.jsonl   (id -> English)
  addon/Polestar_Guides*/**/*.lua  names tables   ({kind:id} English, all guides)
  guides/locales/trTR/**/*.lua     comments       (aliases, e.g. "The X" / "X")
  addon/Polestar/Nav/TravelData.lua               (taxi id -> "Place, Zone")
  addon/Polestar/Dungeons/{Art,ArtFiles}.lua      (map id -> English, comments)
  addon/Polestar_Nav*/**/*.lua     areaNames      (subzone row id -> English)
No English encounter/objective table exists in the clone; those rows are
hand-filled in names-fa.json and preserved across rebuilds. Item names
stay English always, so no item kind is generated.

Outputs (under polestar-farsi/):
  translations/names-fa.json        {kind: {id: fa}}
  translations/names-coverage.md    coverage report
  addon/Polestar_faIR/Names.lua     Polestar.Names.AddChunk("faIR", ...) chunks

Usage: build_names.py [--wowfa DIR] [--overlay DIR] [--upstream DIR]
  --wowfa    WoWFA data checkout (contains data/names, data/quests, data/tpl)
  --overlay  newer WoWFA files fetched from GitHub, same layout (optional);
             a file there replaces the same path in --wowfa
"""
import argparse, collections, glob, json, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
FARSI = os.path.dirname(HERE)

ap = argparse.ArgumentParser()
ap.add_argument("--wowfa", default=os.environ.get("WOWFA_DIR", ""))
ap.add_argument("--overlay", default=os.path.join(HERE, "wowfa-gh"))
ap.add_argument("--upstream", default=os.environ.get("POLESTAR_UPSTREAM", ""))
args = ap.parse_args()
if not args.wowfa or not os.path.isdir(args.wowfa):
    ap.error("--wowfa DIR (or WOWFA_DIR) must point at a WoWFA data checkout")
if not args.upstream or not os.path.isdir(args.upstream):
    ap.error("--upstream DIR (or POLESTAR_UPSTREAM) must point at a Polestar clone")
UP = args.upstream


def wowfa_files(rel_glob):
    """Files matching rel_glob under wowfa, overlay replacing same relpath."""
    found = {}
    for base in (args.wowfa, args.overlay):
        if not base or not os.path.isdir(base):
            continue
        for f in glob.glob(os.path.join(base, rel_glob)):
            found[os.path.relpath(f, base)] = f
    return [found[k] for k in sorted(found)]


def load_name_dict(kind):
    d = {}
    for f in wowfa_files(f"data/names/{kind}/*.json"):
        d.update(json.load(open(f, encoding="utf-8")))
    return d


def norm(s):
    return s.strip().lower().replace("\u2019", "'").replace("\u201c", '"').replace("\u201d", '"')


class FaDict:
    """English (any case) -> Persian, WoWFA verbatim, with The- variants."""

    def __init__(self, *dicts):
        self.d = {}
        for src in dicts:  # later dicts only fill gaps
            for k, v in src.items():
                if v and v.strip():
                    self.d.setdefault(norm(k), v.strip())

    def get(self, english):
        if not english:
            return None
        k = norm(english)
        for cand in (k, k[4:] if k.startswith("the ") else "the " + k):
            if cand in self.d:
                return self.d[cand]
        return None

    def __len__(self):
        return len(self.d)


# ---- WoWFA Persian sources -------------------------------------------------
npc_fa_raw = load_name_dict("npc")
zone_fa_raw = load_name_dict("zone")
item_fa_raw = {**load_name_dict("itn"), **load_name_dict("it")}
obj_fa_raw = load_name_dict("obj")
spell_fa_raw = load_name_dict("spell")
class_fa_raw = {**load_name_dict("tree"), **load_name_dict("class")}

# Inline {{tag:English|Persian}} pairs in quest/tpl texts fill dict gaps.
TOKEN = re.compile(r"\{\{(\w+):([^}|]+)(?:\|([^}]+))?\}\}")
inline = collections.defaultdict(dict)
quest_rows = {}  # id -> row
for f in wowfa_files("data/quests/*.json"):
    for qid, row in json.load(open(f, encoding="utf-8")).items():
        quest_rows[int(qid)] = row
        for val in row.values():
            texts = [val] if isinstance(val, str) else val if isinstance(val, list) else []
            for s in texts:
                if isinstance(s, str):
                    for m in TOKEN.finditer(s):
                        if m.group(3):
                            inline[m.group(1)].setdefault(norm(m.group(2)), m.group(3).strip())
for f in wowfa_files("data/tpl/*.json"):
    for k, v in json.load(open(f, encoding="utf-8")).items():
        for s in (k, v):
            for m in TOKEN.finditer(s):
                if m.group(3):
                    inline[m.group(1)].setdefault(norm(m.group(2)), m.group(3).strip())

npc_fa = FaDict(npc_fa_raw, inline["npc"])
zone_fa = FaDict(zone_fa_raw, inline["zn"])
item_fa = FaDict(item_fa_raw, inline["it"])
obj_fa = FaDict(obj_fa_raw)
spell_fa = FaDict(spell_fa_raw, inline["sp"])
faction_fa = FaDict(inline["fac"], zone_fa_raw, npc_fa_raw)
class_fa = FaDict(class_fa_raw, inline["cls"])
any_fa = FaDict(zone_fa_raw, npc_fa_raw, item_fa_raw, spell_fa_raw, obj_fa_raw)

# ---- English id -> name indexes --------------------------------------------
english = collections.defaultdict(lambda: collections.defaultdict(set))  # kind -> id -> {names}
source_of = collections.defaultdict(dict)  # kind -> id -> source label


def add_english(kind, i, name, source):
    if name and name.strip():
        english[kind][int(i)].add(name.strip())
        source_of[kind].setdefault(int(i), source)


for kind, fname, field in (("npc", "npc", "name"), ("item", "item", "name"),
                           ("object", "object", "name"), ("quest", "quest", "title")):
    path = os.path.join(UP, "forever-db/data", fname + ".jsonl")
    for line in open(path, encoding="utf-8"):
        if line.strip():
            r = json.loads(line)
            add_english(kind, r["id"], r.get(field), "forever-db")

# Compiled guides' names tables: ["kind:id"] = "English"
pat = re.compile(r'\["(\w+):(\d+)"\]\s*=\s*"((?:[^"\\]|\\.)*)"')
for f in glob.glob(os.path.join(UP, "addon/Polestar_Guides*/**/*.lua"), recursive=True):
    for m in pat.finditer(open(f, encoding="utf-8").read()):
        add_english(m.group(1), m.group(2), json.loads('"' + m.group(3) + '"'), "compiled guides")

# trTR guide locale comments: -- {kind:id} English · {kind:id} English
for f in glob.glob(os.path.join(UP, "guides/locales/trTR/**/*.lua"), recursive=True):
    for line in open(f, encoding="utf-8"):
        s = line.strip()
        if not s.startswith("--"):
            continue
        s = s[2:].strip()
        if s.startswith(("Translate", "may be", "A token", "The comments", "Turkish", "Written by")):
            continue
        if s.startswith("Step ") and "|" in s:
            s = s.split("|", 1)[1].strip()
        parts = [s]
        if "plural, as words:" in s:
            main, plural = s.split("plural, as words:", 1)
            parts = [main]
            for seg in plural.split(" · "):
                m = re.search(r"\{(\w+):(\d+)\}\s+(.+)$", seg.strip())
                if m:
                    parts.append("{%s:%s} %s" % m.groups())
        for part in parts:
            for seg in part.split(" · "):
                m = re.match(r"^\{(\w+):(\d+)\}\s+(.+)$", seg.strip().strip("|").strip())
                if m:
                    add_english(m.group(1), m.group(2), m.group(3), "trTR comments")

# Taxi: {id, continent, wx, wy, uiMapID, x, y, faction, "Place, Zone"}
taxi_en = {}
travel = open(os.path.join(UP, "addon/Polestar/Nav/TravelData.lua"), encoding="utf-8").read()
taxi_block = travel.split("taxi = {", 1)[1].split("\n\t},", 1)[0]
for m in re.finditer(r'\{(\d+),[^"]*"([^"]+)"', taxi_block):
    taxi_en[int(m.group(1))] = m.group(2)
    add_english("taxi", m.group(1), m.group(2), "TravelData")

# Map (instance): [mapId] = ... -- English  in Dungeons Art/ArtFiles
for fname in ("Art.lua", "ArtFiles.lua"):
    txt = open(os.path.join(UP, "addon/Polestar/Dungeons", fname), encoding="utf-8").read()
    for m in re.finditer(r"\[(\d+)\]\s*=\s*(?:\{[^}]*\}|\d+),?\s*--\s*(.+)$", txt, re.M):
        add_english("map", m.group(1), m.group(2), "Dungeons " + fname)

# Subzone: areaNames = { [rowId] = "English", ... } in Nav walking maps
for f in glob.glob(os.path.join(UP, "addon/Polestar_Nav*/**/*.lua"), recursive=True):
    txt = open(f, encoding="utf-8", errors="replace").read()
    for block in re.finditer(r"areaNames\s*=\s*\{(.*?)\n\t\},", txt, re.S):
        for m in re.finditer(r'\[(\d+)\]\s*=\s*"((?:[^"\\]|\\.)*)"', block.group(1)):
            add_english("subzone", m.group(1), json.loads('"' + m.group(2) + '"'), "Nav areaNames")

# ---- Quest titles (direct by id; resolve {{tokens}} inside) ----------------
quest_title_en = {i: next(iter(n)) for i, n in english["quest"].items()}
title_by_english = {}
for qid, row in quest_rows.items():
    en = quest_title_en.get(qid)
    if en:
        title_by_english.setdefault(norm(en), qid)

TAG_DICT = {"npc": npc_fa, "zn": zone_fa, "it": item_fa, "ob": obj_fa,
            "sp": spell_fa, "fac": faction_fa, "cls": class_fa}
unresolved_tokens = collections.Counter()


def resolve_title(qid, depth=0):
    t = (quest_rows.get(qid) or {}).get("t", "").strip()
    if not t:
        return None

    def sub(m):
        tag, en, fa = m.group(1), m.group(2).strip(), m.group(3)
        if fa:
            return fa.strip()
        if tag == "qs":
            other = title_by_english.get(norm(en))
            if other and other != qid and depth < 3:
                r = resolve_title(other, depth + 1)
                if r:
                    return r
            got = FaDict(inline["qs"]).get(en)
            if got:
                return got
        d = TAG_DICT.get(tag)
        got = d.get(en) if d else None
        if not got and tag == "ob":
            got = item_fa.get(en)
        if got:
            return got
        unresolved_tokens[tag] += 1
        return en  # keep English rather than drop the name

    return TOKEN.sub(sub, t)


# ---- Build mapping ----------------------------------------------------------
# No "item" kind: item names stay English in Polestar always (2026-12-19),
# so item rows are neither generated nor preserved from an old names-fa.json.
# "encounter"/"objective" have no English table in the clone; their Persian
# rows are hand-filled in names-fa.json and preserved below.
KINDS = ["quest", "npc", "object", "spell", "faction",
         "area", "zone", "taxi", "encounter", "objective", "map", "subzone"]
KIND_DICT = {"npc": npc_fa, "object": obj_fa, "spell": spell_fa,
             "faction": faction_fa, "area": zone_fa, "zone": zone_fa,
             "map": zone_fa, "subzone": zone_fa}
names = {k: {} for k in KINDS}
stats = {}

for qid in quest_rows:
    t = resolve_title(qid)
    if t:
        names["quest"][qid] = t

for kind, d in KIND_DICT.items():
    for i, ens in english[kind].items():
        for en in sorted(ens):
            # Primary dict first; then any WoWFA dict holding the same English
            # name (place-objects from the zone dict, craft spells named for
            # the item they make, etc.). Still WoWFA verbatim, never invented.
            fa = d.get(en) or any_fa.get(en)
            if fa:
                names[kind][i] = fa
                break

# Taxi: "Place, Zone" -> fa(Place)، fa(Zone); both parts must be known.
taxi_partial = []
for i, en in taxi_en.items():
    parts = [p.strip() for p in en.split(",")]

    def taxi_part(p):
        # Taxi names shorten zones ("Elwynn" for Elwynn Forest, "Feathermoon"
        # for Feathermoon Stronghold); expand to the full WoWFA zone name.
        got = zone_fa.get(p) or any_fa.get(p)
        if got:
            return got
        for suffix in (" Forest", " Mountains", " Glades", " Highlands",
                       " Vale", " Stronghold", " Base Camp"):
            got = zone_fa.get(p + suffix)
            if got:
                return got
        return None

    fas = [taxi_part(p) for p in parts]
    if all(fas):
        names["taxi"][i] = "، ".join(fas)
    else:
        taxi_partial.append((i, en))

# Preserve hand-filled faIR rows already in names-fa.json (encounter,
# objective, and gaps WoWFA had no row for) that this script cannot
# regenerate; generated WoWFA rows win on conflict. Item rows are dropped.
_existing_path = os.path.join(FARSI, "translations/names-fa.json")
if os.path.exists(_existing_path):
    for _kind, _table in json.load(open(_existing_path, encoding="utf-8")).items():
        if _kind == "item" or _kind not in names or not isinstance(_table, dict):
            continue
        for _id, _fa in _table.items():
            if isinstance(_fa, str) and _fa.strip():
                names[_kind].setdefault(int(_id), _fa.strip())

# deDE pack counts, for comparison in the report
dede = {}
de_txt = open(os.path.join(UP, "addon/Polestar_deDE/Names.lua"), encoding="utf-8").read()
for m in re.finditer(r'R\("(\w+)",\s*\d+,\s*\d+,\s*\[\[(.*?)\]\]\)', de_txt, re.S):
    dede[m.group(1)] = dede.get(m.group(1), 0) + len(
        [l for l in m.group(2).splitlines() if "\t" in l])
sub_txt = open(os.path.join(UP, "addon/Polestar_deDE/Subzones.lua"), encoding="utf-8").read()
dede["subzone"] = len([l for l in sub_txt.splitlines() if "\t" in l])

for kind in KINDS:
    universe = set(english[kind])
    if kind == "quest":
        universe |= set(quest_rows)
    mapped = set(names[kind])
    if kind in ("encounter", "objective"):
        universe |= mapped  # no English table; ids come from locale packs
    unmapped = universe - mapped
    stats[kind] = {
        "universe": len(universe), "mapped": len(mapped),
        "unmapped": len(unmapped),
        "unmapped_forever_new": sum(1 for i in unmapped if i >= 200000),
        "unmapped_classic": sum(1 for i in unmapped if i < 200000),
        "dede": dede.get(kind, 0),
    }

# ---- Westfall tokens ---------------------------------------------------------
westfall_path = os.path.join(FARSI, "translations/westfall-fa.json")
westfall = json.load(open(westfall_path, encoding="utf-8"))
wf_tokens = {}  # (kind, id) -> English (from comment)
for entry in westfall:
    for m in re.finditer(r"\{(\w+):(\d+)\}\s+([^·|]+?)(?=\s+·|\s*\||$)", entry.get("comment", "")):
        wf_tokens.setdefault((m.group(1), int(m.group(2))), m.group(3).strip())
    for m in re.finditer(r"\{(\w+):(\d+)\}", entry.get("en", "")):
        wf_tokens.setdefault((m.group(1), int(m.group(2))), english[m.group(1)].get(int(m.group(2)), {"?"}).copy().pop() if english[m.group(1)].get(int(m.group(2))) else "?")
wf_mapped = {k: v for k, v in wf_tokens.items() if k[1] in names.get(k[0], {})}
wf_unmapped = {k: v for k, v in wf_tokens.items() if k not in wf_mapped}

# ---- Outputs -----------------------------------------------------------------
os.makedirs(os.path.join(FARSI, "translations"), exist_ok=True)
os.makedirs(os.path.join(FARSI, "addon/Polestar_faIR"), exist_ok=True)

out_json = {k: {str(i): names[k][i] for i in sorted(names[k])} for k in KINDS}
with open(os.path.join(FARSI, "translations/names-fa.json"), "w", encoding="utf-8") as f:
    json.dump(out_json, f, ensure_ascii=False, indent=1, sort_keys=False)
    f.write("\n")


def esc(s):
    out = []
    for ch in s:
        if ch in "%;,:|\t\n\r":
            out.append("%%%02X" % ord(ch))
        else:
            out.append(ch)
    return "".join(out)


lines = [
    "-- Persian (faIR) names for Polestar.Names, built from WoWFA data by",
    "-- tools/build_names.py. Do not edit by hand: rebuild with that script.",
    '-- One name a line, "<id>\\t<name>" (% ; , : | tab and line breaks as %XX), read on demand.',
    "-- Names of the game belong to Blizzard Entertainment; Persian names are WoWFA's.",
    "",
    "local N = Polestar and Polestar.Names",
    'if not (N and N.AddChunk and N.Language and N.Language() == "faIR") then return end',
    "-- Stash for the PolestarFarsi bootstrap (see Bootstrap.lua): upstream",
    "-- Locale drops these chunks at Polestar's ADDON_LOADED, before the",
    "-- bootstrap loads, so it re-adds them from PolestarFarsiData.names.",
    "local chunks = {}",
    'local stash = not (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("PolestarFarsi"))',
    "local function R(kind, lo, hi, text)",
    '\tN.AddChunk("faIR", kind, lo, hi, text)',
    "\tif stash then chunks[#chunks + 1] = { kind = kind, lo = lo, hi = hi, text = text } end",
    "end",
]
for kind in KINDS:
    ids = sorted(names[kind])
    for start in range(0, len(ids), 500):
        chunk = ids[start:start + 500]
        lines.append('R("%s", %d, %d, [[' % (kind, chunk[0], chunk[-1]))
        lines.append("")
        for i in chunk:
            assert "]]" not in names[kind][i], (kind, i, names[kind][i])
            lines.append("%d\t%s" % (i, esc(names[kind][i])))
        lines.append("]])")
lines += [
    "",
    "if stash then",
    "\tPolestarFarsiData = PolestarFarsiData or {}",
    "\tPolestarFarsiData.names = chunks",
    "end",
]
with open(os.path.join(FARSI, "addon/Polestar_faIR/Names.lua"), "w", encoding="utf-8") as f:
    f.write("\n".join(lines) + "\n")

# Coverage report
def pct(a, b):
    return "%.1f%%" % (100.0 * a / b) if b else "-"

src_note = {
    "quest": "WoWFA data/quests q*.json, id -> t (direct); {{tokens}} in titles resolved from WoWFA dicts",
    "npc": "WoWFA data/names/npc (English key) x forever-db npc.jsonl + guide names",
    "object": "WoWFA data/names/obj (only %d rows) x forever-db object.jsonl + guide names" % len(obj_fa),
    "spell": "WoWFA data/names/spell x guide spell tokens only (no spell id table in clone)",
    "faction": "WoWFA {{fac:..|fa}} pairs + zone/npc dicts x guide faction tokens",
    "area": "WoWFA data/names/zone x guide area tokens (AreaTable ids)",
    "zone": "WoWFA data/names/zone x guide zone tokens (uiMap ids)",
    "taxi": "TravelData English \"Place, Zone\", both parts from WoWFA zone dict, joined with ،",
    "encounter": "hand-filled faIR rows for the locale-pack encounter ids (no English table in the clone)",
    "objective": "hand-filled faIR rows for the locale-pack objective ids (no English table in the clone)",
    "map": "WoWFA data/names/zone x Dungeons Art/ArtFiles map-id comments",
    "subzone": "WoWFA data/names/zone x Nav areaNames (WMOAreaTable row ids)",
}
rep = []
rep.append("# Polestar Farsi — names coverage (faIR)")
rep.append("")
rep.append("Built by `tools/build_names.py` from WoWFA data. Persian names are WoWFA's verbatim")
rep.append("(NPC role-first forms as in the data); nothing was retranslated.")
rep.append("")
rep.append("## WoWFA schema found")
rep.append("")
rep.append("- `data/quests/qNNNN.json` (212 files): object keyed by **quest id** ->")
rep.append("  `{h, t, obj, det, pro, com, desc, o}`; `t` is the Persian title (%d rows)." % len(quest_rows))
rep.append("  %d titles contain `{{tag:English|fa}}` tokens, resolved from WoWFA dicts" % sum(
    1 for r in quest_rows.values() if "{{" in r.get("t", "")))
rep.append("  (unresolved token names kept in English: %s)." % (dict(unresolved_tokens) or "none"))
rep.append("- `data/names/{npc,zone,it,itn,obj,spell,boss,class,set,tree}/<letter>.json`:")
rep.append("  flat object **lowercase English name -> Persian**, no numeric id. Row counts:")
rep.append("  npc %d, zone %d, it+itn %d, obj %d, spell %d." % (
    len(npc_fa_raw), len(zone_fa_raw), len(item_fa_raw), len(obj_fa_raw), len(spell_fa_raw)))
rep.append("- `data/tpl/<letter>.json`: English template line -> Persian, with inline")
rep.append("  `{{tag:English|fa}}` pairs (fac/cls/sp/zn/it/npc/qs), used only to fill dict gaps.")
rep.append("")
rep.append("So only quests map by id directly; every other kind maps English name -> id")
rep.append("through the upstream English indexes (forever-db, compiled guide names tables,")
rep.append("trTR comments, TravelData, Dungeons Art comments, Nav areaNames).")
rep.append("")
rep.append("## Coverage by kind")
rep.append("")
rep.append("| kind | mapped | English-id universe | coverage | unmapped (classic id) | unmapped (Forever-new id >=200000) | deDE pack |")
rep.append("|---|---:|---:|---:|---:|---:|---:|")
for kind in KINDS:
    s = stats[kind]
    rep.append("| %s | %d | %d | %s | %d | %d | %d |" % (
        kind, s["mapped"], s["universe"], pct(s["mapped"], s["universe"]),
        s["unmapped_classic"], s["unmapped_forever_new"], s["dede"]))
rep.append("")
rep.append("Universe = every id the clone names in English for that kind (forever-db + guides +")
rep.append("the kind's own table); quest universe also includes WoWFA's own quest ids.")
rep.append("Mapped ids outside the universe: quest %d (WoWFA titles for ids forever-db/guides" % len(
    set(names["quest"]) - set(english["quest"])))
rep.append("do not name). deDE counts are the German pack's chunk lines, for scale only.")
rep.append("")
for kind in KINDS:
    rep.append("- **%s**: %s." % (kind, src_note[kind]))
rep.append("")
rep.append("## Gaps, honestly")
rep.append("")
rep.append("- **Forever-new ids** (npc/item/object/quest in the 200000+/90000+ ranges) are mostly")
rep.append("  unmapped: WoWFA translated the classic game, so a Forever-only name has no Persian")
rep.append("  row to take. They show in English until WoWFA (or a faIR pass) names them.")
rep.append("- **object**: WoWFA has only %d object rows, so most object ids stay English." % len(obj_fa))
rep.append("- **spell / faction / area / zone**: mapped only for ids the guides actually tokenise")
rep.append("  (no full English id table for these kinds in the clone).")
rep.append("- **encounter / objective**: hand-filled for every id the upstream locale packs name;")
rep.append("  no English encounter/objective table in the clone to join on.")
rep.append("- **item**: not generated - item names stay English in Polestar always.")
rep.append("- **taxi**: %d of %d nodes unmapped (a part missing from the zone dict): %s" % (
    len(taxi_partial), len(taxi_en),
    ", ".join("%d %s" % t for t in taxi_partial[:20]) or "none"))
rep.append("- **area / spell / zone**: upstream `Names.Area`/`Names.Spell` answer only from a")
rep.append("  native client and GuideTexts resolves `{zone:id}` only natively; the PolestarFarsi")
rep.append("  bootstrap wraps Area/Spell/Get to fall back to these chunks, and tools/build.py")
rep.append("  bakes Persian zone names into guide texts at build time. quest/npc/object/item/")
rep.append("  faction/taxi/map/subzone already read from the pack upstream.")
rep.append("")
rep.append("## Westfall guide tokens")
rep.append("")
rep.append("%d distinct {kind:id} tokens in translations/westfall-fa.json (en + comments); %d mapped, %d unmapped"
           % (len(wf_tokens), len(wf_mapped), len(wf_unmapped)))
rep.append("(unmapped show in English, acceptable for the prototype).")
rep.append("")
if wf_unmapped:
    rep.append("| token | English |")
    rep.append("|---|---|")
    for (kind, i), en in sorted(wf_unmapped.items()):
        rep.append("| {%s:%d} | %s |" % (kind, i, en))
    rep.append("")
rep.append("## Data snapshot")
rep.append("")
rep.append("- WoWFA base: local snapshot (2026-12-13).")
rep.append("- Overlay: npc (all 27 files, %d rows) and zone (19 of 26 files) fetched" % len(npc_fa_raw))
rep.append("  fresh from GitHub on 2026-12-18 before the connector returned HTTP 429; the bulk")
rep.append("  fetch stopped there, so quest/item/object/spell/zone-rest are the 2026-12-13")
rep.append("  snapshot. Re-run the fetch + this script later to refresh everything.")
with open(os.path.join(FARSI, "translations/names-coverage.md"), "w", encoding="utf-8") as f:
    f.write("\n".join(rep) + "\n")

print(json.dumps(stats, indent=1))
print("westfall tokens", len(wf_tokens), "mapped", len(wf_mapped), "unmapped", len(wf_unmapped))
for k, v in sorted(wf_unmapped.items()):
    print("  unmapped", k, v)
print("unresolved title tokens", dict(unresolved_tokens))
