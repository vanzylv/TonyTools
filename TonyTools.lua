-- TonyTools: Vickus's bespoke WoW Classic toolkit
-- Hunter module (aspect, low ammo and pet warnings; aspect icon; ammo on the bar): hunters only
-- Todo list, toggled from the minimap button
-- Data bar along the top (guild, bags, gold, quests, professions, durability, todo, hearth) + XP bar
-- (reputation bar at max level)
-- Any class: fishing pole equipped in combat, Well Fed, Well Rested
-- Settings, todo list and frame positions are saved per character (TonyToolsCharDB)
-- Scale setting for smaller screens; the bar also shrinks itself to fit the screen width
-- /tony opens the settings window

local ADDON = ...

local defaults = {
    fishing          = true,   -- warn when a fishing pole is equipped in combat
    wellFed          = true,   -- warn when the Well Fed buff is missing
    wellFedCombatOnly = false, -- only show the Well Fed warning in combat
    wellRested       = true,   -- warn when the sleeping bag's Well Rested buff is missing or under 3 stacks
    napTimer         = true,   -- countdown per stack (and total) while lying on the sleeping bag
    napRemind        = true,   -- remind you before the Well Rested buff runs out
    napRemindMin     = 5,      -- minutes before it runs out
    tracking         = true,   -- warn when you know Find Herbs / Find Minerals and neither is on
    weaponImbue      = true,   -- shamans: warn when the main-hand weapon has no imbue
    weaponImbueCombatOnly = false, -- shamans: only show the imbue warning in combat
    sound            = true,   -- play a sound when a warning appears
    profs            = true,   -- show professions on the data bar
    bar              = true,   -- data bar along the top of the screen
    barGuild         = true,
    barBags          = true,
    barGold          = true,   -- money carried
    barQuests        = true,
    barDurability    = true,
    barTodo          = true,
    barPing          = true,   -- home (local) and world latency
    barHearth        = true,
    scale            = 1,      -- size of the bar, warnings, aspect icon and todo list (0.5 to 1.5)
    barColor         = nil,    -- data bar background { r, g, b, a } from the colour picker; nil = default
    borderColor      = nil,    -- border colour { r, g, b, a } from the colour picker; nil = default
    xpBar            = true,   -- thin XP / reputation bar under the data bar (off hides it completely)
    barBorder        = true,   -- thin border round the data bar and the XP / reputation bar
    repAtMax         = true,   -- at max level the thin bar shows your watched reputation instead
    barPush          = true,   -- move the buffs down so the bar doesn't cover them
    hideBlizzXP      = false,  -- hide Blizzard's own XP bar
    minimap          = true,   -- show the minimap button (todo list)
    minimapAngle     = 200,    -- minimap button position, degrees around the minimap
    locked           = true,
    point            = nil,    -- saved warning position
    profPoint        = nil,    -- saved profession display position
}

-- Hunter settings: only given to hunters
local hunterDefaults = {
    aspect           = true,   -- warn when no aspect is active
    aspectCombatOnly = false,  -- only show the aspect warning in combat
    ammo             = true,   -- warn when ammo is low
    ammoThreshold    = 200,    -- warn at or below this many
    pet              = true,   -- warn when no pet is out (or it's dead)
    petHealth        = true,   -- warn when the pet's health drops below petHealthPct
    petHealthPct     = 33,     -- percent
    petHealthSound   = true,   -- play a sound when the pet drops below petHealthPct
    petHealthSoundId = 1,      -- which sound: index into Hunter.PET_SOUNDS
    petHealthRepeat  = false,  -- play it again every few seconds while the pet stays low
    aspectIcon       = true,   -- show an icon of the current aspect
    aspectIconSize   = 40,     -- aspect icon size in pixels
    cheetahFlash     = true,   -- flash the aspect icon red in combat with Cheetah or Pack
    cheetahWarn      = true,   -- blinking warning text in combat with Cheetah or Pack
    trueshot         = true,   -- warn when you know Trueshot Aura and it isn't on
    trueshotCombatOnly = false, -- only show the Trueshot warning in combat
    barAmmo          = true,   -- ammo count on the data bar (with a ranged weapon)
    aspectPoint      = nil,    -- saved aspect icon position
}

local db -- this character's settings (TonyToolsCharDB)
local playerClassName, playerClass = UnitClass("player")
local isHunter = playerClass == "HUNTER"
local Hunter = isHunter and {} or nil -- the hunter module; filled in further down, nil on other classes
if isHunter then
    for k, v in pairs(hunterDefaults) do defaults[k] = v end
end
local Update -- forward declaration

-- Each warning check runs through Try. If one fails (for example because the game hides some
-- combat information from addons inside raids and dungeons), that check is skipped and the
-- rest still update, so old warnings can't get stuck on screen. Failures are kept for
-- /tony errors (and saved, so they survive a /reload).
local Try
do
    local seen = {} -- one entry per check + message
    local told = false
    Try = function(name, fn, ...)
        local ok, a, b = pcall(fn, ...)
        if ok then return a, b end
        local msg = tostring(a):gsub("^.-TonyTools%.lua:", "line ")
        local key = name .. "|" .. msg
        local e = seen[key]
        if not e then
            local zone = (GetInstanceInfo and select(1, GetInstanceInfo())) or (GetZoneText and GetZoneText()) or "?"
            local instType = GetInstanceInfo and select(2, GetInstanceInfo()) or "?"
            e = { check = name, msg = msg, count = 0, zone = zone, where = instType,
                  combat = UnitAffectingCombat("player") and true or false, at = date("%H:%M:%S") }
            seen[key] = e
            if TonyToolsCharDB then
                TonyToolsCharDB.errorLog = TonyToolsCharDB.errorLog or {}
                local log = TonyToolsCharDB.errorLog
                log[#log + 1] = e
                while #log > 20 do table.remove(log, 1) end
            end
            if not told then
                told = true
                print("|cffabd473TonyTools|r: a warning check failed (" .. name .. "); the others keep working. Type /tony errors for details.")
            end
        end
        e.count = e.count + 1
        return nil
    end
end

------------------------------------------------------------
-- API helpers (work across client API versions)
------------------------------------------------------------
local function SpellName(id)
    if GetSpellInfo then return (GetSpellInfo(id)) end
    if C_Spell and C_Spell.GetSpellInfo then
        local info = C_Spell.GetSpellInfo(id)
        return info and info.name
    end
end

local function BuffName(unit, i)
    if UnitBuff then return (UnitBuff(unit, i)) end
    if C_UnitAuras and C_UnitAuras.GetBuffDataByIndex then
        local a = C_UnitAuras.GetBuffDataByIndex(unit, i)
        return a and a.name
    end
end

local function BuffInfo(unit, i)
    if C_UnitAuras and C_UnitAuras.GetBuffDataByIndex then
        local a = C_UnitAuras.GetBuffDataByIndex(unit, i)
        if a then return a.name, a.icon, a.spellId end
        return nil
    end
    if UnitBuff then
        local name, icon, _, _, _, _, _, _, _, spellId = UnitBuff(unit, i)
        return name, icon, spellId
    end
end

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffabd473TonyTools|r: " .. msg)
end

------------------------------------------------------------
-- Warning display
------------------------------------------------------------
local warn = CreateFrame("Frame", "TonyToolsWarningFrame", UIParent)
warn:SetSize(400, 126)
warn:SetPoint("CENTER", UIParent, "CENTER", 0, 180)
warn:SetMovable(true)
warn:SetClampedToScreen(true)
warn:RegisterForDrag("LeftButton")
warn:SetScript("OnDragStart", warn.StartMoving)
warn:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rp, x, y = self:GetPoint()
    db.point = { p, rp, x, y }
end)

local warnBg = warn:CreateTexture(nil, "BACKGROUND")
warnBg:SetAllPoints()
warnBg:SetColorTexture(0, 0, 0, 0.4)
warnBg:Hide()

local line1 = warn:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
line1:SetPoint("TOP", warn, "TOP", 0, -4)
local line2 = warn:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
line2:SetPoint("TOP", line1, "BOTTOM", 0, -4)
local line3 = warn:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
line3:SetPoint("TOP", line2, "BOTTOM", 0, -2)
local line4 = warn:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
line4:SetPoint("TOP", line3, "BOTTOM", 0, -2)
local line5 = warn:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
line5:SetPoint("TOP", line4, "BOTTOM", 0, -2)

local pulse = 0
warn:SetScript("OnUpdate", function(self, elapsed)
    if db and not db.locked then self:SetAlpha(1); line1:SetAlpha(1) return end
    pulse = pulse + elapsed
    self:SetAlpha(0.65 + 0.35 * math.abs(math.sin(pulse * 3)))
    -- Cheetah/Pack in combat (always the top line): hard blink, on 0.3s, off 0.2s
    if self.danger == true then
        line1:SetAlpha((pulse % 0.5) < 0.3 and 1 or 0.15)
    else
        line1:SetAlpha(1)
    end
end)

------------------------------------------------------------
-- Data bar along the top edge of the screen, with a thin XP bar under it.
-- Field icons are skinned by Masque (group "TonyTools > Data Bar") like Bartender.
------------------------------------------------------------
local Masque = LibStub and LibStub("Masque", true)
local BAR_H, XP_H = 26, 8
local BAR_ICON, BAR_FONT_SIZE = 20, 14 -- icon size and text size on the bar and its drop-down
local BAR_FONT = "Fonts\\ARIALN.TTF"
local RefreshBar -- defined with the bar fields further down

local function Gradient(tex, r1, g1, b1, a1, r2, g2, b2, a2)
    -- vertical gradient (bottom colour, top colour); plain colour on clients without the new API
    local ok = pcall(function()
        tex:SetColorTexture(1, 1, 1, 1)
        tex:SetGradient("VERTICAL", CreateColor(r1, g1, b1, a1), CreateColor(r2, g2, b2, a2))
    end)
    if not ok then tex:SetColorTexture((r1 + r2) / 2, (g1 + g2) / 2, (b1 + b2) / 2, (a1 + a2) / 2) end
end

local bar = CreateFrame("Frame", "TonyToolsDataBar", UIParent)
bar:SetPoint("TOP", UIParent, "TOP", 0, 0)
bar:SetSize(200, BAR_H) -- width grows with the fields (RefreshBar)
bar:SetFrameStrata("MEDIUM")
bar:Hide()

-- Shape: a plain rectangle hanging from the top of the screen, square at both ends, with a
-- thin green underline. The XP strip below runs the full width of the bar.
local ACCENT = { 0.67, 0.83, 0.45, 0.6 }
local PAD = 2 -- extra space at the bar's ends (each field already has its own padding)

-- Background: a gradient from the chosen colour at the top to a darker shade at the bottom.
-- The colour comes from the colour picker in the settings window (db.barColor).
local BAR_COLOUR_DEFAULT = { 0.12, 0.12, 0.14, 0.92 }
local barBg = bar:CreateTexture(nil, "BACKGROUND")
barBg:SetAllPoints()
local function ApplyBarColour()
    local c = (db and db.barColor) or BAR_COLOUR_DEFAULT
    local r, g, b, a = c[1] or 0, c[2] or 0, c[3] or 0, c[4] or 1
    -- the default fades almost to black; a picked colour keeps more of itself at the bottom
    local k = (db and db.barColor) and 0.6 or 0.27
    Gradient(barBg, r * k, g * k, b * k, a, r, g, b, a)
end
ApplyBarColour()
do

    local barTopShine = bar:CreateTexture(nil, "BORDER")
    barTopShine:SetPoint("TOPLEFT"); barTopShine:SetPoint("TOPRIGHT"); barTopShine:SetHeight(1)
    barTopShine:SetColorTexture(1, 1, 1, 0.06)

    local barLine = bar:CreateTexture(nil, "BORDER")
    barLine:SetPoint("BOTTOMLEFT"); barLine:SetPoint("BOTTOMRIGHT"); barLine:SetHeight(1)
    barLine:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], ACCENT[4])
end

-- right-click empty space on the bar for settings (TogglePanel is set up later)
bar:EnableMouse(true)
bar:SetScript("OnMouseUp", function(_, button)
    if button == "RightButton" and SlashCmdList.TONYTOOLS then SlashCmdList.TONYTOOLS("") end
end)

local barMasque = Masque and Masque:Group("TonyTools", "Data Bar")
local fields = {}

-- A field: clickable area with a Masque-skinned icon and a line of text
local function NewField(key, icon, secure)
    -- the secure Hearthstone button sits on UIParent so the bar itself stays free to resize in combat
    local f = CreateFrame("Button", "TonyToolsBar_" .. key, secure and UIParent or bar,
        secure and "SecureActionButtonTemplate" or nil)
    f:SetHeight(BAR_H - 1)
    if secure then
        f.secure = true
        f:SetFrameStrata("MEDIUM")
        f:SetFrameLevel((bar:GetFrameLevel() or 1) + 5)
        f:Hide()
        f:RegisterForClicks("AnyUp", "AnyDown") -- newer clients fire secure clicks on key-down
    else
        f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    end
    local hl = f:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.06)

    local ib = CreateFrame("Button", nil, f)
    ib:SetSize(BAR_ICON, BAR_ICON)
    ib:SetPoint("LEFT", f, "LEFT", 8, 0)
    ib:EnableMouse(false)
    ib.icon = ib:CreateTexture(nil, "BACKGROUND")
    ib.icon:SetAllPoints()
    ib.icon:SetTexture(icon)
    f.ib = ib

    f.text = f:CreateFontString(nil, "OVERLAY")
    f.text:SetFont(BAR_FONT, BAR_FONT_SIZE, "")
    f.text:SetShadowOffset(1, -1)
    f.text:SetShadowColor(0, 0, 0, 1)
    f.text:SetPoint("LEFT", ib, "RIGHT", 6, 0)
    f.text:SetJustifyH("LEFT")

    local div = f:CreateTexture(nil, "BORDER")
    div:SetWidth(1)
    div:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -5)
    div:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 5)
    div:SetColorTexture(1, 1, 1, 0.08)
    f.div = div

    fields[key] = f
    return f
end

-- Hand the icon to Masque, or give it a simple cropped look with a thin border
local function SkinIcon(ib, group)
    if group then
        ib:SetNormalTexture("Interface\\Buttons\\UI-Quickslot2")
        group:AddButton(ib, { Icon = ib.icon, Normal = ib:GetNormalTexture(), Cooldown = ib.cd })
    else
        ib.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        local b = ib:CreateTexture(nil, "BACKGROUND", nil, -8)
        b:SetPoint("TOPLEFT", -1, 1)
        b:SetPoint("BOTTOMRIGHT", 1, -1)
        b:SetColorTexture(0, 0, 0, 1)
    end
end

-- XP bar, left to right: XP you have (purple), XP from completed quests waiting to be handed in
-- (gold), then rested XP (blue) after that. Each part gets its own stretch of the bar, with a light
-- line at the end of each so the edges are easy to see. 20 bubble ticks.
local xp = CreateFrame("Frame", "TonyToolsXPBar", bar)
xp:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, 0)
xp:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, 0)
xp:SetHeight(XP_H)
xp:EnableMouse(true)

local XP_BG = { 0.02, 0.02, 0.03, 0.85 }
local xpBg = xp:CreateTexture(nil, "BACKGROUND")
xpBg:SetAllPoints()
xpBg:SetColorTexture(XP_BG[1], XP_BG[2], XP_BG[3], XP_BG[4])

local function XPLayer(sub, r, g, b, a)
    local t = xp:CreateTexture(nil, "ARTWORK", nil, sub)
    t:SetPoint("TOPLEFT"); t:SetPoint("BOTTOMLEFT")
    t:SetWidth(1)
    Gradient(t, r * 0.72, g * 0.72, b * 0.72, a, r, g, b, a)
    t:Hide()
    -- light line marking where this part ends
    local cap = xp:CreateTexture(nil, "OVERLAY", nil, 2)
    cap:SetWidth(1)
    cap:SetColorTexture(math.min(1, r + 0.45), math.min(1, g + 0.45), math.min(1, b + 0.45), 1)
    cap:Hide()
    t.cap = cap
    return t
end
local xpFill   = XPLayer(1, 0.66, 0.30, 0.95, 1.00) -- purple: XP you have
local xpQuest  = XPLayer(2, 1.00, 0.76, 0.05, 1.00) -- gold: completed quests not handed in
local xpRested = XPLayer(3, 0.20, 0.62, 1.00, 0.95) -- blue: rested XP

local xpTicks = {}
for i = 1, 19 do
    local t = xp:CreateTexture(nil, "OVERLAY")
    t:SetWidth(1)
    t:SetPoint("TOP", xp, "TOP")
    t:SetPoint("BOTTOM", xp, "BOTTOM")
    t:SetColorTexture(0, 0, 0, 0.4)
    xpTicks[i] = t
end

local xpEdge = xp:CreateTexture(nil, "OVERLAY")
xpEdge:SetPoint("BOTTOMLEFT"); xpEdge:SetPoint("BOTTOMRIGHT"); xpEdge:SetHeight(1)
xpEdge:SetColorTexture(0, 0, 0, 0.8)

-- Border: a 1px line round the data bar, taking in the XP / reputation bar when it shows.
-- Drawn inside the edges so the top line stays on screen.
local BORDER_COLOUR_DEFAULT = { ACCENT[1], ACCENT[2], ACCENT[3], 0.85 }
local border = CreateFrame("Frame", "TonyToolsBarBorder", bar)
border:SetFrameLevel(xp:GetFrameLevel() + 5) -- over the XP fill
border.edges = {}
for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
    local t = border:CreateTexture(nil, "OVERLAY")
    if side == "TOP" or side == "BOTTOM" then
        t:SetPoint(side .. "LEFT"); t:SetPoint(side .. "RIGHT"); t:SetHeight(1)
    else
        t:SetPoint("TOP" .. side); t:SetPoint("BOTTOM" .. side); t:SetWidth(1)
    end
    border.edges[#border.edges + 1] = t
end
local function UpdateBorder()
    if not db or not db.barBorder then border:Hide() return end
    local c = db.borderColor or BORDER_COLOUR_DEFAULT
    for _, t in ipairs(border.edges) do t:SetColorTexture(c[1], c[2], c[3], c[4] or 1) end
    border:ClearAllPoints()
    border:SetPoint("TOPLEFT", bar, "TOPLEFT")
    border:SetPoint("BOTTOMRIGHT", xp:IsShown() and xp or bar, "BOTTOMRIGHT")
    border:Show()
end
xp:HookScript("OnShow", UpdateBorder)
xp:HookScript("OnHide", UpdateBorder)

local function ApplyLock()
    warn:EnableMouse(not db.locked)
    if Hunter then Hunter.aspectFrame:EnableMouse(not db.locked) end
    if db.locked then warnBg:Hide() else warnBg:Show() end
end

local function RestorePosition()
    warn:ClearAllPoints()
    if db.point then
        warn:SetPoint(db.point[1], UIParent, db.point[2], db.point[3], db.point[4])
    else
        warn:SetPoint("CENTER", UIParent, "CENTER", 0, 180)
    end
    if not Hunter then return end
    local aspectFrame = Hunter.aspectFrame
    aspectFrame:ClearAllPoints()
    if db.aspectPoint then
        aspectFrame:SetPoint(db.aspectPoint[1], UIParent, db.aspectPoint[2], db.aspectPoint[3], db.aspectPoint[4])
    else
        aspectFrame:SetPoint("CENTER", UIParent, "CENTER", -120, -160)
    end
end

-- Profession names (primary and secondary)
local PROFESSIONS = {
    ["Alchemy"]=true, ["Blacksmithing"]=true, ["Enchanting"]=true, ["Engineering"]=true,
    ["Herbalism"]=true, ["Leatherworking"]=true, ["Mining"]=true, ["Skinning"]=true,
    ["Tailoring"]=true, ["Jewelcrafting"]=true, ["Inscription"]=true,
    ["First Aid"]=true, ["Cooking"]=true, ["Fishing"]=true,
}
local PROF_HEADERS = { ["Professions"]=true, ["Secondary Skills"]=true }

-- To train past a cap: skill needed and character level needed
local NEXT_RANK = {
    [75]  = { name = "Journeyman", skill = 50,  level = 10 },
    [150] = { name = "Expert",     skill = 125, level = 20 },
    [225] = { name = "Artisan",    skill = 200, level = 35 },
}

local announced = {} -- professions already announced as trainable this session

local profSource = "none" -- which API found the professions (for /tony debug)

local function ReadSkillLines()
    local list = {}
    if not GetNumSkillLines or not GetSkillLineInfo then return list end
    local underProf = false
    for i = 1, (GetNumSkillLines() or 0) do
        local name, isHeader, _, rank, _, _, maxRank = GetSkillLineInfo(i)
        rank, maxRank = tonumber(rank), tonumber(maxRank)
        if isHeader then
            underProf = PROF_HEADERS[name] or false
        elseif name and (underProf or PROFESSIONS[name]) and maxRank and maxRank > 0 then
            list[#list + 1] = { name = name, rank = rank or 0, max = maxRank }
        end
    end
    return list
end

local function ReadProfessionAPI()
    local list = {}
    if not GetProfessions or not GetProfessionInfo then return list end
    local ids = { GetProfessions() }
    for i = 1, 8 do
        local idx = ids[i]
        if idx then
            local name, _, rank, maxRank = GetProfessionInfo(idx)
            rank, maxRank = tonumber(rank), tonumber(maxRank)
            if name and maxRank and maxRank > 0 then
                list[#list + 1] = { name = name, rank = rank or 0, max = maxRank }
            end
        end
    end
    return list
end

local function GetProfessions_TT()
    local ok, list = pcall(ReadSkillLines)
    if ok and #list > 0 then profSource = "skill lines"; return list end
    ok, list = pcall(ReadProfessionAPI)
    if ok and #list > 0 then profSource = "profession API"; return list end
    profSource = "none"
    return {}
end

-- Snapshot of what the game reports, saved to TonyToolsCharDB for troubleshooting
local function DumpProfDebug()
    local d = { time = date and date("%H:%M:%S") or "", source = profSource, lines = {} }
    d.hasSkillLineInfo = GetSkillLineInfo ~= nil
    d.hasProfessions = GetProfessions ~= nil
    if GetNumSkillLines and GetSkillLineInfo then
        local ok, n = pcall(GetNumSkillLines)
        d.numSkillLines = ok and n or ("error: " .. tostring(n))
        if ok and n then
            for i = 1, math.min(n, 40) do
                local vals = { pcall(GetSkillLineInfo, i) }
                local parts = {}
                for j = 2, math.min(#vals, 10) do parts[#parts + 1] = tostring(vals[j]) end
                d.lines[#d.lines + 1] = table.concat(parts, " | ")
            end
        end
    end
    if GetProfessions then
        local ids = { pcall(GetProfessions) }
        local parts = {}
        for j = 1, 8 do parts[#parts + 1] = tostring(ids[j]) end
        d.professionIds = table.concat(parts, ", ")
    end
    db.profDebug = d
end

-- Equipped gear durability: overall % and the most damaged item's %
local function GetDurability()
    local cur, max, lowest = 0, 0, nil
    for slot = 1, 19 do
        local c, m = GetInventoryItemDurability(slot)
        if c and m and m > 0 then
            cur, max = cur + c, max + m
            local pct = c / m * 100
            if not lowest or pct < lowest then lowest = pct end
        end
    end
    if max == 0 then return nil end
    return cur / max * 100, lowest
end

local function DurColour(pct)
    if pct <= 25 then return "ff2020" elseif pct <= 50 then return "ffa020" end
    return "20ff20"
end

local UpdateProfsInner
local reportedError = false
local function UpdateProfs(levelOverride)
    if not db then return end
    local ok, err = pcall(UpdateProfsInner, levelOverride)
    if not ok then
        db.profError = tostring(err)
        if not reportedError then
            reportedError = true
            Print("|cffff2020data bar error:|r " .. tostring(err))
        end
    end
end

local profList = {} -- shared with the data bar
local PROF_CAP = 300 -- highest skill a profession can reach

-- True when the character has professions and every one of them is at 300.
-- The professions field then has nothing left to say and leaves the bar.
local function AllProfsMaxed()
    if #profList == 0 then return false end
    for _, p in ipairs(profList) do
        if (p.rank or 0) < PROF_CAP then return false end
    end
    return true
end
UpdateProfsInner = function(levelOverride)
    wipe(profList)
    if not db.profs then RefreshBar() return end

    local level = levelOverride or UnitLevel("player")
    for _, p in ipairs(GetProfessions_TT()) do
        local nxt = NEXT_RANK[p.max]
        local status, canTrain = "", false
        if nxt and p.rank >= nxt.skill and level >= nxt.level then
            status = "|cff20ff20Train " .. nxt.name .. "!|r"
            canTrain = true
        elseif nxt and p.rank >= nxt.skill then
            status = "|cff9d9d9d" .. nxt.name .. " at lvl " .. nxt.level .. "|r"
        elseif p.rank >= p.max and p.max < 300 then
            status = "|cffff8020capped|r"
        elseif p.max >= 300 and p.rank >= 300 then
            status = "|cffffd100max|r"
        end

        if canTrain and not announced[p.name] then
            announced[p.name] = true
            Print(("%s can train %s now."):format(p.name, nxt.name))
            if db.sound then PlaySound(SOUNDKIT and SOUNDKIT.UI_QUEST_ROLLING_FORWARD_01 or 5274, "Master") end
        elseif not canTrain then
            announced[p.name] = nil
        end

        p.status, p.canTrain = status, canTrain
        profList[#profList + 1] = p
    end
    RefreshBar()
end

------------------------------------------------------------
-- Checks for every class
------------------------------------------------------------
-- Well Fed check (any class). Returns "fed", "eating" or "hungry"; nil if buffs can't be read
local WELL_FED_NAMES = { ["Well Fed"] = true }
local EATING_NAMES = { ["Food"] = true, ["Food & Drink"] = true }
local function FedState()
    local ok, res = pcall(function()
        local eating = false
        for i = 1, 40 do
            local n = BuffInfo("player", i)
            if not n then break end
            if WELL_FED_NAMES[n] then return "fed" end
            if EATING_NAMES[n] then eating = true end
        end
        return eating and "eating" or "hungry"
    end)
    if ok then return res end
end

-- Highest level a character can reach on this realm. Asks the game, most specific first:
-- the cap for the account's expansion (newer clients), then the client's max level, then 60.
local function MaxLevel()
    for _, get in ipairs({
        function() return GetMaxLevelForPlayerExpansion and GetMaxLevelForPlayerExpansion() end,
        function() return GetMaxPlayerLevel and GetMaxPlayerLevel() end,
        function() return MAX_PLAYER_LEVEL end,
    }) do
        local ok, v = pcall(get)
        v = ok and tonumber(v)
        if v and v > 0 then return v end
    end
    return 60
end

-- True at max level. Used by the XP bar (switches to reputation) and the Well Rested warning (stops).
local function AtMaxLevel()
    return (UnitLevel("player") or 0) >= MaxLevel()
end

-- Herb / mineral tracking check (any class). Find Herbs comes with Herbalism, Find Minerals
-- with Mining. Only one tracking can be on at a time, so for someone with both, either counts.
-- Returns the warning text, or nil when there's nothing to say.
local TrackingWarning
do
    local FIND_HERBS, FIND_MINERALS = 2383, 2580

    -- Is this tracking on? Tries the tracking list (newer clients), the tracking icon (older
    -- clients), then buffs. If the game offers none of those, say yes rather than nag.
    local function TrackingOn(spellId)
        local name = SpellName(spellId)
        local asked = false
        if C_Minimap and C_Minimap.GetNumTrackingTypes and C_Minimap.GetTrackingInfo then
            asked = true
            for i = 1, (C_Minimap.GetNumTrackingTypes() or 0) do
                local a, _, active = C_Minimap.GetTrackingInfo(i)
                local tName, tActive, tId = a, active, nil
                if type(a) == "table" then tName, tActive, tId = a.name, a.active, a.spellID end
                if tActive and (tId == spellId or (name and tName == name)) then return true end
            end
        end
        if GetTrackingTexture then
            asked = true
            local tex = GetTrackingTexture()
            local icon = GetSpellTexture and GetSpellTexture(spellId)
            if not icon and C_Spell and C_Spell.GetSpellTexture then icon = C_Spell.GetSpellTexture(spellId) end
            if tex and icon and tex == icon then return true end
        end
        for i = 1, 40 do
            local bName, _, bId = BuffInfo("player", i)
            if not bName then break end
            asked = true
            if bId == spellId or (name and bName == name) then return true end
        end
        return not asked
    end

    TrackingWarning = function()
        local herbs = IsPlayerSpell(FIND_HERBS)
        local minerals = IsPlayerSpell(FIND_MINERALS)
        if not herbs and not minerals then return nil end
        if (herbs and TrackingOn(FIND_HERBS)) or (minerals and TrackingOn(FIND_MINERALS)) then return nil end
        local what = (herbs and minerals) and "HERBS OR MINERALS" or herbs and "HERBS" or "MINERALS"
        return "|cff40e040NOT TRACKING " .. what .. "|r"
    end
end

-- Well Rested check (any class): the XP buff from the Cozy Sleeping Bag (1% per stack, up to 3).
-- Guides spell it "Well Rested" and "Well-Rested", so compare letters only. A timed buff only,
-- so a permanent aura with the same name (e.g. the Legacy perk) never counts.
local SLEEPING_BAG = "cozy sleeping bag"
local function IsWellRestedName(n)
    return n and n:lower():gsub("[^a-z]", "") == "wellrested"
end

-- Returns the stack count (0 when the buff is missing), when it runs out and when it was last
-- applied (both in GetTime() seconds, nil if unknown). Nothing at all if buffs can't be read.
local function RestedStacks()
    local ok, res, expires, applied = pcall(function()
        for i = 1, 40 do
            local name, count, duration, ends
            if C_UnitAuras and C_UnitAuras.GetBuffDataByIndex then
                local a = C_UnitAuras.GetBuffDataByIndex("player", i)
                if a then name, count, duration, ends = a.name, a.applications, a.duration, a.expirationTime end
            elseif UnitBuff then
                local _
                name, _, count, _, duration, ends = UnitBuff("player", i)
            end
            if not name then break end
            if IsWellRestedName(name) and (duration == nil or duration > 0) then
                if not (ends and ends > 0) then ends = nil end
                return math.max(count or 1, 1), ends, ends and duration and ends - duration or nil
            end
        end
        return 0
    end)
    if ok then return res, expires, applied end
end

-- Only nag characters that actually carry the sleeping bag. Rescanned when the bags change.
local hasSleepingBag, bagScanned = false, false
local function CarriesSleepingBag()
    if bagScanned then return hasSleepingBag end
    bagScanned, hasSleepingBag = true, false
    local numSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    local getLink = (C_Container and C_Container.GetContainerItemLink) or GetContainerItemLink
    if not numSlots or not getLink then return false end
    for b = 0, 4 do
        for s = 1, (numSlots(b) or 0) do
            local link = getLink(b, s)
            local name = link and link:match("%[(.-)%]")
            if name and name:lower() == SLEEPING_BAG then
                hasSleepingBag = true
                return true
            end
        end
    end
    return false
end

local function ShouldSuppress()
    return UnitIsDeadOrGhost("player") or UnitOnTaxi("player")
        or (IsMounted and IsMounted())
        or (UnitInVehicle and UnitInVehicle("player"))
end

-- Sleeping bag countdown and reminder (any class).
-- Lying on the bag gives one stack a minute, up to 3. All stacks share one 2 hour timer, and with
-- 3 stacks already up, one minute refreshes the lot. The game doesn't tell addons how far through
-- the minute you are, so the start is worked out: from the bag's own effect on you ("Resting") or
-- from using the bag, once you stand still; then every stack gained sets the clock exactly.
local Nap = {}
do
    local STACK_TIME, MAX_STACKS, GRACE = 60, 3, 6
    local BAG_ITEM, TICK_AURA = 211527, 429960 -- the item; its hidden "a stack every minute" effect
    local BAR_W, NAP_BAR_H, GAP = 86, 18, 4
    local start         -- when the current minute began; nil when not on the bag
    local refresh       -- true when 3 stacks were already up, so this minute refreshes them
    local doneAt        -- when the third stack (or the refresh) came in
    local gaveUp        -- a minute passed without a stack: not on the bag after all, wait for a move
    local stoodAt = 0   -- when you last stopped moving
    local auraAt        -- when the bag's effect was first seen on you
    local usedAt        -- when you put the bag down
    local lastApplied   -- when the buff was last applied, as far as we've seen
    local stacks = 0
    local testUntil, testFrom

    local f = CreateFrame("Frame", "TonyToolsNap", UIParent)
    f:SetSize(BAR_W * 3 + GAP * 2, 40)
    f:SetPoint("TOP", warn, "BOTTOM", 0, -4) -- moves along with the warnings
    f:Hide()
    Nap.frame = f

    local bars = {}
    for i = 1, MAX_STACKS do
        local b = CreateFrame("StatusBar", nil, f)
        b:SetSize(BAR_W, NAP_BAR_H)
        b:SetPoint("TOPLEFT", (i - 1) * (BAR_W + GAP), 0)
        b:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
        b:SetMinMaxValues(0, STACK_TIME)
        local bg = b:CreateTexture(nil, "BACKGROUND")
        bg:SetPoint("TOPLEFT", -1, 1); bg:SetPoint("BOTTOMRIGHT", 1, -1)
        bg:SetColorTexture(0, 0, 0, 0.7)
        b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        b.text:SetPoint("CENTER")
        bars[i] = b
    end
    local total = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    total:SetPoint("TOP", f, "TOP", 0, -NAP_BAR_H - 6)

    local function Clock(sec)
        sec = math.max(0, math.ceil(sec))
        return ("%d:%02d"):format(math.floor(sec / 60), sec % 60)
    end
    Nap.Clock = Clock

    -- have: stacks so far; gone: seconds into the current minute; all: one minute refreshes all 3
    local function Draw(have, gone, all)
        gone = math.max(0, math.min(STACK_TIME, gone))
        for i, b in ipairs(bars) do
            local current = all or i == have + 1
            if not all and i <= have then
                b:SetValue(STACK_TIME)
                b:SetStatusBarColor(0.25, 0.70, 0.25)
                b.text:SetText(i .. ": done")
            else
                b:SetValue(current and gone or 0)
                b:SetStatusBarColor(0.25, 0.55, 0.95)
                b.text:SetText(i .. ": " .. Clock(current and STACK_TIME - gone or STACK_TIME))
            end
        end
        if all then
            total:SetText("|cff60b0ffRefresh in " .. Clock(STACK_TIME - gone) .. "|r")
        elseif have >= MAX_STACKS then
            total:SetText("|cff40e040Well Rested 3/3|r")
        else
            total:SetText("|cff60b0ffTotal " .. Clock((MAX_STACKS - have) * STACK_TIME - gone) .. "|r")
        end
    end

    -- The bag's effect on you. Returns true if it's there.
    local function BagAura()
        local ok, found = pcall(function()
            for i = 1, 40 do
                local name, _, id = BuffInfo("player", i)
                if not name then return false end
                if id == TICK_AURA or name == "Resting" then return true end
            end
            return false
        end)
        return ok and found
    end

    local function Stop() start, refresh, doneAt = nil, nil, nil end

    -- In combat the game hides your speed from addons (even comparing it is an error), so fall
    -- back to the started/stopped moving events whenever it can't be read.
    local walking = false
    local function Moving()
        local ok, res = pcall(function() return (GetUnitSpeed("player") or 0) > 0 end)
        if ok then return res end
        return walking
    end

    -- Works out where we are. True while the countdown should be on screen.
    local function Track(now)
        -- No naps in combat, and much of what's read below is hidden then: don't touch any of it.
        if UnitAffectingCombat("player") then
            Stop()
            stoodAt, auraAt, usedAt, gaveUp = now, nil, nil, nil
            return false
        end
        local moving = Moving()
        if moving then stoodAt, gaveUp = now, nil end
        local n, _, applied = RestedStacks()
        if n then
            -- A stack that came in just now. Going by when it was applied means logging in or a
            -- loading screen, where an older buff appears again, never looks like a new stack.
            local gained = applied and now - applied < 3
                and (not lastApplied or applied > lastApplied + 5)
            lastApplied = applied or lastApplied
            stacks = math.min(n, MAX_STACKS)
            if gained and not moving then
                usedAt, gaveUp = nil, nil
                refresh = nil
                if stacks >= MAX_STACKS then start, doneAt = nil, now else start = applied end
            end
        end
        if BagAura() then
            auraAt = auraAt or now
        elseif auraAt then -- off the bag, or it was packed up
            auraAt, usedAt = nil, nil
            if not doneAt then Stop() end
        end
        if moving or UnitIsDeadOrGhost("player")
            or (IsMounted and IsMounted()) or AtMaxLevel() then
            Stop()
            return false
        end
        if doneAt then return now - doneAt < 4 end -- stays set, so nothing restarts until you move
        if not start and not gaveUp then
            if usedAt and now - usedAt > STACK_TIME then usedAt = nil end
            local from = auraAt or usedAt
            if from then
                start = math.max(from, stoodAt)
                refresh = stacks >= MAX_STACKS
            end
        end
        if start and now - start > STACK_TIME + GRACE then
            Stop()
            gaveUp, usedAt = true, nil
        end
        return start ~= nil
    end

    -- Called every second, on every aura change, and often while the countdown is showing.
    function Nap.Tick()
        if not db then return end
        local now = GetTime()
        local active = Track(now)
        Nap.active = active and db.napTimer
        if testUntil and now >= testUntil then testUntil = nil end
        if testUntil then
            local t = (now - testFrom) * 12 -- the 3 minutes in 15 seconds
            local have = math.min(MAX_STACKS, math.floor(t / STACK_TIME))
            Draw(have, t - have * STACK_TIME)
            f:Show()
        elseif not db.locked and db.napTimer then
            Draw(1, 18) -- sample while you're moving the displays
            f:Show()
        elseif Nap.active then
            Draw(doneAt and MAX_STACKS or stacks, start and now - start or 0, refresh)
            f:Show()
        else
            f:Hide()
        end
    end

    function Nap.Test()
        testFrom = GetTime()
        testUntil = testFrom + 18
        Nap.Tick()
    end

    -- For /tony bagtimer: what the countdown can see right now
    function Nap.Status()
        if AtMaxLevel() then return "max level, so it stays hidden" end
        if UnitAffectingCombat("player") then return "in combat, so it's hidden" end
        local n = RestedStacks()
        return ("bag effect on you: %s, Well Rested stacks: %s, counting: %s"):format(
            BagAura() and "yes" or "no", n and tostring(n) or "can't read", start and "yes" or "no")
    end

    local wait = 0
    f:SetScript("OnUpdate", function(_, elapsed)
        wait = wait + elapsed
        if wait < 0.1 then return end
        wait = 0
        Try("sleeping bag countdown", Nap.Tick)
    end)

    local ev = CreateFrame("Frame")
    for _, e in ipairs({ "PLAYER_STARTED_MOVING", "PLAYER_STOPPED_MOVING" }) do pcall(ev.RegisterEvent, ev, e) end
    ev:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    ev:SetScript("OnEvent", function(_, event, _, _, spellId)
        if event == "UNIT_SPELLCAST_SUCCEEDED" then
            if UnitAffectingCombat("player") then return end -- the bag can't be used in combat
            Try("sleeping bag use", function()
                local getSpell = (C_Item and C_Item.GetItemSpell) or GetItemSpell
                local bagSpell, bagSpellId
                if getSpell then bagSpell, bagSpellId = getSpell(BAG_ITEM) end
                local name = spellId and SpellName(spellId)
                if name and (spellId == bagSpellId or name == bagSpell
                    or name:lower():find("sleeping bag", 1, true)) then
                    usedAt, gaveUp = GetTime(), nil
                end
            end)
        else
            stoodAt, gaveUp = GetTime(), nil
            walking = event == "PLAYER_STARTED_MOVING"
            if walking then Stop() end
        end
    end)

    -- Seconds left when the reminder is due, else nil. Second value: true the first time it comes
    -- up for this buff (for the sound). Waits until after combat, when you can use the bag.
    local reminded = false
    function Nap.Due()
        if not db.napRemind or AtMaxLevel() or UnitAffectingCombat("player")
            or UnitIsDeadOrGhost("player") or not CarriesSleepingBag() then return nil end
        local n, ends = RestedStacks()
        local left = n and n > 0 and ends and ends - GetTime()
        if not left or left <= 0 or left > (db.napRemindMin or 5) * 60 then
            if n then reminded = false end
            return nil
        end
        local first = not reminded
        reminded = true
        return left, first
    end
end

local MAINHAND_SLOT = 16

-- Shaman weapon imbue check: Rockbiter, Flametongue, Frostbrand or Windfury Weapon.
-- True when the shaman knows an imbue, holds a weapon, and the weapon has no temporary
-- enchant on it. (The game can't tell an imbue from a sharpening stone or oil, so any
-- temporary enchant counts as covered.)
local function MissingImbue()
    if playerClass ~= "SHAMAN" then return false end
    local knows = false
    for _, id in ipairs({ 8017, 8024, 8033, 8232 }) do -- rank 1 of each imbue
        if IsPlayerSpell(id) then knows = true break end
    end
    if not knows or not GetInventoryItemID("player", MAINHAND_SLOT) then return false end
    if not GetWeaponEnchantInfo then return false end
    local hasMainHand = GetWeaponEnchantInfo()
    return not hasMainHand
end

-- True when the main hand holds a fishing pole (weapon class 2, subclass 20)
local function HasFishingPole()
    local id = GetInventoryItemID("player", MAINHAND_SLOT)
    if not id then return false end
    local getInfo = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not getInfo then return false end
    local _, _, subType, _, _, classID, subClassID = getInfo(id)
    if classID == 2 and subClassID == 20 then return true end
    return subType == "Fishing Poles" or subType == "Fishing Pole"
end

------------------------------------------------------------
-- Update loop
------------------------------------------------------------
local wasShowing = false

Update = function()
    if not db then return end
    if Hunter then Try("aspect icon", Hunter.UpdateAspectIcon) end
    Try("sleeping bag countdown", Nap.Tick)
    if not db.locked then
        line1:SetText("|cffabd473TonyTools|r warnings")
        line2:SetText("Drag me, then lock in /tony")
        line3:SetText("")
        line4:SetText("")
        line5:SetText("")
        warn:Show()
        return
    end

    local msgs = {}
    -- any class: fishing pole still in hand when a fight starts
    Try("fishing pole", function()
        if db.fishing and UnitAffectingCombat("player") and not UnitIsDeadOrGhost("player")
            and HasFishingPole() then
            msgs[#msgs + 1] = "|cffff2020FISHING POLE EQUIPPED!|r"
        end
    end)
    -- any class: Well Fed missing (not while eating, dead, mounted or flying)
    Try("well fed", function()
        if db.wellFed and not ShouldSuppress()
            and (not db.wellFedCombatOnly or UnitAffectingCombat("player"))
            and FedState() == "hungry" then
            msgs[#msgs + 1] = "|cffffa020NOT WELL FED|r"
        end
    end)
    -- any class: sleeping bag XP buff missing or under 3 stacks (only if you carry the bag).
    -- The buff only adds XP, so it's no use at max level and the warning stops there.
    -- Quiet while the countdown is up: you're already on the bag.
    Try("well rested", function()
        if Nap.active then return end
        local left, first = Nap.Due()
        if left then
            msgs[#msgs + 1] = "|cff60b0ffWELL RESTED ENDS IN " .. Nap.Clock(left) .. "|r |cffc0c0c0(sleeping bag)|r"
            msgs.sound = first
            return
        end
        if db.wellRested and not ShouldSuppress() and not UnitAffectingCombat("player")
            and not AtMaxLevel() and CarriesSleepingBag() then
            local stacks = RestedStacks()
            if stacks == 0 then
                msgs[#msgs + 1] = "|cff60b0ffNOT WELL RESTED|r |cffc0c0c0(sleeping bag)|r"
            elseif stacks and stacks < 3 then
                msgs[#msgs + 1] = ("|cff60b0ffWELL RESTED %d/3|r"):format(stacks)
            end
        end
    end)
    -- any class: Find Herbs / Find Minerals learned but not on. Out of combat, and still shown
    -- while mounted (that's when you're out gathering), but not when dead or on a flight.
    Try("tracking", function()
        if db.tracking and not UnitAffectingCombat("player") and not UnitIsDeadOrGhost("player")
            and not UnitOnTaxi("player") then
            local w = TrackingWarning()
            if w then msgs[#msgs + 1] = w end
        end
    end)
    -- shamans: no weapon imbue (not while dead, mounted or on a flight)
    Try("weapon imbue", function()
        if db.weaponImbue and not ShouldSuppress()
            and (not db.weaponImbueCombatOnly or UnitAffectingCombat("player"))
            and MissingImbue() then
            msgs[#msgs + 1] = "|cff2a9cffNO WEAPON IMBUE|r"
        end
    end)
    if Hunter and not ShouldSuppress() then Hunter.Warnings(msgs) end
    warn.danger = msgs.danger == true -- the top line blinks (see warn's OnUpdate)

    if #msgs > 0 then
        line1:SetText(msgs[1])
        line2:SetText(msgs[2] or "")
        line3:SetText(msgs[3] or "")
        line4:SetText(msgs[4] or "")
        line5:SetText(msgs[5] or "")
        warn:Show()
        if (not wasShowing or msgs.sound) and db.sound then
            PlaySound(SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959, "Master")
        end
        wasShowing = true
    else
        warn:Hide()
        wasShowing = false
    end
end


------------------------------------------------------------
-- Todo list (toggled from the minimap button)
------------------------------------------------------------
local ROW_H, TODO_W = 22, 300
local todoRows = {}

local todo = CreateFrame("Frame", "TonyToolsTodo", UIParent, "BasicFrameTemplateWithInset")
todo:SetSize(TODO_W, 120)
todo:SetPoint("RIGHT", UIParent, "RIGHT", -60, 60)
todo:SetFrameStrata("MEDIUM")
todo:SetMovable(true)
todo:EnableMouse(true)
todo:SetClampedToScreen(true)
todo:RegisterForDrag("LeftButton")
todo:SetScript("OnDragStart", todo.StartMoving)
todo:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rp, x, y = self:GetPoint()
    db.todoPoint = { p, rp, x, y }
end)
todo:Hide()

local todoTitle = todo:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
if todo.TitleBg then
    todoTitle:SetPoint("CENTER", todo.TitleBg, "CENTER", 0, 0)
else
    todoTitle:SetPoint("TOP", todo, "TOP", 0, -5)
end
todoTitle:SetText("|cffabd473TonyTools|r todo")

local todoEmpty = todo:CreateFontString(nil, "OVERLAY", "GameFontDisable")
todoEmpty:SetPoint("TOPLEFT", 16, -34)
todoEmpty:SetText("Nothing to do. Add something below.")

local todoInput = CreateFrame("EditBox", nil, todo, "InputBoxTemplate")
todoInput:SetSize(TODO_W - 90, 20)
todoInput:SetPoint("BOTTOMLEFT", 20, 12)
todoInput:SetAutoFocus(false)
todoInput:SetMaxLetters(80)

local todoAdd = CreateFrame("Button", nil, todo, "UIPanelButtonTemplate")
todoAdd:SetSize(54, 22)
todoAdd:SetPoint("LEFT", todoInput, "RIGHT", 6, 0)
todoAdd:SetText("Add")

local RefreshTodo

local function RemoveTodo(i)
    table.remove(db.todos, i)
    PlaySound(SOUNDKIT and SOUNDKIT.IG_QUEST_LIST_COMPLETE or 878, "Master")
    RefreshTodo()
end

-- Move item i up (dir -1) or down (dir 1). With toTheEnd, all the way to the top or bottom.
local function MoveTodo(i, dir, toTheEnd)
    local list = db.todos
    local j = toTheEnd and (dir < 0 and 1 or #list) or i + dir
    if j < 1 or j > #list or j == i then return end
    local item = table.remove(list, i)
    table.insert(list, j, item)
    RefreshTodo()
end

-- Small round arrow button for moving an item; dir -1 is up, 1 is down
local function ArrowButton(row, dir)
    local b = CreateFrame("Button", nil, todo)
    b:SetSize(18, 18)
    local base = "Interface\\ChatFrame\\UI-ChatIcon-Scroll" .. (dir < 0 and "Up" or "Down")
    b:SetNormalTexture(base .. "-Up")
    b:SetPushedTexture(base .. "-Down")
    b:SetDisabledTexture(base .. "-Disabled")
    b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    b:SetScript("OnClick", function()
        MoveTodo(row.index, dir, IsShiftKeyDown())
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(dir < 0 and "Move up" or "Move down", 1, 1, 1)
        GameTooltip:AddLine(dir < 0 and "Shift-click: move to the top" or "Shift-click: move to the bottom", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

local function GetRow(i)
    local row = todoRows[i]
    if row then return row end
    row = CreateFrame("CheckButton", nil, todo, "UICheckButtonTemplate")
    row:SetSize(24, 24)
    row:SetPoint("TOPLEFT", 12, -28 - (i - 1) * ROW_H)
    -- up/down arrows at the right-hand end of the row
    row.down = ArrowButton(row, 1)
    row.down:SetPoint("RIGHT", todo, "TOPRIGHT", -12, -28 - (i - 1) * ROW_H - 12)
    row.up = ArrowButton(row, -1)
    row.up:SetPoint("RIGHT", row.down, "LEFT", -1, 0)
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.text:SetPoint("LEFT", row, "RIGHT", 2, 0)
    row.text:SetWidth(TODO_W - 60 - 40)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    row:SetScript("OnClick", function(self)
        -- tick it, then let it vanish a moment later
        self:Disable(); self.up:Disable(); self.down:Disable()
        self.text:SetText("|cff20ff20" .. (db.todos[self.index] or "") .. "|r")
        C_Timer.After(0.35, function() RemoveTodo(self.index) end)
    end)
    todoRows[i] = row
    return row
end

RefreshTodo = function()
    if not db then return end
    local n = #db.todos
    for i = 1, math.max(n, #todoRows) do
        local row = i <= n and GetRow(i) or todoRows[i]
        if i <= n then
            row.index = i
            row:SetChecked(false)
            row:Enable()
            row.text:SetText(db.todos[i])
            row:Show()
            row.up:Show(); row.down:Show()
            if i > 1 then row.up:Enable() else row.up:Disable() end
            if i < n then row.down:Enable() else row.down:Disable() end
        else
            row:Hide()
            row.up:Hide(); row.down:Hide()
        end
    end
    if n == 0 then todoEmpty:Show() else todoEmpty:Hide() end
    UpdateProfs() -- keeps the todo count under the professions current
    todo:SetHeight(28 + math.max(n, 1) * ROW_H + 48)
end

local function AddTodo(text)
    text = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return end
    db.todos[#db.todos + 1] = text
    RefreshTodo()
end

local function SubmitTodo()
    AddTodo(todoInput:GetText())
    todoInput:SetText("")
end
todoInput:SetScript("OnEnterPressed", SubmitTodo)
todoInput:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
todoAdd:SetScript("OnClick", SubmitTodo)
todo:SetScript("OnShow", RefreshTodo)

local function ToggleTodo()
    if todo:IsShown() then todo:Hide() else todo:Show() end
    db.todoOpen = todo:IsShown()
end

local function RestoreTodoPosition()
    todo:ClearAllPoints()
    if db.todoPoint then
        todo:SetPoint(db.todoPoint[1], UIParent, db.todoPoint[2], db.todoPoint[3], db.todoPoint[4])
    else
        todo:SetPoint("RIGHT", UIParent, "RIGHT", -60, 60)
    end
end

------------------------------------------------------------
-- Data bar fields
------------------------------------------------------------
local TogglePanel -- defined with the settings window

local PROF_ICONS = {
    ["Alchemy"] = "Interface\\Icons\\Trade_Alchemy",
    ["Blacksmithing"] = "Interface\\Icons\\Trade_BlackSmithing",
    ["Enchanting"] = "Interface\\Icons\\Trade_Engraving",
    ["Engineering"] = "Interface\\Icons\\Trade_Engineering",
    ["Herbalism"] = "Interface\\Icons\\Spell_Nature_NatureTouchGrow",
    ["Leatherworking"] = "Interface\\Icons\\INV_Misc_ArmorKit_17",
    ["Mining"] = "Interface\\Icons\\Trade_Mining",
    ["Skinning"] = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01",
    ["Tailoring"] = "Interface\\Icons\\Trade_Tailoring",
    ["First Aid"] = "Interface\\Icons\\Spell_Holy_SealOfSacrifice",
    ["Cooking"] = "Interface\\Icons\\INV_Misc_Food_15",
    ["Fishing"] = "Interface\\Icons\\Trade_Fishing",
}
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local HEARTH = 6948

local function C(hex, s) return "|cff" .. hex .. s .. "|r" end

local function FormatTime(sec)
    sec = math.floor(sec + 0.5)
    if sec >= 3600 then
        return ("%d:%02d:%02d"):format(math.floor(sec / 3600), math.floor(sec % 3600 / 60), sec % 60)
    end
    return ("%d:%02d"):format(math.floor(sec / 60), sec % 60)
end

local function Short(n)
    if n >= 10000 then return ("%.1fk"):format(n / 1000) end
    return tostring(n)
end

-- Bags: free slots in normal bags (quivers and ammo pouches left out)
local function BagSpace()
    local numFree = (C_Container and C_Container.GetContainerNumFreeSlots) or GetContainerNumFreeSlots
    local numSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    if not numFree or not numSlots then return nil end
    local free, total = 0, 0
    for bag = 0, 4 do
        local f, bagType = numFree(bag)
        if f and (bagType == nil or bagType == 0) then
            free = free + f
            total = total + (numSlots(bag) or 0)
        end
    end
    return free, total
end

-- Guild: online members (asks the server for a fresh roster now and then)
local lastRoster = -100
local function RequestRoster(force)
    if not IsInGuild or not IsInGuild() then return end
    local now = GetTime()
    if not force and now - lastRoster < 15 then return end
    lastRoster = now
    if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster()
    elseif GuildRoster then GuildRoster() end
end

local function GuildOnline()
    if not IsInGuild or not IsInGuild() then return nil end
    local total = GetNumGuildMembers() or 0
    local list = {}
    for i = 1, total do
        local name, _, _, level, _, zone, _, _, online, _, classFile = GetGuildRosterInfo(i)
        if online and name then
            list[#list + 1] = { name = Ambiguate and Ambiguate(name, "guild") or name,
                level = level, zone = zone, classFile = classFile }
        end
    end
    table.sort(list, function(a, b) return (a.level or 0) > (b.level or 0) end)
    return #list, total, list
end

-- Quests: how many are in the log, the cap, and XP from completed ones
local function QuestMax()
    if C_QuestLog and C_QuestLog.GetMaxNumQuestsCanAccept then
        local ok, n = pcall(C_QuestLog.GetMaxNumQuestsCanAccept)
        if ok and n and n > 0 then return n end
    end
    return MAX_QUESTLOG_QUESTS or 40
end

local questCache = { count = 0, done = 0, xp = 0, t = -100 }
-- A quest log reward: by questID first, then by selecting the log entry.
-- getter is GetQuestLogRewardXP.
local function Reward(getter, i, questID)
    if not getter then return 0 end
    if questID then
        local ok, v = pcall(getter, questID)
        if ok and type(v) == "number" and v > 0 then return v end
    end
    if SelectQuestLogEntry then
        pcall(SelectQuestLogEntry, i)
        local ok, v = pcall(getter)
        if ok and type(v) == "number" then return v end
    end
    return 0
end

-- Copper amount as coloured text: "1g 23s", "45s 6c" or "78c".
-- With full set, every part is shown: "1g 23s 45c".
local function FormatMoney(copper, full)
    copper = math.floor(copper or 0)
    local g, sv, c = math.floor(copper / 10000), math.floor(copper % 10000 / 100), copper % 100
    local G = function(n) return C("ffd100", n .. "g") end
    local S = function(n) return C("c7c7cf", n .. "s") end
    local K = function(n) return C("e08a4a", n .. "c") end
    if full then
        if g > 0 then return G(g) .. " " .. S(sv) .. " " .. K(c) end
        if sv > 0 then return S(sv) .. " " .. K(c) end
        return K(c)
    end
    if g > 0 then return sv > 0 and (G(g) .. " " .. S(sv)) or G(g) end
    if sv > 0 then return c > 0 and (S(sv) .. " " .. K(c)) or S(sv) end
    return K(c)
end

-- Reads the quest log with whichever API this client has.
-- Returns a list of { title, questID, complete, index }, the quest count the API reports, and the API used.
local function ReadQuestLog()
    local list, reported, api = {}, nil, "none"
    if C_QuestLog and C_QuestLog.GetInfo and C_QuestLog.GetNumQuestLogEntries then
        api = "C_QuestLog"
        local entries, numQuests = C_QuestLog.GetNumQuestLogEntries()
        reported = numQuests
        for i = 1, entries or 0 do
            local info = C_QuestLog.GetInfo(i)
            if info and not info.isHeader and not info.isHidden and info.title then
                local complete = info.isComplete
                if complete == nil and info.questID and C_QuestLog.IsComplete then
                    complete = C_QuestLog.IsComplete(info.questID)
                end
                list[#list + 1] = { title = info.title, questID = info.questID,
                    complete = complete == true or complete == 1, index = i }
            end
        end
    end
    if #list == 0 and GetNumQuestLogEntries and GetQuestLogTitle then
        api = "GetQuestLogTitle"
        local entries, numQuests = GetNumQuestLogEntries()
        reported = numQuests or reported
        for i = 1, entries or 0 do
            local title, _, _, isHeader, _, isComplete, _, questID = GetQuestLogTitle(i)
            if title and not isHeader then
                list[#list + 1] = { title = title, questID = questID,
                    complete = isComplete == 1 or isComplete == true, index = i }
            end
        end
    end
    return list, reported, api
end

local questDebug = {}
local function ScanQuests()
    local selected = GetQuestLogSelection and GetQuestLogSelection()
    local ok, list, reported, api = pcall(ReadQuestLog)
    if not ok then
        questDebug.error = tostring(list)
        if db then db.questError = questDebug.error end
        return questCache
    end
    local done, total, doneNames = 0, 0, {}
    for _, q in ipairs(list) do
        if q.complete then
            done = done + 1
            local xpReward = Reward(GetQuestLogRewardXP, q.index, q.questID)
            total = total + xpReward
            doneNames[#doneNames + 1] = { title = q.title, xp = xpReward }
        end
    end
    if selected and selected > 0 and SelectQuestLogEntry then pcall(SelectQuestLogEntry, selected) end
    -- the API count includes quests under collapsed headers; the list only has the visible ones
    local count = math.max(reported or 0, #list)
    questDebug = { api = api, reported = reported, listed = #list, count = count, done = done }
    questCache = { count = count, done = done, xp = total, list = doneNames, t = GetTime() }
    return questCache
end

local function ItemCooldown(id)
    if C_Container and C_Container.GetItemCooldown then return C_Container.GetItemCooldown(id) end
    if GetItemCooldown then return GetItemCooldown(id) end
end

local function ItemCount(id)
    if C_Item and C_Item.GetItemCount then return C_Item.GetItemCount(id) or 0 end
    return GetItemCount and GetItemCount(id) or 0
end


------------------------------------------------------------
-- Tooltip and click wiring
------------------------------------------------------------
local function TipOwner(self)
    GameTooltip:SetOwner(self, "ANCHOR_NONE")
    GameTooltip:ClearAllPoints()
    GameTooltip:SetPoint("TOPLEFT", self, "BOTTOMLEFT", 0, -(XP_H + 4))
end

local function Wire(f)
    f:SetScript("OnEnter", function(self)
        if not self.tip then return end
        TipOwner(self)
        local ok, err = pcall(self.tip, self, GameTooltip)
        if not ok then GameTooltip:AddLine(tostring(err), 1, 0.2, 0.2) end
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)
    if not f.secure then
        f:SetScript("OnClick", function(self, button)
            if button == "RightButton" then TogglePanel() return end
            if self.click then
                local ok, err = pcall(self.click, self)
                if not ok then Print("|cffff2020" .. tostring(err) .. "|r") end
            end
        end)
    end
end

local function Hint(tt, text)
    tt:AddLine(" ")
    tt:AddLine(text, 0.6, 0.6, 0.6)
end

-- Guild
local fGuild = NewField("guild", "Interface\\Icons\\Spell_Holy_PrayerOfFortitude")
SkinIcon(fGuild.ib, barMasque)
fGuild.update = function()
    local on = GuildOnline()
    if not on then return C("9d9d9d", "No guild") end
    return C("20ff20", on) .. C("b0b0b0", " online")
end
fGuild.click = function()
    if ToggleGuildFrame then ToggleGuildFrame()
    elseif ToggleFriendsFrame then ToggleFriendsFrame(3) end
end
fGuild.tip = function(self, tt)
    RequestRoster()
    local on, total, list = GuildOnline()
    if not on then tt:AddLine("Not in a guild", 1, 1, 1) return end
    tt:AddDoubleLine(GetGuildInfo and GetGuildInfo("player") or "Guild", ("%d / %d online"):format(on, total),
        0.67, 0.83, 0.45, 1, 1, 1)
    for i, m in ipairs(list) do
        if i > 30 then tt:AddLine(("... and %d more"):format(#list - 30), 0.6, 0.6, 0.6) break end
        local cc = RAID_CLASS_COLORS and m.classFile and RAID_CLASS_COLORS[m.classFile]
        local r, g, b = 1, 1, 1
        if cc then r, g, b = cc.r, cc.g, cc.b end
        tt:AddDoubleLine(("%d  %s"):format(m.level or 0, m.name), m.zone or "", r, g, b, 0.7, 0.7, 0.7)
    end
    Hint(tt, "Click: guild window   Right-click: TonyTools settings")
end
Wire(fGuild)

-- Bags
local fBags = NewField("bags", "Interface\\Icons\\INV_Misc_Bag_08")
SkinIcon(fBags.ib, barMasque)
fBags.update = function()
    local free, total = BagSpace()
    if not free then return C("9d9d9d", "?") end
    local col = free <= 3 and "ff2020" or free <= 8 and "ffa020" or "ffffff"
    return C(col, free) .. C("b0b0b0", "/" .. total .. " free")
end
fBags.click = function()
    if ToggleAllBags then ToggleAllBags() elseif OpenAllBags then OpenAllBags() end
end
fBags.tip = function(self, tt)
    local free, total = BagSpace()
    tt:AddLine("Bags", 0.67, 0.83, 0.45)
    tt:AddDoubleLine("Free slots", ("%d of %d"):format(free or 0, total or 0), 1, 1, 1, 1, 1, 1)
    tt:AddLine("Quiver and ammo pouch not counted", 0.6, 0.6, 0.6)
    Hint(tt, "Click: open bags   Right-click: TonyTools settings")
end
Wire(fBags)

-- Gold: money this character carries
local loginMoney -- money at login, for the change this session
local fGold = NewField("gold", "Interface\\Icons\\INV_Misc_Coin_01")
SkinIcon(fGold.ib, barMasque)
fGold.update = function()
    return FormatMoney(GetMoney and GetMoney() or 0)
end
fGold.click = function()
    if ToggleAllBags then ToggleAllBags() elseif OpenAllBags then OpenAllBags() end
end
fGold.tip = function(self, tt)
    local money = GetMoney and GetMoney() or 0
    tt:AddLine("Gold", 0.67, 0.83, 0.45)
    tt:AddDoubleLine(UnitName("player") or "Carried", FormatMoney(money, true), 1, 1, 1, 1, 1, 1)
    local change = money - (loginMoney or money)
    if change > 0 then
        tt:AddDoubleLine("This session", C("20ff20", "+") .. FormatMoney(change, true), 0.8, 0.8, 0.8, 1, 1, 1)
    elseif change < 0 then
        tt:AddDoubleLine("This session", C("ff2020", "-") .. FormatMoney(-change, true), 0.8, 0.8, 0.8, 1, 1, 1)
    else
        tt:AddDoubleLine("This session", "no change", 0.8, 0.8, 0.8, 0.8, 0.8, 0.8)
    end
    Hint(tt, "Click: open bags   Right-click: TonyTools settings")
end
Wire(fGold)

-- Quests
local fQuests = NewField("quests", "Interface\\Icons\\INV_Misc_Book_08")
SkinIcon(fQuests.ib, barMasque)
fQuests.update = function()
    local q = questCache
    local max = QuestMax()
    local col = q.count >= max and "ff2020" or q.count >= max - 3 and "ffa020" or "ffffff"
    local s = C(col, q.count) .. C("b0b0b0", "/" .. max)
    if q.done > 0 then s = s .. C("ffc826", "  " .. q.done) end
    return s
end
fQuests.click = function()
    if ToggleQuestLog then ToggleQuestLog() elseif QuestLogFrame then
        if QuestLogFrame:IsShown() then HideUIPanel(QuestLogFrame) else ShowUIPanel(QuestLogFrame) end
    end
end
fQuests.tip = function(self, tt)
    local q = ScanQuests()
    tt:AddDoubleLine("Quests", ("%d / %d"):format(q.count, QuestMax()), 0.67, 0.83, 0.45, 1, 1, 1)
    if q.done > 0 then
        tt:AddLine(" ")
        tt:AddDoubleLine("Ready to hand in", Short(q.xp) .. " XP", 1, 0.78, 0.15, 1, 0.78, 0.15)
        for _, d in ipairs(q.list or {}) do
            tt:AddDoubleLine("  " .. d.title, d.xp > 0 and (Short(d.xp) .. " XP") or "", 1, 1, 1, 0.8, 0.8, 0.8)
        end
    end
    Hint(tt, "Click: quest log   Right-click: TonyTools settings")
end
Wire(fQuests)

-- Professions: one field each, created as needed
-- Spell that opens each profession's window. Gathering skills without a window open the
-- professions/skills page instead.
local PROF_SPELL = {
    ["Alchemy"] = "Alchemy", ["Blacksmithing"] = "Blacksmithing", ["Enchanting"] = "Enchanting",
    ["Engineering"] = "Engineering", ["Leatherworking"] = "Leatherworking", ["Tailoring"] = "Tailoring",
    ["First Aid"] = "First Aid", ["Cooking"] = "Cooking", ["Mining"] = "Smelting",
}

local function OpenSkillsPage()
    if ToggleProfessionsBook then ToggleProfessionsBook()
    elseif ToggleCharacter then ToggleCharacter("SkillFrame") end
end

-- Professions: one field on the bar; hovering it drops a panel down with every profession.
-- Each row is a secure button that casts the profession's spell to open its window.
-- Secure frames can't be shown or moved in combat, so in combat hovering shows a tooltip instead.
local fProfs, flyout
do
    local profRows = {}
    local ROW_H = BAR_H

    local function ProfColour(p)
        if p.canTrain then return "20ff20" end
        if p.rank >= p.max and p.max < 300 then return "ff8020" end
        return "ffd100"
    end

    fProfs = NewField("profs", "Interface\\Icons\\INV_Misc_Book_09")
    SkinIcon(fProfs.ib, barMasque)

    -- drop-down panel; lives on UIParent because its rows are secure
    flyout = CreateFrame("Frame", "TonyToolsProfFlyout", UIParent)
    flyout:SetFrameStrata("MEDIUM")
    flyout:SetFrameLevel((bar:GetFrameLevel() or 1) + 8)
    flyout:SetClampedToScreen(true)
    flyout:EnableMouse(true)
    flyout:Hide()

    local FLY_BG = { 0.06, 0.06, 0.08, 0.96 }
    local FLY_CUT = 8 -- 45-degree cut on the bottom corners, to match the bar
    local flyBg = flyout:CreateTexture(nil, "BACKGROUND")
    flyBg:SetPoint("TOPLEFT")
    flyBg:SetPoint("BOTTOMRIGHT", 0, FLY_CUT)
    flyBg:SetColorTexture(FLY_BG[1], FLY_BG[2], FLY_BG[3], FLY_BG[4])
    local flyFoot = flyout:CreateTexture(nil, "BACKGROUND")
    flyFoot:SetPoint("BOTTOMLEFT", FLY_CUT, 0)
    flyFoot:SetPoint("BOTTOMRIGHT", -FLY_CUT, 0)
    flyFoot:SetHeight(FLY_CUT)
    flyFoot:SetColorTexture(FLY_BG[1], FLY_BG[2], FLY_BG[3], FLY_BG[4])
    for i = 0, FLY_CUT - 1 do
        for _, side in ipairs({ "LEFT", "RIGHT" }) do
            local slice = flyout:CreateTexture(nil, "BACKGROUND")
            slice:SetSize(1, FLY_CUT - i)
            slice:SetPoint("TOP" .. side, flyBg, "BOTTOM" .. side, side == "LEFT" and i or -i, 0)
            slice:SetColorTexture(FLY_BG[1], FLY_BG[2], FLY_BG[3], FLY_BG[4])
            local edge = flyout:CreateTexture(nil, "BORDER")
            edge:SetSize(1, 1)
            edge:SetPoint("TOP" .. side, flyBg, "BOTTOM" .. side, side == "LEFT" and i or -i, -(FLY_CUT - i - 1))
            edge:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], ACCENT[4])
        end
    end
    local flyTop = flyout:CreateTexture(nil, "BORDER")
    flyTop:SetPoint("TOPLEFT"); flyTop:SetPoint("TOPRIGHT"); flyTop:SetHeight(1)
    flyTop:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], ACCENT[4])
    local flyBottom = flyout:CreateTexture(nil, "BORDER")
    flyBottom:SetPoint("BOTTOMLEFT", FLY_CUT, 0); flyBottom:SetPoint("BOTTOMRIGHT", -FLY_CUT, 0); flyBottom:SetHeight(1)
    flyBottom:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], ACCENT[4])
    for _, side in ipairs({ "LEFT", "RIGHT" }) do
        local e = flyout:CreateTexture(nil, "BORDER")
        e:SetPoint("TOP" .. side); e:SetPoint("BOTTOM" .. side, flyBg, "BOTTOM" .. side); e:SetWidth(1)
        e:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], ACCENT[4])
    end

    local function ProfRow(i)
        local r = profRows[i]
        if r then return r end
        r = CreateFrame("Button", "TonyToolsProfRow" .. i, flyout, "SecureActionButtonTemplate")
        r:SetHeight(ROW_H)
        r:RegisterForClicks("AnyUp", "AnyDown")
        local hl = r:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.07)

        local ib = CreateFrame("Button", nil, r)
        ib:SetSize(BAR_ICON, BAR_ICON)
        ib:SetPoint("LEFT", r, "LEFT", 8, 0)
        ib:EnableMouse(false)
        ib.icon = ib:CreateTexture(nil, "BACKGROUND")
        ib.icon:SetAllPoints()
        r.ib = ib
        SkinIcon(ib, barMasque)

        local function FS(size)
            local fs = r:CreateFontString(nil, "OVERLAY")
            fs:SetFont(BAR_FONT, size, "")
            fs:SetShadowOffset(1, -1)
            fs:SetShadowColor(0, 0, 0, 1)
            return fs
        end
        r.name = FS(BAR_FONT_SIZE)
        r.name:SetPoint("LEFT", ib, "RIGHT", 7, 0)
        r.status = FS(BAR_FONT_SIZE - 1)
        r.status:SetPoint("LEFT", r.name, "RIGHT", 8, 0)
        r.rank = FS(BAR_FONT_SIZE)
        r.rank:SetPoint("RIGHT", r, "RIGHT", -10, 0)
        r.rank:SetJustifyH("RIGHT")

        r:HookScript("OnClick", function(self, button, down)
            if down then return end
            if button == "RightButton" then TogglePanel()
            elseif not self.spell then OpenSkillsPage() end
        end)
        profRows[i] = r
        return r
    end

    -- Fill the rows and size the panel (out of combat only: the rows are secure)
    local function BuildFlyout()
        if InCombatLockdown() then return false end
        local width = 120
        for i, p in ipairs(profList) do
            local r = ProfRow(i)
            r.prof = p
            r.ib.icon:SetTexture(PROF_ICONS[p.name] or QUESTION)
            r.name:SetText(p.name)
            r.status:SetText(p.status or "")
            r.rank:SetText(C(ProfColour(p), p.rank) .. C("b0b0b0", "/" .. p.max))
            local spell = PROF_SPELL[p.name]
            r.spell = spell
            r:SetAttribute("type1", spell and "spell" or nil)
            r:SetAttribute("spell1", spell)
            local w = 8 + BAR_ICON + 7 + r.name:GetStringWidth() + 8 + r.status:GetStringWidth()
                + 16 + r.rank:GetStringWidth() + 10
            width = math.max(width, math.ceil(w))
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", flyout, "TOPLEFT", 0, -4 - (i - 1) * ROW_H)
            r:SetPoint("TOPRIGHT", flyout, "TOPRIGHT", 0, -4 - (i - 1) * ROW_H)
            r:Show()
        end
        for i = #profList + 1, #profRows do profRows[i]:Hide() end
        flyout:SetSize(width, 4 + #profList * ROW_H + 4 + FLY_CUT)
        return #profList > 0
    end

    -- open under the field; close shortly after the mouse leaves both
    local flyGrace = 0
    local function OpenFlyout()
        if not BuildFlyout() then return end
        flyout:ClearAllPoints()
        -- the bar is centred at the top, so the field's screen position is known from the layout
        flyout:SetPoint("TOPLEFT", UIParent, "TOP", fProfs.screenX or 0, -BAR_H)
        flyout:SetAlpha(0)
        flyout.fade = 0
        flyGrace = 0
        flyout:Show()
    end

    -- is the cursor over a frame? the frame method works on every client; the old global
    -- MouseIsOver helper isn't guaranteed on WoW Forever's modern UI
    local function Over(f)
        if f.IsMouseOver then return f:IsMouseOver() end
        if MouseIsOver then return MouseIsOver(f) end
        return false
    end

    local function CloseFlyout()
        if not InCombatLockdown() then flyout:Hide() end
    end

    flyout:SetScript("OnUpdate", function(self, elapsed)
        if self.fade then
            self.fade = self.fade + elapsed
            local a = math.min(1, self.fade / 0.12)
            self:SetAlpha(a)
            if a >= 1 then self.fade = nil end
        end
        local ok, over = pcall(function() return Over(fProfs) or Over(self) end)
        if ok and over then
            flyGrace = 0
        else
            -- if the check itself fails, close rather than stay stuck open
            flyGrace = flyGrace + elapsed
            if flyGrace > 0.25 then CloseFlyout() end
        end
    end)

    -- clicking anywhere outside the panel also closes it
    flyout:SetScript("OnShow", function(self)
        pcall(self.RegisterEvent, self, "GLOBAL_MOUSE_DOWN")
    end)
    flyout:SetScript("OnHide", function(self)
        pcall(self.UnregisterEvent, self, "GLOBAL_MOUSE_DOWN")
    end)
    flyout:SetScript("OnEvent", function(self, event)
        if event == "GLOBAL_MOUSE_DOWN" then
            local ok, over = pcall(function() return Over(fProfs) or Over(self) end)
            if not (ok and over) then CloseFlyout() end
        end
    end)

    fProfs.update = function(self)
        local n, train, trainIcon = #profList, 0, nil
        for _, p in ipairs(profList) do
            if p.canTrain then train = train + 1; trainIcon = trainIcon or PROF_ICONS[p.name] end
        end
        self.ib.icon:SetTexture(trainIcon or "Interface\\Icons\\INV_Misc_Book_09")
        if n == 0 then return C("9d9d9d", "No professions") end
        if train > 0 then return C("20ff20", train .. " to train") end
        return C("ffffff", n) .. C("b0b0b0", " professions")
    end
    fProfs.click = function() OpenSkillsPage() end
    fProfs.tip = function(self, tt) -- only used in combat, when the panel can't open
        tt:AddLine("Professions", 0.67, 0.83, 0.45)
        for _, p in ipairs(profList) do
            tt:AddDoubleLine(p.name .. ((p.status and p.status ~= "") and ("  " .. p.status) or ""),
                C(ProfColour(p), p.rank) .. C("b0b0b0", "/" .. p.max), 1, 1, 1, 1, 1, 1)
        end
        Hint(tt, "Out of combat: hover to open the list")
    end
    Wire(fProfs)
    fProfs:SetScript("OnEnter", function(self)
        if InCombatLockdown() then
            TipOwner(self)
            self.tip(self, GameTooltip)
            GameTooltip:Show()
        else
            OpenFlyout()
        end
    end)
end

-- Durability
local fDur = NewField("durability", "Interface\\Icons\\Trade_BlackSmithing")
SkinIcon(fDur.ib, barMasque)
fDur.update = function()
    local overall, lowest = GetDurability()
    if not overall then return C("9d9d9d", "-") end
    local s = C(DurColour(overall), math.floor(overall) .. "%")
    if lowest and lowest < overall - 0.5 then
        s = s .. C("9d9d9d", " (") .. C(DurColour(lowest), math.floor(lowest) .. "%") .. C("9d9d9d", ")")
    end
    return s
end
fDur.click = function()
    if ToggleCharacter then ToggleCharacter("PaperDollFrame") end
end
fDur.tip = function(self, tt)
    local overall, lowest = GetDurability()
    tt:AddLine("Durability", 0.67, 0.83, 0.45)
    if overall then
        tt:AddDoubleLine("Overall", math.floor(overall) .. "%", 1, 1, 1, 1, 1, 1)
        tt:AddDoubleLine("Most damaged item", math.floor(lowest or overall) .. "%", 1, 1, 1, 1, 1, 1)
    end
    for slot = 1, 19 do
        local c, m = GetInventoryItemDurability(slot)
        if c and m and m > 0 and c < m then
            local link = GetInventoryItemLink("player", slot)
            tt:AddDoubleLine("  " .. (link or ("slot " .. slot)), math.floor(c / m * 100) .. "%", 1, 1, 1, 0.8, 0.8, 0.8)
        end
    end
    Hint(tt, "Click: character   Right-click: TonyTools settings")
end
Wire(fDur)

-- Todo
local fTodo = NewField("todo", "Interface\\Icons\\INV_Misc_Note_01")
SkinIcon(fTodo.ib, barMasque)
fTodo.update = function()
    local n = db.todos and #db.todos or 0
    if n == 0 then return C("9d9d9d", "all done") end
    return C("ffffff", n) .. C("b0b0b0", " todo")
end
fTodo.click = function() ToggleTodo() end
fTodo.tip = function(self, tt)
    tt:AddLine("Todo", 0.67, 0.83, 0.45)
    if #db.todos == 0 then tt:AddLine("Nothing to do", 0.6, 0.6, 0.6) end
    for _, t in ipairs(db.todos) do tt:AddLine("- " .. t, 1, 1, 1) end
    Hint(tt, "Click: todo list   Right-click: TonyTools settings")
end
Wire(fTodo)

-- Ping: home (local) and world latency, with a little three-bar signal icon
------------------------------------------------------------
-- Hunter module: aspect icon, aspect/ammo/pet warnings and the ammo field on the bar.
-- Only built on a hunter. On every other class this block is skipped, so none of its
-- frames or functions exist and Hunter stays nil.
------------------------------------------------------------
if isHunter then
    -- Aspect icon: shows the aspect currently active
    local aspectFrame = CreateFrame("Button", "TonyToolsAspectIcon", UIParent)
    aspectFrame:SetSize(40, 40)
    aspectFrame:SetFrameStrata("MEDIUM")
    aspectFrame:SetMovable(true)
    aspectFrame:SetClampedToScreen(true)
    aspectFrame:RegisterForDrag("LeftButton")
    aspectFrame:SetScript("OnDragStart", aspectFrame.StartMoving)
    aspectFrame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, rp, x, y = self:GetPoint()
        db.aspectPoint = { p, rp, x, y }
    end)
    aspectFrame:Hide()

    local aspectBorder = aspectFrame:CreateTexture(nil, "BACKGROUND")
    aspectBorder:SetPoint("TOPLEFT", -2, 2)
    aspectBorder:SetPoint("BOTTOMRIGHT", 2, -2)
    aspectBorder:SetColorTexture(0, 0, 0, 0.9)

    local aspectTex = aspectFrame:CreateTexture(nil, "ARTWORK")
    aspectTex:SetAllPoints()
    aspectTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    -- red flash overlay (Cheetah in combat)
    local aspectFlash = aspectFrame:CreateTexture(nil, "OVERLAY")
    aspectFlash:SetAllPoints()
    aspectFlash:SetColorTexture(1, 0, 0, 1)
    aspectFlash:SetBlendMode("ADD")
    aspectFlash:SetAlpha(0)

    local flashing, flashT, recheckT = false, 0, 0
    local UpdateAspectIcon -- defined with the hunter checks
    aspectFrame:SetScript("OnUpdate", function(self, elapsed)
        -- re-check the aspect several times a second so the flash never sticks
        recheckT = recheckT + elapsed
        if recheckT >= 0.2 then
            recheckT = 0
            if db and UpdateAspectIcon then UpdateAspectIcon() end
        end
        if not flashing then return end
        flashT = flashT + elapsed
        local a = math.abs(math.sin(flashT * 5))
        aspectFlash:SetAlpha(0.15 + 0.6 * a)
        aspectBorder:SetColorTexture(0.4 + 0.6 * a, 0, 0, 1)
    end)

    local function SetFlashing(on)
        if on == flashing then return end
        flashing, flashT = on, 0
        if not on then aspectFlash:SetAlpha(0) end
    end

    local aspectLabel = aspectFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    aspectLabel:SetPoint("TOP", aspectFrame, "BOTTOM", 0, -3)

    local aspectCurrent -- name of the active aspect, for the tooltip
    aspectFrame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("|cffabd473TonyTools|r aspect")
        GameTooltip:AddLine(aspectCurrent or "No aspect active", 1, 1, 1)
        GameTooltip:AddLine("Drag to move. Lock in /tony.", 0.8, 0.8, 0.8)
        GameTooltip:Show()
    end)
    aspectFrame:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Masque skin for the aspect icon (its own group, "TonyTools > Aspect Icon")
    local aspectMasque = Masque and Masque:Group("TonyTools", "Aspect Icon")
    if aspectMasque then
        aspectFrame:SetNormalTexture("Interface\\Buttons\\UI-Quickslot2")
        aspectMasque:AddButton(aspectFrame, { Icon = aspectTex, Normal = aspectFrame:GetNormalTexture() })
        aspectBorder:SetAlpha(0) -- the skin draws the border
    end
    local aspectSkinSize

    -- Aspect checks
    -- Rank 1 IDs; names cover every rank
    local ASPECT_IDS = {
        13165, -- Hawk
        13163, -- Monkey
        5118,  -- Cheetah
        13159, -- Pack
        13161, -- Beast
        20043, -- Wild
    }
    local aspectNames = {}

    local function BuildAspectNames()
        for _, id in ipairs(ASPECT_IDS) do
            local n = SpellName(id)
            if n then aspectNames[n] = true end
        end
    end

    local function KnowsAnAspect()
        for _, id in ipairs(ASPECT_IDS) do
            if IsPlayerSpell(id) then return true end
        end
        return false
    end

    local function HasAspect()
        for i = 1, 40 do
            local name = BuffName("player", i)
            if not name then return false end
            if aspectNames[name] then return true end
        end
        return false
    end

    local CHEETAH, PACK = 5118, 13159
    local cheetahName, packName

    local function SpellIcon(id)
        if GetSpellTexture then return GetSpellTexture(id) end
        if C_Spell and C_Spell.GetSpellTexture then return C_Spell.GetSpellTexture(id) end
    end

    -- Last aspect cast, from UNIT_SPELLCAST_SUCCEEDED (backup for buff reads)
    local lastCast -- { name, icon, t }

    -- Diagnostic log saved to TonyToolsCharDB.aspectLog (read after /reload)
    local lastLogged
    local function AspectLog(msg)
        if msg == lastLogged then return end
        lastLogged = msg
        db.aspectLog = db.aspectLog or {}
        local log = db.aspectLog
        log[#log + 1] = (date and date("%H:%M:%S") or "") .. string.format(" t=%.1f ", GetTime and GetTime() or 0) .. msg
        while #log > 60 do table.remove(log, 1) end
    end

    -- Scan buffs for an aspect. Returns name, icon, spellId, scanOk
    local function ScanAspect()
        local ok, name, icon, spellId = pcall(function()
            for i = 1, 40 do
                local n, ic, id = BuffInfo("player", i)
                if not n then return nil end
                if aspectNames[n] or id == CHEETAH or id == PACK then return n, ic, id end
            end
        end)
        if not ok then return nil, nil, nil, false, name end -- name holds the error
        return name, icon, spellId, true
    end

    -- Active aspect: buff scan, overridden by a fresh cast if the buffs haven't caught up.
    -- The 5th value is true when the buffs couldn't be read and no cast is remembered, so the
    -- aspect is unknown (not "none"): the no-aspect warning then stays quiet.
    local function ActiveAspect()
        local name, icon, spellId, ok, err = ScanAspect()
        local src = "buffs"
        if not ok then
            src = "cast (buff read failed: " .. tostring(err) .. ")"
            if lastCast then
                name, icon, spellId = lastCast.name, lastCast.icon, nil
            else
                return nil, nil, nil, "unknown (buff read failed: " .. tostring(err) .. ")", true
            end
        elseif lastCast and GetTime and GetTime() - lastCast.t < 2 and lastCast.name ~= name then
            src = "cast (buffs said " .. tostring(name) .. ")"
            name, icon, spellId = lastCast.name, lastCast.icon, nil
        end
        return name, icon, spellId, src
    end

    local function DangerName(name, spellId)
        if spellId == CHEETAH or (name and name == cheetahName) then return "Cheetah" end
        if spellId == PACK or (name and name == packName) then return "Pack" end
    end

    local NO_ASPECT_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

    local UpdateAspectIconInner
    local aspectErrReported = false
    UpdateAspectIcon = function()
        local ok, err = pcall(UpdateAspectIconInner)
        if not ok then
            SetFlashing(false)
            if db then AspectLog("ERROR " .. tostring(err)) end
            if not aspectErrReported then
                aspectErrReported = true
                Print("|cffff2020aspect icon error:|r " .. tostring(err))
            end
        end
    end

    UpdateAspectIconInner = function()
        if not db.aspectIcon then SetFlashing(false); aspectFrame:Hide() return end
        cheetahName = cheetahName or SpellName(CHEETAH)
        packName = packName or SpellName(PACK)
        local size = db.aspectIconSize or 40
        if size ~= aspectSkinSize then
            aspectSkinSize = size
            aspectFrame:SetSize(size, size)
            if aspectMasque then aspectMasque:ReSkin(aspectFrame) end
        end
        local name, icon, spellId, src = ActiveAspect()
        aspectCurrent = name
        local inCombat = UnitAffectingCombat("player") and true or false
        if name then
            aspectTex:SetTexture(icon or NO_ASPECT_ICON)
            aspectTex:SetDesaturated(false)
            aspectTex:SetVertexColor(1, 1, 1)
            aspectBorder:SetColorTexture(0, 0, 0, 0.9)
            local which = db.cheetahFlash and inCombat and DangerName(name, spellId)
            SetFlashing(which and true or false)
            AspectLog(("aspect=%s id=%s via %s combat=%s flash=%s"):format(
                tostring(name), tostring(spellId), src, tostring(inCombat), tostring(which or false)))
            if which then
                aspectLabel:SetText("|cffff2020" .. which:upper() .. " IN COMBAT|r")
                if not aspectFrame.warned and db.sound then
                    PlaySound(SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959, "Master")
                end
                aspectFrame.warned = true
            else
                aspectFrame.warned = nil
                aspectLabel:SetText(db.locked and "" or "|cffabd473Aspect icon|r")
            end
            aspectFrame:Show()
        elseif KnowsAnAspect() or not db.locked then
            SetFlashing(false); aspectFrame.warned = nil
            AspectLog(("aspect=none via %s combat=%s"):format(src, tostring(inCombat)))
            -- no aspect up: red-edged question mark so it's obvious
            aspectTex:SetTexture(NO_ASPECT_ICON)
            aspectTex:SetDesaturated(true)
            aspectTex:SetVertexColor(0.8, 0.8, 0.8)
            aspectBorder:SetColorTexture(0.9, 0.1, 0.1, 0.9)
            aspectLabel:SetText(db.locked and "|cffff2020no aspect|r" or "|cffabd473Aspect icon|r")
            aspectFrame:Show()
        else
            SetFlashing(false)
            aspectFrame:Hide()
        end
    end

    local AMMO_SLOT, RANGED_SLOT = 0, 18

    -- Item class and subclass (class 2 = weapon, 6 = projectile)
    local function ItemTypes(id)
        local fn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
        if not fn or not id then return nil end
        local _, _, _, _, _, classID, subclassID = fn(id)
        return classID, subclassID
    end

    -- Which ammo the ranged weapon fires: bows (2) and crossbows (18) take arrows (projectile
    -- subclass 2), guns (3) take bullets (3). Thrown weapons and wands need none.
    local AMMO_FOR = { [2] = 2, [18] = 2, [3] = 3 }
    local AMMO_WORD = { [2] = "arrows", [3] = "bullets" }
    local WEAPON_WORD = { [2] = "bow", [18] = "crossbow", [3] = "gun" }

    -- Projectile subclass the equipped ranged weapon needs, and the weapon's subclass.
    -- nil: no ranged weapon, or one that needs no ammo. 0: can't tell (accept any ammo).
    local function NeededAmmo()
        local id = GetInventoryItemID("player", RANGED_SLOT)
        if not id then return nil end
        local class, sub = ItemTypes(id)
        if class == nil then return 0 end
        if class ~= 2 then return nil end
        return AMMO_FOR[sub], sub
    end

    -- "ok", "none" (nothing in the ammo slot) or "wrong" (arrows with a gun, bullets with a bow)
    local function EquippedAmmoFits(need)
        local id = GetInventoryItemID("player", AMMO_SLOT)
        if not id then return "none" end
        if need == 0 then return "ok" end
        local class, sub = ItemTypes(id)
        if class == nil or (class == 6 and sub == need) then return "ok" end
        return "wrong"
    end

    -- Total of the equipped ammo across all bags and the quiver. The ammo slot's own count can
    -- come up short on some clients, so take the larger of it and the item count for that ammo.
    local function AmmoCount()
        local id = GetInventoryItemID("player", AMMO_SLOT)
        if not id then return 0 end
        local slot = GetInventoryItemCount("player", AMMO_SLOT) or 0
        local items = 0
        if C_Item and C_Item.GetItemCount then items = C_Item.GetItemCount(id) or 0
        elseif GetItemCount then items = GetItemCount(id) or 0 end
        return math.max(slot, items)
    end

    local function AmmoWarning()
        local need, weapon = NeededAmmo()
        if not need then return nil end
        local fit = EquippedAmmoFits(need)
        local word = AMMO_WORD[need] and AMMO_WORD[need]:upper() or "AMMO"
        if fit == "none" then
            return ("|cffff2020NO %s EQUIPPED|r"):format(word)
        elseif fit == "wrong" then
            return ("|cffff2020WRONG AMMO: %s NEEDS %s|r"):format((WEAPON_WORD[weapon] or "weapon"):upper(), word)
        end
        local count = AmmoCount()
        if count <= db.ammoThreshold then
            local colour = count <= db.ammoThreshold / 2 and "ff2020" or "ffa020"
            return ("|cff%sLOW AMMO: %d left|r"):format(colour, count)
        end
    end

    local CALL_PET = 883

    local function PetWarning()
        if not IsPlayerSpell(CALL_PET) then return nil end -- no pet until level 10
        if not UnitExists("pet") then return "|cffff2020NO PET ACTIVE|r" end
        if UnitIsDead("pet") then return "|cffff2020PET IS DEAD|r" end
    end

    -- Pet health check, built in a function of its own (keeps the main chunk under Lua's
    -- 200-local limit). Gives back the check, the visual alert frame and the current mode.
    local PetLowHealth, petAlert, GetPetHealthMode, PetSound, PET_SOUNDS, PlayPetSound = (function()
        -- Sounds you can pick for the pet health warning (game sounds, so nothing to install)
        local PET_SOUNDS = {
            { name = "Raid warning", kit = "RAID_WARNING",          id = 8959 },
            { name = "Ready check",  kit = "READY_CHECK",           id = 8960 },
            { name = "Alarm clock",  kit = "ALARM_CLOCK_WARNING_3", id = 12889 },
            { name = "Whisper",      kit = "TELL_MESSAGE",          id = 3081 },
        }
        -- Plays the chosen sound on the Master channel. Keeps what happened for /tony petsound:
        -- PlaySound says whether the game will actually play it (no when sound is switched off).
        local lastPetSound
        local function PlayPetSound()
            local snd = PET_SOUNDS[db.petHealthSoundId or 1] or PET_SOUNDS[1]
            local id = (SOUNDKIT and SOUNDKIT[snd.kit]) or snd.id
            local ok, willPlay = pcall(PlaySound, id, "Master")
            lastPetSound = { at = date("%H:%M:%S"), name = snd.name, id = id,
                             result = not ok and ("error: " .. tostring(willPlay))
                                 or (willPlay == false and "the game would not play it") or "played" }
            return lastPetSound
        end
        local PET_SOUND_REPEAT = 4 -- seconds between repeats
        local petWasLow, petSoundAt = false, 0

        -- Pet health under the set percentage: the warning text, or nil

        -- Newer clients can hide health from addons ("secret" values): the addon can't read or
        -- compare it. Three ways to get at the pet's health, best first:
        --   "health"  UnitHealth / UnitHealthMax can be read: full warning, blink and sound.
        --   "percent" UnitHealthPercent can be read: the same.
        --   "visual"  both hidden: the game itself fades a "PET HEALTH LOW!" line in and out
        --             through a curve (below the threshold = visible). TonyTools never learns
        --             the number, so this mode has no blink, no sound and no exact percent.
        local function Hidden(v) return issecretvalue and v ~= nil and issecretvalue(v) end
        local petHealthMode = "none" -- shown by /tony pethealth

        -- the visual fallback: its own line just above the warnings
        local petAlert = CreateFrame("Frame", "TonyToolsPetAlert", UIParent)
        petAlert:SetSize(400, 30)
        petAlert:SetPoint("BOTTOM", warn, "TOP", 0, 2)
        petAlert:SetFrameStrata("HIGH")
        local petAlertText = petAlert:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
        petAlertText:SetPoint("CENTER")
        petAlertText:SetText("|cffff2020PET HEALTH LOW!|r")
        petAlert:Hide()
        local alertCurve, alertCurvePct

        -- Builds (once per threshold) a curve that maps health 0..1 to alpha: 1 below the
        -- threshold, 0 at or above it
        local function AlertCurve()
            local pct = db.petHealthPct or 33
            if alertCurve and alertCurvePct == pct then return alertCurve end
            if not (C_CurveUtil and C_CurveUtil.CreateCurve) then return nil end
            local c = C_CurveUtil.CreateCurve()
            if c.SetType and Enum and Enum.LuaCurveType and Enum.LuaCurveType.Step then
                c:SetType(Enum.LuaCurveType.Step)
            end
            local t = pct / 100
            c:AddPoint(0, 1)
            c:AddPoint(math.max(0, t - 0.0001), 1)
            c:AddPoint(t, 0)
            c:AddPoint(1, 0)
            alertCurve, alertCurvePct = c, pct
            return c
        end

        local function HidePetAlert() petAlert:Hide() end

        -- Pet health under the set percentage: the warning text, or nil. In "visual" mode it
        -- returns nil and drives the separate alert line instead.
        local function PetLowHealth()
            if not UnitExists("pet") or UnitIsDead("pet") then HidePetAlert() return nil end
            local frac
            local hp, max = UnitHealth("pet"), UnitHealthMax("pet")
            if not Hidden(hp) and not Hidden(max) then
                petHealthMode = "health"
                hp, max = hp or 0, max or 0
                if max <= 0 then HidePetAlert() return nil end
                frac = hp / max
            elseif UnitHealthPercent then
                local p = UnitHealthPercent("pet", true)
                if p ~= nil and not Hidden(p) then
                    petHealthMode = "percent"
                    frac = (p > 1) and p / 100 or p -- 0..1 on current clients; allow 0..100 too
                else
                    -- both hidden: let the game fade the alert line in and out
                    local curve = AlertCurve()
                    if not curve then
                        petHealthMode = "unavailable"
                        HidePetAlert()
                        error("the game hides your pet's health and has no way to show it", 0)
                    end
                    petHealthMode = "visual"
                    local alpha = UnitHealthPercent("pet", true, curve)
                    petAlert:Show()
                    petAlert:SetAlpha(alpha) -- the game accepts its hidden value here
                    return nil
                end
            else
                petHealthMode = "unavailable"
                HidePetAlert()
                error("the game hides your pet's health from addons here", 0)
            end
            HidePetAlert()
            local pct = frac * 100
            if pct >= (db.petHealthPct or 33) then return nil end
            return ("|cffff2020PET AT %d%% HEALTH!|r"):format(math.floor(pct + 0.5))
        end
        -- Plays the pet sound when the pet first drops below the threshold, and again every few
        -- seconds while it stays low if repeat is on. low = whether the warning is showing.
        local function PetSound(low)
            if low then
                local now = GetTime()
                if db.petHealthSound and (not petWasLow or (db.petHealthRepeat and now - petSoundAt >= PET_SOUND_REPEAT)) then
                    PlayPetSound()
                    petSoundAt = now
                end
            end
            petWasLow = low and true or false
        end

        Hunter.LastPetSound = function() return lastPetSound end
        return PetLowHealth, petAlert, function() return petHealthMode end, PetSound, PET_SOUNDS, PlayPetSound
    end)()

    -- Ammo field: count of the equipped ammo, coloured against the low-ammo warning threshold
    local fAmmo, UpdateAmmo
    do
        local DEFAULT_ICON = "Interface\\Icons\\INV_Ammo_Arrow_02"
        local TYPE_ICON = { [2] = DEFAULT_ICON, [3] = "Interface\\Icons\\INV_Ammo_Bullet_02" }
        fAmmo = NewField("ammo", DEFAULT_ICON)
        SkinIcon(fAmmo.ib, barMasque)

        -- nil when the field shouldn't show (no ranged weapon, or a thrown weapon or wand);
        -- "none" or "wrong" when the ammo slot is empty or holds the wrong kind; else the count
        local function AmmoState()
            local need = NeededAmmo()
            if not need then return nil end
            local fit = EquippedAmmoFits(need)
            if fit ~= "ok" then return fit end
            return AmmoCount()
        end
        fAmmo.wanted = function() return AmmoState() ~= nil end

        -- every ammo type in the bags (item class 6 = projectile), by item ID
        local stock = {} -- { [itemID] = { count, sub } }
        local function ItemClass(id)
            return (ItemTypes(id))
        end
        local function ScanAmmo()
            wipe(stock)
            local numSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
            if not numSlots then return end
            for bag = 0, 4 do
                for slot = 1, numSlots(bag) or 0 do
                    local id, count
                    if C_Container and C_Container.GetContainerItemInfo then
                        local info = C_Container.GetContainerItemInfo(bag, slot)
                        if info then id, count = info.itemID, info.stackCount end
                    elseif GetContainerItemInfo then
                        local _, c, _, _, _, _, _, _, _, itemID = GetContainerItemInfo(bag, slot)
                        id, count = itemID, c
                    end
                    if id and ItemClass(id) == 6 then
                        local e = stock[id] or { count = 0, sub = select(2, ItemTypes(id)) }
                        e.count = e.count + (count or 0)
                        stock[id] = e
                    end
                end
            end
        end
        fAmmo.scan = function() pcall(ScanAmmo) end

        -- does this ammo fit the weapon? (need 0: can't tell, so yes)
        local function Fits(e, need) return need == 0 or e.sub == nil or e.sub == need end

        -- ammo in the bags that the weapon can fire, other than the equipped kind
        local function OtherAmmo()
            local equipped = GetInventoryItemID("player", AMMO_SLOT)
            local need = NeededAmmo()
            local n = 0
            for id, e in pairs(stock) do
                if id ~= equipped and Fits(e, need) then n = n + e.count end
            end
            return n
        end

        fAmmo.update = function(self)
            local n = AmmoState()
            local need = NeededAmmo()
            if n == "none" or n == "wrong" then
                self.ib.icon:SetTexture(TYPE_ICON[need] or DEFAULT_ICON)
            else
                self.ib.icon:SetTexture(GetInventoryItemTexture("player", AMMO_SLOT) or TYPE_ICON[need] or DEFAULT_ICON)
            end
            if n == nil then return "" end
            if n == "none" then
                return C("ff2020", AMMO_WORD[need] and ("No " .. AMMO_WORD[need]) or "No ammo")
            end
            if n == "wrong" then return C("ff2020", "Wrong ammo") end
            local th = db.ammoThreshold or 200
            local col = n <= th / 2 and "ff2020" or n <= th and "ffa020" or "ffffff"
            local other = OtherAmmo()
            return C(col, n) .. (other > 0 and C("9d9d9d", " +" .. other) or "")
        end
        fAmmo.click = function()
            if ToggleAllBags then ToggleAllBags() elseif OpenAllBags then OpenAllBags() end
        end
        fAmmo.tip = function(self, tt)
            local n = AmmoState()
            local need, weapon = NeededAmmo()
            local word = AMMO_WORD[need] or "ammo"
            if type(n) == "number" and tt.SetInventoryItem then
                tt:SetInventoryItem("player", AMMO_SLOT)
                tt:AddLine(" ")
            else
                tt:AddLine("Ammo", 0.67, 0.83, 0.45)
            end
            if n == "none" then
                tt:AddLine("No " .. word .. " equipped", 1, 0.13, 0.13)
            elseif n == "wrong" then
                tt:AddLine(("Your %s needs %s"):format(WEAPON_WORD[weapon] or "weapon", word), 1, 0.13, 0.13)
            elseif n then
                tt:AddDoubleLine("Equipped " .. word .. ", all bags", n, 1, 1, 1, 1, 1, 1)
            end
            ScanAmmo()
            local equipped = GetInventoryItemID("player", AMMO_SLOT)
            local any, unusable = false, 0
            for id, e in pairs(stock) do
                if not Fits(e, need) then
                    unusable = unusable + e.count
                elseif id ~= equipped then
                    if not any then
                        tt:AddLine(" ")
                        tt:AddLine((type(n) == "number" and "Other " or "") .. word:gsub("^%l", string.upper) .. " in your bags", 0.67, 0.83, 0.45)
                        any = true
                    end
                    local name = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id))
                        or (GetItemInfo and GetItemInfo(id)) or ("item " .. id)
                    tt:AddDoubleLine("  " .. name, e.count, 1, 1, 1, 0.8, 0.8, 0.8)
                end
            end
            if any and type(n) ~= "number" then
                tt:AddLine("Right-click them in your bags to equip", 0.6, 0.6, 0.6)
            end
            if unusable > 0 and AMMO_WORD[need] then
                local otherWord = need == 2 and "Bullets" or "Arrows"
                tt:AddDoubleLine(otherWord .. " carried (can't use with a " .. (WEAPON_WORD[weapon] or "weapon") .. ")",
                    unusable, 0.6, 0.6, 0.6, 0.6, 0.6, 0.6)
            end
            tt:AddDoubleLine("Warning at", db.ammoThreshold or 200, 0.8, 0.8, 0.8, 0.8, 0.8, 0.8)
            Hint(tt, "Click: open bags   Right-click: TonyTools settings")
        end
        Wire(fAmmo)

        -- ammo goes down with every shot: check each second, re-fit the bar when the field
        -- appears/disappears or its text changes width
        UpdateAmmo = function()
            if not db or not db.bar or not db.barAmmo then return end
            local want = fAmmo.wanted()
            if want ~= (fAmmo:IsShown() and true or false) then RefreshBar() return end
            if not want then return end
            local before = fAmmo.text:GetStringWidth()
            fAmmo.text:SetText(fAmmo.update(fAmmo))
            if math.abs(fAmmo.text:GetStringWidth() - before) >= 1 then RefreshBar() end
        end
    end

    local KnowsTrueshot, HasTrueshot = (function()
        -- Trueshot Aura (Marksmanship talent): all ranks, and the name as a fallback
        local TRUESHOT_IDS = { 19506, 20905, 20906 }
        local trueshotName
        local function KnowsTrueshot()
            for _, id in ipairs(TRUESHOT_IDS) do
                if IsPlayerSpell(id) then return true end
            end
            return false
        end
        local function HasTrueshot()
            trueshotName = trueshotName or SpellName(TRUESHOT_IDS[1])
            for i = 1, 40 do
                local name, _, spellId = BuffInfo("player", i)
                if not name then break end
                if name == trueshotName then return true end
                for _, id in ipairs(TRUESHOT_IDS) do
                    if spellId == id then return true end
                end
            end
            return false
        end
        return KnowsTrueshot, HasTrueshot
    end)()

    -- What the rest of the addon may call
    Hunter.aspectFrame = aspectFrame
    Hunter.UpdateAspectIcon = UpdateAspectIcon
    Hunter.BuildAspectNames = BuildAspectNames
    Hunter.fAmmo = fAmmo
    Hunter.UpdateAmmo = UpdateAmmo

    -- Adds the hunter warnings (no aspect, low ammo, pet) to the list on screen
    Hunter.Warnings = function(msgs)
        -- Cheetah or Pack on in combat: dazed when hit, so it goes to the top and blinks
        Try("cheetah/pack", function()
            if db.cheetahWarn and UnitAffectingCombat("player") then
                cheetahName = cheetahName or SpellName(CHEETAH)
                packName = packName or SpellName(PACK)
                local name, _, spellId = ActiveAspect()
                local which = name and DangerName(name, spellId)
                if which then
                    table.insert(msgs, 1, "|cffff2020" .. which:upper() .. " IN COMBAT!|r")
                    msgs.danger = true
                end
            end
        end)
        -- Trueshot Aura missing (in and out of combat, unless set to combat only)
        Try("trueshot", function()
            if db.trueshot and (not db.trueshotCombatOnly or UnitAffectingCombat("player"))
                and KnowsTrueshot() and not HasTrueshot() then
                msgs[#msgs + 1] = "|cffffd100TRUESHOT AURA MISSING|r"
            end
        end)
        Try("no aspect", function()
            if db.aspect and KnowsAnAspect() and (not db.aspectCombatOnly or InCombatLockdown()) then
                local name, _, _, _, unknown = ActiveAspect()
                if not name and not unknown then
                    msgs[#msgs + 1] = "|cffff2020NO ASPECT ACTIVE|r"
                end
            end
        end)
        Try("ammo", function()
            if db.ammo then
                local w = AmmoWarning()
                if w then msgs[#msgs + 1] = w end
            end
        end)
        Try("pet", function()
            if db.pet then
                local w = PetWarning()
                if w then msgs[#msgs + 1] = w end
            end
        end)
        -- pet health low: urgent, so it goes to the top and blinks, with its own sound
        if not db.petHealth then petAlert:Hide() end
        local low = db.petHealth and Try("pet health", PetLowHealth)
        if low then
            table.insert(msgs, 1, low)
            msgs.danger = true
        end
        PetSound(low)
    end

    -- Remembers the last aspect cast (UNIT_SPELLCAST_SUCCEEDED)
    Hunter.OnSpellCast = function(spellId)
        local name = spellId and SpellName(spellId)
        if name and aspectNames[name] then
            lastCast = { name = name, icon = SpellIcon(spellId), t = GetTime() }
            AspectLog("cast " .. name .. " (" .. tostring(spellId) .. ")")
        end
    end

    -- How the pet's health is being read (for /tony pethealth), and the visual alert frame
    Hunter.PetHealthMode = GetPetHealthMode
    Hunter.petAlert = petAlert

    -- Pet health sound: the list, and playing the chosen one (settings window, /tony petsound)
    Hunter.PET_SOUNDS = PET_SOUNDS
    Hunter.PlayPetSound = PlayPetSound

    -- For /tony buffs
    Hunter.IsAspect = function(name) return aspectNames[name] end
    Hunter.FlashState = function() return flashing, cheetahName, packName end
end

local fPing, UpdatePing
do
    local function PingColour(ms)
        if ms < 100 then return "20ff20", 0.13, 1, 0.13 end
        if ms < 250 then return "ffd100", 1, 0.82, 0 end
        return "ff2020", 1, 0.13, 0.13
    end

    fPing = NewField("ping", nil)
    fPing.ib.icon:Hide() -- drawn as signal bars instead of an icon texture
    local bars = {}
    local BW, GAP = math.floor(BAR_ICON / 4), math.max(1, math.floor(BAR_ICON / 10))
    for i = 1, 3 do
        local b = fPing.ib:CreateTexture(nil, "ARTWORK")
        b:SetSize(BW, math.floor(BAR_ICON * (0.3 + 0.35 * (i - 1))))
        b:SetPoint("BOTTOMLEFT", fPing.ib, "BOTTOMLEFT", (i - 1) * (BW + GAP) + 1, 1)
        bars[i] = b
    end

    local function NetStats()
        if not GetNetStats then return nil end
        local inKB, outKB, home, world = GetNetStats()
        return home or 0, world or home or 0, inKB or 0, outKB or 0
    end

    fPing.update = function()
        local home, world = NetStats()
        if not home then return C("9d9d9d", "?") end
        -- signal bars follow the worse of the two
        local worst = math.max(home, world)
        local lit = worst < 100 and 3 or worst < 250 and 2 or 1
        local _, r, g, b = PingColour(worst)
        for i, bar in ipairs(bars) do
            if i <= lit then bar:SetColorTexture(r, g, b, 1) else bar:SetColorTexture(0.35, 0.35, 0.35, 0.8) end
        end
        return C((PingColour(home)), home) .. C("b0b0b0", " / ") .. C((PingColour(world)), world) .. C("b0b0b0", " ms")
    end
    fPing.tip = function(self, tt)
        local home, world, inKB, outKB = NetStats()
        tt:AddLine("Latency", 0.67, 0.83, 0.45)
        if home then
            tt:AddDoubleLine("Home (local)", home .. " ms", 1, 1, 1, 1, 1, 1)
            tt:AddDoubleLine("World", world .. " ms", 1, 1, 1, 1, 1, 1)
            tt:AddDoubleLine("Bandwidth in / out", ("%.2f / %.2f KB/s"):format(inKB, outKB), 0.8, 0.8, 0.8, 0.8, 0.8, 0.8)
        end
        if GetFramerate then tt:AddDoubleLine("Framerate", ("%.0f fps"):format(GetFramerate()), 0.8, 0.8, 0.8, 0.8, 0.8, 0.8) end
        tt:AddLine("Home: you to your realm's chat/login server. World: you to the game world.", 0.6, 0.6, 0.6, true)
        Hint(tt, "Right-click: TonyTools settings")
    end
    Wire(fPing)

    -- the game refreshes latency about every 30s; check each second and re-fit the bar if the text width changes
    UpdatePing = function()
        if not db or not db.bar or not db.barPing or not fPing:IsShown() then return end
        local before = fPing.text:GetStringWidth()
        fPing.text:SetText(fPing.update(fPing))
        if math.abs(fPing.text:GetStringWidth() - before) >= 1 then RefreshBar() end
    end
end

-- Hearthstone: secure button (click uses it), pinned to the right end of the bar
local fHearth = NewField("hearth", "Interface\\Icons\\INV_Misc_Rune_01", true)
fHearth:SetAttribute("type1", "item") -- left-click only; right-click opens settings below
fHearth:SetAttribute("item", "item:" .. HEARTH)
fHearth:HookScript("OnClick", function(_, button, down)
    if button == "RightButton" and not down then TogglePanel() end
end)
fHearth.ib.cd = CreateFrame("Cooldown", nil, fHearth.ib, "CooldownFrameTemplate")
fHearth.ib.cd:SetAllPoints()
if fHearth.ib.cd.SetHideCountdownNumbers then fHearth.ib.cd:SetHideCountdownNumbers(true) end
SkinIcon(fHearth.ib, barMasque)
-- Ready: just the lit icon. On cooldown (or no Hearthstone): greyed icon, plus the timer.
local HEARTH_W = 8 + BAR_ICON + 6 + math.ceil(BAR_FONT_SIZE * 3) + 10 -- icon with room for "59:59"
local HEARTH_ICON_W = 8 + BAR_ICON + 8 -- icon only, same space on both sides
fHearth.wide = false -- true while the timer is showing
fHearth:SetWidth(HEARTH_ICON_W)
fHearth.div:Hide() -- the field before it draws the divider
fHearth:Hide()
fHearth.tip = function(self, tt)
    if tt.SetItemByID then tt:SetItemByID(HEARTH) else tt:AddLine("Hearthstone", 1, 1, 1) end
    if GetBindLocation then tt:AddDoubleLine("Bound to", GetBindLocation() or "?", 0.67, 0.83, 0.45, 1, 1, 1) end
    Hint(tt, "Click: use Hearthstone   Right-click: TonyTools settings")
end
Wire(fHearth)

local function UpdateHearth()
    if not db or not db.bar or not db.barHearth then return end
    local f = fHearth
    if ItemCount(HEARTH) == 0 then
        f.text:SetText(C("9d9d9d", "None"))
        f.ib.icon:SetDesaturated(true)
        f.wide = true
        return
    end
    local start, dur = ItemCooldown(HEARTH)
    local rem = (start and dur and start > 0 and dur > 1.5) and (start + dur - GetTime()) or 0
    if rem > 0 then
        f.text:SetText(C("ffa020", FormatTime(rem)))
        f.ib.icon:SetDesaturated(true)
        f.wide = true
        if f.cdStart ~= start then
            f.cdStart = start
            f.ib.cd:SetCooldown(start, dur)
        end
    else
        f.text:SetText("")
        f.ib.icon:SetDesaturated(false)
        f.wide = false
        if f.cdStart then
            f.cdStart = nil
            if f.ib.cd.Clear then f.ib.cd:Clear() else f.ib.cd:SetCooldown(0, 0) end
        end
    end
end

-- Hearthstone refresh from the ticker and cooldown events: re-fit the bar when the timer
-- appears or goes away
local function TickHearth()
    local was = fHearth.wide
    UpdateHearth()
    if fHearth.wide ~= was then RefreshBar() end
end

-- Watched reputation (the faction you ticked "Show as experience bar" on).
-- Returns { name, standing, min, max, value, paragon } or nil when nothing is watched.
local STANDING_NAMES = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }
local STANDING_COLOURS = {
    { 0.80, 0.13, 0.13 }, { 1.00, 0.00, 0.00 }, { 0.93, 0.40, 0.13 }, { 1.00, 1.00, 0.00 },
    { 0.00, 0.80, 0.00 }, { 0.00, 0.70, 0.40 }, { 0.00, 0.60, 0.80 }, { 0.60, 0.30, 1.00 },
}
local function WatchedRep()
    if C_Reputation and C_Reputation.GetWatchedFactionData then
        local ok, d = pcall(C_Reputation.GetWatchedFactionData)
        if ok and d and d.name then
            return { name = d.name, standing = d.reaction, min = d.currentReactionThreshold or 0,
                     max = d.nextReactionThreshold or 0, value = d.currentStanding or 0 }
        end
    end
    if GetWatchedFactionInfo then
        local name, standing, min, max, value = GetWatchedFactionInfo()
        if name then return { name = name, standing = standing, min = min or 0, max = max or 0, value = value or 0 } end
    end
end

local function StandingName(id)
    return (id and _G["FACTION_STANDING_LABEL" .. id]) or STANDING_NAMES[id or 4] or "?"
end

local function StandingColour(id)
    local c = FACTION_BAR_COLORS and id and FACTION_BAR_COLORS[id]
    if c then return c.r, c.g, c.b end
    c = STANDING_COLOURS[id or 4] or STANDING_COLOURS[4]
    return c[1], c[2], c[3]
end

-- What the thin bar under the data bar shows: "xp", "rep", or nil (hidden)
local function StripMode()
    if not db or not db.bar or not db.xpBar then return nil end
    if not AtMaxLevel() then return "xp" end
    if db.repAtMax and WatchedRep() then return "rep" end
    return nil
end

-- Reputation bar fill (a layer of its own so it gets the standing's colour)
local repFill = xp:CreateTexture(nil, "ARTWORK", nil, 2)
repFill:SetPoint("TOPLEFT"); repFill:SetPoint("BOTTOMLEFT")
repFill:SetWidth(1)
repFill:Hide()
local repStanding -- standing the fill was last coloured for

-- XP bar values (or reputation at max level)
local function UpdateXP()
    local mode = StripMode()
    if not mode then xp:Hide(); UpdateBorder() return end
    xp:Show(); UpdateBorder() -- the border takes in the strip only while it shows
    local w = xp:GetWidth() -- the strip runs the full width of the bar
    if w <= 0 then return end
    for i, t in ipairs(xpTicks) do
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", xp, "TOPLEFT", w * i / 20, 0)
        t:SetPoint("BOTTOMLEFT", xp, "BOTTOMLEFT", w * i / 20, 0)
    end
    if mode == "rep" then
        for _, t in ipairs({ xpFill, xpRested, xpQuest }) do t:Hide(); t.cap:Hide() end
        local r = WatchedRep()
        local span = r.max - r.min
        local frac = span > 0 and math.max(0, math.min(1, (r.value - r.min) / span)) or 1 -- Exalted: full
        if repStanding ~= r.standing then
            repStanding = r.standing
            local cr, cg, cb = StandingColour(r.standing)
            Gradient(repFill, cr * 0.6, cg * 0.6, cb * 0.6, 1, cr, cg, cb, 1)
        end
        local px = frac * w
        if px < 1 then repFill:Hide() return end
        repFill:ClearAllPoints()
        repFill:SetPoint("TOPLEFT", xp, "TOPLEFT", 0, 0)
        repFill:SetPoint("BOTTOMLEFT", xp, "BOTTOMLEFT", 0, 0)
        repFill:SetWidth(px)
        repFill:Show()
        return
    end
    repFill:Hide()
    local cur, max = UnitXP("player"), UnitXPMax("player")
    if not max or max == 0 then return end
    local rested = GetXPExhaustion and GetXPExhaustion() or 0
    local quest = questCache.xp or 0
    local function Set(tex, from, to)
        from, to = math.min(from, max), math.min(to, max)
        local px = (to - from) / max * w
        if px < 1 then tex:Hide(); tex.cap:Hide() return end
        local x0 = from / max * w
        tex:ClearAllPoints()
        tex:SetPoint("TOPLEFT", xp, "TOPLEFT", x0, 0)
        tex:SetPoint("BOTTOMLEFT", xp, "BOTTOMLEFT", x0, 0)
        tex:SetWidth(px)
        tex:Show()
        -- end line, unless the part runs to the end of the bar
        if to < max and px >= 3 then
            tex.cap:ClearAllPoints()
            tex.cap:SetPoint("TOPLEFT", xp, "TOPLEFT", x0 + px - 1, 0)
            tex.cap:SetPoint("BOTTOMLEFT", xp, "BOTTOMLEFT", x0 + px - 1, 0)
            tex.cap:Show()
        else
            tex.cap:Hide()
        end
    end
    -- side by side: XP, then quest XP to hand in, then rested after that
    Set(xpFill, 0, cur)
    Set(xpQuest, cur, cur + quest)
    Set(xpRested, cur + quest, cur + quest + rested)
end

xp:SetScript("OnSizeChanged", function() UpdateXP() end)
xp:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_NONE")
    GameTooltip:ClearAllPoints()
    GameTooltip:SetPoint("TOP", self, "BOTTOM", 0, -4)
    if StripMode() == "rep" then
        local r = WatchedRep()
        local cr, cg, cb = StandingColour(r.standing)
        local span = r.max - r.min
        GameTooltip:AddDoubleLine(r.name, StandingName(r.standing), 0.67, 0.83, 0.45, cr, cg, cb)
        if span > 0 then
            local have = r.value - r.min
            GameTooltip:AddDoubleLine("Progress", ("%s / %s  (%.1f%%)"):format(Short(have), Short(span), have / span * 100),
                1, 1, 1, 1, 1, 1)
            local nextName = r.standing and r.standing < 8 and StandingName(r.standing + 1)
            if nextName then
                GameTooltip:AddDoubleLine("To " .. nextName, Short(r.max - r.value), 1, 1, 1, 1, 1, 1)
            end
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Pick the faction in the Reputation tab: \"Show as Experience Bar\"", 0.6, 0.6, 0.6)
        GameTooltip:Show()
        return
    end
    local cur, max = UnitXP("player"), UnitXPMax("player")
    local rested = GetXPExhaustion and GetXPExhaustion() or 0
    local q = questCache
    GameTooltip:AddDoubleLine("Level " .. UnitLevel("player"), ("%s / %s  (%.1f%%)"):format(Short(cur), Short(max), cur / max * 100),
        0.67, 0.83, 0.45, 1, 1, 1)
    GameTooltip:AddDoubleLine("To level", Short(max - cur), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine("|cffa84df2XP|r", Short(cur), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine("|cff339effRested|r", rested > 0 and ("%s  (%.0f%% of level)"):format(Short(rested), rested / max * 100) or "none",
        1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine("|cffffc20dCompleted quests|r", q.done > 0 and ("%s from %d quest%s"):format(Short(q.xp), q.done, q.done == 1 and "" or "s") or "none",
        1, 1, 1, 1, 1, 1)
    if q.xp > 0 and cur + q.xp >= max then
        GameTooltip:AddLine("Handing in your quests will level you up!", 0.2, 1, 0.2)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Bar: |cffa84df2XP|r, then |cffffc20dquests to hand in|r, then |cff339effrested|r", 0.7, 0.7, 0.7)
    GameTooltip:Show()
end)
xp:SetScript("OnLeave", function() GameTooltip:Hide() end)

------------------------------------------------------------
-- Layout, visibility and making room at the top of the screen
------------------------------------------------------------
-- Fields are laid out left to right, Hearthstone last, and the bar is sized to fit
-- and centred. The Hearthstone is secure, so the layout only moves out of combat;
-- in combat the text keeps updating and the layout catches up afterwards.
local laidOut = false
local MakeRoom -- defined below; RefreshBar calls it when the bar's scale changes
RefreshBar = function()
    if not db or not db.bar then return end
    local order = {}
    local function Add(f, on)
        if not on then f.want = false return end
        f.want = true
        f.text:SetText(f.update(f))
        order[#order + 1] = f
    end
    Add(fGuild, db.barGuild)
    Add(fBags, db.barBags)
    Add(fGold, db.barGold)
    local fAmmo = Hunter and Hunter.fAmmo -- hunters only
    if fAmmo then Add(fAmmo, db.barAmmo and fAmmo.wanted()) end
    Add(fQuests, db.barQuests)
    Add(fProfs, db.profs and not AllProfsMaxed()) -- hidden once every profession is at 300
    Add(fDur, db.barDurability and GetDurability() ~= nil)
    Add(fTodo, db.barTodo)
    Add(fPing, db.barPing)
    UpdateHearth()
    UpdateXP()

    if InCombatLockdown() then return end -- the layout catches up when combat ends

    for _, f in ipairs({ fGuild, fBags, fGold, fQuests, fProfs, fDur, fTodo, fPing }) do
        if not f.want then f:Hide() end
    end
    if fAmmo and not fAmmo.want then fAmmo:Hide() end
    if not fProfs.want then flyout:Hide() end

    local hearth = db.barHearth
    local total = 0
    for i, f in ipairs(order) do
        local w = 8 + BAR_ICON + 6 + math.ceil(f.text:GetStringWidth()) + 12
        f:SetWidth(w)
        total = total + w
        if i == #order and not hearth then f.div:Hide() else f.div:Show() end
    end
    local hearthW = fHearth.wide and HEARTH_W or HEARTH_ICON_W
    if hearth then total = total + hearthW end
    total = math.max(total, 40) + 2 * PAD -- a little space at each end
    bar:SetWidth(total)

    -- Scale: the setting, made smaller still if the bar would be wider than the screen.
    -- The Hearthstone and profession list sit on UIParent but use the bar's scale, so the
    -- offsets below line up with the bar.
    local scale = db.scale or 1
    local screenW = UIParent:GetWidth() or 0
    if screenW > 0 and total * scale > screenW - 8 then scale = (screenW - 8) / total end
    local scaleChanged = math.abs(scale - (bar:GetScale() or 1)) > 0.001
    if scaleChanged then
        bar:SetScale(scale); fHearth:SetScale(scale); flyout:SetScale(scale)
    end

    local x = PAD
    for _, f in ipairs(order) do
        f:ClearAllPoints()
        if f.secure then
            -- secure buttons can't anchor to the bar (it would become protected), so place them
            -- on UIParent at the same spot; the bar is centred at the top
            f:SetPoint("LEFT", UIParent, "TOP", -total / 2 + x, -BAR_H / 2)
        else
            f:SetPoint("LEFT", bar, "LEFT", x, 0)
        end
        f.screenX = -total / 2 + x -- left edge relative to the top centre of the screen
        f:Show()
        x = x + f:GetWidth()
    end
    fHearth:SetWidth(hearthW)
    fHearth:ClearAllPoints()
    fHearth:SetPoint("LEFT", UIParent, "TOP", -total / 2 + x, -BAR_H / 2)
    if hearth then fHearth:Show() else fHearth:Hide() end
    laidOut = true
    if scaleChanged then MakeRoom() end -- the bar's height on screen changed
end

-- Nudge frames anchored to the top of the screen down so the bar doesn't cover them
local shifted = {} -- frame -> original y offset
local function RoomFor(frame, on)
    if not frame or not frame.GetPoint then return end
    local p, rel, rp, x, y = frame:GetPoint(1)
    if not p then return end
    -- the bar's height, converted into the frame's own scale
    local room = (BAR_H + (StripMode() and XP_H or 0)) * bar:GetEffectiveScale() / frame:GetEffectiveScale()
    if on then
        if (rel == nil or rel == UIParent) and p:find("TOP") then
            local base = shifted[frame]
            if base == nil then base = y or 0; shifted[frame] = base end
            if math.abs((y or 0) - (base - room)) > 0.5 then
                frame:ClearAllPoints()
                frame:SetPoint(p, UIParent, rp, x, base - room)
            end
        end
    elseif shifted[frame] ~= nil then
        frame:ClearAllPoints()
        frame:SetPoint(p, rel or UIParent, rp, x, shifted[frame])
        shifted[frame] = nil
    end
end

-- The bar sits centred, so the minimap is clear; your buffs (top right) can run under it
MakeRoom = function()
    if InCombatLockdown() then return end
    pcall(RoomFor, BuffFrame, db.bar and db.barPush)
end


-- Blizzard's XP bar. WoW Forever uses the modern UI: the XP bar lives in MainStatusTrackingBarContainer
-- (a watched reputation goes to SecondaryStatusTrackingBarContainer and is left alone). Older names are
-- included in case the client has them. Hidden the way Bartender hides Blizzard frames: HideBase where
-- Edit Mode overrides Hide (avoids taint), then parented to a hidden frame so nothing shows it again.
-- Turning the option back off needs a /reload to bring the bar back.
local blizzHider = CreateFrame("Frame")
blizzHider:Hide()
local blizzXPHidden = false
local function ApplyBlizzXP()
    if not db.hideBlizzXP or blizzXPHidden or InCombatLockdown() then return end
    for _, name in ipairs({ "MainStatusTrackingBarContainer", "MainMenuExpBar", "MainMenuBarMaxLevelBar" }) do
        local f = _G[name]
        if f then
            pcall(function()
                if f.HideBase then f:HideBase() else f:Hide() end
                f:SetParent(blizzHider)
            end)
        end
    end
    blizzXPHidden = true
end

-- Scale for the frames that aren't part of the bar (the bar is scaled in RefreshBar)
local function ApplyScale()
    local scale = db.scale or 1
    warn:SetScale(scale)
    todo:SetScale(scale)
    Nap.frame:SetScale(scale)
    if Hunter then Hunter.aspectFrame:SetScale(scale); Hunter.petAlert:SetScale(scale) end
end

-- Showing/hiding the bar touches the secure Hearthstone button, so it waits for combat to end
local barPending = false
local function ApplyBar()
    if not db then return end
    ApplyScale()
    ApplyBarColour()
    UpdateBorder()
    if InCombatLockdown() then barPending = true return end
    barPending = false
    if db.bar then
        bar:Show()
    else
        -- secure fields live on UIParent, so they're hidden separately
        bar:Hide(); fHearth:Hide()
        flyout:Hide()
    end
    ApplyBlizzXP()
    MakeRoom()
    RefreshBar()
end

if hooksecurefunc and UIParent_UpdateTopFramePositions then
    hooksecurefunc("UIParent_UpdateTopFramePositions", function()
        if db then shifted[BuffFrame] = nil; MakeRoom() end
    end)
end

------------------------------------------------------------
-- Minimap button: left-click todo list, right-click settings, drag to move
------------------------------------------------------------
local mmb = CreateFrame("Button", "TonyToolsMinimapButton", Minimap)
mmb:SetSize(31, 31)
mmb:SetFrameStrata("MEDIUM")
mmb:SetFrameLevel(8)
mmb:RegisterForClicks("LeftButtonUp", "RightButtonUp")
mmb:RegisterForDrag("LeftButton")
mmb:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

local mmbIcon = mmb:CreateTexture(nil, "BACKGROUND")
mmbIcon:SetTexture("Interface\\Icons\\INV_Misc_Note_01")
mmbIcon:SetSize(20, 20)
mmbIcon:SetPoint("TOPLEFT", 7, -5)
mmbIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

local mmbBorder = mmb:CreateTexture(nil, "OVERLAY")
mmbBorder:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
mmbBorder:SetSize(53, 53)
mmbBorder:SetPoint("TOPLEFT")

local function PlaceMinimapButton()
    local a = math.rad(db.minimapAngle or 200)
    local r = (Minimap:GetWidth() / 2) + 10
    mmb:ClearAllPoints()
    mmb:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end

local function ApplyMinimap()
    if db.minimap then mmb:Show(); PlaceMinimapButton() else mmb:Hide() end
end

mmb:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", function()
        local mx, my = Minimap:GetCenter()
        local cx, cy = GetCursorPosition()
        local scale = Minimap:GetEffectiveScale()
        db.minimapAngle = math.deg(math.atan2(cy / scale - my, cx / scale - mx))
        PlaceMinimapButton()
    end)
end)
mmb:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)

mmb:SetScript("OnClick", function(_, button)
    if button == "RightButton" then TogglePanel() else ToggleTodo() end
end)
mmb:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("|cffabd473TonyTools|r")
    GameTooltip:AddLine(("Todo: %d item%s"):format(#db.todos, #db.todos == 1 and "" or "s"), 1, 1, 1)
    GameTooltip:AddLine("Left-click: todo list", 0.8, 0.8, 0.8)
    GameTooltip:AddLine("Right-click: settings", 0.8, 0.8, 0.8)
    GameTooltip:AddLine("Drag: move button", 0.8, 0.8, 0.8)
    GameTooltip:Show()
end)
mmb:SetScript("OnLeave", function() GameTooltip:Hide() end)

------------------------------------------------------------
-- Settings window
------------------------------------------------------------
local panel = CreateFrame("Frame", "TonyToolsSettings", UIParent, "BasicFrameTemplateWithInset")
panel:SetSize(660, 900)
panel:SetPoint("CENTER")
panel:SetFrameStrata("DIALOG")
panel:SetMovable(true)
panel:EnableMouse(true)
panel:SetClampedToScreen(true)
panel:RegisterForDrag("LeftButton")
panel:SetScript("OnDragStart", panel.StartMoving)
panel:SetScript("OnDragStop", panel.StopMovingOrSizing)
panel:Hide()
tinsert(UISpecialFrames, "TonyToolsSettings") -- close with Escape

local title = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
if panel.TitleBg then
    title:SetPoint("CENTER", panel.TitleBg, "CENTER", 0, 0)
else
    title:SetPoint("TOP", panel, "TOP", 0, -5)
end
title:SetText("|cffabd473TonyTools|r")

local checks = {}
local y = -36
local colX = 0 -- 0 for the left column, RIGHT_X for the right
local RIGHT_X = 330

local function Header(text)
    local h = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    h:SetPoint("TOPLEFT", 16 + colX, y)
    h:SetText(text)
    y = y - 22
end

-- A tick box with its label. tip (optional) shows when you hover it. The label is cut short
-- with "..." if it would run past its column, so text never spills out of the window.
local function Check(key, label, indent, tip)
    local cb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    cb:SetSize(26, 26)
    local left = 16 + colX + (indent or 0)
    cb:SetPoint("TOPLEFT", left, y)
    local t = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    t:SetPoint("LEFT", cb, "RIGHT", 4, 0)
    local stop = colX == 0 and (RIGHT_X - 6) or (panel:GetWidth() - 14) -- the column's right edge
    t:SetWidth(stop - (left + 30))
    t:SetJustifyH("LEFT")
    t:SetWordWrap(false)
    t:SetText(label)
    if tip then
        cb:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(label, 1, 1, 1)
            GameTooltip:AddLine(tip, 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end)
        cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    cb:SetScript("OnClick", function(self)
        db[key] = self:GetChecked() and true or false
        Update(); UpdateProfs(); ApplyMinimap(); ApplyBar()
    end)
    checks[key] = cb
    y = y - 28
    return cb
end

local thBox -- ammo threshold box (hunters only)
local phBox -- pet health percent box (hunters only)
if isHunter then
    Header("Hunter")
    Check("aspect", "Warn when no aspect is active")
    Check("aspectCombatOnly", "Only in combat", 24)
    Check("ammo", "Warn when ammo is low")

    -- ammo threshold box
    local thLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    thLabel:SetPoint("TOPLEFT", 46, y - 6)
    thLabel:SetText("Warn at or below")
    thBox = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    thBox:SetSize(50, 20)
    thBox:SetPoint("LEFT", thLabel, "RIGHT", 10, 0)
    thBox:SetAutoFocus(false)
    thBox:SetNumeric(true)
    thBox:SetMaxLetters(4)
    local thSuffix = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    thSuffix:SetPoint("LEFT", thBox, "RIGHT", 6, 0)
    thSuffix:SetText("rounds")
    local function SaveThreshold(self)
        local n = tonumber(self:GetText())
        if n and n > 0 then db.ammoThreshold = math.floor(n) end
        self:SetText(tostring(db.ammoThreshold))
        self:ClearFocus()
        Update()
    end
    thBox:SetScript("OnEnterPressed", SaveThreshold)
    thBox:SetScript("OnEditFocusLost", SaveThreshold)
    thBox:SetScript("OnEscapePressed", function(self)
        self:SetText(tostring(db.ammoThreshold)); self:ClearFocus()
    end)
    y = y - 36
    Check("pet", "Warn when no pet is active")
    Check("petHealth", "Warn when pet health is low", nil,
        "Blinking warning at the top while your pet is below the percentage under this, in or out of combat.")
    local phLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    phLabel:SetPoint("TOPLEFT", 46, y - 6)
    phLabel:SetText("Warn below")
    phBox = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    phBox:SetSize(36, 20)
    phBox:SetPoint("LEFT", phLabel, "RIGHT", 10, 0)
    phBox:SetAutoFocus(false)
    phBox:SetNumeric(true)
    phBox:SetMaxLetters(2)
    local phSuffix = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    phSuffix:SetPoint("LEFT", phBox, "RIGHT", 6, 0)
    phSuffix:SetText("% health")
    local function SavePetPct(self)
        local n = tonumber(self:GetText())
        if n and n >= 1 and n <= 99 then db.petHealthPct = math.floor(n) end
        self:SetText(tostring(db.petHealthPct))
        self:ClearFocus()
        Update()
    end
    phBox:SetScript("OnEnterPressed", SavePetPct)
    phBox:SetScript("OnEditFocusLost", SavePetPct)
    phBox:SetScript("OnEscapePressed", function(self)
        self:SetText(tostring(db.petHealthPct)); self:ClearFocus()
    end)
    y = y - 36
    Check("petHealthSound", "Play a sound", 24)
    -- which sound: click to step through them; each one plays so you can hear it
    local sndBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    sndBtn:SetSize(118, 20)
    sndBtn:SetPoint("TOPLEFT", 200, y + 25)
    sndBtn:SetScript("OnClick", function(self)
        db.petHealthSoundId = (db.petHealthSoundId or 1) % #Hunter.PET_SOUNDS + 1
        self:SetText(Hunter.PET_SOUNDS[db.petHealthSoundId].name)
        Hunter.PlayPetSound()
    end)
    sndBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Pet health sound", 1, 1, 1)
        GameTooltip:AddLine("Click for the next sound. Each one plays so you can hear it.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    sndBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    phBox.soundBtn = sndBtn
    Check("petHealthRepeat", "Repeat every few seconds while low", 48)
    Check("trueshot", "Warn when Trueshot Aura is missing", nil,
        "Only once you've learned Trueshot Aura. A Trueshot Aura from another hunter counts too.")
    Check("trueshotCombatOnly", "Only in combat", 24)
    Check("aspectIcon", "Show current aspect icon (movable)")
    Check("cheetahFlash", "Flash red: Cheetah/Pack in combat", 24)
    Check("cheetahWarn", "Warning: Cheetah/Pack in combat", nil,
        "Blinking warning at the top of the screen while you're in combat with Aspect of the Cheetah or the Pack on. Works with the aspect icon turned off.")
    y = y - 6
end

if playerClass == "SHAMAN" then
    Header("Shaman")
    Check("weaponImbue", "Warn when weapon has no imbue", nil,
        "Rockbiter, Flametongue, Frostbrand or Windfury Weapon on your main hand. Any temporary enchant (stone, oil) counts.")
    Check("weaponImbueCombatOnly", "Only in combat", 24)
    y = y - 6
end

Header("General")
Check("sound", "Play sounds for warnings and training")
Check("fishing", "Warn: fishing pole in combat", nil, "Warns when a fight starts with a fishing pole equipped.")
Check("wellFed", "Warn when not Well Fed")
Check("wellFedCombatOnly", "Only in combat", 24)
Check("tracking", "Warn when not tracking herbs/minerals", nil,
    "Once you've learned Find Herbs (Herbalism) or Find Minerals (Mining). Out of combat; still shows while mounted.")
Check("minimap", "Show minimap button (todo list)")

local SyncScaleSlider -- used by the panel refresh
do
    -- Scale slider: 50% to 150% in steps of 5. Mouse wheel works too.
    local scaleLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    scaleLabel:SetPoint("TOPLEFT", 20, y - 8)
    local scaleSlider = CreateFrame("Slider", "TonyToolsScaleSlider", panel)
    scaleSlider:SetOrientation("HORIZONTAL")
    scaleSlider:SetSize(180, 16)
    scaleSlider:SetPoint("LEFT", scaleLabel, "LEFT", 90, 0)
    scaleSlider:SetMinMaxValues(0.5, 1.5)
    scaleSlider:SetValueStep(0.05)
    if scaleSlider.SetObeyStepOnDrag then scaleSlider:SetObeyStepOnDrag(true) end
    scaleSlider:SetHitRectInsets(0, 0, -6, -6)
    local track = scaleSlider:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("LEFT", 6, 0); track:SetPoint("RIGHT", -6, 0); track:SetHeight(4)
    track:SetColorTexture(0, 0, 0, 0.8)
    local trackLine = scaleSlider:CreateTexture(nil, "BORDER")
    trackLine:SetPoint("LEFT", 6, -2); trackLine:SetPoint("RIGHT", -6, -2); trackLine:SetHeight(1)
    trackLine:SetColorTexture(0.67, 0.83, 0.45, 0.5)
    scaleSlider:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    local thumb = scaleSlider:GetThumbTexture()
    if thumb then thumb:SetSize(32, 32) end
    local scaleValue = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    scaleValue:SetPoint("LEFT", scaleSlider, "RIGHT", 8, 0)
    scaleLabel:SetText("Scale")
    local scaleNote = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    scaleNote:SetPoint("TOPLEFT", scaleLabel, "BOTTOMLEFT", 0, -8)
    scaleNote:SetWidth(280)
    scaleNote:SetJustifyH("LEFT")
    scaleNote:SetText("Bar, warnings, aspect icon and todo list. The bar also shrinks to fit narrow screens.")

    local settingSlider = false -- true while RefreshPanel moves the slider, so it doesn't save
    local function SetScaleSetting(v)
        v = math.floor(v * 20 + 0.5) / 20 -- nearest 5%
        v = math.max(0.5, math.min(1.5, v))
        scaleValue:SetText(("%d%%"):format(v * 100 + 0.5))
        if math.abs(v - (db.scale or 1)) < 0.001 then return end
        db.scale = v
        ApplyBar()
    end
    scaleSlider:SetScript("OnValueChanged", function(self, v)
        if settingSlider then return end
        SetScaleSetting(v)
    end)
    scaleSlider:EnableMouseWheel(true)
    scaleSlider:SetScript("OnMouseWheel", function(self, delta)
        self:SetValue((db.scale or 1) + delta * 0.05)
    end)
    SyncScaleSlider = function() -- move the slider to the saved scale without saving it again
        settingSlider = true
        scaleSlider:SetValue(db.scale or 1)
        settingSlider = false
        scaleValue:SetText(("%d%%"):format((db.scale or 1) * 100 + 0.5))
    end
end
y = y - 56

-- right column
colX, y = RIGHT_X, -36
Header("Data bar (top of screen)")
Check("bar", "Show the data bar")
Check("barGuild", "Guild members online", 24)
Check("barBags", "Free bag slots", 24)
Check("barGold", "Gold", 24)
if isHunter then Check("barAmmo", "Ammo count", 24) end
Check("barQuests", "Quest count", 24)
Check("profs", "Professions (hover to list)", 24, "Hidden once every profession is at 300.")
Check("barDurability", "Durability", 24)
Check("barTodo", "Todo count", 24)
Check("barPing", "Ping (home / world)", 24)
Check("barHearth", "Hearthstone cooldown", 24)
Check("xpBar", "XP / reputation bar under it", 24, "Untick to turn the thin bar off completely.")
Check("repAtMax", "Reputation at max level", 48,
    "At max level the bar shows the reputation you watch (Reputation tab: Show as Experience Bar). Untick to hide it at max level.")
Check("barBorder", "Border round the bar", 24)
Check("barPush", "Move my buffs down to make room", 24)
Check("hideBlizzXP", "Hide Blizzard's XP bar", nil, "Untick and /reload to bring it back.")

-- Colours: background and border swatches that open the game's colour picker.
-- UpdateSwatches and SetColour are used by the panel refresh and /tony colour / bordercolour.
local UpdateSwatches, SetColour, OpenColourPicker
do
    local COLOURS = {
        barColor    = { default = BAR_COLOUR_DEFAULT, label = "Bar background colour", apply = function() ApplyBarColour() end },
        borderColor = { default = BORDER_COLOUR_DEFAULT, label = "Border colour", apply = function() UpdateBorder() end },
    }
    local swatches = {}

    SetColour = function(key, c) -- c = { r, g, b, a } or nil for the default
        db[key] = c
        COLOURS[key].apply()
        UpdateSwatches()
    end

    -- Opens the colour picker on the current colour. Changes show as you drag; Cancel puts the
    -- old colour back. Works with both the old and the new picker API.
    OpenColourPicker = function(key)
        if not ColorPickerFrame then Print("the colour picker isn't available") return end
        local before = db[key] and { unpack(db[key]) } or nil
        local c = db[key] or COLOURS[key].default
        local function FromPicker()
            local r, g, b = ColorPickerFrame:GetColorRGB()
            local a
            if ColorPickerFrame.GetColorAlpha then
                a = ColorPickerFrame:GetColorAlpha()
            elseif OpacitySliderFrame then
                a = 1 - OpacitySliderFrame:GetValue() -- the old slider stores transparency
            end
            SetColour(key, { r, g, b, a or c[4] or 1 })
        end
        local function Cancel() SetColour(key, before) end
        ColorPickerFrame:SetFrameStrata("FULLSCREEN_DIALOG") -- in front of the settings window
        if ColorPickerFrame.SetupColorPickerAndShow then
            ColorPickerFrame:SetupColorPickerAndShow({
                r = c[1], g = c[2], b = c[3], opacity = c[4] or 1, hasOpacity = true,
                swatchFunc = FromPicker, opacityFunc = FromPicker, cancelFunc = Cancel,
            })
        else
            ColorPickerFrame:Hide() -- so Show runs its setup again
            ColorPickerFrame.hasOpacity = true
            ColorPickerFrame.opacity = 1 - (c[4] or 1)
            ColorPickerFrame.previousValues = { c[1], c[2], c[3], c[4] }
            ColorPickerFrame.func, ColorPickerFrame.opacityFunc = FromPicker, FromPicker
            ColorPickerFrame.cancelFunc = Cancel
            ColorPickerFrame:SetColorRGB(c[1], c[2], c[3])
            if ShowUIPanel then ShowUIPanel(ColorPickerFrame) else ColorPickerFrame:Show() end
        end
    end

    -- one row: swatch, label, Default button
    local function ColourRow(key)
        local info = COLOURS[key]
        local sw = CreateFrame("Button", nil, panel)
        sw:SetSize(22, 22)
        sw:SetPoint("TOPLEFT", 16 + colX + 4, y - 4)
        local edge = sw:CreateTexture(nil, "BACKGROUND")
        edge:SetAllPoints()
        edge:SetColorTexture(0.8, 0.8, 0.8, 1)
        local back = sw:CreateTexture(nil, "BORDER") -- shows through when see-through
        back:SetPoint("TOPLEFT", 1, -1); back:SetPoint("BOTTOMRIGHT", -1, 1)
        back:SetColorTexture(0, 0, 0, 1)
        sw.colour = sw:CreateTexture(nil, "ARTWORK")
        sw.colour:SetPoint("TOPLEFT", 1, -1); sw.colour:SetPoint("BOTTOMRIGHT", -1, 1)
        sw:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
        local label = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        label:SetPoint("LEFT", sw, "RIGHT", 8, 0)
        label:SetText(info.label)
        sw.default = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        sw.default:SetSize(64, 20)
        sw.default:SetPoint("TOPLEFT", 16 + colX + 214, y - 5)
        sw.default:SetText("Default")
        sw:SetScript("OnClick", function() OpenColourPicker(key) end)
        sw:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(info.label, 1, 1, 1)
            GameTooltip:AddLine("Click to pick a colour and how see-through it is.", 0.7, 0.7, 0.7)
            GameTooltip:Show()
        end)
        sw:SetScript("OnLeave", function() GameTooltip:Hide() end)
        sw.default:SetScript("OnClick", function() SetColour(key, nil) end)
        swatches[key] = sw
        y = y - 30
    end
    ColourRow("barColor")
    ColourRow("borderColor")

    UpdateSwatches = function()
        for key, sw in pairs(swatches) do
            local c = db[key] or COLOURS[key].default
            sw.colour:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
            if db[key] then sw.default:Enable() else sw.default:Disable() end
        end
    end
end

local masqueNote = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
masqueNote:SetPoint("TOPLEFT", 16 + colX, y - 4)
masqueNote:SetWidth(280)
masqueNote:SetJustifyH("LEFT")
masqueNote:SetText(Masque and (isHunter and "Icon skins: Masque > TonyTools (Data Bar, Aspect Icon)"
        or "Icon skins: Masque > TonyTools (Data Bar)")
    or (isHunter and "Install Masque to skin the bar and aspect icons" or "Install Masque to skin the bar icons"))

y = y - 40

Header("Sleeping bag (Well Rested)")
Check("wellRested", "Warn when not Well Rested", nil,
    "The Cozy Sleeping Bag's XP buff (up to 3 stacks). Only when the bag is in your bags; stops at max level.")
Check("napTimer", "Countdown while on the bag", nil,
    "Time left for each of the 3 stacks, and the total, while you lie on the sleeping bag. Works on a party member's bag too.")
Check("napRemind", "Remind me before it runs out", nil,
    "Shows a warning with the time left. Out of combat, when the bag is in your bags; stops at max level.")
do
    local label = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("TOPLEFT", 46 + colX, y - 6)
    label:SetText("Remind me")
    local box = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    box:SetSize(36, 20)
    box:SetPoint("LEFT", label, "RIGHT", 10, 0)
    box:SetAutoFocus(false)
    box:SetNumeric(true)
    box:SetMaxLetters(3)
    local suffix = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    suffix:SetPoint("LEFT", box, "RIGHT", 6, 0)
    suffix:SetText("minutes before")
    local function Save(self)
        local n = tonumber(self:GetText())
        if n and n >= 1 and n <= 119 then db.napRemindMin = math.floor(n) end
        self:SetText(tostring(db.napRemindMin))
        self:ClearFocus()
        Update()
    end
    box:SetScript("OnEnterPressed", Save)
    box:SetScript("OnEditFocusLost", Save)
    box:SetScript("OnEscapePressed", function(self)
        self:SetText(tostring(db.napRemindMin)); self:ClearFocus()
    end)
    Nap.box = box
end

-- buttons
local lockBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
lockBtn:SetSize(130, 24)
lockBtn:SetPoint("BOTTOMLEFT", 16, 16)
local resetBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
resetBtn:SetSize(130, 24)
resetBtn:SetPoint("BOTTOMRIGHT", -16, 16)
resetBtn:SetText("Reset to defaults")

local function RefreshPanel()
    for key, cb in pairs(checks) do cb:SetChecked(db[key]) end
    UpdateSwatches()
    Nap.box:SetText(tostring(db.napRemindMin))
    if isHunter then
        -- grey out the combat-only option when the aspect warning is off
        if db.aspect then checks.aspectCombatOnly:Enable() else checks.aspectCombatOnly:Disable() end
        if db.trueshot then checks.trueshotCombatOnly:Enable() else checks.trueshotCombatOnly:Disable() end
        if db.aspectIcon then checks.cheetahFlash:Enable() else checks.cheetahFlash:Disable() end
        thBox:SetText(tostring(db.ammoThreshold))
        phBox:SetText(tostring(db.petHealthPct))
        local snd = Hunter.PET_SOUNDS[db.petHealthSoundId or 1] or Hunter.PET_SOUNDS[1]
        phBox.soundBtn:SetText(snd.name)
        if db.petHealth then checks.petHealthSound:Enable() else checks.petHealthSound:Disable() end
        if db.petHealth and db.petHealthSound then
            checks.petHealthRepeat:Enable(); phBox.soundBtn:Enable()
        else
            checks.petHealthRepeat:Disable(); phBox.soundBtn:Disable()
        end
    end
    if playerClass == "SHAMAN" then
        if db.weaponImbue then checks.weaponImbueCombatOnly:Enable() else checks.weaponImbueCombatOnly:Disable() end
    end
    if db.wellFed then checks.wellFedCombatOnly:Enable() else checks.wellFedCombatOnly:Disable() end
    for _, k in ipairs({ "barGuild", "barBags", "barGold", "barAmmo", "barQuests", "profs", "barDurability",
                         "barTodo", "barPing", "barHearth", "xpBar", "barPush", "barBorder" }) do
        local cb = checks[k] -- barAmmo only exists on a hunter
        if cb then
            if db.bar then cb:Enable() else cb:Disable() end
        end
    end
    if db.bar and db.xpBar then checks.repAtMax:Enable() else checks.repAtMax:Disable() end
    lockBtn:SetText(db.locked and "Move displays" or "Lock displays")
    SyncScaleSlider()
end

for key, cb in pairs(checks) do
    cb:HookScript("OnClick", RefreshPanel)
end

lockBtn:SetScript("OnClick", function()
    db.locked = not db.locked
    ApplyLock(); RefreshPanel(); Update(); UpdateProfs()
end)

resetBtn:SetScript("OnClick", function()
    local keepTodos = db.todos -- never lose the todo list on a settings reset
    wipe(db)
    for k, v in pairs(defaults) do db[k] = v end
    db.todos = keepTodos or {}
    RestorePosition(); RestoreTodoPosition(); ApplyLock(); ApplyMinimap()
    RefreshPanel(); Update(); UpdateProfs(); ApplyBar()
    Print("settings reset")
end)

panel:SetScript("OnShow", function()
    -- shrink the window to fit shorter screens (it's tall for hunters)
    local room = (UIParent:GetHeight() or 0) - 40
    local h = panel:GetHeight() or 0
    panel:SetScale((room > 0 and h > room) and room / h or 1)
    RefreshPanel()
end)

TogglePanel = function()
    if panel:IsShown() then panel:Hide() else panel:Show() end
end

------------------------------------------------------------
-- Events
------------------------------------------------------------
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(self, event, arg1, ...)
    if event == "SKILL_LINES_CHANGED" or event == "CHAT_MSG_SKILL"
        or event == "UPDATE_INVENTORY_DURABILITY" then
        UpdateProfs()
        return
    elseif event == "PLAYER_LEVEL_UP" then
        UpdateProfs(arg1)
        Update()
        if AtMaxLevel() then MakeRoom() end
        return
    elseif event == "GUILD_ROSTER_UPDATE" or event == "PLAYER_GUILD_UPDATE"
        or event == "BAG_UPDATE_DELAYED" then
        if event == "BAG_UPDATE_DELAYED" then
            if Hunter then Hunter.fAmmo.scan() end
            bagScanned = false -- look for the sleeping bag again
            RefreshBar(); Update()
            return
        end
        RefreshBar()
        return
    elseif event == "BAG_UPDATE_COOLDOWN" then
        TickHearth()
        return
    elseif event == "PLAYER_MONEY" then
        RefreshBar() -- the gold field changes width
        return
    elseif event == "PLAYER_XP_UPDATE" or event == "UPDATE_EXHAUSTION" or event == "PLAYER_UPDATE_RESTING" then
        UpdateXP()
        return
    elseif event == "UPDATE_FACTION" then
        -- reputation changed, or a different faction is watched (the bar may appear or go)
        local was = xp:IsShown()
        UpdateXP()
        if xp:IsShown() ~= was then MakeRoom() end
        return
    elseif event == "QUEST_LOG_UPDATE" or event == "QUEST_TURNED_IN" or event == "QUEST_ACCEPTED" then
        -- the quest log fires this a lot; scan at most twice a second
        if not self.questQueued then
            self.questQueued = true
            C_Timer.After(0.5, function()
                self.questQueued = false
                pcall(ScanQuests)
                RefreshBar()
            end)
        end
        return
    elseif event == "UI_SCALE_CHANGED" or event == "DISPLAY_SIZE_CHANGED" then
        ApplyBar()
        return
    end
    if event == "PLAYER_REGEN_DISABLED" then flyout:Hide() end
    if event == "PLAYER_REGEN_ENABLED" then
        if barPending then ApplyBar() else RefreshBar() end -- catch up on layout changes from combat
    end
    if event == "PLAYER_LOGIN" then
        -- Settings are per character. Before 0.10.0 they were shared by the whole account in
        -- TonyToolsDB, and those were the hunter's: the first hunter to log in takes them over
        -- (todo list and positions included). The old table is left alone as a backup.
        TonyToolsCharDB = TonyToolsCharDB or {}
        db = TonyToolsCharDB
        local old = TonyToolsDB
        if isHunter and type(old) == "table" and next(old) and not old.movedTo then
            for k, v in pairs(old) do
                if db[k] == nil then db[k] = v end
            end
            old.movedTo = (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
            Print("settings are now saved per character; this hunter kept the old ones.")
        end
        loginMoney = GetMoney and GetMoney() or 0
        for k, v in pairs(defaults) do
            if db[k] == nil then db[k] = v end
        end
        db.profError = nil
        db.todos = db.todos or {}
        RestorePosition()
        RestoreTodoPosition()
        ApplyMinimap()
        -- todo list stays closed on login/reload; open it from the minimap button or /tony
        ApplyLock()
        if Hunter then Hunter.BuildAspectNames() end
        warn:Hide()

        -- professions: every class
        self:RegisterEvent("SKILL_LINES_CHANGED")
        self:RegisterEvent("CHAT_MSG_SKILL")
        self:RegisterEvent("PLAYER_LEVEL_UP")
        self:RegisterEvent("UPDATE_INVENTORY_DURABILITY")
        UpdateProfs()
        -- skill data is often not ready at login; refresh shortly after and then every few seconds
        C_Timer.After(3, function() UpdateProfs(); pcall(DumpProfDebug) end)
        C_Timer.NewTicker(5, function() pcall(ScanQuests); UpdateProfs() end)

        -- fishing pole warning: every class
        self:RegisterUnitEvent("UNIT_INVENTORY_CHANGED", "player")
        self:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
        self:RegisterEvent("PLAYER_REGEN_DISABLED")
        self:RegisterEvent("PLAYER_REGEN_ENABLED")
        -- Well Fed warning: every class
        self:RegisterUnitEvent("UNIT_AURA", "player")
        self:RegisterEvent("PLAYER_ENTERING_WORLD")

        if Hunter then
            self:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
            self:RegisterEvent("BAG_UPDATE")
            self:RegisterEvent("PLAYER_ENTERING_WORLD")
            self:RegisterEvent("SPELLS_CHANGED")
            self:RegisterUnitEvent("UNIT_PET", "player")
            self:RegisterUnitEvent("UNIT_HEALTH", "pet")
        end
        -- every class: re-check the warnings each second. Catches mount/taxi changes, weapon
        -- imbues running out and tracking being switched, which don't always send an event.
        C_Timer.NewTicker(1, Update)
        -- data bar: every class
        for _, e in ipairs({ "GUILD_ROSTER_UPDATE", "PLAYER_GUILD_UPDATE", "BAG_UPDATE_COOLDOWN",
                             "PLAYER_XP_UPDATE", "UPDATE_EXHAUSTION", "PLAYER_UPDATE_RESTING", "UPDATE_FACTION",
                             "QUEST_LOG_UPDATE", "QUEST_TURNED_IN", "QUEST_ACCEPTED",
                             "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED", "BAG_UPDATE_DELAYED",
                             "PLAYER_MONEY" }) do
            pcall(self.RegisterEvent, self, e) -- skip any this client doesn't have
        end
        pcall(ScanQuests)
        if Hunter then Hunter.fAmmo.scan() end
        ApplyBar()
        RequestRoster(true)
        C_Timer.After(5, function() RequestRoster(true); pcall(ScanQuests); ApplyBar() end)
        C_Timer.NewTicker(60, function() RequestRoster(true) end)
        C_Timer.NewTicker(1, function()
            TickHearth(); UpdatePing()
            if Hunter then Hunter.UpdateAmmo() end
        end)
        Print("loaded. Type |cffffff00/tony|r for settings.")
    elseif event == "SPELLS_CHANGED" then
        if Hunter then Hunter.BuildAspectNames() end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if Hunter then Hunter.OnSpellCast((select(2, ...))) end -- args: unit, castGUID, spellID
    end
    Update()
end)

------------------------------------------------------------
-- Slash commands: /tony opens settings; /tony <cmd> still works
------------------------------------------------------------
local HUNTER_CMDS = { aspect = true, combat = true, ammo = true, pet = true, pethealth = true, petsound = true,
                      cheetah = true, cheetahwarn = true,
                      trueshot = true, aspecticon = true }
SLASH_TONYTOOLS1 = "/tony"
SLASH_TONYTOOLS2 = "/tt"
SLASH_TONYTOOLS3 = "/vicky"
SlashCmdList.TONYTOOLS = function(input)
    local cmd, arg = (input or ""):lower():match("^(%S*)%s*(.-)$")
    local rawArg = (input or ""):match("^%S*%s*(.-)$") or "" -- keeps capitals for todo text
    if cmd == "" then
        TogglePanel()
        return
    elseif HUNTER_CMDS[cmd] and not isHunter then
        Print(("/tony %s is a hunter setting; this character is a %s."):format(cmd, playerClassName or "non-hunter"))
        return
    elseif cmd == "aspect" then
        db.aspect = not db.aspect
    elseif cmd == "combat" then
        db.aspectCombatOnly = not db.aspectCombatOnly
    elseif cmd == "ammo" then
        local n = tonumber(arg)
        if n then db.ammoThreshold = math.max(1, math.floor(n)) else db.ammo = not db.ammo end
    elseif cmd == "petsound" then
        if arg == "test" then
            Hunter.PlayPetSound()
        elseif tonumber(arg) and Hunter.PET_SOUNDS[tonumber(arg)] then
            db.petHealthSoundId = tonumber(arg)
            db.petHealthSound = true
            Hunter.PlayPetSound()
        elseif arg == "on" or arg == "off" then
            db.petHealthSound = (arg == "on")
        end -- no argument: just show the status
        if panel:IsShown() then RefreshPanel() end
        local names = {}
        for i, snd in ipairs(Hunter.PET_SOUNDS) do names[#names + 1] = i .. " " .. snd.name end
        Print(("pet health sound %s: %s (/tony petsound on|off|test, or pick 1-%d: %s)"):format(
            db.petHealthSound and "on" or "off", Hunter.PET_SOUNDS[db.petHealthSoundId or 1].name,
            #Hunter.PET_SOUNDS, table.concat(names, ", ")))
        local last = Hunter.LastPetSound()
        if last then
            print(("  last sound: %s (id %s) at %s: %s"):format(last.name, tostring(last.id), last.at, last.result))
        else
            print("  no pet sound played yet this session")
        end
        if not db.petHealth then print("  note: the pet health warning itself is off (/tony pethealth)") end
        local vol = GetCVar and GetCVar("Sound_EnableAllSound")
        local master = GetCVar and GetCVar("Sound_MasterVolume")
        if vol == "0" then print("  note: game sound is switched off (System > Sound > Enable Sound)") end
        if master and tonumber(master) and tonumber(master) < 0.05 then print("  note: master volume is at " .. master) end
    elseif cmd == "errors" then
        local log = db.errorLog or {}
        if arg == "clear" then
            db.errorLog = {}
            Print("error log cleared")
        elseif #log == 0 then
            Print("no failed checks logged.")
        else
            Print(("%d failed check(s), newest last (/tony errors clear to empty):"):format(#log))
            for _, e in ipairs(log) do
                print(("  %s [%s, %s%s] x%d: %s"):format(e.check, e.zone or "?", e.where or "?",
                    e.combat and ", in combat" or "", e.count or 1, e.msg or "?"))
            end
        end
    elseif cmd == "pethealth" then
        local n = tonumber(arg)
        if n and n >= 1 and n <= 99 then
            db.petHealthPct = math.floor(n)
            db.petHealth = true
        elseif arg == "on" or arg == "off" then
            db.petHealth = (arg == "on")
        end -- no argument: just show the status
        Update()
        if panel:IsShown() then RefreshPanel() end
        local modes = {
            health = "reads your pet's health: full warning with blink and sound",
            percent = "reads your pet's health percent: full warning with blink and sound",
            visual = "the game hides your pet's health, so the game itself shows 'PET HEALTH LOW!' (no sound or blink)",
            unavailable = "the game hides your pet's health and offers no way to show it",
            none = "not checked yet (summon your pet)",
        }
        Print(("pet health warning %s, below %d%% (/tony pethealth on|off, or a number e.g. 25). Mode: %s"):format(
            db.petHealth and "on" or "off", db.petHealthPct, modes[Hunter.PetHealthMode()] or "?"))
    elseif cmd == "pet" then
        db.pet = not db.pet
    elseif cmd == "buffs" then
        if Hunter then
            local flashing, cheetahName, packName = Hunter.FlashState()
            Print(("combat=%s flashing=%s cheetah=%s pack=%s"):format(tostring(UnitAffectingCombat("player")),
                tostring(flashing), tostring(cheetahName), tostring(packName)))
        else
            Print("combat=" .. tostring(UnitAffectingCombat("player")))
        end
        for i = 1, 40 do
            local name, _, spellId = BuffInfo("player", i)
            if not name then break end
            print(("  %d: %s (id %s)%s"):format(i, name, tostring(spellId),
                Hunter and Hunter.IsAspect(name) and " [aspect]" or ""))
        end
        return
    elseif cmd == "trueshot" then
        db.trueshot = not db.trueshot
        Update()
        Print("Trueshot Aura warning " .. (db.trueshot and "on" or "off"))
    elseif cmd == "cheetahwarn" then
        db.cheetahWarn = not db.cheetahWarn
        Update()
        Print("cheetah/pack combat warning text " .. (db.cheetahWarn and "on" or "off"))
    elseif cmd == "cheetah" then
        db.cheetahFlash = not db.cheetahFlash
        Print("cheetah/pack combat flash " .. (db.cheetahFlash and "on" or "off"))
    elseif cmd == "aspecticon" then
        local n = tonumber(arg)
        if n then
            db.aspectIconSize = math.min(128, math.max(16, math.floor(n)))
            Print("aspect icon size " .. db.aspectIconSize)
        else
            db.aspectIcon = not db.aspectIcon
            Print("aspect icon " .. (db.aspectIcon and "on" or "off"))
        end
    elseif cmd == "quests" then
        ScanQuests()
        Print(("quests: %s found via %s (API reports %s, listed %s), %s complete"):format(
            tostring(questDebug.count), tostring(questDebug.api), tostring(questDebug.reported),
            tostring(questDebug.listed), tostring(questDebug.done)))
        Print(("APIs: C_QuestLog.GetInfo=%s GetQuestLogTitle=%s GetNumQuestLogEntries=%s"):format(
            tostring(C_QuestLog ~= nil and C_QuestLog.GetInfo ~= nil), tostring(GetQuestLogTitle ~= nil),
            tostring(GetNumQuestLogEntries ~= nil)))
        if questDebug.error then Print("|cffff2020error:|r " .. questDebug.error) end
        RefreshBar()
        return
    elseif cmd == "bar" then
        db.bar = not db.bar
        Print("data bar " .. (db.bar and "on" or "off"))
        ApplyBar()
    elseif cmd == "blizzxp" then
        db.hideBlizzXP = not db.hideBlizzXP
        ApplyBar()
        Print("Blizzard XP bar " .. (db.hideBlizzXP and "hidden" or "will come back after /reload"))
    elseif cmd == "xp" then
        db.xpBar = not db.xpBar
        ApplyBar()
        Print("XP / reputation bar " .. (db.xpBar and "on" or "off"))
    elseif cmd == "border" then
        db.barBorder = not db.barBorder
        ApplyBar()
        Print("bar border " .. (db.barBorder and "on" or "off"))
    elseif cmd == "scale" then
        local n = tonumber(arg)
        if n then
            if n > 3 then n = n / 100 end -- "/tony scale 80" means 80%
            db.scale = math.max(0.5, math.min(1.5, math.floor(n * 20 + 0.5) / 20))
            ApplyBar()
            if panel:IsShown() then RefreshPanel() end
        end
        Print(("scale %d%% (50 to 150, e.g. /tony scale 80)"):format((db.scale or 1) * 100 + 0.5))
    elseif cmd == "color" or cmd == "colour" or cmd == "bordercolor" or cmd == "bordercolour" then
        local key = cmd:find("^border") and "borderColor" or "barColor"
        local what = key == "borderColor" and "border colour" or "bar colour"
        if arg == "reset" or arg == "default" then
            SetColour(key, nil)
            Print(what .. " back to default")
        else
            if not panel:IsShown() then panel:Show() end
            OpenColourPicker(key)
        end
    elseif cmd == "tracking" or cmd == "herbs" then
        db.tracking = not db.tracking
        Update()
        Print("herb/mineral tracking warning " .. (db.tracking and "on" or "off"))
    elseif cmd == "imbue" then
        if playerClass ~= "SHAMAN" then Print("/tony imbue is a shaman setting.") return end
        db.weaponImbue = not db.weaponImbue
        Update()
        Print("weapon imbue warning " .. (db.weaponImbue and "on" or "off"))
    elseif cmd == "rep" then
        db.repAtMax = not db.repAtMax
        ApplyBar()
        Print("reputation bar at max level " .. (db.repAtMax and "on" or "off"))
    elseif cmd == "fed" then
        db.wellFed = not db.wellFed
        Print("Well Fed warning " .. (db.wellFed and "on" or "off"))
    elseif cmd == "rested" then
        db.wellRested = not db.wellRested
        bagScanned = false
        Print(("Well Rested warning %s (sleeping bag %s, buff stacks %s, level %d of %d%s)"):format(
            db.wellRested and "on" or "off", CarriesSleepingBag() and "found" or "not in bags",
            tostring(RestedStacks()), UnitLevel("player") or 0, MaxLevel(),
            AtMaxLevel() and ": max level, so it stays quiet" or ""))
    elseif cmd == "bagtimer" then
        if arg == "test" then
            Nap.Test()
            Print("sleeping bag countdown preview (sped up)")
            return
        end
        if arg == "on" or arg == "off" then db.napTimer = (arg == "on") end -- no argument: just show the status
        Print(("sleeping bag countdown %s (/tony bagtimer on|off|test). %s"):format(
            db.napTimer and "on" or "off", Nap.Status()))
    elseif cmd == "bagremind" then
        local n = tonumber(arg)
        if n and n >= 1 and n <= 119 then
            db.napRemindMin, db.napRemind = math.floor(n), true
        elseif arg == "on" or arg == "off" then
            db.napRemind = (arg == "on")
        end -- no argument: just show the status
        Print(("Well Rested reminder %s, %d min before it runs out (/tony bagremind on|off, or minutes 1-119)"):format(
            db.napRemind and "on" or "off", db.napRemindMin))
    elseif cmd == "fishing" then
        db.fishing = not db.fishing
        Print("fishing pole warning " .. (db.fishing and "on" or "off"))
    elseif cmd == "sound" then
        db.sound = not db.sound
    elseif cmd == "profs" then
        db.profs = not db.profs
    elseif cmd == "debug" then
        pcall(DumpProfDebug)
        if db.profError then Print("last error: " .. db.profError) end
        local list = GetProfessions_TT()
        Print(("profs setting: %s | found: %d via %s"):format(tostring(db.profs), #list, profSource))
        Print(("APIs: GetSkillLineInfo=%s GetProfessions=%s | skill lines=%s"):format(
            tostring(GetSkillLineInfo ~= nil), tostring(GetProfessions ~= nil),
            tostring(GetNumSkillLines and GetNumSkillLines() or "n/a")))
        for _, p in ipairs(list) do print(("  %s %d/%d"):format(p.name, p.rank, p.max)) end
        Print(("data bar shown: %s, width %d (auto), Masque: %s"):format(tostring(bar:IsShown()),
            math.floor(bar:GetWidth() + 0.5), Masque and "yes" or "no"))
        UpdateProfs()
        return
    elseif cmd == "todo" then
        if arg ~= "" then
            AddTodo(rawArg); Print("added to todo: " .. rawArg)
        else
            ToggleTodo()
        end
        return
    elseif cmd == "minimap" then
        db.minimap = not db.minimap
        ApplyMinimap()
        Print("minimap button " .. (db.minimap and "on" or "off"))
    elseif cmd == "resetpos" then
        db.point, db.profPoint, db.todoPoint, db.aspectPoint = nil, nil, nil, nil
        db.minimapAngle = defaults.minimapAngle
        RestorePosition(); RestoreTodoPosition(); ApplyMinimap()
    elseif cmd == "unlock" then
        db.locked = false; ApplyLock()
    elseif cmd == "lock" then
        db.locked = true; ApplyLock()
    else
        Print("/tony opens settings. Also: " .. (isHunter and "aspect | combat | ammo [number] | pet | pethealth [on|off|%] | petsound [on|off|1-4|test] | trueshot | aspecticon [size] | cheetah | cheetahwarn | " or "")
            .. (playerClass == "SHAMAN" and "imbue | " or "") .. "fed | rested | bagtimer [on|off|test] | bagremind [on|off|min] | tracking | errors [clear] | bar | xp | rep | scale [%] | colour [reset] | border | bordercolour [reset] | blizzxp | fishing | todo [text] | minimap | profs | sound | lock | unlock")
        return
    end
    if panel:IsShown() then RefreshPanel() end
    Update(); UpdateProfs()
end
