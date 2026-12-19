#!/usr/bin/env python3
"""Generate Polestar_faIR Interface.lua / Texts.lua / Names.lua from
translations/*.json and package the addon zip.

Translation format (UTF-8 JSON lists; a missing file or a missing/empty
"en"/"fa" entry FAILS the build -- an untranslated string must be fixed
or removed, never silently shipped as English. The only exception is
WIRE_ENGLISH below: those interface entries must keep an empty "fa"):
  interface-*-fa.json   [{"group": "Core/Commands.lua", "en": "...", "fa": "..."}]
  pack-fa.json          [{"en": "...", "fa": "..."}]
  westfall-fa.json      guide texts for forever/alliance/02-westfall
  guide-*-fa.json       [{"guide": "forever/...", "en": "...", "fa": "..."}]
  names-fa.json         {"quest": {"40": "..."}, "zone": {...}, ...}
                        (built by tools/build_names.py + hand-filled faIR
                        rows; kinds: quest, npc, object, spell, faction,
                        area, zone, taxi, encounter, objective, map,
                        subzone; no "item" kind: item names stay English
                        in Polestar always, and an "item" (or any unknown)
                        kind, a non-positive/non-integer id or an empty
                        name fails the build)
  names-*-fa.json       [{"kind": "quest", "id": 40, "fa": "..."}]  (optional
                        extra list-format name files, merged over names-fa)
Numbered translation files (interface-00..09, guide-...-00..) must form
a contiguous sequence from 00, and an unrecognised translations/*.json
fails the build, so a renamed/deleted middle file cannot slip through.
Guide texts must keep their {kind:id} tokens and interface strings their
%s/%d specifiers exactly, in argument order: a Persian sentence that
needs the arguments in another order must use positional specifiers
(%2$s, %3$d, ...), as upstream locales do. Duplicate keys with
conflicting translations, token/specifier mismatches and bad name ids
are warnings, and any warning fails the build (exit 1, no zip).
{zone:id} tokens stay in the Persian texts: upstream GuideTexts resolves
zone tokens only from a native client (faIR has none), so the bootstrap
bakes them at registration under the user's WoWFA zone-name setting
(Persian / Persian + English / English token).

Generated files also stash their table in _G.PolestarFarsiData while the
PolestarFarsi bootstrap has not loaded yet, so the bootstrap can re-apply
them after upstream Polestar Locale switches the unknown faIR back to the
client language at its ADDON_LOADED (see Bootstrap.lua). Do not remove the
stash boilerplate.

The two TOCs must agree on a well-formed X.Y.Z version
(PolestarFarsi.toc "Version" == Polestar_faIR.toc
"X-PolestarFarsi-Version" == Bootstrap.lua's local VERSION; the pack's
own "Version" stays "dev" on purpose, see its TOC) and on the Interface
number, or the build fails. Packaging (--zip) additionally fails if any
shipped file is missing or empty -- fonts, OFL.txt, LICENSE, README.md,
THIRD_PARTY.md included -- if either pinned font's size/SHA-256 differs
from FONTS below, if a TOC's file list or Dependencies disagree with
the ZIP_FILES allowlist, or if any shipped .lua file does not parse
(lupa, or luac; packaging refuses to run without a syntax checker).
The zip is written atomically (temp file in dist/, then os.replace, so
a failed/interrupted build never leaves a truncated zip or clobbers
the previous one) and contains only the explicit ZIP_FILES allowlist,
sorted, with a fixed timestamp and 0644 permissions, so the same tree
always produces the same zip bytes. Nothing else in the addon folders
(stray files, .DS_Store, caches) can leak into the zip.

Usage:
  python3 tools/build.py            # generate Lua data files
  python3 tools/build.py --zip      # also build dist/PolestarFarsi-<version>.zip
"""
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TRANS = os.path.join(ROOT, "translations")
ADDON = os.path.join(ROOT, "addon")

VERSION_RE = re.compile(r"(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$")
NAME_KINDS = frozenset({
    "quest", "npc", "object", "spell", "faction", "area", "zone",
    "taxi", "encounter", "objective", "map", "subzone",
})


class BuildError(Exception):
    pass


_LUA_ESCAPES = {
    '"': '\\"', "\\": "\\\\", "\a": "\\a", "\b": "\\b", "\f": "\\f",
    "\n": "\\n", "\r": "\\r", "\t": "\\t", "\v": "\\v",
}


def lua_str(s):
    out = []
    for ch in s:
        esc = _LUA_ESCAPES.get(ch)
        if esc is not None:
            out.append(esc)
        elif ord(ch) < 0x20 or ord(ch) == 0x7F:
            # Control characters have no literal form in a Lua string;
            # \ddd is always three digits so a following digit in the
            # text cannot be swallowed into the escape.
            out.append("\\%03d" % ord(ch))
        else:
            out.append(ch)
    return '"' + "".join(out) + '"'


TOKEN = re.compile(r"\{[a-z]+:\d+\}")
SPEC = re.compile(r"%(?:(\d+)\$)?[-+0#]*\d*(?:\.\d+)?([diouxXeEfFgGqs%])")
warnings = []


def _specs(text):
    """[(positional_index_or_None, conversion, raw)] without %%, in order."""
    return [(int(m.group(1)) if m.group(1) else None, m.group(2), m.group(0))
            for m in SPEC.finditer(text) if m.group(2) != "%"]


def check(en, fa, where, kind):
    from collections import Counter
    if kind == "tokens" and Counter(TOKEN.findall(en)) != Counter(TOKEN.findall(fa)):
        warnings.append(f"{where}: {{kind:id}} tokens differ: {en[:60]!r}")
    if kind == "specs":
        a, b = _specs(en), _specs(fa)
        if Counter(c for _p, c, _r in a) != Counter(c for _p, c, _r in b):
            warnings.append(f"{where}: format specifiers differ: {en[:60]!r}")
            return
        if any(p is not None for p, _c, _r in b):
            # Positional form: every specifier must name its argument,
            # each argument exactly once, with the English conversion.
            if (any(p is None for p, _c, _r in b)
                    or sorted(p for p, _c, _r in b) != list(range(1, len(a) + 1))
                    or any(a[p - 1][1] != c for p, c, _r in b)):
                warnings.append(
                    f"{where}: positional format specifiers do not match "
                    f"the English arguments: {en[:60]!r}")
        elif [c for _p, c, _r in a] != [c for _p, c, _r in b]:
            # Same specifiers, wrong order: string.format would feed
            # each argument to the wrong specifier. Reorder with
            # positional specifiers (%2$s etc.) instead.
            warnings.append(
                f"{where}: format specifiers out of order "
                f"(use positional %N$ specifiers): {en[:60]!r}")


def merge_entry(table, key, fa, where):
    """Insert fa under key, warning on a conflicting duplicate.
    The first translation wins; identical duplicates are harmless."""
    if key in table:
        if table[key] != fa:
            warnings.append(
                f"{where}: duplicate key with conflicting translation, "
                f"keeping the first: {str(key)[:60]!r}")
    else:
        table[key] = fa


STASH = """
if not (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("PolestarFarsi")) then
\tPolestarFarsiData = PolestarFarsiData or {}
\tPolestarFarsiData.%s = %s
end
"""


def load(name):
    """Load one translations/*.json. Missing or malformed is a build
    error, never a silent skip: a deleted file would otherwise ship
    its strings in English with no sign anything was lost."""
    path = os.path.join(TRANS, name)
    if not os.path.isfile(path):
        raise BuildError(f"missing translation file translations/{name}")
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
        raise BuildError(f"cannot read translations/{name}: {exc}") from exc


def translation_files(prefix):
    """Sorted translations/<prefix>*-fa.json names; at least one must
    exist, and numbered files must be contiguous from 00."""
    if not os.path.isdir(TRANS):
        raise BuildError("missing translations/ directory")
    names = sorted(n for n in os.listdir(TRANS)
                   if n.startswith(prefix) and n.endswith("-fa.json"))
    if not names:
        raise BuildError(f"no translations/{prefix}*-fa.json files")
    numbered = {}
    for name in names:
        m = re.fullmatch(r"(.+)-(\d+)-fa\.json", name)
        if m:
            numbered.setdefault(m.group(1), []).append(int(m.group(2)))
    for stem, indices in numbered.items():
        if sorted(indices) != list(range(len(indices))):
            raise BuildError(
                f"translations/{stem}-NN-fa.json numbering has a gap: "
                f"{sorted(indices)} (a file is missing or misnamed)")
    return names


def check_translation_inventory():
    """Every translations/*.json must be one the build actually reads."""
    if not os.path.isdir(TRANS):
        raise BuildError("missing translations/ directory")
    for name in sorted(os.listdir(TRANS)):
        if not name.endswith(".json"):
            continue
        if name in ("pack-fa.json", "westfall-fa.json", "names-fa.json"):
            continue
        if re.fullmatch(r"(interface|guide|names)-.+-fa\.json", name):
            continue
        raise BuildError(
            f"unrecognised translations/{name}: the build would ignore "
            "it (rename it to interface-/guide-/names-*-fa.json or "
            "remove it)")


def entry_en_fa(entry, where):
    """(en, fa) of one translation entry, or BuildError. fa is kept
    exactly as written -- leading/trailing spaces are meaningful in
    interface fragments like " or " / " (partial)" -- only a fa that
    is empty once stripped counts as untranslated."""
    if not isinstance(entry, dict):
        raise BuildError(f"{where}: entry is not an object: {entry!r:.80}")
    en, fa = entry.get("en"), entry.get("fa")
    if not isinstance(en, str) or not en.strip():
        raise BuildError(f"{where}: entry with missing/empty \"en\": {entry!r:.80}")
    if not isinstance(fa, str) or not fa.strip():
        raise BuildError(
            f"{where}: untranslated entry (missing/empty \"fa\"): {en[:60]!r}")
    return en, fa


def entry_list(name):
    data = load(name)
    if not isinstance(data, list) or not data:
        raise BuildError(f"translations/{name}: expected a non-empty JSON list")
    return data


def _check_name(kind, ident, fa, where):
    """Validate one name row; returns (id:int, fa stripped). Kind must
    be a known NAME_KINDS member ("item" included in the rejection:
    item names stay English always, 2026-12-19, so an item row is a
    data error to fix, not something to drop quietly), id a positive
    integer (canonical decimal in dict form: no "040"/"+40"/" 40"),
    and the name non-empty."""
    if kind not in NAME_KINDS:
        raise BuildError(
            f"{where}: unknown name kind {kind!r} "
            f"(allowed: {', '.join(sorted(NAME_KINDS))})")
    if isinstance(ident, str):
        if not re.fullmatch(r"[1-9]\d*", ident):
            raise BuildError(f"{where}:{kind}: bad id {ident!r}")
        ident = int(ident)
    if isinstance(ident, bool) or not isinstance(ident, int) or ident <= 0:
        raise BuildError(f"{where}:{kind}: bad id {ident!r}")
    if not isinstance(fa, str) or not fa.strip():
        raise BuildError(f"{where}:{kind}:{ident}: missing/empty name")
    return ident, fa.strip()


def load_names_map():
    """{kind: {id(int): fa}} from names-fa.json (dict format, build_names.py)
    plus any other names-*-fa.json list-format files merged over it.
    names-fa.json is required and every row is validated (see
    _check_name); a malformed file fails the build."""
    kinds = {}
    data = load("names-fa.json")
    if not isinstance(data, dict) or not data:
        raise BuildError(
            "translations/names-fa.json: expected a non-empty "
            "{kind: {id: name}} object")
    for kind, table in data.items():
        if kind not in NAME_KINDS:
            raise BuildError(
                f"names-fa.json: unknown name kind {kind!r} "
                f"(allowed: {', '.join(sorted(NAME_KINDS))})")
        if not isinstance(table, dict) or not table:
            raise BuildError(f"names-fa.json:{kind}: expected a non-empty object")
        for id_str, fa in table.items():
            ident, name = _check_name(kind, id_str, fa, "names-fa.json")
            merge_entry(kinds.setdefault(kind, {}), ident, name,
                        f"names-fa.json:{kind}")
    for name in sorted(os.listdir(TRANS)):
        if (name.startswith("names-") and name.endswith("-fa.json")
                and name != "names-fa.json"):
            for e in entry_list(name):
                if not isinstance(e, dict):
                    raise BuildError(f"{name}: entry is not an object: {e!r:.80}")
                ident, fa = _check_name(e.get("kind"), e.get("id"),
                                        e.get("fa"), name)
                merge_entry(kinds.setdefault(e["kind"], {}), ident, fa,
                            f"{name}:{e['kind']}")
    if not kinds or not any(kinds.values()):
        raise BuildError("no game names in translations/names*.json")
    return kinds


# Strings Polestar sends to OTHER players over chat (Quests/PartyChat.lua
# party lines, GroupFinder/Messages.lua fallback): they stay English, like
# upstream's GroupFinder message defaults ("the other players may read any
# language"). Logical Persian on the wire renders scrambled for every
# receiver -- unshaped, segments reordered, the {rt1} star token and the
# quest link broken apart (Mohammad's screenshot, 2026-12-19: "آماده rt1}
# Polestar:[17] Assessing the Threat (Complete)]: / تحویل است"). Never
# emit these keys, whatever translations/ says: their entries must keep
# an empty "fa" (the one exception to the untranslated-entry gate), and
# a Persian "fa" for one of them fails the build instead of being
# dropped quietly.
WIRE_ENGLISH = frozenset({
    "{rt1} Polestar: ",
    "party chat: %s %s",
    "party chat: , ",
    "%s is ready to turn in",
    "looted %s, which starts %s",
    "this quest",
})


def gen_interface():
    seen = {}
    wire_seen = set()
    for name in translation_files("interface-"):
        for e in entry_list(name):
            if isinstance(e, dict) and e.get("en") in WIRE_ENGLISH:
                if (e.get("fa") or "").strip():
                    raise BuildError(
                        f"{name}: wire string must stay English "
                        f"(empty \"fa\"): {e['en'][:60]!r}")
                wire_seen.add(e["en"])
                continue
            en, fa = entry_en_fa(e, name)
            if en not in seen:
                check(en, fa, "interface", "specs")
            merge_entry(seen, en, fa, "interface")
    if wire_seen != set(WIRE_ENGLISH):
        raise BuildError(
            "interface translations lost wire-string entries: "
            + ", ".join(sorted(set(WIRE_ENGLISH) - wire_seen)))
    if not seen:
        raise BuildError("no interface strings in translations/interface-*-fa.json")
    lines = [
        "-- Persian (faIR) interface strings for Polestar. Keys are the English",
        "-- strings exactly as Polestar writes them; a missing key shows in English.",
        "-- Generated by tools/build.py from translations/. Do not edit by hand.",
        "",
        "local ns = Polestar",
        'if not (ns and ns.Names and ns.Names.Language and ns.Names.Language() == "faIR") then return end',
        "",
        "local T = {}",
        "",
    ]
    for en in sorted(seen):
        lines.append(f"T[{lua_str(en)}] = {lua_str(seen[en])}")
    lines.append("")
    lines.append("local L = ns.L")
    lines.append("for k, v in pairs(T) do L[k] = v end")
    lines.append(STASH % ("interface", "T"))
    path = os.path.join(ADDON, "Polestar_faIR", "Interface.lua")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))
    print(f"Interface.lua: {len(seen)} strings")
    return len(seen)


# translation file -> guide id (forever/alliance/02-westfall etc.)
GUIDE_FILES = {
    "westfall-fa.json": "forever/alliance/02-westfall",
}


def gen_texts():
    pack = {}
    for e in entry_list("pack-fa.json"):
        en, fa = entry_en_fa(e, "pack-fa.json")
        if en not in pack:
            check(en, fa, "pack", "tokens")
        merge_entry(pack, en, fa, "pack")
    guides = {}
    for fname, gid in GUIDE_FILES.items():
        g = guides.setdefault(gid, {})
        for e in entry_list(fname):
            en, fa = entry_en_fa(e, fname)
            if en not in g:
                check(en, fa, gid, "tokens")
            merge_entry(g, en, fa, gid)
    # any other guide-*.json with explicit guide id field
    for name in translation_files("guide-"):
        for e in entry_list(name):
            en, fa = entry_en_fa(e, name)
            gid = e.get("guide")
            if not isinstance(gid, str) or not re.fullmatch(
                    r"[a-z0-9][a-z0-9/_-]*", gid):
                raise BuildError(f"{name}: bad/missing \"guide\" id: {gid!r}")
            g = guides.setdefault(gid, {})
            if en not in g:
                check(en, fa, gid, "tokens")
            merge_entry(g, en, fa, gid)
    if not pack or not guides or not any(guides.values()):
        raise BuildError("no guide texts in translations/guide-*-fa.json")
    # {zone:id} tokens stay: the bootstrap bakes them at registration
    # under the user's WoWFA zone-name setting (see Bootstrap.lua).
    zone_tokens = sum(fa.count("{zone:") for fa in pack.values()) + sum(
        fa.count("{zone:") for g in guides.values() for fa in g.values())
    print(f"zone tokens kept for runtime WoWFA gate: {zone_tokens}")
    lines = [
        "-- Persian (faIR) guide texts for Polestar.",
        "-- {zone:id} tokens stay in the Persian texts; the bootstrap bakes",
        "-- them at registration under the user's WoWFA zone-name setting.",
        "-- Generated by tools/build.py from translations/. Do not edit by hand.",
        "",
        "local ns = Polestar",
        'if not (ns and ns.Names and ns.Names.Language and ns.Names.Language() == "faIR") then return end',
        "if not ns.RegisterGuideTexts then return end",
        "",
        "-- Pack id is \"guides\" (Polestar_Guides/Pack.lua), as in upstream locales.",
        "local t = { pack = {",
    ]
    for en in sorted(pack):
        lines.append(f"\t\t[{lua_str(en)}] = {lua_str(pack[en])},")
    lines.append("}, guides = {")
    total = 0
    for gid in sorted(guides):
        lines.append(f"\t\t[{lua_str(gid)}] = {{")
        for en in sorted(guides[gid]):
            lines.append(f"\t\t\t[{lua_str(en)}] = {lua_str(guides[gid][en])},")
            total += 1
        lines.append("\t\t},")
    lines.append("} }")
    lines.append("")
    lines.append('ns.RegisterGuideTexts("faIR", "guides", t)')
    lines.append(STASH % ("texts", "t"))
    path = os.path.join(ADDON, "Polestar_faIR", "Texts.lua")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))
    print(f"Texts.lua: pack {len(pack)}, guides {len(guides)} ({total} texts)")
    return total


def name_escape(name):
    """Escape one name for a Names.lua chunk line. The chunk text is a
    Lua long string ([[ ... ]]), so "]" is escaped as %5D: a name
    containing "]]" would otherwise terminate the string early and
    corrupt (or inject into) the generated file. Upstream
    LuaChunks.Unesc decodes any %XX, so the name round-trips exactly.
    The chunk separators (% ; , : | tab, line breaks, other control
    characters) are escaped the same way."""
    return "".join(
        "%%%02X" % ord(c)
        if c in "%;,:|]\t\n\r" or ord(c) < 0x20 or ord(c) == 0x7F else c
        for c in name)


def gen_names(chunk_size=500):
    """Names.lua from names-fa.json (+ list-format extras). Missing or
    empty names data fails the build (load_names_map); the existing
    Names.lua is never silently kept. Chunk size matches
    build_names.py."""
    kinds = load_names_map()

    lines = [
        "-- Persian (faIR) names for Polestar.Names, built from WoWFA data by",
        "-- tools/build_names.py + tools/build.py. Do not edit by hand.",
        "-- One name a line, \"<id>\\t<name>\" (% ; , : | ] tab and line breaks as %XX), read on demand.",
        "-- Names of the game belong to Blizzard Entertainment; Persian names are WoWFA's.",
        "",
        "local ns = Polestar",
        'if not (ns and ns.Names and ns.Names.Language and ns.Names.Language() == "faIR") then return end',
        "if not ns.Names.AddChunk then return end",
        "",
        "local chunks = {",
    ]
    total = 0
    for kind in sorted(kinds):
        items = sorted(kinds[kind].items())
        total += len(items)
        for at in range(0, len(items), chunk_size):
            part = items[at:at + chunk_size]
            body = "\n".join(f"{i}\t{name_escape(n)}" for i, n in part)
            if "]]" in body:  # name_escape must make this impossible
                raise BuildError(f"Names.lua {kind} chunk contains ']]'")
            # Blank first line: LuaChunks searches "\n<id>\t", so the first
            # entry needs a leading newline in the chunk text (as deDE).
            lines.append(
                f'\t{{ kind = {lua_str(kind)}, lo = {part[0][0]}, hi = {part[-1][0]}, text = [[\n\n{body}\n]] }},'
            )
    lines.append("}")
    lines.append("")
    lines.append("for _, chunk in ipairs(chunks) do")
    lines.append('\tns.Names.AddChunk("faIR", chunk.kind, chunk.lo, chunk.hi, chunk.text)')
    lines.append("end")
    lines.append(STASH % ("names", "chunks"))
    path = os.path.join(ADDON, "Polestar_faIR", "Names.lua")
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))
    print(f"Names.lua: {total} names in {len(kinds)} kinds")
    return total


def _toc_field(path, field):
    if not os.path.isfile(path):
        raise BuildError(f"missing {os.path.relpath(path, ROOT)}")
    with open(path, encoding="utf-8") as f:
        text = f.read()
    matches = re.findall(r"^## %s:[ \t]*(.+?)[ \t]*$" % re.escape(field),
                         text, re.M)
    if len(matches) > 1:
        raise BuildError(
            f"{os.path.relpath(path, ROOT)}: duplicate ## {field} lines")
    return matches[0] if matches else None


def _toc_files(path):
    """The file list of a TOC (non-##, non-empty lines), normalised to
    forward slashes."""
    if not os.path.isfile(path):
        raise BuildError(f"missing {os.path.relpath(path, ROOT)}")
    files = []
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if line and not line.startswith("##"):
                files.append(line.replace("\\", "/"))
    return files


def _toc_dependencies(path):
    # RequiredDeps is WoW's alias for Dependencies; gate both so the
    # 0.1.22 cycle cannot return through the alias.
    deps = []
    for field in ("Dependencies", "RequiredDeps"):
        raw = _toc_field(path, field) or ""
        deps += [d.strip() for d in raw.split(",") if d.strip()]
    return deps


def bootstrap_version():
    """Bootstrap.lua's local VERSION (shown by /pfa status). Exactly
    one such assignment must exist."""
    path = os.path.join(ADDON, "PolestarFarsi", "Bootstrap.lua")
    if not os.path.isfile(path):
        raise BuildError("missing addon/PolestarFarsi/Bootstrap.lua")
    with open(path, encoding="utf-8") as f:
        found = re.findall(r'^local VERSION = "([^"]+)"', f.read(), re.M)
    if len(found) != 1:
        raise BuildError(
            f'Bootstrap.lua: expected exactly one local VERSION = "...", '
            f"found {len(found)}")
    return found[0]


def version():
    """The release version, with both TOCs and Bootstrap.lua in sync.

    Polestar_faIR.toc keeps "Version: dev" on purpose (upstream's
    install check; see the note in that TOC) and carries the real
    version in X-PolestarFarsi-Version, which must match
    PolestarFarsi.toc and Bootstrap.lua's local VERSION (the version
    /pfa status prints -- it drifted behind the TOCs before this
    check). The version must be a plain X.Y.Z (the release tag is
    v<version>) and the Interface numbers must match and be numeric.
    """
    boot = os.path.join(ADDON, "PolestarFarsi", "PolestarFarsi.toc")
    pack = os.path.join(ADDON, "Polestar_faIR", "Polestar_faIR.toc")
    ver = _toc_field(boot, "Version")
    pack_ver = _toc_field(pack, "X-PolestarFarsi-Version")
    pack_toc_ver = _toc_field(pack, "Version")
    if not ver or not VERSION_RE.fullmatch(ver):
        raise BuildError(
            f"PolestarFarsi.toc ## Version must be X.Y.Z, found {ver!r}")
    if pack_ver != ver:
        raise BuildError(
            f"version out of sync: PolestarFarsi.toc Version {ver!r} != "
            f"Polestar_faIR.toc X-PolestarFarsi-Version {pack_ver!r}")
    if pack_toc_ver != "dev":
        raise BuildError(
            f'Polestar_faIR.toc Version must stay "dev" (upstream install '
            f"check), found {pack_toc_ver!r}")
    boot_ver = bootstrap_version()
    if boot_ver != ver:
        raise BuildError(
            f"version out of sync: Bootstrap.lua VERSION {boot_ver!r} != "
            f"PolestarFarsi.toc Version {ver!r} (bump Bootstrap.lua too)")
    boot_iface = _toc_field(boot, "Interface")
    pack_iface = _toc_field(pack, "Interface")
    if (not boot_iface or not boot_iface.isdigit()
            or boot_iface != pack_iface):
        raise BuildError(
            f"Interface out of sync or not numeric: PolestarFarsi.toc "
            f"{boot_iface!r} != Polestar_faIR.toc {pack_iface!r}")
    return ver


# The zip is an allowlist, never a folder walk: (source path relative to
# the repo root, arcname). Docs ship inside the PolestarFarsi folder,
# beside the code they describe. Anything not listed here does not ship.
ZIP_FILES = [
    ("LICENSE", "PolestarFarsi/LICENSE"),
    ("README.md", "PolestarFarsi/README.md"),
    ("THIRD_PARTY.md", "PolestarFarsi/THIRD_PARTY.md"),
    ("addon/PolestarFarsi/Bootstrap.lua", "PolestarFarsi/Bootstrap.lua"),
    ("addon/PolestarFarsi/Fonts/OFL.txt", "PolestarFarsi/Fonts/OFL.txt"),
    ("addon/PolestarFarsi/Fonts/Vazirmatn.ttf",
     "PolestarFarsi/Fonts/Vazirmatn.ttf"),
    ("addon/PolestarFarsi/Fonts/WoWFAChat-OFL.txt",
     "PolestarFarsi/Fonts/WoWFAChat-OFL.txt"),
    ("addon/PolestarFarsi/Fonts/WoWFAChat.ttf",
     "PolestarFarsi/Fonts/WoWFAChat.ttf"),
    ("addon/PolestarFarsi/PolestarFarsi.toc",
     "PolestarFarsi/PolestarFarsi.toc"),
    ("addon/PolestarFarsi/Shape.lua", "PolestarFarsi/Shape.lua"),
    ("addon/Polestar_faIR/Interface.lua", "Polestar_faIR/Interface.lua"),
    ("addon/Polestar_faIR/Names.lua", "Polestar_faIR/Names.lua"),
    ("addon/Polestar_faIR/Polestar_faIR.toc",
     "Polestar_faIR/Polestar_faIR.toc"),
    ("addon/Polestar_faIR/Texts.lua", "Polestar_faIR/Texts.lua"),
]

# Fixed zip metadata: the same tree must produce byte-identical zips
# regardless of file mtimes or umask on the building machine.
ZIP_DATE_TIME = (1980, 1, 1, 0, 0, 0)
ZIP_EXTERNAL_ATTR = 0o100644 << 16

# Pinned fonts: source path -> (size in bytes, SHA-256). Both fonts are
# fetched by tools/fetch-font.sh (not stored in git) and pinned there
# too; keep the two in step. A truncated download, a wrong file or an
# unreviewed font swap must fail packaging, not ship.
FONTS = {
    "addon/PolestarFarsi/Fonts/Vazirmatn.ttf": (
        241328,
        "696249a2c74b39ffdef55de4df2809c5b639d3ff80d618d8160a095d2fd49dca"),
    "addon/PolestarFarsi/Fonts/WoWFAChat.ttf": (
        316832,
        "e76335661602001522c33525d4317f33752205bcb8160e66239ca9a05e89aae2"),
}


def check_fonts():
    for src, (want_size, want_hash) in sorted(FONTS.items()):
        path = os.path.join(ROOT, src)
        if not os.path.isfile(path):
            raise BuildError(
                f"cannot package, missing font {src} "
                "(run sh tools/fetch-font.sh)")
        with open(path, "rb") as f:
            data = f.read()
        digest = hashlib.sha256(data).hexdigest()
        if len(data) != want_size or digest != want_hash:
            raise BuildError(
                f"font {src} does not match its pin: size {len(data)} "
                f"(want {want_size}), sha256 {digest} (want {want_hash}); "
                "re-run sh tools/fetch-font.sh, or update the pin in "
                "tools/build.py + tools/fetch-font.sh together if the "
                "font was changed on purpose")


def check_toc_allowlist():
    """Cross-check the TOCs against the ZIP_FILES allowlist: every file
    a TOC loads must ship, every shipped .lua must be loaded by its
    folder's TOC, no duplicates, and the hard Dependencies must be the
    ones the install story relies on (Polestar only, for both
    folders). The data pack must NOT hard-depend on PolestarFarsi:
    Polestar loads Polestar_faIR from Core/Locale.lua while its own
    files are still running, and PolestarFarsi depends on Polestar,
    so that dependency made LoadAddOn fail and the whole pack stayed
    English in game (0.1.22, 2026-12-19). Without the bootstrap the
    pack is inert anyway: its files return unless the language is
    faIR, which only the bootstrap registers."""
    folders = {
        "PolestarFarsi": (os.path.join(ADDON, "PolestarFarsi",
                                       "PolestarFarsi.toc"),
                          ["Polestar"]),
        "Polestar_faIR": (os.path.join(ADDON, "Polestar_faIR",
                                       "Polestar_faIR.toc"),
                          ["Polestar"]),
    }
    shipped = {arc for _src, arc in ZIP_FILES}
    for folder, (toc, want_deps) in folders.items():
        listed = _toc_files(toc)
        if len(set(listed)) != len(listed):
            raise BuildError(f"{folder}.toc lists a file twice: {listed}")
        toc_arc = {f"{folder}/{name}" for name in listed}
        shipped_lua = {arc for arc in shipped
                       if arc.startswith(folder + "/")
                       and arc.endswith(".lua")}
        if toc_arc != shipped_lua:
            raise BuildError(
                f"{folder}.toc file list disagrees with ZIP_FILES: "
                f"in TOC only {sorted(toc_arc - shipped_lua)}, "
                f"shipped .lua only {sorted(shipped_lua - toc_arc)}")
        deps = _toc_dependencies(toc)
        if deps != want_deps:
            raise BuildError(
                f"{folder}.toc Dependencies must be "
                f"{', '.join(want_deps)}, found {', '.join(deps) or '(none)'}")
    # A stray .lua/.toc/.ttf in an addon folder would either not ship
    # (silently missing at runtime) or ship unloaded; fail instead.
    allowed_src = {src for src, _arc in ZIP_FILES}
    for folder in folders:
        base = os.path.join(ADDON, folder)
        for dirpath, _dirs, files in os.walk(base):
            for name in files:
                if name.endswith((".lua", ".toc", ".ttf")):
                    rel = os.path.relpath(os.path.join(dirpath, name), ROOT)
                    if rel.replace(os.sep, "/") not in allowed_src:
                        raise BuildError(
                            f"{rel} is in an addon folder but not in "
                            "ZIP_FILES/the TOC (add it to both or remove it)")


def check_lua_syntax():
    """Parse every shipped .lua file before packaging. Uses lupa when
    available (the test dependency), else luac -p; with neither,
    packaging refuses rather than shipping unchecked Lua. Note lupa
    embeds a newer Lua than WoW's 5.1, so this catches syntax errors,
    not 5.1 incompatibilities -- same caveat as tools/run_tests.py."""
    lua_srcs = [src for src, _arc in ZIP_FILES if src.endswith(".lua")]
    try:
        from lupa import LuaRuntime
    except ImportError:
        LuaRuntime = None
    if LuaRuntime is not None:
        for src in lua_srcs:
            with open(os.path.join(ROOT, src), encoding="utf-8") as f:
                source = f.read()
            ok, err = LuaRuntime().eval(
                "function(src, name) local f, e = load(src, name) "
                "return f ~= nil, e end")(source, "@" + src)
            if not ok:
                raise BuildError(f"Lua syntax error in {src}: {err}")
        return
    luac = shutil.which("luac") or shutil.which("luac5.1")
    if luac:
        for src in lua_srcs:
            proc = subprocess.run([luac, "-p", os.path.join(ROOT, src)],
                                  capture_output=True, text=True)
            if proc.returncode != 0:
                raise BuildError(
                    f"Lua syntax error in {src}: "
                    f"{(proc.stderr or proc.stdout).strip()}")
        return
    raise BuildError(
        "cannot syntax-check the shipped Lua before packaging: "
        "install lupa (pip install lupa) or luac")


def check_zip_inputs():
    """Fail before packaging if anything shipped is missing or empty,
    a font differs from its pin, or the TOCs disagree with the
    allowlist. In particular the fonts are fetched, not stored in git
    (tools/fetch-font.sh), and a zip without them or without the
    license/docs must never be produced silently."""
    missing = [src for src, _arc in ZIP_FILES
               if not os.path.isfile(os.path.join(ROOT, src))
               or os.path.getsize(os.path.join(ROOT, src)) == 0]
    if missing:
        raise BuildError(
            "cannot package, missing or empty: " + ", ".join(missing)
            + " (fonts: run sh tools/fetch-font.sh)")
    arcnames = [arc for _src, arc in ZIP_FILES]
    if len(set(arcnames)) != len(arcnames):
        raise BuildError("ZIP_FILES has duplicate arcnames")
    sources = [src for src, _arc in ZIP_FILES]
    if len(set(sources)) != len(sources):
        raise BuildError("ZIP_FILES has duplicate sources")
    check_fonts()
    check_toc_allowlist()


def make_zip(out=None):
    ver = version()
    check_zip_inputs()
    check_lua_syntax()  # never package Lua that does not parse
    out = out or os.path.join(ROOT, "dist", f"PolestarFarsi-{ver}.zip")
    out_dir = os.path.dirname(os.path.abspath(out))
    os.makedirs(out_dir, exist_ok=True)
    # Atomic: build beside the target and os.replace over it, so a
    # crash/full disk mid-write leaves the previous zip intact and
    # never a truncated file under the release name.
    fd, tmp = tempfile.mkstemp(dir=out_dir,
                               prefix=".PolestarFarsi-", suffix=".tmp")
    try:
        with os.fdopen(fd, "wb") as raw:
            with zipfile.ZipFile(raw, "w", zipfile.ZIP_DEFLATED,
                                 compresslevel=9) as z:
                for src, arc in sorted(ZIP_FILES, key=lambda pair: pair[1]):
                    info = zipfile.ZipInfo(arc, date_time=ZIP_DATE_TIME)
                    info.compress_type = zipfile.ZIP_DEFLATED
                    info.create_system = 3  # unix, external_attr honoured
                    info.external_attr = ZIP_EXTERNAL_ATTR
                    with open(os.path.join(ROOT, src), "rb") as f:
                        z.writestr(info, f.read())
            raw.flush()
            os.fsync(raw.fileno())
        os.replace(tmp, out)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise
    print(f"zip: {out} ({len(ZIP_FILES)} files, {os.path.getsize(out)} bytes)")
    return out


def main(argv):
    unknown = [a for a in argv if a != "--zip"]
    if unknown:
        print(f"error: unknown argument(s): {' '.join(unknown)} "
              "(usage: build.py [--zip])", file=sys.stderr)
        return 2
    try:
        version()  # TOC/Bootstrap sync check, before generating anything
        check_translation_inventory()
        if "--zip" in argv:
            check_zip_inputs()  # fail fast, before generating or zipping
        gen_interface()
        gen_texts()
        gen_names()
    except BuildError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1
    if warnings:
        print(f"{len(warnings)} warning(s):", file=sys.stderr)
        for w in warnings[:50]:
            print(" -", w, file=sys.stderr)
        print("build failed: warnings are errors, nothing packaged",
              file=sys.stderr)
        return 1
    if "--zip" in argv:
        try:
            make_zip()
        except BuildError as exc:
            print(f"error: {exc}", file=sys.stderr)
            return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
