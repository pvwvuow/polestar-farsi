-- WoWFA Shape.lua - Arabic-script reshaper (+ optional manual bidi) for WoW font strings.
-- WoW draws characters exactly as given, so Persian letters must be turned into
-- their presentation forms (isolated / initial / medial / final) by us:
--   1. map each Persian/Arabic letter to the right form according to joining
--      context, with ZWNJ breaks and lam-alef ligatures  (M.shape_only),
--   2. optionally reorder runs per line (M.line): RTL runs character-reversed,
--      Latin/digit/number runs kept left-to-right. Only needed when the game
--      client does NOT run its own bidi pass (see Core.lua modes).
-- rc10: M.line also carries colour codes (|cffRRGGBB ... |r) through the
-- reordering: every character keeps its colour while it is reshaped and moved,
-- and the codes are written again around the final visual runs.
-- Input is logical UTF-8 Persian text.

local M = {}

local RJ = 1 -- right-joining (connects to the previous letter only)
local DJ = 2 -- dual-joining (connects both ways)
-- letter codepoint -> { class, iso, fin, ini, med }  (ini/med only for DJ)
-- forms live in Arabic Presentation Forms-A/B and are NOT adjacent to the base
-- letter. Every code below was checked against the Unicode decomposition data
-- (<isolated>/<final>/<initial>/<medial> -> base letter).
local F = {}
local function d(letter, form) -- dual-joining: iso/fin/ini/med consecutive
    F[letter] = { DJ, form, form + 1, form + 2, form + 3 }
end
local function r(letter, form) -- right-joining: iso/fin consecutive
    F[letter] = { RJ, form, form + 1 }
end
local function hj(letter, form) -- hamza: never joins, single form
    F[letter] = { RJ, form, form }
end

hj(0x0621, 0xFE80) -- hamza (does not join)
r(0x0622, 0xFE81) -- alef madda
r(0x0623, 0xFE83) -- alef hamza above
r(0x0624, 0xFE85) -- waw hamza
r(0x0625, 0xFE87) -- alef hamza below
d(0x0626, 0xFE89) -- yeh hamza
r(0x0627, 0xFE8D) -- alef
d(0x0628, 0xFE8F) -- be
r(0x0629, 0xFE93) -- te marbuta (iso/fin only)
d(0x062A, 0xFE95) -- te
d(0x062B, 0xFE99) -- the
d(0x062C, 0xFE9D) -- jim
d(0x062D, 0xFEA1) -- hah
d(0x062E, 0xFEA5) -- khah
r(0x062F, 0xFEA9) -- dal
r(0x0630, 0xFEAB) -- thal
r(0x0631, 0xFEAD) -- re
r(0x0632, 0xFEAF) -- zeh
d(0x0633, 0xFEB1) -- sin
d(0x0634, 0xFEB5) -- shin
d(0x0635, 0xFEB9) -- sad
d(0x0636, 0xFEBD) -- dad
d(0x0637, 0xFEC1) -- tah
d(0x0638, 0xFEC5) -- zah
d(0x0639, 0xFEC9) -- ain
d(0x063A, 0xFECD) -- ghain
d(0x0641, 0xFED1) -- fe
d(0x0642, 0xFED5) -- qaf
d(0x0643, 0xFED9) -- kaf (arabic)
d(0x0644, 0xFEDD) -- lam
d(0x0645, 0xFEE1) -- mim
d(0x0646, 0xFEE5) -- noon
d(0x0647, 0xFEE9) -- heh
r(0x0648, 0xFEED) -- vav
r(0x0649, 0xFEEF) -- alef maksura
d(0x064A, 0xFEF1) -- yeh (arabic)
d(0x067E, 0xFB56) -- pe
d(0x0686, 0xFB7A) -- che
r(0x0698, 0xFB8A) -- zhe
d(0x06A9, 0xFB8E) -- kaf (persian)
d(0x06AF, 0xFB92) -- gaf
d(0x06CC, 0xFBFC) -- yeh (persian)
r(0x06C0, 0xFBA4) -- heh with yeh above
d(0x06AD, 0xFBD3) -- ng

local HAMZA = 0x0621
local LAM = 0x0644
local LAM_ALEF = { -- lam + alef variant -> ligature (iso, fin)
    [0x0622] = { 0xFEF5, 0xFEF6 },
    [0x0623] = { 0xFEF7, 0xFEF8 },
    [0x0625] = { 0xFEF9, 0xFEFA },
    [0x0627] = { 0xFEFB, 0xFEFC },
}

local ZWNJ = 0x200C

local function is_mark(cp) -- combining marks: transparent, never join
    return (cp >= 0x0610 and cp <= 0x061A) or (cp >= 0x064B and cp <= 0x065F)
        or cp == 0x0670 or (cp >= 0x06D6 and cp <= 0x06DC)
        or (cp >= 0x06DF and cp <= 0x06E4) or cp == 0x06E7 or cp == 0x06E8
        or (cp >= 0x06EA and cp <= 0x06ED)
end

local function is_arabic(cp)
    return (cp >= 0x0600 and cp <= 0x06FF) or (cp >= 0xFB50 and cp <= 0xFDFF) or (cp >= 0xFE70 and cp <= 0xFEFF)
end

local function is_alnum(cp) -- Latin letters and digits (ASCII + Persian/Arabic-Indic digits)
    return cp ~= nil
        and ((cp >= 0x41 and cp <= 0x5A) or (cp >= 0x61 and cp <= 0x7A) or (cp >= 0x30 and cp <= 0x39)
        or (cp >= 0x6F0 and cp <= 0x6F9) or (cp >= 0x660 and cp <= 0x669))
end

-- glue characters that belong to a number / token ONLY when they sit inside it
local GLUE_MID = { [0x2E] = true, [0x2C] = true, [0x66C] = true, [0x66B] = true, [0x2F] = true, [0x2D] = true, [0x5F] = true, [0x3A] = true, [0x27] = true, [0x26] = true }

local function decode(s)
    local cps = {}
    local i = 1
    local n = #s
    while i <= n do
        local b = string.byte(s, i)
        local cp, step
        if b < 0x80 then
            cp, step = b, 1
        elseif b < 0xE0 then
            cp, step = (b - 0xC0) * 64 + (string.byte(s, i + 1) or 0) - 0x80, 2
        elseif b < 0xF0 then
            cp, step = (b - 0xE0) * 4096 + ((string.byte(s, i + 1) or 0) - 0x80) * 64 + (string.byte(s, i + 2) or 0) - 0x80, 3
        else
            cp, step = (b - 0xF0) * 262144 + ((string.byte(s, i + 1) or 0) - 0x80) * 4096 + ((string.byte(s, i + 2) or 0) - 0x80) * 64 + (string.byte(s, i + 3) or 0) - 0x80, 4
        end
        cps[#cps + 1] = cp
        i = i + step
    end
    return cps
end

local function encode(cp)
    if cp < 0x80 then
        return string.char(cp)
    end
    if cp < 0x800 then
        return string.char(0xC0 + math.floor(cp / 64), 0x80 + cp % 64)
    end
    if cp < 0x10000 then
        return string.char(0xE0 + math.floor(cp / 4096), 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64)
    end
    return string.char(0xF0 + math.floor(cp / 262144), 0x80 + math.floor(cp / 4096) % 64, 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64)
end

-- ---------------------------------------------------------------- reshaping
-- cols (optional) = one colour id per input codepoint; the second result is the
-- colour id per OUTPUT codepoint (a lam-alef ligature keeps the lam's colour).
function M.reshape(cps, cols)
    local n = #cps
    local out = {}
    local oc = cols and {} or nil
    local i = 1
    while i <= n do
        local cp = cps[i]
        if cp == ZWNJ then
            i = i + 1 -- breaks joining, renders nothing
        elseif is_mark(cp) then
            out[#out + 1] = cp
            if oc then
                oc[#out] = cols[i]
            end
            i = i + 1
        else
            local f = F[cp]
            if not f then
                out[#out + 1] = cp
                if oc then
                    oc[#out] = cols[i]
                end
                i = i + 1
            else
                -- previous join: skip combining marks only, STOP at ZWNJ
                local prev_ok = false
                local j = i - 1
                while j >= 1 and is_mark(cps[j]) do
                    j = j - 1
                end
                if j >= 1 and cps[j] ~= ZWNJ then
                    local pf = F[cps[j]]
                    prev_ok = pf ~= nil and pf[1] == DJ
                end
                -- next letter: skip combining marks only, ZWNJ blocks
                local k = i + 1
                while k <= n and is_mark(cps[k]) do
                    k = k + 1
                end
                local next_cp = (k <= n and cps[k] ~= ZWNJ) and cps[k] or nil
                local lam = (cp == LAM and next_cp and LAM_ALEF[next_cp]) or nil
                if lam then
                    out[#out + 1] = prev_ok and lam[2] or lam[1]
                    if oc then
                        oc[#out] = cols[i]
                    end
                    -- Marks between lam and alef (لَا, لٰا) belong to the
                    -- ligature cluster: emit them after it, never drop.
                    for m = i + 1, k - 1 do
                        out[#out + 1] = cps[m]
                        if oc then
                            oc[#out] = cols[m]
                        end
                    end
                    i = k + 1 -- consume lam + marks + alef
                else
                    local form
                    if f[1] == DJ then
                        local next_joins = next_cp ~= nil and next_cp ~= HAMZA and F[next_cp] ~= nil
                        if prev_ok and next_joins then
                            form = f[5] -- medial
                        elseif prev_ok then
                            form = f[3] -- final
                        elseif next_joins then
                            form = f[4] -- initial
                        else
                            form = f[2] -- isolated
                        end
                    else
                        form = prev_ok and f[3] or f[2]
                    end
                    out[#out + 1] = form
                    if oc then
                        oc[#out] = cols[i]
                    end
                    i = i + 1
                end
            end
        end
    end
    return out, oc
end

local function to_string(cps)
    local out = {}
    for i = 1, #cps do
        out[i] = encode(cps[i])
    end
    return table.concat(out)
end

-- logical text -> logical text with presentation forms (no reordering)
function M.shape_only(text)
    return to_string((M.reshape(decode(text))))
end

-- ------------------------------------------------------------------- bidi
-- Bidi-mirrored glyphs (Unicode Bidi_Mirrored): in an RTL run the
-- glyph itself flips, like parentheses. Guillemets were missing, so
-- «برادری دیفیاس» drew with the chevrons pointing the wrong way
-- (screenshot 2026-12-19); mirrored, the opening « shows as » on the
-- right and the closing » as « on the left: »برادری دیفیاس«.
local MIRROR = { ["("] = ")", [")"] = "(", ["["] = "]", ["]"] = "[", ["{"] = "}", ["}"] = "{", ["<"] = ">", [">"] = "<", ["«"] = "»", ["»"] = "«", ["‹"] = "›", ["›"] = "‹" }

-- 1.2.5 (the owner 2 Dec: "Fish Bowl: All Stats 8٪ افزایش" showed the ٪ in front of Fish): the Persian percent
-- sign is an Arabic-script character, so it was cut off its number when that number sits in a Latin run
-- ("All Stats 8"). True when the sign follows a number whose last strong neighbour is a Latin letter: the
-- sign then stays with the number. After Persian text nothing changes.
local function latin_number_before(cps, idx)
    local c = cps[idx - 1]
    if not (c and ((c >= 0x30 and c <= 0x39) or (c >= 0x6F0 and c <= 0x6F9) or (c >= 0x660 and c <= 0x669))) then
        return false
    end
    for j = idx - 2, 1, -1 do
        c = cps[j]
        if (c >= 0x41 and c <= 0x5A) or (c >= 0x61 and c <= 0x7A) then
            return true
        end
        local digit = (c >= 0x6F0 and c <= 0x6F9) or (c >= 0x660 and c <= 0x669)
        if not digit and is_arabic(c) then
            return false
        end
    end
    return false
end

-- Bracket pairs the reorder keeps with their content: ( ) [ ] and the
-- Persian quotation marks « ». A pair that holds only Latin/numbers
-- stays inside that Latin run; a pair that holds Persian letters is a
-- neutral that resolves RTL (and mirrors).
local BRACKET_PAIR = {
    [0x28] = { 0x28, 0x29 }, [0x29] = { 0x28, 0x29 },
    [0x5B] = { 0x5B, 0x5D }, [0x5D] = { 0x5B, 0x5D },
    [0xAB] = { 0xAB, 0xBB }, [0xBB] = { 0xAB, 0xBB },
}

-- Arabic-script LETTERS only: the Persian comma/semicolon/question
-- mark, percent and decimal separators, digits and combining marks are
-- not Persian text for the "does this pair hold Persian" decision.
local function is_persian_letter(c)
    if not is_arabic(c) then return false end
    if (c >= 0x6F0 and c <= 0x6F9) or (c >= 0x660 and c <= 0x669) then return false end
    if c == 0x60C or c == 0x61B or c == 0x61F or c == 0x6D4 then return false end
    if c >= 0x66A and c <= 0x66D then return false end
    if is_mark(c) then return false end
    return true
end

-- Content span (lo, hi) of the bracket pair the character at idx belongs
-- to, or nil when it has no partner.
local function bracket_span(cps, idx, open_cp, close_cp)
    local cp = cps[idx]
    local depth = 0
    if cp == open_cp then
        for j = idx, #cps do
            if cps[j] == open_cp then depth = depth + 1
            elseif cps[j] == close_cp then
                depth = depth - 1
                if depth == 0 then return idx + 1, j - 1 end
            end
        end
    else
        for j = idx, 1, -1 do
            if cps[j] == close_cp then depth = depth + 1
            elseif cps[j] == open_cp then
                depth = depth - 1
                if depth == 0 then return j + 1, idx - 1 end
            end
        end
    end
    return nil
end

-- true when idx sits inside a bracket pair whose content is Latin only
local function inside_latin_pair(cps, idx)
    for _, pair in ipairs({ { 0x28, 0x29 }, { 0x5B, 0x5D }, { 0xAB, 0xBB } }) do
        local open_cp, close_cp = pair[1], pair[2]
        local depth = 0
        for j = idx - 1, 1, -1 do
            if cps[j] == close_cp then depth = depth + 1
            elseif cps[j] == open_cp then
                if depth == 0 then
                    local lo, hi = bracket_span(cps, j, open_cp, close_cp)
                    if lo and hi >= idx then
                        local latin = false
                        for x = lo, hi do
                            if is_persian_letter(cps[x]) then return false end
                            if is_alnum(cps[x]) then latin = true end
                        end
                        return latin
                    end
                    break
                end
                depth = depth - 1
            end
        end
    end
    return false
end

local function classify(cps, idx)
    local cp = cps[idx]
    if is_alnum(cp) then
        return "L"
    end
    if cp == 0x66A and latin_number_before(cps, idx) then
        return "L"
    end
    -- A bracket pair around a Latin/number run stays with that run
    -- ("Dire Condor (54%) در خانه است"): as neutrals the closing
    -- bracket resolved RTL, mirrored, and landed in front of the
    -- name ("(Dire Condor (54%"). But a pair holding Persian text
    -- resolves RTL even when it ends in a number: "«خاک زهرآلود
    -- (بخش ۴)»" showed the closing bracket unmirrored after the ۴
    -- ("»۴) بخش)") because the digit made it Latin (2026-12-19).
    -- Decide by the pair's content, not the adjacent character:
    -- Persian letter inside -> neutral (RTL, mirrored); only
    -- Latin/digits inside -> L. { } < > « » need no rule here: as
    -- neutrals they resolve RTL and their glyphs mirror in M.bidi.
    if cp == 0x22 then
        -- Straight double quotes pair up in order of appearance. A pair
        -- holding only Latin text stays glued to it ("کلید "Not
        -- enough rage" را ..."); an unpaired quote or one around Persian
        -- text is a plain neutral.
        local n_before = 0
        for j = 1, idx - 1 do
            if cps[j] == 0x22 then n_before = n_before + 1 end
        end
        local lo, hi
        if n_before % 2 == 0 then
            for j = idx + 1, #cps do
                if cps[j] == 0x22 then lo, hi = idx + 1, j - 1 break end
            end
        else
            for j = idx - 1, 1, -1 do
                if cps[j] == 0x22 then lo, hi = j + 1, idx - 1 break end
            end
        end
        if lo then
            local has_latin = false
            for j = lo, hi do
                if is_persian_letter(cps[j]) then return "N" end
                if is_alnum(cps[j]) then has_latin = true end
            end
            if has_latin then return "L" end
        end
        return "N"
    end
    local pair = BRACKET_PAIR[cp]
    if pair then
        local open_cp, close_cp = pair[1], pair[2]
        local lo, hi = bracket_span(cps, idx, open_cp, close_cp)
        if lo then
            local has_latin = false
            for j = lo, hi do
                local c = cps[j]
                if is_persian_letter(c) then
                    return "N"
                end
                if is_alnum(c) then has_latin = true end
            end
            if has_latin then return "L" end
            return "N"
        end
        -- Unmatched ( or [: keep the old adjacent-character rule,
        -- except a Persian digit neighbour is not Latin. An unmatched
        -- guillemet is a plain neutral.
        if open_cp ~= 0xAB then
            local adj = (cp == open_cp) and cps[idx + 1] or cps[idx - 1]
            if adj and ((adj >= 0x41 and adj <= 0x5A)
                or (adj >= 0x61 and adj <= 0x7A)
                or (adj >= 0x30 and adj <= 0x39)
                or adj == 0x2B or adj == 0x2D or adj == 0x25) then
                return "L"
            end
        end
        return "N"
    end
    -- Persian comma / semicolon inside a bracket pair that holds only
    -- Latin text ("(Key Bindings، Polestar)") belongs to that Latin
    -- run. As an RTL character it split the pair in two and the
    -- brackets, the quote before them and the list swapped places:
    -- `"X" (Key Bindings، Polestar)` read `(Polestar ،X" (Key Bindings`.
    if cp == 0x60C or cp == 0x61B then
        if inside_latin_pair(cps, idx) then return "L" end
        -- A Persian comma/semicolon BETWEEN two English names
        -- ("Stormwind، Un'Goro", "Aged، Dying") belongs to the English
        -- list, like the ASCII comma already does (UAX#9 N1: a neutral
        -- between two Latin runs is Latin). As an Arabic-script
        -- character it cut the list in two: the names swapped places and
        -- the comma landed in FRONT of the name it follows
        -- ("Un'Goro ،Stormwind"), which reads like a stray leading
        -- comma in a tooltip. Before Persian text nothing changes.
        local p = cps[idx - 1]
        local j = idx + 1
        if cps[j] == 0x20 then j = j + 1 end
        local nx = cps[j]
        local function letter(c)
            return c ~= nil and ((c >= 0x41 and c <= 0x5A) or (c >= 0x61 and c <= 0x7A))
        end
        if (letter(p) or p == 0x29) and letter(nx) then return "L" end
    end
    if is_arabic(cp) then
        return "R"
    end
    local p, nx = cps[idx - 1], cps[idx + 1]
    if cp == 0x24 then -- $token prefix
        return is_alnum(nx) and "L" or "N"
    elseif cp == 0x25 then -- 16%
        return is_alnum(p) and "L" or "N"
    elseif cp == 0x2B or (cp == 0x2D and not is_alnum(p)) then -- +10, -10, Mythic+
        if is_alnum(nx) or (is_alnum(p) and not is_alnum(nx)) then
            return "L"
        end
        return "N"
    elseif GLUE_MID[cp] then -- 3.5  12:30  Zul'Aman  5-10
        return (is_alnum(p) and is_alnum(nx)) and "L" or "N"
    end
    return "N"
end

-- cols (optional) = one colour id per codepoint. Without it the result is the
-- visual string; with it the result is the list of visual characters and the
-- list of their colour ids.
function M.bidi(cps, cols)
    local runs = {}
    local cur, curc, kind = {}, {}, nil
    local function flush()
        if #cur > 0 then
            runs[#runs + 1] = { kind = kind, cps = cur, cols = curc }
        end
    end
    for idx, cp in ipairs(cps) do
        local k = classify(cps, idx)
        if k ~= kind then
            flush()
            cur, curc, kind = {}, {}, k
        end
        cur[#cur + 1] = cp
        curc[#curc + 1] = cols and cols[idx] or 0
    end
    flush()

    -- 1.2.4 (the owner 29 Nov: "8 TA 13 damage" showed 13 on the far side of damage): UAX#9 W7 / N1. A number that
    -- follows Persian (not Latin text) is a European number: it counts as R when the neutrals around it are
    -- resolved, so it does NOT merge with the Latin word after it. The logical "8 TA 13 damage" is then
    -- shown as 8, TA, 13 and damage at the left end, which reads 8 TA 13 damage from the right. A number
    -- after Latin text stays inside that Latin run ("Serpent Sting 6%", "Rank 5"), money keeps its order
    -- ("3 Silver, 46 Copper").
    do
        local function has_letter(run)
            for _, cp in ipairs(run.cps) do
                if (cp >= 0x41 and cp <= 0x5A) or (cp >= 0x61 and cp <= 0x7A) then
                    return true
                end
            end
            return false
        end
        -- A number glued to its unit stays one Latin run with it:
        -- money ("3 Silver") and the XP line's rate ("580 XP/h",
        -- screenshot 2026-12-19: 580 detached as a European number
        -- and XP/h merged across the · into the next segment, so
        -- the line read 580, then 17m 50h · XP/h). A plain Latin
        -- word after a number still detaches ("13 damage").
        local UNITS = {
            gold = true, silver = true, copper = true,
            xp = true, hp = true, mp = true, yd = true, yds = true,
            lvl = true, lv = true, dps = true, hps = true,
            min = true, mins = true, sec = true, secs = true,
            hr = true, hrs = true, kg = true, km = true,
        }
        local function money_next(ri)
            local j = ri + 1
            while runs[j] and runs[j].kind == "N" do
                j = j + 1
            end
            local nx = runs[j]
            if not nx or nx.kind ~= "L" then
                return false
            end
            local w = {}
            for _, cp in ipairs(nx.cps) do
                if (cp >= 0x41 and cp <= 0x5A) or (cp >= 0x61 and cp <= 0x7A) then
                    w[#w + 1] = string.char(cp)
                else
                    break
                end
            end
            return UNITS[string.lower(table.concat(w))] == true
        end
        -- A bracket classified L (Latin/number pair, "(340 XP)") is
        -- part of that Latin unit, never a European number: detached,
        -- it landed on the far side of its number ("340 XP)(").
        local function has_bracket(run)
            for _, cp in ipairs(run.cps) do
                if cp == 0x28 or cp == 0x29 or cp == 0x5B or cp == 0x5D then
                    return true
                end
            end
            return false
        end
        local prev = "R"
        for ri, run in ipairs(runs) do
            if run.kind == "R" then
                prev = "R"
            elseif run.kind == "L" then
                if has_letter(run) or has_bracket(run) then
                    prev = "L"
                elseif prev == "R" and not money_next(ri) then
                    run.kind = "E"
                end
            end
        end
    end

    -- neutrals: UAX#9 N1/N2 - a whole neutral run SEQUENCE takes the
    -- direction of the strong types at its two edges (L..L -> L, R..R ->
    -- R, mixed -> base RTL). lane-b16: resolving per-run made "Thieves'"
    -- detach (its ' looked at an unresolved neighbour) and multi-word
    -- names lose their words.
    local i = 1
    while i <= #runs do
        if runs[i].kind == "N" then
            local j = i
            while j <= #runs and runs[j].kind == "N" do
                j = j + 1
            end
            local left = (i > 1 and runs[i - 1].kind) or "R"
            local right = (j <= #runs and runs[j].kind) or "R"
            if left == "E" then
                left = "R"
            end
            if right == "E" then
                right = "R"
            end
            local k = (left == right) and left or "R"
            -- A · / • separator is a segment boundary, not glue:
            -- "580 XP/h · 50h 17m تا لول" merged XP/h with 50h into
            -- one Latin run and read scrambled (screenshot
            -- 2026-12-19). Resolve it RTL so each segment keeps
            -- its own place in the reading order.
            if k == "L" then
                for x = i, j - 1 do
                    for _, cp in ipairs(runs[x].cps) do
                        if cp == 0xB7 or cp == 0x2022 then
                            k = "R"
                            break
                        end
                    end
                    if k == "R" then break end
                end
            end
            -- A breadcrumb / menu-path arrow (" > ", " < ", " › ", " → ")
            -- between two Latin names is a segment boundary too:
            -- "تنظیمات > Discovery > Lookup" merged Discovery > Lookup
            -- into one LTR block, so the path read Settings, Lookup,
            -- Discovery. Resolved RTL each name is its own run, the
            -- arrows mirror and point the way the line reads.
            if k == "L" then
                local arrow, plain = false, true
                local first, last
                for x = i, j - 1 do
                    for _, cp in ipairs(runs[x].cps) do
                        first = first or cp
                        last = cp
                        if cp == 0x3E or cp == 0x3C or cp == 0x203A or cp == 0x2192 then
                            arrow = true
                        elseif cp ~= 0x20 then
                            plain = false
                        end
                    end
                end
                if arrow and plain and first == 0x20 and last == 0x20 then
                    k = "R"
                end
            end
            for x = i, j - 1 do
                runs[x].kind = k
            end
            i = j
        else
            i = i + 1
        end
    end

    -- lane-b16: merge adjacent same-kind runs. Runs are emitted
    -- last-to-first, so two adjacent L runs ("Dreadmaul", "Rock") would
    -- SWAP places ("Rock Dreadmaul") - an English name with spaces, dots
    -- or apostrophes must be ONE run to stay left-to-right inside the
    -- RTL line.
    local merged = {}
    for _, run in ipairs(runs) do
        local last = merged[#merged]
        if last and last.kind == run.kind and run.kind ~= "E" then
            for x, cp in ipairs(run.cps) do
                last.cps[#last.cps + 1] = cp
                last.cols[#last.cols + 1] = run.cols[x]
            end
        else
            merged[#merged + 1] = run
        end
    end
    runs = merged

    -- emit runs last-to-first: visual order for an RTL line
    local out, outc = {}, {}
    for ri = #runs, 1, -1 do
        local run = runs[ri]
        if run.kind == "R" then
            local clusters, ci = {}, 1
            while ci <= #run.cps do
                local cl = { cps = { run.cps[ci] }, cols = { run.cols[ci] } }
                ci = ci + 1
                while ci <= #run.cps and is_mark(run.cps[ci]) do
                    cl.cps[#cl.cps + 1] = run.cps[ci]
                    cl.cols[#cl.cols + 1] = run.cols[ci]
                    ci = ci + 1
                end
                clusters[#clusters + 1] = cl
            end
            for k = #clusters, 1, -1 do
                local cl = clusters[k]
                for x, cp in ipairs(cl.cps) do
                    local ch = encode(cp)
                    out[#out + 1] = MIRROR[ch] or ch
                    outc[#outc + 1] = cl.cols[x]
                end
            end
        else
            for x, cp in ipairs(run.cps) do
                out[#out + 1] = encode(cp)
                outc[#outc + 1] = run.cols[x]
            end
        end
    end
    if cols then
        return out, outc
    end
    return table.concat(out)
end

-- rc10: take the colour codes out of a codepoint list: the plain codepoints, one
-- colour id per codepoint (0 = none) and the list of the hex strings the ids mean
local function parse_colors(cps)
    local stack = {}
    local out, cols, hexes, idx_of = {}, {}, {}, {}
    local cur = 0
    local i, n = 1, #cps
    while i <= n do
        local cp = cps[i]
        local hex = nil
        if cp == 0x7C and cps[i + 1] == 0x63 and i + 9 <= n then
            local parts = {}
            for j = i + 2, i + 9 do
                local dg = cps[j]
                if dg and ((dg >= 0x30 and dg <= 0x39) or (dg >= 0x41 and dg <= 0x46) or (dg >= 0x61 and dg <= 0x66)) then
                    parts[#parts + 1] = string.char(dg)
                else
                    parts = nil
                    break
                end
            end
            if parts then
                hex = table.concat(parts)
            end
        end
        if hex then
            local id = idx_of[hex]
            if not id then
                hexes[#hexes + 1] = hex
                id = #hexes
                idx_of[hex] = id
            end
            stack[#stack + 1] = cur
            cur = id
            i = i + 10
        elseif cp == 0x7C and cps[i + 1] == 0x72 then
            cur = table.remove(stack) or 0
            i = i + 2
        else
            out[#out + 1] = cp
            cols[#cols + 1] = cur
            i = i + 1
        end
    end
    return out, cols, hexes
end

-- shape + reorder one line (call after wrapping and after numbers are filled)
function M.line(text)
    if not string.find(text, "|c%x%x%x%x%x%x%x%x") then
        return M.bidi((M.reshape(decode(text))))
    end
    local cps, cols, hexes = parse_colors(decode(text))
    local rcps, rcols = M.reshape(cps, cols)
    local out, outc = M.bidi(rcps, rcols)
    local res, cur = {}, 0
    for i, ch in ipairs(out) do
        local c = outc[i] or 0
        if c ~= cur then
            if cur ~= 0 then
                res[#res + 1] = "|r"
            end
            if c ~= 0 then
                res[#res + 1] = "|c" .. hexes[c]
            end
            cur = c
        end
        res[#res + 1] = ch
    end
    if cur ~= 0 then
        res[#res + 1] = "|r"
    end
    return table.concat(res)
end

-- Publish under our own name; WoWFA_Shape is WoWFA's global and must not
-- be overwritten when WoWFA loaded first (OptionalDeps order). Only fill
-- it when absent, for anything that expects the WoWFA name.
PolestarFarsi_Shape = M
if WoWFA_Shape == nil then WoWFA_Shape = M end
return M
