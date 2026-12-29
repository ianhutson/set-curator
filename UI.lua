-- SetCurator: slot badges, the quest reward marker and the /sc window.
local _, ns = ...
local L, SC = ns.Logic, ns.SC

----------------------------------------------------------------------------------------------------
-- Slot badges: colored letters = in that set, grey = backup or "once you can use it"; red = SELL
----------------------------------------------------------------------------------------------------
local function BadgeText(r)
    local parts = {}
    for _, set in ipairs(SC.class.sets) do
        if r.sets and r.sets[set.key] then
            parts[#parts + 1] = "|cff" .. set.color .. set.tag .. "|r"
        elseif (r.backup and r.backup[set.key]) or (r.later and r.later[set.key]) then
            parts[#parts + 1] = "|cff888888" .. set.tag .. "|r"
        end
    end
    return table.concat(parts, " ")
end

-- tint r, g, b, a, label, label r, g, b
local SELL_LOOK = {
    vendor = { 1, 0, 0, 0.30, "SELL", 1, 0.35, 0.35 },
    junk   = { 0.5, 0.5, 0.5, 0.35, "JUNK", 0.8, 0.8, 0.8 },
    acct   = { 1, 0.5, 0, 0.25, "SELL?", 1, 0.65, 0.2 },
}

local function Overlay(button)
    local o = button.SetCuratorOverlay
    if o then return o end
    o = CreateFrame("Frame", nil, button)
    o:SetAllPoints()
    o:SetFrameLevel(button:GetFrameLevel() + 6)
    o.tint = o:CreateTexture(nil, "OVERLAY")
    o.tint:SetPoint("TOPLEFT", 2, -2)
    o.tint:SetPoint("BOTTOMRIGHT", -2, 2)
    o.tint:SetColorTexture(1, 0, 0, 0.28)
    o.sell = o:CreateFontString(nil, "OVERLAY")
    o.sell:SetFont(STANDARD_TEXT_FONT, 9, "OUTLINE")
    o.sell:SetPoint("BOTTOM", 0, 3)
    o.sell:SetTextColor(1, 0.35, 0.35)
    o.sell:SetText("SELL")
    o.tag = o:CreateFontString(nil, "OVERLAY")
    o.tag:SetFont(STANDARD_TEXT_FONT, 9, "OUTLINE")
    o.tag:SetPoint("TOPLEFT", 2, -2)
    o.tag:SetPoint("TOPRIGHT", -1, -2)
    o.tag:SetJustifyH("LEFT")
    o.tag:SetWordWrap(true)
    button.SetCuratorOverlay = o
    return o
end

local function Decorate(button, key, rec)
    local r = rec or (key and SC.byLoc[key])
    if not SC.db or not SC.db.badges or not r or not r.d or not r.d.gear then
        if button.SetCuratorOverlay then button.SetCuratorOverlay:Hide() end
        return
    end
    local o = Overlay(button)
    local text = BadgeText(r)
    o.tag:SetText(text)
    o.tag:SetShown(text ~= "")
    local look = r.sell and SELL_LOOK[r.sell]
    if look then
        o.tint:SetColorTexture(look[1], look[2], look[3], look[4])
        o.sell:SetText(look[5])
        o.sell:SetTextColor(look[6], look[7], look[8])
    end
    o.tint:SetShown(look ~= nil)
    o.sell:SetShown(look ~= nil)
    o:SetShown(text ~= "" or look ~= nil)
end

local function DecorateContainer(frame)
    if not frame or not frame:IsShown() or not frame.EnumerateValidItems then return end
    for _, button in frame:EnumerateValidItems() do
        local ok, bag = pcall(button.GetBagID, button)
        button.SetCuratorNative = true
        if ok and bag then Decorate(button, "b:" .. bag .. ":" .. button:GetID()) end
    end
end

local function DecorateBank()
    if not BankPanel or not BankPanel:IsShown() or not BankPanel.EnumerateValidItems then return end
    for button in BankPanel:EnumerateValidItems() do
        local ok, bag, slot = pcall(function() return button:GetBankTabID(), button:GetContainerSlotID() end)
        button.SetCuratorNative = true
        if ok and bag and slot then Decorate(button, "b:" .. bag .. ":" .. slot) end
    end
end

SC.DecorateBank = DecorateBank

----------------------------------------------------------------------------------------------------
-- Other bag addons (Bagnon, Baganator, AdiBags, ArkInventory, BetterBags ...). Their item buttons
-- aren't in Blizzard's bag frames, so they're found by looking at the buttons on screen: a button
-- counts only if it says which item it holds (a link it carries, or a bag and slot whose item has
-- the same icon the button is showing). Action bar and other secure buttons are never touched.
----------------------------------------------------------------------------------------------------
local foreign = setmetatable({}, { __mode = "k" })   -- buttons matched before; rechecked cheaply
local byId

local function BuildById()
    byId = {}
    for _, r in ipairs(SC.owned) do
        if r.where ~= "equip" and r.d and r.d.id then
            local cur = byId[r.d.id]
            if not cur or (r.sell and not cur.sell) then byId[r.d.id] = r end
        end
    end
end

local function IsItemLink(v) return type(v) == "string" and v:find("item:", 1, true) and v or nil end

local function ButtonLink(b)
    local bgr, info = b.BGR, b.info
    return IsItemLink(type(bgr) == "table" and bgr.itemLink)
        or IsItemLink(type(info) == "table" and (info.hyperlink or info.link))
        or IsItemLink(b.itemLink) or IsItemLink(b.hyperlink) or IsItemLink(b.link)
end

local function ButtonLoc(b)
    local bag
    for _, m in ipairs({ "GetBagID", "GetBag" }) do
        if bag == nil and type(b[m]) == "function" then
            local ok, v = pcall(b[m], b)
            if ok and type(v) == "number" then bag = v end
        end
    end
    if bag == nil then
        local v = b.bag or b.bagID or b.bagId
        if type(v) == "number" then bag = v end
    end
    if bag == nil then return end
    local slot = b.slot or b.slotID or b.slotId
    if type(slot) ~= "number" then slot = b:GetID() end
    if type(slot) == "number" and slot > 0 then return bag, slot end
end

local function ButtonIcon(b)
    local t = b.icon or b.Icon or b.IconTexture
    if not (type(t) == "table" and t.GetTexture) then
        local n = b:GetName()
        t = n and _G[n .. "IconTexture"]
    end
    if type(t) == "table" and t.GetTexture then
        local ok, v = pcall(t.GetTexture, t)
        if ok then return v end
    end
end

local function ResolveForeign(b)
    local link = ButtonLink(b)
    local bag, slot = ButtonLoc(b)
    if bag then
        local r = SC.byLoc["b:" .. bag .. ":" .. slot]
        if r and r.d then
            if link then
                if C_Item.GetItemInfoInstant(link) == r.d.id then return r end
            else
                local tex = ButtonIcon(b)
                local info = C_Container.GetContainerItemInfo(bag, slot)
                if tex and ((info and info.iconFileID == tex) or (not info and r.d.icon == tex)) then return r end
            end
        end
    end
    if link then
        local id = C_Item.GetItemInfoInstant(link)
        return id and byId and byId[id] or nil
    end
end

local function LooksSecure(f)
    if f.action ~= nil or f.SetCuratorNative then return true end
    local ok, t = pcall(f.GetAttribute, f, "type")
    return ok and t ~= nil
end

local function DecorateForeign(b)
    local r = ResolveForeign(b)
    if r then
        foreign[b] = true
        Decorate(b, nil, r)
    elseif foreign[b] and b.SetCuratorOverlay then
        b.SetCuratorOverlay:Hide()
    end
    return r ~= nil
end

local function ScanForeign(full)
    if not SC.db or not SC.owned then return end
    if not byId then BuildById() end
    local seen = 0
    if full then
        local f = EnumerateFrames()
        while f do
            if not f:IsForbidden() and f:IsObjectType("Button") and f:IsVisible() and not LooksSecure(f) then
                local w = f:GetWidth()
                if w and w >= 18 and w <= 90 and DecorateForeign(f) then seen = seen + 1 end
            end
            f = EnumerateFrames(f)
        end
        SC.foreignSeen = seen
    else
        for b in pairs(foreign) do
            if b:IsVisible() then DecorateForeign(b) end
        end
    end
end
SC.ScanForeign = ScanForeign

local function DecorateAll()
    if ContainerFrameCombinedBags then DecorateContainer(ContainerFrameCombinedBags) end
    for i = 1, (NUM_CONTAINER_FRAMES or 13) do DecorateContainer(_G["ContainerFrame" .. i]) end
    DecorateBank()
end

----------------------------------------------------------------------------------------------------
-- Quest reward marker
----------------------------------------------------------------------------------------------------
local marked
SC.QuestUI = {
    Clear = function()
        if marked and marked.SetCuratorPick then marked.SetCuratorPick:Hide() end
        marked = nil
    end,
    Mark = function(button, reason)
        local m = button.SetCuratorPick
        if not m then
            m = CreateFrame("Frame", nil, button)
            m:SetAllPoints()
            m:SetFrameLevel(button:GetFrameLevel() + 5)
            m.border = m:CreateTexture(nil, "OVERLAY")
            m.border:SetPoint("TOPLEFT", -3, 3)
            m.border:SetPoint("BOTTOMRIGHT", 3, -3)
            m.border:SetColorTexture(0.2, 1, 0.4, 0.22)
            m.text = m:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            m.text:SetPoint("TOPLEFT", m, "BOTTOMLEFT", 2, 1)
            m.text:SetWidth(200)
            m.text:SetJustifyH("LEFT")
            button.SetCuratorPick = m
        end
        m.text:SetText("|cff40ff40SetCurator pick:|r " .. reason)
        m:Show()
        marked = button
    end,
}

----------------------------------------------------------------------------------------------------
-- Window
----------------------------------------------------------------------------------------------------
local W
local TABS
local ROWS, ROW_H = 17, 20
local WHERE = { equip = "|cff40ff40equipped|r", bag = "|cffffd100bags|r", bank = "|cffff9933bank|r", acct = "|cffff9933account bank|r" }

local function Money(c) return GetCoinTextureString and GetCoinTextureString(c) or tostring(c) end

local function ItemText(r)
    local d = r.d
    local name = d and d.name or r.link
    local color = d and d.quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[d.quality]
    if color and color.hex then return color.hex .. name .. "|r" end
    return r.link or name
end

local function SellList()
    local list, total = {}, 0
    for _, r in ipairs(SC.owned) do
        if r.sell then list[#list + 1] = r; total = total + (r.d.sellPrice or 0) end
    end
    table.sort(list, function(a, b) return (a.d.sellPrice or 0) > (b.d.sellPrice or 0) end)
    return list, total
end

-- "Hit 7.2% / 9%   Defense 431 / 440" for the set as chosen.
local function CapSummary(raw, res)
    local set = SC.SetModel(raw)
    local base = SC.ctx and SC.ctx.base or {}
    local parts = {}
    for _, stat in ipairs({ "hit", "def", "expertise" }) do
        local segs = set.caps and set.caps[stat]
        if segs and segs[1] and segs[1].to then
            local total = ns.Logic.BaseFor(set, base, stat) + (res.derived[stat] or 0)
            local target = segs[1].to
            local color = total >= target and "|cff40ff40" or "|cffff9933"
            if stat == "hit" then
                parts[#parts + 1] = ("Hit %s%.1f%%|r / %g%%"):format(color, total, target)
            elseif stat == "expertise" then
                parts[#parts + 1] = ("Expertise %s%.1f%%|r / %g%%"):format(color, total, target)
            else
                parts[#parts + 1] = ("Defense %s%d|r / %g"):format(color, total, target)
            end
        end
    end
    -- item sets in this build, with how many of their bonuses are active
    local count, sets = {}, {}
    for _, r in pairs(res.slots) do
        local st = r.d.set
        if st then count[st.name] = (count[st.name] or 0) + 1; sets[st.name] = st end
    end
    local names = {}
    for name in pairs(count) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do
        local active = 0
        for _, b in ipairs(sets[name].bonuses) do if b.n and count[name] >= b.n then active = active + 1 end end
        if active > 0 then
            parts[#parts + 1] = ("|cff40ff40%s %d/%s|r (%d bonus%s)"):format(name, count[name], sets[name].total or "?", active, active == 1 and "" or "es")
        end
    end
    return table.concat(parts, "    ")
end

local WHERE_SHORT = { equip = "|cff40ff40equipped|r", bag = "|cff40ff40bags|r", bank = "|cff40ff40bank|r", acct = "|cff40ff40account bank|r" }
local TAG_ORDER = { BiS = 1, pick = 2, alt = 3, mine = 4 }
local SLOT_NAMES = { HEAD = "Head", NECK = "Neck", SHOULDER = "Shoulder", BACK = "Back", CHEST = "Chest", WRIST = "Wrist",
    HANDS = "Hands", WAIST = "Waist", LEGS = "Legs", FEET = "Feet", FINGER = "Rings", MAINHAND = "Main hand",
    OFFHAND = "Off hand", RANGED = "Ranged", TRINKET = "Trinket", OTHER = "Other" }

-- One line per wishlist item, grouped by slot.
local function WishLines(setKey)
    local wl = SC.Wishlist(setKey)
    local order = {}
    for _, k in ipairs(SC.class.wishSlots) do order[#order + 1] = k end
    order[#order + 1] = "OTHER"
    local lines = {}
    for _, slot in ipairs(order) do
        local list = wl[slot]
        if list and #list > 0 then
            table.sort(list, function(a, b)
                local ta, tb = TAG_ORDER[a.tag] or 5, TAG_ORDER[b.tag] or 5
                if ta ~= tb then return ta < tb end
                return a.name < b.name
            end)
            for i, e in ipairs(list) do
                local own = SC.OwnedByName(e.name)
                local _, link, quality, _, _, _, _, _, _, icon = C_Item.GetItemInfo(e.name)
                if own then link, icon = own.link, own.d and own.d.icon end
                local color = own and "|cff40ff40" or "|cffffffff"
                local tag = e.tag == "BiS" and " |cffffd100BiS|r" or e.tag == "mine" and " |cff80c0ffyours|r" or ""
                lines[#lines + 1] = {
                    slotName = i == 1 and SLOT_NAMES[slot] or nil,
                    text = color .. e.name .. "|r" .. tag,
                    status = own and WHERE_SHORT[own.where] or ("|cff888888" .. (e.tag == "alt" and "alt" or "") .. "|r"),
                    icon = icon, link = link, entry = e,
                }
            end
        end
    end
    return lines
end

local function Refresh()
    if not W or not W:IsShown() then return end
    local tab = W.tab
    for i, b in ipairs(W.tabButtons) do
        if TABS[i].key == tab then b:LockHighlight() else b:UnlockHighlight() end
    end
    for _, row in ipairs(W.rows) do row:Hide(); row.link = nil end

    for _, b in ipairs(W.wishButtons or {}) do b:SetShown(tab == "wish") end
    if tab == "wish" then
        local setKey = W.wishSet or SC.class.sets[1].key
        for _, b in ipairs(W.wishButtons) do
            if b.key == setKey then b:LockHighlight() else b:UnlockHighlight() end
        end
        local lines = WishLines(setKey)
        W.offset = math.max(0, math.min(W.offset or 0, #lines - ROWS))
        for i = 1, ROWS do
            local ln, row = lines[i + W.offset], W.rows[i]
            if ln then
                row.slot:SetText(ln.slotName or "")
                row.icon:SetTexture(ln.icon)
                row.name:SetText(ln.text)
                row.where:SetText(ln.status)
                row.link, row.wish = ln.link, ln
                row:Show()
            end
        end
        W.header:SetText("")
        local set
        for _, x in ipairs(SC.class.sets) do if x.key == setKey then set = x end end
        local srcs = {}
        for _, x in ipairs(SC.class.wishSources or {}) do srcs[#srcs + 1] = x.name end
        W.footer:SetText((set.wishlist and set.wishlist.note and ("|cffff9933" .. set.wishlist.note .. "|r\n") or "")
            .. "|cff40ff40Green|r = you have it. |cffffd100BiS|r = the guide's pick; alt = alternative. Hover for where it drops."
            .. (#lines > ROWS and "  Scroll for more." or "") .. "\n|cffaaaaaa" .. table.concat(srcs, "; ") .. "|r")
        W.equip:Hide()
        W.barCheck:Hide()
        W.carryCheck:Hide()
        W.simCheck:Hide()
        return
    end

    if tab == "sell" then
        local list, total = SellList()
        W.offset = math.max(0, math.min(W.offset or 0, #list - ROWS))
        for i = 1, ROWS do
            local r, row = list[i + W.offset], W.rows[i]
            if r then
                row.slot:SetText(WHERE[r.where] or "")
                row.icon:SetTexture(r.d.icon)
                row.name:SetText(ItemText(r))
                local price = r.d.sellPrice and r.d.sellPrice > 0 and Money(r.d.sellPrice) or "|cff888888no vendor price|r"
                if r.sell == "acct" then price = "|cffff9933maybe|r  " .. price end
                row.where:SetText(price)
                row.link = r.link
                row:Show()
            end
        end
        W.header:SetText("Gear that isn't in a set, isn't a backup and isn't on a wishlist.\n|cffff5555SELL|r vendor it   |cffaaaaaaJUNK|r no vendor price   |cffff9933SELL?|r account bank, may be another character's")
        W.footer:SetText(("%d items, %s at a vendor. BoE pieces may be worth more on the AH.%s"):format(
            #list, Money(total), #list > ROWS and "  Scroll for more." or ""))
        W.equip:Hide()
        W.barCheck:Hide()
        W.carryCheck:Hide()
        W.simCheck:Hide()
        return
    end

    local raw = TABS[W.tabIndex].set
    local res = SC.best[tab]
    for i, s in ipairs(L.SLOTS) do
        local row = W.rows[i]
        local r = res and res.slots[s.key]
        row.slot:SetText(s.name)
        if r then
            row.icon:SetTexture(r.d.icon)
            local close = r.sets and r.sets[tab] == "close"
            row.name:SetText(ItemText(r) .. (close and " |cffaaaaaa(close call)|r" or ""))
            row.where:SetText(WHERE[r.where] or "")
            row.link = r.link
        else
            row.icon:SetTexture(nil)
            row.name:SetText("|cff666666nothing you own|r")
            row.where:SetText("")
        end
        row:Show()
    end
    if not res then
        W.header:SetText("|cffff5050This set is off.|r  /sc on " .. tab)
    else
        W.header:SetText(CapSummary(raw, res) .. "\n|cffaaaaaa" .. (raw.notes or "") .. "|r")
    end
    local bankNote
    if SC.char.bankTime then
        local mins = math.floor((time() - SC.char.bankTime) / 60)
        bankNote = mins < 60 and ("Bank checked %d min ago."):format(mins) or ("Bank checked %d h ago."):format(math.floor(mins / 60))
    else
        bankNote = "|cffff9933Open your bank once so SetCurator can see it.|r"
    end
    local src = raw.source
    local simNote = raw.sim and (SC.db.trinketSims and ("Trinkets: simmed values (" .. (raw.sim.source or "sim") .. ").")
        or "Trinkets: tooltip stats (trinkets mode is off).") or "Trinkets: tooltip stats; \"Use\" effects averaged over their cooldown."
    local edited = SC.db.weights[raw.key] and next(SC.db.weights[raw.key]) and " |cffff9933(edited)|r" or ""
    W.footer:SetText(bankNote .. "  " .. simNote .. "\n|cffaaaaaaWeights: " .. (src and src.name or "built in") .. edited
        .. "|cffaaaaaa" .. ((#(SC.class.guesses or {}) > 0) and ("   Guesses: " .. table.concat(SC.class.guesses, "; ") .. ".") or "") .. "|r")
    W.simCheck:SetChecked(SC.db.trinketSims ~= false)
    W.simCheck:Show()
    W.equip:SetText("Equip " .. raw.name)
    W.equip:Show()
    W.barCheck:SetChecked(not (SC.char.bar.hide and SC.char.bar.hide[raw.key]))
    W.barCheck:Show()
    W.carryCheck:SetChecked(SC.Carried(raw.key))
    W.carryCheck:Show()
end
SC.RefreshWindow = Refresh

-- Built at login, not with the main window, so it can open the first time you visit the bank.
local function MakeBankWindow()
    if SC.BankWindow then return end
    -- The banking window. It opens by itself when you open your bank and closes with it. It is a
    -- frame of its own: it is not attached to the bank window or to any bag addon.
    local BW = CreateFrame("Frame", "SetCuratorBankWindow", UIParent, "BasicFrameTemplateWithInset")
    BW:SetSize(360, 180 + 24 * #SC.class.sets + 150)
    -- 1.0.0: opens on the right side of the screen, clear of the bank window (left side)
    BW:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -60, -140)
    BW:SetFrameStrata("HIGH")
    BW:SetMovable(true)
    BW:EnableMouse(true)
    BW:SetClampedToScreen(true)
    BW:RegisterForDrag("LeftButton")
    BW:SetScript("OnDragStart", BW.StartMoving)
    BW:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, rel, x, y = self:GetPoint()
        SC.char.bankWin2 = { point = point, rel = rel, x = x, y = y }
    end)
    if BW.TitleText then BW.TitleText:SetText("SetCurator: banking") end
    BW:Hide()
    SC.BankWindow = BW

    local intro = BW:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    intro:SetPoint("TOPLEFT", 14, -32)
    intro:SetWidth(330)
    intro:SetJustifyH("LEFT")
    intro:SetText("Tick the sets you carry. Unticked sets are kept in the bank.")

    BW.checks = {}
    for i, set in ipairs(SC.class.sets) do
        local c = CreateFrame("CheckButton", nil, BW, "UICheckButtonTemplate")
        c:SetSize(24, 24)
        c:SetPoint("TOPLEFT", 12, -48 - (i - 1) * 24)
        local lab = c.Text or c.text
        if type(lab) ~= "table" or not lab.SetText then
            lab = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            lab:SetPoint("LEFT", c, "RIGHT", 2, 0)
        end
        c.label, c.key = lab, set.key
        c:SetScript("OnClick", function(self)
            SC.char.carry[self.key] = self:GetChecked() and true or false
            SC.UpdateBankButton()
            if W and W:IsShown() then Refresh() end
        end)
        BW.checks[i] = c
    end

    -- Trinkets are ignored unless this is unticked.
    local tc = CreateFrame("CheckButton", nil, BW, "UICheckButtonTemplate")
    tc:SetSize(24, 24)
    tc:SetPoint("TOPLEFT", 12, -48 - #SC.class.sets * 24 - 6)
    local tlab = tc.Text or tc.text
    if type(tlab) ~= "table" or not tlab.SetText then
        tlab = tc:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        tlab:SetPoint("LEFT", tc, "RIGHT", 2, 0)
    end
    tlab:SetText("Ignore trinkets (never move them)")
    tc:SetScript("OnClick", function(self)
        SC.char.bankTrinkets = (not self:GetChecked()) or nil
        SC.UpdateBankButton()
    end)
    BW.trinketCheck = tc

    local listTop = -48 - #SC.class.sets * 24 - 38
    BW.list = BW:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    BW.list:SetPoint("TOPLEFT", 14, listTop)
    BW.list:SetWidth(330)
    BW.list:SetJustifyH("LEFT")
    BW.list:SetJustifyV("TOP")
    if BW.list.SetWordWrap then BW.list:SetWordWrap(true) end

    BW.move = CreateFrame("Button", nil, BW, "UIPanelButtonTemplate")
    BW.move:SetSize(200, 24)
    BW.move:SetPoint("BOTTOM", 0, 12)
    BW.move:SetScript("OnClick", function() SC.BankMove() end)

    local function Names(list, max)
        local t = {}
        for i, r in ipairs(list) do
            if i > max then t[#t + 1] = ("and %d more"):format(#list - max); break end
            t[#t + 1] = r.link or (r.d and r.d.name) or "?"
        end
        return table.concat(t, ", ")
    end

    -- Called whenever the bank opens or closes, a box is ticked, or items have moved.
    function SC.UpdateBankButton()
        if not SC.BankOpen() then BW:Hide(); return end
        local d, w = SC.BankPlan()
        for _, c in ipairs(BW.checks) do
            local set
            for _, s in ipairs(SC.class.sets) do if s.key == c.key then set = s end end
            local carried = SC.Carried(c.key)
            c:SetChecked(carried)
            c.label:SetText(("|cff%s%s|r  %s"):format(set.color, set.name, carried and "in your bags" or "|cffaaaaaain the bank|r"))
        end
        BW.trinketCheck:SetChecked(SC.char.bankTrinkets ~= true)
        local lines = {}
        if #d + #w == 0 then
            lines[1] = "|cff40ff40Everything is where you want it.|r"
        else
            if #d > 0 then lines[#lines + 1] = ("|cffffd100Into the bank (%d):|r %s"):format(#d, Names(d, 6)) end
            if #w > 0 then lines[#lines + 1] = ("|cffffd100Out of the bank (%d):|r %s"):format(#w, Names(w, 6)) end
        end
        if not SC.char.bankTime then lines[#lines + 1] = "|cffff9933The bank hasn't been read yet; give it a second.|r" end
        BW.list:SetText(table.concat(lines, "\n\n"))
        BW.move:SetText(#d + #w > 0 and ("Move %d pieces"):format(#d + #w) or "Nothing to move")
        if BW.move.SetEnabled then BW.move:SetEnabled(#d + #w > 0) end
        if not BW:IsShown() and not SC.bankWinClosed then
            -- a place you dragged it to since 1.0.0 (older saved places were on top of the bank window)
            local p = SC.char.bankWin2
            if p then BW:ClearAllPoints(); BW:SetPoint(p.point, UIParent, p.rel, p.x, p.y) end
            BW:Show()
        end
    end
    -- Closing it with its X keeps it closed until the next time you open the bank.
    BW:SetScript("OnHide", function() if SC.BankOpen() then SC.bankWinClosed = true end end)
end

local function MakeWindow()
    TABS = {}
    for _, s in ipairs(SC.class.sets) do TABS[#TABS + 1] = { key = s.key, label = s.name, set = s } end
    TABS[#TABS + 1] = { key = "wish", label = "Wishlist" }
    TABS[#TABS + 1] = { key = "sell", label = "Sell list" }

    W = CreateFrame("Frame", "SetCuratorFrame", UIParent, "BasicFrameTemplateWithInset")
    W:SetSize(700, 580)
    W:SetPoint("CENTER")
    W:SetMovable(true)
    W:EnableMouse(true)
    W:RegisterForDrag("LeftButton")
    W:SetScript("OnDragStart", W.StartMoving)
    W:SetScript("OnDragStop", W.StopMovingOrSizing)
    W:SetFrameStrata("HIGH")
    tinsert(UISpecialFrames, "SetCuratorFrame")
    if W.TitleText then W.TitleText:SetText("SetCurator") end
    W.tab, W.tabIndex = TABS[1].key, 1

    -- 1.0.0: tabs wrap onto more rows when there are many sets; everything below moves down.
    W.tabButtons = {}
    local x, y, maxW = 10, -30, W:GetWidth() - 10
    for i, t in ipairs(TABS) do
        local b = CreateFrame("Button", nil, W, "UIPanelButtonTemplate")
        b:SetHeight(22)
        b:SetText(t.set and ("|cff" .. t.set.color .. t.label .. "|r") or t.label)
        b:SetWidth(b:GetFontString():GetStringWidth() + 16)
        if x + b:GetWidth() > maxW and x > 10 then x, y = 10, y - 24 end
        b:SetPoint("TOPLEFT", x, y)
        x = x + b:GetWidth() + 2
        b:SetScript("OnClick", function() W.tab, W.tabIndex, W.offset = t.key, i, 0; Refresh() end)
        W.tabButtons[i] = b
    end
    local top = y - 28   -- below the last row of tabs

    W.wishButtons = {}
    local wx, wy = 14, top
    for _, set in ipairs(SC.class.sets) do
        local b = CreateFrame("Button", nil, W, "UIPanelButtonTemplate")
        b:SetHeight(20)
        b:SetText("|cff" .. set.color .. set.name .. "|r")
        b:SetWidth(b:GetFontString():GetStringWidth() + 14)
        if wx + b:GetWidth() > maxW and wx > 14 then wx, wy = 14, wy - 22 end
        b:SetPoint("TOPLEFT", wx, wy)
        wx = wx + b:GetWidth() + 2
        b.key = set.key
        b:SetScript("OnClick", function() W.wishSet, W.offset = set.key, 0; Refresh() end)
        b:Hide()
        W.wishButtons[#W.wishButtons + 1] = b
    end
    local rowsTop = math.min(top - 30, wy - 26)
    W:SetHeight(580 + (-88 - rowsTop))

    W.header = W:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    W.header:SetPoint("TOPLEFT", 14, top)
    W.header:SetWidth(670)
    W.header:SetJustifyH("LEFT")

    W.rows = {}
    for i = 1, ROWS do
        local row = CreateFrame("Button", nil, W)
        row:SetSize(670, ROW_H)
        row:SetPoint("TOPLEFT", 14, rowsTop - (i - 1) * ROW_H)
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        row.slot = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        row.slot:SetPoint("LEFT", 0, 0)
        row.slot:SetWidth(70)
        row.slot:SetJustifyH("LEFT")
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(16, 16)
        row.icon:SetPoint("LEFT", 72, 0)
        row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.name:SetPoint("LEFT", 92, 0)
        row.name:SetWidth(460)
        row.name:SetJustifyH("LEFT")
        row.name:SetWordWrap(false)
        row.where = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.where:SetPoint("RIGHT", 0, 0)
        row.where:SetJustifyH("RIGHT")
        row:SetScript("OnEnter", function(self)
            local w = W.tab == "wish" and self.wish
            if not self.link and not w then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if self.link then GameTooltip:SetHyperlink(self.link) else GameTooltip:SetText(w.entry.name) end
            if w then
                local e = w.entry
                local src = e.src and SC.class.wishSources[e.src]
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine("From: " .. (e.from or "?"), 1, 0.82, 0, true)
                if src then GameTooltip:AddLine("Listed by " .. src.name, 0.6, 0.8, 1, true) end
                if not self.link then GameTooltip:AddLine("(Item details show once the game has seen this item.)", 0.6, 0.6, 0.6, true) end
            end
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        row:SetScript("OnClick", function(self)
            if self.link and IsModifiedClick() then HandleModifiedItemClick(self.link) end
        end)
        W.rows[i] = row
    end
    W:EnableMouseWheel(true)
    W:SetScript("OnMouseWheel", function(_, delta)
        if W.tab == "sell" or W.tab == "wish" then W.offset = (W.offset or 0) - delta * 3; Refresh() end
    end)

    W.footer = W:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    W.footer:SetPoint("BOTTOMLEFT", 14, 40)
    W.footer:SetWidth(670)
    W.footer:SetJustifyH("LEFT")

    W.equip = CreateFrame("Button", nil, W, "UIPanelButtonTemplate")
    W.equip:SetSize(180, 24)
    W.equip:SetPoint("BOTTOMLEFT", 12, 10)
    W.equip:SetScript("OnClick", function() if W.tab ~= "sell" then SC.EquipSet(W.tab) end end)

    -- One checkbox per set tab: whether that set has a button on the bar.
    W.barCheck = CreateFrame("CheckButton", nil, W, "UICheckButtonTemplate")
    W.barCheck:SetSize(24, 24)
    W.barCheck:SetPoint("LEFT", W.equip, "RIGHT", 8, 0)
    local label = W.barCheck.Text or W.barCheck.text
    if type(label) ~= "table" or not label.SetText then
        label = W.barCheck:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        label:SetPoint("LEFT", W.barCheck, "RIGHT", 2, 0)
    end
    label:SetText("Button on the bar")
    W.barCheck:SetScript("OnClick", function(self)
        local key = W.tab
        if key == "wish" or key == "sell" then return end
        SC.char.bar.hide = SC.char.bar.hide or {}
        SC.char.bar.hide[key] = (not self:GetChecked()) or nil
        if SC.UpdateBar then SC.UpdateBar() end
    end)

    -- One more per set tab: whether that set's gear stays in your bags or lives in the bank.
    W.carryCheck = CreateFrame("CheckButton", nil, W, "UICheckButtonTemplate")
    W.carryCheck:SetSize(24, 24)
    W.carryCheck:SetPoint("LEFT", W.barCheck, "RIGHT", 118, 0)
    local clabel = W.carryCheck.Text or W.carryCheck.text
    if type(clabel) ~= "table" or not clabel.SetText then
        clabel = W.carryCheck:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        clabel:SetPoint("LEFT", W.carryCheck, "RIGHT", 2, 0)
    end
    clabel:SetText("Keep in bags")
    W.carryCheck:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Where this set's gear lives")
        GameTooltip:AddLine("Ticked: in your bags. Unticked: in the bank.", 1, 1, 1, true)
        GameTooltip:AddLine("At the bank, SetCurator offers to move pieces that are in the wrong place. A piece shared with a bags set stays in your bags.", 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end)
    W.carryCheck:SetScript("OnLeave", function() GameTooltip:Hide() end)
    W.carryCheck:SetScript("OnClick", function(self)
        local key = W.tab
        if key == "wish" or key == "sell" then return end
        SC.char.carry[key] = self:GetChecked() and true or false
        if SC.UpdateBankButton then SC.UpdateBankButton() end
    end)

    -- 1.0.0: the weights editor for the set on this tab
    W.edit = CreateFrame("Button", nil, W, "UIPanelButtonTemplate")
    W.edit:SetSize(110, 22)
    W.edit:SetPoint("BOTTOMRIGHT", -12, 10)
    W.edit:SetText("Edit weights")
    W.edit:SetScript("OnClick", function()
        if SC.OpenEditor then SC.OpenEditor((W.tab ~= "wish" and W.tab ~= "sell") and W.tab or nil) end
    end)
    -- trinkets mode, for every set at once
    W.simCheck = CreateFrame("CheckButton", nil, W, "UICheckButtonTemplate")
    W.simCheck:SetSize(24, 24)
    W.simCheck:SetPoint("LEFT", W.carryCheck, "RIGHT", 96, 0)
    local slabel = W.simCheck.Text or W.simCheck.text
    if type(slabel) ~= "table" or not slabel.SetText then
        slabel = W.simCheck:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        slabel:SetPoint("LEFT", W.simCheck, "RIGHT", 2, 0)
    end
    slabel:SetText("Trinket sims")
    W.simCheck:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Trinkets mode")
        GameTooltip:AddLine("On: in sets with a trinket sim, each simmed trinket counts as its simulated DPS gain instead of its tooltip.", 1, 1, 1, true)
        GameTooltip:AddLine("Off: every trinket counts for its tooltip stats. Healer and PvP sets always use the tooltip.", 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end)
    W.simCheck:SetScript("OnLeave", function() GameTooltip:Hide() end)
    W.simCheck:SetScript("OnClick", function(self) SC.SetTrinketSims(self:GetChecked()) end)

    local legend = W:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    legend:SetPoint("BOTTOMRIGHT", -130, 8)
    local parts = {}
    for _, s in ipairs(SC.class.sets) do parts[#parts + 1] = "|cff" .. s.color .. s.tag .. "|r " .. s.name end
    legend:SetText(table.concat(parts, "  "))
    legend:SetWidth(120)
    legend:Hide()   -- 1.0.0: with many sets the tag list no longer fits; tags show on the bar and tooltips
    legend:SetJustifyH("RIGHT")

    W:SetScript("OnShow", Refresh)
    W:Hide()
end

function SC.ToggleWindow()
    if not W then MakeWindow() end
    W:SetShown(not W:IsShown())
end


----------------------------------------------------------------------------------------------------
-- Set bar: one button per set, click to equip. Its own small frame; it doesn't touch any Blizzard
-- or Edit Mode frame. Drag the grip on the left to move it.
----------------------------------------------------------------------------------------------------
local Bar

local function UpdateBar()
    if not Bar then return end
    local cfg = SC.char.bar
    Bar:SetShown(cfg.shown and true or false)
    Bar.grip:SetShown(not cfg.locked)
    local x = cfg.locked and 3 or 15
    for _, b in ipairs(Bar.buttons) do
        if SC.Enabled(b.set) and not (cfg.hide and cfg.hide[b.set.key]) then
            b:ClearAllPoints()
            b:SetPoint("LEFT", Bar, "LEFT", x, 0)
            x = x + b:GetWidth() + 2
            b.mark:SetShown(SC.char.lastSet == b.set.key)
            b:Show()
        else
            b:Hide()
        end
    end
    Bar:SetWidth(math.max(x + 1, 20))
end
SC.UpdateBar = UpdateBar

local function PlaceBar()
    local cfg = SC.char.bar
    Bar:ClearAllPoints()
    if cfg.point then
        Bar:SetPoint(cfg.point, UIParent, cfg.rel or cfg.point, cfg.x or 0, cfg.y or 0)
    else
        Bar:SetPoint("CENTER", UIParent, "CENTER", 0, -220)
    end
end

local function MakeBar()
    Bar = CreateFrame("Frame", "SetCuratorBar", UIParent)
    Bar:SetSize(200, 26)
    Bar:SetFrameStrata("MEDIUM")
    Bar:SetMovable(true)
    Bar:SetClampedToScreen(true)
    local bg = Bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.55)

    local grip = CreateFrame("Button", nil, Bar)
    grip:SetSize(10, 22)
    grip:SetPoint("LEFT", 2, 0)
    local gt = grip:CreateTexture(nil, "ARTWORK")
    gt:SetAllPoints()
    gt:SetColorTexture(0.6, 0.6, 0.6, 0.8)
    grip:RegisterForDrag("LeftButton")
    grip:SetScript("OnDragStart", function() Bar:StartMoving() end)
    grip:SetScript("OnDragStop", function()
        Bar:StopMovingOrSizing()
        local point, _, rel, px, py = Bar:GetPoint(1)
        local cfg = SC.char.bar
        cfg.point, cfg.rel, cfg.x, cfg.y = point, rel, px, py
    end)
    grip:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("SetCurator sets")
        GameTooltip:AddLine("Drag to move. Right-click for settings and to choose which sets have a button.", 1, 1, 1, true)
        GameTooltip:AddLine("/sc bar lock hides this grip.", 1, 1, 1, true)
        GameTooltip:AddLine("/sc bar hides the bar, /sc bar reset re-centers it.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    grip:SetScript("OnLeave", function() GameTooltip:Hide() end)
    Bar.grip = grip

    -- Right-click the grip: a small list of the sets, each with a tick for "has a button here".
    -- It is a plain frame of its own, so it doesn't depend on any dropdown menu system.
    local menu = CreateFrame("Frame", "SetCuratorBarMenu", UIParent, "BasicFrameTemplateWithInset")
    menu:SetSize(210, 58 + 24 * #SC.class.sets + 56)
    menu:SetFrameStrata("DIALOG")
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    if menu.TitleText then menu.TitleText:SetText("Buttons on the bar") end
    menu:Hide()
    menu.checks = {}
    for i, set in ipairs(SC.class.sets) do
        local c = CreateFrame("CheckButton", nil, menu, "UICheckButtonTemplate")
        c:SetSize(24, 24)
        c:SetPoint("TOPLEFT", 12, -30 - (i - 1) * 24)
        local lab = c.Text or c.text
        if type(lab) ~= "table" or not lab.SetText then
            lab = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            lab:SetPoint("LEFT", c, "RIGHT", 2, 0)
        end
        lab:SetText("|cff" .. set.color .. set.name .. "|r")
        c.key = set.key
        c:SetScript("OnClick", function(self)
            SC.char.bar.hide = SC.char.bar.hide or {}
            SC.char.bar.hide[self.key] = (not self:GetChecked()) or nil
            if SC.UpdateBar then SC.UpdateBar() end
            if W and W:IsShown() then Refresh() end
        end)
        menu.checks[i] = c
    end
    -- 1.0.1: opens the sets window (weights, sources, targets, your own sets) on the set you last put on
    menu.settings = CreateFrame("Button", nil, menu, "UIPanelButtonTemplate")
    menu.settings:SetSize(180, 22)
    menu.settings:SetPoint("BOTTOM", 0, 12)
    menu.settings:SetText("Settings")
    menu.settings:SetScript("OnClick", function()
        menu:Hide()
        if SC.OpenEditor then SC.OpenEditor(SC.char.lastSet) end
    end)
    -- 1.1.0: the dungeon item reminders, on or off
    local rc = CreateFrame("CheckButton", nil, menu, "UICheckButtonTemplate")
    rc:SetSize(24, 24)
    rc:SetPoint("BOTTOMLEFT", 12, 38)
    local rl = rc.Text or rc.text
    if type(rl) ~= "table" or not rl.SetText then
        rl = rc:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        rl:SetPoint("LEFT", rc, "RIGHT", 2, 0)
    end
    rl:SetText("Dungeon reminders")
    rc:SetScript("OnClick", function(self) SC.RemindCommand(self:GetChecked() and "on" or "off") end)
    menu:HookScript("OnShow", function() rc:SetChecked(not SC.db.remind.off) end)
    function SC.ToggleBarMenu()
        if menu:IsShown() then menu:Hide(); return end
        for _, c in ipairs(menu.checks) do
            c:SetChecked(not (SC.char.bar.hide and SC.char.bar.hide[c.key]))
        end
        menu:ClearAllPoints()
        menu:SetPoint("BOTTOMLEFT", Bar, "TOPLEFT", 0, 6)
        menu:Show()
        GameTooltip:Hide()
    end
    grip:RegisterForClicks("RightButtonUp")
    grip:SetScript("OnClick", function(_, button) if button == "RightButton" then SC.ToggleBarMenu() end end)

    Bar.buttons = {}
    for _, set in ipairs(SC.class.sets) do
        local b = CreateFrame("Button", nil, Bar)
        b.set = set
        local r, g, bl = tonumber(set.color:sub(1, 2), 16) / 255, tonumber(set.color:sub(3, 4), 16) / 255, tonumber(set.color:sub(5, 6), 16) / 255
        local tex = b:CreateTexture(nil, "BACKGROUND")
        tex:SetAllPoints()
        tex:SetColorTexture(r * 0.25, g * 0.25, bl * 0.25, 0.9)
        b.mark = b:CreateTexture(nil, "BORDER")   -- underline on the set you last equipped from here
        b.mark:SetPoint("BOTTOMLEFT")
        b.mark:SetPoint("BOTTOMRIGHT")
        b.mark:SetHeight(2)
        b.mark:SetColorTexture(r, g, bl, 1)
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.18)
        b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        b.text:SetPoint("CENTER")
        b.text:SetText("|cff" .. set.color .. (set.short or set.name) .. "|r")
        b:SetSize(math.max(30, b.text:GetStringWidth() + 12), 22)
        b:SetScript("OnClick", function() SC.EquipSet(set.key) end)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(set.name, r, g, bl)
            if set.notes then GameTooltip:AddLine(set.notes, 1, 1, 1, true) end
            local res = SC.best and SC.best[set.key]
            if res then
                local caps = CapSummary(set, res)
                if caps ~= "" then GameTooltip:AddLine(caps, 1, 1, 1, true) end
            end
            GameTooltip:AddLine("Click to put it on from your bags (not in combat).", 0.6, 0.8, 1, true)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        Bar.buttons[#Bar.buttons + 1] = b
    end
    PlaceBar()
    UpdateBar()
end

function SC.BarCommand(arg)
    local cfg = SC.char.bar
    if arg == "lock" then cfg.locked = true
    elseif arg == "unlock" then cfg.locked = false
    elseif arg == "reset" then cfg.point, cfg.rel, cfg.x, cfg.y, cfg.shown, cfg.locked = nil, nil, nil, nil, true, false
    elseif arg == "on" or arg == "show" then cfg.shown = true
    elseif arg == "off" or arg == "hide" then cfg.shown = false
    else cfg.shown = not cfg.shown end
    if not Bar then MakeBar() end
    if arg == "reset" then PlaceBar() end
    UpdateBar()
    return cfg
end

----------------------------------------------------------------------------------------------------
-- Hooks
----------------------------------------------------------------------------------------------------
function SC.SetupUI()
    MakeBankWindow()
    local function hookFrame(frame)
        if frame and frame.UpdateItems and not frame.SetCuratorHooked then
            hooksecurefunc(frame, "UpdateItems", DecorateContainer)
            frame.SetCuratorHooked = true
        end
    end
    hookFrame(ContainerFrameCombinedBags)
    for i = 1, (NUM_CONTAINER_FRAMES or 13) do hookFrame(_G["ContainerFrame" .. i]) end
    if BankPanel then
        for _, fn in ipairs({ "RefreshAllItemsForSelectedTab", "GenerateItemSlotsForSelectedTab", "RefreshBankPanel" }) do
            if BankPanel[fn] then hooksecurefunc(BankPanel, fn, function() C_Timer.After(0, DecorateBank) end) end
        end
    end
    MakeBar()
    SC.OnUpdate = function()
        local t0 = debugprofilestop and debugprofilestop()
        byId = nil
        DecorateAll()
        pcall(ScanForeign, true)
        Refresh()
        UpdateBar()
        if t0 then SC.Timed("redraw", debugprofilestop() - t0) end
    end
    -- Other bag addons open and scroll without telling anyone, so look again on a timer: matched
    -- buttons twice a second, a full look every 2 seconds (not in combat).
    local tick = 0
    C_Timer.NewTicker(0.5, function()
        tick = tick + 1
        if not SC.active then return end
        pcall(ScanForeign, tick % 4 == 0 and not InCombatLockdown())
    end)
end

-- 1.0.0: sets were added, removed or renamed. The windows are built from the set list, so they are
-- built again (the old frames are hidden and dropped).
function SC.RebuildUI()
    local wasShown, tab = W and W:IsShown(), W and W.tab
    if W then W:Hide(); W = nil end
    if Bar then Bar:Hide(); Bar = nil end
    if _G.SetCuratorBarMenu then _G.SetCuratorBarMenu:Hide() end
    if SC.BankWindow then SC.BankWindow:Hide(); SC.BankWindow = nil end
    MakeBankWindow()
    MakeBar()
    if wasShown then
        MakeWindow()
        for i, t in ipairs(TABS) do if t.key == tab then W.tab, W.tabIndex = t.key, i end end
        W:Show()
    end
end

----------------------------------------------------------------------------------------------------
-- 1.1.0: dungeon item reminders. The Argent Dawn trinket belongs in Stratholme, Scholomance and
-- Naxxramas, the Drakefire Amulet in Onyxia's Lair. On entering an instance with the wrong one on (or
-- the right one still in your bags) a small window offers the swap; one click makes it. Swapping back
-- uses the trinket or neck the current set would wear. Nothing changes without a click, and gear is
-- never touched in combat. The window is a frame of its own.
----------------------------------------------------------------------------------------------------
local REM = {
    dawn = { ids = { [12846] = true, [13209] = true, [19812] = true },
             names = { ["argent dawn commission"] = true, ["seal of the dawn"] = true, ["rune of the dawn"] = true },
             zones = { [329] = true, [289] = true, [533] = true, ["stratholme"] = true, ["scholomance"] = true, ["naxxramas"] = true },
             label = "Argent Dawn trinket", invs = { 13, 14 } },
    ony = { ids = { [16309] = true }, names = { ["drakefire amulet"] = true },
            zones = { [249] = true, ["onyxia's lair"] = true }, label = "Drakefire Amulet", invs = { 2 } },
}
local RemWin, remSkip, remQueued, remTest

local function RemIs(kind, link)
    if not link then return false end
    local id, name = tonumber(link:match("item:(%d+)")), link:match("%[(.-)%]")
    return (id and REM[kind].ids[id]) or (name and REM[kind].names[name:lower()]) or false
end

-- "dawn", "ony", "other" (any other instance or battleground), or nil out in the world
local function RemZone()
    if remTest then return remTest end
    if not IsInInstance() then return nil end
    local name, _, _, _, _, _, _, id = GetInstanceInfo()
    for kind, k in pairs(REM) do
        if k.zones[id or 0] or k.zones[(name or ""):lower()] then return kind end
    end
    return "other"
end

local function RemBags(test)
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local link = C_Container.GetContainerItemLink(bag, slot)
            if link and test(link) then return link, bag, slot end
        end
    end
end

local function RemSet()
    for _, s in ipairs(SC.class.sets) do if s.key == SC.char.lastSet then return s end end
    for _, s in ipairs(SC.class.sets) do if SC.Enabled(s) then return s end end
end

local function RemWorn(kind)
    for _, inv in ipairs(REM[kind].invs) do
        if RemIs(kind, GetInventoryItemLink("player", inv)) then return inv end
    end
end

-- What the current set would wear in those slots from what you carry, without the special items.
local function RemPicks(kind)
    local raw = RemSet()
    if not raw then return {} end
    local L, carried = ns.Logic, {}
    for _, r in ipairs(SC.pool or {}) do
        if (r.where == "equip" or r.where == "bag") and not RemIs("dawn", r.link) and not RemIs("ony", r.link) then
            carried[#carried + 1] = r
        end
    end
    local res = L.Optimize(SC.SetModel(raw), SC.Weights(raw), carried, SC.ctx, SC.Opts())
    if kind == "ony" then return { res.slots.NECK } end
    local t = {}
    if res.slots.TRINKET1 then t[#t + 1] = res.slots.TRINKET1 end
    if res.slots.TRINKET2 then t[#t + 1] = res.slots.TRINKET2 end
    return t
end

-- The slot a special item goes in: an empty one, else the worn trinket worth less to the set.
local function RemSlotFor(kind)
    local invs = REM[kind].invs
    if #invs == 1 then return invs[1] end
    local raw, worst, low = RemSet(), invs[#invs], nil
    for _, inv in ipairs(invs) do
        local link = GetInventoryItemLink("player", inv)
        if not link then return inv end
        for _, r in ipairs(SC.pool or {}) do
            if raw and r.where == "equip" and r.inv == inv then
                local v = ns.Logic.Optimize(SC.SetModel(raw), SC.Weights(raw), { r }, SC.ctx, { noSets = true }).total or 0
                if not low or v < low then low, worst = v, inv end
            end
        end
    end
    return worst
end

local function RemSwapBack(kind, inv)
    local out = SC.char.remindOut and SC.char.remindOut[inv]
    local function free(link)   -- in the bags, so it can go on
        return RemBags(function(l) return l == link end)
    end
    if out and out.set == SC.char.lastSet and free(out.link) then return out.link end
    for _, r in ipairs(RemPicks(kind)) do if free(r.link) then return r.link end end
end

-- The swaps this place calls for: { link, inv, why }
local function RemActions()
    local zone, list = RemZone(), {}
    if not zone then return list end
    for _, kind in ipairs({ "dawn", "ony" }) do
        if SC.db.remind[kind] ~= false then
            local worn = RemWorn(kind)
            if zone == kind and not worn then
                local link = RemBags(function(l) return RemIs(kind, l) end)
                if link then list[#list + 1] = { link = link, inv = RemSlotFor(kind), special = true, why = "not equipped" } end
            elseif zone ~= kind and worn then
                local link, best = GetInventoryItemLink("player", worn), SC.best[SC.char.lastSet or ""]
                local wanted = false   -- the set itself picked it: leave it on
                for _, r in pairs(best and best.slots or {}) do if r.link == link then wanted = true end end
                local back = not wanted and RemSwapBack(kind, worn)
                if back then list[#list + 1] = { link = back, inv = worn, why = REM[kind].label .. " is still on" } end
            end
        end
    end
    return list
end

local RemCheck
local function RemPutOn(list)
    if InCombatLockdown() then SC.Print("can't change gear in combat. The reminder stays up."); return end
    if CursorHasItem() then ClearCursor() end
    local i = 0
    local function step()
        i = i + 1
        local a = list[i]
        if not a or InCombatLockdown() then C_Timer.After(0.6, function() RemCheck(true) end); return end
        local _, bag, slot = RemBags(function(l) return l == a.link end)
        if bag then
            local old = GetInventoryItemLink("player", a.inv)
            C_Container.PickupContainerItem(bag, slot)
            PickupInventoryItem(a.inv)
            if CursorHasItem() then ClearCursor() end
            SC.char.remindOut = SC.char.remindOut or {}
            SC.char.remindOut[a.inv] = a.special and old and { link = old, set = SC.char.lastSet } or nil
        end
        C_Timer.After(0.3, step)
    end
    step()
end

local function MakeRemWin()
    RemWin = CreateFrame("Frame", "SetCuratorReminder", UIParent, "BasicFrameTemplateWithInset")
    RemWin:SetSize(330, 150)
    RemWin:SetFrameStrata("HIGH")
    RemWin:SetClampedToScreen(true)
    RemWin:SetMovable(true)
    RemWin:EnableMouse(true)
    RemWin:RegisterForDrag("LeftButton")
    RemWin:SetScript("OnDragStart", RemWin.StartMoving)
    RemWin:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, rel, x, y = self:GetPoint(1)
        SC.char.remindWin = { point = point, rel = rel, x = x, y = y }
    end)
    local p = SC.char.remindWin
    if p then RemWin:SetPoint(p.point, UIParent, p.rel, p.x, p.y) else RemWin:SetPoint("TOP", UIParent, "TOP", 0, -190) end
    if RemWin.TitleText then RemWin.TitleText:SetText("SetCurator: wrong gear for this place") end
    RemWin.rows = {}
    for i = 1, 2 do
        local b = CreateFrame("Button", nil, RemWin)
        b:SetSize(300, 32)
        b:SetPoint("TOPLEFT", 16, -30 - (i - 1) * 36)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetSize(30, 30)
        b.icon:SetPoint("LEFT")
        b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        b.text:SetPoint("LEFT", b.icon, "RIGHT", 8, 0)
        b.text:SetWidth(258)
        b.text:SetJustifyH("LEFT")
        b:SetScript("OnEnter", function(self)
            if not self.link then return end
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:SetHyperlink(self.link)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        RemWin.rows[i] = b
    end
    RemWin.go = CreateFrame("Button", nil, RemWin, "UIPanelButtonTemplate")
    RemWin.go:SetSize(180, 26)
    RemWin.go:SetPoint("BOTTOMLEFT", 14, 12)
    RemWin.go:SetScript("OnClick", function() RemPutOn(RemWin.list or {}) end)
    RemWin.no = CreateFrame("Button", nil, RemWin, "UIPanelButtonTemplate")
    RemWin.no:SetSize(110, 26)
    RemWin.no:SetPoint("BOTTOMRIGHT", -14, 12)
    RemWin.no:SetText("Not now")
    local function dismiss() remSkip, remTest = true, nil; RemWin:Hide() end
    RemWin.no:SetScript("OnClick", dismiss)
    if RemWin.CloseButton then RemWin.CloseButton:SetScript("OnClick", dismiss) end
    RemWin:Hide()
end

RemCheck = function(after)
    if not SC.active or SC.db.remind.off then if RemWin then RemWin:Hide() end; return end
    if InCombatLockdown() or remSkip then return end
    local ok, list = pcall(RemActions)
    if not ok then SC.remindErr = tostring(list); return end
    if #list == 0 then
        remTest = nil
        if RemWin then RemWin:Hide() end
        return
    end
    if not RemWin then MakeRemWin() end
    if after == true and RemWin:IsShown() then SC.Print("that swap didn't go through; click again or swap it by hand.") end
    RemWin.list = list
    for i, row in ipairs(RemWin.rows) do
        local a = list[i]
        row:SetShown(a and true or false)
        if a then
            row.link = a.link
            row.icon:SetTexture(C_Item.GetItemIconByID(a.link) or 134400)
            row.text:SetText("Equip " .. a.link .. "\n|cffaaaaaa" .. (a.special and "it's in your bags, " or "") .. a.why .. "|r")
        end
    end
    RemWin:SetHeight(#list > 1 and 150 or 114)
    RemWin.go:SetText(#list > 1 and "Equip both" or "Equip it")
    if not RemWin:IsShown() then
        RemWin:Show()
        if PlaySound and SOUNDKIT and SOUNDKIT.RAID_WARNING then PlaySound(SOUNDKIT.RAID_WARNING) end
    end
end

local RemSoon
RemSoon = function(delay)
    if remQueued then return end
    remQueued = true
    C_Timer.After(delay, function()
        remQueued = false
        if SC.active and (#(SC.pool or {}) == 0 or not SC.ctx) then RemSoon(2) return end   -- gear not read yet (just logged in)
        RemCheck()
    end)
end

local remEv = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_REGEN_ENABLED" }) do remEv:RegisterEvent(e) end
remEv:SetScript("OnEvent", function(_, event)
    if not SC.active then return end
    if event == "PLAYER_ENTERING_WORLD" then
        remSkip, remTest = false, nil
        if RemWin then RemWin:Hide() end
        RemSoon(2)
    elseif RemZone() then
        RemSoon(1.5)   -- putting on a set takes the trinket off again, so look once it has settled
    end
end)

-- /sc remind [on|off | dawn on|off | ony on|off | test strat|ony|other]
function SC.RemindCommand(rest)
    local a, b = rest:lower():match("^(%S*)%s*(%S*)$")
    local cfg = SC.db.remind
    if a == "test" then
        local z = ({ strat = "dawn", scholo = "dawn", dawn = "dawn", ony = "ony", other = "other" })[b]
        if not z then SC.Print("/sc remind test strat | ony | other"); return end
        remSkip, remTest = false, z
        SC.remindErr = nil
        RemCheck()
        if SC.remindErr then SC.Print("reminder error: " .. SC.remindErr)
        elseif not (RemWin and RemWin:IsShown()) then SC.Print("nothing to swap there with what you're wearing and carrying.") end
        return
    elseif REM[a] and (b == "on" or b == "off") then
        cfg[a] = b == "on"
    elseif a == "on" or a == "off" then
        cfg.off = a == "off" or nil
    end
    SC.Print(("dungeon reminders %s; Argent Dawn trinket %s, Onyxia neck %s."):format(cfg.off and "off" or "on",
        cfg.dawn == false and "off" or "on", cfg.ony == false and "off" or "on"))
    RemCheck()
end
