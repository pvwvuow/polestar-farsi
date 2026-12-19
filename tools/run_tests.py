#!/usr/bin/env python3
"""Headless tests + Lua syntax check for Polestar Farsi.

Needs lupa (pip install lupa) -- there is no lua/luac on this machine and
no WoW client in CI. lupa embeds Lua 5.5; the addon code itself stays
Lua 5.1 (WoW) compatible, and the harness only uses 5.1 features, so a
pass here is a logic/syntax check, not proof of in-client behaviour.

Usage: python3 tools/run_tests.py
Exit code 0 only if every scenario passes and every .lua file parses.
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCENARIOS = ["wipe", "no-wipe", "first-install", "opted-out", "explicit-other", "wowfa-gate", "repair-fail", "late-wowfa"]


def main():
    try:
        from lupa import LuaRuntime
    except ImportError:
        print("lupa not installed: pip install lupa", file=sys.stderr)
        return 2

    failures = 0

    # Syntax-check every Lua file in the addon folders + harness.
    lua_files = sorted((ROOT / "addon").rglob("*.lua")) + [ROOT / "tools" / "test_harness.lua"]
    for path in lua_files:
        lua = LuaRuntime()
        ok, err = lua.eval(
            "function(src, name) local f, e = load(src, name) return f ~= nil, e end"
        )(path.read_text(encoding="utf-8"), "@" + path.name)
        print(f"syntax {'ok  ' if ok else 'FAIL'} {path.relative_to(ROOT)}"
              + ("" if ok else f": {err}"))
        failures += 0 if ok else 1

    harness = (ROOT / "tools" / "test_harness.lua").read_text(encoding="utf-8")
    for scenario in SCENARIOS:
        lua = LuaRuntime()
        g = lua.globals()
        g.TEST_SCENARIO = scenario
        g.ROOT = str(ROOT)
        try:
            result = lua.execute(harness)
        except Exception as exc:  # lua error
            print(f"{scenario}: ERROR {exc}")
            failures += 1
            continue
        print(result)
        if " 0 failed" not in result:
            failures += 1

    # Build-side checks: {zone:id} tokens stay in Texts.lua values for
    # the bootstrap's runtime WoWFA gate (no build-time baking).
    sys.path.insert(0, str(ROOT / "tools"))
    import build as build_py

    zone_map = build_py.load_names_map().get("zone", {})
    texts = (ROOT / "addon/Polestar_faIR/Texts.lua").read_text(encoding="utf-8")
    kept = []
    for line in texts.splitlines():
        if '"] = "' in line:
            value = line.split('"] = "', 1)[1]
            kept += [int(i) for i in re.findall(r"\{zone:(\d+)\}", value)
                     if int(i) in zone_map]
    ok = len(zone_map) == 56 and len(kept) > 100
    print(f"Texts.lua mapped zone tokens kept for WoWFA gate: {len(kept)} "
          f"{'ok' if ok else 'FAIL'}")
    failures += 0 if ok else 1

    # Wire strings (party-chat lines other players receive) stay English:
    # Persian on the wire scrambled {rt1}/quest-link rendering in chat
    # (2026-12-19 screenshot). None of build.WIRE_ENGLISH may be emitted.
    interface_lua = (ROOT / "addon/Polestar_faIR/Interface.lua").read_text(encoding="utf-8")
    leaked = [k for k in build_py.WIRE_ENGLISH
              if f'T["{k}"]' in interface_lua]
    ok = not leaked
    print(f"Interface.lua wire strings stay English: "
          f"{'ok' if ok else 'FAIL leaked ' + repr(leaked)}")
    failures += 0 if ok else 1

    # GroupFinder wire defaults are hardcoded English settings upstream
    # (announce/invite/ask/hello/goodbye); they must never gain a fa
    # interface entry either. Audit 2026-12-19: PartyChat + Messages L
    # keys are exactly WIRE_ENGLISH plus the local-only tellOnce line.
    gf_defaults = ["LFG {quests}, whisper me!",
                   "Hi! I'm on {quests} too, I've sent you an invite.",
                   "Hi all! I'm on {progress}.",
                   "Thanks for the group, have fun!"]
    leaked = [k for k in gf_defaults if f'T["{k}"]' in interface_lua]
    ok = not leaked
    print(f"Interface.lua GroupFinder wire defaults stay English: "
          f"{'ok' if ok else 'FAIL leaked ' + repr(leaked)}")
    failures += 0 if ok else 1

    names_lua = (ROOT / "addon/Polestar_faIR/Names.lua").read_text(encoding="utf-8")
    ok = "PolestarFarsiData.names" in names_lua and 'kind = "item"' not in names_lua
    print(f"Names.lua stash {'ok' if ok else 'FAIL'}")
    failures += 0 if ok else 1

    # Packaging gates (tools/build.py): version sync across both TOCs
    # and Bootstrap.lua, TOC file lists/Dependencies vs the zip
    # allowlist, pinned font size/hash, translation inventory. These
    # run here too so a drift fails tests, not only the zip build.
    for label, gate in [
            ("version sync (TOCs + Bootstrap.lua)", build_py.version),
            ("TOC vs zip allowlist", build_py.check_toc_allowlist),
            ("pinned fonts", build_py.check_fonts),
            ("translation inventory", build_py.check_translation_inventory),
            ("shipped Lua syntax", build_py.check_lua_syntax)]:
        try:
            gate()
            print(f"gate {label}: ok")
        except Exception as exc:
            print(f"gate {label}: FAIL {exc}")
            failures += 1

    # A name containing "]]" must not terminate the Names.lua long
    # string: "]" is escaped as %5D (upstream Unesc decodes any %XX).
    escaped = build_py.name_escape("a]]b]c%d\te")
    ok = "]]" not in escaped and escaped == "a%5D%5Db%5Dc%25d%09e"
    print(f"Names ]] escape {'ok' if ok else 'FAIL ' + repr(escaped)}")
    failures += 0 if ok else 1
    ok = "]]" not in names_lua.replace("]] },", "")
    print(f"Names.lua no stray ]] {'ok' if ok else 'FAIL'}")
    failures += 0 if ok else 1

    # Release notes slicing: only the current version's section ships
    # (GitHub release + CurseForge changelog).
    import curseforge_upload as cf_py
    notes = (ROOT / "RELEASE_NOTES.md").read_text(encoding="utf-8")
    try:
        ver = build_py.version()
        section = cf_py.slice_release_notes(notes, ver)
        ok = (section.startswith(f"# Polestar Farsi {ver}")
              and section.count("# Polestar Farsi ") == 1)
        print(f"release notes slice {ver}: {'ok' if ok else 'FAIL'}")
        failures += 0 if ok else 1
    except Exception as exc:
        print(f"release notes slice: FAIL {exc}")
        failures += 1
    try:
        cf_py.slice_release_notes(notes, "9.9.9")
        print("release notes slice missing version: FAIL (no error)")
        failures += 1
    except ValueError:
        print("release notes slice missing version: ok")

    print("ALL PASS" if failures == 0 else f"{failures} failure(s)")
    return 0 if failures == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
