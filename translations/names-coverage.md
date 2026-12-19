# Polestar Farsi — names coverage (faIR)

Built by `tools/build_names.py` from WoWFA data. Persian names are WoWFA's verbatim
(NPC role-first forms as in the data); nothing was retranslated.

## WoWFA schema found

- `data/quests/qNNNN.json` (212 files): object keyed by **quest id** ->
  `{h, t, obj, det, pro, com, desc, o}`; `t` is the Persian title (5604 rows).
  819 titles contain `{{tag:English|fa}}` tokens, resolved from WoWFA dicts
  (unresolved token names kept in English: none).
- `data/names/{npc,zone,it,itn,obj,spell,boss,class,set,tree}/<letter>.json`:
  flat object **lowercase English name -> Persian**, no numeric id. Row counts:
  npc 10865, zone 1613, it+itn 20593, obj 141, spell 1479.
- `data/tpl/<letter>.json`: English template line -> Persian, with inline
  `{{tag:English|fa}}` pairs (fac/cls/sp/zn/it/npc/qs), used only to fill dict gaps.

So only quests map by id directly; every other kind maps English name -> id
through the upstream English indexes (forever-db, compiled guide names tables,
trTR comments, TravelData, Dungeons Art comments, Nav areaNames).

## Coverage by kind

| kind | mapped | English-id universe | coverage | unmapped (classic id) | unmapped (Forever-new id >=200000) | deDE pack |
|---|---:|---:|---:|---:|---:|---:|
| quest | 5604 | 6230 | 90.0% | 626 | 0 | 4951 |
| npc | 11555 | 15304 | 75.5% | 213 | 3536 | 5809 |
| object | 2238 | 10834 | 20.7% | 7959 | 637 | 1263 |
| item | 21708 | 26039 | 83.4% | 2976 | 1355 | 24194 |
| spell | 275 | 359 | 76.6% | 71 | 13 | 0 |
| faction | 14 | 33 | 42.4% | 19 | 0 | 57 |
| area | 797 | 797 | 100.0% | 0 | 0 | 0 |
| zone | 56 | 56 | 100.0% | 0 | 0 | 0 |
| taxi | 67 | 67 | 100.0% | 0 | 0 | 46 |
| encounter | 0 | 0 | - | 0 | 0 | 220 |
| map | 43 | 44 | 97.7% | 1 | 0 | 22 |
| subzone | 3065 | 3120 | 98.2% | 55 | 0 | 2699 |

Universe = every id the clone names in English for that kind (forever-db + guides +
the kind's own table); quest universe also includes WoWFA's own quest ids.
Mapped ids outside the universe: quest 169 (WoWFA titles for ids forever-db/guides
do not name). deDE counts are the German pack's chunk lines, for scale only.

- **quest**: WoWFA data/quests q*.json, id -> t (direct); {{tokens}} in titles resolved from WoWFA dicts.
- **npc**: WoWFA data/names/npc (English key) x forever-db npc.jsonl + guide names.
- **object**: WoWFA data/names/obj (only 141 rows) x forever-db object.jsonl + guide names.
- **item**: WoWFA data/names/it + itn x forever-db item.jsonl + guide names.
- **spell**: WoWFA data/names/spell x guide spell tokens only (no spell id table in clone).
- **faction**: WoWFA {{fac:..|fa}} pairs + zone/npc dicts x guide faction tokens.
- **area**: WoWFA data/names/zone x guide area tokens (AreaTable ids).
- **zone**: WoWFA data/names/zone x guide zone tokens (uiMap ids).
- **taxi**: TravelData English "Place, Zone", both parts from WoWFA zone dict, joined with ،.
- **encounter**: no English encounter table in the clone (deDE has 220) - empty.
- **map**: WoWFA data/names/zone x Dungeons Art/ArtFiles map-id comments.
- **subzone**: WoWFA data/names/zone x Nav areaNames (WMOAreaTable row ids).

## Gaps, honestly

- **Forever-new ids** (npc/item/object/quest in the 200000+/90000+ ranges) are mostly
  unmapped: WoWFA translated the classic game, so a Forever-only name has no Persian
  row to take. They show in English until WoWFA (or a faIR pass) names them.
- **object**: WoWFA has only 141 object rows, so most object ids stay English.
- **spell / faction / area / zone**: mapped only for ids the guides actually tokenise
  (no full English id table for these kinds in the clone).
- **encounter**: empty - no English encounter-id table in the clone to join on.
- **taxi**: 0 of 67 nodes unmapped (a part missing from the zone dict): none
- **area / spell / zone**: upstream `Names.Area`/`Names.Spell` answer only from a
  native client and GuideTexts resolves `{zone:id}` only natively; the PolestarFarsi
  bootstrap wraps Area/Spell/Get to fall back to these chunks, and tools/build.py
  bakes Persian zone names into guide texts at build time. quest/npc/object/item/
  faction/taxi/map/subzone already read from the pack upstream.

## Westfall guide tokens

151 distinct {kind:id} tokens in translations/westfall-fa.json (en + comments); 141 mapped, 10 unmapped
(unmapped show in English, acceptable for the prototype).

| token | English |
|---|---|
| {npc:261306} | Faldrim Anvilmar |
| {npc:261319} | Durgen Dirgehammer |
| {npc:265002} | Ghostly Attendant |
| {object:290} | Furlbrow's Wardrobe |
| {object:1166} | Alexston's Chest |
| {object:2152} | Pig and Whistle Tavern |
| {object:2156} | Limited Immunity |
| {object:2724} | Sack of Oats |
| {object:147516} | Dark Iron |
| {spell:202} | Two-Handed Swords |

## Data snapshot

- WoWFA base: local snapshot (2026-12-13).
- Overlay: npc (all 27 files, 10865 rows) and zone (19 of 26 files) fetched
  fresh from GitHub on 2026-12-18 before the connector returned HTTP 429; the bulk
  fetch stopped there, so quest/item/object/spell/zone-rest are the 2026-12-13
  snapshot. Re-run the fetch + this script later to refresh everything.

## Addendum 2026-12-19 — locale-pack gaps filled, item removed

Hand-filled faIR rows (Persian proper names; meaningful surnames/titles
translated, personal names transliterated, existing WoWFA forms reused
where a boss/place already had one) for every id the upstream locale
packs (deDE/esES/esMX/frFR/koKR/ptBR/ruRU/zhCN/zhTW Names.lua +
Subzones.lua) name that faIR lacked, plus every guide-token spell id:
faction +60 (74 total), encounter +342, objective +41 (new kind),
object +766 (3004), npc +1771 (13326), quest +163 (5767), spell +84
(359), subzone +55 (3120). Remaining vs the locale-pack union: 0 in
every kind. Item names stay English always: the 21708-row "item" kind
was removed from names-fa.json (tools/build.py already dropped it, and
tools/build_names.py no longer generates it; hand-filled rows are
preserved across rebuilds). Still unmapped against the broader
forever-db/guide English universe (ids no locale pack localizes):
object 7830, npc 1980, quest 488, map 1; spell/faction/subzone/area/
zone are complete against that universe too.
