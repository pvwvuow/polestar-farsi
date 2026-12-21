# Polestar Farsi 0.1.42

- Fix (tooltips): a Persian tooltip sentence is never cut with "..." or squeezed into a narrow column because of the width the pooled line left behind. The pre-wrap width of a tooltip line used to be read from the font string, which before the client's layout is the width of the previous (or the natural) text: a short earlier tooltip made the next sentence end in an ellipsis or wrap into 60px columns. fixTooltipLine now decides the width itself (200-280px, or the real tooltip width when it is already on screen) and the line is wrapped as a plain wrapping string at exactly that width: no ellipsis, no height cap, no dependence on what was hovered before.
- Fix (tooltips): the text no longer draws outside the tooltip frame. A pre-wrapped paragraph kept the full wrap width as its box even when the widest line was much narrower (a long word ended a line early); with RIGHT justify the text then sat in a box wider than the tooltip's padding. The box now hugs the widest visual line (+4% and 4px so the client never re-wraps our lines in visual order).
- Fix (tooltips): one right edge. When a tooltip is on screen its Persian lines are stretched to the tooltip's inner width (from the frame's real left/right edges), so the right-aligned lines of a paragraph, a title and a one-line note all end on the same edge, even when an English title or item line made the tooltip wider. Only lines we shaped, only "left" lines with an empty right half, only ever wider; ClearLines/SetOwner give the original width back.
- Fix (order): a Persian comma or semicolon between two English names ("Stormwind، Un'Goro", "Aged، Dying") stays inside the English list, like the ASCII comma, the bracketed list of 0.1.41 and every Persian app. It used to cut the list: the names swapped places and the comma landed in front of the name it follows. Before Persian text the comma still follows its name.
- Tests: stale pooled width (24/40/90px) keeps a fitting tooltip sentence on one line without ellipsis, a long paragraph wraps with a box that hugs its widest line, a shown tooltip stretches its lines to the inner width and ClearLines restores them, and the English comma list order (the first two fail on 0.1.41).
- Audit: all 19k Persian strings (guides + interface) were run through the reorder and compared with a reference UAX#9 implementation; the only systematic difference that is a real defect is the comma case above. The rest are deliberate (number ranges stay 10-18, a bracket pair around English stays whole, accents follow their letter, menu paths).

# Polestar Farsi 0.1.41

- Fix: menu paths no longer scramble inside a Persian sentence. "در تنظیمات > Discovery > Lookup" merged the two English names (and the arrow between them) into one left-to-right block, so the path read Settings, Lookup, Discovery. A " > " / " < " / " › " / " → " between names is now a segment boundary like the middle dot: each name keeps its own place, and the arrows mirror and point the way the line reads (Settings > Discovery > Lookup from the right).
- Fix: quotation marks around English text stay with that text. Persian guillemets (« ») and straight double quotes that hold only Latin text now pair up and stay in the Latin run, so «Sea Wolf» MacKinley and "Not enough rage" keep both quotes around the right words instead of one quote ending up on the far side of the sentence. Quotes around Persian text still mirror as before.
- Fix: a Persian comma inside a bracket pair of English words ("(Key Bindings، Polestar)") belongs to the English list. It used to split the pair, so the brackets, the quote before them and both names swapped places.
- Fix (tooltips): the pre-wrap width of a Persian tooltip line no longer comes from a stale tooltip width. The client only resizes a tooltip in Show(), so while lines are being added GetWidth() is the width of the previous tooltip on that frame; a small "Hearthstone" tip made the next Persian sentence wrap at ~60px and a wide quest tip stretched it, so the same text wrapped differently depending on what was hovered before. Only a tooltip that is on screen uses its real width; one still being built wraps at a width from its font size (200-280px) and the client then sizes the frame to the lines.
- Tests: the headless suite covers the menu-path order and arrow mirroring, quotes/guillemets around English, the bracketed English list, and the stale-width tooltip wrap (fails on 0.1.40).

# Polestar Farsi 0.1.40

- Urgent fix: 0.1.39 could hang the game on the loading screen. The new Persian leading bump called SetSpacing, which was hooked into reflow, so bump -> hook -> reflow -> ensureFont -> bump ping-ponged against upstream layout resetting spacing to 0/3. Spacing changes no longer drive reflow at all, and our own SetSpacing calls are busy-guarded so they can never re-enter the hooks. The leading floor itself is unchanged and is re-raised on the next text/layout pass.

# Polestar Farsi 0.1.39

- Fix (screenshots 2026-12-19 23:25): wrapped Persian lines no longer sit so close they touch/overlap. Guide goal/sub rows carry line spacing 0 and the step tip 3, sized for the Latin face, while Vazirmatn's ascenders/descenders are far taller. Persian text now gets WoWFA's proven gap for this face, floor(size * 0.45 + 0.5), as a floor: a larger upstream/player spacing is never lowered, an upstream repaint resetting spacing is re-raised, and a string reused for English gets its exact original spacing back. Row heights include the gap, so rows grow instead of clipping.

# Polestar Farsi 0.1.38

- Fix (screenshot 2026-12-19 23:18): the opened step tip no longer draws as a narrow long column. The folded tip's text is set while wrap is still off and the client reports it truncated, which earned a narrowing factor of ~0.35 that then carried into the expanded wrapping state. A narrowing factor now only survives within the same wrap state, truncation retries only fire from a single line (narrowing a multi-line visual only adds lines), and the retry loop is capped.

# Polestar Farsi 0.1.37

- Fix (screenshot pair, Collect Bathran's Hair; 0.1.36 did not fix it): Persian guide rows wrap to the next line like English instead of truncating to one ellipsised line, and the step tip's expand arrow shows the whole note. Root cause: the Forever client has no GetWordWrap/GetMaxLines getters (upstream never calls them), so the addon read every row as single-line and truncated it; wrap state is now tracked from the SetWordWrap/SetMaxLines setters themselves and re-applied after face changes.

# Polestar Farsi 0.1.36

- Fix (screenshot pair, Collect Bathran's Hair): Persian rows no longer truncate to one ellipsised line where English wraps to the next line. A client-reset wrap state (wordWrap on with maxLines 1, or wordWrap off under maxLines 2) is healed back to the row's remembered wrapping state, face changes preserve wrap/maxLines, and an ellipsised visual on a wrapping row rewraps full. The step tip's expand arrow now shows the whole note wrapped instead of nothing.
- Fix XP line order: the rate stays glued to its unit (580 XP/h), the middle-dot separator no longer merges segments (50h 17m stays its own segment), and a bracketed unit stays whole ((340 XP)).

# Polestar Farsi 0.1.35

- Audit fixes: comma/Persian number separators no longer reverse; Persian-digit ranges stay in order; nested colours restore the outer colour; single-line truncation shows ellipsis; build gate covers RequiredDeps alias; release workflow no stale default version.

# Polestar Farsi 0.1.34

- Fix text/ellipsis flicker: settled visual is kept across upstream refreshes and small autosize width changes; narrowing never restarts.

# Polestar Farsi 0.1.33 (test, unpublished)

- Fix: Persian rows ellipsised / client-wrapped where English
  wrapped full (screenshot pair: goal row "... A Mysterious" with
  Drop chance under it; While-here hand-in with the quest name's
  tail "(9" on the top line and its head below, guillemets
  scrambled). Measured width can read narrow against the drawn
  line, so wrapping now keeps a 4% safety margin; a wrapping
  string the client still ellipsises retries narrower and
  pre-wraps logically while another line is allowed (never past
  upstream maxLines, never in a fixed-height box); the exact-fit
  guard no longer keeps a client-truncated visual, and a
  truncated row rewraps once even when its layout read unchanged.
  Audited the other truncation paths: single-line and maxLines
  ellipsis stay exactly upstream's limit.

# Polestar Farsi 0.1.32 (test, unpublished)

- Fix: the hero card's gold Continue button drew ادامه reversed
  (screenshot: step line above it shaped, button label logical).
  Widgets buttons carry their label as a child FontString
  (b.Label), not the button's own font string, and direct
  b.Label:SetText calls bypass SetButtonText. Button labels are
  now detected via parent.Label too, SetButtonText and
  Widgets.Button force-shape a label still logical after the set,
  and a native Button:SetText also fixes a distinct child label.
  Audited every button path: native, Widgets, direct child label,
  dropdown/tab/template labels.

# Polestar Farsi 0.1.31 (test, unpublished)

- Fix: guillemets drew reversed (screenshot: «برادری دیفیاس» with
  the chevrons pointing the wrong way). « » are bidi-mirrored like
  parentheses, but Shape.lua's mirror table only had ASCII
  brackets; they (and single ‹ ›) now flip in RTL runs, so the
  opening mark shows as » on the right and the closing as « on
  the left, around Persian and Latin names alike. Audited every
  mirrored character in the data: () [] {} <> already mirrored,
  guillemets were the only gap.

# Polestar Farsi 0.1.30 (test, unpublished)

- The «فا» button tooltip is now two tidy lines instead of one long
  line: left-click with the Persian state coloured green «روشن» /
  red «خاموش», and right-click with «تنظیمات فارسی» in teal.

# Polestar Farsi 0.1.29 (test, unpublished)

- New: right-clicking the «فا» button under the guide window opens
  the settings window straight on the «فارسی» section (Setup >
  General > فارسی), scrolled to its first row and lit, via
  upstream ShowOptions("language") + Options.Jump on the section's
  first control. Left-click still toggles Persian/English; the
  tooltip now says so.

# Polestar Farsi 0.1.28 (test, unpublished)

- Fix: the collect row still ellipsised in game in 0.1.27
  («Suspicious Industrial Supplies را …») while English showed it
  full over two lines. IsTruncated is true on such rows from height
  clipping alone (autosize height one line, text two), and treating
  it as "too wide" shrank the wrap width ten times, past maxLines,
  into an ellipsis. Width evidence is now only extra client lines,
  a line measuring wider than the box, or IsTruncated on a
  single-line string. The reflow exact-fit guard also kept an
  ellipsised visual from an earlier pooled layout; it no longer
  keeps truncated text when the settled layout can hold it full.

# Polestar Farsi 0.1.27 (test, unpublished)

- Fix: Persian rows ellipsised where English showed the text full
  (screenshot: the collect row cut after «را» with «…» while English
  wrapped "Collect Suspicious Industrial Supplies from Suspicious
  Crate 2/8" over two lines). A maxLines=2 row whose autosize
  height still read one line before layout was capped to that one
  line; maxLines is upstream's exact ellipsis limit, so Persian now
  shows full within it and ellipsises only past it, exactly like
  English. Upstream FitCounts also stored the logical text in
  psFitted, so later layouts early-returned and counts could split
  ("2/" / "8"); psFitted is now synced to the visual text around
  the call.

# Polestar Farsi 0.1.26 (test, unpublished)

- New: a small «فا» button under the Polestar guide window toggles
  Persian <-> English in one click (gold = Persian on, grey = off;
  sets the language and reloads, since language applies on /reload;
  blocked in combat). It follows the window and hides with it, and
  shows in English mode too so Persian can be turned back on.

# Polestar Farsi 0.1.25 (test, unpublished)

- Fix: punctuation around Persian text with numbers was scrambled
  (screenshot: «خاک زهرآلود (بخش ۴)» showed the closing bracket
  unmirrored after the ۴). A ()/[] pair is now classified by its
  content: Persian inside resolves RTL and mirrors even when it
  ends in a Persian digit; Latin/number-only pairs stay Latin
  ("Dire Condor (54%)", "(Rank 5)"). Guillemets, braces, angle
  brackets and quotes audited and already correct.
- Fix: a button label set directly on the button's font string
  (dropdown value, tab, template label) was never marked as a
  button label, so it took prose RIGHT justify and un-centred in
  its button (sporadic ادامه/اجرا). It is now detected from the
  parent Button in the SetText hook and the login sweep, and
  stays CENTER like every other button label.

# Polestar Farsi 0.1.24 (test, unpublished)

- Fix: colour highlighting landed on the wrong words in wrapped and
  single-line rows — the item/NPC name stayed plain while the verb
  («بخر») or the description after it took the colour. In the
  wrap/truncate/chat paths colour codes were placeholder atoms, and
  a zero-width placeholder reorders as a neutral, so the code was
  emitted after the name it coloured. Colour placeholders are now
  expanded back to real codes before shaping (Shape.line carries
  them per character), a colour glued to a link/icon merges into
  that atom in every path, and a truncation cut inside a colour
  span closes it. Regression tests cover wrapped item/NPC names,
  single-line rows and coloured item links.

# Polestar Farsi 0.1.23 (test, unpublished)

- Fix: everything showed in English in 0.1.22. That version made the
  data pack (Polestar_faIR) hard-depend on PolestarFarsi, but
  Polestar loads the pack from Core/Locale.lua while its own files
  are still running and PolestarFarsi itself depends on Polestar, so
  LoadAddOn failed and no Persian data ever loaded. The pack again
  depends on Polestar only (as in 0.1.21 and earlier); without the
  bootstrap it is inert, since faIR is only registered by it. The
  build gate now pins this so it cannot regress.

# Polestar Farsi 0.1.22 (test, unpublished)

- Packaging/build hardening, no intended in-game behaviour change:
  the build now fails on a missing translation file or an
  untranslated (empty "fa") entry instead of silently shipping
  English (the six party-chat wire strings are the one exception and
  must stay empty), on an unknown name kind (including "item") or a
  bad name id, on a version that is not X.Y.Z or disagrees between
  the two TOCs and Bootstrap.lua's VERSION, on a TOC file list or
  Dependencies line that disagrees with the zip allowlist, on either
  pinned font (Vazirmatn, WoWFAChat) differing in size/SHA-256, and
  on shipped Lua that does not parse (checked before zipping). A
  name containing "]]" can no longer break Names.lua ("]" is escaped
  as %5D). The zip is written atomically, so a failed build never
  leaves a truncated zip or clobbers the previous one. Interface
  fragments keep their exact leading/trailing spaces (" or ").
- Polestar_faIR hard-depends on PolestarFarsi as well as Polestar.
  (Reverted in 0.1.23: it broke the pack's early load and left
  everything English in game.)
- Release automation: GitHub release notes and the CurseForge
  changelog carry only the current version's section (a missing
  section fails the release); CurseForge upload validates its
  inputs, sends WoWFA as an optional dependency (slug overridable
  via repo variable) and takes releaseType from a repo variable
  (default beta); font fetch, lupa install and the CurseForge
  upload retry transient network failures.
- Docs corrected to what ships: 5,820 interface strings, 13,327
  guide texts across 260 guides, both fonts credited, Shape.lua's
  local modifications and the hand-filled encounter/objective name
  rows credited in THIRD_PARTY.md. Missing 0.1.17/0.1.18 notes
  added below.
- Tests: packaging gates (version sync, TOC/allowlist, font pins,
  Lua syntax, ]] escape, notes slicing) added to run_tests.py.
  Not verified in real game.

# Polestar Farsi 0.1.21 (test, unpublished)

- Mixed FA/EN word order (Mohammad's screenshot): navigator label
  "Dire Condor را برای Tough Condor Meat بکش" read in logical order
  left-to-right because first-strong base direction saw the English
  name first. A Persian sentence frame around English names is now
  RTL wherever the name sits (3+ Persian words, two interleaved
  Persian runs, or a frame word را/برای/که/است/شد/می‌شود); an English
  sentence holding one Persian name stays LTR. This also fixes guide
  lines that start with an English name and continue in Persian.
- Code tokens are atoms everywhere: {rt1}..{rt8}/{star} raid markers,
  {quests}/{progress} message placeholders and any unresolved guide
  token ({npc:123}) are lifted out before bidi reorder, so their
  braces can no longer flip and read as scrambled code inside a
  Persian line (settings message hint, previews, guide text).
- Wire audit, complete: every string sent to other players stays
  English. PartyChat/Messages L keys are exactly WIRE_ENGLISH plus
  the local-only tellOnce notice; GroupFinder announce/invite/ask/
  hello/goodbye defaults are hardcoded English upstream and now
  test-guarded against gaining a fa entry; objective labels and
  quest/item links on the wire are the client's own English;
  addon-message payloads (Party/Transit/Update/GroupFinder protocol)
  carry ids/coords/versions only, no localized text.
- Tests: condor-label, token-atom and wire-default checks added; all
  8 scenarios pass. Not verified in real game.

# Polestar Farsi 0.1.20 (test, unpublished)

- Party-chat quest lines stay English (Mohammad's screenshot: on quest
  completion the party line rendered as scrambled code-like text --
  "آماده rt1} Polestar:[17] Assessing the Threat (Complete)]: / تحویل
  است"). Those lines are sent to other players over SendChatMessage;
  logical Persian on the wire is unshaped/reordered for every receiver
  and broke the {rt1} star token and the quest link, and the fa marker
  had lost its trailing space in the build, breaking upstream's echo
  filter. The six wire strings (marker, objectives frame/separator,
  ready-to-turn-in, looted-starts, "this quest") are now excluded in
  tools/build.py (WIRE_ENGLISH) whatever translations say, like
  upstream's English GroupFinder message defaults. Everything shown
  only to you stays Persian.
- Tests: wire-string check added to run_tests.py. Not verified in real
  game: finish a quest in a party, the line should read
  "{rt1} Polestar: [quest] is ready to turn in" with the star icon.

# Polestar Farsi 0.1.19 (test, unpublished)

- Standalone chat font: plain Vazirmatn on the whole chat box changed
  how every English line looks (Mohammad's report). Ported WoWFA's
  fix: the merged WoWFAChat face (Liberation Latin narrowed to the
  game chat width + Vazirmatn Persian, OFL shipped), applied lazily
  only when a Persian Polestar line first shows in chat/UIErrors and
  at whole-point sizes, so an English-only chat keeps the game's own
  font untouched. Fallback to Vazirmatn if the merged face cannot
  load. With WoWFA present the chat face stays WoWFA's, as before.
- Tests: all 8 scenarios pass, incl. lazy-apply and merged-face
  checks. Not verified in real game: English general chat should now
  look default again standalone.

# Polestar Farsi 0.1.18 (test, unpublished)

- Standalone zone-name setting fixed: the zone dropdown stores a
  three-way number (1/3) while the other name toggles store
  booleans, and the reader only checked for false, so choosing
  English zone names without WoWFA snapped back to Persian.

# Polestar Farsi 0.1.17 (test, unpublished)

- Farsi settings polish: dropdowns are wide, the section is titled
  just «فارسی», shorter note/labels («نقشهٔ بزرگ», «اصطلاح و
  مهارت»), and the spell-title dropdown moved beside the other
  name-display dropdowns.

# Polestar Farsi 0.1.16 (test, unpublished)

- Farsi settings section inside Polestar's own settings (Setup > General, under Language, via upstream RegisterOptions): NPC names 1/2/3, zone names, world-map zone label, quest names, quest text/objectives, object names, spell names + title, class names, terms/skills, guide button. With WoWFA every write goes through WoWFA's own Room.Set/SetModule/db fields + F:Fire, so both panels stay in sync live; without WoWFA choices persist in PolestarFarsiDB.names and wowfaMode reads them. Item names stay always English and are absent on purpose.
- Release prep: CURSEFORGE.md (Required Dependency -> Polestar so the CurseForge app auto-installs it, Optional -> WoWFA, project description draft, checklist). Hard TOC dependency kept: without Polestar the game itself shows "Dependency missing" and refuses to load, so no in-game warning is possible there; missing Polestar subfolders and missing WoWFA (once) now warn in chat at login. /pfa guide added.
- Tests: options registration + write-through to WoWFA + local mirror; all scenarios pass. Not verified in real game: settings section layout/RTL rows need Mohammad's in-game test.

# Polestar Farsi 0.1.15 (test, unpublished)

- Full audit fix: interface complete vs upstream locales (5,826 strings, Recorder + trail prints + Persian /pfa), guide texts 13,327 across 260 guides (leveling + professions complete, reputation/class/collectibles partial), names 26,996 in 12 kinds complete vs locale packs, item names always English and removed from data.
- Runtime: chat/UIErrors Vazirmatn standalone, link atoms never split, player chat untouched, pooled button/tooltip restore, repair verification, placeholder collisions, tooltip resize, overflow, mode-off truly off, language command, NPC fa+en, late WoWFA, load-order guards.
- Packaging: build fails on warnings/missing files, reproducible allowlist zip with README, release workflow tag-gated with tests.
- Honest remaining: ~4,019 long non-leveling guide prose texts and name ids no upstream locale localizes still show English; not verified in real game.

# Polestar Farsi 0.1.14 (test, unpublished)

- No more "Your install is mixed or incomplete (Polestar 0.5.0.3,
  Polestar_faIR 0.1.13)" warning. That is upstream Polestar's own
  install check (Core/Data.lua): it compares the Version of every
  Polestar_* folder against Polestar's own version and calls any
  other number a mixed install. The language pack must be named
  Polestar_faIR for Polestar to load it, but it is a community pack
  with its own version numbers, so it always tripped the check. Its
  TOC now says Version: dev (upstream's own "unknown version" value,
  which the check skips) and carries the real version in
  X-PolestarFarsi-Version. Nothing was actually mixed or incomplete;
  do NOT delete the Polestar folders as the warning said. A proper
  upstream fix would exempt community locale packs from the check.
- Audit of every Polestar output path for the reversed-Persian
  pattern: direct DEFAULT_CHAT_FRAME:AddMessage calls that bypass
  ns.Print (Commands status goal/objective lines, tabs list, memory
  summary, /polestar help) and UIErrorsFrame lines ("Take %s first",
  "%s not found nearby.") now shape + pre-wrap logical Persian while
  faIR shows; English and WoWFA presentation-form lines pass
  byte-identical, colours forwarded. SendChatMessage stays logical
  (wire format for other players).
- Tests: direct AddMessage goal/help lines, UIErrorsFrame line +
  colour forwarding, English/WoWFA untouched; 920 checks, 0 failures.

# Polestar Farsi 0.1.13 (test, unpublished)

- Polestar's own chat messages (ns.Print / ns.Notice, e.g. the Keep
  notice) are shaped before they reach chat: they drew logical Persian
  reversed while every window was correct. Pre-wrapped logically at the
  chat width so client wrapping cannot scramble them; item links stay
  English and byte-identical. Chat frames and other addons' lines are
  untouched.

# Polestar Farsi 0.1.12 (test, unpublished)

- Item names stay English always (2026-12-19): wowfaMode
  forces item = English whatever WoWFA's item-name switch says and
  with no WoWFA installed, so "collect X" lines name the item as the
  game does. The 21,708 Persian item names are no longer shipped in
  Names.lua (build.py drops the item kind), so no path can show one.
- Tests: item nil standalone and with WoWFA item names on, no item
  chunks in the pack.

# Polestar Farsi 0.1.11 (test, unpublished)

- Overflow: narrow boxes (<40px) now wrap/truncate instead of shape-only;
  single-line shrink factor actually applied; settled width/anchors
  reflow on the next-frame recheck; maxLines ellipsis measured inside
  the box; height-capped fixed boxes; exact-fit shrink no longer adds
  a line after the parent allocated height; upstream TextWidth/FitText
  measure the logical line; fixed-width button labels bounded;
  tooltip lines measure shaped text against the real tip width.
- Zone names: guide-text zone baking was dead code (patchGuideTexts
  never called) and repair registered texts before name chunks, so
  {zone:} tokens always rendered English; both fixed, pack loads
  Names before Texts. Compat.GetMapName (Journey/GoTo/Travel/Search
  bypass Names) now follows the WoWFA gate. WoWFA zoneMap 1/2/3 is
  the world-map label only: namesZone on = Persian zone names in
  Polestar regardless of zoneMap; namesZone off = English.
- Tests: overflow fit assertions (every visual line inside its box),
  zone-on guide bake, Compat gate; 835 checks, 0 failures.

# Polestar Farsi 0.1.10 (test, unpublished)

- Root cause of still-reversed text: shaped lines containing ، ؛ ؟ or Persian digits were counted as logical and re-shaped every frame by the recheck; fixed (letters-only detection + visual identity guard).
- Per-instance SetText hooks (WoWFA pattern): upstream Theme.Font instance hooks shadowed the shared method table, so pre-registered strings never shaped; sweep + Theme.Font/W.Text patches now hook each instance.
- Pooled English-after-Persian cleanup, entry-less owned font repair, measure string no longer re-enters hook, wrap width-4, IsTruncated guard.
- Tests: C_Timer mock + punctuated/instance-shadow/button-pool regressions, 787 checks, 0 failures.

# Polestar Farsi 0.1.9 (test, unpublished)

- Root cause of half-reversed/square text: shaping was gated on frame
  ancestry, so Persian on Blizzard-parent surfaces (Settings, GameMenu,
  WorldMap/Minimap pins), unnamed rows and not-yet-parented strings was
  never shaped or fonted. Scope is now by content: logical Persian is
  this pack's wherever it sits (chat/edit boxes excluded; WoWFA
  presentation-form text untouched except font repair on our strings).
- Squares: while faIR shows, Polestar's Theme.FontSpec/SetFace always
  resolve to Vazirmatn, shaped strings get their font back after resets,
  a next-frame recheck repairs late font/parent changes, and symbols
  Vazirmatn lacks (checks, crosses, arrows, stars) become ASCII.
- Overflow: visual text is measured on a dedicated hidden string,
  upstream wordWrap state is never flipped, exact-fit boxes are not
  truncated by a margin, long words char-split/char-truncate, and
  layout changes after text (width/wrap/maxLines/anchors/parent)
  reflow the logical text.

# Polestar Farsi 0.1.8 (test, unpublished)

- Fixed reversed Persian in mixed lines like the arrow label
  "برو به Algaz Station" (shown as "ه ب ورب Algaz Station"): base
  direction was chosen by counting Arabic vs Latin letters, so a
  Persian sentence naming a long English place was treated as LTR and
  the Persian run parked left of the name. Direction now follows the
  first strong character (Unicode bidi): Persian-first lines are RTL
  however long the English name is, English-first lines stay LTR.
  Right-justification follows the same rule, and wrapping/truncation
  are logical for any line containing Persian.
- Regression tests assert the exact visual order on the arrow label,
  button and tooltip paths, plus colour-code/icon/number prefixes and
  English-first lines staying LTR.

# Polestar Farsi 0.1.7 (test, unpublished)

- Fixed garbled/reversed Persian on the guide banner and tracker header:
  ownership now recognises Polestar's psGuide/psGuideWindow widget fields
  on userdata frames, including unnamed settings copies of the guide
  window, so those labels are shaped and right-justified like the rest.
- Diamond placeholders removed: combining hamza ezafe is written with
  yeh before shaping, tatweel/arrows/ticks with no glyph are normalised.
- Quote marks are punctuation only («%s»); the literal words are gone.
- Text no longer overflows its box: wrapping/truncation keep a wider
  margin and shrink further if the client re-wraps.
- Login sweep repeats after 1s and 4s for lazily built windows.
- LICENSE and THIRD_PARTY.md are now inside the zip.

# Polestar Farsi 0.1.6

- Persian names now follow WoWFA's settings exactly: a name category
  (NPC, zone/area, quest, item, spell, object) switched off in WoWFA
  stays English in Polestar; switched on shows Persian. The NPC,
  zone-map and spell-title three-way display (Persian / Persian +
  English / English) is honoured, live without a reload. Without
  WoWFA installed every name stays Persian.
- Guide-text zone names are no longer baked at build time; they are
  resolved at registration under the same WoWFA zone setting.

# Polestar Farsi 0.1.1

Persian (faIR) companion addon for Polestar.

Version 0.1.1 fixes reversed Persian text. Display now follows the WoWFA
manual method with wrapping and right to left reordering on every line.

## What is included

- Persian interface strings for Polestar
- Persian leveling guide texts for Alliance and Horde
- Persian game names from WoWFA data
- Vazirmatn font and Arabic script shaping
- Right to left presentation for Persian guide text

## Install

1. Install Polestar first with all of its folders.
2. Put both folders from this zip in Interface/AddOns.
3. Enable PolestarFarsi and Polestar_faIR in the AddOns list.
4. Log in and type /reload once.
5. Use /pfa status to check the active language and shaping mode.

This is a community companion addon and it is not part of Polestar.
Polestar files are not modified.
