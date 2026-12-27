-- Professions: which gathering professions this character has, and at what skill.
-- WoW Forever has C_SkillInfo.GetSkillLineInfoByID; older clients fall back to the skill list (GetSkillLineInfo)
-- or the professions API (GetProfessions).
local _, ns = ...
local log = ns.Logger("Professions")
local L = ns.L

local skills, scanned = {}, false
local byID = {}
for _, p in ipairs(ns.PROFESSIONS) do byID[p.id] = p end

local function FromSkillInfo(found)
    if not (C_SkillInfo and C_SkillInfo.GetSkillLineInfoByID) then return false end
    for _, p in ipairs(ns.PROFESSIONS) do
        local ok, info = pcall(C_SkillInfo.GetSkillLineInfoByID, p.id)
        if ok and type(info) == "table" then
            local rank = info.rank or info.skillLineRank or 0
            local maxRank = info.maxRank or info.skillLineMaxRank or 0
            if rank > 0 or maxRank > 0 then   -- 0/0 = never learned
                found[p.id] = { id = p.id, name = info.name or info.skillLineDisplayName or p.name, rank = rank, maxRank = maxRank }
            end
        end
    end
    return true
end

local function FromSkillLines(found)
    if not (GetNumSkillLines and GetSkillLineInfo) then return false end
    local idByName = {}
    for _, p in ipairs(ns.PROFESSIONS) do
        idByName[p.name] = p.id
        local localized = GetSkillLineDisplayName and GetSkillLineDisplayName(p.id)
        if localized then idByName[localized] = p.id end
    end
    for i = 1, GetNumSkillLines() do
        local name, isHeader, _, rank, _, _, maxRank = GetSkillLineInfo(i)
        if not isHeader and idByName[name] then
            local id = idByName[name]
            found[id] = { id = id, name = name, rank = rank or 0, maxRank = maxRank or 0 }
        end
    end
    return true
end

local function FromProfessions(found)
    if not (GetProfessions and GetProfessionInfo) then return false end
    for _, index in ipairs({ GetProfessions() }) do
        if index then
            local name, _, rank, maxRank, _, _, skillLine = GetProfessionInfo(index)
            if skillLine and byID[skillLine] then found[skillLine] = { id = skillLine, name = name, rank = rank or 0, maxRank = maxRank or 0 } end
        end
    end
    return true
end

function ns.ScanProfessions()
    local found, how = {}, nil
    if FromSkillInfo(found) and next(found) then how = "C_SkillInfo" end
    if not how and FromSkillLines(found) and next(found) then how = "GetSkillLineInfo" end
    if not how and FromProfessions(found) and next(found) then how = "GetProfessions" end
    local changed = false
    for id in pairs(byID) do
        local a, b = skills[id], found[id]
        if (a == nil) ~= (b == nil) or (a and b and a.rank ~= b.rank) then changed = true end
    end
    skills, scanned = found, true
    if changed then
        local parts = {}
        for _, p in ipairs(ns.PROFESSIONS) do
            local s = found[p.id]
            if s then parts[#parts + 1] = ("%s %d/%d"):format(s.name, s.rank, s.maxRank) end
        end
        log.info("Gathering professions (%s): %s", tostring(how), #parts > 0 and table.concat(parts, ", ") or "none")
        ns.Fire("PROFESSIONS")
    end
end

-- { id, name, rank, maxRank } or nil when the character doesn't have it.
function ns.Skill(id)
    if not scanned then ns.ScanProfessions() end
    return skills[id]
end

-- The gathering professions this character has, in tab order.
function ns.MyProfessions()
    if not scanned then ns.ScanProfessions() end
    local list = {}
    for _, p in ipairs(ns.PROFESSIONS) do if skills[p.id] then list[#list + 1] = p end end
    return list
end

function ns.PrintProfessions()
    local mine = ns.MyProfessions()
    if #mine == 0 then return ns.Print(L["This character has no gathering profession (Herbalism, Mining or Skinning)."]) end
    for _, p in ipairs(mine) do
        local s = skills[p.id]
        ns.Print("%s %d/%d", s.name, s.rank, s.maxRank)
    end
end

ns.Listen("LOGIN", function() ns.After(2, "ProfScan", ns.ScanProfessions) end)
ns.On("SKILL_LINES_CHANGED", function() ns.After(0.5, "ProfScan", ns.ScanProfessions) end)
