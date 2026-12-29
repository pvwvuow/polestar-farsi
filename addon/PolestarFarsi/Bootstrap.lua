-- Polestar Farsi (faIR) bootstrap. Companion addon to Polestar; it does not
-- modify Polestar's files. It registers Persian as a language Polestar can
-- show, gives Arabic-script text the bundled Vazirmatn face, and reshapes
-- logical Persian text into presentation forms as it is set on font strings.
-- Display follows WoWFA's mode 3 exactly (its only mode now): the client
-- does NOT reorder, so every line is wrapped by us at the string's width
-- minus 4, then reshaped and reordered by Shape.line, right-justified,
-- word wrap on and non-space wrap off. Shape.lua is WoWFA's, with the
-- lam-alef combining-mark fix and its own global name.
-- 0.1.0 shipped shape_only as the default and the text came out reversed
-- in game (2026-12-18); shape_only stays only as the legacy /pfa shape.
--
-- Load order, and why the "repair" below exists:
--   Polestar_Language (Polestar's OptionalDeps) hands PolestarLanguageEarly
--   over before Polestar loads, so with Early = "faIR" Polestar's Names and
--   GuideTexts start in faIR and Core/Locale.lua loads Polestar_faIR while
--   Polestar's files run: Interface/Texts/Names fill L, register the guide
--   texts and add the name chunks. But upstream Locale.lua does not know
--   faIR: at Polestar's ADDON_LOADED its Language.Get() reads "faIR" as
--   unknown, answers "game", clears Early, empties L and switches Names and
--   GuideTexts back to the client's language. This addon depends on
--   Polestar, so it loads after that. The data pack therefore also stashes
--   what it applied in _G.PolestarFarsiData (only while this addon has not
--   loaded yet), and the bootstrap re-applies the stash after patching
--   Language.Get/Set/CHOICES to accept faIR. If a future Polestar knows
--   faIR itself, no wipe happens, L is still filled, and the repair is a
--   no-op. The stash is dropped once used.
--
-- Taint rules kept here: hooksecurefunc post-hooks for client methods,
-- every client call that can meet a secret or forbidden object goes
-- through pcall, and a shown tooltip is re-Shown only after we changed
-- its lines and it still has an owner (resize, never resurrection).
--
-- SCOPE: font-string shaping is content-scoped -- logical Persian can
-- only come from this pack (WoWFA writes presentation forms, the game
-- writes English), so it is shaped wherever Polestar put it, including
-- Blizzard-parent surfaces; presentation-form text is hands-off.
-- Player text is never touched: chat frames/bubbles, combat log,
-- scrolling message frames and edit-box input. Chat exceptions are
-- Polestar's own output only: ns.Print/ns.Notice shaped at the source,
-- and the direct DEFAULT_CHAT_FRAME/UIErrorsFrame AddMessage calls
-- upstream makes bypassing ns.Print, recognised by their exact line
-- shapes/templates -- player and other-addon Persian chat passes
-- byte-identical. Standalone (no WoWFA), the chat/UIErrors face becomes
-- WoWFA's merged chat font (game-width Latin + Vazirmatn Persian) only
-- once a Persian Polestar line really shows there, so English chat
-- keeps the game's own look (WoWFA's fix, ported 0.1.19); content is
-- untouched and the original face returns on opt-out/mode off.
-- Pooled surfaces (tooltip lines, button labels, rows) get font,
-- justify and layout restored when reused for non-Persian text, and
-- tooltip lines are restored on ClearLines/SetOwner.

local ADDON = ...

local VERSION = "0.1.59"
local LOCALE = "faIR"
local PACK = "Polestar_faIR"
local FONT = "Interface\\AddOns\\PolestarFarsi\\Fonts\\Vazirmatn.ttf"
-- WoWFA's merged chat face (Latin narrowed to the game chat width +
-- Vazirmatn Persian): English chat keeps the game look. See below.
local CHAT_FONT = "Interface\\AddOns\\PolestarFarsi\\Fonts\\WoWFAChat.ttf"

-- Shape.lua loads before this file and publishes WoWFA_Shape. Capture the
-- table now: if WoWFA itself is also installed it may overwrite the global
-- later, and this addon must keep shaping with its own copy.
local Shape = PolestarFarsi_Shape or WoWFA_Shape

local mode = "manual" -- "manual" (WoWFA mode 3) | "shape" (legacy shape_only) | "off"
local hookInstalled = false
local swept = 0
local sweepPending = false

local type, pairs, ipairs, tostring = type, pairs, ipairs, tostring
local find, sub, byte = string.find, string.sub, string.byte

local function isSecret(v)
	return v ~= nil and issecretvalue ~= nil and issecretvalue(v) and true or false
end

-- Our own chat lines (/pfa, first install, boot errors) are Persian and
-- shaped like Polestar's chat output; printShaper is wired below once
-- shapeChatText exists (early boot errors before that print unshaped).
local printShaper
local function printLine(...)
	local parts = {}
	for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
	local text = table.concat(parts, " ")
	if printShaper then
		local ok, shaped = pcall(printShaper, text)
		if ok and type(shaped) == "string" then text = shaped end
	end
	print("|cff4fd1c5Polestar Farsi|r: " .. text)
end

---------------------------------------------------------------------------
-- Arabic-script detection
-- Logical Persian/Arabic letters U+0600-U+06FF have UTF-8 lead bytes
-- D8-DB. Presentation forms U+FB50-U+FEFF lead with EF and a second byte
-- AD-BB. Already-shaped text (ours on re-entry, or WoWFA's) is recognised
-- by the presentation forms and never shaped again: Shape.line in
-- particular is not idempotent, it would reverse the line back.
---------------------------------------------------------------------------

local LOGICAL = "[\216-\219][\128-\191]"
local PRESENTATION = "\239[\173-\187]"
local ANY_HIGH = "[\216-\219\239]"

-- Logical LETTERS only. Shape.lua converts letters to presentation forms
-- but leaves Arabic punctuation (، ؛ ؟), Persian digits and vowel marks
-- unchanged, so a correctly shaped line still contains U+0600-block
-- codepoints. Counting those as "logical" made every guard re-shape
-- punctuated visual text, and queueRecheck flipped it every frame
-- (0.1.9 in game: half the guide reversed, parity by screenshot).
local function hasLogical(text)
	if type(text) ~= "string" or not find(text, LOGICAL) then return false end
	local i, n = 1, #text
	while i <= n do
		local b = byte(text, i)
		if b >= 216 and b <= 219 then
			local cp = (b - 0xC0) * 64 + (byte(text, i + 1) or 0x80) - 0x80
			-- Letters only: U+0670 superscript alef and the other
			-- combining marks (0610-061A, 064B-065F, 06D6-06ED) stay
			-- in shaped text and must not count as logical, or a
			-- shaped line containing them re-shapes and flips.
			if (cp >= 0x621 and cp <= 0x64A and cp ~= 0x640)
				or (cp >= 0x66E and cp <= 0x66F)
				or (cp >= 0x671 and cp <= 0x6D3)
				or cp == 0x6D5 or (cp >= 0x6E5 and cp <= 0x6E6)
				or (cp >= 0x6EE and cp <= 0x6EF)
				or (cp >= 0x6FA and cp <= 0x6FC) or cp == 0x6FF then
				return true
			end
			i = i + 2
		elseif b >= 128 then
			i = i + 1
			while i <= n do local c = byte(text, i); if c >= 128 and c <= 191 then i = i + 1 else break end end
		else i = i + 1 end
	end
	return false
end

local function hasPresentation(text)
	return type(text) == "string" and find(text, PRESENTATION) ~= nil
end

local function hasArabicScript(text)
	return hasLogical(text) or hasPresentation(text)
end

-- Characters the client draws as a diamond (.notdef) in Vazirmatn even
-- though the face carries them: the combining hamza U+0654 (ezafe after
-- heh) and friends. WoWFA's own data writes that ezafe with yeh, so do
-- the same before shaping; ZWNJ is dropped by Shape.reshape. Arrows and
-- ticks have no glyph in the bundled face at all.
local function normalizeText(text)
	if type(text) ~= "string" or not find(text, "[\194\216-\219\226-\244]") then return text end
	text = text:gsub("\217\135\217\148", "\217\135\226\128\140\219\140")
	text = text:gsub("\217\148", "")
	text = text:gsub("\217\128", "")
	text = text:gsub("\226\134\146", ">")
	text = text:gsub("\226\156\147", "")
	-- Symbols Vazirmatn has no glyph for (squares in game): ASCII stand-ins.
	-- \226 lead byte covers arrows/stars/shapes/checks upstream adds.
	if find(text, "\226", 1, true) then
		text = text:gsub("\226\156\149", "x"):gsub("\226\156\150", "x")
			:gsub("\226\156\151", "x"):gsub("\226\156\148", "")
			:gsub("\226\134\144", "<"):gsub("\226\134\145", "^")
			:gsub("\226\134\147", "v"):gsub("\226\134\187", "")
			:gsub("\226\152\133", "*"):gsub("\226\151\134", "-")
			:gsub("\226\151\143", "-"):gsub("\226\150\178", "^")
			:gsub("\226\150\188", "v"):gsub("\226\151\128", "<")
			:gsub("\226\150\182", ">"):gsub("\226\154\160", "!")
	end
	-- Any remaining symbol-block/emoji/PUA char has no Vazirmatn glyph.
	text = text:gsub("\226[\134-\135][\128-\191]", "")
		:gsub("\226[\140-\143][\128-\191]", "")
		:gsub("\226[\148-\159][\128-\191]", "")
		:gsub("\226[\173-\175][\128-\191]", "")
		:gsub("\238[\128-\191][\128-\191]", "")
		:gsub("\240[\144-\191][\128-\191][\128-\191]", "")
	-- Heh-with-yeh isolated form U+FBA4 has no glyph: write heh+yeh.
	text = text:gsub("\219\128", "\217\135\226\128\140\219\140")
	-- Bidi controls / ZWJ / soft hyphen draw as boxes and break joining.
	text = text:gsub("\226\128[\142\143\170-\174]", "")
		:gsub("\226\129[\166-\169]", ""):gsub("\194\173", "")
	return text
end

-- Base direction of a line: its first strong character (Unicode bidi
-- P2/P3), NOT a letter count. "برو به Algaz Station" is a Persian
-- sentence whose English destination has more letters; counting made it
-- LTR-base, parked the Persian run left of the name, and it read
-- reversed ("ه ب ورب Algaz Station", arrow label, 2026-12-19). First
-- strong Arabic/presentation letter -> RTL base; first strong Latin ->
-- LTR base (an English sentence holding a Persian name stays LTR).
-- Digits, punctuation, colour codes and texture/atlas escapes are
-- neutral and skipped; a link's inner text is content and counts.
local function rtlBase(text)
	if type(text) ~= "string" then return false end
	if find(text, "|", 1, true) then
		text = text:gsub("||", "\1"):gsub("|c%x%x%x%x%x%x%x%x", "")
			:gsub("|[TA][^|]*|[ta]", ""):gsub("|H[^|]*|h", ""):gsub("|r", "")
	end
	-- Code tokens ({rt1}, {quests}, {npc:123}) are not prose: their Latin
	-- must not decide the base direction.
	text = text:gsub("{%a[%w_]*:?%d*}", " ")
	-- A Persian sentence frame around English names is RTL even when a
	-- name comes first: "Dire Condor را برای Tough Condor Meat بکش"
	-- (navigator label, 2026-12-19) read in logical order left-to-right
	-- under first-strong alone. Three Persian words, or two separate
	-- Persian runs interleaved with names, mark the frame; an English
	-- sentence holding one Persian name ("Talk to فروشنده in
	-- Ironforge", "Loch Modan \194\183 لول‌ها 18-22") stays LTR.
	do
		local faWords, faRuns, inFa, faFrame = 0, 0, false, false
		-- Persian function words mark a sentence frame, never a name:
		-- "Dire Condor را بکش" is RTL with only two Persian words.
		-- (به/از/در/با alone do not count: an English label can end in a
		-- Persian prepositional phrase, "Kill 10 Kobold Vermin در وستفال".)
		local FRAME = { ["را"] = true, ["برای"] = true, ["که"] = true,
			["است"] = true, ["شد"] = true, ["می‌شود"] = true }
		for word in text:gmatch("%S+") do
			if hasLogical(word) or hasPresentation(word) then
				faWords = faWords + 1
				if FRAME[word:gsub("[%p\194\171\194\187]", "")] then
					faFrame = true
				end
				if not inFa then faRuns = faRuns + 1 end
				inFa = true
			else
				inFa = false
			end
		end
		if faWords >= 3 or (faWords >= 2 and (faRuns >= 2 or faFrame)) then
			return true
		end
	end
	local i, n = 1, #text
	while i <= n do
		local b = byte(text, i)
		if b >= 216 and b <= 219 then
			return true
		elseif b == 239 and (byte(text, i + 1) or 0) >= 173
			and (byte(text, i + 1) or 0) <= 187 then
			return true
		elseif (b >= 65 and b <= 90) or (b >= 97 and b <= 122) then
			return false
		elseif b >= 128 then
			i = i + 1
			while i <= n do
				local c = byte(text, i)
				if c >= 128 and c <= 191 then i = i + 1 else break end
			end
		else
			i = i + 1
		end
	end
	return false
end

---------------------------------------------------------------------------
-- Shaping one string, WoWFA mode 3 style. Manual mode (the default) is
-- Shape.line per line: reshape + manual bidi reorder, colour codes carried
-- through the reordering by Shape.lua itself. Texture/atlas escapes and
-- whole links are lifted out as private-use placeholders first (a link's
-- inner text is shaped on its own), so the reorder moves them as single
-- units and they are put back afterwards. A line whose first strong
-- character is Latin keeps an LTR base: runs stay in logical order and
-- only the Arabic runs are reordered inside themselves, so an English
-- sentence holding a Persian name does not flip end to end. A Persian
-- sentence naming a long English place is RTL-base however many Latin
-- letters the name has.
-- Legacy shape mode is the old segment-wise shape_only.
---------------------------------------------------------------------------

local function shapeSegment(seg)
	if not Shape or not hasLogical(seg) then return seg end
	local ok, out = pcall(Shape.shape_only, seg)
	if ok and type(out) == "string" then return out end
	return seg
end

local function shapeLineSegments(line)
	if not find(line, "|", 1, true) then return shapeSegment(line) end
	local parts, i, n = {}, 1, #line
	local plainStart = 1
	local function flushPlain(upto)
		if upto >= plainStart then
			parts[#parts + 1] = shapeSegment(sub(line, plainStart, upto))
		end
	end
	while i <= n do
		if sub(line, i, i) == "|" then
			local esc, escEnd
			local c = sub(line, i + 1, i + 1)
			if c == "|" then
				esc, escEnd = "||", i + 1
			elseif c == "c" and find(sub(line, i + 2, i + 9), "^%x%x%x%x%x%x%x%x$") then
				esc, escEnd = sub(line, i, i + 9), i + 9
			elseif c == "r" or c == "h" then
				esc, escEnd = sub(line, i, i + 1), i + 1
			elseif c == "T" or c == "A" or c == "H" then
				local close = find(line, "|" .. c:lower(), i + 2, true)
				if close then esc, escEnd = sub(line, i, close + 1), close + 1 end
			end
			if esc then
				flushPlain(i - 1)
				parts[#parts + 1] = esc
				i = escEnd + 1
				plainStart = i
			else
				i = i + 1 -- a lone pipe is plain text
			end
		else
			i = i + 1
		end
	end
	flushPlain(n)
	return table.concat(parts)
end

local function encodeCp(cp)
	if cp < 0x80 then return string.char(cp) end
	if cp < 0x800 then
		return string.char(0xC0 + math.floor(cp / 64), 0x80 + cp % 64)
	end
	return string.char(0xE0 + math.floor(cp / 4096),
		0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64)
end

local manualLine -- forward: link inner text goes through it too

-- Placeholder codepoints are allocated per line, skipping any already in
-- the text (and U+E100, the pipe placeholder): a fixed E000+index scheme
-- collided with PUA characters in the source, with the pipe placeholder
-- past 256 atoms and with the presentation-run placeholders past 512,
-- restoring the wrong atom into the line.
local function placeholderAllocator(text, base)
	local nextCp = base or 0xE000
	return function()
		while nextCp <= 0xEFFF do
			local cp = nextCp
			nextCp = nextCp + 1
			if cp ~= 0xE100 and not find(text, encodeCp(cp), 1, true) then
				return cp
			end
		end
		return nil
	end
end

-- atoms: { map = cp -> atom text, display = cp -> measurable stand-in,
-- count = n }. Display is what the atom renders as (a link's inner text,
-- an icon's width in spaces, "" for a colour code) so layout measuring a
-- placeholder line measures the real rendered width, not one PUA glyph.
local function extractAtoms(line, placeholderColors)
	local atoms, parts = { map = {}, display = {}, count = 0 }, {}
	local alloc = placeholderAllocator(line)
	local hasColor = find(line, "|c%x%x%x%x%x%x%x%x") ~= nil
	local i, n, plainStart = 1, #line, 1
	while i <= n do
		-- Code tokens are single atoms wherever they sit: raid markers
		-- ({rt1}..{rt8}, {star}...), message placeholders ({quests},
		-- {progress}) and any unresolved guide token ({npc:123}). Left
		-- as plain text the bidi reorder flips their braces and they
		-- read as scrambled code inside a Persian line.
		local token = sub(line, i, i) == "{"
			and sub(line, i):match("^{%a[%w_]*:?%d*}") or nil
		if token then
			local cp = alloc()
			if cp then
				if i > plainStart then parts[#parts + 1] = sub(line, plainStart, i - 1) end
				atoms.map[cp] = token
				atoms.display[cp] = token
				atoms.count = atoms.count + 1
				parts[#parts + 1] = encodeCp(cp)
				i = i + #token
				plainStart = i
			else
				i = i + 1
			end
		elseif sub(line, i, i) == "|" then
			local c = sub(line, i + 1, i + 1)
			local atom, atomEnd, display
			if c == "T" or c == "A" then
				local close = find(line, "|" .. c:lower(), i + 2, true)
				if close then
					atom, atomEnd = sub(line, i, close + 1), close + 1
					local w = tonumber(atom:match(":(%d+)[:|]"))
					display = string.rep(" ", math.max(1, math.floor((w or 14) / 6)))
				end
			elseif c == "H" then
				local close1 = find(line, "|h", i + 2, true)
				local close2 = close1 and find(line, "|h", close1 + 2, true)
				if close2 then
					local inner = sub(line, close1 + 2, close2 - 1)
					display = inner
					if hasLogical(inner) and not hasPresentation(inner) then
						inner = manualLine(inner)
					end
					atom = sub(line, i, close1 + 1) .. inner .. "|h"
					atomEnd = close2 + 1
				end
			elseif c == "c"
				and find(sub(line, i + 2, i + 9), "^%x%x%x%x%x%x%x%x$")
				and (placeholderColors or (sub(line, i + 10, i + 10) == "|"
					and find("HTA", sub(line, i + 11, i + 11), 1, true))) then
				-- A colour glued to a link/icon merges into that atom
				-- even when plain colours stay inline for Shape.line:
				-- inline, the colour would span the link placeholder
				-- AND the Persian after it (the |r is a placeholder),
				-- painting the verb/description instead of the name.
				atom, atomEnd, display = sub(line, i, i + 9), i + 9, ""
			elseif c == "r" and (placeholderColors or not hasColor) then
				atom, atomEnd, display = "|r", i + 1, ""
			end
			-- A colour code glued to a link/icon, and a |r glued after
			-- one, are part of the same atom: as separate placeholders
			-- the reorder can separate them from what they colour.
			if atom and (placeholderColors or c == "c" or c == "H"
				or c == "T" or c == "A") then
				if c == "c" and sub(line, atomEnd + 1, atomEnd + 1) == "|" then
					local c2 = sub(line, atomEnd + 2, atomEnd + 2)
					if c2 == "H" then
						local close1 = find(line, "|h", atomEnd + 3, true)
						local close2 = close1 and find(line, "|h", close1 + 2, true)
						if close2 then
							local inner = sub(line, close1 + 2, close2 - 1)
							display = inner
							if hasLogical(inner) and not hasPresentation(inner) then
								inner = manualLine(inner)
							end
							atom = atom .. sub(line, atomEnd + 1, close1 + 1)
								.. inner .. "|h"
							atomEnd = close2 + 1
						end
					elseif c2 == "T" or c2 == "A" then
						local close = find(line, "|" .. c2:lower(), atomEnd + 3, true)
						if close then
							local icon = sub(line, atomEnd + 1, close + 1)
							local w = tonumber(icon:match(":(%d+)[:|]"))
							display = string.rep(" ",
								math.max(1, math.floor((w or 14) / 6)))
							atom, atomEnd = atom .. icon, close + 1
						end
					end
				end
				if (c == "H" or c == "T" or c == "A" or c == "c")
					and sub(line, atomEnd + 1, atomEnd + 2) == "|r" then
					atom, atomEnd = atom .. "|r", atomEnd + 2
				end
			end
			local cp = atom and alloc() or nil
			if atom and cp then
				if i > plainStart then parts[#parts + 1] = sub(line, plainStart, i - 1) end
				atoms.map[cp] = atom
				atoms.display[cp] = display or atom
				atoms.count = atoms.count + 1
				parts[#parts + 1] = encodeCp(cp)
				i = atomEnd + 1
				plainStart = i
			else
				i = i + 1
			end
		else
			i = i + 1
		end
	end
	if plainStart <= n then parts[#parts + 1] = sub(line, plainStart, n) end
	return table.concat(parts), atoms
end

local function cpOf(m)
	return (byte(m, 1) - 0xE0) * 4096 + (byte(m, 2) - 0x80) * 64
		+ (byte(m, 3) - 0x80)
end

local function restoreAtoms(text, atoms)
	if not atoms or atoms.count == 0 then return text end
	return (text:gsub("[\238][\128-\191][\128-\191]", function(m)
		return atoms.map[cpOf(m)] or m
	end))
end

-- The measurable form of a placeholder line: atoms expanded to what they
-- render as. Used only for width measuring, never displayed.
local function displayAtoms(text, atoms)
	if not atoms or atoms.count == 0 then return text end
	return (text:gsub("[\238][\128-\191][\128-\191]", function(m)
		local d = atoms.display[cpOf(m)]
		return d ~= nil and d or m
	end))
end

-- LTR-base line: Arabic runs reordered inside themselves, run order kept.
local function ltrBaseLine(line)
	local withAtoms, atoms = extractAtoms(line, true)
	local cps, starts = {}, {}
	local i, n = 1, #withAtoms
	while i <= n do
		local b = byte(withAtoms, i)
		local cp, step
		if b < 0x80 then cp, step = b, 1
		elseif b < 0xE0 then
			cp, step = (b - 0xC0) * 64 + (byte(withAtoms, i + 1) or 0x80) - 0x80, 2
		elseif b < 0xF0 then
			cp = (b - 0xE0) * 4096 + ((byte(withAtoms, i + 1) or 0x80) - 0x80) * 64
				+ (byte(withAtoms, i + 2) or 0x80) - 0x80
			step = 3
		else
			cp, step = 0x10000, 4
		end
		cps[#cps + 1] = cp
		starts[#starts + 1] = i
		i = i + step
	end
	starts[#starts + 1] = n + 1
	local kinds = {}
	for idx, cp in ipairs(cps) do
		if cp == 0x66A and idx > 1 and ((cps[idx - 1] >= 0x30 and cps[idx - 1] <= 0x39)
			or (cps[idx - 1] >= 0x6F0 and cps[idx - 1] <= 0x6F9)
			or (cps[idx - 1] >= 0x660 and cps[idx - 1] <= 0x669)) then
			-- Persian percent sign glued to its number even in an
			-- LTR-base line ("All Stats 8٪ افزایش"): as an Arabic
			-- run it detached and landed after the Persian word.
			kinds[idx] = "L"
		elseif (cp >= 0x600 and cp <= 0x6FF) or (cp >= 0xFB50 and cp <= 0xFDFF)
			or (cp >= 0xFE70 and cp <= 0xFEFF) or cp == 0x200C then
			kinds[idx] = "R"
		elseif (cp >= 0x41 and cp <= 0x5A) or (cp >= 0x61 and cp <= 0x7A)
			or (cp >= 0x30 and cp <= 0x39) then
			kinds[idx] = "L"
		else
			kinds[idx] = "N"
		end
	end
	-- Neutrals between two Arabic runs belong to the Arabic run (spaces and
	-- punctuation inside a Persian phrase); every other neutral is LTR.
	local idx = 1
	while idx <= #kinds do
		if kinds[idx] == "N" then
			local j = idx
			while j <= #kinds and kinds[j] == "N" do j = j + 1 end
			local left = idx > 1 and kinds[idx - 1] or "L"
			local right = j <= #kinds and kinds[j] or "L"
			local k = (left == "R" and right == "R") and "R" or "L"
			for x = idx, j - 1 do kinds[x] = k end
			idx = j
		else
			idx = idx + 1
		end
	end
	local parts, runStart = {}, 1
	for x = 2, #kinds + 1 do
		if x > #kinds or kinds[x] ~= kinds[runStart] then
			local run = sub(withAtoms, starts[runStart], starts[x] - 1)
			if kinds[runStart] == "R" and Shape then
				local ok, out = pcall(Shape.line, run)
				parts[#parts + 1] = (ok and type(out) == "string") and out or shapeSegment(run)
			else
				parts[#parts + 1] = shapeLineSegments(run)
			end
			runStart = x
		end
	end
	return restoreAtoms(table.concat(parts), atoms)
end

-- Pure colour/|r placeholders back to real codes. In the wrap/
-- truncate/chat paths colours are placeholder atoms so wrapping cannot
-- split them, but a zero-width placeholder is a neutral to the bidi
-- reorder: "|cff..Item|r را بخر" emitted the colour code AFTER the
-- item, so the following verb/description took the colour and the
-- name stayed plain (in game 2026-12-19). Real codes are carried
-- per-character by Shape.line and land on exactly their span.
local function expandColorAtoms(text, atoms)
	if not atoms or atoms.count == 0 then return text end
	return (text:gsub("[\238][\128-\191][\128-\191]", function(m)
		local atom = atoms.map[cpOf(m)]
		if atom and (atom == "|r" or atom:match("^|c%x%x%x%x%x%x%x%x$")) then
			return atom
		end
		return m
	end))
end

manualLine = function(line, atomsForBase)
	-- Already-shaped text (WoWFA's) is never re-shaped: Shape.line is
	-- not idempotent and would reverse it back.
	if hasPresentation(line) and not hasLogical(line) then return line end
	local baseText = atomsForBase and displayAtoms(line, atomsForBase) or line
	if atomsForBase then line = expandColorAtoms(line, atomsForBase) end
	-- An en/em dash between digits is a range: Shape.line's glue table only
	-- knows the hyphen, and 12-17 must stay 12-17 inside the RTL line.
	line = line:gsub("(%d)\226\128[\147\148](%d)", "%1-%2")
		:gsub("(%d)\226\136\146(%d)", "%1-%2")
		:gsub("(\219[\176-\185])\226\128[\147\148](\219[\176-\185])", "%1-%2")
	-- Mixed line (a name WoWFA already shaped inside Polestar's logical
	-- text): park each presentation-form run as one atom, shape the rest
	-- around it, put it back byte-identical. Never re-shape shaped text.
	local presAtoms
	if hasPresentation(line) and hasLogical(line) then
		presAtoms = { map = {}, display = {}, count = 0 }
		local alloc = placeholderAllocator(line, 0xE200)
		line = line:gsub("(\239[\173-\187][\128-\191][ \239\173-\187\128-\191]*)",
			function(run)
				local cp = alloc()
				if not cp then return run end
				presAtoms.map[cp] = run
				presAtoms.display[cp] = run
				presAtoms.count = presAtoms.count + 1
				return encodeCp(cp)
			end)
		if presAtoms.count == 0 then presAtoms = nil end
	end
	local out
	if not Shape then
		out = line
	elseif not rtlBase(baseText) then
		out = ltrBaseLine(line)
	else
		local withAtoms, atoms = extractAtoms(line, false)
		local ok, shaped = pcall(Shape.line, withAtoms)
		out = (ok and type(shaped) == "string") and restoreAtoms(shaped, atoms)
			or shapeLineSegments(line)
	end
	if presAtoms then out = restoreAtoms(out, presAtoms) end
	-- A truncation cut inside a colour span leaves it open; close it
	-- so the colour cannot bleed into whatever follows the string.
	local lastColor = out:match("^.*()|c%x%x%x%x%x%x%x%x")
	local lastReset = out:match("^.*()|r")
	if lastColor and (not lastReset or lastColor > lastReset) then
		out = out .. "|r"
	end
	return out
end

local function shapeLine(line)
	if mode == "manual" then return manualLine(line) end
	return shapeLineSegments(line)
end

-- Returns paragraphs, pipePlaceholder. The placeholder is a PUA
-- codepoint absent from the text, so source PUA characters survive.
local function paragraphsOf(text)
	-- || is a literal pipe and |n a newline in WoW text; park the pipe so
	-- the |n pass cannot eat half of it.
	local pipe = encodeCp(0xE100)
	if find(text, pipe, 1, true) then
		local alloc = placeholderAllocator(text, 0xE101)
		local cp = alloc()
		pipe = cp and encodeCp(cp) or pipe
	end
	text = text:gsub("||", pipe):gsub("|n", "\n")
	local paras, start = {}, 1
	while true do
		local nl = find(text, "\n", start, true)
		if not nl then
			paras[#paras + 1] = sub(text, start)
			break
		end
		paras[#paras + 1] = sub(text, start, nl - 1)
		start = nl + 1
	end
	return paras, pipe
end

local function shapeText(text)
	if mode == "off" or not Shape or type(text) ~= "string" then return text end
	if not hasLogical(text) then return text end
	local paras, pipe = paragraphsOf(text)
	local out = {}
	for _, para in ipairs(paras) do
		if para == "" then
			out[#out + 1] = mode == "manual" and " " or ""
		else
			out[#out + 1] = shapeLine(para)
		end
	end
	return (table.concat(out, "\n"):gsub(pipe, "||"))
end

---------------------------------------------------------------------------
-- Pre-wrapping, WoWFA T.Wrap/T.Lines style. A manually reordered line the
-- client wraps itself scrambles, so a Persian-dominant paragraph wider
-- than its font string is wrapped here first: logical words measured on
-- the target string itself (shape_only candidate, cached), greedy lines
-- at width - 4, colour spans carried over line breaks, then Shape.line
-- per wrapped line. Only where the string already word-wraps: Polestar
-- owns its layout, single-line labels stay single-line.
---------------------------------------------------------------------------

local measureCache, measureCacheN = {}, 0
local busyGuard -- set below; measure string must not re-enter the hook
local measureFs
local visualCache, visualCacheN = {}, 0

local function fontKeyOf(fs)
	local path, size, flags = nil, 12, ""
	if fs.GetFont then
		local ok, p, sz, fl = pcall(fs.GetFont, fs)
		if ok and not isSecret(p) then
			path = type(p) == "string" and p or nil
			if type(sz) == "number" and not isSecret(sz) and sz > 0 then size = sz end
			flags = type(fl) == "string" and fl or ""
		end
	end
	local scale = 1
	if fs.GetEffectiveScale then
		local ok, sc = pcall(fs.GetEffectiveScale, fs)
		if ok and type(sc) == "number" and not isSecret(sc) and sc > 0 then scale = sc end
	end
	local spacing = 0
	if fs.GetSpacing then local sok, sp = pcall(fs.GetSpacing, fs); if sok and type(sp) == "number" then spacing = sp end end
	local shadow = ""
	if fs.GetShadowOffset then
		local sok, sx, sy = pcall(fs.GetShadowOffset, fs)
		if sok and type(sx) == "number" and type(sy) == "number" then
			shadow = sx .. "," .. sy
		end
	end
	return table.concat({ tostring(path), size, flags, math.floor(scale * 100), spacing, shadow }, "|"), size
end

local function measureWidth(fs, candidate, fkey, size, alreadyVisual, atoms)
	if atoms then candidate = displayAtoms(candidate, atoms) end
	local shaped = alreadyVisual and candidate
		or (mode == "manual" and manualLine(candidate) or shapeLineSegments(candidate))
	local key = fkey .. "\0" .. shaped
	local hit = measureCache[key]
	if hit then return hit end
	local w
	local ok, got = pcall(function()
		-- Measure on a dedicated hidden string, never the live one:
		-- SetText on the target churned autosize/layout mid-measure.
		if not measureFs and CreateFrame then
			local host = CreateFrame("Frame")
			if host and host.Hide then host:Hide() end
			measureFs = host and host.CreateFontString and host:CreateFontString()
		end
		local m = measureFs or fs
		if m ~= fs and fs.GetFont and m.SetFont then
			local path, sz, flags = fs:GetFont()
			if type(path) == "string" then m:SetFont(path, sz or size, flags or "") end
			if fs.GetSpacing and m.SetSpacing then
				local sp = fs:GetSpacing()
				if type(sp) == "number" then m:SetSpacing(sp) end
			end
			-- Shadow ink extends past advance width; measure with it.
			if fs.GetShadowOffset and m.SetShadowOffset then
				local sx, sy = fs:GetShadowOffset()
				if type(sx) == "number" and type(sy) == "number" then
					m:SetShadowOffset(sx, sy)
				end
			end
		end
		if busyGuard then busyGuard[m] = true end
		-- Clear the guard even when SetText errors: a leaked guard
		-- left the measure string (or, with no dedicated string,
		-- the live target) permanently busy and unshapeable.
		local sok, serr = pcall(m.SetText, m, shaped)
		if busyGuard then busyGuard[m] = nil end
		if not sok then error(serr) end
		return m:GetUnboundedStringWidth()
	end)
	if ok and type(got) == "number" and not isSecret(got) and got > 0 then
		w = got
	else
		local plain = shaped:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
			:gsub("|H[^|]*|h", ""):gsub("|h", ""):gsub("|[TA][^|]*|[ta]", "  ")
		local _, chars = plain:gsub("[^\128-\191]", "")
		return chars * size * 0.6 -- estimate: never cached, err wide
	end
	if measureCacheN >= 4000 then measureCache, measureCacheN = {}, 0 end
	measureCache[key] = w
	measureCacheN = measureCacheN + 1
	return w
end

-- UTF-8 characters with combining marks kept on their base, so a
-- character split never strands a mark at the next line's start.
local function charClusters(text)
	local chars = {}
	for ch in text:gmatch("[\0-\127\194-\244][\128-\191]*") do
		local b1, b2 = byte(ch, 1), byte(ch, 2) or 0
		local cp = b1 < 0x80 and b1
			or (b1 - 0xC0) * 64 + b2 - 0x80
		if #chars > 0 and ((cp >= 0x610 and cp <= 0x61A)
			or (cp >= 0x64B and cp <= 0x65F) or cp == 0x670
			or (cp >= 0x6D6 and cp <= 0x6ED)) then
			chars[#chars] = chars[#chars] .. ch
		else
			chars[#chars + 1] = ch
		end
	end
	return chars
end

local function wrapParagraph(fs, para, wrapWidth, fkey, size, atoms)
	local words = {}
	for w in para:gmatch("%S+") do words[#words + 1] = w end
	if #words == 0 then return { para } end
	local lines, i, n = {}, 1, #words
	while i <= n do
		if measureWidth(fs, words[i], fkey, size, false, atoms) > wrapWidth then
			-- One word wider than the box (long name/URL): split it by
			-- character, or it spills outside the frame unwrapped.
			-- Link/icon/colour atoms are single placeholder characters
			-- here, so a split can move an atom whole to the next line
			-- but never cut inside it.
			local rest = words[i]
			while rest ~= "" and measureWidth(fs, rest, fkey, size, false, atoms) > wrapWidth do
				local chars = charClusters(rest)
				if #chars <= 1 then break end
				local lo, hi, best = 1, #chars - 1, 1
				while lo <= hi do
					local mid = math.floor((lo + hi) / 2)
					if measureWidth(fs, table.concat(chars, "", 1, mid), fkey, size, false, atoms) <= wrapWidth then
						best, lo = mid, mid + 1
					else
						hi = mid - 1
					end
				end
				lines[#lines + 1] = table.concat(chars, "", 1, best)
				rest = table.concat(chars, "", best + 1)
			end
			if rest ~= "" then lines[#lines + 1] = rest end
			i = i + 1
		else
			local good, bad, j, step = i, nil, i, 1
			while j < n do
				local nxt = math.min(j + step, n)
				if measureWidth(fs, table.concat(words, " ", i, nxt), fkey, size, false, atoms) <= wrapWidth then
					good, j, step = nxt, nxt, step * 2
				else
					bad = nxt
					break
				end
			end
			while bad and good + 1 < bad do
				local mid = math.floor((good + bad) / 2)
				if measureWidth(fs, table.concat(words, " ", i, mid), fkey, size, false, atoms) <= wrapWidth then
					good = mid
				else
					bad = mid
				end
			end
			lines[#lines + 1] = table.concat(words, " ", i, good)
			i = good + 1
		end
	end
	return lines
end

-- Truncate one logical line (atoms already placeholdered) to fitWidth
-- with an ellipsis. Returns the truncated line, or nil when it fits.
local ELLIPSIS = " \226\128\166"
local function truncateLine(fs, para, fitWidth, fkey, size, atoms)
	if measureWidth(fs, para, fkey, size, false, atoms) <= fitWidth then
		return nil
	end
	local words = {}
	for w in para:gmatch("%S+") do words[#words + 1] = w end
	if #words == 0 then return ELLIPSIS:sub(2) end
	local lo, hi, best = 1, #words, 0
	while lo <= hi do
		local mid = math.floor((lo + hi) / 2)
		if measureWidth(fs, table.concat(words, " ", 1, mid) .. ELLIPSIS, fkey, size, false, atoms) <= fitWidth then
			best, lo = mid, mid + 1
		else
			hi = mid - 1
		end
	end
	if best > 0 then
		return table.concat(words, " ", 1, best) .. ELLIPSIS
	end
	-- First word alone wider than the box: character-truncate it. An
	-- atom placeholder is one cluster and is kept whole or dropped
	-- whole, never cut.
	local chars = charClusters(words[1])
	local lo2, hi2, keep = 0, #chars, 0
	while lo2 <= hi2 do
		local mid = math.floor((lo2 + hi2) / 2)
		local cand = (mid > 0 and table.concat(chars, "", 1, mid) or "") .. ELLIPSIS
		if measureWidth(fs, cand, fkey, size, false, atoms) <= fitWidth then
			keep, lo2 = mid, mid + 1
		else
			hi2 = mid - 1
		end
	end
	if keep == 0 then return ELLIPSIS:sub(2) end
	return table.concat(chars, "", 1, keep) .. ELLIPSIS
end

-- Colour atoms are placeholders in wrapped lines: carry the active
-- colour placeholder over each line break so later lines keep it.
local function carryColorAtoms(lines, atoms)
	if not atoms or atoms.count == 0 then return end
	local cur
	for i, ln in ipairs(lines) do
		if cur and ln ~= "" then
			ln = cur .. ln
			lines[i] = ln
		end
		for m in ln:gmatch("[\238][\128-\191][\128-\191]") do
			local atom = atoms.map[cpOf(m)]
			-- Only a PURE colour code carries; a colour merged with
			-- a link/icon atom must not repeat on later lines.
			if atom and atom:match("^|c%x%x%x%x%x%x%x%x$") then cur = m
			elseif atom == "|r" then cur = nil end
		end
	end
end


---------------------------------------------------------------------------
-- Polestar's own chat output (ns.Print / ns.Notice, e.g. the Keep notice
-- "نگه دار [Crisp Spider Meat]: مرحلهٔ بعدی راهنمایی به آن نیاز دارد.").
-- Chat is not a font string we own, so the SetText hook never saw these
-- lines and they drew logical Persian reversed (2026-12-19 screenshot).
-- Shape them at the source, in ns.Print only: other addons' chat and the
-- chat frame itself are untouched, item links stay English and intact.
-- A visual line the client wraps itself scrambles, so pre-wrap logically
-- at the chat width (minus the "Polestar: " prefix) like buildVisual.
---------------------------------------------------------------------------

local function shapeChatText(text, frame, prefix, force)
	if (mode == "off" and not force) or not Shape or type(text) ~= "string" then return text end
	if not hasLogical(text) then return text end
	text = normalizeText(text)
	frame = frame or DEFAULT_CHAT_FRAME
	prefix = prefix == nil and "Polestar: " or prefix
	local width
	if frame and frame.GetWidth then
		local ok, w = pcall(frame.GetWidth, frame)
		if ok and type(w) == "number" and not isSecret(w) and w > 160 then width = w end
	end
	if not width or (mode ~= "manual" and not force) then return shapeText(text) end
	local fkey, size = fontKeyOf(frame)
	local wrapWidth = width - (prefix ~= "" and measureWidth(frame, prefix, fkey, size) or 0) - 16
	if wrapWidth < 80 then return shapeText(text) end
	local paras, pipe = paragraphsOf(text)
	local out = {}
	for _, para in ipairs(paras) do
		if para == "" or not hasLogical(para) then
			out[#out + 1] = para == "" and " " or para
		else
			-- Links carry spaces ("[Crisp Spider Meat]"); park each whole
			-- link as one placeholder token so word wrapping cannot split
			-- it, shape around it, then put it back byte-identical.
			local withAtoms, atoms = extractAtoms(para, true)
			local lines = wrapParagraph(frame, withAtoms, wrapWidth, fkey, size, atoms)
			carryColorAtoms(lines, atoms)
			for _, ln in ipairs(lines) do
				out[#out + 1] = restoreAtoms(manualLine(ln, atoms), atoms)
			end
		end
	end
	return (table.concat(out, "\n"):gsub(pipe, "||"))
end

-- The visual text for one font string: shapeText, plus pre-wrapping where
-- the string word-wraps and a Persian paragraph is wider than it.
-- Returns visual, lineCount, prewrapped.
-- Layout works on atom-placeholdered paragraphs: links, icons and colour
-- codes are single placeholder characters, so wrapping and truncation
-- can move them whole but never split inside them (a link's inner spaces
-- used to split the link across lines / cut it in truncation), and
-- measuring expands placeholders to their rendered stand-in.
--
-- Wrap state is TRACKED from the setters, never read back
-- (screenshot pair 2026-12-19 evening, still broken in 0.1.36):
-- every wrapping row of the guide window ellipsised to ONE line in
-- Persian (goal title, sub-line, finished-quest row, XP line) while
-- English wrapped full, and the tip's expand arrow showed nothing.
-- The Forever client has no GetWordWrap/GetMaxLines/GetNonSpaceWrap
-- getters -- upstream Polestar never calls them, only the setters --
-- so reading them gave wordWrap=nil for every string, buildVisual
-- took its single-line branch and truncated logically, and no
-- reflow guard could ever see a wrap change to undo it (the tip's
-- SetWordWrap(true) after SetText changed nothing we could read).
-- 0.1.36's heal only fired on contradictory getter states that
-- never occur. Instead: hook SetWordWrap/SetMaxLines/SetNonSpaceWrap
-- (method table and per-instance, installHook/installInstanceHook)
-- and remember upstream's intent per string; that tracked state is
-- the truth buildVisual/clientRewrapped/reflow/layoutOf read. A
-- getter that does answer (boolean or 1/0) only fills a state no
-- setter was seen for. Face changes can reset the client's own
-- wrap (WoWFA's lane-b16: with wrap off the client draws only the
-- first line of a pre-wrapped block and ellipsises it), so the
-- tracked state is re-applied after every SetFont we or Theme make.
local wrapState = setmetatable({}, { __mode = "k" })
local restoringWrap = setmetatable({}, { __mode = "k" })
local reflow -- assigned below; setter hooks reflow at the new state
local function recordWrapState(fs, field, value)
	if type(fs) ~= "table" and type(fs) ~= "userdata" then return end
	local st = wrapState[fs]
	if not st then st = {}; wrapState[fs] = st end
	if field == "maxLines" then
		st.maxLines = type(value) == "number" and value or nil
	else
		st[field] = value == true or value == 1
	end
end
local function readWrapState(fs)
	local st = wrapState[fs]
	local wordWrap = st and st.wordWrap
	local maxLines = st and st.maxLines
	local nonSpaceWrap = st and st.nonSpaceWrap
	-- ROOT CAUSE of the "one word, then ..." ellipsis (0.1.54): the
	-- tracked state only knows what a setter said AFTER our hooks were
	-- installed. A string nobody called SetWordWrap on (the client's
	-- own default is wrap ON, maxLines 0) read as wordWrap == nil, and
	-- buildVisual treats "not wordWrap" as a single-line string and
	-- truncates the text with an ellipsis -- where English wraps in
	-- full. The Forever client does have getters, just not under the
	-- classic names: CanWordWrap / CanNonSpaceWrap / GetMaxLines
	-- (1.60.1 dump, SimpleFontStringAPI). Ask the client first, and
	-- when nothing answers fall back to the client's own default
	-- (wrap on) instead of "unknown means single line".
	if wordWrap == nil then
		for _, getter in ipairs({ "CanWordWrap", "GetWordWrap" }) do
			if wordWrap == nil and fs[getter] then
				local ok, ww = pcall(fs[getter], fs)
				if ok and not isSecret(ww) and (type(ww) == "boolean" or type(ww) == "number") then
					wordWrap = ww == true or ww == 1
				end
			end
		end
	end
	if maxLines == nil and fs.GetMaxLines then
		local ok, ml = pcall(fs.GetMaxLines, fs)
		if ok and type(ml) == "number" and not isSecret(ml) then maxLines = ml end
	end
	if nonSpaceWrap == nil then
		for _, getter in ipairs({ "CanNonSpaceWrap", "GetNonSpaceWrap" }) do
			if nonSpaceWrap == nil and fs[getter] then
				local ok, nw = pcall(fs[getter], fs)
				if ok and not isSecret(nw) and (type(nw) == "boolean" or type(nw) == "number") then
					nonSpaceWrap = nw == true or nw == 1
				end
			end
		end
	end
	if wordWrap == nil then wordWrap = true end
	if maxLines ~= nil and maxLines <= 0 then maxLines = nil end
	return wordWrap, maxLines, nonSpaceWrap
end
-- Re-apply the tracked state to the client (after a face change
-- reset it). Guarded so the setter hooks record but do not reflow.
local function applyWrapState(fs)
	local st = wrapState[fs]
	if not st then return end
	restoringWrap[fs] = true
	if st.wordWrap ~= nil and fs.SetWordWrap then
		pcall(fs.SetWordWrap, fs, st.wordWrap)
	end
	if st.maxLines ~= nil and fs.SetMaxLines then
		pcall(fs.SetMaxLines, fs, st.maxLines)
	end
	if st.nonSpaceWrap ~= nil and fs.SetNonSpaceWrap then
		pcall(fs.SetNonSpaceWrap, fs, st.nonSpaceWrap)
	end
	restoringWrap[fs] = nil
end
-- Setter post-hook: record upstream's intent, then reflow the
-- shaped text at the new state (tip expand: SetText while folded,
-- SetWordWrap(true) after -- the reflow is what shows the rest).
local function onWrapSetter(field)
	return function(fs, value)
		recordWrapState(fs, field, value)
		if restoringWrap[fs] then return end
		if reflow then reflow(fs) end
	end
end
-- Contradictory tracked states upstream never pairs (wordWrap=true
-- with maxLines=1, wordWrap=false with maxLines>=2) are a reset
-- half; the wrapping half wins so the row wraps like English.
local wrapMemory = setmetatable({}, { __mode = "k" })
local function healWrapState(fs, wordWrap, maxLines)
	if wordWrap and maxLines == 1 then
		local mem = wrapMemory[fs]
		local cap = mem and mem.maxLines or 0
		restoringWrap[fs] = true
		if fs.SetMaxLines then pcall(fs.SetMaxLines, fs, cap) end
		restoringWrap[fs] = nil
		recordWrapState(fs, "maxLines", cap)
		return true, cap > 0 and cap or nil
	end
	if wordWrap == false and maxLines and maxLines >= 2 then
		restoringWrap[fs] = true
		if fs.SetWordWrap then pcall(fs.SetWordWrap, fs, true) end
		restoringWrap[fs] = nil
		recordWrapState(fs, "wordWrap", true)
		return true, maxLines
	end
	if wordWrap ~= nil then
		wrapMemory[fs] = { wordWrap = wordWrap, maxLines = maxLines or 0 }
	end
	return wordWrap, maxLines
end
-- Identity of the wrap state a shaped visual was fitted under. A
-- narrowing factor earned in one state must never carry into
-- another: the folded tip's SetText(full note) runs with wrap off
-- and the client reporting truncated, so applyVisual narrows to
-- ~0.35; carrying that factor into the expanded wrapping state
-- drew the opened tip as a narrow long column at ~40% of the box
-- (screenshot 2026-12-19 23:18) instead of full width like English.
local function wrapKeyOf(fs)
	local wordWrap, maxLines, nonSpaceWrap = readWrapState(fs)
	wordWrap, maxLines = healWrapState(fs, wordWrap, maxLines)
	return table.concat({ tostring(wordWrap), tostring(maxLines),
		tostring(nonSpaceWrap) }, "|")
end
-- Preserve wrap/maxLines around a SetFont: the face change itself
-- must not reset the row's wrapping (see above).
local function setFontPreservingWrap(fs, path, size, flags)
	pcall(fs.SetFont, fs, path, size, flags)
	applyWrapState(fs)
end
-- widthOverride: a tooltip line's wrap width, chosen by us (see the
-- tooltip section). The client owns a tooltip line's box and its
-- GetWidth before Show is the stale width of whatever the pooled line
-- showed last (or the width the client gave the logical text in the
-- game face, where Persian has no glyphs and measures narrow), so
-- wrapping at GetWidth column-broke lines at ~60-110px while the
-- frame later widened around them (screenshots 2026-12-20). A tooltip
-- line also always shows its full text: AddLine's wrap flag only
-- chooses wrap-vs-widen in English, it never truncates, so the
-- single-line/maxLines truncation branches must not run for it.
local function buildVisual(fs, text, factor, widthOverride)
	if mode ~= "manual" or not fs then
		local visual = shapeText(text)
		local _, breaks = visual:gsub("\n", "")
		return visual, breaks + 1, false
	end
	local width = widthOverride
	if not width and fs.GetWidth then
		local ok, w = pcall(fs.GetWidth, fs)
		if ok and type(w) == "number" and not isSecret(w) then width = w end
	end
	local wordWrap, maxLines, nonSpaceWrap = readWrapState(fs)
	wordWrap, maxLines = healWrapState(fs, wordWrap, maxLines)
	if widthOverride then wordWrap, maxLines = true, nil end
	if not width or width <= 0 then
		-- Width unresolved (not yet anchored/laid out, or autosize):
		-- shape now, the next-frame recheck reflows at the settled
		-- width. A narrow but real box still wraps/truncates below.
		local visual = shapeText(text)
		local _, breaks = visual:gsub("\n", "")
		return visual, breaks + 1, false
	end
	factor = factor or 1
	-- A box at least as wide as the logical text it still holds cannot be
	-- too narrow for the shaped text. Without this, an auto-sized label
	-- (box == its own text) lost 2px to the margin below and was
	-- ellipsised or wrapped although it had all the room it wanted.
	if not widthOverride and fs.GetUnboundedStringWidth and fs.GetText
		and not find(text, "\n", 1, true) and not find(text, "|n", 1, true) then
		local tok, cur = pcall(fs.GetText, fs)
		local uok, natural = pcall(fs.GetUnboundedStringWidth, fs)
		if tok and type(cur) == "string" and not isSecret(cur)
			and uok and type(natural) == "number" and not isSecret(natural)
			and natural > 0 and width >= natural - 0.5
			and normalizeText(cur) == text then
			return shapeText(text), 1, false
		end
	end
	local paras, pipe = paragraphsOf(text)
	if not wordWrap or maxLines == 1 then
		-- Single-line string: the client truncates the VISUAL line, cutting
		-- the shaped sequence mid-word and scrambling it (tracker rows,
		-- 2026-12-18). Truncate the logical text first, ellipsis at the
		-- logical end, then shape. factor applies here too: when the
		-- client still truncates, applyVisual retries narrower.
		local fkey, size = fontKeyOf(fs)
		local fitWidth = math.max((width - 2) * factor, 4)
		local out, truncated = {}, false
		local more = maxLines == 1 and #paras > 1
		for index, para in ipairs(paras) do
			if more and index > 1 then break end
			if para == "" then
				out[#out + 1] = " "
			else
				local withAtoms, atoms = extractAtoms(para, true)
				local source = more and (withAtoms .. ELLIPSIS) or withAtoms
				local cut = truncateLine(fs, source, fitWidth, fkey, size, atoms)
				if cut then truncated = true end
				out[#out + 1] = restoreAtoms(manualLine(cut or source, atoms), atoms)
			end
		end
		if more then truncated = true end
		return (table.concat(out, "\n"):gsub(pipe, "||")), #out, truncated
	end
	local fkey, size = fontKeyOf(fs)
	local height, justify = 0, ""
	if fs.GetHeight then
		local ok, h = pcall(fs.GetHeight, fs)
		if ok and type(h) == "number" and not isSecret(h) then height = h end
	end
	if fs.GetJustifyH then
		local ok, j = pcall(fs.GetJustifyH, fs)
		if ok and type(j) == "string" then justify = j end
	end
	local points = ""
	if fs.GetNumPoints and fs.GetPoint then
		local ok, np = pcall(fs.GetNumPoints, fs)
		if ok and type(np) == "number" then
			for i = 1, np do
				local pok, point = pcall(fs.GetPoint, fs, i)
				if pok and type(point) == "string" then points = points .. point .. "," end
			end
		end
	end
	local cacheKey = table.concat({ mode, width, height, justify, fkey, factor,
		maxLines or 0, wordWrap and 1 or 0, nonSpaceWrap and 1 or 0, points, text }, "\0")
	local hit = visualCache[cacheKey]
	if hit then return hit[1], hit[2], hit[3] end
	-- 4% safety margin: measured width can read narrow against the
	-- drawn line (shadow/outline ink, mixed Latin names), and a line
	-- we think fits one line is then wrapped/ellipsised by the client
	-- in visual order -- tail on top, head below, or "..." where
	-- English wrapped full (goal + While-here rows, 2026-12-19).
	local wrapWidth = math.max((width - 2) * factor * 0.96, 4)
	-- logical entries: { s = placeholdered or plain line, atoms = atoms|nil }
	local logical, prewrapped = {}, false
	for _, para in ipairs(paras) do
		if para == "" then
			logical[#logical + 1] = { s = " " }
		elseif hasLogical(para)
			and measureWidth(fs, para, fkey, size) > wrapWidth then
			local withAtoms, atoms = extractAtoms(para, true)
			local lines = wrapParagraph(fs, withAtoms, wrapWidth, fkey, size, atoms)
			carryColorAtoms(lines, atoms)
			for _, ln in ipairs(lines) do
				logical[#logical + 1] = { s = ln, atoms = atoms }
			end
			prewrapped = true
		else
			logical[#logical + 1] = { s = para }
		end
	end
	-- Height cap: only a genuinely fixed-height box (top+bottom
	-- anchored) cannot hold every wrapped line; cap with ellipsis
	-- instead of spilling vertically. MaxLines alone is NOT a fixed
	-- height: guide rows are maxLines=2 with an autosize height that
	-- still reads one line before layout, and upstream grows the row
	-- to the wrapped height, so capping to the current height
	-- ellipsised Persian rows English showed in full (collect row
	-- screenshot 2026-12-19). The maxLines cap below is upstream's
	-- own limit and stays exact.
	if height > 0 and #logical > 1 and not widthOverride then
		local lineH
		if fs.GetLineHeight then
			local ok, lh = pcall(fs.GetLineHeight, fs)
			if ok and type(lh) == "number" and not isSecret(lh) and lh > 0 then lineH = lh end
		end
		lineH = lineH or size * 1.3
		local spacing = 0
		if fs.GetSpacing then
			local ok, sp = pcall(fs.GetSpacing, fs)
			if ok and type(sp) == "number" and not isSecret(sp) then spacing = sp end
		end
		local fit = math.floor((height + spacing) / (lineH + spacing))
		local fixedBox = false
		if fs.GetNumPoints and fs.GetPoint then
			local top, bottom = false, false
			local ok, np = pcall(fs.GetNumPoints, fs)
			if ok and type(np) == "number" then
				for i = 1, np do
					local pok, point = pcall(fs.GetPoint, fs, i)
					if pok and type(point) == "string" then
						if point:find("TOP") then top = true end
						if point:find("BOTTOM") then bottom = true end
					end
				end
			end
			fixedBox = top and bottom
		end
		if fixedBox and fit < #logical then
			-- fit can be 0 for a box shorter than one line: keep one
			-- truncated line rather than spilling every line. But
			-- never below upstream's own maxLines: that is the exact
			-- ellipsis limit English gets, and rows anchored to a
			-- row that grows by the second line read one line tall
			-- before layout.
			local cap = math.max(fit, 1)
			if maxLines then
				cap = math.max(cap, math.min(maxLines, #logical))
			end
			if cap < #logical then maxLines = cap end
		end
	end
	if maxLines and #logical > maxLines then
		-- Past MaxLines the client cuts the visual text; cut logically,
		-- and re-fit the last kept line WITH the ellipsis measured in:
		-- appending it to an already-full line pushed it out of the box.
		while #logical > maxLines do logical[#logical] = nil end
		local last = logical[#logical]
		local withAtoms, atoms = last.s, last.atoms
		if not atoms then withAtoms, atoms = extractAtoms(last.s, true) end
		local cut = truncateLine(fs, withAtoms .. ELLIPSIS, wrapWidth, fkey, size, atoms)
		logical[#logical] = { s = cut or (withAtoms .. ELLIPSIS), atoms = atoms }
		prewrapped = true
	end
	local out = {}
	for _, entry in ipairs(logical) do
		if entry.s == " " and not entry.atoms then
			out[#out + 1] = " "
		else
			out[#out + 1] = restoreAtoms(manualLine(entry.s, entry.atoms), entry.atoms)
		end
	end
	local visual = (table.concat(out, "\n"):gsub(pipe, "||"))
	if visualCacheN >= 500 then visualCache, visualCacheN = {}, 0 end
	visualCache[cacheKey] = { visual, #out, prewrapped }
	visualCacheN = visualCacheN + 1
	return visual, #out, prewrapped
end

-- Did the client re-wrap our pre-wrapped lines anyway?
-- IsTruncated is NOT a width signal on a wrapping string: it also
-- fires for height clipping and for our own maxLines ellipsis, and
-- a guide row's autosize height still reads one line when its
-- two-line text is set, so it is true on every such row. Treating
-- it as "too wide" shrank the wrap width ten times, past maxLines,
-- and ellipsised rows English shows in full (collect row still
-- ellipsised in 0.1.28). Width evidence only: more client lines
-- than we produced, a produced line measuring wider than the box,
-- or IsTruncated on a genuinely single-line string.
local function clientRewrapped(fs, produced, visual)
	if fs.GetNumLines then
		local ok, nl = pcall(fs.GetNumLines, fs)
		if ok and type(nl) == "number" and not isSecret(nl) and nl > produced then return true end
	end
	local width
	local wordWrap, maxLines = readWrapState(fs)
	wordWrap, maxLines = healWrapState(fs, wordWrap, maxLines)
	if not wordWrap or maxLines == 1 then
		if fs.IsTruncated then
			local ok, tr = pcall(fs.IsTruncated, fs)
			if ok and tr == true then return true end
		end
		return false
	end
	-- Wrapping string the client still ellipsises (measured fit, drawn
	-- overflow: goal row "… A Mysterious" where English wrapped full,
	-- 2026-12-19): retry narrower so we pre-wrap logically instead.
	-- Only while another line is allowed and only from one line:
	-- narrowing a multi-line visual only adds lines, so truncation
	-- there is height clipping it can never fix (the expanded tip
	-- narrowed ten times into a column, 2026-12-19). At maxLines
	-- the ellipsis is upstream's own limit (collect row), and a
	-- genuinely fixed
	-- top+bottom box clips by height, where more lines only spill.
	if fs.IsTruncated and produced == 1
		and (not maxLines or produced < maxLines)
		and not (visual and visual:find("\226\128\166", 1, true)) then
		local ok, tr = pcall(fs.IsTruncated, fs)
		if ok and tr == true then
			local top, bottom = false, false
			if fs.GetNumPoints and fs.GetPoint then
				local pok, np = pcall(fs.GetNumPoints, fs)
				if pok and type(np) == "number" then
					for i = 1, np do
						local gok, point = pcall(fs.GetPoint, fs, i)
						if gok and type(point) == "string" then
							if point:find("TOP") then top = true end
							if point:find("BOTTOM") then bottom = true end
						end
					end
				end
			end
			if not (top and bottom) then return true end
		end
	end
	if fs.GetWidth then
		local ok, w = pcall(fs.GetWidth, fs)
		if ok and type(w) == "number" and not isSecret(w) and w > 0 then width = w end
	end
	if width and type(visual) == "string" then
		local fkey, size = fontKeyOf(fs)
		for line in (visual .. "\n"):gmatch("([^\n]*)\n") do
			if line ~= "" and line ~= " "
				and measureWidth(fs, line, fkey, size, true) > width + 1 then
				return true
			end
		end
	end
	return false
end

---------------------------------------------------------------------------
-- Ownership: is this object Polestar's? Walk the parent chain; owned when
-- an ancestor is Polestar's UI layer, carries a Polestar* name, carries a
-- ps* widget field (psTip/psLabel/...), or is a frame reachable from the
-- Polestar namespace table. Chat/nameplate/unit frames are denied by name
-- outright. Everything else (game, WoWFA, other addons) is foreign and
-- our hooks must not touch it at all.
---------------------------------------------------------------------------

local DENIED = { "^ChatFrame", "^NamePlate", "^Compact", "^TargetFrame",
	"^PlayerFrame", "^Party", "^Raid", "^ObjectiveTracker", "^GameTooltip",
	"^ItemRefTooltip", "^ShoppingTooltip", "^WorldMap", "^Minimap" }
local ownedRoots = setmetatable({}, { __mode = "k" })
local rootsScannedAt = -100

local function frameName(obj)
	if obj and obj.GetName then
		local ok, name = pcall(obj.GetName, obj)
		if ok and type(name) == "string" and not isSecret(name) then return name end
	end
	return nil
end

local function collectRoots()
	local now = 0
	if type(GetTime) == "function" then
		local ok, t = pcall(GetTime)
		if ok and type(t) == "number" then now = t end
	end
	if now - rootsScannedAt < 1 then return end
	rootsScannedAt = now
	local ns = Polestar
	if type(ns) ~= "table" then return end
	local seen = {}
	local function walk(t, depth)
		if depth > 6 or type(t) ~= "table" or seen[t] then return end
		seen[t] = true
		local pok, iter, state, key = pcall(pairs, t)
		if not pok then return end
		while true do
			local nok, k, v = pcall(iter, state, key)
			if not nok or k == nil then break end
			key = k
			local tv = type(v)
			if tv == "userdata" or tv == "table" then
				local ok, kind = pcall(function()
					return v.GetObjectType and v:GetObjectType()
				end)
				if ok and type(kind) == "string" and kind ~= "FontString"
					and kind ~= "Texture" then
					-- Polestar's tables hold references to Blizzard
					-- frames too (WorldMapFrame, GameTooltip, the quest
					-- log, spell book...). A root with a global name
					-- that is not ours is the GAME's surface: never
					-- owned, or every WoWFA/English string under it
					-- (spell text, map quest text) would be re-fonted,
					-- re-spaced and re-wrapped as if it were ours.
					local rname = frameName(v)
					if not rname or rname:find("^Polestar") then
						ownedRoots[v] = true
					end
				elseif tv == "table" then
					walk(v, depth + 1)
				end
			end
		end
	end
	walk(ns, 1)
end

-- One bottom-up pass. Returns true (ours), false (not ours) or nil
-- (nothing decided: maybe a Polestar frame created since the last
-- namespace scan). The FIRST named frame on the way up decides: a
-- "Polestar..." name is ours, any other global name is the game's (or
-- another addon's) and ends the walk, so a Polestar marker or root found
-- ABOVE a Blizzard frame can never make that frame's strings ours.
local function ownedWalk(obj)
	local ns = Polestar
	local cur, hops = obj, 0
	while cur and hops < 40 do
		hops = hops + 1
		local name = frameName(cur)
		if name then
			for _, pat in ipairs(DENIED) do
				if name:find(pat) then return false end
			end
			if name:find("^Polestar") then return true end
			return false
		end
		if ns and cur == ns.UIParent then return true end
		if cur == _G.PolestarUIParent then return true end
		-- ps* widget fields mark Polestar's own frames (the guide window
		-- and its settings copies carry psGuide/psGuideWindow and copies
		-- are unnamed, so the name check alone misses them). Frames are
		-- userdata in game: index through pcall, not rawget.
		for _, field in ipairs({ "psGuide", "psGuideWindow", "psTip", "psTipLines",
			"psTipFn", "psLabel", "psDesc", "psOwner", "psGet", "psGoal" }) do
			local fok, value = pcall(function() return cur[field] end)
			if fok and value ~= nil and not isSecret(value) then return true end
		end
		if ownedRoots[cur] then return true end
		local ok, parent = pcall(function()
			return cur.GetParent and cur:GetParent() or nil
		end)
		if not ok or not parent or parent == cur then break end
		cur = parent
	end
	return nil
end

local function isOwned(obj)
	if type(obj) ~= "table" and type(obj) ~= "userdata" then return false end
	local r = ownedWalk(obj)
	if r ~= nil then return r end
	-- Maybe a Polestar frame created since the last namespace scan.
	collectRoots()
	return ownedWalk(obj) == true
end

---------------------------------------------------------------------------
-- The FontString hook. Post-hook on the FontString method table, but the
-- handler acts ONLY on Polestar-owned font strings (isOwned above) and
-- skips presentation-form text entirely, so chat, NPC names, WoWFA's text
-- and every other surface are byte-identical with or without us. Shaping
-- re-sets the text once; the busy guard plus the presentation-form check
-- stop the recursion. EditBox text is the player's and is skipped too.
---------------------------------------------------------------------------

local origJustify = setmetatable({}, { __mode = "k" }) -- fs -> justify before we set RIGHT
local busy = setmetatable({}, { __mode = "k" })
busyGuard = busy
-- fs -> { logical, width, fkey } for strings we shaped in manual mode.
-- Polestar often sets a row's text before its width (layoutRow then calls
-- SetWidth), so a width or font change reflows the stored logical text at
-- the new metrics instead of letting the client wrap the visual lines.
local shapedByFs = setmetatable({}, { __mode = "k" })
local sizeHooked = setmetatable({}, { __mode = "k" })
-- Font strings that are tooltip lines: the client owns their width and
-- layout, so no reflow on width/font changes (that would change the line
-- height after the frame was sized); they are fixed once, when added.
local tooltipFs = setmetatable({}, { __mode = "k" })
-- fs -> { path, size, flags } before we first gave it Vazirmatn, so a
-- tooltip line reused for English text gets its game face back.
local origFont = setmetatable({}, { __mode = "k" })
-- fs -> spacing before our Persian leading bump / the bump we applied.
local origSpacing = setmetatable({}, { __mode = "k" })
local faSpacing = setmetatable({}, { __mode = "k" })
-- fs -> {width, wordWrap, height, nonSpaceWrap} before we sized a
-- tooltip line for wrapping.
local tipOrigLayout = setmetatable({}, { __mode = "k" })
-- fs -> {w, h, wrapW}: the box we gave a shaped tooltip line. The
-- client anchors each tooltip line under the previous line's box, so
-- a stale height is the empty gap / overlap in the 2026-12-20
-- screenshots; the box is re-asserted whenever the client may have
-- reset it (later AddLine calls, the next-frame recheck).
tipOrigLayout.layout = setmetatable({}, { __mode = "k" })
-- fs -> wrap width while fixTooltipLine re-sets the logical text
-- through the FontString hook, so onSetText wraps at our width, not
-- at the pooled line's stale client width.
tipOrigLayout.pending = setmetatable({}, { __mode = "k" })
-- fs -> true for a single-line left half of a double line (a label):
-- LEFT-justified, and adjustJustify/reflow must not flip it RIGHT.
tipOrigLayout.leftLabel = setmetatable({}, { __mode = "k" })
-- True when fs sits in an item tooltip: hands-off except logical
-- Persian quest-section lines (0.1.58, tofu boxes 2026-12-27);
-- every hook path checks this first.
-- Is this tooltip showing an item? Every signal the client offers:
-- dedicated frame names, the tooltip-data type, the displayed item,
-- and GetItem. GetItem alone missed builds where the data processor
-- owns the lines (description clipped, Persian squares, 0.1.48).
tipOrigLayout.isItemTip = function(tip)
	if not tip then return false end
	local nok, name = pcall(function()
		return tip.GetName and tip:GetName() end)
	if nok and type(name) == "string"
		and (name:find("ItemRef", 1, true)
			or name:find("ShoppingTooltip", 1, true)) then
		return true
	end
	local T = Enum and Enum.TooltipDataType
	if tip.IsTooltipType and T and T.Item ~= nil then
		local tok, isItem = pcall(tip.IsTooltipType, tip, T.Item)
		if tok and isItem then return true end
	end
	if TooltipUtil and TooltipUtil.GetDisplayedItem then
		local uok, itemName, itemLink = pcall(
			TooltipUtil.GetDisplayedItem, tip)
		if uok and (itemName ~= nil or itemLink ~= nil) then
			return true
		end
	end
	if tip.GetItem then
		local gok, itemName, itemLink = pcall(tip.GetItem, tip)
		if gok and (itemName ~= nil or itemLink ~= nil) then
			return true
		end
	end
	return false
end
tipOrigLayout.inItemTooltip = function(fs)
	if not fs or not fs.GetParent then return false end
	local ok, parent = pcall(fs.GetParent, fs)
	if not ok or not parent then return false end
	return tipOrigLayout.isItemTip(parent)
end
-- fs -> {origWidth, setWidth} for a button label we bounded.
local buttonOrigWidth = setmetatable({}, { __mode = "k" })
-- Tooltip line font strings we have touched, for ClearLines restore.
local touchedTooltipFs = setmetatable({}, { __mode = "k" })
-- Font strings that are button labels (native GetFontString labels and
-- Polestar Widgets labels marked in SetButtonText): a Persian label
-- stays CENTER-justified in its button instead of taking the RIGHT
-- justify of a prose line, which un-centred it in a bounded label
-- box (ادامه/اجرا buttons, 2026-12-19).
local buttonLabelFs = setmetatable({}, { __mode = "k" })

-- A label set directly on a button's font string (dropdown value,
-- tab, template label re-set by its owner) never passes Button:SetText
-- or Widgets.SetButtonText, so nothing marked it and adjustJustify
-- gave it prose RIGHT justify, un-centring it in its button
-- (sporadic ادامه/اجرا buttons, audit 2026-12-19). Detect it from
-- the parent: a FontString that IS its parent Button's label.
local function markButtonLabel(fs)
	if buttonLabelFs[fs] or not fs.GetParent then return end
	local ok, parent = pcall(fs.GetParent, fs)
	if not ok or not parent or not parent.GetObjectType then return end
	local tok, kind = pcall(parent.GetObjectType, parent)
	if not tok or kind ~= "Button" then return end
	-- Widgets buttons carry their label as a child FontString in
	-- b.Label, not as the button's own font string; direct
	-- b.Label:SetText calls (Skip/Undo/tabs/dropdown) bypass
	-- SetButtonText, so detect that label too (2026-12-19).
	local lok, lab = pcall(function() return parent.Label end)
	if lok and lab == fs then buttonLabelFs[fs] = true return end
	if not parent.GetFontString then return end
	local fok, label = pcall(parent.GetFontString, parent)
	if fok and label == fs then buttonLabelFs[fs] = true end
end

local function adjustJustify(fs, text)
	if not (fs.GetJustifyH and fs.SetJustifyH) then return end
	local ok, current = pcall(fs.GetJustifyH, fs)
	if not ok or type(current) ~= "string" then return end
	if rtlBase(text) then
		local want = tipOrigLayout.leftLabel[fs] and "LEFT"
			or buttonLabelFs[fs] and "CENTER" or "RIGHT"
		if current ~= want and (want ~= "RIGHT" or current ~= "CENTER") then
			if origJustify[fs] == nil then origJustify[fs] = current end
			pcall(fs.SetJustifyH, fs, want)
		end
	elseif origJustify[fs] ~= nil then
		-- Restore only if RIGHT (or a button label's CENTER) is still
		-- ours; a later explicit justify by the owner wins and the
		-- stored value is dropped.
		if current == "RIGHT" or (buttonLabelFs[fs] and current == "CENTER") then
			pcall(fs.SetJustifyH, fs, origJustify[fs])
		end
		origJustify[fs] = nil
	end
end

-- Does every line of an already shaped visual still fit this width?
local function visualFits(fs, visual, width)
	if type(visual) ~= "string" or not width or width <= 0 then return true end
	local fkey, size = fontKeyOf(fs)
	for line in (visual .. "\n"):gmatch("([^\n]*)\n") do
		if line ~= "" and line ~= " "
			and measureWidth(fs, line, fkey, size, true) > width + 1 then
			return false
		end
	end
	return true
end

-- startFactor: a string that already needed narrowing (client
-- ellipsised the measured fit) must never restart at 1 on reflow or
-- on an upstream refresh of the same logical text -- restarting
-- showed the full line, the client ellipsised it, we narrowed, the
-- box autosized smaller, reflow restarted... the text/ellipsis
-- flicker Mohammad filmed on tooltip lines (2026-12-19).
local function applyVisual(fs, text, startFactor, widthOverride)
	local factor0 = startFactor or 1
	local visual, lineCount, prewrapped = buildVisual(fs, text, factor0, widthOverride)
	if visual == text and not prewrapped then return false, factor0 end
	-- Never flip upstream wordWrap/nonSpaceWrap: explicit breaks render
	-- either way, and flipping broke exact-fit measurement, IsTruncated
	-- and pooled-row reuse (overflow audit 0.1.9).
	fs:SetText(visual)
	-- No narrowing retries for a tooltip line: clientRewrapped reads
	-- the pooled line's stale client box, which is narrower than our
	-- wrap width by construction, so every retry only column-broke
	-- the line further (0.1.41/0.1.42 screenshots).
	if widthOverride then return true, factor0 end
	local factor, tries = factor0, 0
	while tries < 4 and clientRewrapped(fs, lineCount, visual) do
		factor = factor * 0.9
		tries = tries + 1
		visual, lineCount, prewrapped = buildVisual(fs, text, factor)
		fs:SetText(visual)
	end
	return true, factor
end

-- Everything that decides how a shaped string fits its box. Recorded at
-- shape time and compared on reflow/recheck: a settled width/height/
-- justify different from shape time must re-wrap, or the client wraps
-- (or clips) the visual lines and text spills out of the box.
local function layoutOf(fs)
	local function num(method)
		if not fs[method] then return "" end
		local ok, v = pcall(fs[method], fs)
		if ok and type(v) == "number" and not isSecret(v) then return v end
		return ""
	end
	local function str(method)
		if not fs[method] then return "" end
		local ok, v = pcall(fs[method], fs)
		if ok and not isSecret(v) then return tostring(v) end
		return ""
	end
	local wordWrap, maxLines, nonSpaceWrap = readWrapState(fs)
	return table.concat({ num("GetWidth"), num("GetHeight"), fontKeyOf(fs),
		tostring(wordWrap), tostring(nonSpaceWrap), tostring(maxLines),
		str("GetSpacing"), str("GetJustifyH"), str("GetJustifyV") }, "|")
end
-- Layout minus width/height: hysteresis may only absorb width
-- breathing, never a wrap/maxLines/justify flip (pooled rows).
local function layoutRest(layout)
	return (layout or ""):gsub("^[^|]*|[^|]*|", "")
end
local function rememberShaped(fs, text, factor)
	if mode ~= "manual" then
		shapedByFs[fs] = nil
		return
	end
	local width = tipOrigLayout.pending[fs]
	if not width and fs.GetWidth then
		local ok, w = pcall(fs.GetWidth, fs)
		if ok and type(w) == "number" and not isSecret(w) then width = w end
	end
	local prev = shapedByFs[fs]
	local wrapKey = wrapKeyOf(fs)
	local sameState = prev and prev.logical == text
		and prev.wrapKey == wrapKey
	shapedByFs[fs] = { logical = text, width = width, fkey = (fontKeyOf(fs)),
		wrapKey = wrapKey,
		factor = factor or (sameState and prev.factor) or 1,
		truncRetried = sameState and prev.truncRetried or nil,
		layout = layoutOf(fs),
		visual = fs.GetText and select(2, pcall(fs.GetText, fs)) or nil }
	-- Upstream FitCounts compares GetText() to fs.psFitted (logical);
	-- sync it to the visual or counts never fit and add a line.
	pcall(function()
		if fs.psFitted ~= nil then fs.psFitted = shapedByFs[fs].visual end
	end)
	-- Anchored rows change width without SetWidth (tracker/Journey rows):
	-- reflow on the real size change too, or the client wraps visual lines.
	if fs.HookScript and not sizeHooked[fs] and not tooltipFs[fs] then
		local ok = pcall(fs.HookScript, fs, "OnSizeChanged",
			function(self) reflow(self) end)
		if ok then sizeHooked[fs] = true end
	end
end


-- Some surfaces set their font directly (Arrow HUD hudFont -> Theme.SetFace,
-- toasts, tracker rows), bypassing Theme.Font/ScriptFont, so shaped Persian
-- drew in Inter as diamonds (2026-12-18). Any font string holding Arabic
-- script gets Vazirmatn, size/flags preserved.
-- Persian leading: Vazirmatn's ascenders/descenders are far taller
-- than the Latin face upstream sized its spacing for (guide goal/sub
-- rows carry spacing 0, the step tip 3), so wrapped Persian lines
-- touched/overlapped (screenshots 2026-12-19 23:25). WoWFA's proven
-- gap for this face is floor(size * 0.45 + 0.5); apply it as a floor,
-- never lowering a larger upstream spacing, and restore the exact
-- upstream value when the string goes back to English. GetStringHeight
-- includes the gap, so upstream rows grow by it instead of clipping.
local function ensureSpacing(fs, size)
	if not (fs.GetSpacing and fs.SetSpacing) then return end
	local ok, cur = pcall(fs.GetSpacing, fs)
	if not ok or type(cur) ~= "number" or isSecret(cur) then return end
	local want = math.floor(((type(size) == "number" and size > 0)
		and size or 12) * 0.45 + 0.5)
	if cur >= want then
		-- A larger spacing set after our bump is upstream's own
		-- (player lineSpacing, a roomier surface): it becomes the
		-- value to restore, and we leave it alone.
		if faSpacing[fs] ~= nil and cur ~= faSpacing[fs] then
			origSpacing[fs] = cur
			faSpacing[fs] = nil
		end
		return
	end
	if faSpacing[fs] == nil or cur ~= faSpacing[fs] then
		origSpacing[fs] = cur
	end
	faSpacing[fs] = want
	-- Busy-guard: our own SetSpacing must never re-enter the layout
	-- hooks (0.1.39 loading-screen hang: bump -> SetSpacing hook ->
	-- reflow -> ensureFont -> bump, ping-ponging with upstream
	-- resets that set spacing back to 0/3 in layout).
	local wasBusy = busy[fs]
	busy[fs] = true
	pcall(fs.SetSpacing, fs, want)
	busy[fs] = wasBusy
end

local function restoreSpacing(fs)
	if faSpacing[fs] == nil then return end
	if fs.GetSpacing and fs.SetSpacing then
		local ok, cur = pcall(fs.GetSpacing, fs)
		if ok and cur == faSpacing[fs] then
			local wasBusy = busy[fs]
			busy[fs] = true
			pcall(fs.SetSpacing, fs, origSpacing[fs] or 0)
			busy[fs] = wasBusy
		end
	end
	faSpacing[fs] = nil
	origSpacing[fs] = nil
end

local function ensureFont(fs, text)
	if not hasArabicScript(text) or not (fs.GetFont and fs.SetFont) then return end
	local ok, path, size, flags = pcall(fs.GetFont, fs)
	if not ok or isSecret(path) then return end
	ensureSpacing(fs, size)
	if type(path) == "string" and path:lower():find("vazirmatn", 1, true) then return end
	if origFont[fs] == nil and type(path) == "string" then
		origFont[fs] = { path, (type(size) == "number" and size > 0) and size or 12,
			type(flags) == "string" and flags or "" }
	end
	setFontPreservingWrap(fs, FONT, (type(size) == "number" and size > 0) and size or 12,
		type(flags) == "string" and flags or "")
end

-- A tooltip line reused for non-Arabic text: give back the face and
-- justify we took, so English item lines keep the game's own look.
local function restoreFont(fs)
	restoreSpacing(fs)
	local orig = origFont[fs]
	if not orig or not (fs.GetFont and fs.SetFont) then return end
	local ok, path = pcall(fs.GetFont, fs)
	if not ok or isSecret(path) then return end
	if type(path) == "string" and path:lower():find("vazirmatn", 1, true) then
		setFontPreservingWrap(fs, orig[1], orig[2], orig[3])
	end
	origFont[fs] = nil
end

-- Give back layout we took (tooltip line width/wrap, button label
-- width) without touching font/justify: used when a pooled surface is
-- reused for already-shaped (WoWFA) text, which still needs Vazirmatn
-- and RIGHT justify but not our wrap box.
local function restoreLayout(fs)
	if tipOrigLayout.restoreAnchor then tipOrigLayout.restoreAnchor(fs) end
	tipOrigLayout.layout[fs] = nil
	tipOrigLayout.pending[fs] = nil
	tipOrigLayout.leftLabel[fs] = nil
	local origLayout = tipOrigLayout[fs]
	if origLayout then
		-- 0 = auto. origLayout[1] is the MEASURED width of whatever the
		-- pooled line showed before; pinning it cut later, longer text
		-- down to "one two ...".
		if fs.SetWidth and origLayout[1] then pcall(fs.SetWidth, fs, 0) end
		if fs.SetWordWrap and origLayout[2] ~= nil then
			pcall(fs.SetWordWrap, fs, origLayout[2])
		end
		-- A tooltip line has no explicit height of its own: the
		-- client sizes it from the text. Restoring the MEASURED height
		-- pinned a one-line box on a pooled line that the next spell /
		-- talent / quest description then drew inside, clipped to
		-- "one word ..." (0.1.50-0.1.53). 0 = auto, the unpinned state.
		if fs.SetHeight and origLayout[3] ~= nil then
			pcall(fs.SetHeight, fs, 0)
		end
		if fs.SetNonSpaceWrap and origLayout[4] ~= nil then
			pcall(fs.SetNonSpaceWrap, fs, origLayout[4])
		end
		if fs.SetMaxLines and origLayout[5] ~= nil then
			pcall(fs.SetMaxLines, fs, origLayout[5])
			recordWrapState(fs, "maxLines", origLayout[5])
		end
		tipOrigLayout[fs] = nil
	end
	local bw = buttonOrigWidth[fs]
	if bw then
		if fs.SetWidth and fs.GetWidth then
			local ok, w = pcall(fs.GetWidth, fs)
			if ok and w == bw[2] then pcall(fs.SetWidth, fs, bw[1] or 0) end
		end
		if bw[3] ~= nil and fs.SetWordWrap then pcall(fs.SetWordWrap, fs, bw[3]) end
		buttonOrigWidth[fs] = nil
	end
end

-- A pooled surface reused for non-Persian text (or mode off): drop our
-- state and restore font/justify/layout, or reflow resurrects stale
-- Persian and English lines keep Vazirmatn/RIGHT/wrap width.
local function restorePooled(fs)
	shapedByFs[fs] = nil
	if origJustify[fs] ~= nil then
		if fs.GetJustifyH and fs.SetJustifyH then
			local ok, current = pcall(fs.GetJustifyH, fs)
			if ok and (current == "RIGHT"
				or (tipOrigLayout.mirrored and tipOrigLayout.mirrored[fs])
				or (buttonLabelFs[fs] and current == "CENTER")) then
				pcall(fs.SetJustifyH, fs, origJustify[fs])
			end
		end
		origJustify[fs] = nil
	end
	restoreFont(fs)
	restoreLayout(fs)
end

-- Travel leg captions are captured from L at file load (Travel.lua WALK_TO/
-- TAKE locals), before the faIR repair refills L, so Journey steps stayed
-- English while the menu was Persian (2026-12-18). Translate the known
-- caption shapes at display time from the now-filled L.
local CAPTION_EXACT = {
	"Journey", "Walk to the boat", "Walk to the zeppelin tower", "Walk to the airship dock",
	"Walk to the Deeprun Tram", "Walk to the portal", "Ride to the boat",
	"Ride to the zeppelin tower", "Ride to the airship dock", "Ride to the Deeprun Tram",
	"Ride to the portal", "Walk to the flight master", "Ride to the flight master",
	"Walk to the lift", "Ride the elevator", "Ride the elevator up", "Ride the elevator down",
}
local CAPTION_TEMPLATES = {
	"Take the portal to %s", "Take the boat to %s", "Take the zeppelin to %s",
	"Take the airship to %s", "Take the tram to %s", "Walk to %s", "Ride to %s",
	"Riding the boat to %s", "Riding the zeppelin to %s", "Riding the airship to %s",
	"Riding the tram to %s", "Walk to the %s boat pier", "Walk to the %s zeppelin platform",
	"Walk to the %s airship dock", "Ride to the %s boat pier",
	"Ride to the %s zeppelin platform", "Ride to the %s airship dock",
}
local function translateCaption(text)
	local ns = Polestar
	if not (ns and type(ns.L) == "table" and ns.Names and ns.Names.Language
		and ns.Names.Language() == LOCALE) then return text end
	if hasLogical(text) then return text end
	for _, key in ipairs(CAPTION_EXACT) do
		if text == key and type(ns.L[key]) == "string" then return ns.L[key] end
	end
	for _, tpl in ipairs(CAPTION_TEMPLATES) do
		local pre, post = tpl:match("^(.-)%%s(.-)$")
		if pre and #text > #pre + #post and sub(text, 1, #pre) == pre
			and (post == "" or sub(text, -#post) == post) then
			local fa = ns.L[tpl]
			if type(fa) == "string" and fa ~= tpl then
				local arg = sub(text, #pre + 1, #text - #post)
				local ok, out = pcall(string.format, fa, arg)
				if ok and type(out) == "string" then return out end
			end
		end
	end
	return text
end


---------------------------------------------------------------------------
-- Polestar_Recorder and Polestar_GroundTrail strings. The Recorder is a
-- separate addon with a private namespace: its own L is filled only by
-- its Locales/<client locale>.lua, which never knows faIR, so every
-- Recorder string stayed English while the rest of Polestar was Persian.
-- Its keys ARE translated (translations/interface-09-fa.json, into the
-- main Polestar L), so translate the known English shapes back through
-- that L at display time, scoped to the Recorder's own surfaces only:
-- its chat prefix, its panel (PolestarRecorderPanel) and its binding
-- names. GroundTrail's "trail record" prints are hardcoded English in
-- Render.lua (no L at all upstream); same treatment in ns.Print, keys
-- translated in interface-09-fa.json. A key whose fa is missing shows
-- English, exactly as upstream locales behave. User-typed labels and
-- spot data (names/zones/todos in Spots.lua) are not keys and stay as-is.
---------------------------------------------------------------------------

local RECORDER_KEYS = {
	"In Forever's new zones and dungeons the Recorder notes the creatures, your path, quest map points, dungeon floors, boss pulls, where quest givers stand and the objects you open in more detail. Nothing new about you.",
	"this deletes every recording not yet uploaded. Type |cffffd100/psrec clear confirm|r within %d seconds to proceed.",
	"recordings from the previous Recorder (schema 1) were removed; recording now uses schema 2",
	"commands: /psrec on | off | ui | mark <text> | trail on [label] | trail off | clear",
	"recording more detail here to map this new zone (/psrec explore off to stop)",
	"saving: the interface reloads and the game writes the recording to disk",
	"trail on: %s (stops by itself after %d min; /psrec trail off to end)",
	"Reloads the interface (a few seconds) so the recording is on disk.",
	"on, because sharing is on in Polestar Client. /psrec off to stop.",
	"No trail running. Pick a spot or type a label, then Start trail.",
	"%d chunks waiting for the uploader (about %d KiB of %d KiB)",
	"the uploader has not confirmed a chunk yet (newest: %d)",
	"last chunk the uploader confirmed: %d (newest: %d)",
	"every recording not yet uploaded was deleted",
	"explorer mode: %s (/psrec explore on | off)",
	"/reload or log out to send what's recorded",
	"%s  \194\183  %d points  \194\183  %d yd  \194\183  stops in %s",
	"usage: /psrec trail on [label] | trail off",
	"trail stopped after %d min: %s, %d points",
	"mark not recorded (not in the world yet)",
	"Turn recording on to start a trail.",
	"recording is off; /psrec on first",
	"usage: /psrec explore on | off",
	"usage: /psrec mark <text>",
	"%s: %d points, %s, %d yd",
	"trail off: %s, %d points",
	"Recorder: trail on/off",
	"This session's trails",
	"trail already on: %s",
	"unknown command: %s",
	"Every spot is done.",
	"Polestar Recorder",
	"explorer mode %s",
	"no trail running",
	"Recording is off",
	"Recorder window",
	"Start recording",
	"install id: %s",
	"Stop recording",
	"spot done: %s",
	"recording %s",
	"Start trail",
	"Stop trail",
	"marked: %s",
	"None yet.",
	"Mark here",
	"Recording",
	"level %d+",
	"Save now",
	"lvl %d",
	"Spots",
	"Close",
	"Trail",
	"here",
	"Mark",
	"off",
	"on",
}
local TRAIL_RECORD_KEYS = {
	"trail record: done, %d samples, the marker inside the picture in %d of them. Type /reload now so the game saves them.",
	"trail record: the game shows no waypoint marker to record. Switch Blizzard waypoint on (Settings, Guide, Arrow & routes) or track something, then try again.",
	"trail record 1 of 4 (10 s): face the tracked marker so it shows on screen, about halfway between the middle and one side. Keep still.",
	"trail record 2 of 4 (12 s): slowly tilt the view down until it stops, and hold it there. Do not turn.",
	"trail record 3 of 4 (12 s): slowly tilt back up, on past level, until it stops looking up, and hold it. Do not turn.",
	"trail record 4 of 4 (10 s): back to a normal view, then turn one slow full circle.",
	"trail record: turn the ground trail on and have a route first.",
	"trail record: %d seconds in four steps. Follow the lines as they come.",
	"trail record: stopped, nothing kept.",
}

local function faIRShowing()
	local ns = Polestar
	return ns and ns.Names and ns.Names.Language
		and ns.Names.Language() == LOCALE or false
end

local function translateKnown(text, keys)
	if type(text) ~= "string" or hasLogical(text) or not faIRShowing() then
		return text
	end
	local L = Polestar.L
	if type(L) ~= "table" then return text end
	local function faOf(key)
		local v = L[key]
		if type(v) == "string" and v ~= key then return v end
		return nil
	end
	for _, key in ipairs(keys) do
		if text == key then return faOf(key) or text end
	end
	-- "recording %s" / "explorer mode %s" carry a colour-wrapped on/off.
	local body = text
		:gsub("|cff4fd18fon|r", function()
			return "|cff4fd18f" .. (faOf("on") or "on") .. "|r" end)
		:gsub("|cffd14f4foff|r", function()
			return "|cffd14f4f" .. (faOf("off") or "off") .. "|r" end)
	for _, key in ipairs(keys) do
		if find(key, "%%") then
			local fa = faOf(key)
			if fa then
				local pat, specs, i = "^", {}, 1
				while i <= #key do
					local c = sub(key, i, i)
					if c == "%" and sub(key, i + 1, i + 1) == "d" then
						pat, specs[#specs + 1], i = pat .. "(%d+)", "d", i + 2
					elseif c == "%" and sub(key, i + 1, i + 1) == "s" then
						pat, specs[#specs + 1], i = pat .. "(.+)", "s", i + 2
					elseif c == "%" and sub(key, i + 1, i + 1) == "%" then
						pat, i = pat .. "%%", i + 2
					else
						if find(c, "[%(%)%.%+%-%*%?%[%]%^%$]") then c = "%" .. c end
						pat, i = pat .. c, i + 1
					end
				end
				local caps = { body:match(pat .. "$") }
				if #caps == #specs and #specs > 0 then
					for j, kind in ipairs(specs) do
						if kind == "d" then caps[j] = tonumber(caps[j]) end
					end
					local ok, out = pcall(string.format, fa, unpack(caps))
					if ok and type(out) == "string" then return out end
				end
			end
		end
	end
	return text
end

-- Panel-only composites upstream builds by concatenation, not one key:
-- the spots heading count and the selected spot's level fragment.
local function translateRecorderPanel(text)
	local out = translateKnown(text, RECORDER_KEYS)
	if out ~= text or not faIRShowing() then return out end
	local L = Polestar.L
	if type(L) ~= "table" then return text end
	local done, total = text:match("^Spots  (%d+)/(%d+)$")
	if done and type(L["Spots"]) == "string" and L["Spots"] ~= "Spots" then
		return L["Spots"] .. "  " .. done .. "/" .. total
	end
	local lvl = L["level %d+"]
	if type(lvl) == "string" and lvl ~= "level %d+" then
		out = text:gsub("  \194\183  level (%d+)%+", function(n)
			local ok, v = pcall(string.format, lvl, tonumber(n))
			return ok and ("  \194\183  " .. v) or nil
		end)
		if out ~= text then return out end
	end
	return text
end

local function inRecorderPanel(obj)
	local cur, hops = obj, 0
	while cur and hops < 40 do
		hops = hops + 1
		if frameName(cur) == "PolestarRecorderPanel" then return true end
		if cur.GetObjectType then
			local ok, kind = pcall(cur.GetObjectType, cur)
			-- An edit box holds the player's own label: never translate
			-- its text, GetText must stay what was typed/picked.
			if ok and kind == "EditBox" then return false end
		end
		local ok, parent = pcall(function()
			return cur.GetParent and cur:GetParent() or nil
		end)
		if not ok or not parent or parent == cur then break end
		cur = parent
	end
	return false
end

-- Scope by CONTENT, not only ancestry (0.1.9): logical Persian can only
-- come from this pack -- WoWFA writes presentation forms, the game writes
-- English -- so a logical-Persian string is ours wherever Polestar put it:
-- Blizzard Settings/GameMenu parents, WorldMap/Minimap pins, unnamed or
-- not-yet-parented rows all missed the ancestry test and stayed reversed
-- or square. Presentation-form text is still hands-off (WoWFA's), except
-- font repair on strings we shaped ourselves. Chat and edit boxes are the
-- player's own text and are never touched.
local function isPlayerText(fs, text)
	if fs.wfaBubble then return true end -- WoWFA speech bubble (1194)
	local cur, hops = fs, 0
	while cur and hops < 40 do
		hops = hops + 1
		local name = frameName(cur)
		if name and (name:find("^ChatFrame") or name:find("^ChatBubble")
			or name:find("^CombatLog") or name:find("ChatEditBox")) then
			return true
		end
		if cur.GetObjectType then
			local ok, kind = pcall(cur.GetObjectType, cur)
			if ok and kind == "ScrollingMessageFrame" then
				return true
			end
			if ok and kind == "EditBox" then
				-- The player's own input is never shaped (GetText must
				-- stay what they typed); a placeholder/instructions
				-- string inside the same box is Polestar's and is.
				if cur.GetFontString then
					local fok, own = pcall(cur.GetFontString, cur)
					if fok and own == fs then return true end
				end
				if text ~= nil and cur.GetText then
					local tok, typed = pcall(cur.GetText, cur)
					if tok and type(typed) == "string" and typed == text then
						return true
					end
				end
			end
		end
		local ok, parent = pcall(function()
			return cur.GetParent and cur:GetParent() or nil
		end)
		if not ok or not parent or parent == cur then break end
		cur = parent
	end
	return false
end

-- One next-frame recheck per shaped string: Polestar/Theme often resets
-- font or width in the same call stack after SetText, and rows are
-- parented after their text is set. If the font was taken away (squares)
-- or logical text came back (reversed), repair once settled.
local recheckQueue = setmetatable({}, { __mode = "k" })
local recheckPending = false
local function queueRecheck(fs)
	recheckQueue[fs] = true
	if recheckPending or not (C_Timer and C_Timer.After) then return end
	recheckPending = true
	C_Timer.After(0, function()
		recheckPending = false
		local batch = {}
		for f in pairs(recheckQueue) do batch[#batch + 1] = f; recheckQueue[f] = nil end
		for _, f in ipairs(batch) do
			pcall(function()
				if busy[f] or not f.GetText then return end
				-- Item tooltip lines we shaped (quest section, 0.1.58)
				-- still get font repair here; the branches below only
				-- ever touch our shaped/logical text.
				local ok, text = pcall(f.GetText, f)
				if not ok or type(text) ~= "string" or isSecret(text) then return end
				local entry = shapedByFs[f]
				if entry and entry.visual == text then
					ensureFont(f, text)
					-- Width/anchors often settle after SetText in the
					-- same stack; re-wrap at the settled box, not only
					-- repair the font (overflow 0.1.11).
					if reflow then reflow(f) end
				elseif mode ~= "off" and hasLogical(text) and not hasPresentation(text) and not isPlayerText(f, text) then
					f:SetText(text) -- through the hook, now parented/settled
				elseif hasPresentation(text) and shapedByFs[f] then
					ensureFont(f, text)
				end
			end)
		end
	end)
end

local function onSetText(fs)
	if type(fs) ~= "table" and type(fs) ~= "userdata" then return end
	if busy[fs] then return end
	busy[fs] = true
	local ok, err = pcall(function()
		if fs.IsForbidden then
			local fok, forbidden = pcall(fs.IsForbidden, fs)
			if fok and forbidden then return end
		end
		if fs.GetObjectType then
			local tok, kind = pcall(fs.GetObjectType, fs)
			if tok and kind ~= "FontString" then return end
		end
		if not fs.GetText then return end
		local gok, text = pcall(fs.GetText, fs)
		if not gok or isSecret(text) then return end
		if type(text) ~= "string" then shapedByFs[fs] = nil; return end
		-- Item tooltips are hands-off EXCEPT logical Persian (only
		-- this pack writes it; the quest section under an item drew
		-- as tofu boxes, Mohammad 2026-12-27) and re-sets of a
		-- visual we shaped there. English item text and WoWFA
		-- presentation text stay byte-identical.
		if tipOrigLayout.inItemTooltip(fs)
			and not (hasLogical(text) and not hasPresentation(text))
			and not (shapedByFs[fs] and shapedByFs[fs].visual == text) then
			return
		end
		markButtonLabel(fs)
		local known = shapedByFs[fs]
		if known and known.visual == text then ensureFont(fs, text); return end
		-- Upstream refresh re-setting the SAME logical text (tooltip
		-- rebuilds, tracker ticks): reapply the settled visual
		-- verbatim instead of recomputing from factor 1, which
		-- flipped full<->ellipsis every refresh. Only a real width
		-- change (past hysteresis) recomputes.
		if known and known.logical == text and known.visual then
			local w = tipOrigLayout.pending[fs]
			if not w and fs.GetWidth then
				local wok, got = pcall(fs.GetWidth, fs)
				if wok and type(got) == "number" and not isSecret(got) then w = got end
			end
			if (not w or not known.width or known.width <= 0
				or math.abs(w - known.width) <= math.max(16, known.width * 0.15))
				and layoutRest(layoutOf(fs)) == layoutRest(known.layout)
				and (not w or not known.width or w >= known.width
					or visualFits(fs, known.visual, w)) then
				ensureFont(fs, text)
				fs:SetText(known.visual)
				queueRecheck(fs)
				return
			end
		end
		-- Already shaped: never re-shape. WoWFA's text is hands-off; a
		-- string WE shaped (or a tooltip line we fixed) only gets its
		-- Vazirmatn back if a later font reset took it (squares).
		if hasPresentation(text) and not hasLogical(text) then
			local entry = shapedByFs[fs]
			-- Upstream re-sets a substring of our visual (banner
			-- one-line mode takes the first visual line): keep the
			-- logical entry so the following SetWidth reflows and
			-- truncates logically instead of spilling.
			if entry and entry.visual ~= text
				and not (entry.visual and entry.visual:find(text, 1, true)) then
				-- Pooled surface reused for WoWFA's shaped text: give
				-- back our layout box, keep font/justify (it needs both).
				shapedByFs[fs] = nil
				restoreLayout(fs)
			end
			-- Presentation text still needs the face: ours, a tooltip
			-- line, a button label, or any Polestar-owned string whose
			-- font a repaint reset to a face without Arabic glyphs.
			-- Foreign presentation text (WoWFA's own surfaces) is
			-- hands-off, font included.
			if shapedByFs[fs] or tooltipFs[fs] or buttonLabelFs[fs]
				or isOwned(fs) then ensureFont(fs, text) end
			if shapedByFs[fs] then queueRecheck(fs) end
			return
		end
		if not hasLogical(text) and not isOwned(fs) and not tooltipFs[fs] then
			-- Pooled foreign row reused for English: drop our state and
			-- restore justify/font/layout.
			if shapedByFs[fs] or origJustify[fs] ~= nil or origFont[fs] or faSpacing[fs] ~= nil
				or tipOrigLayout[fs] or buttonOrigWidth[fs] then
				restorePooled(fs)
			end
			return
		end
		if hasLogical(text) and isPlayerText(fs, text) then shapedByFs[fs] = nil; return end
		if text == "" then restorePooled(fs); return end
		if mode == "off" then
			-- Off means off: no shaping, font, justify, caption
			-- translation or symbol normalization; pooled state from
			-- an earlier mode is restored.
			restorePooled(fs)
			return
		end
		local translated = translateCaption(text)
		if translated ~= text then text = translated end
		if not hasLogical(text) and inRecorderPanel(fs) then
			local rec = translateRecorderPanel(text)
			if rec ~= text then text = rec end
		end
		if not hasLogical(text) and not hasPresentation(text) then
			-- English (or other-script) text on a Polestar surface:
			-- byte-identical, symbols included; only pooled state
			-- from a previous Persian string is restored.
			restorePooled(fs)
			return
		end
		-- Normalize only Arabic-script text (it will draw in Vazirmatn,
		-- whose missing glyphs normalizeText works around).
		if find(text, "[\216-\219]") or hasPresentation(text) then
			local normalized = normalizeText(text)
			if normalized ~= text and not hasLogical(normalized) then
				fs:SetText(normalized)
				text = normalized
			else
				text = normalized
			end
		end
		if not hasLogical(text) then shapedByFs[fs] = nil end
		ensureFont(fs, text)
		adjustJustify(fs, text)
		local applied, factor = applyVisual(fs, text,
			not tipOrigLayout.pending[fs] and known and known.logical == text
				and known.wrapKey == wrapKeyOf(fs)
				and known.factor or nil, tipOrigLayout.pending[fs])
		if applied then rememberShaped(fs, text, factor); queueRecheck(fs) end
	end)
	busy[fs] = nil
	if not ok and PolestarFarsiDB and PolestarFarsiDB.debug then
		printLine("خطای هوک:", tostring(err))
	end
end

reflow = function(fs)
	-- Item tooltip: only a line WE shaped there (quest section)
	-- gets font repair; everything else is the game's own.
	if tipOrigLayout.inItemTooltip(fs) and not shapedByFs[fs] then return end
	if busy[fs] then queueRecheck(fs) return end
	-- Only strings we shaped ourselves, on Polestar-owned surfaces.
	-- Foreign strings (chat, nameplates, WoWFA's) are never touched, not
	-- even to "keep" a font: that was the 0.1.4 regression.
	local entry = shapedByFs[fs]
	if not entry then
		-- Never shape a tooltip line here: fixTooltipLine owns it and
		-- wraps at our allocated width. Shaping here (ensureFont ->
		-- SetFont -> reflow, before fixTooltipLine ran) wrapped at
		-- the pooled line's stale client width, and fixTooltipLine
		-- then saw presentation text and left the column as-is
		-- (2026-12-20 screenshots).
		if mode ~= "off" and isOwned(fs) and not tooltipFs[fs] and fs.GetText then
			local ok, text = pcall(fs.GetText, fs)
			if ok and type(text) == "string" and hasArabicScript(text) then
				ensureFont(fs, text)
				if hasLogical(text) and not hasPresentation(text) then onSetText(fs) end
			end
		end
		return
	end
	if fs.GetText and entry.visual then
		local cok, cur = pcall(fs.GetText, fs)
		if cok and type(cur) == "string" and not isSecret(cur)
			and cur ~= entry.visual and not hasLogical(cur) then
			shapedByFs[fs] = nil
			return
		end
	end
	ensureFont(fs, entry.logical)
	-- Justify reapply: upstream may reset justify after shaping
	-- (SetJustifyH is hooked into reflow); a shaped RTL line left
	-- LEFT-justified reads from the wrong edge.
	if mode ~= "off" then adjustJustify(fs, entry.logical) end
	if tooltipFs[fs] then
		if fs.GetText then
			local ok, text = pcall(fs.GetText, fs)
			if ok and type(text) == "string" and not isSecret(text) then
				ensureFont(fs, text)
			end
		end
		-- The client may have reset the line's box while sizing the
		-- frame (Show, a later AddLine): re-assert ours, or the next
		-- line anchors under a stale height and overlaps / floats.
		local lay = tipOrigLayout.layout[fs]
		if lay then
			if fs.SetWidth and fs.GetWidth then
				local wok, w = pcall(fs.GetWidth, fs)
				if wok and type(w) == "number" and math.abs(w - lay.w) > 1 then
					pcall(fs.SetWidth, fs, lay.w)
				end
			end
			if fs.SetHeight and fs.GetHeight then
				local hok, h = pcall(fs.GetHeight, fs)
				if hok and type(h) == "number" and math.abs(h - lay.h) > 1 then
					pcall(fs.SetHeight, fs, lay.h)
				end
			end
		end
		return
	end
	if mode ~= "manual" then return end
	local width
	if fs.GetWidth then
		local ok, w = pcall(fs.GetWidth, fs)
		if ok and type(w) == "number" and not isSecret(w) then width = w end
	end
	local layout = layoutOf(fs)
	-- Heal a client-reset wrap state (healWrapState) before the
	-- guards below: an ellipsised visual under a healed wrapping
	-- state must rewrap to its next line, never stay cut to one
	-- (tip expand arrow showed nothing, 2026-12-19).
	local curWrap, curMax = readWrapState(fs)
	local healedWrap, healedMax = healWrapState(fs, curWrap, curMax)
	local ellipsisedVisual = entry.visual
		and entry.visual:find("\226\128\166", 1, true)
		and not (entry.logical or ""):find("\226\128\166", 1, true)
	local forceRewrap = ellipsisedVisual and healedWrap
		and (healedWrap ~= curWrap or healedMax ~= curMax) or false
	if healedWrap ~= curWrap or healedMax ~= curMax then
		layout = layoutOf(fs)
	end
	-- Hysteresis: autosize boxes breathe a few px between the full
	-- and ellipsised visual; rewrapping on every breath is the
	-- flicker loop. Small width moves keep the settled visual.
	if not forceRewrap and layout ~= entry.layout and width and entry.width and entry.width > 0
		and math.abs(width - entry.width) <= math.max(12, entry.width * 0.12)
		and layoutRest(layout) == layoutRest(entry.layout)
		and (width >= entry.width or visualFits(fs, entry.visual, width)) then
		entry.layout = layout
		return
	end
	if layout == entry.layout and not forceRewrap then
		-- Same layout, but the client ellipsises the drawn line
		-- (reserve/anchor settled without a layout change we read):
		-- one narrower rewrap, not a loop on every layout call.
		local trunc = false
		if fs.IsTruncated and not entry.truncRetried then
			local ok, tr = pcall(fs.IsTruncated, fs)
			trunc = ok and tr == true
		end
		-- An ellipsised visual on a wrapping string is our own
		-- one-line cut from a reset state, not upstream's limit:
		-- rewrap it full once (tip expand, 2026-12-19).
		if ellipsisedVisual and healedWrap and not entry.truncRetried then
			trunc = true
		end
		if not trunc then return end
		entry.truncRetried = true
		-- Narrow from where we already were, never restart at 1.
		busy[fs] = true
		local rok = pcall(function()
			local applied, factor = applyVisual(fs, entry.logical,
				(entry.factor or 1) * 0.9)
			if applied then
				entry.factor = factor
				if fs.GetText then
					local vok, v = pcall(fs.GetText, fs)
					if vok and type(v) == "string" then entry.visual = v end
				end
				entry.layout = layoutOf(fs)
			end
		end)
		busy[fs] = nil
		return
	end
	-- Exact-fit guard: upstream shrinks a string to its measured width
	-- (own tooltip, compact rows, tabs); if every visual line already
	-- fits the new width, keep it -- re-wrapping at width-2 would add
	-- a line after the parent allocated height for the old count.
	-- Never exact-fit-keep an ellipsised visual: it was truncated at
	-- an earlier layout (pooled row still single-line / narrower),
	-- and the settled wrap/maxLines may now hold the full text.
	local ellipsised = entry.visual
		and entry.visual:find("\226\128\166", 1, true)
		and not (entry.logical or ""):find("\226\128\166", 1, true)
	-- A client-truncated visual is not an exact fit either: the box
	-- settled narrower than the drawn line (While-here row wrapped by
	-- the client in visual order, quest-name tail on top). Rewrap.
	-- An ellipsised visual only earns a rewrap when the box really
	-- grew; otherwise every SetPoint/SetWidth hook re-ran factor 1,
	-- showed full text, autosize shrank, and it ellipsised again.
	if not forceRewrap and ellipsised and width and entry.width and entry.width > 0
		and layoutRest(layout) == layoutRest(entry.layout)
		and width <= entry.width + math.max(20, entry.width * 0.15) then
		entry.layout = layout
		return
	end
	local clientTrunc = false
	if fs.IsTruncated then
		local ok, tr = pcall(fs.IsTruncated, fs)
		clientTrunc = ok and tr == true
	end
	if width and width >= 12 and entry.visual and not ellipsised
		and not clientTrunc
		and (not entry.width or width < entry.width) then
		local fkey, size = fontKeyOf(fs)
		local fits = true
		for line in (entry.visual .. "\n"):gmatch("([^\n]*)\n") do
			if line ~= "" and line ~= " "
				and measureWidth(fs, line, fkey, size, true) > (width - 1) * 0.96 then
				fits = false
				break
			end
		end
		if fits then entry.layout = layout return end
	end
	busy[fs] = true
	local ok, err = pcall(function()
		if fs.IsForbidden then
			local fok, forbidden = pcall(fs.IsForbidden, fs)
			if fok and forbidden then return end
		end
		ensureFont(fs, entry.logical)
		local wrapKey = wrapKeyOf(fs)
		local _, factor = applyVisual(fs, entry.logical,
			(width and entry.width and width <= entry.width
				and entry.wrapKey == wrapKey)
				and entry.factor or nil)
		if factor then entry.factor = factor end
		entry.wrapKey = wrapKey
		entry.width, entry.fkey = width, fontKeyOf(fs)
		entry.layout = layoutOf(fs) -- after apply: autosize may have moved
		if fs.GetText then
			local vok, v = pcall(fs.GetText, fs)
			if vok and type(v) == "string" then entry.visual = v end
		end
	end)
	busy[fs] = nil
	if not ok and PolestarFarsiDB and PolestarFarsiDB.debug then
		printLine("خطای ری‌فلو:", tostring(err))
	end
end

local function installHook()
	if hookInstalled or not hooksecurefunc or not CreateFrame then return end
	local ok, index = pcall(function()
		local frame = CreateFrame("Frame")
		local fs = frame:CreateFontString()
		local mt = getmetatable(fs)
		return mt and mt.__index
	end)
	if not ok or type(index) ~= "table" or type(index.SetText) ~= "function" then return end
	if not pcall(hooksecurefunc, index, "SetText", onSetText) then return end
	hookInstalled = true
	if type(index.SetFormattedText) == "function" then
		pcall(hooksecurefunc, index, "SetFormattedText", onSetText)
	end
	if type(index.SetWidth) == "function" then
		pcall(hooksecurefunc, index, "SetWidth", reflow)
	end
	if type(index.SetFont) == "function" then
		pcall(hooksecurefunc, index, "SetFont", reflow)
	end
	if type(index.SetFontObject) == "function" then
		-- A font object set after the text resets the face wholesale.
		pcall(hooksecurefunc, index, "SetFontObject", reflow)
	end
	-- Wrap setters: record upstream's intent (no getters on this
	-- client, see readWrapState), then reflow at the new state.
	for method, field in pairs({ SetWordWrap = "wordWrap",
		SetMaxLines = "maxLines", SetNonSpaceWrap = "nonSpaceWrap" }) do
		if type(index[method]) == "function" then
			pcall(hooksecurefunc, index, method, onWrapSetter(field))
		end
	end
	-- Layout set after text (pooled rows flip anchors/spacing):
	-- reflow at the settled state instead of client-wrapping visual lines.
	for _, method in ipairs({ "SetSize", "SetPoint",
		"ClearAllPoints", "SetAllPoints", "SetParent", "SetHeight",
		"SetScale", "SetJustifyH", "SetJustifyV" }) do
		if type(index[method]) == "function" then
			pcall(hooksecurefunc, index, method, reflow)
		end
	end
end

-- Per-instance hooks (WoWFA Zones/GameUI pattern). Upstream Theme.Font
-- hooksecurefuncs SetText on each font string instance; that instance
-- field shadows the shared method table, so strings registered before
-- this addon loaded never reached onSetText at all (reversed in game,
-- fine in tests which have no Theme.Font). Hooking the instance itself
-- wraps upstream's wrapper. Double delivery (instance + method table)
-- is harmless: the second pass sees shapedByFs visual identity.
local instanceHooked = setmetatable({}, { __mode = "k" })
local function installInstanceHook(fs)
	if not fs or instanceHooked[fs] or not hooksecurefunc then return end
	if type(fs) ~= "table" and type(fs) ~= "userdata" then return end
	instanceHooked[fs] = true
	pcall(hooksecurefunc, fs, "SetText", onSetText)
	pcall(hooksecurefunc, fs, "SetFormattedText", onSetText)
	-- Wrap setters and layout on the instance too: the method-table
	-- hook alone misses strings whose instance fields shadow it,
	-- and a missed SetWordWrap is the tip that never expands.
	-- Double delivery (instance + method table) is harmless: the
	-- second reflow sees the settled layout and returns.
	for method, field in pairs({ SetWordWrap = "wordWrap",
		SetMaxLines = "maxLines", SetNonSpaceWrap = "nonSpaceWrap" }) do
		pcall(hooksecurefunc, fs, method, onWrapSetter(field))
	end
	for _, method in ipairs({ "SetWidth", "SetFont", "SetFontObject",
		"SetSize", "SetPoint", "ClearAllPoints",
		"SetAllPoints", "SetParent", "SetHeight", "SetScale",
		"SetJustifyH", "SetJustifyV" }) do
		pcall(hooksecurefunc, fs, method, reflow)
	end
end

---------------------------------------------------------------------------
-- Tooltip lines, rewritten from scratch (0.1.50, Mohammad 2026-12-20:
-- "take the addon and work on it properly from the start, fix every
-- defect"). The 0.1.41-0.1.49 patches each fixed one screenshot and
-- broke the next because layout was decided per line, per call, from
-- stale client boxes, then patched up afterwards (stretch pass, frame
-- pass, re-Show pass, sig guard). This engine decides the WHOLE
-- tooltip in one deterministic pass and then only re-asserts it:
--
--   1. Scope. Item tooltips: upstream's item additions stay
--      deregistered (patchTooltipEntryPoints), and the item lines
--      are never touched; only logical-Persian quest-section
--      lines there are shaped in place (0.1.58).
--      English and WoWFA presentation lines are never modified.
--      Only logical Persian -- which can only be this pack's -- is
--      shaped, plus restoring a pooled line we ourselves touched
--      when it is reused for English.
--   2. Measure first, from the text alone. Before Show the frame
--      width is the previous tooltip's and a pooled line's box is
--      whatever it last showed; logical Persian in the game face
--      measures narrow (.notdef), so any layout read from the
--      client column-breaks. Natural widths are measured shaped,
--      in Vazirmatn, before anything is set.
--   3. One content width for the tooltip, like upstream: the
--      widest line total (double lines count both halves plus the
--      gap), Persian wrapping at a readable cap instead of widening
--      forever, English widening the frame as it does upstream.
--      Every single Persian line gets that full width as its box
--      and RIGHT justify, so all right edges sit on the frame's
--      right edge -- orderly Persian, mirroring upstream's aligned
--      left edges. Double-line halves keep upstream's places.
--   4. Frame sized exactly once per pass to content + padding,
--      height to the summed line boxes. Show() only re-asserts
--      that size (the client re-sizes from game-face widths at
--      Show and shrinks under our boxes); it never re-shapes, so
--      no flicker loop and no re-Show unless a shown tooltip's
--      lines really changed under it.
--   5. Pooled lines give everything back on ClearLines/SetOwner
--      (font, justify, spacing, width, height, wrap state), so the
--      next owner's tooltip is exactly the game's own.
--
-- GameTooltip:AddLine/AddDoubleLine/SetText set their line font
-- strings inside the client, never through the Lua SetText method,
-- so the FontString hook never sees these lines; the tooltip method
-- table is post-hooked and the whole tooltip is laid out after each
-- call, before the owner Shows it.
---------------------------------------------------------------------------

local installTooltipHook, patchTooltipEntryPoints
local fixTooltip -- also exposed on PolestarFarsi, outside the block
do
local tipBusy = setmetatable({}, { __mode = "k" })
-- tip -> { n, frameW, frameH } the size we decided, re-asserted at Show.
local tipState = setmetatable({}, { __mode = "k" })

local TIP_SINGLE_W = 280 -- a single Persian line wraps here, like upstream wrap lines
local TIP_DOUBLE_W = 340 -- a double line total wraps here
local TIP_GAP = 24 -- between double-line halves, as the client leaves
local TIP_HALF_MIN = 130 -- a Persian half never wraps narrower
local TIP_PAD = 20 -- frame padding around the content, both axes

local function tipText(fs)
	if not fs or not fs.GetText then return nil end
	if fs.IsForbidden then
		local ok, forbidden = pcall(fs.IsForbidden, fs)
		if ok and forbidden then return nil end
	end
	local ok, text = pcall(fs.GetText, fs)
	if not ok or type(text) ~= "string" or isSecret(text) then return nil end
	return text
end

local function tipShown(fs)
	if not fs then return false end
	if not fs.IsShown then return true end
	local ok, shown = pcall(fs.IsShown, fs)
	return not ok or shown ~= false
end

-- One half of one line, classified and measured from its text alone.
-- kind: "logical" (ours to shape), "presentation" (already shaped),
-- "english" (never touched), or nil (empty/hidden/missing half).
local function tipHalf(tip, fs, lite)
	if not fs or not tipShown(fs) then return nil end
	local text = tipText(fs)
	if not text or text == "" then return nil end
	-- Recorder panel's Close tooltip: known English, translated then
	-- shaped like any Persian line.
	if mode ~= "off" and not hasArabicScript(text) and tip.GetOwner then
		local ok, owner = pcall(tip.GetOwner, tip)
		if ok and owner and inRecorderPanel(owner) then
			local rec = translateKnown(text, RECORDER_KEYS)
			if rec ~= text then text = rec end
		end
	end
	local half = { fs = fs, text = text }
	if hasLogical(text) and not hasPresentation(text) then
		half.kind = "logical"
		half.text = normalizeText(text)
		ensureFont(fs, half.text)
	elseif hasPresentation(text) then
		half.kind = "presentation"
	else
		half.kind = "english"
	end
	local fkey, size = fontKeyOf(fs)
	half.fkey, half.size = fkey, size
	local measured = 0
	if half.kind == "logical" then
		for _, para in ipairs(paragraphsOf(half.text)) do
			if para ~= "" then
				measured = math.max(measured,
					measureWidth(fs, para, fkey, size))
			end
		end
	elseif not lite then
		for line in (text .. "\n"):gmatch("([^\n]*)\n") do
			if line ~= "" then
				measured = math.max(measured,
					measureWidth(fs, line, fkey, size, true))
			end
		end
		-- A line we already sized keeps its box width in the total,
		-- even if the text now measures narrower.
		local lay = tipOrigLayout.layout[fs]
		local had = lay and (lay.textW or lay.w)
		if had and had > measured then measured = had end
	end
	half.natural = math.ceil(measured)
	return half
end

local function tipSaveOrig(fs)
	if tipOrigLayout[fs] ~= nil then return end
	local ow, oh
	if fs.GetWidth then
		local ok, w = pcall(fs.GetWidth, fs)
		if ok and type(w) == "number" and not isSecret(w) then ow = w end
	end
	if fs.GetHeight then
		local ok, h = pcall(fs.GetHeight, fs)
		if ok and type(h) == "number" and not isSecret(h) then oh = h end
	end
	local owr, oml, onsw = readWrapState(fs)
	tipOrigLayout[fs] = { ow, owr, oh, onsw, oml }
end

local function tipLineHeight(fs, size, visual)
	local lines = 0
	for _ in (visual .. "\n"):gmatch("([^\n]*)\n") do lines = lines + 1 end
	if lines < 1 then lines = 1 end
	local lineH = (size or 12) * 1.3
	if fs.GetLineHeight then
		local ok, lh = pcall(fs.GetLineHeight, fs)
		if ok and type(lh) == "number" and not isSecret(lh) and lh > 0 then
			lineH = lh
		end
	end
	local spacing = 0
	if fs.GetSpacing then
		local ok, sp = pcall(fs.GetSpacing, fs)
		if ok and type(sp) == "number" and not isSecret(sp) and sp > 0 then
			spacing = sp
		end
	end
	return math.ceil(lines * lineH + (lines - 1) * spacing), lines
end

local function tipNum(obj, method)
	if not obj or type(obj[method]) ~= "function" then return nil end
	local ok, v = pcall(obj[method], obj)
	if ok and type(v) == "number" and not isSecret(v) then return v end
	return nil
end

-- ---------------------------------------------------------------------
-- Right-to-left rows. A double line in a Persian tooltip reads label on
-- the RIGHT, value on the LEFT. The client places a right half from the
-- widths IT measured, not from the frame we size, so values floated in
-- the middle or hung outside the frame (2026-12-28 screenshots). We
-- anchor the right half to the left half's box instead: both then sit
-- inside one box of the content width.
-- ---------------------------------------------------------------------
tipOrigLayout.anchor = setmetatable({}, { __mode = "k" })
tipOrigLayout.mirrored = setmetatable({}, { __mode = "k" })

local function tipAnchorLeft(fs, leftFs)
	if not (fs.ClearAllPoints and fs.SetPoint) then return end
	if not tipOrigLayout.anchor[fs] then
		local saved = { left = leftFs }
		local count = tipNum(fs, "GetNumPoints") or 0
		for i = 1, count do
			local got = { pcall(fs.GetPoint, fs, i) }
			if got[1] and got[2] then
				saved[#saved + 1] = { got[2], got[3], got[4], got[5], got[6] }
			end
		end
		tipOrigLayout.anchor[fs] = saved
	end
	pcall(fs.ClearAllPoints, fs)
	pcall(fs.SetPoint, fs, "TOPLEFT", leftFs, "TOPLEFT", 0, 0)
end

tipOrigLayout.restoreAnchor = function(fs)
	tipOrigLayout.mirrored[fs] = nil
	local saved = tipOrigLayout.anchor[fs]
	if not saved then return end
	tipOrigLayout.anchor[fs] = nil
	pcall(fs.ClearAllPoints, fs)
	if #saved == 0 then
		-- GameTooltipTemplate's own anchor for a right half.
		pcall(fs.SetPoint, fs, "RIGHT", saved.left, "LEFT", 40, 0)
		return
	end
	for _, p in ipairs(saved) do
		if p[2] ~= nil then
			pcall(fs.SetPoint, fs, p[1], p[2], p[3], p[4] or 0, p[5] or 0)
		else
			pcall(fs.SetPoint, fs, p[1], p[4] or 0, p[5] or 0)
		end
	end
end

local function tipJustify(fs, want)
	if not (fs.GetJustifyH and fs.SetJustifyH) then return end
	local ok, cur = pcall(fs.GetJustifyH, fs)
	if ok and cur ~= want then
		if origJustify[fs] == nil then origJustify[fs] = cur end
		pcall(fs.SetJustifyH, fs, want)
	end
end

-- The left half of a mirrored row (or a single English line of a
-- Persian tooltip): a box of the whole content width, text on the right.
local function tipStretchRight(tip, half, width)
	local fs = half.fs
	touchedTooltipFs[fs] = tip
	tipOrigLayout.mirrored[fs] = true
	tipOrigLayout.leftLabel[fs] = nil
	tipJustify(fs, "RIGHT")
	local lay = tipOrigLayout.layout[fs]
	if lay then
		lay.textW = lay.textW or half.natural
		lay.w = width
	else
		tipSaveOrig(fs)
	end
	half.boxW = width
	if fs.SetWidth then pcall(fs.SetWidth, fs, width) end
end

local function tipMirrorRow(tip, l, r, width)
	tipStretchRight(tip, l, width)
	local fs = r.fs
	touchedTooltipFs[fs] = tip
	tipOrigLayout.mirrored[fs] = true
	tipOrigLayout.leftLabel[fs] = nil
	tipJustify(fs, r.kind == "english" and "LEFT" or "RIGHT")
	tipAnchorLeft(fs, l.fs)
end

-- Shape one logical half at wrapW and box it at boxW. Returns height.
local function tipShapeHalf(tip, half, wrapW, boxW, leftDouble)
	local fs = half.fs
	tooltipFs[fs] = true
	touchedTooltipFs[fs] = tip
	tipSaveOrig(fs)
	ensureFont(fs, half.text)
	-- Justify is decided after shaping (below): a single-line left
	-- half of a double line is a label (کوئست / مکان / لول) and must
	-- hug the frame's LEFT edge like the English NPC label, or the
	-- labels start at a different x on every row (Mohammad
	-- 2026-12-21 screenshot). Everything else hugs RIGHT.
	-- Full text always: no pooled maxLines cap, word wrap on,
	-- non-space wrap off (a long English name inside the Persian
	-- line must not break mid-word).
	if fs.SetWordWrap then pcall(fs.SetWordWrap, fs, true) end
	if fs.SetNonSpaceWrap then pcall(fs.SetNonSpaceWrap, fs, false) end
	if fs.SetMaxLines then pcall(fs.SetMaxLines, fs, 0) end
	recordWrapState(fs, "wordWrap", true)
	recordWrapState(fs, "maxLines", 0)
	recordWrapState(fs, "nonSpaceWrap", false)
	if fs.SetWidth then pcall(fs.SetWidth, fs, wrapW) end
	-- Through the FontString hook at our width, never the stale box.
	tipOrigLayout.pending[fs] = wrapW
	pcall(fs.SetText, fs, half.text)
	tipOrigLayout.pending[fs] = nil
	local visual = tipText(fs) or half.text
	if fs.GetJustifyH and fs.SetJustifyH then
		local want = (leftDouble and not visual:find("\n", 1, true))
			and "LEFT" or "RIGHT"
		tipOrigLayout.leftLabel[fs] = want == "LEFT" or nil
		local ok, cur = pcall(fs.GetJustifyH, fs)
		if ok and cur ~= want then
			if origJustify[fs] == nil then origJustify[fs] = cur end
			pcall(fs.SetJustifyH, fs, want)
		end
	end
	-- The box must hold the widest visual line even when it beats
	-- the allocation (unbreakable word, item name, icon): widen,
	-- never spill past the frame edge.
	local visualW = 0
	for line in (visual .. "\n"):gmatch("([^\n]*)\n") do
		if line ~= "" and line ~= " " then
			visualW = math.max(visualW,
				measureWidth(fs, line, half.fkey, half.size, true))
		end
	end
	-- The measuring string does not share the line's effective scale,
	-- so it can read a few px narrow and the client then ellipsises
	-- the line ("... تب راست‌کلیک کن", 2026-12-28). Ask the live line
	-- too and leave a margin.
	if not visual:find("\n", 1, true) then
		local live = tipNum(fs, "GetUnboundedStringWidth")
		if live and live > visualW then visualW = live end
	end
	boxW = math.max(boxW, math.ceil(visualW * 1.04) + 6)
	-- Visual lines are pre-wrapped; wordWrap off so a later client
	-- font/box change cannot re-wrap presentation order scrambled.
	if fs.SetWordWrap then pcall(fs.SetWordWrap, fs, false) end
	recordWrapState(fs, "wordWrap", false)
	local boxH = tipLineHeight(fs, half.size, visual)
	tipOrigLayout.layout[fs] = { w = boxW, h = boxH }
	if fs.SetWidth then pcall(fs.SetWidth, fs, boxW) end
	if fs.SetHeight then pcall(fs.SetHeight, fs, boxH) end
	half.boxW, half.boxH = boxW, boxH
	return boxH
end

-- An already-shaped half that is ours: keep its box, stretched to
-- the shared content width when it is a single line. Foreign
-- presentation text (WoWFA) is left completely alone.
local function tipPresentationHalf(tip, half, boxW, leftDouble)
	local fs = half.fs
	local lay = tipOrigLayout.layout[fs]
	if not lay and not touchedTooltipFs[fs] then
		-- A Polestar-owned tooltip's shaped line still needs the
		-- face; a foreign owner's shaped line is WoWFA's, hands-off.
		local owned = false
		if tip.GetOwner then
			local ok, owner = pcall(tip.GetOwner, tip)
			owned = ok and owner ~= nil and isOwned(owner)
		end
		if not owned then return nil end
	end
	tooltipFs[fs] = true
	touchedTooltipFs[fs] = tip
	ensureFont(fs, half.text)
	if fs.GetJustifyH and fs.SetJustifyH then
		local want = (leftDouble and not half.text:find("\n", 1, true))
			and "LEFT" or "RIGHT"
		tipOrigLayout.leftLabel[fs] = want == "LEFT" or nil
		local ok, cur = pcall(fs.GetJustifyH, fs)
		if ok and cur ~= want then
			if origJustify[fs] == nil then origJustify[fs] = cur end
			pcall(fs.SetJustifyH, fs, want)
		end
	end
	if not lay then
		local h = tipLineHeight(fs, half.size, half.text)
		lay = { w = math.max(half.natural, 1), h = h }
		tipOrigLayout.layout[fs] = lay
	end
	if boxW and boxW > lay.w then lay.w = boxW end
	if fs.SetWordWrap then pcall(fs.SetWordWrap, fs, false) end
	recordWrapState(fs, "wordWrap", false)
	if fs.SetMaxLines then pcall(fs.SetMaxLines, fs, 0) end
	if fs.SetWidth then pcall(fs.SetWidth, fs, lay.w) end
	if fs.SetHeight then pcall(fs.SetHeight, fs, lay.h) end
	half.boxW, half.boxH = lay.w, lay.h
	return lay.h
end

local function tipHalfHeight(half)
	if not half then return 0 end
	if half.boxH then return half.boxH end
	local fs = half.fs
	if fs.GetHeight then
		local ok, h = pcall(fs.GetHeight, fs)
		if ok and type(h) == "number" and not isSecret(h) and h > 0 then
			return h
		end
	end
	return tipLineHeight(fs, half.size, half.text)
end

-- ---------------------------------------------------------------------
-- Geometry helpers (0.1.52). The frame size we compute can still be
-- short of what the client really laid out (line gaps, wrapped
-- English, client re-size at Show). After a pass, our own lines are
-- measured in real screen coordinates and the frame only ever GROWS to
-- hold them, so no Persian text can sit outside the tooltip box.
-- ---------------------------------------------------------------------
local TIP_LINE_GAP = 2 -- the client's gap between tooltip lines
local TIP_EDGE = 10 -- the client's padding between line and frame edge
local GAME_TIP_W = 250 -- a Persian line in a game tooltip wraps here at most


local function tipGrowToFit(tip, list)
	local tl, tt = tipNum(tip, "GetLeft"), tipNum(tip, "GetTop")
	local w, h = tipNum(tip, "GetWidth"), tipNum(tip, "GetHeight")
	if not (tl and tt and w and h) then return end
	local needW, needH = 0, 0
	for _, fs in ipairs(list) do
		local r, b = tipNum(fs, "GetRight"), tipNum(fs, "GetBottom")
		if r then needW = math.max(needW, r - tl + TIP_EDGE) end
		if b then needH = math.max(needH, tt - b + TIP_EDGE) end
	end
	-- Anchors we cannot trust (nothing laid out yet) give absurd
	-- numbers; only believe a modest overflow.
	if needW > w + 1 and needW < w + 400 and tip.SetWidth then
		pcall(tip.SetWidth, tip, math.ceil(needW))
	end
	if needH > h + 1 and needH < h + 400 and tip.SetHeight then
		pcall(tip.SetHeight, tip, math.ceil(needH))
	end
end

-- Our touched, shaped lines of this tooltip.
local function tipOursOf(tip, name, n)
	local list = {}
	for i = 1, n do
		for _, side in ipairs({ "Left", "Right" }) do
			local fs = _G[name .. "Text" .. side .. i]
			if fs and touchedTooltipFs[fs] == tip
				and tipOrigLayout.layout[fs] and tipShown(fs) then
				list[#list + 1] = fs
			end
		end
	end
	return list
end

local function tipNameLines(tip)
	local name, n
	if tip.GetName then
		local ok, got = pcall(tip.GetName, tip)
		if ok and type(got) == "string" and not isSecret(got) then name = got end
	end
	n = tipNum(tip, "NumLines")
	return name, n
end

-- ---------------------------------------------------------------------
-- Game tooltips (0.1.52, Mohammad 2026-12-21: "spell and talent
-- tooltips get interfered with"). A spell, talent, aura, action or
-- mount tooltip is the game's own: long wrapped English description
-- lines, its own width and height decisions. The whole-tooltip engine
-- below counted those description lines at their UNWRAPPED width and
-- sized the frame from that, then resized the frame by its own height
-- sum, which wrecked them. For these tooltips we now do the least
-- possible: only Polestar's own logical-Persian lines are shaped
-- (Vazirmatn, wrapped to the frame the client already built, RIGHT
-- justified, boxed to the frame's content width); every game line is
-- left exactly as the client set it, and the frame is never resized
-- except to GROW over an overflow of our own lines.
-- ---------------------------------------------------------------------
local gameFlag = setmetatable({}, { __mode = "k" })
-- Data types that keep the full engine (short single-purpose lines).
local FULL_ENGINE_TYPES = { Unit = true, Corpse = true, Object = true }

local function tipOwnedByUs(tip)
	if not tip.GetOwner then return false end
	local ok, owner = pcall(tip.GetOwner, tip)
	return ok and owner ~= nil and isOwned(owner) or false
end

local function tipDataTypeName(tip)
	if not tip.GetTooltipData then return nil end
	local ok, data = pcall(tip.GetTooltipData, tip)
	if not ok or type(data) ~= "table" then return nil end
	local tok, dt = pcall(function() return data.type end)
	if not tok or type(dt) ~= "number" then return nil end
	local T = Enum and Enum.TooltipDataType
	if type(T) == "table" then
		for k, v in pairs(T) do
			if v == dt then return k end
		end
	end
	return "Unknown"
end

local function tipGameMode(tip)
	if mode == "off" then return false end
	if tipOwnedByUs(tip) then return false end
	if gameFlag[tip] then return true end
	local dt = tipDataTypeName(tip)
	if dt then return not FULL_ENGINE_TYPES[dt] end
	if tip.GetSpell then
		local ok, spellName, spellId = pcall(tip.GetSpell, tip)
		if ok and (spellName ~= nil or spellId ~= nil) then return true end
	end
	return false
end

local function fixGameTip(tip, name, n)
	if not name or not n or n < 1 then return end
	if tip.IsForbidden then
		local ok, forbidden = pcall(tip.IsForbidden, tip)
		if ok and forbidden then return end
	end
	tipBusy[tip] = true
	local ok, err = pcall(function()
		local shown = false
		if tip.IsShown then
			local sok, s = pcall(tip.IsShown, tip)
			shown = sok and s and true or false
		end
		local frameW = shown and tipNum(tip, "GetWidth") or nil
		if frameW and frameW <= 0 then frameW = nil end
		local changed = false
		for i = 1, n do
			local lfs = _G[name .. "TextLeft" .. i]
			local rfs = _G[name .. "TextRight" .. i]
			-- Only a double line needs its English half measured.
			local double = false
			if rfs and tipShown(rfs) then
				local rt = tipText(rfs)
				double = rt ~= nil and rt ~= ""
			end
			local l = tipHalf(tip, lfs, not double)
			local r = tipHalf(tip, rfs, not double)
			for _, pair in ipairs({ { l, r }, { r, l } }) do
				local half, other = pair[1], pair[2]
				if half and half.kind == "english"
					and touchedTooltipFs[half.fs] == tip then
					-- Pooled line we shaped earlier, reused for the
					-- game's own text: give it back.
					touchedTooltipFs[half.fs] = nil
					restorePooled(half.fs)
				elseif half and half.kind == "logical" then
					local avail = frameW and (frameW - TIP_PAD) or nil
					local natural = math.max(half.natural, 1)
					local wrapW
					if other then
						local room = (avail or GAME_TIP_W)
							- (other.natural or 0) - TIP_GAP
						room = math.max(TIP_HALF_MIN, room)
						wrapW = natural <= room and natural * 1.1 + 8 or room
					else
						local target = (avail and avail >= 200) and avail
							or math.min(natural, GAME_TIP_W)
						wrapW = natural <= target and natural * 1.1 + 8 or target
					end
					-- Minimal box (widest visual line); widened to the
					-- frame's content width once the client has sized it.
					tipShapeHalf(tip, half, wrapW, 1, half == l and other ~= nil)
					local lay = tipOrigLayout.layout[half.fs]
					if lay then
						lay.single = not other
						lay.min = lay.w
					end
					changed = true
				end
			end
		end
		-- The client laid the frame out from the logical text; make it
		-- lay out again from the shaped lines (guarded: no recursion).
		if changed and shown and tip.Show then pcall(tip.Show, tip) end
		local fw = tipNum(tip, "GetWidth")
		local mine = tipOursOf(tip, name, n)
		for _, fs in ipairs(mine) do
			local lay = tipOrigLayout.layout[fs]
			if lay and lay.single and fw and fw > TIP_PAD then
				local target = math.max(lay.min or lay.w, fw - TIP_PAD)
				if target ~= lay.w then
					lay.w = target
					if fs.SetWidth then pcall(fs.SetWidth, fs, target) end
				end
			end
		end
		tipGrowToFit(tip, mine)
	end)
	tipBusy[tip] = nil
	if not ok and PolestarFarsiDB and PolestarFarsiDB.debug then
		printLine("خطای تول‌تیپ:", tostring(err))
	end
end


-- ---------------------------------------------------------------------
-- Foreign tooltips (0.1.53 regression fix, Mohammad 2026-12-21:
-- "it still affects item tooltips, makes everything disappear, spell
-- and talent tooltips are all broken; the last CurseForge release
-- does not do this"). The 0.1.50 whole-tooltip engine and the 0.1.52
-- game-tooltip pass both resized frames / boxed pooled lines on
-- tooltips the game owns, and tooltip-type detection cannot be
-- trusted on this client to keep them out. So the engine now runs
-- ONLY on tooltips Polestar itself owns/builds. Every other tooltip
-- (item, spell, talent, aura, unit, action -- whoever owns it) gets
-- exactly the 0.1.40 CurseForge behaviour below: logical-Persian
-- lines shaped in place, English and WoWFA presentation lines
-- untouched, no frame width/height ever set by us, no line box
-- height, no Show hook. Item tooltips additionally return first
-- whenever they can be detected, and Polestar's own lines never
-- land on them (patchTooltipEntryPoints).
-- ---------------------------------------------------------------------
local function legacyWrapWidth(tip, rightFs)
	local w = 220
	if tip.GetWidth then
		local ok, tw = pcall(tip.GetWidth, tip)
		if ok and type(tw) == "number" and not isSecret(tw) and tw >= 80 then
			w = tw - 30
		end
	end
	if rightFs and rightFs.GetUnboundedStringWidth then
		local ok, rw = pcall(rightFs.GetUnboundedStringWidth, rightFs)
		if ok and type(rw) == "number" and not isSecret(rw) and rw > 0 then
			w = w - rw - 24
		end
	end
	if w < 24 then w = 24 end
	-- A hidden tooltip still reports the previous owner's width.
	local shown = false
	if tip.IsShown then
		local ok, v = pcall(tip.IsShown, tip)
		shown = ok and v and true or false
	end
	local cap = shown and 300 or GAME_TIP_W
	if w > cap then w = cap end
	return w
end

-- itemOnly (0.1.58): an item tooltip's quest section. Only
-- logical Persian -- which can only be this pack's -- is shaped
-- in place; English item lines are never restored/re-fonted and
-- WoWFA presentation lines are never touched, so the item part
-- of the tooltip stays exactly the game's own.
local function legacyTipLine(tip, fs, rightFs, leftDouble, itemOnly)
	if not fs then return false end
	if fs.IsForbidden then
		local ok, forbidden = pcall(fs.IsForbidden, fs)
		if ok and forbidden then return false end
	end
	if not fs.GetText then return false end
	local ok, text = pcall(fs.GetText, fs)
	if not ok or type(text) ~= "string" or isSecret(text) then return false end
	if itemOnly and not (hasLogical(text) and not hasPresentation(text)) then
		return false
	end
	if mode ~= "off" and text ~= "" and not hasArabicScript(text)
		and tip.GetOwner then
		local ook, owner = pcall(tip.GetOwner, tip)
		if ook and owner and inRecorderPanel(owner) then
			local rec = translateKnown(text, RECORDER_KEYS)
			if rec ~= text then
				pcall(fs.SetText, fs, rec)
				return true
			end
		end
	end
	if text == "" or mode == "off" or not hasArabicScript(text) then
		local had = shapedByFs[fs] or origJustify[fs] ~= nil or origFont[fs]
			or faSpacing[fs] ~= nil or tipOrigLayout[fs] or buttonOrigWidth[fs]
		if had then restorePooled(fs) end
		return had and true or false
	end
	if hasPresentation(text) and not hasLogical(text) then
		-- Presentation forms are WoWFA's (a Persian spell/talent/item
		-- description) unless this line is one we shaped. A line is
		-- flagged as a tooltip line of ours ONLY when it is ours: the
		-- flag makes every later SetWidth/SetFont/SetText on that
		-- pooled line re-font and re-space whatever Arabic text lands
		-- there next, WoWFA's game text included.
		local entry = shapedByFs[fs]
		if entry and entry.visual ~= text
			and not (entry.visual and entry.visual:find(text, 1, true)) then
			tooltipFs[fs] = true
			shapedByFs[fs] = nil
			restoreLayout(fs)
			ensureFont(fs, text)
			touchedTooltipFs[fs] = tip
			return true
		end
		local ours = entry ~= nil or touchedTooltipFs[fs] ~= nil
		if not ours and tip.GetOwner then
			local ook, owner = pcall(tip.GetOwner, tip)
			ours = ook and owner ~= nil and isOwned(owner)
		end
		if ours then
			tooltipFs[fs] = true
			ensureFont(fs, text)
			touchedTooltipFs[fs] = tip
			if leftDouble and not text:find("\n", 1, true)
				and fs.GetJustifyH and fs.SetJustifyH then
				tipOrigLayout.leftLabel[fs] = true
				local jok, cur = pcall(fs.GetJustifyH, fs)
				if jok and cur ~= "LEFT" then
					if origJustify[fs] == nil then origJustify[fs] = cur end
					pcall(fs.SetJustifyH, fs, "LEFT")
				end
			end
		end
		return false
	end
	if not hasLogical(text) then return false end
	tooltipFs[fs] = true
	text = normalizeText(text)
	ensureFont(fs, text)
	touchedTooltipFs[fs] = tip
	local wrapW = legacyWrapWidth(tip, rightFs)
	local fkey, size = fontKeyOf(fs)
	local pendingW
	-- Item lines always take the wrap box: a pooled line's stale
	-- narrow width otherwise ellipsises the shaped text to
	-- "Alt-click: ..." even when it fits the tooltip (0.1.58).
	if itemOnly or measureWidth(fs, text, fkey, size) > wrapW then
		if tipOrigLayout[fs] == nil then
			local ow, owr, onsw, oml
			if fs.GetWidth then
				local wok, w = pcall(fs.GetWidth, fs)
				if wok and type(w) == "number" and not isSecret(w) then ow = w end
			end
			owr, oml, onsw = readWrapState(fs)
			-- No height: this path never sets one, so none is restored.
			tipOrigLayout[fs] = { ow, owr, nil, onsw, oml }
		end
		if fs.SetWidth then pcall(fs.SetWidth, fs, wrapW) end
		if fs.SetWordWrap then pcall(fs.SetWordWrap, fs, true) end
		if fs.SetMaxLines then pcall(fs.SetMaxLines, fs, 0) end
		pendingW = wrapW
	end
	-- Shape at the width we chose, never the pooled line's stale box.
	tipOrigLayout.pending[fs] = pendingW
	pcall(fs.SetText, fs, text)
	tipOrigLayout.pending[fs] = nil
	if leftDouble and fs.GetJustifyH and fs.SetJustifyH then
		local visual = tipText(fs) or ""
		if not visual:find("\n", 1, true) then
			tipOrigLayout.leftLabel[fs] = true
			local jok, cur = pcall(fs.GetJustifyH, fs)
			if jok and cur ~= "LEFT" then
				if origJustify[fs] == nil then origJustify[fs] = cur end
				pcall(fs.SetJustifyH, fs, "LEFT")
			end
		end
	end
	return true
end

local function legacyFixTooltip(tip, fromLine, itemOnly)
	if tipBusy[tip] then return end
	tipBusy[tip] = true
	local changed = false
	local name, n
	pcall(function()
		if tip.IsForbidden then
			local ok, forbidden = pcall(tip.IsForbidden, tip)
			if ok and forbidden then return end
		end
		name, n = tipNameLines(tip)
		if name and n then
			for i = fromLine or 1, n do
				local left = _G[name .. "TextLeft" .. i]
				local right = _G[name .. "TextRight" .. i]
				local double = false
				if right and tipShown(right) then
					local rt = tipText(right)
					double = rt ~= nil and rt ~= ""
				end
				if legacyTipLine(tip, right, nil, false, itemOnly) then changed = true end
				if legacyTipLine(tip, left, double and right or nil, double, itemOnly) then
					changed = true
				end
			end
		elseif tip.GetRegions then
			local ok, regions = pcall(function() return { tip:GetRegions() } end)
			if ok and regions then
				for _, region in ipairs(regions) do
					local rok, kind = pcall(function()
						return region.GetObjectType and region:GetObjectType()
					end)
					if rok and kind == "FontString"
						and legacyTipLine(tip, region, nil, false, itemOnly) then
						changed = true
					end
				end
			end
		end
	end)
	tipBusy[tip] = nil
	-- 0.1.40: one re-Show of a shown tooltip whose lines we changed,
	-- so the client re-sizes it itself; at most once per line set.
	-- We never set the frame size ourselves here.
	local sig
	if changed and name and n then
		local parts = { n }
		for i = 1, n do
			local l = _G[name .. "TextLeft" .. i]
			parts[#parts + 1] = (l and l.GetText and select(2, pcall(l.GetText, l))) or ""
		end
		sig = table.concat(parts, "\0")
	end
	if changed and sig and tip._faIRShownSig == sig then changed = false end
	if changed and sig then tip._faIRShownSig = sig end
	if changed and tip.IsShown and tip.Show and tip.GetOwner then
		local sok, shown = pcall(tip.IsShown, tip)
		local ook, owner = pcall(tip.GetOwner, tip)
		if sok and shown and ook and owner ~= nil
			and not (tip.IsForbidden and tip:IsForbidden()) then
			pcall(tip.Show, tip)
		end
	end
	-- Grow only, and only for lines we shaped: nothing may stick out.
	-- Never on an item tooltip: its frame is the client's own; the
	-- re-Show above already lets the client re-size it.
	if not itemOnly and name and n and tipNum(tip, "GetWidth") then
		local ok, shown = pcall(function() return tip:IsShown() end)
		if ok and shown then
			local list = {}
			for i = 1, n do
				for _, side in ipairs({ "Left", "Right" }) do
					local fs = _G[name .. "Text" .. side .. i]
					if fs and touchedTooltipFs[fs] == tip and tipShown(fs) then
						list[#list + 1] = fs
					end
				end
			end
			tipGrowToFit(tip, list)
		end
	end
end

-- Lay out the whole tooltip in one pass. fromLine is accepted for
-- the entry-point wrappers but layout always covers every line:
-- content width is a property of the whole tooltip, and earlier
-- English lines count toward it without being touched.
function fixTooltip(tip, fromLine, ownScope)
	if type(tip) ~= "table" and type(tip) ~= "userdata" then return end
	if tipBusy[tip] then return end
	if tipOrigLayout.isItemTip(tip) then
		-- Item tooltip: the item lines are the game's own, but the
		-- quest section under them can carry logical Persian,
		-- which only this pack writes; left alone it drew as tofu
		-- boxes in the game face (Field Marshal's Log, Mohammad
		-- 2026-12-27). Shape only those lines, in place.
		if mode ~= "off" then legacyFixTooltip(tip, nil, true) end
		return
	end
	local name, n
	if tip.GetName then
		local ok, got = pcall(tip.GetName, tip)
		if ok and type(got) == "string" and not isSecret(got) then name = got end
	end
	if tip.NumLines then
		local ok, got = pcall(tip.NumLines, tip)
		if ok and type(got) == "number" and not isSecret(got) then n = got end
	end
	if not name or not n or n < 1 then return end
	if tip.IsForbidden then
		local ok, forbidden = pcall(tip.IsForbidden, tip)
		if ok and forbidden then return end
	end
	-- The whole-tooltip engine runs ONLY on Polestar's own tooltips
	-- (owner is a Polestar frame, or an entry point that builds one).
	-- Everything else -- item, spell, talent, aura, unit, action --
	-- gets the 0.1.40 line shaping above, whatever the tooltip-type
	-- detection says: that detection is exactly what failed in game.
	if not ownScope and not tipOwnedByUs(tip) then
		legacyFixTooltip(tip, fromLine)
		return
	end
	tipBusy[tip] = true
	local ok, err = pcall(function()
		-- Pass 1: classify and measure every half.
		local rows, anyOurs = {}, false
		local ownedTip = false
		if tip.GetOwner then
			local ok, owner = pcall(tip.GetOwner, tip)
			ownedTip = ok and owner ~= nil and isOwned(owner)
		end
		for i = 1, n do
			local left = tipHalf(tip, _G[name .. "TextLeft" .. i])
			local right = tipHalf(tip, _G[name .. "TextRight" .. i])
			-- A line WE shaped earlier in this same tooltip build
			-- (the SetText/AddLine hooks run the legacy pass first:
			-- a map pin's owner is foreign by ownership, so its
			-- title was shaped at the pooled tooltip's STALE width)
			-- must not be presentation-locked at that width. The
			-- stale box could be a narrow column, or narrower than
			-- the single visual line, which the client then cuts
			-- in visual order -- "..." at the visual right, the
			-- logical start lost (map target pin, Mohammad
			-- 2026-12-27: Persian title, "304 yd" under it).
			-- Re-shape it here from its stored logical text at
			-- this pass's real allocation. WoWFA presentation
			-- lines have no shapedByFs entry and stay untouched.
			for _, half in ipairs({ left, right }) do
				if half and half.kind == "presentation"
					and touchedTooltipFs[half.fs] == tip then
					local entry = shapedByFs[half.fs]
					if entry and entry.logical and entry.visual == half.text
						and hasLogical(entry.logical) then
						half.kind = "logical"
						half.text = normalizeText(entry.logical)
						ensureFont(half.fs, half.text)
						half.fkey, half.size = fontKeyOf(half.fs)
						local measured = 0
						for _, para in ipairs(paragraphsOf(half.text)) do
							if para ~= "" then
								measured = math.max(measured,
									measureWidth(half.fs, para,
										half.fkey, half.size))
							end
						end
						half.natural = math.ceil(measured)
					end
				end
			end
			rows[i] = { left = left, right = right }
			for _, half in ipairs({ left, right }) do
				if half and (half.kind == "logical"
					or (half.kind == "presentation" and ownedTip)
					or tipOrigLayout.layout[half.fs]
					or touchedTooltipFs[half.fs] == tip) then
					anyOurs = true
				end
			end
		end
		if mode == "off" then anyOurs = false end
		if not anyOurs then
			-- Nothing of ours here. Only give pooled lines back if
			-- we touched them for an earlier tooltip.
			for i = 1, n do
				for _, side in ipairs({ "Left", "Right" }) do
					local fs = _G[name .. "Text" .. side .. i]
					if fs and touchedTooltipFs[fs] == tip then
						touchedTooltipFs[fs] = nil
						restorePooled(fs)
					end
				end
			end
			tipState[tip] = nil
			return
		end
		-- Content width: widest line total, Persian capped.
		local contentW = 0
		for i = 1, n do
			local l, r = rows[i].left, rows[i].right
			local lw = l and l.natural or 0
			local rw = r and r.natural or 0
			local total
			if l and r then
				local englishW = (l.kind ~= "logical" and lw or 0)
					+ (r.kind ~= "logical" and rw or 0)
				local persian = l.kind == "logical" or r.kind == "logical"
				local cap = TIP_DOUBLE_W
				if persian and englishW > 0 then
					cap = math.max(cap, englishW + TIP_GAP + TIP_HALF_MIN)
				elseif not persian then
					cap = math.max(cap, lw + rw + TIP_GAP)
				end
				total = math.min(lw + rw + TIP_GAP, cap)
			elseif l then
				total = l.kind == "logical"
					and math.min(lw, TIP_SINGLE_W) or lw
			elseif r then
				total = r.kind == "logical"
					and math.min(rw, TIP_SINGLE_W) or rw
			else
				total = 0
			end
			contentW = math.max(contentW, total)
		end
		if contentW < 1 then contentW = 1 end
		-- Pass 2: shape/box our halves; English untouched, pooled
		-- English we once touched restored.
		local needH = 0
		for i = 1, n do
			local l, r = rows[i].left, rows[i].right
			for _, half in ipairs({ l, r }) do
				if half and half.kind == "english"
					and touchedTooltipFs[half.fs] == tip then
					touchedTooltipFs[half.fs] = nil
					restorePooled(half.fs)
				end
			end
			local function alloc(half, other)
				if not other then return contentW end
				local room = contentW - other.natural - TIP_GAP
				return math.max(TIP_HALF_MIN, room)
			end
			local function wrapFor(half, room)
				-- A line that fits its room must not wrap: buildVisual
				-- keeps a safety margin under the wrap width.
				if room >= half.natural then
					return half.natural * 1.1 + 8
				end
				return room
			end
			-- A double half's box is its own text (or its wrap room
			-- when the text is longer), never the whole room: alloc
			-- floors room at TIP_HALF_MIN, so boxing a short label
			-- (کوئست / لول) at room gave it a 130px box while the
			-- value's room was computed from the label's natural
			-- width -- the boxes summed past contentW, contentW
			-- grew, and every later row allocated from the grown
			-- width, ratcheting a many-row quest tooltip to a
			-- screen-wide frame (Mohammad 2026-12-27, 0.1.56: the
			-- re-shape made every label/value logical and exposed
			-- it; presentation halves had kept natural boxes).
			-- tipShapeHalf still widens the box to the widest
			-- visual line, so nothing spills.
			if l and l.kind == "logical" then
				local room = alloc(l, r)
				tipShapeHalf(tip, l, wrapFor(l, room),
					r and math.min(room, l.natural) or contentW, r ~= nil)
			elseif l and l.kind == "presentation" then
				tipPresentationHalf(tip, l, not r and contentW or nil, r ~= nil)
			end
			if r and r.kind == "logical" then
				local room = alloc(r, l)
				-- Right half hugs the frame's right edge by its own
				-- box; no need to stretch it across the gap.
				tipShapeHalf(tip, r, wrapFor(r, room),
					math.min(room, r.natural))
			elseif r and r.kind == "presentation" then
				tipPresentationHalf(tip, r, nil)
			end
			-- Actual totals can beat the plan (unbreakable visual
			-- line widened its box): the frame follows the boxes.
			local lw = l and (l.boxW or l.natural) or 0
			local rw = r and (r.boxW or r.natural) or 0
			local total = lw + (r and rw + TIP_GAP or 0)
			if total > contentW then contentW = total end
			needH = needH + math.max(tipHalfHeight(l), tipHalfHeight(r))
		end
		-- Single Persian lines stretch to the final content width
		-- (a later line may have widened it past the plan). A tooltip
		-- headed in Persian, or Polestar's own, reads right to left:
		-- English lines hug the right edge too and rows are mirrored.
		local head = rows[1].left
		local rtl = ownedTip or (head ~= nil and head.kind ~= "english")
		local mirrors = {}
		for i = 1, n do
			local l, r = rows[i].left, rows[i].right
			local rightFs = _G[name .. "TextRight" .. i]
			if rtl and l and r then
				tipMirrorRow(tip, l, r, contentW)
				mirrors[#mirrors + 1] = { r.fs, l.fs }
				-- The next line hangs under the LEFT half's box.
				local h = tipHalfHeight(r)
				if h > tipHalfHeight(l) and l.fs.SetHeight then
					local lay = tipOrigLayout.layout[l.fs]
					if lay then lay.h = h end
					pcall(l.fs.SetHeight, l.fs, h)
				end
			else
				if rightFs then tipOrigLayout.restoreAnchor(rightFs) end
				if l and not r and l.kind == "english" then
					if rtl then tipStretchRight(tip, l, contentW) end
				elseif l and not r and l.boxW then
					l.boxW = math.max(l.boxW, contentW)
					local lay = tipOrigLayout.layout[l.fs]
					if lay then
						lay.textW = lay.textW or l.natural
						lay.w = l.boxW
					end
					if l.fs.SetWidth then pcall(l.fs.SetWidth, l.fs, l.boxW) end
				end
			end
		end
		local frameW = math.ceil(contentW) + TIP_PAD
		-- The client leaves a gap between lines; without it the last
		-- lines hung out of the bottom of the frame.
		local frameH = math.ceil(needH) + (n - 1) * TIP_LINE_GAP + TIP_PAD
		local prev = tipState[tip]
		tipState[tip] = { n = n, frameW = frameW, frameH = frameH,
			mirrors = mirrors }
		if tip.SetWidth then pcall(tip.SetWidth, tip, frameW) end
		if tip.SetHeight then pcall(tip.SetHeight, tip, frameH) end
		-- A shown tooltip whose size really changed gets one
		-- re-Show so the client re-anchors it; Show only
		-- re-asserts the stored size, so this cannot loop.
		if tip.IsShown and tip.Show and tip.GetOwner
			and (not prev or prev.frameW ~= frameW
				or prev.frameH ~= frameH or prev.n ~= n) then
			local sok, shown = pcall(tip.IsShown, tip)
			local ook, owner = pcall(tip.GetOwner, tip)
			if sok and shown and ook and owner ~= nil then
				pcall(tip.Show, tip)
				-- The client re-sized during Show and the Show hook
				-- was busy-guarded out; assert the decided size again.
				if tip.SetWidth then pcall(tip.SetWidth, tip, frameW) end
				if tip.SetHeight then pcall(tip.SetHeight, tip, frameH) end
				for _, m in ipairs(mirrors) do tipAnchorLeft(m[1], m[2]) end
			end
		end
		-- Real coordinates now: grow the frame over any overflow.
		tipGrowToFit(tip, tipOursOf(tip, name, n))
	end)
	tipBusy[tip] = nil
	if not ok and PolestarFarsiDB and PolestarFarsiDB.debug then
		printLine("خطای تول‌تیپ:", tostring(err))
	end
end

-- Show: the client re-sizes the frame from game-face string widths
-- and can shrink it under our boxes. Re-assert the decided size
-- only; if lines were added since, lay out again instead.
local function fixTooltipShow(tip)
	if tipBusy[tip] or tipOrigLayout.isItemTip(tip) then return end
	-- Foreign tooltips: Show is the client's, untouched (0.1.40 had
	-- no Show hook; adding one is what shrank/clipped game tooltips).
	-- Only a tooltip our engine sized gets its size re-asserted.
	local state = tipState[tip]
	if not state then return end
	local n
	if tip.NumLines then
		local ok, got = pcall(tip.NumLines, tip)
		if ok and type(got) == "number" and not isSecret(got) then n = got end
	end
	if n ~= state.n then
		fixTooltip(tip)
		return
	end
	if tip.SetWidth then pcall(tip.SetWidth, tip, state.frameW) end
	if tip.SetHeight then pcall(tip.SetHeight, tip, state.frameH) end
	for _, m in ipairs(state.mirrors or {}) do tipAnchorLeft(m[1], m[2]) end
	local sname, sn = tipNameLines(tip)
	if sname and sn then tipGrowToFit(tip, tipOursOf(tip, sname, sn)) end
end

-- ClearLines/SetOwner: the pooled tooltip goes back to the game or
-- another addon. Restore every line we touched on it, so the next
-- owner's lines do not inherit Vazirmatn, RIGHT justify or our box.
-- Item tooltips: drop our state only, touch nothing -- restoring
-- stale pooled values there clipped the item description (0.1.48).
local function restoreTooltipLines(tip)
	-- Otherwise hovering the same thing twice skipped the re-Show and the
	-- frame stayed smaller than the shaped text.
	tip._faIRShownSig = nil
	tipState[tip] = nil
	gameFlag[tip] = nil
	local item = tipOrigLayout.isItemTip(tip)
	for fs, owner in pairs(touchedTooltipFs) do
		if owner == tip then
			touchedTooltipFs[fs] = nil
			tooltipFs[fs] = nil
			if item then
				tipOrigLayout.restoreAnchor(fs)
				shapedByFs[fs] = nil
				origJustify[fs] = nil
				origFont[fs] = nil
				faSpacing[fs] = nil
				origSpacing[fs] = nil
				tipOrigLayout[fs] = nil
				tipOrigLayout.layout[fs] = nil
				tipOrigLayout.pending[fs] = nil
				buttonOrigWidth[fs] = nil
			else
				restorePooled(fs)
			end
		end
	end
end

local tooltipHookInstalled = false
installTooltipHook = function()
	if tooltipHookInstalled or not hooksecurefunc then return end
	local tip = GameTooltip or ItemRefTooltip
	if not tip and CreateFrame then
		local ok, made = pcall(CreateFrame, "GameTooltip", nil, UIParent,
			"GameTooltipTemplate")
		if ok then tip = made end
	end
	if not tip then return end
	local ok, index = pcall(function()
		local mt = getmetatable(tip)
		return mt and mt.__index
	end)
	if not ok or type(index) ~= "table" then return end
	-- Content-scoped: fixTooltip returns untouched unless a line
	-- holds logical Persian (only this pack writes it) or a pooled
	-- line of ours needs restoring. Item tooltips return first.
	for _, method in ipairs({ "AddLine", "AddDoubleLine", "SetText", "AppendText" }) do
		if type(index[method]) == "function" then
			-- Discard the original args: the line text is not fromLine.
			pcall(hooksecurefunc, index, method, function(t) fixTooltip(t) end)
		end
	end
	if type(index.Show) == "function" then
		pcall(hooksecurefunc, index, "Show", fixTooltipShow)
	end
	-- Game-data setters flag the tooltip as the game's own (spell,
	-- talent, aura, action ...), a fallback for clients without
	-- tooltip data. Polestar's lines on it get minimal handling.
	for _, method in ipairs({ "SetSpell", "SetSpellByID", "SetSpellBookItem",
		"SetTalent", "SetPvpTalent", "SetAction", "SetUnitAura", "SetUnitBuff",
		"SetUnitDebuff", "SetPetAction", "SetShapeshift", "SetTrackingSpell",
		"SetMountBySpellID", "SetTotem", "SetTalentLink" }) do
		if type(index[method]) == "function" then
			pcall(hooksecurefunc, index, method, function(t) gameFlag[t] = true end)
		end
	end
	for _, method in ipairs({ "ClearLines", "SetOwner" }) do
		if type(index[method]) == "function" then
			pcall(hooksecurefunc, index, method, restoreTooltipLines)
		end
	end
	tooltipHookInstalled = true
end

-- Polestar's own tooltip entry points. Wrapping these scopes the
-- layout to tooltips Polestar itself builds, and -- critically --
-- keeps Polestar's lines off item tooltips entirely.
local entryPointsPatched = false
patchTooltipEntryPoints = function()
	local ns = Polestar
	if not ns then return end
	-- Item tooltips: upstream Polestar's own item additions (Gear,
	-- lookup, disenchant, keep, marks, quest leftovers, quest item
	-- lines) do not get added at all (Mohammad 2026-12-20).
	-- Deregister every known owner and make future registrations
	-- (settings toggles) no-ops. The item lines stay exactly the
	-- game's own; logical Persian in the quest section under them
	-- is shaped by fixTooltip's item pass (0.1.58).
	local Hooks0 = ns.Hooks
	if type(Hooks0) == "table" and type(Hooks0.ItemLines) == "function"
		and not Hooks0._faIRItemLinesOff then
		local origItemLines = Hooks0.ItemLines
		Hooks0._faIRItemLinesOff = true
		for _, owner in ipairs({ "Gear", "lookup", "disenchant",
			"keep", "marks", "quest-leftovers", "quests" }) do
			pcall(origItemLines, owner, nil)
		end
		Hooks0.ItemLines = function() return true end
	end
	if entryPointsPatched then return end
	entryPointsPatched = true
	local W = ns.Widgets
	if type(W) == "table" then
		if type(W.Tooltip) == "function" and not W._faIRTooltip then
			local orig = W.Tooltip
			W._faIRTooltip = true
			function W.Tooltip(...)
				local a, b, c = orig(...)
				if GameTooltip then fixTooltip(GameTooltip, 1, true) end
				return a, b, c
			end
		end
		if type(W.TooltipLines) == "function" and not W._faIRTooltipLines then
			local orig = W.TooltipLines
			W._faIRTooltipLines = true
			function W.TooltipLines(tip, lines)
				if tipOrigLayout.isItemTip(tip) then return end
				local before = tip.NumLines and select(2, pcall(tip.NumLines, tip)) or 0
				local a, b, c = orig(tip, lines)
				if tipOwnedByUs(tip) then fixTooltip(tip, nil, true)
				else fixTooltip(tip, (before or 0) + 1) end
				return a, b, c
			end
		end
	end
	local Hooks = ns.Hooks
	if type(Hooks) == "table" and type(Hooks.AddLine) == "function"
		and not Hooks._faIRAddLine then
		local orig = Hooks.AddLine
		Hooks._faIRAddLine = true
		function Hooks.AddLine(tooltip, ...)
			-- Polestar lines never land on an item tooltip.
			if tipOrigLayout.isItemTip(tooltip) then return end
			local before = tooltip.NumLines
				and select(2, pcall(tooltip.NumLines, tooltip)) or 0
			local a, b, c = orig(tooltip, ...)
			-- Only the line just added, and only in place: this lands
			-- on game tooltips (spell/talent/unit) as often as ours.
			fixTooltip(tooltip, (before or 0) + 1)
			return a, b, c
		end
	end
	-- Pin lines are added after the pin's own tooltip lines; lay
	-- the whole tooltip out once they are in.
	if type(Hooks) == "table" and type(Hooks.PinTooltip) == "function"
		and not Hooks._faIRPinTooltip then
		local orig = Hooks.PinTooltip
		Hooks._faIRPinTooltip = true
		function Hooks.PinTooltip(tooltip, ...)
			local a, b, c = orig(tooltip, ...)
			if tooltip and not tipOrigLayout.isItemTip(tooltip) then
				fixTooltip(tooltip, nil, true)
			end
			return a, b, c
		end
	end
end


end

-- Button labels likewise: Button:SetText writes its font string inside
-- the client. Fix that font string after the call, same as a tooltip line
-- but without the tooltip width rules (the button owns its label width).
local buttonHookInstalled = false
local function installButtonHook()
	if buttonHookInstalled or not hooksecurefunc or not CreateFrame then return end
	local ok, index = pcall(function()
		local button = CreateFrame("Button")
		if button.Hide then button:Hide() end
		local mt = getmetatable(button)
		return mt and mt.__index
	end)
	if not ok or type(index) ~= "table" or type(index.SetText) ~= "function" then return end
	local function fixButton(button)
		pcall(function()
			if button.IsForbidden then
				local fok, forbidden = pcall(button.IsForbidden, button)
				if fok and forbidden then return end
			end
			-- A Widgets button's real label is the child b.Label,
			-- distinct from the button's own font string; a native
			-- SetText on such a button must not leave it logical.
			local lok, lab = pcall(function() return button.Label end)
			if lok and lab and lab.GetText then
				local lgok, ltext = pcall(lab.GetText, lab)
				if lgok and type(ltext) == "string" and hasLogical(ltext)
					and not hasPresentation(ltext) then
					buttonLabelFs[lab] = true
					installInstanceHook(lab)
					busy[lab] = nil
					onSetText(lab)
				end
			end
			local fs = button.GetFontString and button:GetFontString()
			if not fs or not fs.GetText then return end
			local gok, text = pcall(fs.GetText, fs)
			if not gok or type(text) ~= "string" or isSecret(text) then return end
			-- Scope: logical Persian is this pack's wherever it sits,
			-- but a foreign button's English or already-shaped
			-- (WoWFA) label is hands-off unless we touched it before
			-- or it is Polestar's / the Recorder panel's own.
			local touched = shapedByFs[fs] or origJustify[fs] ~= nil
				or origFont[fs] or faSpacing[fs] ~= nil or buttonOrigWidth[fs]
			if not hasLogical(text) and not touched
				and not isOwned(button) and not inRecorderPanel(button) then
				return
			end
			buttonLabelFs[fs] = true
			if hasPresentation(text) and not hasLogical(text) then
				-- Pooled label reused for shaped text: layout back,
				-- font ensured (presentation forms need Vazirmatn),
				-- label centred in its button.
				local entry = shapedByFs[fs]
				if entry and entry.visual ~= text
					and not (entry.visual and entry.visual:find(text, 1, true)) then
					shapedByFs[fs] = nil
					restoreLayout(fs)
				end
				if mode ~= "off" then
					ensureFont(fs, text)
					adjustJustify(fs, text)
				end
				return
			end
			if mode ~= "off" and not hasLogical(text)
				and inRecorderPanel(button) then
				local rec = translateRecorderPanel(text)
				if rec ~= text then
					pcall(fs.SetText, fs, rec)
					return
				end
			end
			if mode == "off" or not hasLogical(text) then
				-- Pooled label reused for English (or mode off):
				-- restore font/justify/label width we took.
				if shapedByFs[fs] or origJustify[fs] ~= nil or origFont[fs] or faSpacing[fs] ~= nil
					or buttonOrigWidth[fs] then
					restorePooled(fs)
				end
				return
			end
			ensureFont(fs, text)
			-- Label width unresolved (0) or wider than its button:
			-- bound it to the button's inner width so the hook can
			-- truncate/wrap inside the box instead of spilling out.
			local lw
			if fs.GetWidth then
				local wok, w = pcall(fs.GetWidth, fs)
				if wok and type(w) == "number" and not isSecret(w) then lw = w end
			end
			if button.GetWidth and fs.SetWidth then
				local bok, bw = pcall(button.GetWidth, button)
				if bok and type(bw) == "number" and not isSecret(bw) and bw > 24
					and (not lw or lw < 12 or lw > bw - 8) then
					if buttonOrigWidth[fs] == nil then
						buttonOrigWidth[fs] = { lw or 0, bw - 8 }
					end
					pcall(fs.SetWidth, fs, bw - 8)
					local hok, bh = pcall(function() return button:GetHeight() end)
					if hok and type(bh) == "number" and not isSecret(bh)
						and bh > 0 and bh < 32 and fs.SetWordWrap then
						if buttonOrigWidth[fs][3] == nil then
							buttonOrigWidth[fs][3] = (readWrapState(fs))
						end
						pcall(fs.SetWordWrap, fs, false)
					end
				end
			end
			pcall(fs.SetText, fs, text)
		end)
	end
	pcall(hooksecurefunc, index, "SetText", fixButton)
	if type(index.SetFormattedText) == "function" then
		pcall(hooksecurefunc, index, "SetFormattedText", fixButton)
	end
	buttonHookInstalled = true
end

-- Text set before this addon loaded (Polestar's static labels, read from L
-- while its files ran) never passed the hook. One sweep at login re-sets
-- every font string still holding logical Arabic text, which shapes it
-- and right-justifies it through the hook. Deferred out of combat.
local function sweep()
	if mode == "off" then return end
	if InCombatLockdown and InCombatLockdown() then
		sweepPending = true
		return
	end
	sweepPending = false
	if not EnumerateFrames then return end
	local count, frame = 0, nil
	while true do
		local ok, nextFrame = pcall(EnumerateFrames, frame)
		if not ok or not nextFrame then break end
		frame = nextFrame
		local rok, regions = pcall(function() return { frame:GetRegions() } end)
		if rok and regions then
			for _, region in ipairs(regions) do
				pcall(function()
					if region.GetObjectType and region:GetObjectType() == "FontString"
						and not tipOrigLayout.inItemTooltip(region)
						and not (region.IsForbidden and region:IsForbidden()) then
						if not isPlayerText(region) then installInstanceHook(region) end
						markButtonLabel(region)
						local text = region:GetText()
						if type(text) == "string" and not isSecret(text)
							and hasLogical(text) and not isPlayerText(region, text) then
							region:SetText(text)
							count = count + 1
						end
					end
				end)
			end
		end
	end
	swept = count
end

---------------------------------------------------------------------------
-- Polestar patches: Language, Theme fonts.
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- Chat/UIErrors font, standalone only. Shaped Persian in chat drew as
-- squares without WoWFA: the chat face has no Arabic glyphs. But plain
-- Vazirmatn on the whole chat box changed how every English line looks
-- (Mohammad, 2026-12-19) -- the bug WoWFA fixed with its merged chat
-- face: Liberation Sans Latin narrowed to the game chat's Arial Narrow
-- width and line height, plus Vazirmatn Persian (Fonts/WoWFAChat.ttf,
-- OFL beside it). Ported here with WoWFA's other two rules: lazy (the
-- face is applied only when a Persian Polestar line is about to show,
-- never at boot/language-set, so an English-only chat is untouched)
-- and whole-point sizes. While faIR shows and WoWFA is absent (or its
-- master switch is off), DEFAULT_CHAT_FRAME and UIErrorsFrame get the
-- merged face at their own size/flags. Content is untouched; the
-- original face is restored on language opt-out/mode off.
---------------------------------------------------------------------------

local origChatFont = setmetatable({}, { __mode = "k" })
local function showingFaIR()
	if PolestarLanguage == LOCALE then return true end
	local ns = Polestar
	return ns and ns.Names and ns.Names.Language
		and ns.Names.Language() == LOCALE or false
end
local function wowfaHandlesChatFont()
	local db = (type(WoWFAF) == "table" and type(WoWFAF.db) == "table" and WoWFAF.db)
		or (type(WoWFA_FDB) == "table" and WoWFA_FDB) or nil
	if db == nil or db.enabled == false then return false end
	-- WoWFA present and on, but its Persian-chat switch (chatFa)
	-- off: it will not set the chat face, so a Persian Polestar
	-- line would draw as squares unless we do. chatFa is checked
	-- in each place WoWFA keeps family switches (top level, the
	-- Room bits, module/disp tables); only an explicit false
	-- counts, a missing switch keeps WoWFA in charge as before.
	local d = type(db.room) == "table" and type(db.room.d) == "table"
		and db.room.d or nil
	if db.chatFa == false or (d and d.chatFa == false)
		or (type(db.mods) == "table" and (db.mods.chatFa == false
			or db.mods.chat == false))
		or (type(db.disp) == "table" and db.disp.chatFa == false) then
		return false
	end
	return true
end
local chatFontOk = nil -- nil = untried, false = merged face would not load
local function applyChatFonts()
	if mode == "off" or not showingFaIR() or wowfaHandlesChatFont() then return end
	for _, frame in ipairs({ DEFAULT_CHAT_FRAME, UIErrorsFrame }) do
		if frame and frame.GetFont and frame.SetFont then
			local ok, path, size, flags = pcall(frame.GetFont, frame)
			if ok and not isSecret(path) and type(path) == "string"
				and not path:lower():find("wowfachat", 1, true)
				and not path:lower():find("vazirmatn", 1, true) then
				if origChatFont[frame] == nil then
					origChatFont[frame] = { path,
						(type(size) == "number" and size > 0) and size or 14,
						type(flags) == "string" and flags or "" }
				end
				-- Whole points only: a fractional size draws blurred
				-- (WoWFA). Merged face first; a client that cannot load
				-- it falls back to Vazirmatn, as before 0.1.19.
				local whole = math.floor(
					((type(size) == "number" and size > 0) and size or 14) + 0.5)
				local fl = type(flags) == "string" and flags or ""
				local good = false
				if chatFontOk ~= false then
					pcall(frame.SetFont, frame, CHAT_FONT, whole, fl)
					local cok, cur = pcall(frame.GetFont, frame)
					good = cok and type(cur) == "string"
						and cur:lower():find("wowfachat", 1, true) ~= nil
					if chatFontOk == nil then chatFontOk = good end
				end
				if not good then pcall(frame.SetFont, frame, FONT, whole, fl) end
			end
		end
	end
end
local function restoreChatFonts()
	for frame, orig in pairs(origChatFont) do
		if frame.SetFont then pcall(frame.SetFont, frame, orig[1], orig[2], orig[3]) end
		origChatFont[frame] = nil
	end
end


---------------------------------------------------------------------------
-- Small «فا» toggle under the guide window (Mohammad, 2026-12-19):
-- one click switches Persian <-> English. Language changes apply on
-- /reload (upstream Locale loads the pack at load), so the click sets
-- the language and reloads immediately; gold = Persian on, grey = off.
-- Anchored under the live guide frame, follows it when moved, and
-- hides with it. Created lazily/retried: the guide frame builds after
-- login, and it must exist in English mode too (to turn Persian back on).
---------------------------------------------------------------------------

local faToggleButton, faToggleAnchor
local registerFarsiOptions, farsiFirstControl -- defined with the options section below
-- Selected (not yet shown) language: after a click the shown language
-- only changes on the reload, so the toggle must read the selection.
local function faSelected()
	if PolestarLanguage ~= nil then return PolestarLanguage == LOCALE end
	return showingFaIR()
end
local function faToggleRefresh()
	if not faToggleButton then return end
	local on = faSelected()
	local fs = faToggleButton.GetFontString and faToggleButton:GetFontString()
	if fs and fs.SetTextColor then
		if on then fs:SetTextColor(1, 0.82, 0.25) else fs:SetTextColor(0.55, 0.55, 0.55) end
	end
	if faToggleButton._faBg and faToggleButton._faBg.SetColorTexture then
		if on then faToggleButton._faBg:SetColorTexture(0.16, 0.12, 0.03, 0.92)
		else faToggleButton._faBg:SetColorTexture(0.05, 0.05, 0.05, 0.85) end
	end
end
local function toggleLanguage()
	local ns = Polestar
	if not (ns and ns.Language and ns.Language.Set) then return false end
	if InCombatLockdown and InCombatLockdown() then
		printLine("وسط نبرد نمی‌شود زبان را عوض کرد؛ بعد از نبرد دوباره بزن.")
		return false
	end
	local target = faSelected() and "enUS" or LOCALE
	if not ns.Language.Set(target) then return false end
	faToggleRefresh()
	if ReloadUI then ReloadUI() end
	return true
end
-- Right-click: straight to the «فارسی» settings section (Setup >
-- General, key "language", where registerFarsiOptions puts it).
-- ShowOptions opens that page; Jump then scrolls its first row into
-- view and lights it, so the section itself is on screen, not just
-- the page top. In combat upstream queues the page for after combat.
local function openFarsiSettings()
	local ns = Polestar
	if not (ns and ns.UI and ns.UI.ShowOptions) then return false end
	if registerFarsiOptions then pcall(registerFarsiOptions) end
	ns.UI.ShowOptions("language")
	local O = ns.UI.Options
	if O and O.Jump and farsiFirstControl and farsiFirstControl.page then
		pcall(O.Jump, farsiFirstControl)
	end
	return true
end
local function installFaToggle()
	if not CreateFrame then return false end
	local ns = Polestar
	local anchor = _G.PolestarGuideFrame
		or (ns and ns.UI and ns.UI.GuideFrame and ns.UI.GuideFrame.frame)
	if not anchor then return false end
	if faToggleButton and faToggleAnchor == anchor then
		faToggleRefresh()
		return true
	end
	if not faToggleButton then
		local ok, btn = pcall(CreateFrame, "Button", "PolestarFarsiToggle",
			UIParent or (ns and ns.UIParent))
		if not ok or not btn then return false end
		faToggleButton = btn
		if btn.SetSize then btn:SetSize(30, 18) end
		if btn.SetFrameStrata then btn:SetFrameStrata("MEDIUM") end
		if btn.CreateTexture then
			local bg = btn:CreateTexture(nil, "BACKGROUND")
			if bg then
				if bg.SetAllPoints then bg:SetAllPoints(btn) end
				btn._faBg = bg
			end
		end
		if btn.SetText then btn:SetText(shapeText("فا")) end
		local fs = btn.GetFontString and btn:GetFontString()
		if fs then
			if fs.SetFont then pcall(fs.SetFont, fs, FONT, 12, "") end
			if fs.SetJustifyH then fs:SetJustifyH("CENTER") end
		end
		if btn.RegisterForClicks then btn:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
		if btn.SetScript then
			btn:SetScript("OnClick", function(_, button)
				if button == "RightButton" then openFarsiSettings()
				else toggleLanguage() end
			end)
			btn:SetScript("OnEnter", function(self)
				if GameTooltip and GameTooltip.SetOwner then
					GameTooltip:SetOwner(self, "ANCHOR_TOP")
					-- Two tidy lines (Mohammad, 2026-12-19): left-click
					-- state coloured green on / red off, right-click
					-- settings in its own teal.
					if GameTooltip.SetText then
						GameTooltip:SetText(shapeText("چپ‌کلیک: فارسی "
							.. (faSelected() and "|cff3ddc84روشن|r"
								or "|cffff5252خاموش|r")))
					end
					if GameTooltip.AddLine then
						GameTooltip:AddLine(shapeText(
							"راست‌کلیک: |cff4fd1c5تنظیمات فارسی|r"))
					end
					if GameTooltip.Show then GameTooltip:Show() end
				end
			end)
			btn:SetScript("OnLeave", function()
				if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
			end)
		end
	end
	faToggleAnchor = anchor
	if faToggleButton.ClearAllPoints then faToggleButton:ClearAllPoints() end
	if faToggleButton.SetPoint then
		faToggleButton:SetPoint("TOP", anchor, "BOTTOM", 0, -2)
	end
	if faToggleButton.SetFrameLevel and anchor.GetFrameLevel then
		local ok, lvl = pcall(anchor.GetFrameLevel, anchor)
		if ok and type(lvl) == "number" then faToggleButton:SetFrameLevel(lvl + 5) end
	end
	-- Hide/show with the guide window.
	local function sync()
		if not faToggleButton then return end
		local shown = true
		if anchor.IsShown then
			local ok, v = pcall(anchor.IsShown, anchor)
			if ok then shown = v and true or false end
		end
		if shown then
			if faToggleButton.Show then faToggleButton:Show() end
		elseif faToggleButton.Hide then faToggleButton:Hide() end
		faToggleRefresh()
	end
	if anchor.HookScript and not anchor._faToggleHooked then
		anchor._faToggleHooked = true
		pcall(anchor.HookScript, anchor, "OnShow", sync)
		pcall(anchor.HookScript, anchor, "OnHide", sync)
	end
	sync()
	return true
end

local patchRecorderBindings -- defined below, used by Language.Set

printShaper = function(text)
	if not hasLogical(text) then return text end
	applyChatFonts()
	return shapeChatText(text, DEFAULT_CHAT_FRAME, "Polestar Farsi: ", true)
end

local function patchLanguage()
	local ns = Polestar
	local Language = ns and ns.Language
	if not Language or Language._faIRPatched then return false end
	local origGet, origSet = Language.Get, Language.Set
	if type(origGet) ~= "function" or type(origSet) ~= "function" then return false end
	Language._faIRPatched = true
	if type(Language.CHOICES) == "table" then
		local seen = false
		for _, c in ipairs(Language.CHOICES) do if c == LOCALE then seen = true end end
		if not seen then Language.CHOICES[#Language.CHOICES + 1] = LOCALE end
	end
	function Language.Get()
		if PolestarLanguage == LOCALE then return LOCALE end
		return origGet()
	end
	function Language.Set(name)
		if name == LOCALE then
			PolestarLanguage = LOCALE
			PolestarLanguageEarly = LOCALE
			if type(PolestarFarsiDB) == "table" then PolestarFarsiDB.optedOut = nil end
			if patchRecorderBindings then patchRecorderBindings() end
			return true
		end
		local ok = origSet(name)
		if ok then
			if type(PolestarFarsiDB) == "table" then PolestarFarsiDB.optedOut = true end
			restoreChatFonts()
			BINDING_NAME_POLESTAR_RECORDER_TRAIL = "Recorder: trail on/off"
			BINDING_NAME_POLESTAR_RECORDER_WINDOW = "Recorder window"
		end
		return ok
	end
	return true
end


-- The Recorder sets its key-binding names from its private L at file
-- load (English under faIR); point the globals at the faIR strings.
-- Retried on every ADDON_LOADED, so a Recorder loading after us (its
-- Panel.lua overwriting the globals) is covered too.
patchRecorderBindings = function()
	if not faIRShowing() then return false end
	local L = Polestar and Polestar.L
	if type(L) ~= "table" then return false end
	local trail, window = L["Recorder: trail on/off"], L["Recorder window"]
	if type(trail) == "string" and trail ~= "Recorder: trail on/off" then
		BINDING_NAME_POLESTAR_RECORDER_TRAIL = trail
	end
	if type(window) == "string" and window ~= "Recorder window" then
		BINDING_NAME_POLESTAR_RECORDER_WINDOW = window
	end
	return true
end

local function patchPrint()
	local ns = Polestar
	if not ns or type(ns.Print) ~= "function" or ns._faIRPrintPatched then return false end
	ns._faIRPrintPatched = true
	local origPrint = ns.Print
	function ns.Print(...)
		local args = { ... }
		for i = 1, select("#", ...) do
			if type(args[i]) == "string" then
				-- GroundTrail's hardcoded English trail-record prints.
				local tr = translateKnown(args[i], TRAIL_RECORD_KEYS)
				if tr ~= args[i] then args[i] = tr end
			end
			if type(args[i]) == "string" and hasLogical(args[i]) then
				applyChatFonts() -- lazy: first Persian line takes the face
				local ok, shaped = pcall(shapeChatText, args[i])
				if ok and type(shaped) == "string" then args[i] = shaped end
			end
		end
		return origPrint(unpack(args, 1, select("#", ...)))
	end
	return true
end

-- Direct AddMessage paths that bypass ns.Print (audit 0.1.14):
-- Commands.lua status goal/objective lines, tabs list, memory summary,
-- Init.lua /polestar help, and UIErrorsFrame lines (Nav/Layers and
-- GuideFrame "Take %s first", NameTargets "%s not found nearby.").
-- Scoped to Polestar's own line SHAPES, not merely logical Persian:
-- player chat and other addons' Persian lines pass byte-identical.
-- English and WoWFA presentation-form lines likewise, and colour
-- arguments are forwarded untouched. SendChatMessage is wire format
-- for other players and is deliberately NOT touched.
local function templatePattern(tpl)
	local pat = tpl:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
	pat = pat:gsub("%%s", ".+"):gsub("%%d", "%%d+"):gsub("%%%%", "%%")
	return "^" .. pat .. "$"
end
local function matchesLTemplate(text, key, prefix)
	local ns = Polestar
	local tpl = ns and type(ns.L) == "table" and ns.L[key] or nil
	if type(tpl) ~= "string" then return false end
	if prefix then
		if sub(text, 1, #prefix) ~= prefix then return false end
		text = sub(text, #prefix + 1)
	end
	return text:match(templatePattern(tpl)) ~= nil
end
local function isPolestarChatLine(text)
	if text:match("^|cff4fd1c5Polestar[^|]*|r: ") then return true end
	if text:match("^|cff8fb8ffPolestar Diagnostics|r: ") then return true end
	if text:match("^  /polestar %S+  |cff8a8f98") then return true end -- help
	if text:match("^  %[ %] ") or text:match("^  |cff4fd1c5%[x%]|r ") then
		return true -- status goal
	end
	if text:match("^      .+ %(%d+/%d+%)$") then return true end -- objective
	if text:match("^|cff4fd1c5>|r %d+%. ")
		or text:match("^  %d+%. .*|cff8a8f98") then return true end -- tabs
	return matchesLTemplate(text,
		"All of Polestar: %s -> %s (%s was garbage)", "  ")
end
local function isPolestarErrorLine(text)
	return matchesLTemplate(text, "Take %s first")
		or matchesLTemplate(text, "%s not found nearby.")
end
local function patchAddMessage(frame, isErrors)
	if not frame or type(frame.AddMessage) ~= "function"
		or frame._faIRAddMessagePatched then return false end
	local origAddMessage = frame.AddMessage
	local ok = pcall(function()
		frame.AddMessage = function(self, text, ...)
			if type(text) == "string" and not isErrors and showingFaIR() then
				-- The Recorder's own chat lines (its private ns.Print):
				-- exact prefix, known English body, translated then
				-- shaped by the Polestar-line path below.
				local prefix = "|cff4fd1c5Polestar Recorder|r: "
				if sub(text, 1, #prefix) == prefix then
					text = prefix .. translateKnown(
						sub(text, #prefix + 1), RECORDER_KEYS)
				end
			end
			if type(text) == "string" and hasLogical(text) and showingFaIR()
				and (isErrors and isPolestarErrorLine(text)
					or not isErrors and isPolestarChatLine(text)) then
				applyChatFonts() -- lazy: first Persian line takes the face
				local sok, shaped = pcall(shapeChatText, text, self, "")
				if sok and type(shaped) == "string" then text = shaped end
			end
			return origAddMessage(self, text, ...)
		end
	end)
	if not ok then return false end
	pcall(function() frame._faIRAddMessagePatched = true end)
	return true
end

local function patchChatFrames()
	local a = patchAddMessage(DEFAULT_CHAT_FRAME, false)
	local b = patchAddMessage(UIErrorsFrame, true)
	return a or b
end

local function patchTheme()
	local ns = Polestar
	local Theme = ns and ns.Theme
	if not Theme or Theme._faIRPatched then return false end
	Theme._faIRPatched = true
	if type(Theme.LANGUAGE_FONTS) == "table" then
		Theme.LANGUAGE_FONTS[LOCALE] = FONT
	end
	if type(Theme.ScriptFont) == "function" then
		local origScriptFont = Theme.ScriptFont
		function Theme.ScriptFont(text)
			if hasArabicScript(text) then return FONT end
			return origScriptFont(text)
		end
	end
	-- While faIR shows, every Polestar face is Vazirmatn (WoWFA's rule for
	-- its own text): Inter/game faces have no Arabic glyphs, so any string
	-- painted before its Persian text arrived, or repainted by Theme after
	-- we shaped it, drew squares. Size/flags/roles stay Polestar's.
	local function showingFa()
		return ns.Names and ns.Names.Language and ns.Names.Language() == LOCALE
	end
	if type(Theme.FontSpec) == "function" then
		local origSpec = Theme.FontSpec
		function Theme.FontSpec(...)
			local path, size, flags = origSpec(...)
			if showingFa() then return FONT, size, flags end
			return path, size, flags
		end
	end
	-- A face change must not reset a row's wrap/maxLines (the
	-- one-line ellipsis screenshot, 2026-12-19): capture the
	-- consistent state before Theme repaints the font, restore it.
	local function preservingWrap(fs, fn, ...)
		local r = fn(...)
		if fs then applyWrapState(fs) end
		return r
	end
	if type(Theme.SetFace) == "function" then
		local origSetFace = Theme.SetFace
		function Theme.SetFace(fs, path, size, flags, force)
			if showingFa() then path = FONT end
			return preservingWrap(fs, origSetFace, fs, path, size, flags, force)
		end
	end
	if type(Theme.Font) == "function" then
		local origFontFn = Theme.Font
		function Theme.Font(fs, ...)
			local r = preservingWrap(fs, origFontFn, fs, ...)
			installInstanceHook(fs)
			return r
		end
	end
	-- Upstream FitCounts (count "2/8" never splits across lines)
	-- compares GetText() to fs.psFitted and stores the LOGICAL text
	-- there; our visual text never equals it, so after the first
	-- fit every later layout early-returned and counts could split
	-- or rows stay ellipsised at a stale width. Sync psFitted to
	-- the visual text around the call; psCounted stays logical.
	local UI = ns.UI
	if type(UI) == "table" and type(UI.FitCounts) == "function"
		and not UI._faIRFitCountsPatched then
		UI._faIRFitCountsPatched = true
		local origFitCounts = UI.FitCounts
		function UI.FitCounts(fs)
			if fs and shapedByFs[fs] and fs.GetText then
				local ok, cur = pcall(fs.GetText, fs)
				if ok and type(cur) == "string" then fs.psFitted = cur end
			end
			local r = origFitCounts(fs)
			if fs and shapedByFs[fs] and fs.GetText then
				local ok, cur = pcall(fs.GetText, fs)
				if ok and type(cur) == "string" then fs.psFitted = cur end
			end
			return r
		end
	end
	local Widgets = ns.Widgets or ns.W
	if type(Widgets) == "table" and not Widgets._faIRPatched then
		Widgets._faIRPatched = true
		if type(Widgets.Text) == "function" then
			local origText = Widgets.Text
			function Widgets.Text(...)
				local fs = origText(...)
				installInstanceHook(fs)
				-- W.Text ends SetWordWrap(false); if that call ran
				-- before any hook saw the string, seed the default
				-- so a single-line label never reads as unknown.
				if fs and not (wrapState[fs] and wrapState[fs].wordWrap ~= nil) then
					recordWrapState(fs, "wordWrap", false)
				end
				return fs
			end
		end
		-- Upstream measures GetUnboundedStringWidth of our pre-wrapped
		-- visual (= widest wrapped line) and sizes boxes too narrow
		-- (dropdown span, card captions). Measure the logical line.
		local function logicalWidth(fs, text)
			local logical = text
			if not logical then
				local entry = shapedByFs[fs]
				logical = entry and entry.logical or nil
			end
			if type(logical) ~= "string" or not hasLogical(logical) then return nil end
			local fkey, size = fontKeyOf(fs)
			return measureWidth(fs, (logical:gsub("\n", " ")), fkey, size)
		end
		if type(Widgets.TextWidth) == "function" then
			local origTextWidth = Widgets.TextWidth
			function Widgets.TextWidth(fs, text)
				if text then fs:SetText(text) end
				return logicalWidth(fs, text) or origTextWidth(fs)
			end
		end
		if type(Widgets.FitText) == "function" and Theme.SetFontScale then
			local origFitText = Widgets.FitText
			function Widgets.FitText(fs, width, least)
				if not logicalWidth(fs) then return origFitText(fs, width, least) end
				local k = 1
				Theme.SetFontScale(fs, nil)
				while (logicalWidth(fs) or 0) > width - 1
					and k > (least or 0.75) + 0.01 do
					k = k - 0.05
					Theme.SetFontScale(fs, k)
				end
			end
		end
		if type(Widgets.SetButtonText) == "function" then
			local origSetButtonText = Widgets.SetButtonText
			function Widgets.SetButtonText(b, text)
				-- A button label, not prose: adjustJustify keeps a
				-- Persian label CENTER-justified in its button.
				if b and b.Label then buttonLabelFs[b.Label] = true end
				-- Fixed-width button: bound the label first so a long
				-- Persian label truncates inside the button instead of
				-- spilling both sides from its CENTER anchor.
				local fixed = b and b.psFixedWidth
				if type(fixed) == "number" and fixed > 24 and b.Label
					and type(text) == "string" and hasLogical(text) then
					if b.Label.SetWordWrap then pcall(b.Label.SetWordWrap, b.Label, false) end
					if b.Label.SetWidth then
						pcall(b.Label.SetWidth, b.Label, math.max(12, fixed - 16))
					end
				end
				local r = origSetButtonText(b, text)
				-- Belt and braces (hero Continue button drew ادامه
				-- reversed in game, 2026-12-19, while the step line
				-- above it shaped): if the label still holds logical
				-- Persian after the set, the SetText hook never ran
				-- for it (instance-hook shadowing / busy leak), so
				-- shape it directly now.
				if b and b.Label and b.Label.GetText then
					installInstanceHook(b.Label)
					local gok, cur = pcall(b.Label.GetText, b.Label)
					if gok and type(cur) == "string" and hasLogical(cur)
						and not hasPresentation(cur) then
						busy[b.Label] = nil
						onSetText(b.Label)
					end
				end
				return r
			end
		end
		if type(Widgets.Button) == "function" then
			local origButton = Widgets.Button
			function Widgets.Button(...)
				local b = origButton(...)
				if b and b.Label then
					buttonLabelFs[b.Label] = true
					installInstanceHook(b.Label)
					if b.Label.GetText then
						local gok, cur = pcall(b.Label.GetText, b.Label)
						if gok and type(cur) == "string"
							and hasLogical(cur)
							and not hasPresentation(cur) then
							busy[b.Label] = nil
							onSetText(b.Label)
						end
					end
				end
				return b
			end
		end
	end
	return true
end


---------------------------------------------------------------------------
-- WoWFA settings parity (0.1.6): Polestar shows a Persian name exactly
-- when WoWFA would. The user's WoWFA switches are the source of truth:
-- master enabled, the module switch, and the Room family bit
-- (WoWFA_FDB.room.d; nil reads ON, WoWFA's own contract), plus the
-- three-way display choices: npcName (NPC), zoneMap (zone/area/map/
-- subzone/taxi/encounter) and disp.title (spell): 1 = Persian,
-- 2 = Persian + English, 3 = English. Faction rides namesNpc, as in
-- WoWFA's Text.lua MARKER_KEY. The Room bit is read directly, not via
-- Room.On, so WoWFA's v1.0 release lock (items) does not hide names
-- on Polestar's own surface when the user switched them on.
-- No WoWFA installed: standalone, every name Persian as before --
-- except item names, which stay English always (see wowfaMode).
---------------------------------------------------------------------------
local KIND_ROOM = {
	quest = "namesQuest", npc = "namesNpc", faction = "namesNpc",
	object = "namesObj", item = "namesItem", spell = "namesSpell",
	zone = "namesZone", area = "namesZone", subzone = "namesZone",
	map = "namesZone", taxi = "namesZone", encounter = "namesZone",
	skill = "terms", class = "namesClass",
}
local KIND_MOD = {
	quest = "quests", npc = "npc", faction = "npc", object = "npc",
	item = "items", spell = "spellbook",
	zone = "dungeons", area = "dungeons", subzone = "dungeons",
	map = "dungeons", encounter = "dungeons", -- taxi: no module gate in WoWFA
	objective = "quests",
}
local LEGACY_NAMES = { namesNpc = "npc", namesZone = "zn", namesItem = "it",
	namesSpell = "sp", namesObj = "ob", namesQuest = "qs", namesClass = "cls", terms = "tm" }

-- Standalone (no WoWFA) name choices, set from the Farsi section in
-- Polestar's settings and kept in PolestarFarsiDB.names. With WoWFA
-- installed its db is the source of truth and every write below is
-- mirrored here, so removing WoWFA keeps the last choices.
local function localNames()
	if type(PolestarFarsiDB) ~= "table" then PolestarFarsiDB = {} end
	if type(PolestarFarsiDB.names) ~= "table" then PolestarFarsiDB.names = {} end
	return PolestarFarsiDB.names
end

local function wowfaDB()
	local F = WoWFAF
	if type(F) == "table" and type(F.db) == "table" then return F.db end
	if type(WoWFA_FDB) == "table" then return WoWFA_FDB end
	return nil
end

-- 1 = Persian, 2 = Persian + English, 3 = English
local function wowfaMode(kind)
	-- Item names stay English in Polestar always (Mohammad, 2026-12-19),
	-- whatever WoWFA's item-name switch says and with no WoWFA installed:
	-- "collect X" lines must name the item as the game does.
	if kind == "item" then return 3 end
	local db = wowfaDB()
	if not db then
		local n = localNames()
		if kind == "npc" or kind == "faction" then
			local v = tonumber(n.npc) or 1
			return (v == 2 or v == 3) and v or 1
		elseif kind == "spell" then
			if n.spell == false then return 3 end
			local v = tonumber(n.spellTitle) or 2
			return (v == 1 or v == 3) and v or 2
		elseif kind == "objective" then
			return n.questText == false and 3 or 1
		end
		local room = KIND_ROOM[kind]
		local key = room and ({ namesQuest = "quest", namesObj = "object",
			namesZone = "zone", namesClass = "class", terms = "terms" })[room]
		-- Zone is stored as a three-way number (1/3) by its dropdown,
		-- the toggles as booleans; checking only == false made the
		-- zone dropdown snap back to Persian standalone (0.1.18).
		if key and (n[key] == false or n[key] == 3) then return 3 end
		return 1
	end
	if db.enabled == false then return 3 end
	-- Objective summaries ride WoWFA's quest-text switch, like the
	-- quest-log lines in patchCompat; ungated they stayed Persian
	-- with quest text off in WoWFA.
	if kind == "objective" then
		local d = type(db.room) == "table" and type(db.room.d) == "table"
			and db.room.d or nil
		if d and d.questText == false then return 3 end
	end
	local mod = KIND_MOD[kind]
	if mod and type(db.mods) == "table" and db.mods[mod] == false then return 3 end
	local room = KIND_ROOM[kind]
	if room then
		local d = type(db.room) == "table" and type(db.room.d) == "table" and db.room.d or nil
		if d then
			if d[room] == false then return 3 end
		elseif type(db.names) == "table" and LEGACY_NAMES[room]
			and db.names[LEGACY_NAMES[room]] == false then
			return 3
		end
	end
	local v
	if kind == "npc" or kind == "faction" then v = tonumber(db.npcName) or 1
	elseif kind == "zone" or kind == "area" or kind == "subzone"
		or kind == "map" or kind == "taxi" or kind == "encounter" then
		-- WoWFA db.zoneMap (1/2/3) is ONLY the world-map label display;
		-- arrival/minimap/guide zone names are Persian-only whenever
		-- namesZone is on. Applying zoneMap here made zoneMap=3 kill
		-- every Persian zone name in Polestar (2026-12-19).
		return 1
	elseif kind == "spell" then
		v = type(db.disp) == "table" and tonumber(db.disp.title) or 2
	else
		return 1
	end
	if v == 2 or v == 3 then return v end
	return 1
end

local function wowfaTextOn(key) -- questText / npcSay style game bits
	local db = wowfaDB()
	if not db then return localNames()[key] ~= false end
	if db.enabled == false then return false end
	local d = type(db.room) == "table" and type(db.room.d) == "table" and db.room.d or nil
	if d and d[key] == false then return false end
	return true
end

-- Names.Area and Names.Spell upstream answer only from a native client
-- (faIR has none, so they always answer nil), and Names.Get dispatches
-- through a table captured at load, so patching Area/Spell alone would not
-- reach Get("area"/"spell") -- which is how GuideTexts asks. Wrap all
-- three: original first, then the faIR pack's chunk for that kind through
-- Names.Cached (which reads any kind from the pack and never asks the
-- server). "zone" likewise: Get already falls through to the pack for
-- unknown kinds, but GuideTexts resolves {zone:id} natively only, so guide
-- texts get their zone names baked in at build time (tools/build.py) and
-- this covers every other caller. Only while faIR is shown; other
-- languages keep upstream behaviour exactly.
local function patchNames()
	local ns = Polestar
	local Names = ns and ns.Names
	if not Names or Names._faIRPatched then return false end
	if type(Names.Get) ~= "function" or type(Names.Cached) ~= "function" then return false end
	Names._faIRPatched = true
	local orig = {}
	for _, f in ipairs({ "Quest", "Npc", "Object", "Item", "Spell", "Faction",
		"Instance", "Area", "Taxi", "Encounter", "Get", "Cached" }) do
		orig[f] = Names[f]
	end
	local function showing()
		return Names.Language and Names.Language() == LOCALE
	end
	local function fromPack(kind, id)
		if not showing() then return nil end
		local ok, name = pcall(orig.Cached, kind, id)
		if ok and type(name) == "string" and name ~= "" then return name end
		return nil
	end
	-- The client's English, for WoWFA's "Persian + English" display (2).
	local function clientEnglish(kind, id)
		local C = ns.Compat
		local ok, name
		if (kind == "zone" or kind == "map") and C and (C._faIROrigGetMapName or C.GetMapName) then
			ok, name = pcall(C._faIROrigGetMapName or C.GetMapName, id)
		elseif (kind == "area" or kind == "subzone") and C and (C._faIROrigGetAreaName or C.GetAreaName) then
			ok, name = pcall(C._faIROrigGetAreaName or C.GetAreaName, id)
		elseif kind == "quest" and C and C.GetQuestTitle then
			ok, name = pcall(C.GetQuestTitle, id)
		elseif kind == "spell" and GetSpellInfo then
			ok, name = pcall(GetSpellInfo, id)
		elseif kind == "item" and C_Item and C_Item.GetItemInfo then
			ok, name = pcall(C_Item.GetItemInfo, id)
		elseif kind == "faction" and GetFactionInfoByID then
			ok, name = pcall(GetFactionInfoByID, id)
		end
		if ok and type(name) == "string" and name ~= "" and not hasLogical(name) then
			return name
		end
		-- No client API answers an NPC/object name by id: Polestar's
		-- Codex carries the English record. Without it npcName=2
		-- (Persian + English) silently showed Persian only.
		local X = ns.Codex
		local fnName = ({ npc = "Npc", object = "Object", faction = "Faction",
			spell = "Spell", quest = "Quest", zone = "Zone", area = "Area",
			subzone = "Area", map = "Zone", taxi = "Taxi",
			encounter = "Encounter", item = "Item" })[kind]
		if X and fnName and type(X[fnName]) == "function" then
			local cok, rec = pcall(X[fnName], id)
			if cok and type(rec) == "table" then
				local en = rec.name or rec.title
				if type(en) == "string" and en ~= "" and not hasLogical(en) then
					return en
				end
			end
		end
		return nil
	end
	-- One gated answer. English (3) answers nil so every caller falls
	-- back to its English name, exactly as upstream does in English.
	local function gated(kind, id, origFn, ...)
		if not showing() then
			if origFn then return origFn(id, ...) end
			return nil
		end
		local mode = wowfaMode(kind)
		if mode == 3 then return nil end
		local fa = fromPack(kind, id)
		if not fa and origFn then
			local ok, name = pcall(origFn, id, ...)
			if ok and type(name) == "string" and name ~= "" and hasLogical(name) then
				fa = name
			end
		end
		if not fa then return nil end
		if mode == 2 then
			local en = clientEnglish(kind, id)
			if en and en ~= fa then return fa .. " (" .. en .. ")" end
		end
		return fa
	end
	local BY_FN = { Quest = "quest", Npc = "npc", Object = "object", Item = "item",
		Spell = "spell", Faction = "faction", Instance = "map", Area = "area",
		Taxi = "taxi", Encounter = "encounter" }
	for fn, kind in pairs(BY_FN) do
		if type(orig[fn]) == "function" then
			local origFn = orig[fn]
			Names[fn] = function(id) return gated(kind, id, origFn) end
		end
	end
	-- Get dispatches through functions captured upstream at load, and
	-- GuideTexts asks Cached for quest/npc/object/item: gate both too.
	function Names.Get(kind, id)
		if not showing() then return orig.Get(kind, id) end
		return gated(kind, id, function(i) return orig.Get(kind, i) end)
	end
	function Names.Cached(kind, id, cursor)
		if not showing() then return orig.Cached(kind, id, cursor) end
		return gated(kind, id, function(i) return orig.Cached(kind, i, cursor) end)
	end
	return true
end

-- Guide texts: upstream GuideTexts resolves {zone:id} only from a
-- native client, so the faIR texts keep the token and it is baked
-- here, at registration, under the same WoWFA gate: Persian (or
-- Persian + English) when WoWFA shows zone names, the untouched
-- token when it does not (GuideTexts then fills the English).
-- The original texts are kept so a WoWFA settings change re-bakes.
local guideTextsOrig = nil
local function bakeZoneTokens(text)
	if type(text) ~= "string" or not find(text, "{zone:", 1, true) then return text end
	local mode = wowfaMode("zone")
	if mode == 3 then return text end
	local ns = Polestar
	return (text:gsub("{zone:(%d+)}", function(idStr)
		local id = tonumber(idStr)
		local fa
		if ns and ns.Names and ns.Names.Cached then
			local ok, name = pcall(ns.Names.Cached, "zone", id)
			if ok and type(name) == "string" and name ~= "" then fa = name end
		end
		if not fa then return "{zone:" .. idStr .. "}" end
		if mode == 2 and ns.Compat
			and (ns.Compat._faIROrigGetMapName or ns.Compat.GetMapName) then
			local ok, en = pcall(ns.Compat._faIROrigGetMapName
				or ns.Compat.GetMapName, id)
			if ok and type(en) == "string" and en ~= "" and not hasLogical(en)
				and not find(fa, en, 1, true) then
				return fa .. " (" .. en .. ")"
			end
		end
		return fa
	end))
end
local function transformedTexts(t)
	if type(t) ~= "table" then return t end
	local out = { pack = {}, guides = {} }
	if type(t.pack) == "table" then
		for k, v in pairs(t.pack) do out.pack[k] = bakeZoneTokens(v) end
	end
	if type(t.guides) == "table" then
		for gid, list in pairs(t.guides) do
			if type(list) == "table" then
				local g = {}
				for k, v in pairs(list) do g[k] = bakeZoneTokens(v) end
				out.guides[gid] = g
			end
		end
	end
	return out
end
local origRegisterGuideTexts = nil
local wowfaListenerRegistered = false
-- Live follow: a WoWFA settings change re-bakes the zone tokens
-- and relocalises the guides (NAMES_LOADED is upstream's redraw).
-- Registered separately from the guide-text patch so WoWFA loading
-- AFTER us (load-on-demand, enabled late) is picked up on its
-- ADDON_LOADED / at login, with an immediate re-bake under its gates.
local function registerWoWFAListener(late)
	if wowfaListenerRegistered then return false end
	local ns, F = Polestar, WoWFAF
	if not ns or type(F) ~= "table" or type(F.Listen) ~= "function" then
		return false
	end
	wowfaListenerRegistered = true
	local pending = false
	local function changed()
		if pending then return end
		pending = true
		local function apply()
			pending = false
			if guideTextsOrig and origRegisterGuideTexts then
				pcall(origRegisterGuideTexts, LOCALE, "guides",
					transformedTexts(guideTextsOrig))
			end
			if ns.Fire then pcall(ns.Fire, "NAMES_LOADED") end
			sweep()
		end
		if C_Timer and C_Timer.After then C_Timer.After(0.1, apply) else apply() end
	end
	for _, sig in ipairs({ "room", "names", "options", "npcname", "disp", "surf" }) do
		pcall(F.Listen, F, sig, changed)
	end
	-- WoWFA arrived after the texts were baked standalone: re-bake
	-- under its gates now, and hand the chat face over to it.
	if wowfaHandlesChatFont() then origChatFont = setmetatable({}, { __mode = "k" }) end
	if late then changed() end
	return true
end

local function patchGuideTexts(lateWoWFA)
	local ns = Polestar
	if not ns or type(ns.RegisterGuideTexts) ~= "function" then return false end
	if not ns._faIRGuidePatched then
		ns._faIRGuidePatched = true
		origRegisterGuideTexts = ns.RegisterGuideTexts
		local origRegister = origRegisterGuideTexts
		ns.RegisterGuideTexts = function(loc, packId, t)
			if loc == LOCALE and type(t) == "table" then
				guideTextsOrig = t
				return origRegister(loc, packId, transformedTexts(t))
			end
			return origRegister(loc, packId, t)
		end
	end
	registerWoWFAListener(lateWoWFA)
	return true
end

---------------------------------------------------------------------------
-- Farsi settings inside Polestar's own settings window (0.1.16), under
-- Setup > General > Language: a "فارسی" section registered through
-- upstream's public Polestar.RegisterOptions (docs/ARCHITECTURE.md
-- "Options registry"; get/set controls hold no Polestar setting).
-- Every control writes through to WoWFA exactly as WoWFA's own panel
-- does (Room.Set / SetModule / db fields + F:Fire), so a choice made
-- here is the WoWFA choice everywhere, and a choice made in WoWFA
-- shows here (the getters read WoWFA live). Without WoWFA the same
-- choices are kept locally (PolestarFarsiDB.names, read by wowfaMode).
-- Item names are deliberately absent: always English in Polestar.
---------------------------------------------------------------------------
local function refreshNames()
	local ns = Polestar
	if guideTextsOrig and origRegisterGuideTexts then
		pcall(origRegisterGuideTexts, LOCALE, "guides",
			transformedTexts(guideTextsOrig))
	end
	if ns and ns.Fire then pcall(ns.Fire, "NAMES_LOADED") end
	sweep()
end

local ROOM_OF = { quest = "namesQuest", object = "namesObj",
	spell = "namesSpell", class = "namesClass", terms = "terms",
	zone = "namesZone", questText = "questText" }
local MOD_OF = { quest = "quests", questText = "quests", object = "npc",
	spell = "spellbook", zone = "dungeons", npc = "npc" }

-- key: npc|zone|zoneMap|spellTitle (1/2/3) or a family toggle (bool).
local function setNameSetting(key, v)
	local n = localNames()
	n[key] = v
	-- Standalone mirrors that must not contradict the choice just
	-- made, or the getter snaps back: a Persian spell title needs
	-- spell names on, and spell names on needs a non-English title.
	if key == "spellTitle" and v ~= 3 then n.spell = true end
	if key == "spell" and v and n.spellTitle == 3 then n.spellTitle = 2 end
	local F, db = WoWFAF, wowfaDB()
	-- Write through whenever WoWFA's db is readable, even when the
	-- WoWFAF table itself is absent (db-only / load order): the
	-- getters read that db, so writing only the local mirror made
	-- every control snap back. Room.Set/SetModule/Fire are used
	-- when WoWFAF is there; the db fields are written directly
	-- otherwise (and kept in step either way where WoWFA's own
	-- panel writes the field itself).
	if db then
		local hasF = type(F) == "table"
		local function roomSet(room, on)
			if hasF and F.Room and type(F.Room.Set) == "function" then
				pcall(F.Room.Set, room, on)
			else
				if type(db.room) ~= "table" then db.room = {} end
				if type(db.room.d) ~= "table" then db.room.d = {} end
				db.room.d[room] = on and true or false
			end
		end
		local function ensureMod(mod)
			if not mod or type(db.mods) ~= "table" or db.mods[mod] ~= false then
				return
			end
			if hasF and type(F.SetModule) == "function" then
				pcall(F.SetModule, F, mod, true)
			end
			-- SetModule absent (or it declined): write the field,
			-- or the module gate keeps the name English and the
			-- control snaps back (quest module, 2026-12-19).
			if db.mods[mod] == false then db.mods[mod] = true end
		end
		local function fire(sig, arg)
			if hasF and type(F.Fire) == "function" then
				pcall(F.Fire, F, sig, arg)
			end
		end
		-- Choosing Persian here while WoWFA's master switch is off
		-- must stick: wowfaMode answers English for everything
		-- while the master is off, so the choice enables it, as
		-- ensureMod already enables a module. The world-map label
		-- (zoneMap) alone does not: it changes nothing in Polestar
		-- and its getter reads the stored value either way.
		local function ensureMaster()
			if db.enabled == false then
				db.enabled = true
				fire("options", "enabled")
			end
		end
		if key == "npc" then
			db.npcName = v
			if v == 3 then roomSet("namesNpc", false)
			else ensureMaster(); roomSet("namesNpc", true); ensureMod("npc") end
			fire("npcname")
		elseif key == "zone" then
			roomSet("namesZone", v ~= 3)
			if v ~= 3 then ensureMaster(); ensureMod("dungeons") end
		elseif key == "zoneMap" then
			db.zoneMap = v
			fire("options", "zoneMap")
		elseif key == "spellTitle" then
			if type(db.disp) ~= "table" then db.disp = {} end
			db.disp.title = v
			-- disp.title alone does not show a Persian title while
			-- spell names / the spellbook module are off: the
			-- getter answered English and snapped back.
			if v ~= 3 then
				ensureMaster(); roomSet("namesSpell", true)
				ensureMod("spellbook")
			end
			fire("disp")
		elseif ROOM_OF[key] then
			roomSet(ROOM_OF[key], v and true or false)
			if v then
				ensureMaster(); ensureMod(MOD_OF[key])
				if key == "spell" then
					if type(db.disp) ~= "table" then db.disp = {} end
					if tonumber(db.disp.title) == 3 then
						db.disp.title = 2
						fire("disp")
					end
				end
			end
		end
	end
	refreshNames()
end

local function guideLines()
	printLine("راهنمای فارسی: تنظیمات Polestar > راه‌اندازی > عمومی > فارسی. اسم NPC و منطقه و کوئست و اسپل را همان‌جا فارسی یا انگلیسی کن؛ با WoWFA هر دو یکی‌اند و تغییر در یکی در دیگری هم اعمال می‌شود.")
	printLine("پیش‌نیاز: خود Polestar (با همهٔ پوشه‌هایش) و هر دو پوشهٔ PolestarFarsi و Polestar_faIR فعال باشند. WoWFA اختیاری است؛ بدون آن هم فارسی کار می‌کند و انتخاب‌هایت همین‌جا ذخیره می‌شود. اسم آیتم‌ها همیشه انگلیسی می‌ماند.")
	printLine("زبان: /pfa fa و بعد /reload. وضعیت: /pfa status.")
end

local farsiOptionsRegistered = false
registerFarsiOptions = function()
	if farsiOptionsRegistered then return false end
	local ns = Polestar
	if not ns or type(ns.RegisterOptions) ~= "function" then return false end
	-- The General page's title as shown now (عمومی while faIR shows,
	-- after the repair refilled L), so the section lands on that page
	-- under Language instead of a page of its own.
	local page = "General"
	if type(ns.L) == "table" and type(ns.L["General"]) == "string" then
		page = ns.L["General"]
	end
	local three = {
		{ value = 1, label = "فارسی" },
		{ value = 2, label = "فارسی + انگلیسی" },
		{ value = 3, label = "انگلیسی" },
	}
	local function drop(label, help, search, get, set, choices)
		return { kind = "dropdown", wide = true, label = label, help = help,
			search = search, get = get, set = set, choices = choices or three }
	end
	local function tog(label, help, search, kind, key)
		return { kind = "toggle", label = label, help = help, search = search,
			get = function() return wowfaMode(kind) ~= 3 end,
			set = function(v) setNameSetting(key, v and true or false) end }
	end
	local spec = {
		page = page, key = "language", icon = "icon-talk", order = 63,
		group = "setup", section = "فارسی",
		note = function()
			if wowfaDB() then
				return "با WoWFA یکی است و دوطرفه اعمال می‌شود. اسم آیتم‌ها همیشه انگلیسی است."
			end
			return "WoWFA نصب نیست؛ انتخاب‌ها همین‌جا ذخیره می‌شود. اسم آیتم‌ها همیشه انگلیسی است."
		end,
		controls = {
			drop("اسم NPCها", "اسم شخصیت‌ها و موجودها (و جناح‌ها) در Polestar: فارسی، فارسی + انگلیسی، یا انگلیسی.",
				"npc, name, persian, farsi, english",
				function() return wowfaMode("npc") end,
				function(v) setNameSetting("npc", tonumber(v) or 1) end),
			drop("اسم مناطق", "اسم منطقه و ناحیه و زیرناحیه و دانجن و مسیر پرواز در Polestar.",
				"zone, area, map, persian, farsi, english",
				function() return wowfaMode("zone") end,
				function(v) setNameSetting("zone", tonumber(v) or 1) end,
				{ { value = 1, label = "فارسی" }, { value = 3, label = "انگلیسی" } }),
			drop("نقشهٔ بزرگ", "فقط برچسب نقشهٔ بزرگ WoWFA؛ اسم منطقه در خود Polestar از «اسم مناطق» پیروی می‌کند.",
				"zone, world map, persian, farsi, english",
				function()
					local db = wowfaDB()
					if db then return tonumber(db.zoneMap) or 2 end
					return tonumber(localNames().zoneMap) or 2
				end,
				function(v) setNameSetting("zoneMap", tonumber(v) or 2) end),
			drop("عنوان اسپل", "نمایش عنوان اسپل: فارسی، فارسی + انگلیسی، یا انگلیسی.",
				"spell, title, persian, farsi, english",
				function()
					-- The stored title choice itself: gating it through
					-- wowfaMode (room/module/master) made the dropdown
					-- snap to English and hide the value just set.
					local db = wowfaDB()
					if db then
						local v = type(db.disp) == "table"
							and tonumber(db.disp.title) or nil
						return (v == 1 or v == 3) and v or 2
					end
					local v = tonumber(localNames().spellTitle) or 2
					return (v == 1 or v == 3) and v or 2
				end,
				function(v) setNameSetting("spellTitle", tonumber(v) or 2) end),
			tog("اسم کوئست‌ها", "عنوان کوئست‌ها فارسی باشد.", "quest, name, persian, farsi", "quest", "quest"),
			{ kind = "toggle", label = "متن و هدف کوئست‌ها",
				help = "خلاصهٔ هدف‌ها در Polestar فارسی باشد.",
				search = "quest, objective, text, persian, farsi",
				get = function() return wowfaTextOn("questText") end,
				set = function(v) setNameSetting("questText", v and true or false) end },
			tog("اسم آبجکت‌ها", "اسم اشیای بازی فارسی باشد.", "object, name, persian, farsi", "object", "object"),
			tog("اسم اسپل‌ها", "اسم اسپل‌ها فارسی باشد.", "spell, name, persian, farsi", "spell", "spell"),
			tog("اسم کلاس‌ها", "اسم کلاس‌ها فارسی باشد.", "class, name, persian, farsi", "class", "class"),
			tog("اصطلاح و مهارت", "اصطلاح‌های بازی و اسم مهارت‌ها و حرفه‌ها فارسی باشد.",
				"terms, skill, profession, persian, farsi", "skill", "terms"),
			{ kind = "button", label = "راهنمای فارسی", wide = true,
				help = "نصب، پیش‌نیازها و دستورها را در چت می‌نویسد.",
				search = "farsi, persian, help, guide, install, wowfa",
				onClick = guideLines },
		},
	}
	local ok, err = ns.RegisterOptions(spec)
	if ok then
		farsiOptionsRegistered = true
		-- Kept for the «فا» right-click Jump: upstream stamps
		-- c.page/c.tab on this same table when the window loads.
		farsiFirstControl = spec.controls[1]
	end
	return ok, err
end

-- /polestar language faIR: upstream's typed-name table is built at
-- load from CHOICES before we append faIR, so the command rejected
-- "fair" although the setting and dropdown accept it. Intercept
-- only the faIR spellings; everything else delegates upstream.
local languageCommandPatched = false
local function patchLanguageCommand()
	if languageCommandPatched then return false end
	local ns = Polestar
	if not ns or type(ns.RunCommand) ~= "function" then return false end
	languageCommandPatched = true
	local origRun = ns.RunCommand
	local function run(msg, ...)
		local name, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
		if name and name:lower() == "language" and rest then
			local typed = rest:lower()
			if typed == "fair" or typed == "fa" or typed == "persian" then
				if ns.Language and ns.Language.Set and ns.Language.Set(LOCALE) then
					local tpl = type(ns.L) == "table"
						and ns.L["Language: %s, from the next /reload."] or nil
					if ns.Print and type(tpl) == "string" then
						ns.Print(tpl:format(LOCALE))
					else
						printLine("زبان: faIR، از /reload بعدی.")
					end
				end
				return
			end
		end
		return origRun(msg, ...)
	end
	ns.RunCommand = run
	if type(SlashCmdList) == "table" and SlashCmdList.POLESTAR == origRun then
		SlashCmdList.POLESTAR = run
	end
	return true
end

-- The dungeon tracker (Dungeons/Run.lua) and a few other readers take quest
-- titles and quest-log objective lines straight from the client through
-- Compat, bypassing Names: on a native client those come back in the shown
-- language, but faIR has no client, so inside a dungeon the tracker was all
-- English (2026-12-18) even though the guide window was Persian. Wrap the
-- two Compat readers: while faIR is shown, a quest title is the pack's
-- Persian title, and an objective line's label is the Persian name of what
-- it counts (the Codex objective matched by its English text, as upstream
-- Own.objectiveName does), else the pack's objective summary, else the
-- client's line unchanged. Counts in the line are kept. Engine's objective
-- matching already compares against Names in the shown language, so Persian
-- labels match it better than English ones did.
-- Wire text stays English. Compat.GetQuestTitle/GetQuestObjectives
-- below answer Persian for DISPLAY (dungeon tracker, quest rows), but
-- upstream also reads them for lines other players receive:
-- PartyChat builds its party lines from Compat.GetQuestObjectives
-- and ns.QuestChatText (whose fallback title is Compat.GetQuestTitle),
-- and GroupFinder's Messages.QuestText falls back to Names.Quest /
-- Compat.GetQuestTitle when the client gives no quest link. Persian
-- on the wire scrambled {rt1}/link rendering in other clients' chat.
-- So: objectives are cloned before translation (upstream memoizes
-- one table per quest per moment, read-only for callers; mutating it
-- leaked Persian into every later reader, wire included), the
-- Persian->English objective label is remembered, and the three
-- wire entry points are wrapped to hand back English. Display
-- readers keep the Persian clone.
local wireObjectiveEnglish = {} -- "fa label counts" / "fa label" -> English
local wireObjectiveN = 0
local function rememberWireObjective(faLabel, enLabel, o)
	if not faLabel or not enLabel or faLabel == enLabel then return end
	if wireObjectiveN >= 512 then wireObjectiveEnglish, wireObjectiveN = {}, 0 end
	local counts = tostring(o.numFulfilled or "") .. "/"
		.. tostring(o.numRequired or "")
	wireObjectiveEnglish[faLabel .. " " .. counts] = enLabel .. " " .. counts
	wireObjectiveEnglish[faLabel] = enLabel
	wireObjectiveN = wireObjectiveN + 1
end
local function englishWireObjective(text)
	if type(text) ~= "string" or not hasLogical(text) then return text end
	local hit = wireObjectiveEnglish[text]
	if hit then return hit end
	-- "fa label 3/10" with counts moved since the display read.
	local label, counts = text:match("^(.-)%s+(%d+/%d+)$")
	if label and wireObjectiveEnglish[label] then
		return wireObjectiveEnglish[label] .. " " .. counts
	end
	return text
end

local patchWire -- defined with patchCompat (needs its originals)
local function patchCompat()
	local ns = Polestar
	local Compat = ns and ns.Compat
	if not Compat then return false end
	if Compat._faIRPatched then
		-- GroupFinder/PartyChat may load after the first patch:
		-- retry the wire wrappers on every install pass.
		if patchWire then patchWire() end
		return true
	end
	Compat._faIRPatched = true
	local origTitle, origObjectives = Compat.GetQuestTitle, Compat.GetQuestObjectives
	local function showing()
		return ns.Names and ns.Names.Language and ns.Names.Language() == LOCALE
	end
	-- The client's English quest title (never the Persian display
	-- title), for wire fallbacks; Codex record when the client
	-- does not know the quest.
	local function englishTitle(questID)
		if type(origTitle) == "function" then
			local ok, name = pcall(origTitle, questID)
			if ok and type(name) == "string" and name ~= ""
				and not hasLogical(name) then return name end
		end
		local X = ns.Codex
		if X and type(X.Quest) == "function" then
			local ok, rec = pcall(X.Quest, questID)
			if ok and type(rec) == "table" then
				local en = rec.title or rec.name
				if type(en) == "string" and en ~= ""
					and not hasLogical(en) then return en end
			end
		end
		return nil
	end
	patchWire = function()
		-- PartyChat objectives line: texts were built from the
		-- Persian display objectives; hand the wire English.
		local PC = ns.PartyChat
		if type(PC) == "table" and type(PC.ObjectivesLine) == "function"
			and not PC._faIRWirePatched then
			PC._faIRWirePatched = true
			local origLine = PC.ObjectivesLine
			function PC.ObjectivesLine(link, texts)
				if type(texts) == "table" then
					local clean = {}
					for i, t in ipairs(texts) do
						clean[i] = englishWireObjective(t)
					end
					texts = clean
				end
				return origLine(link, texts)
			end
		end
		-- Quest link for chat: a real client link is English and
		-- passes; the quoted-title fallback must not be the
		-- Persian display title.
		if type(ns.QuestChatText) == "function"
			and not ns._faIRQuestChatPatched then
			ns._faIRQuestChatPatched = true
			local origChatText = ns.QuestChatText
			function ns.QuestChatText(questID)
				local text = origChatText(questID)
				if type(text) ~= "string" or not hasLogical(text)
					or text:find("|Hquest:", 1, true) then
					return text
				end
				local en = englishTitle(questID)
				if not en then return nil end
				en = en:gsub("[%[%]]", "")
				if type(ns.Quoted) == "function" then
					local ok, q = pcall(ns.Quoted, en)
					if ok and type(q) == "string" then return q end
				end
				return '"' .. en .. '"'
			end
		end
		-- GroupFinder message quest text: link passes, the title
		-- fallback (Names.Quest, then Compat.GetQuestTitle -- both
		-- Persian for display) becomes the English title, else
		-- upstream's own "#id" fallback.
		local GF = ns.GroupFinder
		local Messages = type(GF) == "table" and type(GF.Private) == "table"
			and GF.Private.Messages or nil
		if type(Messages) == "table"
			and type(Messages.QuestText) == "function"
			and not Messages._faIRWirePatched then
			Messages._faIRWirePatched = true
			local origQuestText = Messages.QuestText
			function Messages.QuestText(id)
				local text = origQuestText(id)
				if type(text) ~= "string" or not hasLogical(text)
					or text:find("|Hquest:", 1, true) then
					return text
				end
				return englishTitle(id) or ("#" .. tostring(id))
			end
		end
	end
	-- Zone/area names: most upstream surfaces read Compat.GetMapName /
	-- GetAreaName directly (Journey, GoTo, Travel, Engine place lines),
	-- bypassing Names entirely, so zone names stayed English however
	-- WoWFA was set. Wrap them under the same WoWFA gate: namesZone
	-- off (or zoneMap 3) = client English, 1 = Persian, 2 = fa (en)
	-- via the gated Names.Cached. Originals kept for clientEnglish.
	local origGetMapName, origGetAreaName =
		Compat.GetMapName, Compat.GetAreaName
	Compat._faIROrigGetMapName = origGetMapName
	Compat._faIROrigGetAreaName = origGetAreaName
	local function gatedName(kinds, id)
		if not showing() or wowfaMode("zone") == 3 or type(id) ~= "number"
			or not (ns.Names and ns.Names.Cached) then return nil end
		for _, kind in ipairs(kinds) do
			local ok, name = pcall(ns.Names.Cached, kind, id)
			if ok and type(name) == "string" and name ~= "" then return name end
		end
		return nil
	end
	if type(origGetMapName) == "function" then
		function Compat.GetMapName(uiMapID)
			return gatedName({ "zone", "map" }, uiMapID) or origGetMapName(uiMapID)
		end
	end
	-- GetAreaName/GetZoneText are NOT wrapped: upstream compares them
	-- against client zone/bind text for goal completion; Persian there
	-- would break detection. Area display goes through Names.Area.
	if type(origTitle) ~= "function" or type(origObjectives) ~= "function" then
		patchWire()
		return true
	end
	function Compat.GetQuestTitle(questID)
		if showing() and wowfaMode("quest") ~= 3 and type(questID) == "number" and ns.Names.Cached then
			local ok, name = pcall(ns.Names.Cached, "quest", questID)
			if ok and type(name) == "string" and name ~= "" then return name end
		end
		return origTitle(questID)
	end
	local KIND = { kill = "npc", item = "item", object = "object", talk = "npc" }
	function Compat.GetQuestObjectives(questID)
		local src = origObjectives(questID)
		if not src or not showing() or not wowfaTextOn("questText")
			or wowfaMode("objective") == 3 then return src end
		-- Clone before translating: src is upstream's memoized
		-- table (one per quest per moment, read-only by contract).
		-- Mutating it in place leaked the Persian text into every
		-- later reader of the memo, PartyChat's wire lines among
		-- them, and the English source was lost for the moment.
		local out = {}
		for i, o in ipairs(src) do
			local copy = {}
			for k, v in pairs(o) do copy[k] = v end
			out[i] = copy
		end
		local rec
		if ns.Codex and ns.Codex.Quest then
			local ok, r = pcall(ns.Codex.Quest, questID)
			if ok then rec = r end
		end
		local label = Compat.ObjectiveLabel
		for _, o in ipairs(out) do
			if type(o.text) == "string" and o.text ~= "" and not hasLogical(o.text) then
				local name
				local want = label and label(o.text) or o.text
				for _, co in ipairs(rec and rec.objectives or {}) do
					local kind = KIND[co.type]
					if kind and co.id and (co.text == o.text or co.text == want
						or (label and label(co.text or "") == want)) then
						local ok, n = pcall(ns.Names.Get, kind, co.id)
						if ok and type(n) == "string" and n ~= "" then name = n break end
					end
				end
				if not name and #out == 1 and ns.Names.Cached then
					local ok, n = pcall(ns.Names.Cached, "objective", questID)
					if ok and type(n) == "string" and n ~= "" then name = n end
				end
				if name then
					local suffix = o.text:match("[:%s]*%d+%s*/%s*%d+%s*$") or ""
					rememberWireObjective(name, want, o)
					o.text = name .. suffix
				end
			end
		end
		return out
	end
	patchWire()
	return true
end

---------------------------------------------------------------------------
-- Applying / repairing the Persian data (see the load-order note above).
---------------------------------------------------------------------------

local function packLoaded()
	if not (C_AddOns and C_AddOns.IsAddOnLoaded) then return false end
	local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, PACK)
	return ok and loaded and true or false
end

local function interfaceCount()
	local ns = Polestar
	if not (ns and type(ns.L) == "table") then return 0 end
	local n = 0
	for _ in pairs(ns.L) do n = n + 1 end
	return n
end

-- Re-apply the stashed data after upstream Locale switched faIR away.
-- Success is verified, not assumed: faIR shown AND interface strings
-- present AND a name chunk answering AND guide texts registered.
-- The stash is dropped only on verified success; on failure it is
-- kept so the login retry can finish the job (previously repair
-- returned Language()==faIR and dropped the stash even with L empty
-- or the pack missing, leaving English for the session).
local function namesAnswer(stash)
	local ns = Polestar
	if not (ns and ns.Names and ns.Names.Cached) then return false end
	if stash and type(stash.names) == "table" then
		for _, chunk in ipairs(stash.names) do
			if type(chunk) == "table" and type(chunk.text) == "string"
				and wowfaMode(chunk.kind) ~= 3 then
				local id = tonumber(chunk.text:match("\n(%d+)\t"))
				if id then
					local ok, name = pcall(ns.Names.Cached, chunk.kind, id)
					if ok and type(name) == "string" and hasLogical(name) then
						return true
					end
					return false
				end
			end
		end
		-- Every chunk kind is gated off in WoWFA: presence cannot be
		-- probed through the gate, applied chunks are enough.
		return stash._faIRNamesApplied == true
	end
	-- No stash: the pack files applied (or did not) as a unit.
	return packLoaded() and interfaceCount() > 0
end

local function repair()
	local ns = Polestar
	if not (ns and ns.Names and type(ns.Names.Language) == "function") then
		return false
	end
	PolestarLanguage = LOCALE
	PolestarLanguageEarly = LOCALE
	local function shownFa()
		local ok, lang = pcall(ns.Names.Language)
		return ok and lang == LOCALE
	end
	local stash = PolestarFarsiData
	local already = shownFa() and interfaceCount() > 0
	local textsRegistered = nil
	if not already then
		if ns.Names.SetLanguage then pcall(ns.Names.SetLanguage, LOCALE) end
		if ns.GuideTexts and ns.GuideTexts.SetLanguage then
			pcall(ns.GuideTexts.SetLanguage, LOCALE)
		end
		if not stash and not packLoaded()
			and C_AddOns and C_AddOns.LoadAddOn then
			-- The pack had not loaded during Polestar's load (disabled
			-- then, or a first switch): loading it now runs its files
			-- with faIR already shown, so they apply directly and
			-- also stash (this addon is not loaded yet at boot).
			pcall(C_AddOns.LoadAddOn, PACK)
			stash = PolestarFarsiData
		end
	end
	if stash then
		if type(stash.interface) == "table" and type(ns.L) == "table" then
			for k, v in pairs(stash.interface) do ns.L[k] = v end
		end
		-- Names BEFORE texts: guide-text zone baking reads the zone
		-- chunk; registering texts first baked English (2026-12-19).
		-- Skip re-adding when the chunks already answer (no-wipe, or
		-- the pack applied them itself): AddChunk duplicates.
		if type(stash.names) == "table" and ns.Names.AddChunk
			and not stash._faIRNamesApplied and not namesAnswer(stash) then
			local allOk = true
			for _, chunk in ipairs(stash.names) do
				local ok = pcall(ns.Names.AddChunk, LOCALE, chunk.kind,
					chunk.lo, chunk.hi, chunk.text)
				if not ok then allOk = false end
			end
			stash._faIRNamesApplied = allOk or nil
		end
		if type(stash.texts) == "table" and ns.RegisterGuideTexts then
			local ok, registered = pcall(ns.RegisterGuideTexts,
				LOCALE, "guides", stash.texts)
			textsRegistered = ok and registered ~= false
		end
	end
	local interfaceOk = interfaceCount() > 0
	if interfaceOk and stash and type(stash.interface) == "table" then
		-- A sample stashed key must actually be in L (rawget: L's
		-- metatable answers the key itself for missing strings).
		for k in pairs(stash.interface) do
			interfaceOk = type(ns.L) == "table" and rawget(ns.L, k) ~= nil
			break
		end
	end
	local ok = shownFa() and interfaceOk and namesAnswer(stash)
		and (textsRegistered == true
			or (textsRegistered == nil and interfaceOk
				and (packLoaded() or already)))
	if ok then
		PolestarFarsiData = nil
		if ns.Fire then pcall(ns.Fire, "NAMES_LOADED") end
	elseif stash or interfaceOk then
		-- Partial data is better redrawn than not; the stash stays
		-- for the next repair attempt.
		if ns.Fire then pcall(ns.Fire, "NAMES_LOADED") end
	end
	return ok
end

-- Surfaces built/captured before the repair (Journey header label, Travel's
-- exposed caption tables) keep English until redrawn; force one redraw.
local function refreshSurfaces()
	local ns = Polestar
	if not ns then return end
	local Travel = ns.Nav and ns.Nav.Travel or ns.Travel
	if Travel and type(ns.L) == "table" then
		local map = {
			RIDE_TO = { boat = "Ride to the boat", zeppelin = "Ride to the zeppelin tower",
				airship = "Ride to the airship dock", tram = "Ride to the Deeprun Tram",
				portal = "Ride to the portal" },
			RIDING = { boat = "Riding the boat to %s", zeppelin = "Riding the zeppelin to %s",
				airship = "Riding the airship to %s", tram = "Riding the tram to %s" },
		}
		for field, keys in pairs(map) do
			if type(Travel[field]) == "table" then
				for kind, key in pairs(keys) do
					if type(ns.L[key]) == "string" then Travel[field][kind] = ns.L[key] end
				end
			end
		end
	end
	local JP = ns.UI and ns.UI.JourneyPanel
	if JP and JP.Refresh then pcall(JP.Refresh, true) end
	if JP and JP.head and JP.head.Label and type(ns.L) == "table" and ns.L["Journey"] then
		pcall(JP.head.Label.SetText, JP.head.Label, ns.L["Journey"])
	end
end

local function refreshTheme()
	local ns = Polestar
	if ns and ns.Theme and ns.Theme.Refresh then pcall(ns.Theme.Refresh) end
end

---------------------------------------------------------------------------
-- Slash command: /pfa and /polestarfarsi
---------------------------------------------------------------------------

-- Boot/patch steps are isolated: one failing patch (a Polestar
-- submodule not loaded yet, a frozen table, a missing frame) must
-- not stop the rest, and every step is retried on later
-- ADDON_LOADED / PLAYER_LOGIN.
local bootErrors = {}
local function safeCall(name, fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then
		bootErrors[#bootErrors + 1] = name .. ": " .. tostring(err)
		if PolestarFarsiDB and PolestarFarsiDB.debug then
			printLine("خطای راه‌اندازی در", name .. ":", tostring(err))
		end
	end
	return ok
end

local function status()
	local ns = Polestar
	local shown = ns and ns.Names and ns.Names.Language and ns.Names.Language() or "?"
	local setting = ns and ns.Language and ns.Language.Get and ns.Language.Get() or "?"
	printLine(("نسخه %s، حالت %s، تنظیم زبان %s، در حال نمایش %s"):format(VERSION, mode, setting, shown))
	printLine(("تنظیمات WoWFA: %s (npc %d، zone %d، quest %d، item %d، spell %d؛ 1=فارسی 2=فارسی+انگلیسی 3=انگلیسی)"):format(
		wowfaDB() and "دنبال می‌شود" or "نصب نیست، فارسی مستقل",
		wowfaMode("npc"), wowfaMode("zone"), wowfaMode("quest"),
		wowfaMode("item"), wowfaMode("spell")))
	printLine(("پک %s %s، رشته‌های رابط %d، هوک شکل‌دهی %s، %d رشته جارو شد"):format(
		PACK, packLoaded() and "بارگذاری شده" or "بارگذاری نشده", interfaceCount(),
		hookInstalled and "روشن" or "خاموش", swept))
	if #bootErrors > 0 then
		printLine("خطاهای راه‌اندازی:", table.concat(bootErrors, "; "))
	end
	if shown ~= LOCALE then
		printLine("فارسی نمایش داده نمی‌شود. /pfa fa آن را انتخاب می‌کند، بعد /reload.")
	elseif not packLoaded() then
		printLine(PACK .. " بارگذاری نشده است: در فهرست AddOns فعالش کن، بعد /reload.")
	end
end

local function setMode(newMode)
	mode = newMode
	if newMode == "off" then restoreChatFonts() end
	if type(PolestarFarsiDB) == "table" then
		PolestarFarsiDB.mode = newMode
		PolestarFarsiDB.modeVersion = 2
	end
	printLine("حالت:", newMode, "(برای متنی که از حالا تنظیم می‌شود اعمال می‌شود؛ برای بقیه /reload کن)")
end

local function slash(msg)
	local cmd = (msg or ""):match("^%s*(%S*)") or ""
	cmd = cmd:lower()
	if cmd == "" or cmd == "status" then
		local ok, err = pcall(status)
		if not ok then printLine("خطای وضعیت:", tostring(err)) end
	elseif cmd == "shape" or cmd == "manual" or cmd == "off" then
		setMode(cmd)
	elseif cmd == "fa" or cmd == "fair" or cmd == "persian" then
		local ns = Polestar
		if ns and ns.Language and ns.Language.Set and ns.Language.Set(LOCALE) then
			printLine("فارسی (faIR) انتخاب شد. برای اعمالش /reload تایپ کن.")
		else
			printLine("تنظیم زبان Polestar در دسترس نیست.")
		end
	elseif cmd == "debug" then
		-- Prints tooltip layout errors (خطای تول‌تیپ) instead of
		-- swallowing them; for screenshots when a tooltip misbehaves.
		PolestarFarsiDB = PolestarFarsiDB or {}
		PolestarFarsiDB.debug = not PolestarFarsiDB.debug
		printLine(PolestarFarsiDB.debug and "حالت دیباگ روشن شد." or "حالت دیباگ خاموش شد.")
	elseif cmd == "guide" or cmd == "help" then
		guideLines()
	elseif cmd == "en" or cmd == "english" or cmd == "game" then
		local ns = Polestar
		local name = cmd == "game" and "game" or "enUS"
		if ns and ns.Language and ns.Language.Set and ns.Language.Set(name) then
			printLine(("زبان روی %s تنظیم شد. برای اعمالش /reload تایپ کن."):format(name))
		end
	else
		printLine("کاربرد: /pfa [status|guide|shape|manual|off|fa|en|game|debug]")
	end
end

SLASH_POLESTARFARSI1 = "/pfa"
SLASH_POLESTARFARSI2 = "/polestarfarsi"
if type(SlashCmdList) == "table" then SlashCmdList["POLESTARFARSI"] = slash end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------

local function onAddonLoaded()
	-- Our saved variables arrive only now, after the files ran.
	if type(PolestarFarsiDB) ~= "table" then PolestarFarsiDB = {} end
	local db = PolestarFarsiDB
	if type(db.modeVersion) ~= "number" or db.modeVersion < 2 then
		-- 0.1.0 saved its shape_only default into the DB; that default
		-- rendered reversed in game. WoWFA migrated every saved mode to
		-- manual the same way. An explicit off is respected.
		if db.mode == "shape" then db.mode = "manual" end
		db.modeVersion = 2
	end
	if db.mode == "shape" or db.mode == "manual" or db.mode == "off" then
		mode = db.mode
	else
		db.mode = mode
	end
	-- Saved mode arrives only now; if it is off, undo any chat face a
	-- Persian line already took under the default mode.
	if mode == "off" then restoreChatFonts() end
	if PolestarLanguage == LOCALE or PolestarLanguageEarly == LOCALE then
		db.seen = true
		db.optedOut = nil
		repair()
		return
	end
	if db.seen or db.optedOut then return end
	db.seen = true
	if PolestarLanguage == nil then
		-- First install while following the game: installing this addon
		-- is the choice of Persian. One /reload applies it everywhere.
		PolestarLanguage = LOCALE
		PolestarLanguageEarly = LOCALE
		printLine("فارسی (faIR) برای Polestar انتخاب شد. یک بار /reload تایپ کن تا اعمال شود.")
		printLine("برای برگرداندن: /pfa en (انگلیسی) یا /pfa game (دنباله‌روی از بازی)، بعد /reload.")
		printLine("تنظیم اسم‌ها: تنظیمات Polestar > عمومی > فارسی. راهنما: /pfa guide")
	else
		printLine(("زبان Polestar %s است و همان‌طور می‌ماند. /pfa fa فارسی را انتخاب می‌کند، بعد /reload.")
			:format(tostring(PolestarLanguage)))
	end
end

local function installPatches(lateWoWFA)
	safeCall("collectRoots", collectRoots)
	safeCall("installHook", installHook)
	safeCall("installTooltipHook", installTooltipHook)
	safeCall("installButtonHook", installButtonHook)
	safeCall("patchTooltipEntryPoints", patchTooltipEntryPoints)
	safeCall("patchLanguage", patchLanguage)
	safeCall("patchLanguageCommand", patchLanguageCommand)
	safeCall("patchPrint", patchPrint)
	safeCall("patchRecorderBindings", patchRecorderBindings)
	safeCall("patchChatFrames", patchChatFrames)
	safeCall("patchTheme", patchTheme)
	safeCall("patchNames", patchNames)
	safeCall("patchGuideTexts", patchGuideTexts, lateWoWFA)
	safeCall("patchCompat", patchCompat)
	safeCall("installFaToggle", installFaToggle)
end

local events = nil
if CreateFrame then
	local ok, frame = pcall(CreateFrame, "Frame")
	if ok then events = frame end
end
if events then
	pcall(events.RegisterEvent, events, "ADDON_LOADED")
	pcall(events.RegisterEvent, events, "PLAYER_LOGIN")
	pcall(events.RegisterEvent, events, "PLAYER_REGEN_ENABLED")
	pcall(events.SetScript, events, "OnEvent", function(_, event, arg)
		if event == "ADDON_LOADED" then
			-- Late-loading Polestar submodules / WoWFA: retry every
			-- patch (all idempotent) and pick up WoWFA's listener.
			installPatches(arg == "WoWFA")
			if arg == ADDON then safeCall("onAddonLoaded", onAddonLoaded) end
		elseif event == "PLAYER_LOGIN" then
			installPatches()
			if C_Timer and C_Timer.After then
				C_Timer.After(1, function() safeCall("installFaToggle", installFaToggle) end)
				C_Timer.After(4, function() safeCall("installFaToggle", installFaToggle) end)
				C_Timer.After(10, function() safeCall("installFaToggle", installFaToggle) end)
			end
			safeCall("registerFarsiOptions", registerFarsiOptions)
			safeCall("registerWoWFAListener", registerWoWFAListener,
				guideTextsOrig ~= nil)
			if PolestarLanguage == LOCALE then
				local rok, repaired = pcall(repair)
				if not rok or not repaired then
					printLine("دادهٔ فارسی کامل اعمال نشد؛ "
						.. "بررسی کن هر دو ادان فعال باشند، بعد /reload. "
						.. "(/pfa status)")
				end
				safeCall("refreshTheme", refreshTheme)
				safeCall("refreshSurfaces", refreshSurfaces)
				safeCall("sweep", sweep)
				-- Guide window and trackers build lazily after login; sweep
				-- again so no logical Persian label survives unshaped.
				if C_Timer and C_Timer.After then
					C_Timer.After(1, function() safeCall("sweep", sweep) end)
					C_Timer.After(4, function() safeCall("sweep", sweep) end)
					C_Timer.After(10, function() safeCall("sweep", sweep) end)
				end
				if not packLoaded() then
					printLine(PACK .. " بارگذاری نشده است، پس Polestar انگلیسی می‌ماند. "
						.. "هم PolestarFarsi و هم " .. PACK .. " را فعال کن، بعد /reload.")
				end
				-- Missing Polestar subfolders / WoWFA note (once per login).
				-- Polestar itself is a hard TOC dependency: without it the
				-- game refuses to load this addon and says so in AddOns.
				local missing = {}
				for _, name in ipairs({ "Polestar_Language", "Polestar_Guides",
					"Polestar_Options" }) do
					local okInfo, infoName = false, nil
					if C_AddOns and C_AddOns.GetAddOnInfo then
						okInfo, infoName = pcall(C_AddOns.GetAddOnInfo, name)
					end
					if C_AddOns and C_AddOns.GetAddOnInfo and not (okInfo and infoName) then
						missing[#missing + 1] = name
					end
				end
				if #missing > 0 then
					printLine("پوشه‌های Polestar ناقص‌اند (" .. table.concat(missing, "، ")
						.. "): Polestar را کامل نصب و فعال کن، بعد /reload.")
				end
				if not wowfaDB() and not (PolestarFarsiDB and PolestarFarsiDB.wowfaNote) then
					if type(PolestarFarsiDB) == "table" then
						PolestarFarsiDB.wowfaNote = true
					end
					printLine("WoWFA نصب نیست؛ فارسی مستقل کار می‌کند. تنظیم اسم‌ها: تنظیمات Polestar > عمومی > فارسی.")
				end
			end
		elseif event == "PLAYER_REGEN_ENABLED" and sweepPending then
			safeCall("sweep", sweep)
		end
	end)
end

---------------------------------------------------------------------------
-- Boot, in this order: hook and patches first (so the repair's redraws
-- already shape and take the Vazirmatn face), then the repair itself when
-- faIR was the saved choice. Polestar's saved variables are readable here:
-- it is our dependency, so it loaded, ADDON_LOADED included, before us.
---------------------------------------------------------------------------

installPatches()
if PolestarLanguage == LOCALE or PolestarLanguageEarly == LOCALE then
	safeCall("repair", repair)
	safeCall("refreshSurfaces", refreshSurfaces)
	local loggedIn = false
	if Polestar and Polestar.IsLoggedIn then
		local ok, v = pcall(Polestar.IsLoggedIn)
		loggedIn = ok and v and true or false
	end
	if loggedIn then
		safeCall("registerFarsiOptions", registerFarsiOptions)
		safeCall("refreshTheme", refreshTheme)
		safeCall("sweep", sweep)
	end
end

-- Small public surface (also what the headless tests drive).
PolestarFarsi = {
	version = VERSION,
	locale = LOCALE,
	font = FONT,
	mode = function() return mode end,
	setMode = setMode,
	shapeText = shapeText,
	shapeChatText = shapeChatText,
	hasLogical = hasLogical,
	hasPresentation = hasPresentation,
	rtlBase = rtlBase,
	persianDominant = rtlBase, -- legacy name; first-strong direction now
	status = status,
	repair = repair,
	sweep = sweep,
	toggleLanguage = toggleLanguage,
	faToggleButton = function() return faToggleButton end,
	translateCaption = translateCaption,
	translateRecorder = function(text)
		return translateKnown(text, RECORDER_KEYS)
	end,
	translateRecorderPanel = translateRecorderPanel,
	translateTrailRecord = function(text)
		return translateKnown(text, TRAIL_RECORD_KEYS)
	end,
	normalizeText = normalizeText,
	fixTooltip = fixTooltip,
	isOwned = isOwned,
	wowfaMode = wowfaMode,
	setNameSetting = setNameSetting,
	registerFarsiOptions = registerFarsiOptions,
	openFarsiSettings = openFarsiSettings,
	bootErrors = bootErrors,
}
