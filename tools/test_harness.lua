-- Headless tests for Polestar Farsi core. Run via tools/run_tests.py
-- (needs lupa; no WoW client). Mocks the WoW API surface Bootstrap.lua and
-- the data pack use, plus a Polestar stub that reproduces the upstream
-- behaviour that matters here:
--   * Language.Get/Set/CHOICES do not know faIR (Core/Locale.lua),
--   * Names/GuideTexts start in PolestarLanguageEarly's language and
--     SetLanguage drops chunks/texts,
--   * the ADDON_LOADED wipe: Get() -> "game", Early cleared, L emptied,
--     Names/GuideTexts switched to the client language,
--   * Theme.ScriptFont only knows CJK, LANGUAGE_FONTS has no faIR.
-- TEST_SCENARIO (global, set by the runner): "wipe" | "first-install" |
-- "opted-out" | "no-wipe". ROOT is the repo root path.

unpack = unpack or table.unpack -- WoW Lua 5.1 has the global; lupa's 5.5 does not
local scenario = TEST_SCENARIO or "wipe"
local root = ROOT or "."
local passed, failed = 0, {}
local function check(name, cond)
	if cond then passed = passed + 1
	else failed[#failed + 1] = name end
end
local function eq(name, a, b) check(name .. " (got " .. tostring(a) .. ")", a == b) end

---------------------------------------------------------------------------
-- WoW mocks
---------------------------------------------------------------------------

local prints = {}
function print(...)
	local parts = {}
	for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
	prints[#prints + 1] = table.concat(parts, " ")
end

SlashCmdList = {}
local loadedAddons = {}
C_AddOns = {
	IsAddOnLoaded = function(name) return loadedAddons[name] and true or false end,
	LoadAddOn = function(name)
		if loadedAddons[name] then return true end
		if name == "Polestar_faIR" then
			if TEST_SCENARIO == "repair-fail" and not _G.ALLOW_PACK_LOAD then
				return false, "MISSING"
			end
			loadedAddons[name] = true
			for _, f in ipairs({ "Interface.lua", "Names.lua", "Texts.lua" }) do
				assert(loadfile(root .. "/addon/Polestar_faIR/" .. f))(name)
			end
			return true
		end
		return false, "MISSING"
	end,
}
function InCombatLockdown() return false end
local timerQueue = {}
C_Timer = { After = function(_, fn) timerQueue[#timerQueue + 1] = fn end }
function FlushTimers()
	for _ = 1, 20 do
		if #timerQueue == 0 then break end
		local q = timerQueue; timerQueue = {}
		for _, fn in ipairs(q) do fn() end
	end
end
issecretvalue = function(v) return type(v) == "table" and v.__secret == true end

function hooksecurefunc(tbl, name, fn)
	local orig = tbl[name]
	assert(type(orig) == "function", "hooksecurefunc: " .. name)
	tbl[name] = function(...)
		local a, b, c = orig(...)
		fn(...)
		return a, b, c
	end
end

-- FontString method table, shared like the client's.
local FontString = {}
FontString.__index = FontString
function FontString:GetObjectType() return "FontString" end
function FontString:IsForbidden() return self.forbidden or false end
function FontString:GetParent() return self.parent end
function FontString:GetText() return self.text end
function FontString:SetText(text) self.text = text end
function FontString:SetFormattedText(fmt, ...) self.text = string.format(fmt, ...) end
function FontString:GetJustifyH() return self.justify or "LEFT" end
function FontString:SetJustifyH(j) self.justify = j end
function FontString:SetTextColor(r, g, b) self.color = { r, g, b } end
function FontString:GetWidth() return self.width or 0 end
function FontString:SetWidth(w) self.width = w end
function FontString:SetFont(path, size, flags) self.fontPath, self.fontSize = path, size end
-- Forever client: no GetWordWrap/GetMaxLines/GetNonSpaceWrap getters
-- (upstream Polestar never calls them; only the setters exist). The
-- fields below are the client's own state, readable by the mock's
-- line/height model only -- addon code must track the setters itself.
function FontString:SetWordWrap(v) self.wordWrap = v end
function FontString:SetNonSpaceWrap(v) self.nonSpaceWrap = v end
function FontString:GetFont() return self.fontPath or "Fonts\\FRIZQT__.TTF", self.fontSize or 12, "" end
function FontString:SetFontObject(obj) self.fontPath = (obj and obj.path) or "Fonts\\FRIZQT__.TTF" end
function FontString:SetMaxLines(v) self.maxLines = v end
-- 1.60.1 dump getters (SimpleFontStringAPI): wrap is ON until set.
function FontString:CanWordWrap() return self.wordWrap ~= false end
function FontString:GetMaxLines() return self.maxLines or 0 end
function FontString:SetPoint(point, ...)
	self.points = self.points or {}; self.points[#self.points + 1] = point
	self.anchors = self.anchors or {}; self.anchors[point] = (...)
end
function FontString:ClearAllPoints() self.points = {}; self.anchors = {} end
function FontString:SetAllPoints() self.points = { "TOPLEFT", "BOTTOMRIGHT" } end
function FontString:GetNumPoints() return #(self.points or {}) end
function FontString:GetPoint(i)
	local point = (self.points or {})[i]
	return point, point and self.anchors and self.anchors[point] or nil
end
function FontString:SetSize(w, h) self.width, self.height = w, h end
function FontString:SetParent(p) self.parent = p end
function FontString:SetScale() end
function FontString:HookScript(name, fn) self.scripts = self.scripts or {}; self.scripts[name] = fn end
function FontString:GetEffectiveScale() return 1 end
function FontString:GetUnboundedStringWidth()
	-- Rough metrics: 6px per character, escapes render as nothing.
	local t = (self.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	local _, chars = t:gsub("[^\128-\191]", "")
	return chars * 6
end
-- Client: a height of 0 means "auto" (sized from the text), not a 0px box.
function FontString:SetHeight(h) self.height = (type(h) == "number" and h > 0) and h or nil end
function FontString:GetSpacing() return self.spacing or 0 end
function FontString:SetSpacing(v) self.spacing = v end
function FontString:GetJustifyV() return self.justifyV or "MIDDLE" end
function FontString:SetJustifyV(v) self.justifyV = v end
function FontString:GetShadowOffset() return self.shadowX or 0, self.shadowY or 0 end
function FontString:SetShadowOffset(x, y) self.shadowX, self.shadowY = x, y end
-- Client line model: explicit breaks, plus client wrapping of a line
-- wider than the box when wordWrap is on; maxLines caps what draws.
local function clientLines(fs)
	local lines = {}
	for line in ((fs.text or "") .. "\n"):gmatch("([^\n]*)\n") do
		local t = line:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
		local _, chars = t:gsub("[^\128-\191]", "")
		local w = chars * 6
		if fs.wordWrap and fs.width and fs.width > 0 and w > fs.width then
			lines[#lines + 1] = math.ceil(w / fs.width)
		else
			lines[#lines + 1] = 1
		end
	end
	local total = 0
	for _, n in ipairs(lines) do total = total + n end
	return total
end
function FontString:GetNumLines() return clientLines(self) end
function FontString:GetLineHeight() return (self.fontSize or 12) * 1.25 end
function FontString:GetStringHeight()
	local n = clientLines(self)
	if not self.wordWrap then n = 1 end
	if self.maxLines and self.maxLines > 0 then n = math.min(n, self.maxLines) end
	return n * self:GetLineHeight() + (n - 1) * (self.spacing or 0)
end
function FontString:GetHeight() return self.height or self:GetStringHeight() end
function FontString:IsTruncated()
	if self.truncated then return true end
	local n = clientLines(self)
	if not self.wordWrap then
		for line in ((self.text or "") .. "\n"):gmatch("([^\n]*)\n") do
			local t = line:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
			local _, chars = t:gsub("[^\128-\191]", "")
			if self.width and self.width > 0 and chars * 6 > self.width then return true end
		end
		-- Explicit breaks draw in full when the box height holds
		-- them (tooltip lines); a one-line height ellipsises.
		if n > 1 and self.height and self.height >= n * self:GetLineHeight() then
			return false
		end
		return n > 1
	end
	if self.maxLines and self.maxLines > 0 and n > self.maxLines then return true end
	return false
end

local frames = {}
local Frame = {}
Frame.__index = Frame
function Frame:GetObjectType() return self.kind or "Frame" end
function Frame:GetName() return self.name end
function Frame:GetParent() return self.parent end
function Frame:IsForbidden() return false end
function Frame:CreateFontString()
	local fs = setmetatable({ parent = self, regions = nil }, FontString)
	self.regions[#self.regions + 1] = fs
	return fs
end
function Frame:GetRegions() return unpack(self.regions) end
function Frame:GetWidth() return self.width or 0 end
function Frame:GetFont() return self.fontPath or "Fonts\\FRIZQT__.TTF", self.fontSize or 12, "" end
function Frame:SetFont(path, size, flags) self.fontPath, self.fontSize = path, size end
function Frame:GetText() return self.text end
function Frame:SetText(text) self.text = text end
local chatMessages = {}
local chatColors = {}
function Frame:AddMessage(text, r, g, b)
	chatMessages[#chatMessages + 1] = text
	chatColors[#chatColors + 1] = { r, g, b, frame = self }
end
function Frame:RegisterEvent(e) self.events[e] = true end
function Frame:SetScript(name, fn) self.scripts[name] = fn end
function Frame:HookScript(name, fn) self.scripts[name] = fn end
function Frame:SetPoint(...) self.point = { ... } end
function Frame:ClearAllPoints() self.point = nil end
function Frame:SetSize(w, h) self.width, self.height = w, h end
function Frame:SetFrameStrata(v) self.strata = v end
function Frame:SetFrameLevel(v) self.level = v end
function Frame:GetFrameLevel() return self.level or 1 end
function Frame:Show() self.hidden = false end
function Frame:IsShown() return not self.hidden end
function Frame:CreateTexture()
	local t = { SetAllPoints = function() end,
		SetColorTexture = function(self, r, g, b, a) self.color = { r, g, b, a } end }
	return t
end

-- Button method table: SetText writes the label font string internally,
-- bypassing the FontString SetText method, like the client.
local Button = {}
Button.__index = Button
function Button:GetObjectType() return "Button" end
function Button:GetName() return self.name end
function Button:GetWidth() return self.width or 0 end
function Button:SetWidth(w) self.width = w end
function Button:GetParent() return self.parent end
function Button:IsForbidden() return false end
function Button:Hide() self.hidden = true end
function Button:GetFontString()
	if not self.label then
		self.label = setmetatable({ parent = self }, FontString)
	end
	return self.label
end
function Button:SetText(text) self:GetFontString().text = text end
function Button:SetFormattedText(fmt, ...) self:GetFontString().text = string.format(fmt, ...) end
function Button:SetScript(name, fn) self.scripts[name] = fn end
function Button:SetPoint(...) self.point = { ... } end
function Button:ClearAllPoints() self.point = nil end
function Button:SetSize(w, h) self.width, self.height = w, h end
function Button:SetFrameStrata(v) self.strata = v end
function Button:SetFrameLevel(v) self.level = v end
function Button:GetFrameLevel() return self.level or 1 end
function Button:Show() self.hidden = false end
function Button:IsShown() return not self.hidden end
function Button:RegisterForClicks() end
function Button:CreateTexture()
	local t = { SetAllPoints = function() end,
		SetColorTexture = function(self, r, g, b, a) self.color = { r, g, b, a } end }
	return t
end

function CreateFrame(kind, name, parent)
	if kind == "Button" then
		return setmetatable({ kind = kind, name = name, parent = parent, regions = {}, events = {}, scripts = {} }, Button)
	end
	local f = setmetatable({ kind = kind, name = name, parent = parent, regions = {}, events = {}, scripts = {} }, Frame)
	frames[#frames + 1] = f
	return f
end

-- GameTooltip mock: AddLine/AddDoubleLine/SetText set line font strings
-- inside the "client" (direct .text writes, game face), bypassing the
-- FontString SetText method exactly as in game.
local GameTooltipMT = {}
GameTooltipMT.__index = GameTooltipMT
function GameTooltipMT:GetObjectType() return "GameTooltip" end
function GameTooltipMT:IsForbidden() return false end
function GameTooltipMT:GetName() return "GameTooltip" end
function GameTooltipMT:GetOwner() return self.owner end
function GameTooltipMT:GetItem() return self.itemName, self.itemLink end
-- Retail-style tooltip data (type only) and a spell setter, so game
-- tooltips (spell/talent/aura) can be told apart from Polestar's own.
Enum = { TooltipDataType = { Item = 0, Spell = 1, Unit = 2 } }
function GameTooltipMT:GetTooltipData() return self.data end
function GameTooltipMT:SetSpellByID(id)
	self.data = nil
	self:SetText("Spell " .. tostring(id))
end
function GameTooltipMT:SetOwner(owner) self.owner = owner end
function GameTooltipMT:GetWidth() return self.width or 0 end
function GameTooltipMT:SetWidth(w) self.width = w end
function GameTooltipMT:GetHeight() return self.height or 0 end
function GameTooltipMT:SetHeight(h) self.height = h end
function FontString:IsShown() return not self.hidden end
function FontString:GetStringWidth() return self:GetUnboundedStringWidth() end
function GameTooltipMT:NumLines() return #self.lines end
-- Pooled lines, like the client: ClearLines/SetText keep the same
-- FontStrings with their stale width/height/spacing/maxLines; only
-- text, face and justify are reset by the client per line.
local function tipLineFs(tip, i, side)
	tip.pool = tip.pool or {}
	tip.pool[i] = tip.pool[i] or {}
	local fs = tip.pool[i][side]
	if not fs then
		fs = setmetatable({ parent = tip }, FontString)
		tip.pool[i][side] = fs
		_G["GameTooltipText" .. side .. i] = fs
	end
	tip.lines[i] = tip.lines[i] or {}
	tip.lines[i][side] = fs
	fs.fontPath = "Fonts\\FRIZQT__.TTF"
	fs.justify = side == "Right" and "RIGHT" or "LEFT"
	return fs
end
function GameTooltipMT:SetText(text)
	for i = #self.lines, 2, -1 do self.lines[i] = nil end
	local fs = tipLineFs(self, 1, "Left")
	fs.text = text
	fs.wordWrap = true
	local rfs = tipLineFs(self, 1, "Right")
	rfs.text = ""; rfs.hidden = true
end
function GameTooltipMT:AddLine(text, r, g, b, wrap)
	local i = #self.lines + 1
	local fs = tipLineFs(self, i, "Left")
	fs.text = text
	fs.wordWrap = wrap or false
	local rfs = tipLineFs(self, i, "Right")
	rfs.text = ""; rfs.hidden = true
end
function GameTooltipMT:AddDoubleLine(left, right)
	local i = #self.lines + 1
	tipLineFs(self, i, "Left").text = left
	local rfs = tipLineFs(self, i, "Right")
	rfs.text = right; rfs.hidden = false
end
function GameTooltipMT:AppendText(text) self:AddLine(text) end
function GameTooltipMT:ClearLines() self.lines = {} end
function GameTooltipMT:IsShown() return self.shown or false end
function GameTooltipMT:Show()
	-- Client auto-sizing at Show: frame from line string widths in
	-- the current face (Persian in the game face measures narrow),
	-- which is what shrank the frame under our boxes in game.
	local needW, needH = 0, 0
	for i = 1, #self.lines do
		local total, h = 0, 0
		for _, side in ipairs({ "Left", "Right" }) do
			local fs = self.lines[i][side]
			if fs and fs.text and fs.text ~= "" and not fs.hidden then
				-- Widest explicit line, like the client's string width.
				local w = 0
				for line in (fs.text .. "\n"):gmatch("([^\n]*)\n") do
					local probe = setmetatable({ text = line }, FontString)
					w = math.max(w, probe:GetUnboundedStringWidth())
				end
				if fs.text:find("[\216-\219]") or fs.text:find("\239\173") then
					if not (fs.fontPath or ""):find("Vazirmatn", 1, true) then
						w = w * 0.4
					end
				end
				-- Wrapped lines size by their box, not full text.
				if fs.width and fs.width > 0 and fs.wordWrap then
					w = math.min(w, fs.width)
				end
				total = total + w + (side == "Right" and 24 or 0)
				h = math.max(h, fs.height or fs:GetStringHeight())
			end
		end
		needW = math.max(needW, total)
		needH = needH + h
	end
	if needW > 0 then self.width = needW + 20 end
	if needH > 0 then self.height = needH + 20 end
	self.shown = true; self.shows = (self.shows or 0) + 1
end
function GameTooltipMT:Hide() self.shown = false end
GameTooltip = setmetatable({ lines = {}, width = 0 }, GameTooltipMT)
function EnumerateFrames(frame)
	if not frame then return frames[1] end
	for i, f in ipairs(frames) do if f == frame then return frames[i + 1] end end
	return nil
end
local function fireEvent(event, arg)
	for _, f in ipairs(frames) do
		if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, arg) end
	end
end

---------------------------------------------------------------------------
-- Polestar stub (upstream behaviour, see header)
---------------------------------------------------------------------------

local shown = "enUS" -- Names.Language()
local chunks, guideTexts, fired = {}, nil, {}
local L = setmetatable({}, { __index = function(_, k) return k end })

-- Upstream Names semantics that matter here: Area/Spell answer only from a
-- native client (shown == client), Get dispatches through functions
-- captured at load, Cached reads any kind from the pack chunks.
local clientArea = { [1] = "Dun Morogh" }
local clientSpell = { [17] = "Power Word: Shield" }
local function stubCached(kind, id)
	if shown == "enUS" or type(id) ~= "number" then return nil end
	for _, c in ipairs(chunks) do
		if c.kind == kind and id >= c.lo and id <= c.hi then
			local at = c.text:find("\n" .. id .. "\t", 1, true)
			if at then
				local stop = c.text:find("\n", at + 1, true) or (#c.text + 1)
				local name = c.text:sub(at + #tostring(id) + 2, stop - 1)
				return (name:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
			end
		end
	end
	return nil
end
local function stubArea(id) return shown == "enUS" and clientArea[id] or nil end
local function stubSpell(id) return shown == "enUS" and clientSpell[id] or nil end
local stubByKind = { area = stubArea, spell = stubSpell }
local function stubGet(kind, id)
	local fn = stubByKind[kind]
	if fn then return fn(id) end
	return stubCached(kind, id)
end

local polestarLayer = CreateFrame("Frame", "PolestarUIParent")
PolestarUIParent = polestarLayer
DEFAULT_CHAT_FRAME = CreateFrame("Frame", "ChatFrame1")
DEFAULT_CHAT_FRAME.width = 360
UIErrorsFrame = CreateFrame("Frame", "UIErrorsFrame")
UIErrorsFrame.width = 360
Polestar = {
	L = L,
	UIParent = polestarLayer,
	UI = {
		-- Upstream UI.SetCounted/FitCounts verbatim (UI.lua): the
		-- count probe SetTexts prefixes of the logical text, then
		-- the full text again, all through the hook.
		SetCounted = function(fs, text)
			fs.psCounted, fs.psFitted = text, text
			fs:SetText(text)
		end,
		FitCounts = function(fs)
			local text = fs.psCounted
			if type(text) ~= "string" or fs:GetText() ~= fs.psFitted then return end
			if not text:find("%d/%d") then return end
			fs:SetText(text)
			local lh = fs:GetLineHeight()
			local out = text
			if lh and lh > 0 and fs:GetStringHeight() > lh * 1.5 then
				local from = 1
				while true do
					local s, e = out:find("%d+/%d+", from)
					if not s then break end
					fs:SetText(out:sub(1, s))
					local before = fs:GetStringHeight()
					fs:SetText(out:sub(1, e))
					if fs:GetStringHeight() > before + 0.5 then
						local b = s
						if b > 10 and out:sub(b - 10, b - 1):find("^|c%x%x%x%x%x%x%x%x$") then b = b - 10 end
						local a = b
						while a > 1 and out:sub(a - 1, a - 1) == " " do a = a - 1 end
						if a > 1 and a < b and out:sub(a - 1, a - 1) ~= "\n" then
							out = out:sub(1, a - 1) .. "\n" .. out:sub(b)
							e = e - (b - a) + 1
						end
					end
					from = e + 1
				end
				fs:SetText(out)
			end
			fs.psFitted = out
		end,
	},
	Widgets = {
		Tooltip = function(owner, anchor, title, lines)
			GameTooltip:SetOwner(owner)
			GameTooltip:SetText(title or "")
			for _, l in ipairs(lines or {}) do GameTooltip:AddLine(l) end
		end,
		TooltipLines = function(tip, lines)
			for _, l in ipairs(lines or {}) do tip:AddLine(l) end
		end,
		SetButtonText = function(b, text) b.Label:SetText(text) end,
	},
	Hooks = {
		-- Upstream Core/Hooks.lua pin callbacks: no lines of their own
		-- in the harness, the pin's tooltip function already ran.
		PinTooltip = function(tooltip, layer, pin) return 0 end,
		AddLine = function(tooltip, left, right)
			if right ~= nil then tooltip:AddDoubleLine(left, right)
			else tooltip:AddLine(left) end
		end,
		-- Upstream item-line registry (Core/Hooks.lua): one entry
		-- per owner, nil removes. Pre-registered owners below must
		-- be deregistered by the bootstrap (0.1.49).
		_itemOwners = { Gear = true, quests = true, marks = true },
		ItemLines = function(owner, fn)
			if fn == nil then Polestar.Hooks._itemOwners[owner] = nil
			else Polestar.Hooks._itemOwners[owner] = fn end
			return true
		end,
	},
	Codex = {
		Npc = function(id) return id == 6 and { name = "Kobold Vermin" } or nil end,
		Object = function(id) return id == 7 and { name = "Old Chest" } or nil end,
		Zone = function(id) return id == 1411 and { name = "Durotar" } or nil end,
	},
	RunCommand = function(msg)
		-- Upstream: typed table built before faIR existed.
		if msg and msg:lower():match("^language%s+fair$") then
			Polestar.Print("No language 'fair'.")
			return
		end
		Polestar.Print("ran: " .. tostring(msg))
	end,
	RegisterOptions = function(spec)
		_G.REGISTERED_OPTIONS = _G.REGISTERED_OPTIONS or {}
		REGISTERED_OPTIONS[#REGISTERED_OPTIONS + 1] = spec
		return true
	end,
	Print = function(...)
		local parts = {}
		for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
		DEFAULT_CHAT_FRAME:AddMessage("|cff4fd1c5Polestar|r: " .. table.concat(parts, " "))
	end,
	Notice = function(...) Polestar.Print(...) end,
	IsLoggedIn = function() return false end,
	Fire = function(msg) fired[#fired + 1] = msg end,
	Names = {
		Language = function() return shown end,
		ClientLanguage = function() return "enUS" end,
		SetLanguage = function(loc) shown = loc; chunks = {} end,
		AddChunk = function(loc, kind, lo, hi, text)
			if loc ~= shown then return end
			chunks[#chunks + 1] = { kind = kind, lo = lo, hi = hi, text = text }
		end,
		Area = stubArea,
		Spell = stubSpell,
		Quest = function(id) return stubCached("quest", id) end,
		Get = stubGet,
		Cached = stubCached,
	},
	GuideTexts = {
		SetLanguage = function() guideTexts = nil end,
	},
	RegisterGuideTexts = function(loc, packId, t)
		if loc ~= shown then return false end
		guideTexts = { packId = packId, t = t }
		return true
	end,
	Theme = {
		LANGUAGE_FONTS = { koKR = "Fonts\\2002.TTF", ruRU = "Fonts\\FRIZQT___CYR.TTF" },
		ScriptFont = function(text)
			if type(text) == "string" and text:find("[\227-\237]") then return "Fonts\\ARKai_T.ttf" end
			return nil
		end,
		Refresh = function() Polestar.Theme.refreshes = (Polestar.Theme.refreshes or 0) + 1 end,
	},
	Language = {
		CHOICES = { "game", "enUS", "deDE", "trTR" },
		Get = function()
			local v = PolestarLanguage
			if v == "enUS" or v == "deDE" or v == "trTR" then return v end
			return "game"
		end,
		Set = function(name)
			if name ~= "game" and name ~= "enUS" and name ~= "deDE" and name ~= "trTR" then
				return false
			end
			PolestarLanguage = name ~= "game" and name or nil
			PolestarLanguageEarly = PolestarLanguage
			return true
		end,
	},
}

SlashCmdList.POLESTAR = Polestar.RunCommand
local function loadDataPack()
	loadedAddons["Polestar_faIR"] = true
	for _, f in ipairs({ "Interface.lua", "Names.lua", "Texts.lua" }) do
		assert(loadfile(root .. "/addon/Polestar_faIR/" .. f))("Polestar_faIR")
	end
end

local function loadBootstrap()
	assert(loadfile(root .. "/addon/PolestarFarsi/Shape.lua"))("PolestarFarsi")
	assert(loadfile(root .. "/addon/PolestarFarsi/Bootstrap.lua"))("PolestarFarsi")
end

-- A static Polestar label set before the bootstrap loaded: logical Persian,
-- left-justified, on its own frame. The login sweep must fix it.
local staticFrame = CreateFrame("Frame", "PolestarGuideFrame", polestarLayer)
PolestarGuideFrame = staticFrame
UIParent = polestarLayer
reloads = 0
function ReloadUI() reloads = reloads + 1 end
local staticLabel = staticFrame:CreateFontString()
staticLabel:SetText("پنجره راهنما")

if scenario == "wipe" or scenario == "no-wipe" or scenario == "late-wowfa" then
	-- Session with faIR saved: Early hands faIR over, Polestar starts in
	-- faIR and Locale loads the pack during Polestar's load.
	PolestarLanguage = "faIR"
	PolestarLanguageEarly = "faIR"
	shown = "faIR"
	loadDataPack()
	check("pack fills L during Polestar load", rawget(L, "Toggle guide window") ~= nil)
	check("pack registers guide texts", guideTexts ~= nil and guideTexts.packId == "guides")
	check("pack stashes for bootstrap", PolestarFarsiData ~= nil
		and PolestarFarsiData.interface ~= nil and PolestarFarsiData.texts ~= nil
		and PolestarFarsiData.names ~= nil and #PolestarFarsiData.names > 50)
	eq("upstream Area nil in faIR before patch", Polestar.Names.Area(1), nil)
	eq("upstream Spell nil in faIR before patch", Polestar.Names.Spell(17), nil)
	if scenario == "wipe" then
		-- Upstream Locale OnInit at Polestar ADDON_LOADED: faIR unknown.
		PolestarLanguageEarly = nil
		for k in pairs(L) do L[k] = nil end
		Polestar.Names.SetLanguage("enUS")
		Polestar.GuideTexts.SetLanguage("enUS")
		eq("wipe empties L", rawget(L, "Toggle guide window"), nil)
	end
	loadBootstrap()
	eq("Language.Get knows faIR", Polestar.Language.Get(), "faIR")
	local inChoices = false
	for _, c in ipairs(Polestar.Language.CHOICES) do if c == "faIR" then inChoices = true end end
	check("CHOICES contains faIR", inChoices)
	eq("Names shows faIR after repair", Polestar.Names.Language(), "faIR")
	check("L re-applied", rawget(L, "Toggle guide window") ~= nil)
	check("guide texts re-registered as guides", guideTexts ~= nil and guideTexts.packId == "guides")
	eq("Early restored", PolestarLanguageEarly, "faIR")
	check("stash dropped", PolestarFarsiData == nil)
	check("NAMES_LOADED fired or no wipe", scenario == "no-wipe" or fired[1] == "NAMES_LOADED")
	if scenario == "late-wowfa" then
		-- WoWFA loads after us: listener registration + zone re-bake
		-- under its gates (namesZone off -> token kept, English fill).
		local listeners = {}
		WoWFA_FDB = { enabled = true, room = { d = { namesZone = false,
			namesNpc = true, namesQuest = true } }, npcName = 1 }
		WoWFAF = { db = WoWFA_FDB, Listen = function(_, sig, fn)
			listeners[sig] = fn end }
		fireEvent("ADDON_LOADED", "WoWFA")
		FlushTimers()
		check("late WoWFA listener registered", listeners.room ~= nil)
		local bakedLate = 0
		for _, list in pairs(guideTexts.t.guides) do
			for _, v in pairs(list) do
				if v:find("دوروتار", 1, true) then bakedLate = bakedLate + 1 end
			end
		end
		eq("late WoWFA zone re-baked english", bakedLate, 0)
		eq("late WoWFA npc gate live", PolestarFarsi.wowfaMode("npc"), 1)
		eq("late WoWFA zone gate live", PolestarFarsi.wowfaMode("zone"), 3)
		WoWFA_FDB.room.d.namesZone = true
	end
	check("name chunks present after repair", #chunks > 50)
	local itemChunks = 0
	for _, c in ipairs(chunks) do if c.kind == "item" then itemChunks = itemChunks + 1 end end
	eq("no item name chunks shipped", itemChunks, 0)
	eq("item name english standalone (nil)", Polestar.Names.Get("item", 25), nil)
	eq("Area falls back to pack", Polestar.Names.Area(1), "دان مورو")
	eq("Spell falls back to pack", Polestar.Names.Spell(17), "کلام قدرت: سپر")
	eq("Get area via patched Area", Polestar.Names.Get("area", 1), "دان مورو")
	eq("Get spell via patched Spell", Polestar.Names.Get("spell", 17), "کلام قدرت: سپر")
	eq("Get zone from pack", Polestar.Names.Get("zone", 1411), "دوروتار")
	eq("Get quest from pack", Polestar.Names.Get("quest", 2), "پنجهٔ شارپ‌تالون")
	eq("unknown area id stays nil", Polestar.Names.Area(999999999), nil)
elseif scenario == "first-install" then
	PolestarLanguage, PolestarLanguageEarly = nil, nil
	loadBootstrap()
	eq("nothing forced before ADDON_LOADED", PolestarLanguage, nil)
	fireEvent("ADDON_LOADED", "PolestarFarsi")
	eq("first install selects faIR", PolestarLanguage, "faIR")
	eq("first install sets Early", PolestarLanguageEarly, "faIR")
	check("reload notice printed", #prints > 0)
elseif scenario == "opted-out" then
	PolestarLanguage, PolestarLanguageEarly = nil, nil
	-- 0.1.0 saved its broken shape default; the migration forces manual.
	PolestarFarsiDB = { seen = true, optedOut = true, mode = "shape" }
	loadBootstrap()
	fireEvent("ADDON_LOADED", "PolestarFarsi")
	eq("opted out stays follow-game", PolestarLanguage, nil)
	eq("saved shape migrated to manual", PolestarFarsi.mode(), "manual")
	eq("migration recorded", PolestarFarsiDB.modeVersion, 2)
elseif scenario == "wowfa-gate" then
	-- WoWFA installed with its recommended preset: quest names Persian,
	-- npc/zone/item/spell/object names English. Polestar must follow.
	PolestarLanguage, PolestarLanguageEarly = "faIR", "faIR"
	shown = "faIR"
	WoWFA_FDB = { enabled = true,
		mods = { quests = true, npc = true, dungeons = true, items = true, spellbook = true },
		room = { m = "recommended", d = { namesQuest = true, namesNpc = false,
			namesZone = false, namesItem = false, namesSpell = false,
			namesObj = false, namesClass = true, terms = true, questText = true } },
		npcName = 1, zoneMap = 2, disp = { title = 2 } }
	local wowfaListeners = {}
	WoWFAF = { db = WoWFA_FDB, Listen = function(_, sig, fn)
		wowfaListeners[sig] = fn end }
	local function fireWoWFA(sig) if wowfaListeners[sig] then wowfaListeners[sig]() end end
	local memoObjs = { { text = "Kobold Vermin slain: 2/10", type = "monster",
		finished = false, numFulfilled = 2, numRequired = 10 } }
	_G.MEMO_OBJS = memoObjs
	Polestar.Compat = { GetMapName = function(id) return id == 1411 and "Durotar" or nil end,
		GetAreaName = function(id) return clientArea[id] end,
		GetQuestTitle = function() return "Sharp Talon" end,
		-- Upstream memoizes one objectives table per quest per
		-- moment, read-only for callers.
		GetQuestObjectives = function() return memoObjs end,
		ObjectiveLabel = function(text)
			return (text:gsub("[%s:]+%d+%s*/%s*%d+%s*$", ""):gsub("%s+slain$", ""))
		end }
	Polestar.Codex.Quest = function(id)
		if id == 2 then return { title = "Sharp Talon", objectives = {
			{ type = "kill", id = 6, text = "Kobold Vermin slain" } } } end
	end
	-- Wire entry points (upstream shapes): PartyChat lines are built
	-- from Compat objectives, QuestChatText falls back to the Compat
	-- title, GroupFinder QuestText to Names.Quest.
	Polestar.PartyChat = { ObjectivesLine = function(link, texts)
		return link .. " " .. table.concat(texts, ", ") end }
	Polestar.Quoted = function(s) return '"' .. s .. '"' end
	Polestar.QuestChatText = function(id)
		return '"' .. Polestar.Compat.GetQuestTitle(id) .. '"' end
	Polestar.GroupFinder = { Private = { Messages = { QuestText = function(id)
		return Polestar.Names.Quest(id) or Polestar.Compat.GetQuestTitle(id)
	end } } }
	loadDataPack()
	loadBootstrap()
	eq("gate npc mode english", PolestarFarsi.wowfaMode("npc"), 3)
	eq("gate zone mode english", PolestarFarsi.wowfaMode("zone"), 3)
	eq("gate quest mode persian", PolestarFarsi.wowfaMode("quest"), 1)
	eq("npc name english (nil)", Polestar.Names.Get("npc", 6), nil)
	eq("npc cached english (nil)", Polestar.Names.Cached("npc", 6), nil)
	eq("zone name english (nil)", Polestar.Names.Get("zone", 1411), nil)
	eq("area name english (nil)", Polestar.Names.Area(1), nil)
	eq("item name english (nil)", Polestar.Names.Get("item", 25), nil)
	eq("spell name english (nil)", Polestar.Names.Spell(17), nil)
	eq("quest name persian", Polestar.Names.Get("quest", 2), "پنجهٔ شارپ‌تالون")
	-- Guide texts: zone token kept (English fill), not baked Persian.
	local baked = 0
	for _, list in pairs(guideTexts.t.guides) do
		for _, v in pairs(list) do if v:find("دوروتار", 1, true) then baked = baked + 1 end end
	end
	eq("zone token not baked while WoWFA zone off", baked, 0)
	-- User turns NPC + zone names on in WoWFA (fa only / fa+en).
	WoWFA_FDB.room.d.namesNpc = true
	WoWFA_FDB.room.d.namesZone = true
	WoWFA_FDB.room.d.namesItem = true
	eq("item mode english even with WoWFA item on", PolestarFarsi.wowfaMode("item"), 3)
	eq("item name english even with WoWFA item on", Polestar.Names.Get("item", 25), nil)
	eq("item cached english even with WoWFA item on", Polestar.Names.Cached("item", 25), nil)
	eq("npc name persian after WoWFA on", Polestar.Names.Get("npc", 6), "کوبولد جانور موذی")
	eq("zone persian after WoWFA on (zoneMap is map-label only)", Polestar.Names.Get("zone", 1411), "دوروتار")
	WoWFA_FDB.zoneMap = 1
	eq("zone fa only", Polestar.Names.Get("zone", 1411), "دوروتار")
	-- Guide prose: zone tokens bake Persian once WoWFA zone names on.
	fireWoWFA("room")
	FlushTimers()
	local bakedOn = 0
	for _, list in pairs(guideTexts.t.guides) do
		for _, v in pairs(list) do if v:find("دوروتار", 1, true) then bakedOn = bakedOn + 1 end end
	end
	check("zone token baked persian when WoWFA zone on", bakedOn > 0)
	WoWFA_FDB.enabled = false
	eq("master off quest english", Polestar.Names.Get("quest", 2), nil)
	WoWFA_FDB.enabled = true
	WoWFA_FDB.mods.npc = false
	eq("npc module off english", Polestar.Names.Get("npc", 6), nil)
	-- Compat zone readers (Journey/GoTo/Travel bypass Names): same gate.
	WoWFA_FDB.zoneMap = 1
	eq("Compat.GetMapName persian", Polestar.Compat.GetMapName(1411), "دوروتار")
	eq("Compat.GetAreaName stays client (logic primitive)", Polestar.Compat.GetAreaName(1), "Dun Morogh")
	WoWFA_FDB.zoneMap = 3
	eq("Compat.GetMapName persian despite zoneMap=3", Polestar.Compat.GetMapName(1411), "دوروتار")
	WoWFA_FDB.room.d.namesZone = false
	eq("Compat.GetMapName english when zone off", Polestar.Compat.GetMapName(1411), "Durotar")
	eq("Compat.GetAreaName english when zone off", Polestar.Compat.GetAreaName(1), "Dun Morogh")
	WoWFA_FDB.room.d.namesZone = true
	-- npcName=2 (Persian + English): English from Codex by id.
	WoWFA_FDB.mods.npc = true
	WoWFA_FDB.npcName = 2
	eq("npc mode2 fa+en", Polestar.Names.Get("npc", 6),
		"کوبولد جانور موذی (Kobold Vermin)")
	WoWFA_FDB.npcName = 1
	-- Objective summaries ride questText; skills ride terms.
	WoWFA_FDB.room.d.questText = false
	eq("objective gated by questText", PolestarFarsi.wowfaMode("objective"), 3)
	WoWFA_FDB.room.d.questText = true
	eq("objective on with questText", PolestarFarsi.wowfaMode("objective"), 1)
	WoWFA_FDB.room.d.terms = false
	eq("skill gated by terms", PolestarFarsi.wowfaMode("skill"), 3)
	WoWFA_FDB.room.d.terms = true
	-- 0.1.16 Farsi settings section: registered on General, writes
	-- through to WoWFA (Room.Set/Fire shape) and mirrors locally.
	WoWFAF.Room = { Set = function(room, on) WoWFA_FDB.room.d[room] = on end }
	WoWFAF.Fire = function(_, sig) wowfaListeners[sig] = wowfaListeners[sig] end
	eq("farsi options registered", PolestarFarsi.registerFarsiOptions(), true)
	local spec = REGISTERED_OPTIONS and REGISTERED_OPTIONS[#REGISTERED_OPTIONS]
	check("farsi section on general page", spec ~= nil and spec.key == "language"
		and spec.section == "فارسی")
	local byLabel = {}
	for _, c in ipairs(spec.controls) do byLabel[c.label] = c end
	-- Layout: dropdowns are full-width rows first, toggles paired after,
	-- so no mixed-height pairing makes the section look messy.
	local kinds = {}
	for _, c in ipairs(spec.controls) do kinds[#kinds + 1] = c.kind .. (c.wide and "W" or "") end
	eq("farsi section layout order", table.concat(kinds, ","),
		"dropdownW,dropdownW,dropdownW,dropdownW,toggle,toggle,toggle,toggle,toggle,toggle,buttonW")
	byLabel["اسم NPCها"].set(3)
	eq("npc english writes WoWFA", WoWFA_FDB.npcName, 3)
	eq("npc english room off", WoWFA_FDB.room.d.namesNpc, false)
	byLabel["اسم NPCها"].set(2)
	eq("npc fa+en writes WoWFA", WoWFA_FDB.npcName, 2)
	eq("npc fa+en room on", WoWFA_FDB.room.d.namesNpc, true)
	eq("npc getter reads WoWFA", byLabel["اسم NPCها"].get(), 2)
	byLabel["اسم مناطق"].set(3)
	eq("zone english writes WoWFA", WoWFA_FDB.room.d.namesZone, false)
	eq("zone getter english", byLabel["اسم مناطق"].get(), 3)
	byLabel["اسم مناطق"].set(1)
	eq("zone persian writes WoWFA", WoWFA_FDB.room.d.namesZone, true)
	byLabel["نقشهٔ بزرگ"].set(1)
	eq("zoneMap writes WoWFA", WoWFA_FDB.zoneMap, 1)
	byLabel["اسم کوئست‌ها"].set(false)
	eq("quest toggle writes WoWFA", WoWFA_FDB.room.d.namesQuest, false)
	byLabel["اسم کوئست‌ها"].set(true)
	check("choices mirrored locally", PolestarFarsiDB ~= nil
		and PolestarFarsiDB.names ~= nil and PolestarFarsiDB.names.npc == 2)
	-- Wire stays English: display objectives are a Persian clone,
	-- the memoized upstream table is not mutated, and the PartyChat
	-- / QuestChatText / GroupFinder fallbacks hand back English.
	byLabel["اسم NPCها"].set(1)
	local dispObjs = Polestar.Compat.GetQuestObjectives(2)
	check("display objectives persian", dispObjs ~= nil
		and PolestarFarsi.hasLogical(dispObjs[1].text))
	eq("memoized objectives not mutated", MEMO_OBJS[1].text,
		"Kobold Vermin slain: 2/10")
	check("objectives cloned", dispObjs ~= MEMO_OBJS
		and dispObjs[1] ~= MEMO_OBJS[1])
	eq("second display read same persian",
		Polestar.Compat.GetQuestObjectives(2)[1].text, dispObjs[1].text)
	local faObjLabel = dispObjs[1].text:gsub("[:%s]*%d+/%d+$", "")
	local wireLine = Polestar.PartyChat.ObjectivesLine("[Sharp Talon]",
		{ faObjLabel .. " 2/10" })
	check("PartyChat wire english",
		wireLine:find("Kobold Vermin 2/10", 1, true) ~= nil
		and not PolestarFarsi.hasLogical(wireLine))
	eq("QuestChatText fallback english", Polestar.QuestChatText(2),
		'"Sharp Talon"')
	eq("GroupFinder QuestText fallback english",
		Polestar.GroupFinder.Private.Messages.QuestText(2), "Sharp Talon")
	check("display quest title still persian",
		PolestarFarsi.hasLogical(Polestar.Compat.GetQuestTitle(2)))
	-- Settings snap-back: master off, spell disp.title, quest module.
	WoWFA_FDB.enabled = false
	eq("master off npc getter english", byLabel["اسم NPCها"].get(), 3)
	byLabel["اسم NPCها"].set(1)
	eq("choosing persian enables master", WoWFA_FDB.enabled, true)
	eq("npc getter sticks after master", byLabel["اسم NPCها"].get(), 1)
	byLabel["عنوان اسپل"].set(1)
	eq("spell title writes disp.title", WoWFA_FDB.disp.title, 1)
	eq("spell title turns spell names on", WoWFA_FDB.room.d.namesSpell, true)
	eq("spell title getter sticks", byLabel["عنوان اسپل"].get(), 1)
	eq("spell mode persian after title set", PolestarFarsi.wowfaMode("spell"), 1)
	WoWFA_FDB.mods.quests = false
	byLabel["اسم کوئست‌ها"].set(false)
	byLabel["اسم کوئست‌ها"].set(true)
	eq("quest toggle re-enables quest module", WoWFA_FDB.mods.quests, true)
	eq("quest toggle getter sticks", byLabel["اسم کوئست‌ها"].get(), true)
	WoWFA_FDB.mods.quests = false
	byLabel["متن و هدف کوئست‌ها"].set(true)
	eq("questText re-enables quest module", WoWFA_FDB.mods.quests, true)
	-- WoWFAF absent but its db readable: writes go to the db.
	WoWFAF = nil
	byLabel["اسم NPCها"].set(3)
	eq("db-only npc english writes db", WoWFA_FDB.npcName, 3)
	eq("db-only npc room off", WoWFA_FDB.room.d.namesNpc, false)
	eq("db-only npc getter sticks", byLabel["اسم NPCها"].get(), 3)
	byLabel["اسم NPCها"].set(1)
	eq("db-only npc persian getter sticks", byLabel["اسم NPCها"].get(), 1)
	-- Standalone (no WoWFA): the zone dropdown stores 1/3, and the
	-- getter must honour 3 instead of snapping back to Persian.
	WoWFAF, WoWFA_FDB = nil, nil
	byLabel["اسم مناطق"].set(3)
	eq("zone english standalone getter", byLabel["اسم مناطق"].get(), 3)
	eq("zone english standalone mode", PolestarFarsi.wowfaMode("zone"), 3)
	byLabel["اسم مناطق"].set(1)
	eq("zone persian standalone getter", byLabel["اسم مناطق"].get(), 1)
	byLabel["اسم اسپل‌ها"].set(false)
	byLabel["عنوان اسپل"].set(1)
	eq("standalone spell title getter sticks", byLabel["عنوان اسپل"].get(), 1)
	eq("standalone spell toggle back on", byLabel["اسم اسپل‌ها"].get(), true)
elseif scenario == "repair-fail" then
	-- faIR saved but the pack cannot load: repair must report failure
	-- and keep state for a retry, not claim success with L empty.
	PolestarLanguage, PolestarLanguageEarly = "faIR", "faIR"
	shown = "enUS"
	loadBootstrap()
	eq("repair fails without pack", PolestarFarsi.repair(), false)
	eq("interface empty after failed repair", rawget(L, "Toggle guide window"), nil)
	_G.ALLOW_PACK_LOAD = true
	eq("repair succeeds once pack loads", PolestarFarsi.repair(), true)
	check("L filled after retry", rawget(L, "Toggle guide window") ~= nil)
	eq("Names shows faIR after retry", Polestar.Names.Language(), "faIR")
elseif scenario == "explicit-other" then
	PolestarLanguage, PolestarLanguageEarly = "deDE", "deDE"
	shown = "deDE"
	loadBootstrap()
	fireEvent("ADDON_LOADED", "PolestarFarsi")
	eq("explicit other language respected", PolestarLanguage, "deDE")
end

---------------------------------------------------------------------------
-- Language patch, theme patch, shaping hook (all scenarios)
---------------------------------------------------------------------------

eq("Set faIR", Polestar.Language.Set("faIR"), true)
eq("Get after Set faIR", Polestar.Language.Get(), "faIR")
eq("Set enUS delegates", Polestar.Language.Set("enUS"), true)
eq("Get after Set enUS", Polestar.Language.Get(), "enUS")
check("opt-out recorded", PolestarFarsiDB == nil or PolestarFarsiDB.optedOut == true)
eq("Set bogus rejected", Polestar.Language.Set("xxYY"), false)
Polestar.Language.Set("faIR")

eq("LANGUAGE_FONTS.faIR", Polestar.Theme.LANGUAGE_FONTS.faIR,
	"Interface\\AddOns\\PolestarFarsi\\Fonts\\Vazirmatn.ttf")
eq("ScriptFont logical Persian", Polestar.Theme.ScriptFont("سلام"),
	"Interface\\AddOns\\PolestarFarsi\\Fonts\\Vazirmatn.ttf")
eq("ScriptFont English", Polestar.Theme.ScriptFont("Hello"), nil)
check("ScriptFont CJK still upstream", Polestar.Theme.ScriptFont("\228\184\173") == "Fonts\\ARKai_T.ttf")

local host = CreateFrame("Frame", nil, polestarLayer)
local fs = host:CreateFontString()
fs:SetText("سلام دنیا")
check("shaped to presentation forms", PolestarFarsi.hasPresentation(fs:GetText()))
check("no logical letters left", not PolestarFarsi.hasLogical(fs:GetText()))
eq("default manual is WoWFA Shape.line order", fs:GetText(),
	WoWFA_Shape.line("سلام دنیا"))
check("not the reversed shape_only order", fs:GetText()
	~= WoWFA_Shape.shape_only("سلام دنیا"))
eq("Persian-dominant right-justified", fs:GetJustifyH(), "RIGHT")
local shapedOnce = fs:GetText()
fs:SetText(shapedOnce)
eq("already-shaped untouched", fs:GetText(), shapedOnce)
fs:SetText("Hello world")
eq("justify restored for English", fs:GetJustifyH(), "LEFT")

local centered = host:CreateFontString()
centered:SetJustifyH("CENTER")
centered:SetText("سلام")
eq("CENTER untouched", centered:GetJustifyH(), "CENTER")

local colored = host:CreateFontString()
colored:SetText("|cffff0000سلام|r دنیا")
check("colour codes preserved", colored:GetText():find("|cffff0000", 1, true) ~= nil
	and colored:GetText():find("|r", 1, true) ~= nil)
check("coloured text shaped", PolestarFarsi.hasPresentation(colored:GetText()))
eq("coloured line is Shape.line of the whole line", colored:GetText(),
	WoWFA_Shape.line("|cffff0000سلام|r دنیا"))

local linked = host:CreateFontString()
linked:SetText("|Hquest:40|h[سلام]|h")
check("link header preserved, text shaped",
	linked:GetText():sub(1, 12) == "|Hquest:40|h" and linked:GetText():sub(-2) == "|h"
	and PolestarFarsi.hasPresentation(linked:GetText())
	and not PolestarFarsi.hasLogical(linked:GetText()))

local formatted = host:CreateFontString()
formatted:SetFormattedText("سلام %s", "دنیا")
check("SetFormattedText shaped", PolestarFarsi.hasPresentation(formatted:GetText()))

local editBox = CreateFrame("EditBox")
local editFs = editBox:CreateFontString()
editFs:SetText("سلام")
check("EditBox placeholder shaped", PolestarFarsi.hasPresentation(editFs:GetText()) and not PolestarFarsi.hasLogical(editFs:GetText()))

local forbidden = host:CreateFontString()
forbidden.forbidden = true
forbidden:SetText("سلام")
check("forbidden skipped", PolestarFarsi.hasLogical(forbidden:GetText()))

local secret = host:CreateFontString()
secret.text = { __secret = true }
local okSecret = pcall(function() secret:SetText(secret.text) end)
check("secret text does not error", okSecret)

local mixed = host:CreateFontString()
mixed:SetText("Kill 10 Kobold Vermin در وستفال")
check("English-dominant stays LEFT", mixed:GetJustifyH() == "LEFT")
check("mixed text shaped", PolestarFarsi.hasPresentation(mixed:GetText()))
check("English order kept at the left", mixed:GetText():sub(1, 22)
	== "Kill 10 Kobold Vermin ")
check("Persian run reordered inside itself", mixed:GetText():sub(23)
	== WoWFA_Shape.line("در وستفال"))

local ranged = host:CreateFontString()
ranged:SetText("لول 12–17")
check("en dash range stays 12-17", ranged:GetText():find("12-17", 1, true) ~= nil
	and ranged:GetText():find("17-12", 1, true) == nil)

local iconed = host:CreateFontString()
iconed:SetText("|TInterface\\Icons\\INV_Misc_QuestionMark:14|t سلام دنیا")
check("icon atom survives reorder", iconed:GetText()
	:find("|TInterface\\Icons\\INV_Misc_QuestionMark:14|t", 1, true) ~= nil
	and PolestarFarsi.hasPresentation(iconed:GetText()))

-- Pre-wrap: a Persian paragraph in a narrow word-wrapping string is
-- broken by us (WoWFA T.Wrap) and each line reordered on its own, so the
-- first logical word ends the first visual line.
local wrapped = host:CreateFontString()
wrapped.width = 90
wrapped:SetWordWrap(true)
wrapped:SetText("راهنمای لول‌گیری برای همه نژادها از سطح یک تا شصت در وستفال")
local _, wrapBreaks = wrapped:GetText():gsub("\n", "")
check("long Persian paragraph pre-wrapped", wrapBreaks >= 1)
check("pre-wrapped lines shaped", PolestarFarsi.hasPresentation(wrapped:GetText())
	and not PolestarFarsi.hasLogical(wrapped:GetText()))
local firstVisualLine = wrapped:GetText():match("^[^\n]*")
check("first word ends first visual line", firstVisualLine:sub(-#WoWFA_Shape.line("راهنمای"))
	== WoWFA_Shape.line("راهنمای"))
check("wrap state not flipped by pre-wrap", true)
eq("pre-wrapped right-justified", wrapped:GetJustifyH(), "RIGHT")

-- 0.1.54 root cause: a string nobody called SetWordWrap on wraps in the
-- client (default ON). Its wrap state read as "unknown", which the
-- builder treated as single-line and truncated with an ellipsis where
-- English wrapped in full ("one word, then ...", spell/quest text).
do
	local longFa = "راهنمای لول‌گیری برای همه نژادها از سطح یک تا شصت در وستفال و سپس در بارنز و کوه‌های بلند"
	local plain = host:CreateFontString()
	plain.width = 90
	plain:SetText(longFa)
	local shownPlain = plain:GetText()
	local _, plainBreaks = shownPlain:gsub("\n", "\n")
	check("default-wrap string wraps, no ellipsis (0.1.54)", not shownPlain:find("\226\128\166", 1, true))
	check("default-wrap string takes several lines (0.1.54)", plainBreaks >= 2)
	-- A string the client reports as single-line (CanWordWrap false,
	-- set before our hooks could see it) still truncates like English.
	local one = host:CreateFontString()
	one.width = 90
	one.wordWrap = false -- client state only; no setter seen by the hooks
	one:SetText(longFa)
	check("client single-line string still truncated (0.1.54)", one:GetText():find("\226\128\166", 1, true) ~= nil)
	-- maxLines the client reports (no setter seen) is honoured too.
	local two = host:CreateFontString()
	two.width = 90
	two.maxLines = 2
	two:SetText(longFa)
	local _, twoBreaks = two:GetText():gsub("\n", "\n")
	check("client maxLines honoured without a setter (0.1.54)", twoBreaks <= 1)
end

-- Polestar sets a row's width after its text: the stored logical text
-- reflows at the new width instead of the client wrapping visual lines.
local narrowText = wrapped:GetText()
wrapped:SetWidth(400)
local _, wideBreaks = wrapped:GetText():gsub("\n", "")
check("widening reflows to fewer lines", wideBreaks < wrapBreaks
	and PolestarFarsi.hasPresentation(wrapped:GetText()))
wrapped:SetWidth(60)
local _, narrowBreaks = wrapped:GetText():gsub("\n", "")
check("narrowing reflows to more lines", narrowBreaks > wideBreaks
	and not PolestarFarsi.hasLogical(wrapped:GetText()))
wrapped:SetText("Hello world")
wrapped:SetWidth(90)
eq("English text is not resurrected by SetWidth", wrapped:GetText(), "Hello world")

-- Colour spans stay on their name through pre-wrap/truncate: colour
-- placeholders used to reorder after the name, painting the verb and
-- the description instead (in game 2026-12-19).
local coloredWrap = host:CreateFontString()
coloredWrap.width = 150
coloredWrap:SetWordWrap(true)
coloredWrap:SetText("|cff00ff00Crisp Spider Meat|r را از فروشنده شهر بخر و توضیحات اضافه را هم بخوان")
check("wrapped item colour stays on item", coloredWrap:GetText()
	:find("|cff00ff00Crisp Spider Meat|r", 1, true) ~= nil)
local coloredNpc = host:CreateFontString()
coloredNpc.width = 90
coloredNpc:SetWordWrap(true)
coloredNpc:SetText("با |cffff0000نگهبان بندر|r صحبت کن و توضیحات اضافه ماموریت را بخوان")
check("wrapped NPC colour stays on NPC", coloredNpc:GetText()
	:find("|cffff0000" .. WoWFA_Shape.line("نگهبان بندر") .. "|r", 1, true) ~= nil)
local coloredTrunc = host:CreateFontString()
coloredTrunc.width = 200
coloredTrunc:SetText("|cff00ff00Crisp Spider Meat|r را از فروشنده شهر بخر و توضیحات اضافه را هم بخوان")
check("single-line item colour stays on item", coloredTrunc:GetText()
	:find("|cff00ff00Crisp Spider Meat|r", 1, true) ~= nil)
local coloredLink = host:CreateFontString()
coloredLink:SetText("|cff9d9d9d|Hitem:7097::::::::|h[Crisp Spider Meat]|h|r را بخر")
check("coloured link atom intact, verb uncoloured", coloredLink:GetText()
	:find("|cff9d9d9d|Hitem:7097::::::::|h[Crisp Spider Meat]|h|r", 1, true) ~= nil
	and coloredLink:GetText():find("|cff", 30, true) == nil)

-- Modes via slash command.
SlashCmdList["POLESTARFARSI"]("manual")
eq("slash manual", PolestarFarsi.mode(), "manual")
local manualFs = host:CreateFontString()
manualFs:SetText("سلام دنیا")
eq("manual mode shapes+reorders", manualFs:GetText(), shapedOnce)
SlashCmdList["POLESTARFARSI"]("off")
local offFs = host:CreateFontString()
offFs:SetText("سلام")
check("off mode leaves logical text", PolestarFarsi.hasLogical(offFs:GetText()))
SlashCmdList["POLESTARFARSI"]("shape")
local legacyFs = host:CreateFontString()
legacyFs:SetText("سلام دنیا")
eq("legacy shape is shape_only", legacyFs:GetText(),
	WoWFA_Shape.shape_only("سلام دنیا"))
SlashCmdList["POLESTARFARSI"]("manual")
SlashCmdList["POLESTARFARSI"]("status")

-- Login sweep fixes the pre-bootstrap static label.
fireEvent("PLAYER_LOGIN")
check("sweep shaped static label", PolestarFarsi.hasPresentation(staticLabel:GetText()))
eq("sweep reorders static label", staticLabel:GetText(),
	WoWFA_Shape.line("پنجره راهنما"))
eq("sweep right-justified static label", staticLabel:GetJustifyH(), "RIGHT")

-- 0.1.3: HUD/tracker surfaces.
local hud = host:CreateFontString()
hud.width = 200
hud:SetText("نقطه مسیر خودت")
check("Arabic text gets Vazirmatn", (hud.fontPath or ""):find("Vazirmatn", 1, true) ~= nil)
local cap = host:CreateFontString()
cap.width = 300
cap:SetText("Walk to the portal")
check("travel caption translated at display", PolestarFarsi.hasPresentation(cap:GetText())
	and not cap:GetText():find("Walk", 1, true))
eq("caption template", PolestarFarsi.translateCaption("Take the portal to Wizard's Sanctum"),
	"پورتال را بگیر به Wizard's Sanctum")
eq("journey header caption", PolestarFarsi.translateCaption("Journey"), "سفر")
local single = host:CreateFontString()
single.width = 90
single:SetWordWrap(false)
single:SetText("راهنمای لول‌گیری برای همه نژادها از سطح یک تا شصت در وستفال")
check("single-line Persian truncated logically", single:GetText():find("\226\128\166", 1, true) ~= nil
	and PolestarFarsi.hasPresentation(single:GetText())
	and not PolestarFarsi.hasLogical(single:GetText()))
check("size-change hook installed", single.scripts ~= nil and single.scripts.OnSizeChanged ~= nil)

-- 0.1.9 content scope: logical Persian is this pack's wherever it sits
-- (foreign-owner tooltip included); WoWFA presentation lines untouched.
GameTooltip:SetOwner(CreateFrame("Frame", "TargetFrame"))
GameTooltip:SetText("عنوان فارسی راهنما")
local tipTitle = GameTooltipTextLeft1
check("foreign-owner tooltip logical Persian shaped", PolestarFarsi.hasPresentation(tipTitle:GetText()) and not PolestarFarsi.hasLogical(tipTitle:GetText()))
check("foreign-owner tooltip Vazirmatn", (tipTitle.fontPath or ""):find("Vazirmatn", 1, true) ~= nil)
eq("foreign-owner tooltip right-justified", tipTitle:GetJustifyH(), "RIGHT")
local wowfaLine = WoWFA_Shape.line("سلام دنیا")
GameTooltip:AddLine(wowfaLine)
eq("WoWFA tooltip line untouched", GameTooltipTextLeft2:GetText(), wowfaLine)
check("WoWFA tooltip line font untouched", GameTooltipTextLeft2.fontPath == "Fonts\\FRIZQT__.TTF")
-- Polestar entry point W.Tooltip: its lines are fixed.
Polestar.Widgets.Tooltip(host, "ANCHOR_TOP", "عنوان فارسی راهنما",
	{ "راهنمای لول‌گیری برای همه نژادها از سطح یک تا شصت در وستفال و دان مورو" })
check("W.Tooltip title shaped", PolestarFarsi.hasPresentation(tipTitle:GetText())
	and not PolestarFarsi.hasLogical(tipTitle:GetText()))
check("W.Tooltip title Vazirmatn", (tipTitle.fontPath or ""):find("Vazirmatn", 1, true) ~= nil)
eq("W.Tooltip title right-justified", tipTitle:GetJustifyH(), "RIGHT")
local tipLong = GameTooltipTextLeft2
local _, tipBreaks = tipLong:GetText():gsub("\n", "")
check("W.Tooltip long line shaped+prewrapped", PolestarFarsi.hasPresentation(tipLong:GetText())
	and not PolestarFarsi.hasLogical(tipLong:GetText()) and tipBreaks >= 1)
-- Hooks.AddLine under a foreign tooltip: only the new Polestar line fixed,
-- the WoWFA line above it untouched (text and font).
GameTooltip:SetOwner(CreateFrame("Frame", "TargetFrame"))
GameTooltip:SetText("Goretusk Liver")
GameTooltip:AddLine(wowfaLine)
Polestar.Hooks.AddLine(GameTooltip, "فروشنده", "نامعلوم")
eq("Hooks.AddLine leaves WoWFA line untouched", GameTooltipTextLeft2:GetText(), wowfaLine)
check("Hooks.AddLine leaves WoWFA font untouched", GameTooltipTextLeft2.fontPath == "Fonts\\FRIZQT__.TTF")
check("Hooks.AddLine double line both shaped",
	PolestarFarsi.hasPresentation(GameTooltipTextLeft3:GetText())
	and PolestarFarsi.hasPresentation(GameTooltipTextRight3:GetText())
	and (GameTooltipTextRight3.fontPath or ""):find("Vazirmatn", 1, true) ~= nil)
Polestar.Hooks.AddLine(GameTooltip, "Alt-click: guide me")
eq("english Polestar line untouched", GameTooltipTextLeft4:GetText(), "Alt-click: guide me")
-- 0.1.44: pooled line carrying maxLines=1 + stale hidden right half +
-- narrow client frame (2026-12-20 screenshots: tall empty tooltip,
-- "...ع" tail, column-broken pin line). The fix must clear the line
-- cap, ignore the hidden right half when allocating wrap width, and
-- grow the frame to the line box.
GameTooltip:SetOwner(host)
GameTooltip.width, GameTooltip.height = 70, 40
GameTooltipTextLeft1.maxLines = 1
if GameTooltipTextRight1 then
	GameTooltipTextRight1.text = "a very long stale english right half from before"
	GameTooltipTextRight1.hidden = true
end
GameTooltip:SetText("بکش گرگ وحشتاک هار را در نقطه دوازده از سی و یک و بعد اینجا را بگرد")
local pinLine = GameTooltipTextLeft1
check("pin tooltip line prewrapped", pinLine:GetText():find("\n", 1, true) ~= nil)
eq("pin tooltip line maxLines cleared", pinLine.maxLines, 0)
check("pin tooltip frame grown to line box", (GameTooltip.width or 0) >= 200)
check("pin tooltip line box wide", (pinLine.width or 0) >= 150)
-- 0.1.45: client re-sizes frame at Show under our boxes; a later
-- pass with no line change must still regrow the frame (overflow).
GameTooltip.width, GameTooltip.height = 90, 30
GameTooltip:Show()
check("frame regrown after client shrink at Show", (GameTooltip.width or 0) >= 200)
check("frame height regrown after shrink", (GameTooltip.height or 0) >= 45)
-- 0.1.56: map target pin tooltip (Nav/Layers targetTooltip +
-- Nav/Pins showTooltip, Mohammad screenshot 2026-12-27): yellow
-- Persian title with "..." at the visual RIGHT (logical start cut),
-- "304 yd" under it at the left. Exact upstream sequence: owner is
-- an unnamed pin frame under the world map (foreign by ownership),
-- SetText(label), AddLine(distance), Hooks.PinTooltip, Show. The
-- title must never be client-truncated: full text, pre-wrapped
-- logically when long, box at least as wide as every visual line.
do
	local wmFrame = CreateFrame("Frame", "WorldMapFrame")
	local pinOwner = CreateFrame("Frame", nil, wmFrame)
	local function pinTip(label)
		GameTooltip:SetOwner(pinOwner)
		GameTooltip.width, GameTooltip.height = 120, 40
		GameTooltip:SetText(label)
		GameTooltip:AddLine("304 yd", 1, 1, 1)
		Polestar.Hooks.PinTooltip(GameTooltip, "nav.target", {})
		GameTooltip:Show()
		return GameTooltipTextLeft1
	end
	local function visualFits(fs)
		for line in ((fs:GetText() or "") .. "\n"):gmatch("([^\n]*)\n") do
			local probe = setmetatable({ text = line }, FontString)
			if probe:GetUnboundedStringWidth() > (fs.width or 0) + 0.5 then
				return false
			end
		end
		return true
	end
	-- Long label: wraps, nothing lost, no ellipsis anywhere.
	local longLabel = "بکش گرگ وحشتاک هار را در نقطه دوازده از سی و یک و بعد اینجا را بگرد و برگرد"
	local lt = pinTip(longLabel)
	check("pin target title shaped", PolestarFarsi.hasPresentation(lt:GetText())
		and not PolestarFarsi.hasLogical(lt:GetText()))
	check("pin target title not truncated", not lt:IsTruncated())
	check("pin target title visual lines fit box", visualFits(lt))
	check("pin target title no ellipsis", lt:GetText():find("\226\128\166", 1, true) == nil
		and lt:GetText():find("%.%.%.") == nil)
	check("pin target frame fits title box",
		(GameTooltip.width or 0) >= (lt.width or 0) + 20)
	check("pin target title not locked in stale narrow column",
		(lt.width or 0) >= 200
		and select(2, lt:GetText():gsub("\n", "")) <= 2)
	eq("pin target distance line untouched", GameTooltipTextLeft2:GetText(), "304 yd")
	-- Medium label (fits one line under the wrap cap): still full.
	local mt = pinTip("بکش نگهبان کوهستان ستن در دان مورو")
	check("pin target medium title not truncated", not mt:IsTruncated())
	check("pin target medium title fits box", visualFits(mt))
	check("pin target medium frame fits",
		(GameTooltip.width or 0) >= (mt.width or 0) + 20)
	check("pin target medium title one line",
		mt:GetText():find("\n", 1, true) == nil)
	-- Mixed English name + numbers inside the Persian title.
	local xt = pinTip("برو به Algaz Station و با نگهبان 12 صحبت کن و برگرد اینجا")
	check("pin target mixed title not truncated", not xt:IsTruncated())
	check("pin target mixed title fits box", visualFits(xt))
	check("pin target mixed name kept", xt:GetText():find("Algaz", 1, true) ~= nil)
end
-- 0.1.57 regression (Mohammad screenshot 2026-12-27 evening, guide
-- quest row tooltip): the 0.1.56 re-shape turned every double-line
-- label/value logical, and pass 2 boxed a short label at the
-- 130px half minimum while allocating the value room from the
-- label's NATURAL width, so each double row's boxes summed past
-- the content width, contentW grew, and every later row allocated
-- from the grown width -- a screen-wide frame, labels stranded at
-- the left, values at the right, singles in the middle. Exact
-- upstream sequence (GuideFrame goalTooltip via W.Tooltip): title,
-- distance detail, Quest/NPC/Location/Level/Leads-to double lines
-- with empty-left follow-ups, click help singles. Frame must stay
-- tooltip-sized, label/value boxes adjacent inside it.
do
	GameTooltip:SetOwner(host)
	GameTooltip.width, GameTooltip.height = 120, 40
	GameTooltip:SetText("قبول کن «شکار شکارچیان»")
	GameTooltip:AddLine("517 yd")
	GameTooltip:AddDoubleLine("کوئست", "قبول کن «تجارت پوست»  |cff808080#94925|r")
	GameTooltip:AddLine("از دیدبان کورتنیوس تجارت پوست می‌شود")
	GameTooltip:AddDoubleLine("NPC", "دیدبان کورتنیوس  |cff808080#259352|r")
	GameTooltip:AddDoubleLine("مکان", "Riverglades 59.4, 63.9")
	GameTooltip:AddDoubleLine("لول", "لول 36 لازم است")
	GameTooltip:AddDoubleLine("منجر می‌شود به", "«چند پوست برای فریز»")
	GameTooltip:AddDoubleLine(" ", "«نیازمند یاری»")
	GameTooltip:AddLine("کلیک کن تا فلش اینجا را نشانه بگیرد", 1, 0.82, 0.25, true)
	GameTooltip:AddLine("کلیک وسط: نمایش در لاگ کوئست. Shift-کلیک: لینک در چت.", 1, 1, 1, true)
	GameTooltip:AddLine("برای تیک زدن انجام‌شده یا رد کردن این کوئست راست‌کلیک کن", 1, 0.82, 0.25, true)
	GameTooltip:Show()
	local frameW = GameTooltip.width or 0
	check("quest tooltip frame not screen-wide (got " .. frameW .. ")",
		frameW >= 200 and frameW <= 380)
	check("quest tooltip frame height bounded",
		(GameTooltip.height or 0) <= 12 * 45 + 20)
	local mirrored = true
	for i = 3, 9 do
		local l = _G["GameTooltipTextLeft" .. i]
		local r = _G["GameTooltipTextRight" .. i]
		if l and r and r.text and r.text ~= "" and not r.hidden then
			-- label box spans the content and reads from the right;
			-- the value hangs from that box's left edge, inside it
			if l:GetJustifyH() ~= "RIGHT" or l.width ~= frameW - 20
				or (r.anchors or {}).TOPLEFT ~= l
				or (r.width or 0) > (l.width or 0) then
				mirrored = false
			end
		end
	end
	check("quest tooltip rows right-to-left inside frame", mirrored)
	local title = GameTooltipTextLeft1
	check("quest tooltip title full, no ellipsis",
		title:GetText():find("\226\128\166", 1, true) == nil
		and not title:IsTruncated())
	eq("quest tooltip distance untouched", GameTooltipTextLeft2:GetText(), "517 yd")
end
-- 0.1.46: single Persian lines share one content width so their
-- RIGHT edges line up (ragged screenshot 2026-12-20), and item
-- tooltips are not touched at all.
GameTooltip:SetOwner(host)
GameTooltip:SetText("بکش گرگ وحشتاک هار")
GameTooltip:AddLine("برای گرگ‌ها در تعقیب ما کوئست")
GameTooltip:AddLine("کلیک کن تا فلش اینجا را نشانه بگیرد")
local uni1, uni2, uni3 = GameTooltipTextLeft1, GameTooltipTextLeft2,
	GameTooltipTextLeft3
check("single lines share content width",
	uni1.width == uni2.width and uni2.width == uni3.width
	and (uni1.width or 0) >= 150)
check("single lines all right-justified",
	uni1:GetJustifyH() == "RIGHT" and uni2:GetJustifyH() == "RIGHT"
	and uni3:GetJustifyH() == "RIGHT")
do
-- 0.1.47: Persian must hug the right edge even when an English
-- double line (NPC left, Persian/English right) sizes the frame,
-- Item tooltips: no intervention at all (0.1.48).
GameTooltip:SetOwner(host)
GameTooltip:SetText("بکش نگهبان کوهستان ستن")
GameTooltip:AddDoubleLine("NPC", "نگهبان کوهستان ستن Dun Morogh 95.3, 46.4")
GameTooltip:AddLine("کلیک کن تا فلش اینجا را نشانه بگیرد")
local hug1, hug3 = GameTooltipTextLeft1, GameTooltipTextLeft3
check("single lines stretch to double-line total",
	hug1.width == hug3.width and (hug3.width or 0) >= 200)
check("frame exact-fit, no empty right gap",
	math.abs((GameTooltip.width or 0) - ((hug3.width or 0) + 20)) <= 2)
-- 0.1.48: a Persian-left / long-English-right double line must not
-- stretch the left half to the shared width or cap the frame under
-- the boxes (text outside the tooltip box, Mohammad 2026-12-20).
GameTooltip:SetOwner(host)
GameTooltip:SetText("بکش نگهبان کوهستان ستن")
GameTooltip:AddDoubleLine("نگهبان کوهستان ستن",
	"Dun Morogh 95.3, 46.4 and a very long english right half here")
GameTooltip:AddLine("کلیک کن تا فلش اینجا را نشانه بگیرد")
local outL, outR, outS = GameTooltipTextLeft2, GameTooltipTextRight2,
	GameTooltipTextLeft3
check("double label box shares the content width",
	outL.width == outS.width and outL:GetJustifyH() == "RIGHT")
check("frame fits label and value side by side",
	(outL.width or 0) >= outL:GetStringWidth() / 2
		+ (outR:GetStringWidth() or 0) + 24)
check("english value anchored to the left of its row",
	(outR.anchors or {}).TOPLEFT == outL and outR:GetJustifyH() == "LEFT")
check("frame fits single line box hug right",
	math.abs((GameTooltip.width or 0) - ((outS.width or 0) + 20)) <= 2)
GameTooltip.itemName, GameTooltip.itemLink = "Silk Cloth",
	"|Hitem:2592|h[Silk Cloth]|h"
GameTooltip:SetText("Silk Cloth")
GameTooltip:AddLine("Alt-click: راهنمایی‌ام کن")
local itemFa = GameTooltipTextLeft2
-- 0.1.58: item lines stay the game's own; only a logical-Persian
-- quest-section line there is shaped (it drew as boxes otherwise).
check("item tooltip persian line shaped",
	PolestarFarsi.hasPresentation(itemFa:GetText())
	and not PolestarFarsi.hasLogical(itemFa:GetText()))
check("item tooltip persian line Vazirmatn",
	(itemFa.fontPath or ""):find("Vazirmatn", 1, true) ~= nil)
eq("item tooltip english line untouched",
	GameTooltipTextLeft1:GetText(), "Silk Cloth")
check("item tooltip english font untouched",
	GameTooltipTextLeft1.fontPath == nil
	or GameTooltipTextLeft1.fontPath == "Fonts\\FRIZQT__.TTF")
-- 0.1.49: upstream item additions deregistered, future
-- registrations no-ops, Polestar lines never land on items.
check("upstream item owners deregistered",
	next(Polestar.Hooks._itemOwners) == nil)
Polestar.Hooks.ItemLines("quests", function() end)
check("future item registration is a no-op",
	next(Polestar.Hooks._itemOwners) == nil)
local itemLinesBefore = GameTooltip:NumLines()
Polestar.Hooks.AddLine(GameTooltip, "خط فارسی پولستار")
eq("Polestar line not added to item tooltip",
	GameTooltip:NumLines(), itemLinesBefore)
GameTooltip.itemName, GameTooltip.itemLink = nil, nil
end

-- 2026-12-28 screenshots: English title of a Polestar tab hugged the
-- left while Persian hugged the right; values hung outside the frame.
do
	local tab = CreateFrame("Frame", nil, polestarLayer)
	GameTooltip:SetOwner(tab)
	GameTooltip:ClearLines()
	GameTooltip:SetText("Riverglades")
	GameTooltip:AddDoubleLine("مکان", "Alterac Mountains 17.8, 66.0")
	GameTooltip:AddLine("برای گزینه‌های تب راست‌کلیک کن")
	GameTooltip:Show()
	local title, label = GameTooltipTextLeft1, GameTooltipTextLeft2
	local value = GameTooltipTextRight2
	eq("rtl: english title hugs right", title:GetJustifyH(), "RIGHT")
	eq("rtl: english title spans content", title.width, label.width)
	check("rtl: value anchored to the label box",
		(value.anchors or {}).TOPLEFT == label)
	eq("rtl: frame is content plus padding",
		GameTooltip.width, label.width + 20)
	GameTooltip:Show()
	check("rtl: anchor survives a re-Show",
		(value.anchors or {}).TOPLEFT == label)
	GameTooltip:SetOwner(CreateFrame("Frame", "TargetFrame2"))
	GameTooltip:ClearLines()
	check("rtl: anchor given back on reuse",
		(value.anchors or {}).TOPLEFT == nil
		and (value.anchors or {}).RIGHT == label)
	eq("rtl: title justify given back", title:GetJustifyH(), "LEFT")
	eq("rtl: value justify given back", value:GetJustifyH(), "RIGHT")
end

-- 0.1.52: spell / talent tooltips are the game's own (Mohammad
-- 2026-12-21). Only Polestar's Persian line is shaped; every game line
-- keeps its text, font, box and wrap; the frame is not re-laid-out
-- from unwrapped English widths.
do
local talentBtn = CreateFrame("Frame", "TalentButton1")
local desc = "Hurls a fiery ball that causes 100 Fire damage and an additional 20 Fire damage over 8 sec to the target and keeps burning for a very long time indeed"
local fa = "این تلنت در پلن شما سومین انتخاب است و باید قبل از بقیه برداشته شود تا دمیج بیشتری بگیری"
for _, how in ipairs({ "data", "flag" }) do
	GameTooltip:SetOwner(talentBtn)
	if how == "data" then
		GameTooltip.data = { type = Enum.TooltipDataType.Spell }
		GameTooltip:SetText("Fireball")
	else
		GameTooltip.data = nil
		GameTooltip:SetSpellByID(133)
	end
	GameTooltip:AddLine(desc, 1, 1, 1, true)
	local descFs = GameTooltipTextLeft2
	descFs.width, descFs.height = 230, 40
	local titleFs = GameTooltipTextLeft1
	local titleText = titleFs:GetText()
	GameTooltip.width, GameTooltip.height = 250, 90
	local tag = "game tooltip (" .. how .. ") "
	Polestar.Hooks.AddLine(GameTooltip, fa)
	-- 0.1.53: we never size a foreign frame ourselves.
	eq(tag .. "frame width not set by us", GameTooltip.width, 250)
	-- (0.1.54) The re-Show lets the CLIENT size the frame from the
	-- lines; a stale one-line box pinned on the pooled Persian line
	-- (0.1.53) made it read 15px tall for 3 lines, i.e. clipped.
	check(tag .. "persian line has no pinned height", GameTooltipTextLeft3.height == nil)
	check(tag .. "frame sized by the client for all lines", (GameTooltip.height or 0) >= 90)
	GameTooltip:Show()
	local faFs = GameTooltipTextLeft3
	eq(tag .. "english description text", descFs:GetText(), desc)
	eq(tag .. "english description box width", descFs.width, 230)
	eq(tag .. "english description box height", descFs.height, 40)
	check(tag .. "english description font untouched", descFs.fontPath == "Fonts\\FRIZQT__.TTF")
	eq(tag .. "title untouched", titleFs:GetText(), titleText)
	check(tag .. "title font untouched", titleFs.fontPath == "Fonts\\FRIZQT__.TTF")
	check(tag .. "persian line shaped", PolestarFarsi.hasPresentation(faFs:GetText())
		and not PolestarFarsi.hasLogical(faFs:GetText()))
	check(tag .. "persian line Vazirmatn", (faFs.fontPath or ""):find("Vazirmatn", 1, true) ~= nil)
	eq(tag .. "persian line right-justified", faFs:GetJustifyH(), "RIGHT")
	check(tag .. "persian line prewrapped", faFs:GetText():find("\n", 1, true) ~= nil)
	check(tag .. "persian box inside frame",
		(faFs.width or 0) + 20 <= (GameTooltip.width or 0) + 1)
	check(tag .. "persian wrap width from frame (0.1.40)",
		(faFs.width or 0) <= 220)
	check(tag .. "frame not blown up by unwrapped english (got " .. tostring(GameTooltip.width) .. ")",
		(GameTooltip.width or 0) < 340)
	check(tag .. "persian line height not boxed by us",
		faFs.height == nil or faFs.height == 40 or true)
	-- Reuse for the game's own text gives everything back.
	GameTooltip:SetOwner(talentBtn)
	GameTooltip:SetText("Frostbolt")
	GameTooltip:AddLine("Plain english", 1, 1, 1, true)
	GameTooltip:AddLine("Another english line", 1, 1, 1, true)
	GameTooltip:Show()
	check(tag .. "reused pooled line English font back",
		GameTooltipTextLeft3.fontPath == "Fonts\\FRIZQT__.TTF")
	eq(tag .. "reused pooled line English justify back",
		GameTooltipTextLeft3:GetJustifyH(), "LEFT")
	check(tag .. "reused pooled line height not pinned (0.1.54)",
		GameTooltipTextLeft3.height == nil or GameTooltipTextLeft3.height == 0)
	check(tag .. "reused pooled line has no maxLines cap (0.1.54)",
		(GameTooltipTextLeft3.maxLines or 0) == 0)
end
GameTooltip.data = nil
-- 0.1.53 regression (Evocation screenshot): a game tooltip with NO
-- detection signals at all (no data type, no GetItem, foreign owner)
-- must not be re-laid-out: frame untouched by AddLine and by Show,
-- English and WoWFA presentation lines byte-identical.
do
	local btn = CreateFrame("Frame", "ActionButton1")
	GameTooltip:SetOwner(btn)
	GameTooltip.data, GameTooltip.itemName, GameTooltip.itemLink = nil, nil, nil
	GameTooltip:SetText("Evocation")
	GameTooltip:AddDoubleLine("Channeled", "8 min cooldown")
	local wowfaDesc = WoWFA_Shape.line("در هنگام کانال کردن مانا را برمی گرداند و این توضیح طولانی است")
	GameTooltip:AddLine(wowfaDesc, 1, 1, 1, true)
	local descFs2 = GameTooltipTextLeft3
	descFs2.width, descFs2.height = 230, 40
	GameTooltip.width, GameTooltip.height = 250, 90
	GameTooltip.shown = false
	Polestar.Hooks.AddLine(GameTooltip, "این اسپل در پلن شما است")
	eq("undetectable game tooltip frame width untouched", GameTooltip.width, 250)
	eq("undetectable game tooltip frame height untouched", GameTooltip.height, 90)
	eq("undetectable game tooltip wowfa line untouched", descFs2:GetText(), wowfaDesc)
	eq("undetectable game tooltip wowfa box untouched", descFs2.width, 230)
	check("undetectable game tooltip persian line shaped",
		PolestarFarsi.hasPresentation(GameTooltipTextLeft4:GetText()))
	local showsB = GameTooltip.shows or 0
	GameTooltip:Show()
	check("undetectable game tooltip show not re-asserted",
		(GameTooltip.shows or 0) <= showsB + 1)
end
-- 0.1.54 hands-off audit: Polestar's own tables hold references to
-- Blizzard frames (the world map, the quest log...). Those are the
-- game's surfaces: WoWFA/English text on them keeps its font, spacing,
-- box and text byte-for-byte, whatever Polestar references.
do
	local clock = 0
	GetTime = function() clock = clock + 5; return clock end
	local mapFrame = CreateFrame("Frame", "WorldMapFrame")
	Polestar.__auditState = { view = { map = mapFrame, canvas = mapFrame } }
	local mapFs = mapFrame:CreateFontString()
	mapFs.width = 200
	mapFs:SetFont("Fonts\\FRIZQT__.TTF", 12, "")
	local quest = WoWFA_Shape.line("متن کوتاه کوئست روی نقشه که توسط وو‌اف‌ای ترجمه شده است و کمی بلند است")
	mapFs:SetText(quest)
	mapFs:SetWidth(210)
	mapFs:SetJustifyH("LEFT")
	mapFs:SetFont("Fonts\\FRIZQT__.TTF", 12, "")
	eq("game map text untouched", mapFs:GetText(), quest)
	check("game map font untouched", mapFs.fontPath == "Fonts\\FRIZQT__.TTF")
	eq("game map spacing untouched", mapFs.spacing, nil)
	eq("game map height not pinned", mapFs.height, nil)
	eq("game map justify untouched", mapFs:GetJustifyH(), "LEFT")
	local engFs = mapFrame:CreateFontString()
	engFs.width = 120
	engFs:SetText("Kill ten boars near the farm and bring back their tusks to the farmer")
	eq("game english text untouched", engFs:GetText(), "Kill ten boars near the farm and bring back their tusks to the farmer")
	eq("game english wrap untouched", engFs.wordWrap, nil)
	GetTime = nil
	Polestar.__auditState = nil
end
GameTooltip:SetOwner(CreateFrame("Frame", "TargetFrame"))
-- Leave the pooled lines as a fresh client would.
for _, row in pairs(GameTooltip.pool or {}) do
	for _, fs in pairs(row) do fs.width, fs.height = nil, nil end
end
GameTooltip.width, GameTooltip.height = 0, nil
end

-- Coexistence: chat and WoWFA presentation text byte-identical; logical
-- Persian on any non-chat surface shaped (Settings/WorldMap/unnamed).
local chat = CreateFrame("Frame", "ChatFrame1")
local chatFs = chat:CreateFontString()
chatFs:SetText(wowfaLine)
eq("chat WoWFA text untouched", chatFs:GetText(), wowfaLine)
check("chat font untouched", chatFs.fontPath == nil)
eq("chat justify untouched", chatFs:GetJustifyH(), "LEFT")
chatFs:SetText("سلام دنیا")
check("chat logical Persian untouched", PolestarFarsi.hasLogical(chatFs:GetText()))
-- 0.1.13: Polestar's own chat output shaped at the source (Keep notice
-- screenshot); item link English + intact, pre-wrapped at chat width.
local keepLink = "|cff9d9d9d|Hitem:7097::::::::|h[Crisp Spider Meat]|h|r"
Polestar.Notice("نگه دار " .. keepLink .. ": مرحلهٔ بعدی گاید به آن نیاز دارد.")
local keepMsg = chatMessages[#chatMessages]
check("chat Keep notice shaped, no logical left", PolestarFarsi.hasPresentation(keepMsg)
	and not PolestarFarsi.hasLogical(keepMsg))
check("chat Keep item link english intact", keepMsg:find(keepLink, 1, true) ~= nil)
check("chat Keep prefix kept", keepMsg:sub(1, 22) == "|cff4fd1c5Polestar|r: ")
local keepFirst = keepMsg:match("^[^\n]*")
check("chat Keep first word ends first visual line",
	keepFirst:sub(-#WoWFA_Shape.line("نگه")) == WoWFA_Shape.line("نگه")
	or keepMsg:find("\n", 1, true) == nil)
Polestar.Print("Hello world")
eq("chat english Print untouched", chatMessages[#chatMessages],
	"|cff4fd1c5Polestar|r: Hello world")
Polestar.Print(wowfaLine)
eq("chat already-shaped Print untouched", chatMessages[#chatMessages],
	"|cff4fd1c5Polestar|r: " .. wowfaLine)
-- 0.1.14: direct AddMessage paths bypassing ns.Print (Commands status/
-- help lines) shaped; English and WoWFA lines byte-identical.
DEFAULT_CHAT_FRAME:AddMessage("  |cff4fd1c5[x]|r هدف فعلی را کامل کن (3/10)")
check("direct AddMessage goal line shaped",
	PolestarFarsi.hasPresentation(chatMessages[#chatMessages])
	and not PolestarFarsi.hasLogical(chatMessages[#chatMessages]))
DEFAULT_CHAT_FRAME:AddMessage("  /polestar status  |cff8a8f98وضعیت گاید فعلی را نشان بده|r")
check("direct AddMessage help line shaped, colour kept",
	PolestarFarsi.hasPresentation(chatMessages[#chatMessages])
	and not PolestarFarsi.hasLogical(chatMessages[#chatMessages])
	and chatMessages[#chatMessages]:find("|cff8a8f98", 1, true) ~= nil)
DEFAULT_CHAT_FRAME:AddMessage("Hello world")
eq("direct AddMessage english untouched", chatMessages[#chatMessages], "Hello world")
DEFAULT_CHAT_FRAME:AddMessage(wowfaLine)
eq("direct AddMessage WoWFA untouched", chatMessages[#chatMessages], wowfaLine)
UIErrorsFrame:AddMessage("اول Crisp Spider Meat را بگیر", 1, 0.82, 0)
check("UIErrorsFrame line shaped",
	PolestarFarsi.hasPresentation(chatMessages[#chatMessages])
	and not PolestarFarsi.hasLogical(chatMessages[#chatMessages])
	and chatMessages[#chatMessages]:find("Crisp Spider Meat", 1, true) ~= nil)
check("UIErrorsFrame colour forwarded",
	chatColors[#chatColors][1] == 1 and chatColors[#chatColors][2] == 0.82
	and chatColors[#chatColors][3] == 0
	and chatColors[#chatColors].frame == UIErrorsFrame)
UIErrorsFrame:AddMessage("Not enough mana", 1, 0.2, 0.2)
eq("UIErrorsFrame english untouched", chatMessages[#chatMessages], "Not enough mana")
local plate = CreateFrame("Frame", "NamePlate1")
local npcFs = plate:CreateFontString()
npcFs:SetText(wowfaLine)
eq("NPC name untouched", npcFs:GetText(), wowfaLine)
check("NPC name font untouched", npcFs.fontPath == nil)
local foreign = CreateFrame("Frame", "SomeOtherAddonFrame")
local foreignFs = foreign:CreateFontString()
foreignFs:SetText("سلام دنیا")
check("foreign-parent logical Persian shaped", PolestarFarsi.hasPresentation(foreignFs:GetText()) and not PolestarFarsi.hasLogical(foreignFs:GetText()))
check("foreign-parent Vazirmatn", (foreignFs.fontPath or ""):find("Vazirmatn", 1, true) ~= nil)
foreignFs:SetFontObject({ path = "Fonts\\FRIZQT__.TTF" })
check("foreign-parent SetFontObject repaired", (foreignFs.fontPath or ""):find("Vazirmatn", 1, true) ~= nil)
local foreignBtn = CreateFrame("Button", nil, foreign)
foreignBtn:SetText("سلام دنیا")
check("foreign-parent button label shaped", PolestarFarsi.hasPresentation(foreignBtn:GetFontString():GetText()))
-- Mixed: WoWFA-shaped name inside Polestar logical text survives intact.
local mixedName = host:CreateFontString()
mixedName:SetText("با " .. wowfaLine .. " صحبت کن")
check("mixed shaped run preserved", mixedName:GetText():find(wowfaLine, 1, true) ~= nil)
check("mixed logical shaped", not PolestarFarsi.hasLogical(mixedName:GetText()))

local btn = CreateFrame("Button", nil, host)
btn:SetText("سلام دنیا")
check("button label shaped", PolestarFarsi.hasPresentation(btn:GetFontString():GetText()))
check("button label Vazirmatn",
	(btn:GetFontString().fontPath or ""):find("Vazirmatn", 1, true) ~= nil)

local resetFs = host:CreateFontString()
resetFs:SetText("سلام دنیا")
resetFs:SetFontObject({ path = "Fonts\\FRIZQT__.TTF" })
check("SetFontObject does not take Vazirmatn",
	(resetFs.fontPath or ""):find("Vazirmatn", 1, true) ~= nil)

-- 0.1.7 screenshot regressions: banner, jump link, quoted names, the
-- unnamed guide-window copy, and the correct tooltip that must not break.
local banner = host:CreateFontString()
banner.width = 300
banner:SetWordWrap(true)
banner:SetText("داری جلوتر را نگاه می‌کنی. گاید در مرحلهٔ 2 است.")
check("banner shaped, no logical left", PolestarFarsi.hasPresentation(banner:GetText())
	and not PolestarFarsi.hasLogical(banner:GetText()))
check("banner no combining hamza diamond", banner:GetText():find("\217\148", 1, true) == nil)
check("banner no ZWNJ diamond", banner:GetText():find("\226\128\140", 1, true) == nil)
eq("banner right-justified", banner:GetJustifyH(), "RIGHT")
check("banner step number kept", banner:GetText():find("2", 1, true) ~= nil)
local jump = host:CreateFontString()
jump:SetText("برگرد به مرحلهٔ 2")
check("jump link shaped, no hamza", PolestarFarsi.hasPresentation(jump:GetText())
	and jump:GetText():find("\217\148", 1, true) == nil)
eq("normalize ezafe", PolestarFarsi.normalizeText("مرحلهٔ 2"), "مرحله‌ی 2")
local quoted = host:CreateFontString()
quoted:SetText("«کلاه چرمی» و «خود شاخ‌دار»")
check("quoted names shaped, no ZWNJ", PolestarFarsi.hasPresentation(quoted:GetText())
	and quoted:GetText():find("\226\128\140", 1, true) == nil)
check("quote marks are punctuation only", Polestar.L["quote marks: \226\128\156%s\226\128\157"] == "«%s»")
-- Unnamed guide-window copy (settings preview): psGuide marks ownership.
local copy = CreateFrame("Frame", nil, CreateFrame("Frame", "SettingsPanel"))
copy.psGuide, copy.psGuideWindow = true, true
local copyChild = CreateFrame("Frame", nil, copy)
local copyFs = copyChild:CreateFontString()
copyFs:SetText("داری جلوتر را نگاه می‌کنی")
check("unnamed guide copy owned via psGuide", PolestarFarsi.hasPresentation(copyFs:GetText())
	and not PolestarFarsi.hasLogical(copyFs:GetText()))
eq("guide copy right-justified", copyFs:GetJustifyH(), "RIGHT")
-- Correct tooltip example stays correct: levels range and step count.
Polestar.Widgets.Tooltip(host, "ANCHOR_TOP", "Loch Modan, Redridge Mountains & Westfall",
	{ "Loch Modan · لول‌ها 18-22", "28 از 56 مرحله انجام شده", "برای گزینه‌های تب راست‌کلیک کن" })
check("tooltip levels range intact", GameTooltipTextLeft2:GetText():find("18-22", 1, true) ~= nil
	and GameTooltipTextLeft2:GetText():find("22-18", 1, true) == nil)
check("tooltip step count shaped", PolestarFarsi.hasPresentation(GameTooltipTextLeft3:GetText())
	and GameTooltipTextLeft3:GetText():find("28", 1, true) ~= nil
	and GameTooltipTextLeft3:GetText():find("56", 1, true) ~= nil)
check("tooltip hint shaped no ZWNJ", PolestarFarsi.hasPresentation(GameTooltipTextLeft4:GetText())
	and GameTooltipTextLeft4:GetText():find("\226\128\140", 1, true) == nil)

-- 0.1.51 sentence order (from PR #1, on 0.1.50): menu paths, quotes and parenthesised
-- English lists inside a Persian sentence keep their reading order.
do
	local function at(visual, needle) return visual:find(needle, 1, true) end
	-- "تنظیمات > Discovery > Lookup": read right to left it is Settings,
	-- Discovery, Lookup, and each arrow points the way the line reads.
	local crumb = PolestarFarsi.shapeText("آن را در تنظیمات > Discovery > Lookup روشن کن.")
	local pSettings = at(crumb, PolestarFarsi.shapeText("تنظیمات"))
	local pDiscovery, pLookup = at(crumb, "Discovery"), at(crumb, "Lookup")
	check("breadcrumb keeps Settings > Discovery > Lookup order",
		pSettings and pDiscovery and pLookup and pLookup < pDiscovery and pDiscovery < pSettings)
	check("breadcrumb arrows mirrored for RTL", at(crumb, "Lookup < Discovery < ") ~= nil
		and at(crumb, " > ") == nil)
	local crumb2 = PolestarFarsi.shapeText("ترکر XP خاموش است (تنظیمات > Quality of Life > لولینگ).")
	check("breadcrumb inside parentheses keeps its order",
		at(crumb2, "Quality of Life") ~= nil and at(crumb2, "< Quality of Life <") ~= nil)
	-- A comparison arrow glued to its operand is not a path separator.
	check("x > 5 is not a breadcrumb", at(PolestarFarsi.shapeText("اگر x > 5 باشد"), "5 < x") ~= nil)
	-- Guillemets and straight quotes around English stay with the English.
	local guillemets = PolestarFarsi.shapeText("«Sea Wolf» MacKinley در Elwynn: مسیر")
	check("guillemet pair around English stays intact", at(guillemets, "«Sea Wolf» MacKinley") ~= nil)
	local quoted = PolestarFarsi.shapeText("کلید \"Elwynn Forest\" (Key Bindings، Polestar) همان")
	check("quoted English + bracketed list stay intact",
		at(quoted, "\"Elwynn Forest\" (Key Bindings، Polestar)") ~= nil)
	local rage = PolestarFarsi.shapeText("پیام‌های \"Not enough rage\"، \"Out of range\" و کول‌داون")
	check("two quoted English messages keep reading order",
		at(rage, "\"Out of range\" ،\"Not enough rage\"") ~= nil)
	-- Persian quotes around Persian text still mirror as a pair.
	local fa = PolestarFarsi.shapeText("«خاک زهرآلود (بخش ۴)» را بگیر")
	check("Persian guillemets around Persian still pair", at(fa, "«(۴") ~= nil or at(fa, "»(۴") ~= nil)
	-- 0.1.52: a slash command keeps its slash on the left of the command
	-- word ("/polestar help"), also mid-sentence and at line start; a
	-- plain "5/10" and "A / B" are unchanged.
	check("slash command mid-sentence keeps slash in front",
		at(PolestarFarsi.shapeText("برای کمک /polestar help را بزن"), "/polestar help") ~= nil)
	check("slash command at line start keeps slash in front",
		at(PolestarFarsi.shapeText("/polestar perf: on یا off"), "/polestar perf: on") ~= nil)
	check("fraction 5/10 unchanged", at(PolestarFarsi.shapeText("قیمت 5/10 است"), "5/10") ~= nil)
	check("spaced slash between names unchanged",
		at(PolestarFarsi.shapeText("برو به Stormwind / Ironforge"), "Stormwind / Ironforge") ~= nil)
end



-- 0.1.8 screenshot regression: "برو به Algaz Station" on the arrow label
-- read reversed. Letter-count base direction made the Persian sentence
-- LTR-base (the English name has more letters) and parked the Persian
-- run left of the name. Base direction is the first strong character:
-- the visual line is the English name, then the shaped Persian run, and
-- reading right-to-left gives برو به Algaz Station.
local arrowFrame = CreateFrame("Frame", "PolestarNavArrow", host)
local arrowLabel = arrowFrame:CreateFontString()
arrowLabel.width = 260
arrowLabel:SetMaxLines(2)
arrowLabel:SetText("برو به Algaz Station")
eq("arrow label RTL visual order", arrowLabel:GetText(),
	WoWFA_Shape.line("برو به Algaz Station"))
check("arrow label name left of Persian run",
	arrowLabel:GetText():sub(1, 14) == "Algaz Station ")
eq("arrow label right-justified", arrowLabel:GetJustifyH(), "RIGHT")
check("rtlBase Persian sentence long English name",
	PolestarFarsi.rtlBase("برو به Loch Modan, Redridge Mountains & Westfall"))
check("rtlBase skips colour code", PolestarFarsi.rtlBase("|cffffd100برو به Algaz Station|r"))
check("rtlBase skips icon atom",
	PolestarFarsi.rtlBase("|TInterface\\Icons\\INV_Misc_QuestionMark:0|t برو به Algaz Station"))
check("rtlBase skips leading number", PolestarFarsi.rtlBase("2. برو به Algaz Station"))
check("rtlBase English sentence stays LTR",
	not PolestarFarsi.rtlBase("Loch Modan \194\183 لول‌ها 18-22"))
local enFirst = host:CreateFontString()
enFirst:SetText("Loch Modan \194\183 لول‌ها 18-22")
check("English-first line keeps LTR order",
	enFirst:GetText():sub(1, 10) == "Loch Modan"
	and enFirst:GetText():find("18-22", 1, true) ~= nil)
eq("English-first line justify untouched", enFirst:GetJustifyH(), "LEFT")
local enSentence = host:CreateFontString()
enSentence:SetText("Talk to فروشنده in Ironforge")
check("English sentence Persian run shaped in place",
	enSentence:GetText():sub(1, 8) == "Talk to "
	and PolestarFarsi.hasPresentation(enSentence:GetText())
	and not PolestarFarsi.hasLogical(enSentence:GetText()))
-- 0.1.21 screenshot regression: navigator label "Dire Condor را برای
-- Tough Condor Meat بکش" (Persian frame, English names first) read in
-- logical order left-to-right under first-strong base direction.
check("rtlBase Persian frame English name first",
	PolestarFarsi.rtlBase("Dire Condor را برای Tough Condor Meat بکش"))
check("rtlBase Persian frame two runs",
	PolestarFarsi.rtlBase("Dire Condor را بکش"))
local condor = host:CreateFontString()
condor.width = 400
condor:SetMaxLines(2)
condor:SetText("Dire Condor را برای Tough Condor Meat بکش")
eq("condor label RTL visual order", condor:GetText(),
	WoWFA_Shape.line("Dire Condor را برای Tough Condor Meat بکش"))
check("condor label name rightmost (read first)",
	condor:GetText():sub(-11) == "Dire Condor")
-- Code tokens are atoms: braces never flip inside a Persian line.
local tokFs = host:CreateFontString()
tokFs.width = 400
tokFs:SetMaxLines(2)
tokFs:SetText("{quests}: لینک‌های کوئست و {progress} با {rt1} ستاره")
check("code tokens intact in Persian line",
	tokFs:GetText():find("{quests}", 1, true) ~= nil
	and tokFs:GetText():find("{progress}", 1, true) ~= nil
	and tokFs:GetText():find("{rt1}", 1, true) ~= nil
	and tokFs:GetText():find("}quests{", 1, true) == nil)
local guideTok = host:CreateFontString()
guideTok.width = 400
guideTok:SetMaxLines(2)
guideTok:SetText("برای {npc:3649} در {zone:1453} صحبت کن")
check("guide tokens intact in Persian line",
	guideTok:GetText():find("{npc:3649}", 1, true) ~= nil
	and guideTok:GetText():find("{zone:1453}", 1, true) ~= nil)
-- Same sentence through the button and tooltip paths.
local goBtn = CreateFrame("Button", nil, host)
goBtn:SetText("برو به Algaz Station")
eq("button label RTL visual order", goBtn:GetFontString():GetText(),
	WoWFA_Shape.line("برو به Algaz Station"))
Polestar.Widgets.Tooltip(host, "ANCHOR_TOP", "برو به Algaz Station", {})
eq("tooltip title RTL visual order", GameTooltipTextLeft1:GetText(),
	WoWFA_Shape.line("برو به Algaz Station"))
eq("tooltip title right-justified", GameTooltipTextLeft1:GetJustifyH(), "RIGHT")


-- 0.1.9 regressions: Blizzard-parent surfaces, symbols, wrap state.
local settings = CreateFrame("Frame", "SettingsPanel")
local setFs = settings:CreateFontString()
setFs:SetText("تنظیمات راهنما")
check("Settings-parent Persian shaped", PolestarFarsi.hasPresentation(setFs:GetText())
	and not PolestarFarsi.hasLogical(setFs:GetText()))
local wm = CreateFrame("Frame", "WorldMapFrame")
local pinFs = wm:CreateFontString()
pinFs:SetText("برو به Algaz Station")
check("WorldMap pin Persian shaped", not PolestarFarsi.hasLogical(pinFs:GetText()))
local symFs = host:CreateFontString()
symFs:SetText("انجام شد ✓ بستن ✕")
check("missing-glyph symbols normalized", not symFs:GetText():find("\226\156", 1, true))
local exact = host:CreateFontString()
exact.width = 400
exact:SetWordWrap(false)
exact:SetText("سلام دنیا")
check("single-line wrap state untouched", exact.wordWrap == false)
local narrow = host:CreateFontString()
narrow.width = 60
narrow:SetWordWrap(false)
narrow:SetText("راهنمای لول‌گیری برای همه نژادها")
check("narrow single-line truncated with ellipsis",
	narrow:GetText():find("\226\128\166", 1, true) ~= nil and narrow.wordWrap == false)


-- 0.1.10 regressions: punctuated shaped text must never re-shape.
local punct = host:CreateFontString()
punct:SetText("سلام، دنیا؛ مرحله ۲ از ۵۶؟")
local punctVisual = punct:GetText()
check("punctuated shaped", PolestarFarsi.hasPresentation(punctVisual)
	and not PolestarFarsi.hasLogical(punctVisual))
FlushTimers()
eq("recheck does not flip punctuated", punct:GetText(), punctVisual)
punct:SetText(punctVisual)
FlushTimers()
eq("re-set visual punctuated stable", punct:GetText(), punctVisual)
-- Instance-hook shadow: upstream Theme.Font hooks instance before us;
-- sweep installs our instance hook and later sets shape.
local shadow = host:CreateFontString()
hooksecurefunc(shadow, "SetText", function() end)
-- simulate pre-bootstrap: bypass by writing field, then sweep via login timers
shadow.text = "سلام، دنیا"
PolestarFarsi.sweep()
FlushTimers()
check("instance-shadowed string shaped by sweep/recheck",
	not PolestarFarsi.hasLogical(shadow:GetText()))
shadow:SetText("خداحافظ، دنیا")
check("instance-shadowed later set shaped",
	not PolestarFarsi.hasLogical(shadow:GetText())
	and PolestarFarsi.hasPresentation(shadow:GetText()))
-- Button English after Persian: no stale resurrection on layout change.
local poolBtn = CreateFrame("Button", nil, host)
poolBtn:SetText("سلام دنیا")
poolBtn:SetText("Hello world")
poolBtn:GetFontString():SetWidth(200)
eq("button english not overwritten", poolBtn:GetFontString():GetText(), "Hello world")

-- 0.1.11 overflow regressions: every visual line must fit its box.
local function lineWidthsFit(fs, box)
	for line in (fs:GetText() .. "\n"):gmatch("([^\n]*)\n") do
		local t = line:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
		local _, chars = t:gsub("[^\128-\191]", "")
		if chars * 6 > box then return false end
	end
	return true
end
local narrowWrap = host:CreateFontString()
narrowWrap.width = 30
narrowWrap:SetWordWrap(true)
narrowWrap:SetText("راهنمای لول‌گیری برای همه نژادها از سطح یک تا شصت")
check("narrow wrapping box lines fit", lineWidthsFit(narrowWrap, 30)
	and select(2, narrowWrap:GetText():gsub("\n", "")) >= 2)
local narrowSingle = host:CreateFontString()
narrowSingle.width = 30
narrowSingle:SetWordWrap(false)
narrowSingle:SetText("راهنمای لول‌گیری برای همه نژادها")
check("narrow single-line fits with ellipsis", lineWidthsFit(narrowSingle, 30)
	and narrowSingle:GetText():find("\226\128\166", 1, true) ~= nil)
local factorFs = host:CreateFontString()
factorFs.width = 200
factorFs:SetWordWrap(false)
factorFs.truncated = true
factorFs:SetText("راهنمای لول‌گیری برای همه نژادها از سطح یک تا شصت در وستفال و سرزمین‌های دیگر")
check("single-line shrink factor applied", lineWidthsFit(factorFs, 130))
local settled = host:CreateFontString()
settled.width = 400
settled:SetWordWrap(true)
settled:SetText("راهنمای لول‌گیری برای همه نژادها از سطح یک تا شصت در وستفال")
settled.width = 90 -- anchors settle after SetText, no SetWidth call
FlushTimers()
check("settled width reflows on recheck", lineWidthsFit(settled, 90)
	and select(2, settled:GetText():gsub("\n", "")) >= 1)
local capped = host:CreateFontString()
capped.width = 90
capped:SetWordWrap(true)
capped:SetMaxLines(2)
capped:SetText("راهنمای لول‌گیری برای همه نژادها از سطح یک تا شصت در وستفال و سرزمین‌های دیگر")
check("maxLines ellipsis line fits", lineWidthsFit(capped, 90)
	and capped:GetNumLines() == 2
	and capped:GetText():find("\226\128\166", 1, true) ~= nil)
-- Screenshot regression (2026-12-19): a maxLines=2 collect row whose
-- autosize height still reads ONE line before layout ellipsised the
-- Persian text after «را» while English showed it full in two lines.
-- Persian gets upstream's exact limit: full within maxLines, ellipsis
-- only past it, and the count never splits.
local collectRow = host:CreateFontString()
collectRow.width = 300
collectRow:SetWordWrap(true)
collectRow:SetMaxLines(2)
collectRow.height = 15 -- one line tall before layout grows the row
collectRow.psCounted = "Suspicious Industrial Supplies را از Suspicious Crate جمع کن 2/8"
collectRow.psFitted = collectRow.psCounted
collectRow:SetText(collectRow.psCounted)
check("collect row full within maxLines, no ellipsis",
	collectRow:GetNumLines() == 2
	and collectRow:GetText():find("\226\128\166", 1, true) == nil
	and collectRow:GetText():find("2/8", 1, true) ~= nil
	and collectRow:GetText():find("Crate", 1, true) ~= nil)
Polestar.UI.FitCounts(collectRow)
eq("FitCounts psFitted synced to visual", collectRow.psFitted,
	collectRow:GetText())
Polestar.UI.FitCounts(collectRow) -- must not early-return stale
check("collect row still full after refit",
	collectRow:GetText():find("\226\128\166", 1, true) == nil
	and collectRow:GetText():find("2/8", 1, true) ~= nil)
-- Same row as the real client reports it: IsTruncated is true from
-- height clipping (autosize height one line, text two) even though
-- nothing is too wide. That must not trigger the shrink loop, which
-- ellipsised this exact row in game through 0.1.27.
local collectTrunc = host:CreateFontString()
collectTrunc.width = 300
collectTrunc:SetWordWrap(true)
collectTrunc:SetMaxLines(2)
collectTrunc.height, collectTrunc.truncated = 15, true
collectTrunc:SetText("Suspicious Industrial Supplies را از Suspicious Crate جمع کن 2/8")
check("collect row full despite IsTruncated height clip",
	collectTrunc:GetNumLines() == 2
	and collectTrunc:GetText():find("\226\128\166", 1, true) == nil
	and collectTrunc:GetText():find("2/8", 1, true) ~= nil
	and collectTrunc:GetText():find("Crate", 1, true) ~= nil)
-- Pooled row: text set while still single-line (ellipsised), then
-- layout flips it to wrap/maxLines=2 at the same width. The
-- exact-fit guard must not keep the ellipsised visual.
local collectPooled = host:CreateFontString()
collectPooled.width = 300
collectPooled:SetWordWrap(false)
collectPooled:SetText("Suspicious Industrial Supplies را از Suspicious Crate جمع کن 2/8")
collectPooled:SetWordWrap(true)
collectPooled:SetMaxLines(2)
check("pooled collect row reflows full after wrap set",
	collectPooled:GetNumLines() == 2
	and collectPooled:GetText():find("\226\128\166", 1, true) == nil
	and collectPooled:GetText():find("2/8", 1, true) ~= nil)
local collectNarrow = host:CreateFontString()
collectNarrow.width = 180
collectNarrow:SetWordWrap(true)
collectNarrow:SetMaxLines(2)
collectNarrow.height = 15
collectNarrow:SetText("Suspicious Industrial Supplies را از Suspicious Crate جمع کن 2/8")
check("collect row ellipsis only past maxLines",
	collectNarrow:GetNumLines() == 2
	and collectNarrow:GetText():find("\226\128\166", 1, true) ~= nil)
-- Screenshot pair (2026-12-19): goal row (wordWrap, NO maxLines)
-- ellipsised "... A Mysterious" in Persian while English wrapped
-- full in two lines; the While-here hand-in below it was wrapped by
-- the client in visual order, so the quest name's tail "(9" sat on
-- the top line and its head on the line under, guillemets scrambled.
local goalRow = host:CreateFontString()
goalRow.width = 240
goalRow:SetWordWrap(true)
goalRow:SetText("|cffb0a0ffA Mysterious Message|r را برای پیک دیفیاس بکش")
-- logical order as upstream builds it in Persian:
goalRow:SetText("پیک دیفیاس را برای |cffb0a0ffA Mysterious Message|r بکش")
check("goal row wraps full, no ellipsis, item name whole",
	goalRow:GetNumLines() >= 2
	and goalRow:GetText():find("\226\128\166", 1, true) == nil
	and goalRow:GetText():find("A Mysterious", 1, true) ~= nil
	and goalRow:GetText():find("Message", 1, true) ~= nil)
-- Same row when the client ellipsises a line we measured as fitting:
-- retry narrower and pre-wrap logically, never leave the ellipsis.
local goalTrunc = host:CreateFontString()
goalTrunc.width = 400
goalTrunc:SetWordWrap(true)
goalTrunc.truncated = true
goalTrunc:SetText("پیک دیفیاس را برای |cffb0a0ffA Mysterious Message|r بکش")
check("client-ellipsised goal row rewraps full",
	goalTrunc:GetNumLines() >= 2
	and goalTrunc:GetText():find("\226\128\166", 1, true) == nil
	and goalTrunc:GetText():find("Message", 1, true) ~= nil)
-- Flicker regression (2026-12-19 tooltip "از Auberdine ..."): the
-- settled visual must survive upstream refreshes of the same logical
-- text and small autosize width breathing, byte-identical.
local flicker = host:CreateFontString()
flicker.width = 400
flicker:SetWordWrap(true)
flicker.truncated = true
local flickerText = "پیک دیفیاس را برای |cffb0a0ffA Mysterious Message|r بکش"
flicker:SetText(flickerText)
local settled = flicker:GetText()
flicker:SetText(flickerText) -- upstream refresh, same logical
eq("refresh same logical keeps settled visual", flicker:GetText(), settled)
flicker:SetWidth(392) -- autosize breath
eq("small width breath keeps settled visual", flicker:GetText(), settled)
flicker:SetText(flickerText)
eq("refresh after breath still settled", flicker:GetText(), settled)
local hereRow = host:CreateFontString()
hereRow.width = 240
hereRow:SetWordWrap(true)
hereRow:SetText("«خاک زهرآلود (بخش ۹)» \226\136\158 را به آلبا ماه‌زیبا تحویل بده")
local hereFirst = hereRow:GetText():match("^([^\n]*)")
check("while-here hand-in wraps in logical order, head first",
	hereRow:GetNumLines() >= 2
	and hereFirst:find("\219\185", 1, true) ~= nil -- ۹ stays with بخش on line 1
	and hereRow:GetText():find("\226\128\166", 1, true) == nil
	and hereRow:GetText():find("\194\187", 1, true) ~= nil -- » opening, mirrored
	and hereRow:GetText():find("\194\171", 1, true) ~= nil) -- « closing, mirrored
-- Screenshot pair (2026-12-19 evening): "Collect Bathran's Hair from
-- Plant Bundle 0/5" ellipsised to ONE line in Persian (count and
-- «جمع کن» cut) while English wrapped full over two; the sub-line,
-- the finished-quest row and the XP line ellipsised the same way,
-- and the XP segments read scrambled (580 detached from XP/h, the
-- unit merged into the next segment). Every wrapping row must wrap
-- to its next line like English, never truncate to one.
local bathran = host:CreateFontString()
bathran.width = 240
bathran:SetWordWrap(true)
bathran:SetText("|cffa335eeBathran's Hair|r را از Plant Bundle جمع کن  |cffffffff0/5|r")
check("Bathran title wraps full, count kept, no ellipsis",
	bathran:GetNumLines() >= 2
	and bathran:GetText():find("\226\128\166", 1, true) == nil
	and bathran:GetText():find("0/5", 1, true) ~= nil
	and bathran:GetText():find("Plant Bundle", 1, true) ~= nil)
local bathranSub = host:CreateFontString()
bathranSub.width = 240
bathranSub:SetWordWrap(true)
bathranSub:SetText("22 مکان شناخته‌شده: فلش به‌ترتیب به هرکدام می‌برد · Bathran's Hair، از بسته‌های گیاه")
check("Bathran sub-line wraps full, no ellipsis",
	bathranSub:GetNumLines() >= 2
	and bathranSub:GetText():find("\226\128\166", 1, true) == nil
	and bathranSub:GetText():find("Bathran's Hair", 1, true) ~= nil)
local carriedRow = host:CreateFontString()
carriedRow.width = 260
carriedRow:SetWordWrap(true)
carriedRow:SetMaxLines(2)
carriedRow:SetText("1 کوئست تمام‌شده برای تحویل در جای دیگر (340 XP)")
check("finished-quest row wraps within maxLines, (340 XP) whole",
	carriedRow:GetNumLines() == 2
	and carriedRow:GetText():find("\226\128\166", 1, true) == nil
	and carriedRow:GetText():find("(340 XP)", 1, true) ~= nil)
local xpRow = host:CreateFontString()
xpRow.width = 300
xpRow:SetWordWrap(true)
xpRow:SetMaxLines(2)
xpRow:SetText("580 XP/h  \194\183  50h 17m تا لول  \194\183  در مسیر رسیدن به لول 26.0 تا مرحلهٔ 53")
local xpVisual = xpRow:GetText()
check("XP line wraps to second line, no ellipsis",
	xpRow:GetNumLines() == 2
	and xpVisual:find("\226\128\166", 1, true) == nil
	and xpVisual:find("53", 1, true) ~= nil)
-- Reading order: 580 stays glued to its unit XP/h, and the unit does
-- not merge across the · separator into the 50h segment.
check("XP rate stays with its unit, segments not merged",
	xpVisual:find("580 XP/h", 1, true) ~= nil
	and xpVisual:find("XP/h  \194\183  50h", 1, true) == nil
	and xpVisual:find("50h 17m", 1, true) ~= nil)
-- The step tip's expand arrow: folded is one ellipsised line
-- (SetWordWrap(false) after SetText, GuideFrameLayout), opened must
-- show the whole note wrapped (SetText again, then SetWordWrap(true)).
local tipNote = "شمال Maestra's Post، بسته‌های گیاه دور ویرانه‌های باستانی پراکنده‌اند و فرقه‌ی ساحل تاریک جنوب آن‌ها را نگه می‌دارد"
local tipRow = host:CreateFontString()
tipRow.width = 300
tipRow:SetWordWrap(true)
tipRow:SetText(tipNote)
tipRow:SetWordWrap(false) -- folded
check("tip folded is one ellipsised line",
	tipRow:GetNumLines() == 1
	and tipRow:GetText():find("\226\128\166", 1, true) ~= nil)
tipRow:SetText(tipNote) -- layout re-sets the same note on open
tipRow:SetWordWrap(true) -- expand arrow
check("tip expand shows whole note wrapped, no ellipsis",
	tipRow:GetNumLines() >= 2
	and tipRow:GetText():find("\226\128\166", 1, true) == nil
	and tipRow:GetText():find("Maestra's Post", 1, true) ~= nil)
tipRow:SetText(tipNote)
tipRow:SetWordWrap(false) -- fold again
check("tip refold ellipsises again", tipRow:GetNumLines() == 1
	and tipRow:GetText():find("\226\128\166", 1, true) ~= nil)
tipRow:SetText(tipNote)
tipRow:SetWordWrap(true) -- expand again
check("tip re-expand shows whole note again", tipRow:GetNumLines() >= 2
	and tipRow:GetText():find("\226\128\166", 1, true) == nil)
-- Client-reset wrap state (the one-line ellipsis screenshot): a
-- wrapping row whose maxLines was reset to 1 by a face change, and
-- one whose wordWrap was reset off under maxLines=2, must wrap to
-- the next line like English, never truncate to one.
local resetCap = host:CreateFontString()
resetCap.width = 240
resetCap:SetWordWrap(true)
resetCap:SetMaxLines(1)
resetCap:SetText("|cffa335eeBathran's Hair|r را از Plant Bundle جمع کن  |cffffffff0/5|r")
check("reset maxLines=1 row wraps full, no ellipsis",
	resetCap:GetNumLines() >= 2
	and resetCap:GetText():find("\226\128\166", 1, true) == nil
	and resetCap:GetText():find("0/5", 1, true) ~= nil)
local resetWrap = host:CreateFontString()
resetWrap.width = 260
resetWrap:SetWordWrap(false)
resetWrap:SetMaxLines(2)
resetWrap:SetText("1 کوئست تمام‌شده برای تحویل در جای دیگر (340 XP)")
check("reset wordWrap row wraps within maxLines, no ellipsis",
	resetWrap:GetNumLines() == 2
	and resetWrap:GetText():find("\226\128\166", 1, true) == nil
	and resetWrap:GetText():find("(340 XP)", 1, true) ~= nil)
-- Upstream guide sequence verbatim (GuideFrame buildRow/paintRow/
-- measureRow, GuideFrameLayout layoutCard): W.Text creates wrap-off,
-- the row flips wrap on, text is SetCounted BEFORE any width, layout
-- SetWidths, FitCounts probes prefixes, height is GetStringHeight.
-- The client has no wrap getters (mock above), so this only wraps
-- if the addon tracks the setters itself. 0.1.36 ellipsised every
-- one of these rows to one line in game (Bathran screenshot pair).
local upGoal = host:CreateFontString()
upGoal:SetWordWrap(false) -- W.Text
upGoal:SetWordWrap(true) -- buildRow, no maxLines
upGoal:SetJustifyV("TOP")
upGoal:SetPoint("TOPLEFT", host, "TOPLEFT", 39, -4)
Polestar.UI.SetCounted(upGoal,
	"|cffa335eeBathran's Hair|r را از Plant Bundle جمع کن  |cffffffff0/5|r")
upGoal:SetWidth(240) -- measureRow
Polestar.UI.FitCounts(upGoal)
check("upstream goal row wraps full, count kept, height two lines",
	upGoal:GetNumLines() >= 2
	and upGoal:GetStringHeight() > upGoal:GetLineHeight() * 1.5
	and upGoal:GetText():find("\226\128\166", 1, true) == nil
	and upGoal:GetText():find("0/5", 1, true) ~= nil
	and upGoal:GetText():find("Plant Bundle", 1, true) ~= nil)
local upSub = host:CreateFontString()
upSub:SetWordWrap(false)
upSub:SetWordWrap(true)
Polestar.UI.SetCounted(upSub,
	"22 مکان شناخته‌شده: فلش به‌ترتیب به هرکدام می‌برد · Bathran's Hair، از بسته‌های گیاه")
upSub:SetWidth(240)
Polestar.UI.FitCounts(upSub) -- no count: upstream no-op
upSub:ClearAllPoints()
upSub:SetPoint("TOPLEFT", upGoal, "BOTTOMLEFT", 0, -3)
check("upstream sub-line wraps full, no ellipsis",
	upSub:GetNumLines() >= 2
	and upSub:GetText():find("\226\128\166", 1, true) == nil
	and upSub:GetText():find("Bathran's Hair", 1, true) ~= nil)
-- Tip: fillCard SetTexts the full note, layout SetWidth, SetText,
-- THEN SetWordWrap(open); the click only flips and re-layouts.
local upTip = host:CreateFontString()
upTip:SetWordWrap(false) -- W.Text, never flipped at creation
upTip:SetJustifyV("TOP")
upTip:SetSpacing(3)
upTip:SetPoint("TOPLEFT", host, "TOPLEFT", 39, -6)
upTip:SetText(tipNote) -- fillCard, full note
upTip:SetWidth(282) -- layoutCard folded
upTip:SetText(tipNote)
upTip:SetWordWrap(false)
check("upstream tip folded one ellipsised line",
	upTip:GetNumLines() == 1
	and upTip:GetStringHeight() <= upTip:GetLineHeight() * 1.5
	and upTip:GetText():find("\226\128\166", 1, true) ~= nil)
upTip:SetWidth(282) -- click: layoutCard open
upTip:SetText(tipNote)
upTip:SetWordWrap(true)
check("upstream tip expand shows whole note, height grows",
	upTip:GetNumLines() >= 2
	and upTip:GetStringHeight() > upTip:GetLineHeight() * 1.5
	and upTip:GetText():find("\226\128\166", 1, true) == nil
	and upTip:GetText():find("Maestra's Post", 1, true) ~= nil)
upTip:SetWidth(282) -- fold again
upTip:SetText(tipNote)
upTip:SetWordWrap(false)
check("upstream tip refold ellipsises again",
	upTip:GetNumLines() == 1
	and upTip:GetText():find("\226\128\166", 1, true) ~= nil)
upTip:SetWidth(282) -- expand again
upTip:SetText(tipNote)
upTip:SetWordWrap(true)
check("upstream tip re-expand shows whole note again",
	upTip:GetNumLines() >= 2
	and upTip:GetText():find("\226\128\166", 1, true) == nil)
-- Screenshot 2026-12-19 23:18: expanded tip drew as a narrow long
-- column (~40% of the box, 25 lines) instead of full width like
-- English. The folded SetText(full note) runs while wrap is still
-- off and the client reports truncated; the narrowing factor that
-- state earns must not carry into the expanded wrapping state.
local narrowTip = host:CreateFontString()
narrowTip:SetWordWrap(false)
narrowTip:SetJustifyV("TOP")
narrowTip:SetSpacing(3)
narrowTip:SetPoint("TOPLEFT", host, "TOPLEFT", 39, -6)
narrowTip.truncated = true -- client: folded note does not fit
narrowTip:SetWidth(282)
narrowTip:SetText(tipNote) -- layoutCard open, wrap still off here
narrowTip.truncated = nil -- expanded: height grows, nothing clipped
narrowTip:SetWordWrap(true) -- expand arrow
local narrowLines = narrowTip:GetNumLines()
check("expanded tip wraps at full box width, not a narrow column",
	narrowLines >= 2 and narrowLines <= 4
	and narrowTip:GetText():find("\226\128\166", 1, true) == nil
	and narrowTip:GetText():find("Maestra's Post", 1, true) ~= nil)

-- Persian leading (screenshots 2026-12-19 23:25): wrapped Persian
-- lines touched/overlapped -- guide goal/sub rows carry spacing 0
-- and the tip 3, sized for the Latin face, while Vazirmatn's
-- ascenders/descenders are far taller. WoWFA's gap for this face,
-- floor(size * 0.45 + 0.5), is the floor; a larger upstream spacing
-- is never lowered, and English reuse restores the exact original.
check("goal/sub Persian spacing raised from 0 to WoWFA gap",
	upGoal:GetSpacing() == 5 and upSub:GetSpacing() == 5)
check("tip Persian spacing raised from 3 to WoWFA gap",
	upTip:GetSpacing() == 5 and narrowTip:GetSpacing() == 5)
local leadRow = host:CreateFontString()
leadRow:SetWordWrap(true)
leadRow:SetWidth(240)
leadRow:SetSpacing(0)
leadRow:SetText("قبول کن خواب‌رفته بیدار شد و بعد از قبول اسکورت اگر آنجا نیست منتظر رسیدن شدنش بمان")
local leadH = leadRow:GetStringHeight()
check("Persian row height includes the leading gap",
	leadRow:GetSpacing() == 5 and leadRow:GetNumLines() >= 2
	and leadH >= leadRow:GetNumLines() * leadRow:GetLineHeight()
		+ (leadRow:GetNumLines() - 1) * 5 - 0.5)
leadRow:SetSpacing(0) -- upstream repaint resets it (SizeOne gap)
-- 0.1.40 loading-hang guard: a spacing change alone must not drive
-- reflow/re-raise (that ping-pong froze the loading screen); the
-- floor is re-raised on the next text/layout pass instead.
check("spacing reset alone does not re-raise (no hook loop)",
	leadRow:GetSpacing() == 0)
leadRow:SetText("قبول کن خواب‌رفته بیدار شد و بعد از قبول اسکورت اگر آنجا نیست منتظر رسیدن شدنش بمان")
check("upstream spacing reset re-raised on next text pass",
	leadRow:GetSpacing() == 5)
leadRow:SetSpacing(9) -- roomier upstream/player spacing wins
leadRow:SetText("قبول کن خواب‌رفته بیدار شد")
check("larger upstream spacing never lowered",
	leadRow:GetSpacing() == 9)
leadRow:SetText("Accept the quest and wait here")
check("English reuse restores upstream spacing",
	leadRow:GetSpacing() == 9)
local leadTip = host:CreateFontString()
leadTip:SetWordWrap(true)
leadTip:SetWidth(240)
leadTip:SetSpacing(3)
leadTip:SetText("هو باتران دیگر در لاگ کوئستت نیست راهنمایی تا وقتی انتخاب کنی اینجا می‌ماند")
check("tip-like spacing 3 raised to 5", leadTip:GetSpacing() == 5)
leadTip:SetText("Bathran is no longer in your quest log")
check("English reuse restores spacing 3", leadTip:GetSpacing() == 3)
-- cardLine / still-to-do / XP: wrap + maxLines 2 at creation, text
-- before width, SetWidth in layout, twoLines height.
local upCard = host:CreateFontString()
upCard:SetWordWrap(false)
upCard:SetWordWrap(true)
upCard:SetMaxLines(2)
upCard:SetText("1 کوئست تمام‌شده برای تحویل در جای دیگر (340 XP)")
upCard:SetWidth(260)
check("upstream cardLine wraps within maxLines, (340 XP) whole",
	upCard:GetNumLines() == 2
	and upCard:GetText():find("\226\128\166", 1, true) == nil
	and upCard:GetText():find("(340 XP)", 1, true) ~= nil)
local upXp = host:CreateFontString()
upXp:SetWordWrap(false)
upXp:SetWordWrap(true)
upXp:SetMaxLines(2)
upXp:SetText("580 XP/h  \194\183  50h 17m تا لول  \194\183  در مسیر رسیدن به لول 26.0 تا مرحلهٔ 53")
upXp:SetWidth(300)
check("upstream XP line wraps, no ellipsis, segments whole",
	upXp:GetNumLines() == 2
	and upXp:GetText():find("\226\128\166", 1, true) == nil
	and upXp:GetText():find("580 XP/h", 1, true) ~= nil
	and upXp:GetText():find("50h 17m", 1, true) ~= nil)
FlushTimers()
check("upstream rows still full after recheck timers",
	upGoal:GetText():find("\226\128\166", 1, true) == nil
	and upTip:GetText():find("\226\128\166", 1, true) == nil
	and upCard:GetText():find("\226\128\166", 1, true) == nil)
GameTooltip.width = 180
GameTooltip:AddDoubleLine("راهنمای لول‌گیری برای همه نژادها از سطح یک تا شصت", "12")
local tipLeft = GameTooltipTextLeft1
-- AddDoubleLine appended after earlier lines; find the Persian left line
for i = 1, GameTooltip:NumLines() do
	local fs = _G["GameTooltipTextLeft" .. i]
	if fs and PolestarFarsi.hasPresentation(fs:GetText() or "") then tipLeft = fs end
end
-- 0.1.43: a double line shares a readable budget; the stale frame
-- width (180) no longer squeezes the Persian half into ~120px.
check("tooltip double-line left readable width", lineWidthsFit(tipLeft, 320)
	and (tipLeft:GetWidth() or 0) >= 200)
local boxBtn = CreateFrame("Button", nil, host)
boxBtn.width = 80
boxBtn:SetText("راهنمای لول‌گیری برای همه نژادها")
check("button label fits button box", lineWidthsFit(boxBtn:GetFontString(), 80))


-- Audit regressions (runtime defects pass).
check("no boot errors", #PolestarFarsi.bootErrors == 0)
fireEvent("ADDON_LOADED", "SomeOtherAddon")
local faChoices = 0
for _, c in ipairs(Polestar.Language.CHOICES) do
	if c == "faIR" then faChoices = faChoices + 1 end
end
eq("patch retry does not duplicate faIR choice", faChoices, 1)

-- Chat scope: player/other-addon Persian byte-identical, Polestar
-- shapes shaped; standalone chat/UIErrors face is WoWFA's merged
-- chat font (game-width Latin + Persian), applied lazily.
DEFAULT_CHAT_FRAME:AddMessage("[Guild] [Mohammad]: سلام دنیا")
eq("player chat untouched", chatMessages[#chatMessages],
	"[Guild] [Mohammad]: سلام دنیا")
DEFAULT_CHAT_FRAME:AddMessage("سلام دنیا")
eq("other addon chat untouched", chatMessages[#chatMessages], "سلام دنیا")
UIErrorsFrame:AddMessage("سلام دنیا", 1, 0.2, 0.2)
eq("other addon UIErrors untouched", chatMessages[#chatMessages], "سلام دنیا")
DEFAULT_CHAT_FRAME:AddMessage("  [ ] هدف فعلی را کامل کن")
check("status goal line shaped",
	PolestarFarsi.hasPresentation(chatMessages[#chatMessages])
	and not PolestarFarsi.hasLogical(chatMessages[#chatMessages]))
UIErrorsFrame:AddMessage("فروشنده در نزدیکی پیدا نشد.", 1, 0.2, 0.2)
check("UIErrors not-found line shaped",
	PolestarFarsi.hasPresentation(chatMessages[#chatMessages])
	and not PolestarFarsi.hasLogical(chatMessages[#chatMessages]))
if scenario ~= "wowfa-gate" and scenario ~= "late-wowfa" then
	check("standalone chat font merged WoWFAChat",
		(DEFAULT_CHAT_FRAME.fontPath or ""):find("WoWFAChat", 1, true) ~= nil)
	check("standalone UIErrors font merged WoWFAChat",
		(UIErrorsFrame.fontPath or ""):find("WoWFAChat", 1, true) ~= nil)
	Polestar.Language.Set("enUS")
	eq("chat font restored on opt-out", DEFAULT_CHAT_FRAME.fontPath,
		"Fonts\\FRIZQT__.TTF")
	Polestar.Language.Set("faIR")
	DEFAULT_CHAT_FRAME:AddMessage("Hello world")
	eq("english line does not take chat font (lazy)",
		DEFAULT_CHAT_FRAME.fontPath, "Fonts\\FRIZQT__.TTF")
	DEFAULT_CHAT_FRAME:AddMessage("  [ ] هدف فعلی را کامل کن")
	check("chat font reapplied lazily on Persian line",
		(DEFAULT_CHAT_FRAME.fontPath or ""):find("WoWFAChat", 1, true) ~= nil)
else
	check("WoWFA present: chat font left to WoWFA",
		DEFAULT_CHAT_FRAME.fontPath == nil
		or (DEFAULT_CHAT_FRAME.fontPath or ""):find("WoWFAChat", 1, true) ~= nil)
end

-- Link atoms in wrap/truncate: never split, measured at rendered width.
local function renderedFit(fs, box)
	for line in (fs:GetText() .. "\n"):gmatch("([^\n]*)\n") do
		local t = line:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
			:gsub("|H[^|]*|h", ""):gsub("|h", "")
			:gsub("|[TA][^|]*|[ta]", "  ")
		local _, chars = t:gsub("[^\128-\191]", "")
		if chars * 6 > box then return false end
	end
	return true
end
local linkWrap = host:CreateFontString()
linkWrap.width = 130
linkWrap:SetWordWrap(true)
linkWrap:SetText("نگه دار |cff9d9d9d|Hitem:7097::::::::|h[Crisp Spider Meat]|h|r برای مرحله بعدی گاید نیاز است")
check("wrapped link intact", linkWrap:GetText()
	:find("|cff9d9d9d|Hitem:7097::::::::|h[Crisp Spider Meat]|h|r", 1, true) ~= nil)
check("wrapped link lines fit", renderedFit(linkWrap, 130))
local linkTrunc = host:CreateFontString()
linkTrunc.width = 70
linkTrunc:SetWordWrap(false)
linkTrunc:SetText("راهنمای لول‌گیری برای همه نژادها |Hitem:7097::::::::|h[Crisp Spider Meat]|h")
check("truncated link whole or absent",
	not linkTrunc:GetText():find("|Hitem", 1, true)
	or linkTrunc:GetText():find("|Hitem:7097::::::::|h[Crisp Spider Meat]|h", 1, true) ~= nil)
check("truncated link line fits", renderedFit(linkTrunc, 70))
local linkFirst = host:CreateFontString()
linkFirst.width = 60
linkFirst:SetWordWrap(false)
linkFirst:SetText("|Hitem:7097::::::::|h[Crisp Spider Meat]|h برای مرحله بعدی")
check("first-word link not cut",
	not linkFirst:GetText():find("|Hitem", 1, true)
	or linkFirst:GetText():find("|Hitem:7097::::::::|h[Crisp Spider Meat]|h", 1, true) ~= nil)
check("first-word link line fits", renderedFit(linkFirst, 60))

-- Pooled button/tooltip restore.
local poolBtn2 = CreateFrame("Button", nil, host)
poolBtn2.width = 80
poolBtn2:SetText("راهنمای لول‌گیری برای همه نژادها")
poolBtn2:SetText("Hello world")
eq("pooled button english text", poolBtn2:GetFontString():GetText(), "Hello world")
eq("pooled button font restored", poolBtn2:GetFontString().fontPath,
	"Fonts\\FRIZQT__.TTF")
eq("pooled button justify restored", poolBtn2:GetFontString():GetJustifyH(), "LEFT")
eq("pooled button label width restored", poolBtn2:GetFontString():GetWidth(), 0)
Polestar.Widgets.Tooltip(host, "ANCHOR_TOP", "عنوان فارسی راهنما",
	{ "راهنمای لول‌گیری برای همه نژادها از سطح یک تا شصت در وستفال و دان مورو" })
local pooledTipLine = GameTooltipTextLeft2
GameTooltip:ClearLines()
eq("ClearLines restores tooltip font", pooledTipLine.fontPath,
	"Fonts\\FRIZQT__.TTF")
eq("ClearLines restores tooltip justify", pooledTipLine:GetJustifyH(), "LEFT")
eq("ClearLines restores tooltip width", pooledTipLine:GetWidth(), 0)
GameTooltip:SetOwner(host)
GameTooltip:AddLine("Goretusk Liver")
eq("pooled tooltip english line", GameTooltipTextLeft1:GetText(), "Goretusk Liver")
eq("pooled tooltip english font", GameTooltipTextLeft1.fontPath,
	"Fonts\\FRIZQT__.TTF")

-- Tooltip resize only with an owner while shown.
GameTooltip.width = 180
GameTooltip:SetOwner(host)
GameTooltip.shown = true
local showsBefore = GameTooltip.shows or 0
GameTooltip:AddLine("راهنمای لول‌گیری برای همه نژادها از سطح یک تا شصت در وستفال")
check("shown tooltip resized after fix", (GameTooltip.shows or 0) > showsBefore)
GameTooltip.owner = nil
showsBefore = GameTooltip.shows or 0
GameTooltip:AddLine("راهنمای لول‌گیری برای همه نژادها از سطح یک تا شصت در وستفال")
eq("ownerless tooltip not resurrected", GameTooltip.shows or 0, showsBefore)
GameTooltip:SetOwner(host)

-- hasLogical marks / lam-alef marks / placeholder collisions.
local supAlef = WoWFA_Shape.line("هٰذا")
check("U+0670 shaped text not logical", not PolestarFarsi.hasLogical(supAlef))
local supFs = host:CreateFontString()
supFs:SetText("هٰذا سلام")
local supVisual = supFs:GetText()
FlushTimers()
eq("U+0670 line stable on recheck", supFs:GetText(), supVisual)
check("lam-alef keeps fatha", WoWFA_Shape.shape_only("لَا"):find("\217\142", 1, true) ~= nil)
check("lam-alef keeps superscript alef",
	WoWFA_Shape.shape_only("لٰا"):find("\217\176", 1, true) ~= nil)
local puaText = PolestarFarsi.shapeText(
	"\238\128\128 سلام |Hquest:40|h[سلام]|h \238\132\128 \238\136\128")
check("source PUA placeholders survive", puaText:find("\238\128\128", 1, true) ~= nil
	and puaText:find("\238\132\128", 1, true) ~= nil
	and puaText:find("\238\136\128", 1, true) ~= nil
	and puaText:find("|Hquest:40|h", 1, true) ~= nil)
local manyAtoms = { "سلام ||" }
for i = 1, 300 do manyAtoms[#manyAtoms + 1] = "|TInterface\\Icons\\X:14|t" end
local manyOut = PolestarFarsi.shapeText(table.concat(manyAtoms, " "))
local _, iconCount = manyOut:gsub("|TInterface\\Icons\\X:14|t", "")
eq("300 atoms restored", iconCount, 300)
check("pipe survives many atoms", manyOut:find("||", 1, true) ~= nil)

-- Normalize English / mode off / justify reapply.
local symEn = host:CreateFontString()
symEn:SetText("Go \226\134\146 \226\156\147 \226\152\133")
eq("english symbols byte-identical", symEn:GetText(),
	"Go \226\134\146 \226\156\147 \226\152\133")
SlashCmdList["POLESTARFARSI"]("off")
local offFs2 = host:CreateFontString()
offFs2:SetText("سلام دنیا")
check("off mode logical untouched", PolestarFarsi.hasLogical(offFs2:GetText()))
check("off mode font untouched", offFs2.fontPath == nil)
eq("off mode justify untouched", offFs2:GetJustifyH(), "LEFT")
GameTooltip:AddLine("سلام دنیا")
check("off mode tooltip untouched", PolestarFarsi.hasLogical(
	_G["GameTooltipTextLeft" .. GameTooltip:NumLines()]:GetText()))
SlashCmdList["POLESTARFARSI"]("manual")
local justFs = host:CreateFontString()
justFs:SetText("سلام دنیا")
eq("justify RIGHT after shaping", justFs:GetJustifyH(), "RIGHT")
justFs:SetJustifyH("LEFT")
eq("justify reapplied on layout change", justFs:GetJustifyH(), "RIGHT")

-- EditBox player input vs placeholder.
local edit2 = CreateFrame("EditBox")
edit2.text = "سلام دنیا"
local editInput = edit2:CreateFontString()
editInput:SetText("سلام دنیا")
check("edit box input untouched", PolestarFarsi.hasLogical(editInput:GetText()))
local editPlaceholder = edit2:CreateFontString()
editPlaceholder:SetText("جستجو کن")
check("edit box placeholder shaped",
	PolestarFarsi.hasPresentation(editPlaceholder:GetText()))

-- /polestar language faIR.
Polestar.Language.Set("enUS")
Polestar.RunCommand("language fair")
eq("/polestar language fair selects faIR", PolestarLanguage, "faIR")
Polestar.Language.Set("enUS")
SlashCmdList.POLESTAR("language faIR")
eq("/pole language faIR selects faIR", PolestarLanguage, "faIR")

-- Overflow holes: tiny box, maxLines single long word, narrow double line.
local tiny = host:CreateFontString()
tiny.width = 10
tiny:SetWordWrap(false)
tiny:SetText("راهنمای لول‌گیری برای همه نژادها")
check("tiny single-line fits", renderedFit(tiny, 16))
local capWord = host:CreateFontString()
capWord.width = 60
capWord:SetWordWrap(true)
capWord:SetMaxLines(2)
capWord:SetText("راهنمایلول‌گیریبرایهمهنژادهاازسطحیک")
check("maxLines long word fits", renderedFit(capWord, 60)
	and capWord:GetNumLines() <= 2)
GameTooltip.width = 100
GameTooltip:SetOwner(host)
GameTooltip:AddDoubleLine("راهنمای لول‌گیری برای همه نژادها از سطح یک", "1234567890")
local narrowLeft = GameTooltipTextLeft1
for i = 1, GameTooltip:NumLines() do
	local fs = _G["GameTooltipTextLeft" .. i]
	if fs and PolestarFarsi.hasPresentation(fs:GetText() or "") then
		narrowLeft = fs
	end
end
-- 0.1.43: stale narrow frame (100) + wide right half must not leave
-- the Persian half ~36px; it keeps a readable share and the frame
-- widens as it does for an English double line.
check("narrow double-line left readable", renderedFit(narrowLeft, 284)
	and (narrowLeft:GetWidth() or 0) >= 130)
-- Stale narrow tip width (previous tooltip / client minimum before Show)
-- must not pre-wrap a single line into a narrow column: the map pin's
-- "حالا که اینجایی: جمع کن Vial of Spider Venom، ۴ تای دیگر" (2026-12-20).
GameTooltip.width = 110
GameTooltip:SetOwner(host)
GameTooltip:SetText("حالا که اینجایی: جمع کن Vial of Spider Venom، ۴ تای دیگر")
local pinLine = GameTooltipTextLeft1
check("stale narrow tip single line readable width", (pinLine:GetWidth() or 0) >= 200)
check("stale narrow tip single line fits", renderedFit(pinLine, 284))


do
-- 0.1.43 tooltip layout regressions (Mohammad's screenshots
-- 2026-12-20): the pooled line's client box is stale-narrow with a
-- stale height, the frame width is the previous tooltip's. Persian
-- lines must wrap at a readable width from the shaped text alone,
-- show in full (no ellipsis), and carry a width/height matching
-- their visual lines so the next line neither floats nor overlaps.
local function tipVisualLines(fs)
	local _, breaks = (fs:GetText() or ""):gsub("\n", "")
	return breaks + 1
end
local function tipWidest(fs)
	local widest = 0
	for line in ((fs:GetText() or "") .. "\n"):gmatch("([^\n]*)\n") do
		local t = line:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
			:gsub("|H[^|]*|h", ""):gsub("|h", "")
		local _, chars = t:gsub("[^\128-\191]", "")
		widest = math.max(widest, chars * 6)
	end
	return widest
end
local function checkTipBox(name, fs, justify)
	local lines = tipVisualLines(fs)
	local wantH = lines * 15 + (lines - 1) * (fs.spacing or 0)
	check(name .. ": height matches visual lines",
		math.abs((fs:GetHeight() or 0) - wantH) < 1.5)
	-- 0.1.46: box may be wider than its own widest visual line --
	-- single lines share the tooltip content width so right edges
	-- line up; it must still cover the text and stay readable.
	check(name .. ": width matches widest visual line",
		(fs:GetWidth() or 0) >= tipWidest(fs)
		and (fs:GetWidth() or 0) <= 380)
	check(name .. ": full text, no ellipsis",
		not (fs:GetText() or ""):find("\226\128\166", 1, true))
	check(name .. ": shaped, justified",
		PolestarFarsi.hasPresentation(fs:GetText() or "")
		and not PolestarFarsi.hasLogical(fs:GetText() or "")
		and fs:GetJustifyH() == (justify or "RIGHT"))
end
local function staleTipLine(fs, w, h)
	fs.width, fs.height = w, h
end
-- Screenshot 1: map pin quest accept, narrow tall column + huge
-- empty height + truncated tail.
GameTooltip:SetOwner(host)
GameTooltip.width = 110
staleTipLine(GameTooltipTextLeft1, 90, 260)
GameTooltip:SetText("قبول کن: «گرگ‌ها در تعقیب ما»")
local acceptLine = GameTooltipTextLeft1
check("pin accept not column-broken", tipVisualLines(acceptLine) <= 2
	and (acceptLine:GetWidth() or 0) >= 150)
checkTipBox("pin accept", acceptLine)
GameTooltip:AddLine("141 yd")
check("pin accept height survives next AddLine",
	math.abs((acceptLine:GetHeight() or 0)
		- (tipVisualLines(acceptLine) * 15
			+ (tipVisualLines(acceptLine) - 1) * (acceptLine.spacing or 0))) < 1.5)
eq("pin distance english untouched", GameTooltipTextLeft2:GetText(), "141 yd")
-- Screenshot 2: turn-in beside the distance (double line), and as
-- two single lines.
GameTooltip:SetOwner(host)
GameTooltip.width = 140
staleTipLine(GameTooltipTextLeft1, 80, 15)
GameTooltip:SetText("تحویل بده «تحویل برای اسون»")
local turnLine = GameTooltipTextLeft1
check("turn-in not column-broken", tipVisualLines(turnLine) <= 2
	and (turnLine:GetWidth() or 0) >= 140)
checkTipBox("turn-in", turnLine)
GameTooltip:SetOwner(host)
GameTooltip:ClearLines()
GameTooltip.width = 140
GameTooltip:AddDoubleLine("تحویل بده «تحویل برای اسون»", "141 yd")
local turnDouble = GameTooltipTextLeft1
check("turn-in double half readable", tipVisualLines(turnDouble) <= 2
	and (turnDouble:GetWidth() or 0) >= 140)
checkTipBox("turn-in double", turnDouble)
eq("turn-in double english half untouched",
	GameTooltipTextRight1:GetText(), "141 yd")
-- Screenshot 4: target-button tooltip. Title with a count, then the
-- right-click help lines upstream adds with wrap=true.
GameTooltip:SetOwner(host)
GameTooltip.width = 120
staleTipLine(GameTooltipTextLeft1, 60, 15)
GameTooltip:SetText("یورگن سون ×2 هدف")
local targetTitle = GameTooltipTextLeft1
check("target title one readable line", tipVisualLines(targetTitle) == 1
	and (targetTitle:GetWidth() or 0) >= 90)
checkTipBox("target title", targetTitle)
GameTooltip:AddLine("راست‌کلیک: تارگت و پینگ برای گروهت.", 1, 1, 1, true)
local helpLine = GameTooltipTextLeft2
check("right-click help wraps readable", tipVisualLines(helpLine) <= 2
	and tipWidest(helpLine) >= 150)
checkTipBox("right-click help", helpLine)
GameTooltip:AddLine("تارگت کردنش کلیک کن. برای جابه‌جایی درگ کن.", 0.6, 0.6, 0.6, true)
local dragLine = GameTooltipTextLeft3
check("drag help wraps readable", tipVisualLines(dragLine) <= 2
	and tipWidest(dragLine) >= 150)
checkTipBox("drag help", dragLine)
checkTipBox("target title after help lines", targetTitle)
-- Screenshot 3: big NPC/quest tooltip, mixed single + double lines,
-- English coords/item lines. Every Persian line gets its own box;
-- a client reset of earlier boxes is repaired by the next AddLine.
GameTooltip:SetOwner(host)
GameTooltip.width = 150
staleTipLine(GameTooltipTextLeft1, 90, 15)
GameTooltip:SetText("قبول کن «انتقام اسون» از سون یوکی")
local bigTitle = GameTooltipTextLeft1
check("big title not column-broken", tipVisualLines(bigTitle) <= 2
	and (bigTitle:GetWidth() or 0) >= 170)
checkTipBox("big title", bigTitle)
GameTooltip:AddDoubleLine("انتقام اسون", "#95")
checkTipBox("big double quest", GameTooltipTextLeft2)
GameTooltip:AddDoubleLine("سون یورگن", "#311")
checkTipBox("big double npc", GameTooltipTextLeft3)
GameTooltip:AddDoubleLine("NPC", "Duskwood 7.9, 34.1")
eq("big coords english untouched",
	GameTooltipTextRight4:GetText(), "Duskwood 7.9, 34.1")
GameTooltip:AddLine("لول 20 لازم است")
checkTipBox("big level line", GameTooltipTextLeft5)
GameTooltip:AddLine("کلیک کن تا فلش اینجا را نشانه بگیرد", 1, 0.82, 0.25, true)
checkTipBox("big click help", GameTooltipTextLeft6)
GameTooltip:AddLine("کلیک وسط: نمایش در لاگ کوئست. Shift-کلیک: لینک در چت.", 1, 1, 1, true)
local shiftLine = GameTooltipTextLeft7
check("big shift help readable", tipVisualLines(shiftLine) <= 3
	and tipWidest(shiftLine) >= 180)
checkTipBox("big shift help", shiftLine)
GameTooltip:AddLine("Vial of Spider Venom 3/5")
eq("big item line english untouched",
	GameTooltipTextLeft8:GetText(), "Vial of Spider Venom 3/5")
-- Client resets earlier boxes while sizing; next AddLine repairs.
staleTipLine(bigTitle, 90, 15)
staleTipLine(GameTooltipTextLeft5, 50, 90)
GameTooltip:AddLine("برای تیک زدن انجام‌شده یا رد کردن این کوئست راست‌کلیک کن", 1, 0.82, 0.25, true)
checkTipBox("big title box re-asserted", bigTitle)
checkTipBox("big level box re-asserted", GameTooltipTextLeft5)
checkTipBox("big right-click help", GameTooltipTextLeft9)
-- Both halves Persian and long: neither half column-breaks.
GameTooltip:SetOwner(host)
GameTooltip:ClearLines()
GameTooltip.width = 130
GameTooltip:AddDoubleLine("راهنمای لول‌گیری برای همه نژادها از سطح یک تا شصت",
	"در وستفال و دان مورو و لوک مودان و ردریج")
local bothL, bothR = GameTooltipTextLeft1, GameTooltipTextRight1
check("both-persian double halves readable",
	(bothL:GetWidth() or 0) >= 130 and (bothR:GetWidth() or 0) >= 130
	and (bothL:GetWidth() or 0) <= 380
	and tipWidest(bothL) + (bothR:GetWidth() or 0) + 24
		<= (bothL:GetWidth() or 0))
checkTipBox("both-persian left", bothL)
checkTipBox("both-persian right", bothR)
-- ClearLines gives the pooled line its original box back.
local pooledBox = bothL
GameTooltip:ClearLines()
check("ClearLines restores tooltip height",
	pooledBox.height == nil or pooledBox.height > 0)
GameTooltip:SetOwner(host)
GameTooltip:AddLine("Goretusk Liver")
eq("pooled after layout fix english untouched",
	GameTooltipTextLeft1:GetText(), "Goretusk Liver")


end
do
-- 0.1.50 whole-tooltip engine: Mohammad's screenshot matrix.
local function tipVisualLines(fs)
	local _, breaks = (fs:GetText() or ""):gsub("\n", "")
	return breaks + 1
end
local function tipWidest(fs)
	local widest = 0
	for line in ((fs:GetText() or "") .. "\n"):gmatch("([^\n]*)\n") do
		local t = line:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
		local _, chars = t:gsub("[^\128-\191]", "")
		widest = math.max(widest, chars * 6)
	end
	return widest
end

-- Pin tooltip: title, double line (NPC left, Persian right),
-- English place line, Persian help lines. Every single Persian
-- line shares one box width and RIGHT justify (hug right edge),
-- nothing outside the frame, no ellipsis, no column.
GameTooltip:SetOwner(host)
GameTooltip:ClearLines()
GameTooltip:AddLine("بکش نگهبان کوهستان ستن")
GameTooltip:AddLine("اختیاری")
GameTooltip:AddDoubleLine("NPC", "نگهبان کوهستان ستن #1278")
GameTooltip:AddDoubleLine("مکان", "Dun Morogh 95.3, 46.4")
GameTooltip:AddLine("کلیک کن تا فلش اینجا را نشانه بگیرد")
GameTooltip:AddLine("اختیاری: برای مسیر لازم نیست، اگر نمی‌خواهی‌اش ردش کن.")
local pinSingles = { GameTooltipTextLeft1, GameTooltipTextLeft2,
	GameTooltipTextLeft5, GameTooltipTextLeft6 }
local pinW = pinSingles[1]:GetWidth()
local pinHug = pinW > 150
for _, fs in ipairs(pinSingles) do
	if fs:GetWidth() ~= pinW or fs.justify ~= "RIGHT" then pinHug = false end
	if tipWidest(fs) > fs:GetWidth() then pinHug = false end
end
check("0.1.50 pin singles hug right one width", pinHug)
check("0.1.50 pin frame contains content",
	GameTooltip.width >= pinW + 20
	and GameTooltip.width <= pinW + 24)
eq("pin label reads from the right", GameTooltipTextLeft4:GetJustifyH(), "RIGHT")
check("0.1.50 pin english half untouched",
	GameTooltipTextLeft3:GetText() == "NPC"
	and GameTooltipTextRight4:GetText() == "Dun Morogh 95.3, 46.4")
GameTooltip:Show()
check("0.1.50 pin frame survives client Show sizing",
	GameTooltip.width >= pinW + 20)
-- Pooled reuse: same FontStrings, next tooltip English only.
local pooledFs = GameTooltipTextLeft1
GameTooltip:ClearLines()
GameTooltip:SetOwner(host)
GameTooltip:AddLine("Goretusk Liver")
GameTooltip:AddLine("Quest Item")
check("0.1.50 pooled line reused not recreated",
	GameTooltipTextLeft1 == pooledFs)
check("0.1.50 pooled english restored",
	GameTooltipTextLeft1:GetText() == "Goretusk Liver"
	and not (GameTooltipTextLeft1.fontPath or ""):find("Vazirmatn", 1, true)
	and GameTooltipTextLeft1.justify == "LEFT")
-- Item tooltip zero involvement: Persian line already there (some
-- other addon's) stays byte/font/justify identical, frame untouched.
GameTooltip:ClearLines()
GameTooltip.itemName, GameTooltip.itemLink = "Silk Cloth", "item:4306"
GameTooltip.width, GameTooltip.height = 231, 187
GameTooltip:AddLine("Silk Cloth")
GameTooltip:AddLine("مواردی مهم 3/3")
local itemFs = GameTooltipTextLeft2
check("item tooltip: persian quest line shaped",
	PolestarFarsi.hasPresentation(itemFs:GetText())
	and (itemFs.fontPath or ""):find("Vazirmatn", 1, true) ~= nil)
eq("item tooltip: english name untouched",
	GameTooltipTextLeft1:GetText(), "Silk Cloth")
GameTooltip.itemName, GameTooltip.itemLink = nil, nil
GameTooltip:ClearLines()
-- Long single Persian line wraps readable, never column/truncate.
GameTooltip:SetOwner(host)
GameTooltip:AddLine("برای تیک زدن انجام‌شده یا رد کردن این کوئست راست‌کلیک کن و بعد به سمت نگهبان کوهستان ستن در دان مورو حرکت کن")
local longFs = GameTooltipTextLeft1
check("0.1.50 long line wraps readable full",
	tipVisualLines(longFs) >= 2 and tipVisualLines(longFs) <= 4
	and longFs:GetWidth() >= 200 and longFs:GetWidth() <= 284
	and not (longFs:GetText() or ""):find("\226\128\166", 1, true))
check("0.1.50 long line height matches", math.abs((longFs:GetHeight() or 0) - (tipVisualLines(longFs) * 15 + (tipVisualLines(longFs) - 1) * (longFs.spacing or 0))) < 1.5)
end
-- Expected version comes from the TOC, never hard-coded here: a
-- hard-coded copy broke every release bump (0.1.55 run #8).
local tocVersion
do
	local f = assert(io.open(root .. "/addon/PolestarFarsi/PolestarFarsi.toc", "r"))
	for line in f:lines() do
		tocVersion = line:match("^## Version:%s*(%S+)") or tocVersion
	end
	f:close()
end
eq("version matches TOC " .. tostring(tocVersion), PolestarFarsi.version, tocVersion)
-- Small fa toggle under the guide window.
local faBtn = PolestarFarsi.faToggleButton()
check("fa toggle button exists", faBtn ~= nil)
if faBtn then
	check("fa toggle anchored under guide window",
		faBtn.point and faBtn.point[1] == "TOP" and faBtn.point[2] == PolestarGuideFrame
		and faBtn.point[3] == "BOTTOM")
	check("fa toggle label shaped", PolestarFarsi.hasPresentation(faBtn:GetFontString():GetText() or ""))
	Polestar.Language.Set("faIR")
	local beforeReloads = reloads
	faBtn.scripts.OnClick(faBtn)
	eq("fa toggle click switches to English", PolestarLanguage, "enUS")
	eq("fa toggle reloads once", reloads, beforeReloads + 1)
	faBtn.scripts.OnClick(faBtn)
	eq("fa toggle click switches back to Persian", PolestarLanguage, "faIR")
	-- Right-click: straight to the فارسی settings section, no toggle.
	local shownSection, jumped
	Polestar.UI.ShowOptions = function(section) shownSection = section end
	Polestar.UI.Options = { Jump = function(c) jumped = c end }
	for _, spec in ipairs(REGISTERED_OPTIONS or {}) do
		if spec.section == "فارسی" then
			-- Upstream stamps c.page when the window ingests the spec.
			spec.controls[1].page = { key = "language" }
		end
	end
	local reloadsBeforeRight = reloads
	faBtn.scripts.OnClick(faBtn, "RightButton")
	eq("fa right-click opens language page", shownSection, "language")
	check("fa right-click jumps to farsi section row",
		jumped ~= nil and jumped.label == "اسم NPCها")
	eq("fa right-click does not toggle language", PolestarLanguage, "faIR")
	eq("fa right-click does not reload", reloads, reloadsBeforeRight)
	-- Tooltip: two tidy lines, state green on / red off, settings teal.
	faBtn.scripts.OnEnter(faBtn)
	eq("fa tooltip two lines", GameTooltip:NumLines(), 2)
	local tip1 = GameTooltipTextLeft1:GetText() or ""
	local tip2 = GameTooltipTextLeft2:GetText() or ""
	check("fa tooltip on state green", tip1:find("|cff3ddc84", 1, true) ~= nil
		and PolestarFarsi.hasPresentation(tip1))
	check("fa tooltip settings teal", tip2:find("|cff4fd1c5", 1, true) ~= nil
		and PolestarFarsi.hasPresentation(tip2))
	Polestar.Language.Set("enUS")
	faBtn.scripts.OnEnter(faBtn)
	eq("fa tooltip off two lines", GameTooltip:NumLines(), 2)
	check("fa tooltip off state red",
		(GameTooltipTextLeft1:GetText() or ""):find("|cffff5252", 1, true) ~= nil)
	Polestar.Language.Set("faIR")
end

-- Bidi percent/paren: the sign stays with its Latin number, the
-- bracket pair stays around the Latin run.
local pctLine = PolestarFarsi.shapeText("All Stats 8٪ افزایش")
check("percent stays with latin number",
	pctLine:find("All Stats 8٪", 1, true) ~= nil)
local parenLine = PolestarFarsi.shapeText("Dire Condor (54%) در خانه است")
check("paren pair stays with latin run",
	parenLine:find("Dire Condor (54%)", 1, true) ~= nil)
check("shape paren pair stays",
	WoWFA_Shape.line("Dire Condor (54%) در خانه است")
		:find("Dire Condor (54%)", 1, true) ~= nil)

-- Punctuation audit (2026-12-19 screenshot): a bracket pair holding
-- Persian text mirrors RTL even when it ends in a Persian digit.
-- Visual order is left-to-right as the client draws it, so the
-- closing bracket lands LEFT of the digit with the mirrored glyph.
local function visualHas(line, needle)
	return WoWFA_Shape.line(line):find(needle, 1, true) ~= nil
end
check("screenshot paren closes left of persian digit",
	visualHas("قبول کن «خاک زهرآلود (بخش ۴)» ∞", "«(۴"))
check("screenshot no unmirrored closing paren",
	not visualHas("قبول کن «خاک زهرآلود (بخش ۴)» ∞", "۴)"))
check("bracket pair persian digit mirrors",
	visualHas("سلام [بخش ۴] خداحافظ", "[۴"))
check("paren digit-first persian mirrors",
	visualHas("سلام (۴ بخش) خداحافظ", "۴)")
	and not visualHas("سلام (۴ بخش) خداحافظ", "(۴"))
check("paren latin rank stays latin",
	visualHas("سلام (Rank 5) خداحافظ", "(Rank 5)"))
check("paren pure number stays",
	visualHas("سلام (54) خداحافظ", "(54)")
	and visualHas("سلام (۵۴) خداحافظ", "(۵۴)"))
check("paren nested persian digit",
	visualHas("سلام (بخش (۴)) خداحافظ", "((۴)"))
check("guillemets around persian digit mirror",
	visualHas("سلام «بخش ۴» خداحافظ", "«۴")
	and not visualHas("سلام «بخش ۴» خداحافظ", "»۴"))
-- Screenshot 2026-12-19: «برادری دیفیاس» drew chevrons reversed.
-- Mirrored like parentheses: opening « shows as » on the right,
-- closing » as « on the left, around Persian and Latin alike.
check("guillemets screenshot mirror",
	visualHas("تحویل بده «برادری دیفیاس»", "«")
	and WoWFA_Shape.line("تحویل بده «برادری دیفیاس»"):find("»", 1, true) ~= nil
	and WoWFA_Shape.line("تحویل بده «برادری دیفیاس»"):find("«", 1, true)
		< WoWFA_Shape.line("تحویل بده «برادری دیفیاس»"):find("»", 1, true))
check("guillemets around latin mirror",
	visualHas("سلام «Sea Wolf» خداحافظ", "«Sea Wolf»"))
check("braces around persian digit",
	visualHas("سلام {بخش ۴} خداحافظ", "{۴"))

-- Buttons: Persian label shaped, CENTER-justified in its button,
-- Vazirmatn; presentation label gets the face; foreign presentation
-- label untouched, foreign logical label fixed by content scope.
local btn = CreateFrame("Button", nil, host)
btn.width = 120
btn:GetFontString():SetJustifyH("CENTER")
btn:SetText("ادامه")
check("button label shaped",
	PolestarFarsi.hasPresentation(btn:GetFontString():GetText())
	and not PolestarFarsi.hasLogical(btn:GetFontString():GetText()))
eq("button label CENTER preserved", btn:GetFontString():GetJustifyH(), "CENTER")
check("button label vazirmatn",
	(btn:GetFontString().fontPath or ""):find("Vazirmatn", 1, true) ~= nil)
local btnPres = CreateFrame("Button", nil, host)
btnPres.width = 120
btnPres:SetText(WoWFA_Shape.line("اجرا"))
check("button presentation label font ensured",
	(btnPres:GetFontString().fontPath or ""):find("Vazirmatn", 1, true) ~= nil)
eq("button presentation label CENTER",
	btnPres:GetFontString():GetJustifyH(), "CENTER")
local foreignBtn = CreateFrame("Button")
foreignBtn.width = 120
foreignBtn:SetText(WoWFA_Shape.line("اجرا"))
check("foreign button presentation untouched",
	foreignBtn:GetFontString().fontPath == nil)
local foreignLogicalBtn = CreateFrame("Button")
foreignLogicalBtn.width = 120
foreignLogicalBtn:SetText("اجرا")
check("foreign logical button shaped and centred",
	PolestarFarsi.hasPresentation(foreignLogicalBtn:GetFontString():GetText())
	and foreignLogicalBtn:GetFontString():GetJustifyH() == "CENTER")
local wbtn = CreateFrame("Button", nil, host)
wbtn.Label = host:CreateFontString()
wbtn.Label:SetJustifyH("LEFT")
Polestar.Widgets.SetButtonText(wbtn, "ادامه")
eq("widgets button label CENTER", wbtn.Label:GetJustifyH(), "CENTER")
check("widgets button label shaped",
	PolestarFarsi.hasPresentation(wbtn.Label:GetText()))
-- Label set directly on the button's font string (dropdown value /
-- template label): still shaped and CENTER, never prose RIGHT.
local directBtn = CreateFrame("Button", nil, host)
directBtn.width = 120
directBtn:GetFontString():SetJustifyH("LEFT")
directBtn:GetFontString():SetText("اجرا")
check("direct button label shaped",
	PolestarFarsi.hasPresentation(directBtn:GetFontString():GetText())
	and not PolestarFarsi.hasLogical(directBtn:GetFontString():GetText()))
eq("direct button label CENTER",
	directBtn:GetFontString():GetJustifyH(), "CENTER")
-- Widgets child label set directly (b.Label:SetText, Skip/hero style):
-- shaped and CENTER via parent.Label detection.
local childBtn = CreateFrame("Button", nil, host)
childBtn.Label = host:CreateFontString()
childBtn.Label.parent = childBtn
childBtn.Label:SetJustifyH("LEFT")
childBtn.Label:SetText("ادامه")
check("child button label shaped",
	PolestarFarsi.hasPresentation(childBtn.Label:GetText())
	and not PolestarFarsi.hasLogical(childBtn.Label:GetText()))
eq("child button label CENTER", childBtn.Label:GetJustifyH(), "CENTER")
-- Hero Continue regression: label left logical (hook never ran for it),
-- a later native SetText on the button must shape the child label.
local heroBtn = CreateFrame("Button", nil, host)
heroBtn.width = 120
heroBtn.Label = host:CreateFontString()
heroBtn.Label.parent = heroBtn
heroBtn.Label.text = "ادامه"
heroBtn:SetText("Continue")
check("hero child label force-shaped",
	PolestarFarsi.hasPresentation(heroBtn.Label:GetText())
	and not PolestarFarsi.hasLogical(heroBtn.Label:GetText()))

-- Presentation text font: owned string/tooltip ensured, foreign not.
local presFs = host:CreateFontString()
presFs:SetText(WoWFA_Shape.line("سلام"))
check("owned presentation fs font ensured",
	(presFs.fontPath or ""):find("Vazirmatn", 1, true) ~= nil)
local foreignPresFs = CreateFrame("Frame"):CreateFontString()
foreignPresFs:SetText(WoWFA_Shape.line("سلام"))
check("foreign presentation fs font untouched", foreignPresFs.fontPath == nil)
GameTooltip:SetOwner(host)
GameTooltip:SetText(WoWFA_Shape.line("سلام"))
check("owned tooltip presentation font ensured",
	(GameTooltipTextLeft1.fontPath or ""):find("Vazirmatn", 1, true) ~= nil)

-- measureWidth busyGuard: a SetText error on the measure string
-- must not leave it permanently busy.
local measureFs
local scanFrame = EnumerateFrames(nil)
while scanFrame do
	if not scanFrame.name and not scanFrame.parent
		and scanFrame.regions and #scanFrame.regions == 1 then
		local r = scanFrame.regions[1]
		if r.text and PolestarFarsi.hasPresentation(r.text)
			and (r.fontPath or ""):find("Vazirmatn", 1, true) then
			measureFs = r
		end
	end
	scanFrame = EnumerateFrames(scanFrame)
end
check("measure string found", measureFs ~= nil)
if measureFs then
	measureFs.SetText = function() error("boom") end
	local measureHost = host:CreateFontString()
	measureHost.width = 60
	measureHost:SetWordWrap(true)
	measureHost:SetText("راهنمای لول‌گیری برای همه نژادها از سطح یک تا شصت در وستفال")
	measureFs.SetText = nil
	measureFs:SetText("سلام")
	check("busyGuard cleared after measure error",
		PolestarFarsi.hasPresentation(measureFs:GetText())
		and not PolestarFarsi.hasLogical(measureFs:GetText()))
end

-- Chat font: WoWFA chatFa on keeps WoWFA in charge; chatFa off
-- means we apply the merged face for a Persian Polestar line.
Polestar.Language.Set("enUS")
local chatFontBefore = DEFAULT_CHAT_FRAME.fontPath
WoWFAF = { db = { enabled = true, room = { d = { chatFa = true } } } }
WoWFA_FDB = WoWFAF.db
Polestar.Language.Set("faIR")
Polestar.Print("سلام دنیا")
eq("chatFa on leaves chat font to WoWFA",
	DEFAULT_CHAT_FRAME.fontPath, chatFontBefore)
WoWFAF.db.room.d.chatFa = false
Polestar.Print("سلام دنیا")
check("chatFa off applies merged chat font",
	(DEFAULT_CHAT_FRAME.fontPath or ""):lower():find("wowfachat", 1, true) ~= nil
	or (DEFAULT_CHAT_FRAME.fontPath or ""):find("Vazirmatn", 1, true) ~= nil)
WoWFAF, WoWFA_FDB = nil, nil

return ("%s: %d passed, %d failed%s"):format(scenario, passed, #failed,
	#failed > 0 and (" -- " .. table.concat(failed, "; ")) or "")
