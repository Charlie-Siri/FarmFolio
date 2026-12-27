-- Core: namespace, saved variables, events, helpers, slash commands.
local addonName, ns = ...
local L = ns.L

FarmFolio = ns   -- for /dump and macros
ns.name = addonName
ns.title = "Farm Folio"
local log = ns.Logger("Core")

ns.HERBALISM, ns.MINING, ns.SKINNING = 182, 186, 393
ns.PROFESSIONS = {   -- the gathering professions, in tab order
    { id = 182, name = L["Herbalism"], icon = 136065 },
    { id = 186, name = L["Mining"], icon = 136248 },
    { id = 393, name = L["Skinning"], icon = 134366 },
}

local DB_DEFAULTS = {
    version = 1,
    realms = {},           -- ["Realm-Faction"] = { prices = { [itemID] = { p = unit price, q = listed, t = time, src } }, fullAt }
    fullRequested = 0,     -- time() of the last full scan anyone asked for (15-minute server cooldown, shared by addons)
    settings = {
        tab = nil,             -- skill line ID of the open tab
        sort = "price",        -- "price", "listed", "skill", "name"
        onlyGatherable = false,
        bonus = true,          -- show bonus finds (gems, stones, seeds, rare herbs from other nodes)
        window = {},
    },
}

local function ApplyDefaults(target, defaults)
    for k, v in pairs(defaults) do
        if target[k] == nil then
            if type(v) == "table" then target[k] = {}; ApplyDefaults(target[k], v) else target[k] = v end
        elseif type(v) == "table" and type(target[k]) == "table" then
            ApplyDefaults(target[k], v)
        end
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
local handlers = {}
local QUIET = { GET_ITEM_INFO_RECEIVED = true, AUCTION_HOUSE_BROWSE_RESULTS_UPDATED = true,
    AUCTION_HOUSE_BROWSE_RESULTS_ADDED = true, REPLICATE_ITEM_LIST_UPDATE = true, SKILL_LINES_CHANGED = true }

function ns.On(event, fn)
    if not handlers[event] then
        local ok, err = pcall(eventFrame.RegisterEvent, eventFrame, event)
        if not ok then
            log.warn("Event %s not available on this client: %s", event, tostring(err))
            return false
        end
        handlers[event] = {}
    end
    table.insert(handlers[event], fn)
    return true
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    if not list then return end
    if not QUIET[event] then log.debug("Event %s (%s)", event, tostring((...))) end
    for i = 1, #list do ns.SafeCall("Event:" .. event, list[i], event, ...) end
end)

local listeners = {}
function ns.Listen(msg, fn) listeners[msg] = listeners[msg] or {}; table.insert(listeners[msg], fn) end
function ns.Fire(msg, ...)
    for _, fn in ipairs(listeners[msg] or {}) do ns.SafeCall("Msg:" .. msg, fn, ...) end
end

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
local function StripColors(text) return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

function ns.Print(msg, ...)
    if select("#", ...) > 0 then msg = msg:format(...) end
    print("|cff8fd14fFarm Folio|r: " .. msg)
    log.info("Chat: %s", StripColors(msg))
end

function ns.After(delay, label, fn) C_Timer.After(delay, function() ns.SafeCall(label, fn) end) end

local GetInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local function Request(itemID)
    if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
end
function ns.ItemName(itemID)
    local name = GetInfo(itemID)
    if not name then Request(itemID) end
    return name
end
function ns.ItemLink(itemID)
    local name, link = GetInfo(itemID)
    if not name then Request(itemID); return "|cff888888" .. (L["item %d"]):format(itemID) .. "|r" end
    return link or name
end
function ns.ItemIcon(itemID)
    if C_Item and C_Item.GetItemIconByID then return C_Item.GetItemIconByID(itemID) end
    return select(5, GetItemInfoInstant(itemID))
end

function ns.Money(copper)
    if copper == nil then return "|cff888888?|r" end
    copper = math.floor(copper + 0.5)
    if GetMoneyString then return GetMoneyString(copper, true) end
    return ("%dg %ds %dc"):format(math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100)
end

-- "5 min ago", "3 h ago", "2 days ago"
function ns.Ago(t)
    local s = time() - (t or 0)
    if s < 90 then return L["just now"] end
    if s < 5400 then return (L["%d min ago"]):format(math.floor(s / 60 + 0.5)) end
    if s < 129600 then return (L["%d h ago"]):format(math.floor(s / 3600 + 0.5)) end
    return (L["%d days ago"]):format(math.floor(s / 86400 + 0.5))
end

-- Zone name: the client's (localized) name, else the bundled English one.
local zoneNames = {}
function ns.ZoneName(areaID)
    if zoneNames[areaID] == nil then
        local name = C_Map and C_Map.GetAreaInfo and C_Map.GetAreaInfo(areaID)
        zoneNames[areaID] = name or ns.AreaNames[areaID] or (L["zone %d"]):format(areaID)
    end
    return zoneNames[areaID]
end

function ns.RealmKey() return ("%s-%s"):format(GetRealmName() or "?", UnitFactionGroup("player") or "?") end
function ns.Realm()
    local key = ns.RealmKey()
    local realm = ns.db.realms[key]
    if not realm then
        realm = { prices = {} }
        ns.db.realms[key] = realm
        log.info("New realm/faction data set: %s", key)
    end
    return realm
end

---------------------------------------------------------------------------
-- Loading
---------------------------------------------------------------------------
ns.On("ADDON_LOADED", function(_, name)
    if name ~= addonName then return end
    ns.InitLog()
    FarmFolioDB = FarmFolioDB or {}
    ApplyDefaults(FarmFolioDB, DB_DEFAULTS)
    ns.db = FarmFolioDB
    local counts = {}
    for _, p in ipairs(ns.PROFESSIONS) do counts[#counts + 1] = ("%s %d"):format(p.name, #(ns.Catalog[p.id] or {})) end
    log.info("Loaded %s %s: catalog %s, client %s", addonName,
        tostring(C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(addonName, "Version") or "?"),
        table.concat(counts, ", "), tostring((GetBuildInfo())))
    ns.Fire("LOADED")
end)
ns.On("PLAYER_LOGIN", function() ns.Fire("LOGIN") end)

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
SLASH_FARMFOLIO1, SLASH_FARMFOLIO2 = "/folio", "/farmfolio"
SlashCmdList.FARMFOLIO = function(msg)
    ns.SafeCall("Slash", function()
        local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
        cmd = cmd:lower()
        log.info("Command: /folio %s", msg or "")
        if cmd == "" then
            ns.ToggleWindow()
        elseif cmd == "herb" or cmd == "herbalism" or cmd == "mining" or cmd == "mine" or cmd == "skinning" or cmd == "skin" then
            local id = (cmd:find("^herb") and 182) or (cmd:find("^min") and 186) or 393
            ns.ShowWindow(id)
        elseif cmd == "full" then
            ns.RequestFullScan()
        elseif cmd == "prof" or cmd == "professions" then
            ns.PrintProfessions()
        elseif cmd == "log" then
            ns.LogCommand(rest)
        else
            ns.Print(L["Commands:"])
            for _, line in ipairs({
                L["/folio - open or close the catalog"],
                L["/folio herbalism | mining | skinning - open on a profession"],
                L["/folio full - full AH scan for fresh prices (AH open, once per 15 min, shared with other addons)"],
                L["/folio prof - the gathering professions this character has"],
                "/folio log [n] | level <debug|info|warn|error> | echo | clear",
            }) do print("  " .. line) end
        end
    end)
end
