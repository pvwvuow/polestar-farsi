# Third-party credits

Copyright (c) 2026 the Polestar Farsi contributors, for this pack's own
code and translations, under GPL-3.0-only (see `LICENSE`). The
components and data below keep their own copyright and terms.

- **Polestar** — the addon this companion extends. Polestar Farsi follows
  Polestar's localisation contract (`Polestar_<locale>` data folder,
  `Polestar.L`, `Polestar.RegisterGuideTexts`, `Polestar.Names.AddChunk`,
  the Language setting) and is distributed under the same license,
  GPL-3.0-only (see `LICENSE`, copied from Polestar, whose own copyright
  notice stands at its head). No Polestar code is copied into this
  repository; the bootstrap patches its public-in-practice tables
  (`Polestar.Language`, `Polestar.Theme`) at runtime. The Persian guide
  texts are translations of Polestar's guide texts, keyed by the English
  originals. Upstream also publishes `LICENSE-EXCEPTION.md` with
  additional GPL-3.0 section 7 permissions for guide packs produced by
  Polestar's compiler and for skin addons using only the documented Skin
  API; that exception expressly does not cover guide text copied from
  Polestar's own guides or Polestar's code, and this pack does not rely
  on it — it is GPL-3.0-only throughout.
  https://github.com/Polestar-Guides/polestar

- **WoWFA** — the Persian World of Warcraft addon. Two things come from
  it, credited here:
  - `addon/PolestarFarsi/Shape.lua` is WoWFA's Arabic-script reshaper
    (presentation forms, ZWNJ breaks, lam-alef ligatures, optional
    manual bidi), included with small modifications by this pack:
    wider combining-mark ranges, marks between lam and alef kept
    instead of dropped, and it publishes `PolestarFarsi_Shape`,
    filling `WoWFA_Shape` only when WoWFA itself has not (so it never
    overwrites WoWFA's global). If WoWFA itself is also installed,
    both addons shape with essentially the same code and
    already-shaped text is left untouched, so they do not
    double-shape each other's text.
  - The Persian game names in `addon/Polestar_faIR/Names.lua` (quest,
    NPC, object, spell, faction, area, zone, taxi, encounter,
    objective, map and subzone names) are mostly WoWFA's name data,
    taken verbatim and mapped to Polestar ids by
    `tools/build_names.py` — they were not retranslated here. The
    rows WoWFA had no name for (all encounter and objective names,
    plus gap rows in the other kinds, filled so coverage matches the
    upstream locale packs) were hand-filled in this pack: meaningful
    surnames/titles translated, personal names transliterated,
    existing WoWFA forms reused where one existed (see
    `translations/names-coverage.md`). Item names are deliberately
    not shipped: items stay English in Polestar. At runtime the pack
    also reads WoWFA's saved settings so its name switches apply in
    Polestar too (see README).

- **WoWFA Chat** — `addon/PolestarFarsi/Fonts/WoWFAChat.ttf`, WoWFA's
  merged chat face: Liberation Sans Latin narrowed to the game chat's
  Arial Narrow width and line height, plus Vazirmatn Persian, so
  English chat keeps the game's look while Persian lines can draw.
  SIL Open Font License 1.1; full license and credits ship beside it
  in `addon/PolestarFarsi/Fonts/WoWFAChat-OFL.txt`.

- **Vazirmatn** — `addon/PolestarFarsi/Fonts/Vazirmatn.ttf`, the Persian
  typeface by the Vazirmatn Project Authors, licensed under the SIL Open
  Font License 1.1. The full license ships beside the font in
  `addon/PolestarFarsi/Fonts/OFL.txt`.
  Copyright 2015 The Vazirmatn Project Authors
  (https://github.com/rastikerdar/vazirmatn)

- **Blizzard Entertainment** — World of Warcraft and the game's own
  names (quests, NPCs, places, items and the rest) belong to Blizzard.
  This is an unofficial fan-made companion addon, not affiliated with
  or endorsed by Blizzard Entertainment.
