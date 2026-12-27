-- Prices: the latest AH price and supply of every catalog item.
--
-- Farm Folio doesn't run its own item-by-item searches (other addons already do, and searches running at the same
-- time get mixed up). Instead it reads:
--   * every full AH scan, whoever asked for it (VendorPrinter, Auction Tides, /folio full): the cheapest unit price
--     and the units listed of each catalog item, and "not listed" for catalog items missing from the scan
--   * the results of AH searches (yours or an addon's) for catalog items
--   * Auction Tides' price history, if it's installed and has a newer price
-- Stored per realm and faction: realm.prices[itemID] = { p = cheapest unit price (0 = not listed), q = units, t, src }
local _, ns = ...
local log = ns.Logger("Prices")
local L = ns.L

local CHUNK = 2000            -- listings read per frame
local FULL_COOLDOWN = 15 * 60

local catalogItems
local function InCatalog(itemID)
    if not catalogItems then
        catalogItems = {}
        for _, list in pairs(ns.Catalog) do for _, e in ipairs(list) do catalogItems[e.item] = true end end
    end
    return catalogItems[itemID]
end

local reading, lastRead, sendingOurs = false, -math.huge, false

-- Auction Tides' newest sample: its series are "hour,price,qty,depth;..." strings, newest last.
local function FromAuctionTides(itemID)
    local db = _G.AuctionTidesDB
    local realm = db and db.realms and db.realms[ns.RealmKey()]
    local text = realm and realm.series and realm.series[itemID]
    if type(text) ~= "string" or text == "" then return nil end
    local h, p, q = text:match("(%d+),(%d*),(%d*),%d*$")
    if not h then return nil end
    return { p = tonumber(p) or 0, q = tonumber(q) or 0, t = tonumber(h) * 3600, src = "Auction Tides" }
end

-- { p, q, t, src } or nil. p = 0 means it wasn't listed at all.
function ns.Price(itemID)
    local own = ns.Realm().prices[itemID]
    local at = FromAuctionTides(itemID)
    if own and at then return (at.t > own.t + 300) and at or own end
    return own or at
end

local function Store(itemID, price, qty, src, t)
    ns.Realm().prices[itemID] = { p = math.floor((price or 0) + 0.5), q = qty or 0, t = t or time(), src = src }
end

---------------------------------------------------------------------------
-- Full scans
---------------------------------------------------------------------------
local function ReadFullScan()
    reading = true
    local total = C_AuctionHouse.GetNumReplicateItems() or 0
    local started, index = GetTime(), 0
    local best, units = {}, {}
    log.info("Reading a full AH scan: %d listings", total)
    local function finish()
        local now, listed, missing = time(), 0, 0
        for itemID in pairs(catalogItems) do
            if best[itemID] then
                Store(itemID, best[itemID], units[itemID], "full scan", now)
                listed = listed + 1
            else
                Store(itemID, 0, 0, "full scan", now)
                missing = missing + 1
            end
        end
        ns.Realm().fullAt = now
        reading, lastRead = false, GetTime()
        log.info("Full scan read in %.1fs: %d catalog items listed, %d not listed", GetTime() - started, listed, missing)
        ns.Print(L["Prices updated from the full AH scan: %d catalog items listed, %d not on sale."], listed, missing)
        ns.Fire("PRICES")
    end
    local function step()
        local last = math.min(index + CHUNK, total)
        for i = index, last - 1 do
            local _, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, itemID = C_AuctionHouse.GetReplicateItemInfo(i)
            if itemID and InCatalog(itemID) and buyout and buyout > 0 and count and count > 0 then
                local unit = buyout / count
                if not best[itemID] or unit < best[itemID] then best[itemID] = unit end
                units[itemID] = (units[itemID] or 0) + count
            end
        end
        index = last
        if index < total then ns.After(0, "FullScanChunk", step) else finish() end
    end
    InCatalog(0)   -- build the item set
    step()
end

ns.On("REPLICATE_ITEM_LIST_UPDATE", function()
    if reading or GetTime() - lastRead < 60 then return end   -- one read per scan (the event can repeat)
    ns.After(1, "FullScanSettle", function() if not reading and GetTime() - lastRead >= 60 then ReadFullScan() end end)
end)

-- Seconds until a full scan may be requested again (the server allows one per 15 minutes, for all addons together).
function ns.FullCooldown()
    return math.max(0, FULL_COOLDOWN - (time() - (ns.db.fullRequested or 0)))
end

function ns.RequestFullScan()
    if not ns.ahOpen then return ns.Print(L["Open the Auction House first."]) end
    local cd = ns.FullCooldown()
    if cd > 0 then return ns.Print(L["A full scan was requested %s; the server allows one every 15 minutes (%d:%02d left)."],
        ns.Ago(ns.db.fullRequested), math.floor(cd / 60), cd % 60) end
    if not (C_AuctionHouse and C_AuctionHouse.ReplicateItems) then return ns.Print(L["This client has no full AH scan."]) end
    ns.db.fullRequested = time()
    sendingOurs = true
    local ok, err = pcall(C_AuctionHouse.ReplicateItems)
    sendingOurs = false
    if not ok then log.warn("ReplicateItems failed: %s", tostring(err)) return end
    log.info("Full scan requested")
    ns.Print(L["Full AH scan requested: prices update in a few seconds."])
    ns.Fire("STATE")
end

-- Another addon asking for a full scan starts the shared cooldown too.
if C_AuctionHouse and C_AuctionHouse.ReplicateItems and hooksecurefunc then
    hooksecurefunc(C_AuctionHouse, "ReplicateItems", function()
        if sendingOurs then return end
        ns.db.fullRequested = time()
        log.info("Another addon requested a full scan")
        ns.Fire("STATE")
    end)
end

---------------------------------------------------------------------------
-- Searches (browse results) for catalog items
---------------------------------------------------------------------------
local function OnBrowse()
    if not (C_AuctionHouse and C_AuctionHouse.GetBrowseResults) then return end
    local n = 0
    for _, r in ipairs(C_AuctionHouse.GetBrowseResults() or {}) do
        local id = r.itemKey and r.itemKey.itemID
        if id and InCatalog(id) and r.minPrice and r.minPrice > 0 then
            Store(id, r.minPrice, r.totalQuantity, "AH search")
            n = n + 1
        end
    end
    if n > 0 then
        log.debug("Search results: %d catalog prices", n)
        ns.Fire("PRICES")
    end
end
ns.On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", OnBrowse)
ns.On("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", OnBrowse)

ns.On("AUCTION_HOUSE_SHOW", function() ns.ahOpen = true; ns.Fire("STATE") end)
ns.On("AUCTION_HOUSE_CLOSED", function() ns.ahOpen = false; ns.Fire("STATE") end)
