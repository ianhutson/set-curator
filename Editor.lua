-- SetCurator: the weights editor (1.0.0). One set at a time: which source its weights come from,
-- every weight (change any number, Enter to apply), hit and expertise targets, hit from talents,
-- and your own sets (new, rename, delete, weapons). It is a plain frame of its own; it doesn't touch
-- any Blizzard or Edit Mode frame.
local _, ns = ...
local SC = ns.SC

local STATS = {
    { "str", "Strength" }, { "agi", "Agility" }, { "sta", "Stamina" }, { "int", "Intellect" },
    { "spi", "Spirit" }, { "ap", "Attack power" }, { "rap", "Ranged attack power" },
    { "spd", "Spell damage (all)" }, { "heal", "Healing" }, { "shadow", "Shadow damage" },
    { "fire", "Fire damage" }, { "frost", "Frost damage" }, { "arcane", "Arcane damage" },
    { "nature", "Nature damage" },
    { "holy", "Holy damage" }, { "mp5", "Mana per 5 sec" }, { "hit", "Hit, per 1%" },
    { "crit", "Crit, per 1%" }, { "haste", "Haste, per 1%" }, { "expertise", "Expertise, per 1%" },
    { "def", "Defense" }, { "dodge", "Dodge, per 1%" }, { "parry", "Parry, per 1%" },
    { "block", "Block, per 1%" }, { "blockValue", "Block value" }, { "armor", "Armor" },
    { "mhDps", "Main-hand DPS" }, { "ohDps", "Off-hand DPS" },
}
local LABEL = {}
for _, s in ipairs(STATS) do LABEL[s[1]] = s[2] end
SC.STAT_LABELS = LABEL
STATS[#STATS + 1] = { "rangedDps", "Ranged or wand DPS" }
LABEL.rangedDps = "Ranged or wand DPS"

local MODES = {
    ["2H"] = "Two-hander", DW = "Dual wield", SHIELD = "One-hander + shield",
    CASTER = "Staff, or one-hander + off-hand item",
}
local function ModeText(set)
    if set.weapons ~= "ANY" then return MODES[set.weapons] or set.weapons end
    local o, parts = set.offhand or {}, {}
    if o.weapon then parts[#parts + 1] = "a second weapon" end
    if o.shield then parts[#parts + 1] = "a shield" end
    if o.holdable then parts[#parts + 1] = "an off-hand item" end
    return "Two-hander, or one-hander + " .. table.concat(parts, " or ")
end

local E, Ask
local ROWS = 15

local function SetByKey(key)
    for _, s in ipairs(SC.class.sets) do if s.key == key then return s end end
end

local function Num(v)
    if not v then return "0" end
    if v == math.floor(v) then return tostring(v) end
    return (("%.3f"):format(v):gsub("0+$", ""):gsub("%.$", ""))
end

-- A small "type a name" box. Plain frame, so it doesn't depend on the popup system.
local function AskName(title, default, onOk)
    if not Ask then
        Ask = CreateFrame("Frame", "SetCuratorAsk", UIParent, "BasicFrameTemplateWithInset")
        Ask:SetSize(300, 110)
        Ask:SetPoint("CENTER", 0, 120)
        Ask:SetFrameStrata("DIALOG")
        Ask:EnableMouse(true)
        Ask.box = CreateFrame("EditBox", nil, Ask, "InputBoxTemplate")
        Ask.box:SetSize(250, 22)
        Ask.box:SetPoint("TOP", 0, -36)
        Ask.box:SetAutoFocus(true)
        Ask.box:SetMaxLetters(32)
        Ask.ok = CreateFrame("Button", nil, Ask, "UIPanelButtonTemplate")
        Ask.ok:SetSize(100, 22)
        Ask.ok:SetPoint("BOTTOMLEFT", 30, 12)
        Ask.ok:SetText("OK")
        Ask.cancel = CreateFrame("Button", nil, Ask, "UIPanelButtonTemplate")
        Ask.cancel:SetSize(100, 22)
        Ask.cancel:SetPoint("BOTTOMRIGHT", -30, 12)
        Ask.cancel:SetText("Cancel")
        Ask.cancel:SetScript("OnClick", function() Ask:Hide() end)
        Ask.box:SetScript("OnEscapePressed", function() Ask:Hide() end)
        local function done() local t = Ask.box:GetText(); Ask:Hide(); if Ask.cb then Ask.cb(t) end end
        Ask.ok:SetScript("OnClick", done)
        Ask.box:SetScript("OnEnterPressed", done)
    end
    if Ask.TitleText then Ask.TitleText:SetText(title) end
    Ask.cb = onOk
    Ask.box:SetText(default or "")
    Ask:Show()
    Ask.box:SetFocus()
    Ask.box:HighlightText()
end

-- Weapons choices for your own sets: the ones this class's built-in sets use.
local function WeaponChoices()
    local list, seen = {}, {}
    for _, def in ipairs(SC.class.defaultSets or SC.class.sets) do
        local o = def.offhand or {}
        local id = (def.weapons or "") .. (o.weapon and "w" or "") .. (o.shield and "s" or "") .. (o.holdable and "h" or "")
        if not seen[id] then seen[id] = true; list[#list + 1] = { weapons = def.weapons, offhand = def.offhand } end
    end
    return list
end

local Refresh

-- 1.0.1: finish the box being typed in while its own set is still the one shown. Clicking a button
-- doesn't take focus from an edit box, so changing set first would save the number to the wrong set.
local function Leave()
    for _, box in ipairs(E.boxes) do if box:HasFocus() then box:ClearFocus() end end
    for _, box in ipairs({ E.hitT, E.expT, E.talent }) do if box:HasFocus() then box:ClearFocus() end end
end

-- Fill a box, remembering the text so that leaving it unchanged saves nothing.
local function Show(box, text)
    if box:HasFocus() then return end
    box.shown = text
    box:SetText(text)
end

local function Commit(box)
    if box:GetText() == box.shown then return end
    local set = SetByKey(E.key)
    if not set then return end
    local v = tonumber(box:GetText())
    if not v then box:SetText(Num(SC.Weights(set)[box.stat])); return end
    local srcv = (set.weights or {})[box.stat] or 0
    SC.db.weights[set.key] = SC.db.weights[set.key] or {}
    if math.abs(v - srcv) < 1e-9 then SC.db.weights[set.key][box.stat] = nil else SC.db.weights[set.key][box.stat] = v end
    if not next(SC.db.weights[set.key]) then SC.db.weights[set.key] = nil end
    SC.ComputeSoon()
    Refresh()
end

local function CommitTarget(box)
    if box:GetText() == box.shown then return end
    local set = SetByKey(E.key)
    if not set then return end
    local txt = box:GetText()
    local v = tonumber(txt)
    if box.kind == "talent" then
        SC.db.baseMinOver[set.key] = SC.db.baseMinOver[set.key] or {}
        SC.db.baseMinOver[set.key].hit = v
        if not next(SC.db.baseMinOver[set.key]) then SC.db.baseMinOver[set.key] = nil end
        SC.BuildSets()
    else
        SC.db.targets[set.key] = SC.db.targets[set.key] or {}
        SC.db.targets[set.key][box.stat] = v
        if not next(SC.db.targets[set.key]) then SC.db.targets[set.key] = nil end
    end
    SC.ComputeSoon()
    Refresh()
end

local function Make()
    E = CreateFrame("Frame", "SetCuratorEditor", UIParent, "BasicFrameTemplateWithInset")
    E:SetSize(560, 640)
    E:SetPoint("CENTER", 300, 0)
    E:SetFrameStrata("HIGH")
    E:SetMovable(true)
    E:EnableMouse(true)
    E:SetClampedToScreen(true)
    E:RegisterForDrag("LeftButton")
    E:SetScript("OnDragStart", E.StartMoving)
    E:SetScript("OnDragStop", E.StopMovingOrSizing)
    tinsert(UISpecialFrames, "SetCuratorEditor")
    if E.TitleText then E.TitleText:SetText("SetCurator: weights") end

    -- which set
    E.prev = CreateFrame("Button", nil, E, "UIPanelButtonTemplate")
    E.prev:SetSize(28, 22)
    E.prev:SetPoint("TOPLEFT", 12, -30)
    E.prev:SetText("<")
    E.next = CreateFrame("Button", nil, E, "UIPanelButtonTemplate")
    E.next:SetSize(28, 22)
    E.next:SetPoint("TOPRIGHT", -12, -30)
    E.next:SetText(">")
    E.title = E:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    E.title:SetPoint("TOP", 0, -34)
    local function step(d)
        Leave()
        local sets = SC.class.sets
        local i = 1
        for k, s in ipairs(sets) do if s.key == E.key then i = k end end
        i = (i - 1 + d) % #sets + 1
        E.key = sets[i].key
        Refresh()
    end
    E.prev:SetScript("OnClick", function() step(-1) end)
    E.next:SetScript("OnClick", function() step(1) end)

    -- source
    E.source = CreateFrame("Button", nil, E, "UIPanelButtonTemplate")
    E.source:SetSize(260, 22)
    E.source:SetPoint("TOPLEFT", 14, -60)
    E.source:SetScript("OnClick", function()
        Leave()
        local set = SetByKey(E.key)
        local list = set and set.sources or {}
        if #list < 2 then return end
        local cur = SC.ActiveSource(set)
        local i = 1
        for k, src in ipairs(list) do if src == cur then i = k end end
        SC.SetSource(set, list[i % #list + 1].id)
        Refresh()
    end)
    E.source:SetScript("OnEnter", function(self)
        local set = SetByKey(E.key)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Weight source")
        for _, src in ipairs(set and set.sources or {}) do
            local on = src == SC.ActiveSource(set)
            GameTooltip:AddLine((on and "> " or "   ") .. src.name, on and 0.25 or 1, 1, on and 0.25 or 1)
            if src.url then GameTooltip:AddLine("      " .. src.url, 0.6, 0.6, 0.6) end
        end
        GameTooltip:AddLine("Click to switch. Switching clears your edits to this set's weights.", 0.7, 0.8, 1, true)
        GameTooltip:Show()
    end)
    E.source:SetScript("OnLeave", function() GameTooltip:Hide() end)
    E.reset = CreateFrame("Button", nil, E, "UIPanelButtonTemplate")
    E.reset:SetSize(120, 22)
    E.reset:SetPoint("LEFT", E.source, "RIGHT", 8, 0)
    E.reset:SetText("Undo my edits")
    E.reset:SetScript("OnClick", function()
        Leave()
        local set = SetByKey(E.key)
        if not set then return end
        SC.db.weights[set.key], SC.db.targets[set.key], SC.db.baseMinOver[set.key] = nil, nil, nil
        SC.Rebuild(false)
        Refresh()
    end)
    E.note = E:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    E.note:SetPoint("TOPLEFT", 16, -88)
    E.note:SetWidth(530)
    E.note:SetJustifyH("LEFT")
    E.note:SetWordWrap(true)

    local head = E:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    head:SetPoint("TOPLEFT", 16, -122)
    head:SetText("Weights: how much one point of each stat is worth. Type a number, press Enter. |cffff9933Orange|r = your edit.")

    E.boxes = {}
    for i, st in ipairs(STATS) do
        local col, row = (i - 1) >= ROWS and 1 or 0, (i - 1) % ROWS
        local x, y = 16 + col * 270, -140 - row * 22
        local lab = E:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        lab:SetPoint("TOPLEFT", x, y - 4)
        lab:SetWidth(170)
        lab:SetJustifyH("LEFT")
        lab:SetText(st[2])
        local box = CreateFrame("EditBox", nil, E, "InputBoxTemplate")
        box:SetSize(64, 20)
        box:SetPoint("TOPLEFT", x + 176, y)
        box:SetAutoFocus(false)
        box:SetMaxLetters(8)
        box.stat, box.label = st[1], lab
        box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
        box:SetScript("OnEscapePressed", function(self) self.cancel = true; self:ClearFocus() end)
        box:SetScript("OnEditFocusLost", function(self)
            if self.cancel then self.cancel = nil; Refresh(); return end
            Commit(self)
        end)
        E.boxes[#E.boxes + 1] = box
    end

    -- targets
    local ty = -140 - ROWS * 22 - 8
    local thead = E:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    thead:SetPoint("TOPLEFT", 16, ty)
    thead:SetText("Targets: hit and expertise count fully up to the target. Empty = the source's own.")
    local function targetBox(label, x, kind, stat)
        local lab = E:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        lab:SetPoint("TOPLEFT", x, ty - 22)
        lab:SetText(label)
        local box = CreateFrame("EditBox", nil, E, "InputBoxTemplate")
        box:SetSize(44, 20)
        box:SetPoint("LEFT", lab, "RIGHT", 8, 0)
        box:SetAutoFocus(false)
        box:SetMaxLetters(5)
        box.kind, box.stat = kind, stat
        box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
        box:SetScript("OnEscapePressed", function(self) self.cancel = true; self:ClearFocus() end)
        box:SetScript("OnEditFocusLost", function(self)
            if self.cancel then self.cancel = nil; Refresh(); return end
            CommitTarget(self)
        end)
        return box
    end
    E.hitT = targetBox("Hit target %", 16, "target", "hit")
    E.talent = targetBox("Hit from talents %", 180, "talent", "hit")
    E.expT = targetBox("Expertise target %", 380, "target", "expertise")

    E.priority = E:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    E.priority:SetPoint("TOPLEFT", 16, ty - 50)
    E.priority:SetWidth(530)
    E.priority:SetJustifyH("LEFT")
    E.priority:SetWordWrap(true)

    -- your own sets
    E.new = CreateFrame("Button", nil, E, "UIPanelButtonTemplate")
    E.new:SetSize(150, 22)
    E.new:SetPoint("BOTTOMLEFT", 12, 40)
    E.new:SetText("New set from this")
    E.new:SetScript("OnClick", function()
        Leave()
        local set = SetByKey(E.key)
        AskName("Name your new set", (set and set.name or "My set") .. " copy", function(name)
            local key, err = SC.NewSet(name, set)
            if key then E.key = key; Refresh() elseif err then SC.Print(err) end
        end)
    end)
    E.rename = CreateFrame("Button", nil, E, "UIPanelButtonTemplate")
    E.rename:SetSize(90, 22)
    E.rename:SetPoint("LEFT", E.new, "RIGHT", 6, 0)
    E.rename:SetText("Rename")
    E.rename:SetScript("OnClick", function()
        local set = SetByKey(E.key)
        if not (set and set.custom) then return end
        AskName("Rename " .. set.name, set.name, function(name)
            local ok, err = SC.RenameSet(SetByKey(E.key), name)
            if not ok and err then SC.Print(err) end
            Refresh()
        end)
    end)
    E.delete = CreateFrame("Button", nil, E, "UIPanelButtonTemplate")
    E.delete:SetSize(90, 22)
    E.delete:SetPoint("LEFT", E.rename, "RIGHT", 6, 0)
    E.delete:SetText("Delete")
    E.delete:SetScript("OnClick", function(self)
        Leave()
        local set = SetByKey(E.key)
        if not (set and set.custom) then return end
        if not self.armed then self.armed = true; self:SetText("Sure?"); return end
        self.armed = nil
        SC.DeleteSet(set)
        E.key = SC.class.sets[1].key
        Refresh()
    end)
    E.weapons = CreateFrame("Button", nil, E, "UIPanelButtonTemplate")
    E.weapons:SetSize(530, 22)
    E.weapons:SetPoint("BOTTOMLEFT", 12, 12)
    E.weapons:SetScript("OnClick", function()
        local set = SetByKey(E.key)
        if not (set and set.custom) then return end
        local list = WeaponChoices()
        local i = 0
        for k, c in ipairs(list) do
            if c.weapons == set.weapons and ModeText({ weapons = c.weapons, offhand = c.offhand }) == ModeText(set) then i = k end
        end
        local c = list[i % #list + 1]
        set.custom.weapons, set.custom.offhand = c.weapons, SC.CopyTable(c.offhand)
        SC.Rebuild(false)
        Refresh()
    end)
    E:SetScript("OnShow", function() Refresh() end)
end

Refresh = function()
    if not E or not E:IsShown() then return end
    local set = SetByKey(E.key) or SC.class.sets[1]
    E.key = set.key
    E.title:SetText("|cff" .. set.color .. set.name .. "|r" .. (set.custom and "  |cffaaaaaa(yours)|r" or ""))
    local src = SC.ActiveSource(set)
    E.source:SetText("Source: " .. (src and src.name or "built in") .. ((set.sources and #set.sources > 1) and "  (click to switch)" or ""))
    local notes = {}
    if src and src.url then notes[#notes + 1] = "|cffaaaaaa" .. src.url .. "|r" end
    if src and src.note then notes[#notes + 1] = src.note end
    if set.sim then notes[#notes + 1] = ("Trinket sims: %s (%s)."):format(set.sim.source or "sim", SC.db.trinketSims and "on" or "off; /sc trinkets on") end
    E.note:SetText(table.concat(notes, "\n"))
    local w, over = SC.Weights(set), SC.db.weights[set.key] or {}
    for _, box in ipairs(E.boxes) do
        Show(box, Num(w[box.stat]))
        local edited = over[box.stat] ~= nil
        box.label:SetTextColor(edited and 1 or 0.85, edited and 0.6 or 0.85, edited and 0.2 or 0.85)
    end
    local model = SC.SetModel(set)
    local hitSeg = model.caps and model.caps.hit and model.caps.hit[1]
    local expSeg = model.caps and model.caps.expertise and model.caps.expertise[1]
    Show(E.hitT, hitSeg and hitSeg.to and Num(hitSeg.to) or "")
    Show(E.expT, expSeg and expSeg.to and Num(expSeg.to) or "")
    Show(E.talent, set.baseMin and set.baseMin.hit and Num(set.baseMin.hit) or "")
    -- priority, highest weight first (per point; % stats are per 1%)
    local list = {}
    for k, v in pairs(w) do if v and v > 0 and LABEL[k] then list[#list + 1] = { k, v } end end
    table.sort(list, function(a, b) return a[2] > b[2] end)
    local parts = {}
    for i = 1, math.min(8, #list) do
        local k = list[i][1]
        local name = LABEL[k]:gsub(", per 1%%", "")
        if k == "hit" and hitSeg and hitSeg.to then name = name .. " to " .. Num(hitSeg.to) .. "%" end
        if k == "expertise" and expSeg and expSeg.to then name = name .. " to " .. Num(expSeg.to) .. "%" end
        parts[#parts + 1] = name
    end
    E.priority:SetText("Priority by weight: " .. table.concat(parts, " > ")
        .. "\n|cff888888Hit, crit, haste, expertise, dodge, parry and block are per 1%, so they read high; everything else is per point.|r")
    local own = set.custom ~= nil
    E.rename:SetEnabled(own)
    E.delete:SetEnabled(own)
    if not E.delete.armed then E.delete:SetText("Delete") end
    E.weapons:SetText("Weapons: " .. ModeText(set) .. (own and "  (click to change)" or "  (built-in sets keep theirs)"))
    E.weapons:SetEnabled(own)
    E.reset:SetEnabled((SC.db.weights[set.key] or SC.db.targets[set.key] or SC.db.baseMinOver[set.key]) and true or false)
end
SC.RefreshEditor = function() if Refresh then Refresh() end end

function SC.OpenEditor(key)
    if not SC.active then return end
    if not E then Make() else Leave() end
    E.key = key or E.key or SC.class.sets[1].key
    E:Show()
    Refresh()
end
