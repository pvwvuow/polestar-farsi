# Polestar Farsi 0.1.61

- Fixed small Polestar tooltips: coordinates no longer spill outside the frame and the click help line is no longer cut off.
- Persian tooltips are readable again after the 0.1.59 layout problem.

## فارسی

- تول‌تیپ‌های کوچک درست شدند: مختصات از کادر بیرون نمی‌زند و خط راهنمای کلیک بریده نمی‌شود.
- تول‌تیپ‌های فارسی دوباره خوانا شدند.

# Polestar Farsi 0.1.60

- Hotfix: Polestar tooltips in 0.1.59 could show unshaped Persian (empty boxes). The 0.1.59 right-to-left tooltip layout is removed and the previous layout is back. The item-tooltip quest line fix stays.

## فارسی

- رفع فوری: در 0.1.59 بعضی تول‌تیپ‌ها مربع‌مربع می‌شدند. چیدمان قبلی برگشت.

# Polestar Farsi 0.1.59

- Polestar's own Persian tooltips now read right to left: the Persian label sits on the right and its value on the left, inside one content-width box, so values no longer float in the middle or hang outside the frame. English title lines in those tooltips hug the right edge too.
- A wider safety margin stops the client from ellipsising a line that measured as an exact fit.
- The quest-log help line breaks before "Shift-click".
- Persian quest lines under an item tooltip are shaped instead of showing as boxes (same fix as the copy built into WoWFA).

## فارسی

- تول‌تیپ‌های فارسی Polestar راست‌به‌چپ شدند: برچسب سمت راست و مقدار سمت چپ، و همه داخل کادر.
- جلوی بریده‌شدن خط با سه‌نقطه گرفته شد.
- خط‌های فارسی کوئست زیر تول‌تیپ آیتم دیگر مربع‌مربع نمی‌شوند.

# Polestar Farsi 0.1.57

- Regression fix (Mohammad 2026-12-27 evening, guide quest row tooltip became a giant screen-wide box, labels stranded left, values right, singles in the middle): the 0.1.56 re-shape made every double-line label/value logical, and the layout boxed a short label (Quest / Level) at the 130px half minimum while allocating the value's room from the label's natural width. Each double row's boxes summed past the content width, the content width grew, and every later row allocated from the grown width, ratcheting a many-row tooltip to over 1000px wide. A double half's box is now its own text (or its wrap room when longer), never the whole room. The 0.1.56 map pin title fix is kept. Item, spell and talent tooltips remain completely untouched.
- Tests: exact multi-section quest tooltip sequence (title, distance, Quest/NPC/Location/Level/Leads-to double lines with empty-left follow-ups, click help singles) reproduced a 1066px frame before the fix and a bounded tooltip frame after it, label/value boxes adjacent inside the frame, short labels not boxed at the half minimum, title full with no ellipsis, distance line untouched.

## فارسی

- رفع غول‌پیکرشدن تول‌تیپ کوئست که قابش کل صفحه را می‌گرفت و برچسب‌ها و مقدارها از هم جدا می‌افتادند. تول‌تیپ آیتم و اسپل و تلنت همچنان کاملاً دست‌نخورده می‌مانند.

## Included from 0.1.56 (never released)

- Fix (Mohammad 2026-12-27, map target pin tooltip: yellow Persian title cut with "..." at the visual right, the logical start lost, distance line under it): a pin tooltip line was first shaped by the legacy pass at the pooled tooltip's stale width, then the whole-tooltip pass treated that shaped text as final and locked its narrow box, so the client cut the visual line. Lines this addon shaped itself are now re-shaped from their logical text at the tooltip's real allocation. Item, spell and talent tooltips remain completely untouched, and WoWFA lines are never re-shaped.
- Tests: exact map pin sequence (foreign pin owner, SetText title, AddLine distance, PinTooltip, Show) with long, medium and mixed English-name Persian titles. Full text, no ellipsis, no stale narrow column, frame fits the title box, distance line untouched.

## فارسی

- رفع بریده‌شدن عنوان فارسی تول‌تیپ پین نقشه با سه‌نقطه و گم‌شدن ابتدای جمله. تول‌تیپ آیتم و اسپل و تلنت همچنان کاملاً دست‌نخورده می‌مانند.

# Polestar Farsi 0.1.55

Tooltip and label layout fixes on top of 0.1.54. Item tooltips remain completely untouched.

- Fix: auto-sized labels that had all the room they needed were ellipsised or wrapped after losing 2px to a safety margin. A box at least as wide as its own logical text is no longer treated as too narrow.
- Fix: single-line truncation now puts the ellipsis inside the measured cut instead of appending it after the overflow, so a maxLines=1 string with extra paragraphs truncates cleanly.
- Fix: a cached shaped visual is only reused at a narrower width when every line still fits, so stale wide text no longer sticks out of a shrunk box.
- Fix: pooled tooltip lines go back to auto width (0) instead of the previous line's measured width, which clipped later longer text down to a few words. Button word-wrap state is restored too.
- Fix: a hidden tooltip no longer reports the previous owner's width when capping, and the tooltip frame grows to fit the shaped lines so nothing sticks out of the box.
- Fix: hovering the same thing twice no longer skips the re-Show that sizes the frame, so the frame is never smaller than the shaped text.
- Fix: short buttons (under 32px tall) no longer word-wrap their labels.

## فارسی

- رفع بریده‌شدن یا دوخطی‌شدن برچسب‌هایی که جا داشتند ولی بی‌دلیل با سه‌نقطه قطع می‌شدند.
- تول‌تیپ باریک حالا خودش را پهن می‌کند تا متن فارسی از قاب بیرون نزند.
- هاور دوم روی یک چیز دیگر قاب تول‌تیپ را کوچک نمی‌گذارد.
- عرض قبلی خط‌های تول‌تیپ دیگر متن بعدی را نمی‌برد.
- متن دکمه‌های کوتاه دیگر نمی‌پیچد.
- تول‌تیپ آیتم‌ها همچنان کاملاً دست‌نخورده می‌ماند.

# Polestar Farsi 0.1.54

Cumulative release since 0.1.40: rewritten tooltip engine for Polestar's own pin/guide tooltips (Persian flush right, inside the box), Shape fixes for menu paths, quotes around English names and Persian commas in English parentheses, left-hand double-line labels (quest/location/level) left-justified, and the game-tooltip fixes below. Item tooltips remain completely untouched.


- Root-cause fix (Mohammad 2026-12-21: "spell description eats text, one word then ..., also the quest short description on the map and many other places"): Persian text was cut to ONE line with an ellipsis where English wraps in full. The addon tracks word wrap only from SetWordWrap/SetMaxLines calls it saw, and a string nobody had called a setter on read as "unknown", which the layout code treated as a single-line string and truncated. The client's default is wrap ON, and the Forever client does answer, just under other names (CanWordWrap, CanNonSpaceWrap, GetMaxLines; 1.60.1 dump). Wrap state is now read from those getters when no setter was seen, and when nothing answers it defaults to wrapping like the client. A string the client really reports as single-line (or with a maxLines) still truncates like English.
- Fix: a pinned one-line height on a shared tooltip line. When a Persian line of ours was handed back to the game, its MEASURED height was written back with SetHeight, which gives the pooled line an explicit one-line box; the next spell/talent/quest description drawn in that line was clipped to "one word ...". Restoring now sets height 0 (auto), the legacy tooltip path no longer records a height at all, and the test model treats SetHeight(0) like the client does.
- Scope: the game's own surfaces are hands-off. Polestar's tables hold references to Blizzard frames (world map, quest log, spell book...), and every frame found there was treated as Polestar-owned, so WoWFA/English text under it (spell and quest text) could be re-fonted, re-spaced and re-wrapped. Roots with a global name that is not Polestar's are no longer owned, and the ownership walk stops at the first foreign named frame on the way up. A tooltip line is flagged as ours only when it is ours (logical Persian from this pack, or a line we shaped); WoWFA's presentation lines in game tooltips are never flagged, so later SetWidth/SetFont/SetText on that pooled line can no longer re-font them.
- Tests: default-wrap string never ellipsised, client single-line/maxLines still honoured, pooled tooltip line height not pinned after reuse, Blizzard frame referenced from Polestar's tables keeps WoWFA and English text, font, spacing, box and justify byte-identical.

# Polestar Farsi 0.1.53 (test, unpublished)

- Regression fix (Mohammad 2026-12-21, screenshot Evocation: "it still affects item tooltips, makes everything disappear, spell/talent tooltips are all broken; the last CurseForge release does not do this"): the 0.1.50 whole-tooltip engine and the 0.1.52 game-tooltip pass no longer run on tooltips the game owns. Tooltip-type detection cannot be trusted on this client to keep them out, so scope is now ownership: the engine runs ONLY on tooltips Polestar itself owns/builds (pin/guide tooltips). Item, spell, talent, aura, unit and action tooltips get exactly the 0.1.40 CurseForge behaviour -- logical-Persian lines shaped in place, English and WoWFA lines untouched, frame width/height never set by us, no line-box height, no Show hook. Item tooltips still return first whenever detectable and Polestar lines still never land on them.
- Fix (Mohammad 2026-12-21 screenshot, quest pin tooltip): the left-hand labels of double lines (کوئست / مکان / لول) were right-justified inside per-row boxes, so each started at a different x. A single-line left half is now LEFT-justified and hugs the frame's left edge like the English NPC label; single lines and right halves still hug the right edge, wrapped left halves stay right-justified.

# Polestar Farsi 0.1.52 (test, unpublished)

- Fix (Mohammad 2026-12-21: tooltip text outside the box, spell/talent tooltips interfered with): **Game tooltips are no longer re-laid-out.** A spell, talent, aura, action or mount tooltip (detected from the tooltip data type, `GetSpell`, or the Set* call that built it) is the game's own: long wrapped English description lines, its own width and height. The 0.1.50 whole-tooltip engine counted those lines at their UNWRAPPED width (a spell tooltip came out 920px wide in the headless test) and then overwrote the frame height with its own sum. Now only Polestar's own Persian line (the talent-plan line, etc.) is touched: Vazirmatn, shaped, wrapped to the frame the client already built (at most 250px when the frame is narrow), RIGHT-justified and boxed to the frame's content width. Every game line keeps its text, font, box and wrap; the frame is never resized except to GROW over an overflow of our own line. Pooled lines go back to the game when reused. Unit/object/corpse tooltips and Polestar's own tooltips keep the full engine. Item tooltips stay completely hands-off.
- Fix: text hanging out of the bottom of Polestar's own tooltips. The frame height now includes the client's 2px gap between lines (the last lines of long tooltips sat outside the box).
- Fix: overflow guard. After each layout pass, and after every Show, our lines are measured in real screen coordinates (`GetRight`/`GetBottom` against the frame); the frame only ever grows to hold them, so Persian text cannot sit outside the tooltip box whatever the client did at Show.
- Fix (Persian order): a slash command inside a Persian sentence keeps its slash in front of the command word. `برای کمک /polestar help را بزن` drew as `polestar help/` (the slash resolved as an RTL neutral); only commands inside brackets were right. A slash opening a Latin word after a space/start/bracket now glues to it; `5/10` and `A / B` are unchanged. Checked against a UAX#9 reference over all 15,745 unique Persian strings: every remaining difference is a deliberate addon rule (English lists with Persian commas, menu paths, quotes, ranges, RLM).
- New: `/pfa debug` toggles printing of tooltip layout errors (off by default), for screenshots when a tooltip misbehaves.
- Tests: spell/talent tooltip scenarios (data-type and Set*-flag detection; game lines byte-identical; Persian box inside the frame; frame not blown up; pooled line handed back) and slash-command order. The headless Show model now measures the widest explicit line, like the client.

# Polestar Farsi 0.1.51 (test, unpublished)

- Fix (from draft PR #1 by the cloud agent, applied on the 0.1.50 tooltip engine; its tooltip wrap-width part was NOT taken, the 0.1.50 whole-tooltip pass already measures shaped text alone and item tooltips stay untouched): menu paths no longer scramble inside a Persian sentence ("در تنظیمات > Discovery > Lookup" merged the two English names and the arrow into one left-to-right block, reading Settings, Lookup, Discovery). A " > " / " < " / " › " / " → " between names is now a segment boundary like the middle dot, each name keeps its place and the arrows mirror. Quotation marks around English text stay with that text: « » and straight double quotes holding only Latin pair up and stay in the Latin run («Sea Wolf» MacKinley, "Not enough rage"), quotes around Persian still mirror. A Persian comma inside a bracket pair of English words ("(Key Bindings، Polestar)") belongs to the English list instead of splitting the pair. Headless tests for all three added; not yet tested in game.

# Polestar Farsi 0.1.50 (test, unpublished)

- Rework (Mohammad 2026-12-20: work on the addon properly from the start, fix every defect): the tooltip layout engine is rewritten from scratch as one deterministic whole-tooltip pass instead of the per-line patches of 0.1.41-0.1.49. Every half is classified and measured shaped from its text alone (never the stale client box), one content width is decided for the whole tooltip like upstream (widest line total, Persian wrapping at a readable cap, English widening the frame), every single Persian line gets that full width and RIGHT justify so all right edges hug the frame's right edge inside the box, double-line halves keep upstream's places, and the frame is sized exactly once to content plus padding. Show() only re-asserts that size, so no overflow, no column, no empty space, no flicker loop. Item tooltips: zero involvement -- upstream item additions deregistered, no translation, font, shaping, sizing or restore ever touches an item tooltip, full description exactly as the game shows it. English and WoWFA lines are never modified; pooled lines give font, justify, spacing, box and wrap state back on ClearLines/SetOwner.

# Polestar Farsi 0.1.49 (test, unpublished)

- Fix (Mohammad 2026-12-20, 0.1.48 item tooltip still interfered, description clipped, squares): item tooltips now get NO Polestar involvement at all. Upstream Polestar's own item additions (Gear, lookup, disenchant, keep, marks, quest leftovers, quest item lines) are deregistered and future registrations are no-ops, so no Persian line lands on an item tooltip to draw as squares; Hooks.AddLine/TooltipLines also refuse item tooltips. Item detection uses every client signal (frame names, tooltip-data type, displayed item, GetItem), the next-frame recheck skips item lines, and ClearLines/SetOwner no longer restores stale pooled width/height/font onto an item tooltip. The game's own item tooltip, full description included, is left exactly as-is.

# Polestar Farsi 0.1.48 (test, unpublished)

- Fix (Mohammad 2026-12-20, 0.1.47 text outside the tooltip box): frame/content widths no longer cap English halves or double-line totals under the actual line boxes, and a Persian left half beside an English right half is no longer stretched like a single line. Single Persian lines still hug the right edge inside the frame. Item tooltips: no intervention at all anymore -- no translation, font or shaping; exactly as upstream/other addons leave them.

# Polestar Farsi 0.1.47 (test, unpublished)

- Fix (screenshots 2026-12-20, 0.1.46): Persian single lines now hug the tooltip's right edge even when an English double line (NPC left, Persian/English right) sizes the frame -- every line's total, English halves included (capped), counts toward the shared content width, and the frame is exact-fit to it instead of grow-only, so no empty space beside the Persian. Item tooltips: layout, justify and English lines untouched, but Persian lines already in them (Polestar's own guide additions) get only Vazirmatn + shaping in place, left-justified as upstream put them -- leaving them completely alone in 0.1.46 drew them as squares.

# Polestar Farsi 0.1.46 (test, unpublished)

- Fix (Mohammad 2026-12-20, 0.1.45 fits but ragged): single Persian tooltip lines now share one content width, so their right edges line up on the frame's right edge, orderly right-aligned as Persian writing, mirroring how upstream's left edges line up for English. Item tooltips are not touched at all anymore (detected via the client's item state / item-tooltip frames), Polestar's own additions included.

# Polestar Farsi 0.1.45 (test, unpublished)

- Fix (Mohammad 2026-12-20, 0.1.44 column fixed): tooltip text sometimes overflowed the frame. The client re-sizes the frame at Show from game-face widths, shrinking it under our line boxes, and a later pass with no line change never regrew it. Frame sizing now always applies, Show re-runs the fix, and a visual line wider than the wrap cap widens its box instead of spilling past the frame edge.

# Polestar Farsi 0.1.44 (test, unpublished)

- Fix (screenshots 2026-12-20, 0.1.43 still broken): clear any pooled maxLines=1 cap on Persian tooltip lines (client drew one ellipsised line inside a tall empty box), ignore a hidden stale right half when allocating wrap width (it shrank lines to the 130px floor), add a safety margin to the line box, and grow the tooltip frame to fit the line boxes (client sized it narrow from game-face widths, clipping the right-justified text to its tail).

# Polestar Farsi 0.1.43 (test, unpublished)

- Fix (screenshots 2026-12-20, 0.1.41/0.1.42 still broken): Persian tooltip layout no longer reads the client box. Before Show the tooltip frame width is the previous tooltip's, and a pooled line's width/height are whatever the client last gave it (logical Persian in the game face measures narrow), so lines column-broke at ~60-110px, double lines got the stale frame width minus their right half, and the never-reset height left the next line floating under a tall empty box or overlapping a one-line box. Now the wrap width comes from the shaped text alone (single lines up to 280px like the English wrap lines, double-line halves sharing 320px with a 130px floor each), tooltip lines always show their full text (no truncation branch, no narrowing retries against the stale box), and each shaped line's width/height are set to its widest visual line / visual line count and re-asserted on later passes. Original width/height/wrap are restored on ClearLines/SetOwner.

# Polestar Farsi 0.1.42

- Fix (screenshot 2026-12-20, 0.1.41 still column): Persian tooltip lines always take the computed wrap width and RIGHT justify. A line measuring under the 240px floor previously kept the pooled string stale narrow width, so it pre-wrapped into a left column while a later wider line sized the tooltip.

# Polestar Farsi 0.1.41

- Fix (screenshot 2026-12-20): a single Persian tooltip line no longer draws as a narrow tall column (map pin: "حالا که اینجایی: جمع کن Vial of Spider Venom، ۴ تای دیگر"). The wrap width was read from the tooltip frame before Show, which is the previous tooltip's width or the client minimum, so the line pre-wrapped at ~80px and the client kept the tooltip that narrow. Single lines now floor at a readable 240px and the client widens the frame as it does for the unwrapped English line; double lines still fit the real box beside their right half.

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
