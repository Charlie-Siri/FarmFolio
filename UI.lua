-- UI: the catalog window. One tab per gathering profession this character has; each lists what that profession
-- gathers with the skill it needs, the latest AH price and supply, and where to farm it. The best-paying items you
-- can gather now are highlighted. Opens with /folio, or the Farm Folio button on the professions window and the AH.
local _, ns = ...
local log = ns.Logger("UI")
local L = ns.L

local W, H = 680, 500
local ROW_H = 20
local TOP = -88
local BEST = 3            -- highlight this many of the best-paying items you can gather
local COLS = {            -- key, label, x (from the row's left), width, justify, sortable
    { key = "name", label = L["Item"], x = 24, w = 230, j = "LEFT" },
    { key = "skill", label = L["Skill"], x = 256, w = 40, j = "RIGHT" },
    { key = "price", label = L["Price"], x = 300, w = 96, j = "RIGHT" },
    { key = "listed", label = L["Listed"], x = 400, w = 54, j = "RIGHT" },
    { key = "where", label = L["Where to farm"], x = 466, w = 180, j = "LEFT", nosort = true },
}

local frame, content, statusText, emptyText, fullButton, onlyCheck, bonusCheck
local tabs, rows, headers = {}, {}, {}
local rowData = {}

local function Gray(t) return "|cff888888" .. t .. "|r" end
local function CurrentTab()
    local mine = ns.MyProfessions()
    for _, p in ipairs(mine) do if p.id == ns.db.settings.tab then return p end end
    return mine[1]
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------
local function ShowTooltip(row)
    local d = row.data
    if not d then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetItemByID(d.item)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("|cff8fd14fFarm Folio|r")
    local price = d.price
    if price and price.p > 0 then
        GameTooltip:AddLine((L["Cheapest on the AH: %s each, %d listed"]):format(ns.Money(price.p), price.q), 1, 1, 1)
        GameTooltip:AddLine((L["From: %s, %s"]):format(L[price.src or "?"], ns.Ago(price.t)), 0.7, 0.7, 0.7)
    elseif price then
        GameTooltip:AddLine((L["Not on sale when last checked (%s, %s): nobody is selling it."]):format(L[price.src or "?"], ns.Ago(price.t)), 1, 0.82, 0.25, true)
    else
        GameTooltip:AddLine(L["No AH price yet: open the AH (a full scan by any addon fills in every price)."], 0.7, 0.7, 0.7, true)
    end
    local skill = d.skill
    local mine = ns.Skill(d.prof)
    if skill then
        GameTooltip:AddLine((L["Needs %s %d"]):format(d.profName, skill) .. (mine and (L[" (you have %d)"]):format(mine.rank) or ""),
            mine and mine.rank >= skill and 0.4 or 1, mine and mine.rank >= skill and 1 or 0.4, 0.4)
    elseif d.e.levels then
        GameTooltip:AddLine(L["Skill not known"], 0.7, 0.7, 0.7)
    else
        GameTooltip:AddLine(L["Required skill not confirmed yet"], 1, 0.82, 0.25)
    end
    local e = d.e
    if e.levels then
        GameTooltip:AddLine((L["Skin creatures level %d-%d: %s"]):format(e.levels[1], e.levels[2], e.hint and L[e.hint] or ""), 1, 1, 1, true)
    end
    if e.nodes then
        local nodes = {}
        for i, node in ipairs(e.nodes) do nodes[i] = L[node] end
        GameTooltip:AddLine((e.main and L["Gathered from: %s"] or L["Bonus find from: %s"]):format(table.concat(nodes, ", ")), 1, 1, 1, true)
    end
    if e.zones and #e.zones > 0 then
        GameTooltip:AddLine(e.levels and L["Where those creatures are:"] or L["Most nodes (spawn points):"], 1, 0.82, 0)
        for _, z in ipairs(e.zones) do
            GameTooltip:AddDoubleLine("  " .. ns.ZoneName(z[1]), tostring(z[2]), 1, 1, 1, 0.8, 0.8, 0.8)
        end
    end
    if d.best then GameTooltip:AddLine(L["One of the best-paying things you can gather right now."], 0.4, 1, 0.4, true) end
    GameTooltip:Show()
end

local function CreateRow(i)
    local row = CreateFrame("Button", nil, content)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("RIGHT", content, "RIGHT", 0, 0)
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.08)
    row.best = row:CreateTexture(nil, "BACKGROUND")
    row.best:SetAllPoints()
    row.best:SetColorTexture(0.3, 0.9, 0.3, 0.14)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(ROW_H - 2, ROW_H - 2)
    row.icon:SetPoint("LEFT", 2, 0)
    row.cells = {}
    for c, col in ipairs(COLS) do
        local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("LEFT", row, "LEFT", col.x, 0)
        fs:SetWidth(col.w)
        fs:SetJustifyH(col.j)
        if fs.SetWordWrap then fs:SetWordWrap(false) end
        row.cells[c] = fs
    end
    row:SetScript("OnEnter", ShowTooltip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row:SetScript("OnClick", function(self)
        if self.data and IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then
            ChatEdit_InsertLink(ns.ItemLink(self.data.item))
        end
    end)
    rows[i] = row
    return row
end

---------------------------------------------------------------------------
-- Building the list
---------------------------------------------------------------------------
local function Build(prof)
    wipe(rowData)
    local s = ns.db.settings
    local mine = ns.Skill(prof.id)
    local rank = mine and mine.rank or 0
    for _, e in ipairs(ns.Catalog[prof.id] or {}) do
        local canGather = e.skill and rank >= e.skill
        local isBonus = not e.main and not e.levels
        if (not s.onlyGatherable or canGather) and (s.bonus or not isBonus) then
            local price = ns.Price(e.item)
            rowData[#rowData + 1] = { item = e.item, e = e, prof = prof.id, profName = prof.name, skill = e.skill,
                price = price, value = price and price.p or -1, listed = price and price.q or -1, canGather = canGather,
                bonus = isBonus, name = ns.ItemName(e.item) or ("~" .. e.item) }
        end
    end
    -- The best-paying items you can gather now (with a price and something actually listed or sellable).
    local ranked = {}
    for _, d in ipairs(rowData) do if d.canGather and d.value > 0 then ranked[#ranked + 1] = d end end
    table.sort(ranked, function(a, b) return a.value > b.value end)
    for i = 1, math.min(BEST, #ranked) do ranked[i].best = true end
    local sort = s.sort
    table.sort(rowData, function(a, b)
        if sort == "skill" then
            local sa, sb = a.skill or 999, b.skill or 999
            if sa ~= sb then return sa < sb end
        elseif sort == "listed" then
            if a.listed ~= b.listed then return a.listed > b.listed end
        elseif sort == "name" then
            if a.name ~= b.name then return a.name < b.name end
        else
            if a.value ~= b.value then return a.value > b.value end
        end
        return a.item < b.item
    end)
end

local function WhereText(d)
    local e = d.e
    if e.zones and e.zones[1] then
        local z = e.zones[1]
        return ("%s %s"):format(ns.ZoneName(z[1]), Gray("(" .. z[2] .. ")"))
    end
    if e.hint then return Gray(L[e.hint]) end
    return Gray("-")
end

local function Draw()
    for i, d in ipairs(rowData) do
        local row = rows[i] or CreateRow(i)
        row.data = d
        row.icon:SetTexture(ns.ItemIcon(d.item))
        row.icon:SetDesaturated(not d.canGather)
        local name = ns.ItemName(d.item)
        local nameText = name or (L["item %d"]):format(d.item)
        if not d.canGather then nameText = Gray(nameText) elseif d.best then nameText = "|cff7dff7d" .. nameText .. "|r" end
        if d.bonus then nameText = nameText .. Gray(L[" bonus"]) end
        row.cells[1]:SetText(nameText)
        local skillText = d.skill and tostring(d.skill) or "?"
        row.cells[2]:SetText(d.canGather and ("|cff40ff40" .. skillText .. "|r") or ("|cffff6060" .. skillText .. "|r"))
        if d.price and d.price.p > 0 then
            row.cells[3]:SetText(ns.Money(d.price.p))
            row.cells[4]:SetText(tostring(d.price.q))
        elseif d.price then
            row.cells[3]:SetText(L["|cffffd040not listed|r"])
            row.cells[4]:SetText("0")
        else
            row.cells[3]:SetText(Gray(L["no price"]))
            row.cells[4]:SetText(Gray("-"))
        end
        row.cells[5]:SetText(WhereText(d))
        if d.best then row.best:Show() else row.best:Hide() end
        row:Show()
    end
    for i = #rowData + 1, #rows do rows[i]:Hide(); rows[i].data = nil end
    content:SetHeight(math.max(#rowData * ROW_H, 1))
end

local function UpdateStatus()
    local realm = ns.Realm()
    local parts = {}
    if realm.fullAt then parts[#parts + 1] = (L["Prices from the full AH scan %s"]):format(ns.Ago(realm.fullAt))
    else parts[#parts + 1] = L["No full AH scan read yet: open the AH and press Full scan"] end
    if _G.AuctionTidesDB then parts[#parts + 1] = L["newer Auction Tides prices used"] end
    statusText:SetText(table.concat(parts, "  ·  "))
    local cd = ns.FullCooldown()
    if cd > 0 then
        fullButton:SetText((L["Full scan %d:%02d"]):format(math.floor(cd / 60), cd % 60))
        fullButton:SetEnabled(false)
    else
        fullButton:SetText(L["Full scan"])
        fullButton:SetEnabled(ns.ahOpen and true or false)
    end
end

function ns.Refresh()
    if not frame or not frame:IsShown() then return end
    local mine = ns.MyProfessions()
    -- Tabs: only the gathering professions this character has.
    local x = 12
    for i, p in ipairs(ns.PROFESSIONS) do
        local tab = tabs[i]
        local s = ns.Skill(p.id)
        if s then
            tab:SetText(("%s %s"):format(p.name, "|cffffffff" .. s.rank .. "|r"))
            tab:SetWidth(math.max(110, (tab:GetFontString() and tab:GetFontString():GetStringWidth() or 90) + 24))
            tab:ClearAllPoints()
            tab:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -30)
            x = x + tab:GetWidth() + 4
            tab:Show()
        else
            tab:Hide()
        end
    end
    local current = CurrentTab()
    for i, p in ipairs(ns.PROFESSIONS) do tabs[i]:SetEnabled(not current or current.id ~= p.id) end
    onlyCheck:SetChecked(ns.db.settings.onlyGatherable)
    bonusCheck:SetChecked(ns.db.settings.bonus)
    for _, h in ipairs(headers) do
        local col = h.col
        h.text:SetText(col.label .. (ns.db.settings.sort == col.key and " |cffffd100v|r" or ""))
    end
    if not current then
        wipe(rowData)
        emptyText:SetText(L["This character has no gathering profession.\n\nLearn Herbalism, Mining or Skinning and its catalog shows up here: what it gathers, what it sells for on the AH, and where to farm it."])
        emptyText:Show()
    else
        emptyText:Hide()
        Build(current)
    end
    Draw()
    UpdateStatus()
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local function CreateWindow()
    frame = CreateFrame("Frame", "FarmFolioFrame", UIParent, "BasicFrameTemplateWithInset")
    frame:SetSize(W, H)
    local pos = ns.db.settings.window
    if pos and pos.point then frame:SetPoint(pos.point, UIParent, pos.relPoint, pos.x, pos.y) else frame:SetPoint("CENTER") end
    frame:SetFrameStrata("HIGH")
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, px, py = self:GetPoint()
        ns.db.settings.window = { point = point, relPoint = relPoint, x = px, y = py }
    end)
    frame:Hide()
    tinsert(UISpecialFrames, "FarmFolioFrame")
    frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    frame.title:SetPoint("TOP", 0, -5)
    frame.title:SetText(L["Farm Folio: what's worth farming"])

    for i, p in ipairs(ns.PROFESSIONS) do
        local tab = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        tab:SetHeight(22)
        tab:SetScript("OnClick", function()
            ns.db.settings.tab = p.id
            log.info("Tab: %s", p.name)
            ns.Refresh()
        end)
        tabs[i] = tab
    end

    onlyCheck = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    onlyCheck:SetSize(22, 22)
    onlyCheck:SetPoint("TOPLEFT", 12, -56)
    onlyCheck.label = onlyCheck:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    onlyCheck.label:SetPoint("LEFT", onlyCheck, "RIGHT", 2, 0)
    onlyCheck.label:SetText(L["Only what I can gather"])
    onlyCheck:SetScript("OnClick", function(self) ns.db.settings.onlyGatherable = self:GetChecked() and true or false; ns.Refresh() end)
    bonusCheck = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    bonusCheck:SetSize(22, 22)
    bonusCheck:SetPoint("LEFT", onlyCheck.label, "RIGHT", 16, 0)
    bonusCheck.label = bonusCheck:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bonusCheck.label:SetPoint("LEFT", bonusCheck, "RIGHT", 2, 0)
    bonusCheck.label:SetText(L["Bonus finds (gems, stones, seeds...)"])
    bonusCheck:SetScript("OnClick", function(self) ns.db.settings.bonus = self:GetChecked() and true or false; ns.Refresh() end)

    fullButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    fullButton:SetSize(126, 22)
    fullButton:SetPoint("TOPRIGHT", -14, -30)
    fullButton:SetScript("OnClick", function() ns.RequestFullScan() end)
    fullButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(L["Full AH scan"])
        GameTooltip:AddLine(L["Every price at once. The server allows one every 15 minutes for all addons together; a scan by another addon is read too."], 1, 1, 1, true)
        GameTooltip:Show()
    end)
    fullButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

    for c, col in ipairs(COLS) do
        local h = CreateFrame("Button", nil, frame)
        h:SetSize(col.w, 16)
        h:SetPoint("TOPLEFT", frame, "TOPLEFT", 14 + col.x, TOP + 4)
        h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        h.text:SetAllPoints()
        h.text:SetJustifyH(col.j)
        h.col = col
        if not col.nosort then
            h:SetScript("OnClick", function()
                ns.db.settings.sort = col.key == "name" and "name" or (col.key == "price" and "price") or col.key
                ns.Refresh()
            end)
        end
        headers[c] = h
    end

    local scroll = CreateFrame("ScrollFrame", "FarmFolioScroll", frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 14, TOP - 14)
    scroll:SetPoint("BOTTOMRIGHT", -32, 30)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(W - 50, 1)
    scroll:SetScrollChild(content)

    emptyText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    emptyText:SetPoint("TOP", 0, TOP - 40)
    emptyText:SetWidth(W - 100)
    statusText = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    statusText:SetPoint("BOTTOMLEFT", 14, 10)
    statusText:SetPoint("RIGHT", -14, 0)
    statusText:SetJustifyH("LEFT")

    frame:SetScript("OnShow", function() ns.ScanProfessions(); ns.Refresh() end)
    -- the Full scan button's countdown
    local tick = 0
    frame:SetScript("OnUpdate", function(_, elapsed)
        tick = tick + elapsed
        if tick >= 1 then tick = 0; UpdateStatus() end
    end)
end

function ns.ShowWindow(profID)
    if not frame then CreateWindow() end
    if profID then ns.db.settings.tab = profID end
    if frame:IsShown() then ns.Refresh() else frame:Show() end
end

function ns.ToggleWindow()
    if frame and frame:IsShown() then frame:Hide() else ns.ShowWindow() end
end

ns.Listen("PRICES", function() ns.Refresh() end)
ns.Listen("STATE", function() if frame and frame:IsShown() then UpdateStatus() end end)
ns.Listen("PROFESSIONS", function() ns.Refresh(); ns.UpdateButtons() end)
ns.On("GET_ITEM_INFO_RECEIVED", function() if frame and frame:IsShown() then ns.After(0.2, "ItemInfoRefresh", ns.Refresh) end end)

---------------------------------------------------------------------------
-- Buttons on the professions window and the Auction House (only with a gathering profession)
---------------------------------------------------------------------------
local buttons = {}
local function AttachButton(parentName, point, relPoint, x, y)
    local parent = _G[parentName]
    if not parent or buttons[parentName] then return end
    local b = CreateFrame("Button", "FarmFolioButton" .. parentName, parent, "UIPanelButtonTemplate")
    b:SetSize(96, 22)
    b:SetPoint(point, parent, relPoint, x, y)
    b:SetText("Farm Folio")
    b:SetScript("OnClick", ns.ToggleWindow)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Farm Folio")
        GameTooltip:AddLine(L["What your gathering professions can farm, what it sells for on the AH, and where."], 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    buttons[parentName] = b
    log.info("Button added to %s", parentName)
    ns.UpdateButtons()
end

-- Under the AH window, in the row of addon buttons the AH addons share (AHButtons.lua).
AHButtonRow.Add("FarmFolio", 2, "Farm Folio", "Farm Folio",
    L["What your gathering professions can farm, what it sells for on the AH, and where."], function() ns.ToggleWindow() end)

function ns.UpdateButtons()
    local show = #ns.MyProfessions() > 0
    for _, b in pairs(buttons) do b:SetShown(show) end
    local ah = AHButtonRow.Button("FarmFolio")
    if ah then ah:SetShown(show) end
end

local function TryAttach()
    AttachButton("ProfessionsFrame", "TOPRIGHT", "BOTTOMRIGHT", 0, -2)
    AttachButton("TradeSkillFrame", "TOPRIGHT", "BOTTOMRIGHT", 0, -2)
end
ns.On("TRADE_SKILL_SHOW", function() ns.After(0, "AttachProf", TryAttach) end)
ns.On("AUCTION_HOUSE_SHOW", function() ns.After(0.1, "AttachAH", function() TryAttach(); ns.UpdateButtons() end) end)
ns.Listen("LOGIN", function() ns.After(3, "Attach", TryAttach) end)

-- Addon compartment (minimap addon list)
function FarmFolio_OnCompartmentClick() ns.ToggleWindow() end
