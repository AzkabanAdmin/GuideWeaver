local addonName, ns = ...

local LibStub = _G.LibStub
local AceAddon = LibStub and LibStub("AceAddon-3.0", true)
local addon
if AceAddon then
    addon = AceAddon:NewAddon(ns or {}, addonName, "AceEvent-3.0", "AceConsole-3.0")
else
    addon = ns or {}
end
_G.GuideWeaver = addon
_G.RXPBestQuest = addon

addon.name = addonName or "GuideWeaver"
addon.displayTitle = "GuideWeaver"
addon.version = "1.3.0"
addon.previewStockMode = false

local pairs, ipairs, type, tonumber, tostring = pairs, ipairs, type, tonumber, tostring
local math_sqrt, math_floor, math_max, math_min = math.sqrt, math.floor, math.max, math.min
local bit_band = bit and bit.band
local tinsert = table.insert

--------------------------------------------------------------------------------
-- Defaults
--------------------------------------------------------------------------------
addon.DEFAULTS = {
    profile = {
        enabled = true,
        injectionMode = "auto",          -- "auto" | "prompt"
        showStepNote = true,             -- Add subtle note line on injected steps
        includeOptionalTurnIns = true,   -- Recover #optional / skipIfMissing turn-ins if worth it
        breadcrumbMode = "opportunistic",-- "off" | "opportunistic" | "worth_it"
        breadcrumbMaxYards = 150,        -- Max detour yards for opportunistic breadcrumbs
        lookaheadGuides = 1,             -- Number of #next chapters to scan ahead (0..3)
        maxChainDepth = 5,               -- Max prerequisite recursion depth
        maxDetourYards = 1800,           -- Soft cap for non-dungeon quest detours
        minWorthRatio = 0.75,            -- Minimum RewardScore / CostScore ratio
        dungeonBonusMultiplier = 1.65,   -- Extra value multiplier for dungeon quests
        skipEliteSolo = true,            -- Skip Elite outdoor prereqs unless forced
        autoAllowEliteInGroup = true,    -- Allow outdoor Elite prereqs when in a party of 2+
        protectQuestLogCap = true,       -- Avoid overflowing the 20/25 Quest Log limit
        questLogReserve = 1,             -- Free Quest Log slots to keep reserved for main guide
        crossZonePenalty = true,         -- Penalize straight-line shortcuts across different zones
        preferAuthoredSteps = true,      -- Prefer steps authored in other RXP guides when available
        showRXPBadge = true,             -- Show small status button on RXPFrame
        showIdleTab = true,              -- Keep subtle mini-tab accessible even when 0 chains woven
        badgeCorner = "AUTO",            -- "AUTO" | "TOPRIGHT" | "TOPLEFT" | "BOTTOMRIGHT" | "BOTTOMLEFT"
        mergeHubSteps = true,            -- Consolidate same-hub woven accept/turnin steps into one card
        milestonePopupMode = "popup",    -- "popup" | "badge" | "off" (Class / Power-Spike unlock prompt)
        outlevelPopupMode = "popup",     -- "popup" | "badge" | "off" (Outleveled guide Chapter Bridge prompt)
        outlevelBuffer = 1,              -- Levels above guide maxLevel before suggesting Chapter Bridge (1..4)
        classQuestBonusMultiplier = 1.85,-- Extra priority multiplier for Class Quest chains
        penalizeRngDropStarters = true,  -- Avoid sending player to grind low-rate RNG item starters not in bags
        alertImportantSkips = true,      -- Alert when a far/skipped chain forfeits important rewards/follow-ups
        inlineImportantSkipNote = true,  -- Add non-blocking warning note on the affected guide step
        chatAlertImportantSkips = true,  -- Print one-line heads-up in chat when an important chain is skipped
        chatNotifications = false,       -- Print summary in chat on guide load
        debug = false,
    },
    char = {
        forcedQuests = {},               -- [questId] = true
        ignoredQuests = {},              -- [questId] = true
        dismissedAlerts = {},            -- [questId] = true
        dismissedMilestones = {},        -- [questId] = true (milestone popup dismissed)
        dismissedBridges = {},           -- [guideKey] = true (outlevel prompt dismissed for guide)
        approvedGuides = {},             -- [guideKey] = { [targetQuestId] = true } (prompt mode)
        queuedDungeonQuests = {},        -- [dungeonQuestId] = true (Dungeon Prep queue)
        activeExcursion = nil,           -- { rootQuestId, anchorGuideKey, anchorStepId, returnLoc }
        activeBridge = nil,              -- { sourceGuideKey, anchorStepId, targetGroup, targetName, hopIndex }
    },
}

--------------------------------------------------------------------------------
-- Fault Isolation & Logging
--------------------------------------------------------------------------------
addon.errorCounts = {}
local lastErrorReport = 0

function addon:Debug(fmtStr, ...)
    if self.db and self.db.profile and self.db.profile.debug then
        local ok, msg = pcall(string.format, tostring(fmtStr), ...)
        self:Print("|cff88ccff[Debug]|r " .. (ok and msg or tostring(fmtStr)))
    end
end

function addon:Notify(fmtStr, ...)
    local ok, msg = pcall(string.format, tostring(fmtStr), ...)
    if self.Print then
        self:Print(ok and msg or tostring(fmtStr))
    elseif _G.DEFAULT_CHAT_FRAME then
        _G.DEFAULT_CHAT_FRAME:AddMessage("|cff00ccffGuideWeaver:|r " .. (ok and msg or tostring(fmtStr)))
    end
end

function addon:SafeCall(label, fn, ...)
    if type(fn) ~= "function" then
        return false, "not_a_function"
    end
    local args = { ... }
    local nArgs = select("#", ...)
    local unpackFn = table.unpack or _G.unpack
    local ok, r1, r2, r3, r4 = xpcall(function()
        return fn(unpackFn(args, 1, nArgs))
    end, function(err)
        if _G.debugstack then
            return tostring(err) .. "\n" .. _G.debugstack(2, 4, 0)
        end
        return tostring(err)
    end)

    if not ok then
        label = label or "unknown"
        self.errorCounts[label] = (self.errorCounts[label] or 0) + 1
        local now = _G.GetTime and _G.GetTime() or 0
        if self.errorCounts[label] == 1 or (now - lastErrorReport > 60 and self.db and self.db.profile and self.db.profile.debug) then
            lastErrorReport = now
            self:Notify("|cffff6666Safely bypassed internal error in %s (guide preserved). Enable debug in /gw config for details.|r", label)
            self:Debug("Error in %s: %s", label, tostring(r1))
        end
        return false, r1
    end
    return true, r1, r2, r3, r4
end

--------------------------------------------------------------------------------
-- Adapter Layer (RXPGuides + QuestieDB + QuestXP + ZoneDB + HereBeDragons)
--------------------------------------------------------------------------------
local Adapter = {}
addon.Adapter = Adapter

local questDataCache = {}

function Adapter:InvalidateCache()
    questDataCache = {}
    if addon.PayoffAnalyzer then
        addon.PayoffAnalyzer:ResetCache()
    end
    if addon.DungeonPrep then
        addon.DungeonPrep:ResetCache()
    end
    if addon.ExcursionManager then
        addon.ExcursionManager:ResetCache()
    end
end

function Adapter:Bind()
    if not self.rxp and LibStub then
        local ok, rxpAddon = pcall(function()
            return LibStub("AceAddon-3.0"):GetAddon("RXPGuides", true)
        end)
        if ok and type(rxpAddon) == "table" then
            self.rxp = rxpAddon
        end
    end

    if not self.HBD and LibStub then
        self.HBD = LibStub("HereBeDragons-2.0", true)
    end

    local QL = _G.QuestieLoader
    if QL and type(QL.ImportModule) == "function" then
        if not self.QuestieDB then
            local ok, mod = pcall(QL.ImportModule, QL, "QuestieDB")
            if ok and mod then self.QuestieDB = mod end
        end
        if not self.ZoneDB then
            local ok, mod = pcall(QL.ImportModule, QL, "ZoneDB")
            if ok and mod then self.ZoneDB = mod end
        end
        if not self.QuestXP then
            local ok, mod = pcall(QL.ImportModule, QL, "QuestXP")
            if ok and mod then self.QuestXP = mod end
        end
        if not self.QuestieReputation then
            local ok, mod = pcall(QL.ImportModule, QL, "QuestieReputation")
            if ok and mod then self.QuestieReputation = mod end
        end
        if not self.QuestieProfessions then
            local ok, mod = pcall(QL.ImportModule, QL, "QuestieProfessions")
            if ok and mod then self.QuestieProfessions = mod end
        end
        if not self.QuestiePlayer then
            local ok, mod = pcall(QL.ImportModule, QL, "QuestiePlayer")
            if ok and mod then self.QuestiePlayer = mod end
        end
    end

    return self:IsReady()
end

function Adapter:IsReady()
    if not self.rxp or type(self.rxp.ProcessGuideTable) ~= "function" then
        return false
    end
    if not self.QuestieDB then
        return false
    end
    -- Questie initializes asynchronously on login and sets _G.Questie.started = true when ready
    if _G.Questie and _G.Questie.started == false then
        return false
    end
    local qdb = self.QuestieDB
    if type(qdb.QueryQuestSingle) ~= "function" and type(qdb.GetQuest) ~= "function" then
        return false
    end
    return true
end

function Adapter:GetPlayerLevel()
    if _G.UnitLevel then
        return _G.UnitLevel("player") or 1
    end
    return (self.rxp and self.rxp.player and self.rxp.player.level) or 1
end

function Adapter:GetPlayerMaxXP()
    if _G.UnitXPMax then
        local m = _G.UnitXPMax("player")
        if m and m > 0 then return m end
    end
    local lvl = self:GetPlayerLevel()
    return math_max(400, lvl * lvl * 45 + lvl * 400)
end

function Adapter:GetPlayerFaction()
    if _G.UnitFactionGroup then
        return (select(1, _G.UnitFactionGroup("player"))) or "Alliance"
    end
    return (self.rxp and self.rxp.player and self.rxp.player.faction) or "Alliance"
end

local CLASS_SORT_FALLBACK = {
    WARLOCK     = -61,
    WARRIOR     = -81,
    SHAMAN      = -82,
    PALADIN     = -141,
    MAGE        = -161,
    ROGUE       = -162,
    HUNTER      = -261,
    PRIEST      = -262,
    DRUID       = -263,
    DEATHKNIGHT = -372,
}

function Adapter:GetPlayerClassInfo()
    if _G.UnitClass then
        local locName, classToken, classId = _G.UnitClass("player")
        if classToken then
            return classToken, classId, locName or classToken
        end
    end
    local rxpClass = self.rxp and self.rxp.player and self.rxp.player.class
    return rxpClass or "WARRIOR", 1, rxpClass or "Warrior"
end

function Adapter:HasRequiredRace(requiredRaces)
    if not requiredRaces or requiredRaces == 0 then
        return true
    end
    if self.QuestiePlayer and type(self.QuestiePlayer.HasRequiredRace) == "function" then
        local ok, res = pcall(self.QuestiePlayer.HasRequiredRace, requiredRaces)
        if ok then return res and true or false end
    end
    local qdb = self.QuestieDB
    if qdb and type(qdb.CheckRace) == "function" then
        local ok, res = pcall(qdb.CheckRace, requiredRaces)
        if ok then return res and true or false end
    end
    if qdb and qdb.raceKeys then
        local faction = self:GetPlayerFaction()
        if faction == "Alliance" and qdb.raceKeys.ALL_HORDE and requiredRaces == qdb.raceKeys.ALL_HORDE then
            return false
        elseif faction == "Horde" and qdb.raceKeys.ALL_ALLIANCE and requiredRaces == qdb.raceKeys.ALL_ALLIANCE then
            return false
        end
    end
    return true
end

function Adapter:HasRequiredClass(requiredClasses)
    if not requiredClasses or requiredClasses == 0 then
        return true
    end
    if self.QuestiePlayer and type(self.QuestiePlayer.HasRequiredClass) == "function" then
        local ok, res = pcall(self.QuestiePlayer.HasRequiredClass, requiredClasses)
        if ok then return res and true or false end
    end
    local qdb = self.QuestieDB
    if qdb and type(qdb.CheckClass) == "function" then
        local ok, res = pcall(qdb.CheckClass, requiredClasses)
        if ok then return res and true or false end
    end
    local _, classId = self:GetPlayerClassInfo()
    if classId then
        local flag = 2 ^ (classId - 1)
        return ((requiredClasses % (flag * 2)) >= flag)
    end
    return true
end

function Adapter:IsPlayerClassQuest(questId)
    local q = self:GetQuestData(questId)
    if not q then return false end

    -- Always verify race compatibility too if restricted
    if q.requiredRaces and q.requiredRaces > 0 and not self:HasRequiredRace(q.requiredRaces) then
        return false
    end

    local classToken = self:GetPlayerClassInfo()
    local qdb = self.QuestieDB
    local sortKey = (qdb and qdb.sortKeys and qdb.sortKeys[classToken]) or CLASS_SORT_FALLBACK[classToken]
    if sortKey and q.zoneOrSort == sortKey then
        return self:HasRequiredClass(q.requiredClasses)
    end

    -- Check single-class bitmask matching the player's class (using 64-bit safe arithmetic)
    local rc = tonumber(q.requiredClasses) or 0
    if rc > 0 then
        local tmp = rc
        while tmp > 1 and (tmp % 2 == 0) do tmp = tmp / 2 end
        local isSingleClass = (tmp == 1)
        if isSingleClass and self:HasRequiredClass(rc) then
            return true
        end
    end

    return false
end

function Adapter:PlayerHasItemInBags(itemId)
    if not itemId or itemId <= 0 then return false end
    if _G.C_Item and type(_G.C_Item.GetItemCount) == "function" then
        local ok, cnt = pcall(_G.C_Item.GetItemCount, itemId, false)
        if ok and type(cnt) == "number" and cnt > 0 then
            return true
        end
    end
    if type(_G.GetItemCount) == "function" then
        local ok, cnt = pcall(_G.GetItemCount, itemId, false)
        if ok and type(cnt) == "number" and cnt > 0 then
            return true
        end
    end
    return false
end

function Adapter:GetActiveQuestLogCount()
    if _G.C_QuestLog and type(_G.C_QuestLog.GetNumQuestLogEntries) == "function" then
        local ok, numShown, numQuests = pcall(_G.C_QuestLog.GetNumQuestLogEntries)
        if ok and type(numQuests) == "number" then
            return numQuests
        end
        if ok and type(numShown) == "number" and type(_G.C_QuestLog.GetInfo) == "function" then
            local count = 0
            for i = 1, numShown do
                local okInfo, info = pcall(_G.C_QuestLog.GetInfo, i)
                if okInfo and info and not info.isHeader and not info.isHidden then
                    count = count + 1
                end
            end
            return count
        end
    end
    if type(_G.GetNumQuestLogEntries) == "function" then
        local ok, _, numQuests = pcall(_G.GetNumQuestLogEntries)
        if ok and type(numQuests) == "number" then
            return numQuests
        end
    end
    return 0
end

function Adapter:GetActiveQuestIds()
    local ids = {}
    local seen = {}
    if _G.C_QuestLog and type(_G.C_QuestLog.GetNumQuestLogEntries) == "function" and type(_G.C_QuestLog.GetInfo) == "function" then
        local ok, numEntries = pcall(_G.C_QuestLog.GetNumQuestLogEntries)
        if ok and type(numEntries) == "number" then
            for i = 1, numEntries do
                local okInfo, info = pcall(_G.C_QuestLog.GetInfo, i)
                if okInfo and info and not info.isHeader and not info.isHidden and info.questID and info.questID > 0 then
                    if not seen[info.questID] then
                        seen[info.questID] = true
                        tinsert(ids, info.questID)
                    end
                end
            end
            return ids
        end
    end
    if type(_G.GetNumQuestLogEntries) == "function" and type(_G.GetQuestLogTitle) == "function" then
        local ok, numEntries = pcall(_G.GetNumQuestLogEntries)
        if ok and type(numEntries) == "number" then
            for i = 1, numEntries do
                local okT, _, _, _, isHeader, _, _, _, questID = pcall(_G.GetQuestLogTitle, i)
                if okT and not isHeader and questID and questID > 0 and not seen[questID] then
                    seen[questID] = true
                    tinsert(ids, questID)
                end
            end
        end
    end
    return ids
end

function Adapter:AbandonQuestById(questId)
    questId = tonumber(questId)
    if not questId or questId <= 0 or not self:IsOnQuest(questId) then
        return false
    end
    if _G.C_QuestLog and type(_G.C_QuestLog.SetSelectedQuest) == "function"
        and type(_G.C_QuestLog.SetAbandonQuest) == "function"
        and type(_G.C_QuestLog.AbandonQuest) == "function"
    then
        local ok = pcall(function()
            _G.C_QuestLog.SetSelectedQuest(questId)
            _G.C_QuestLog.SetAbandonQuest()
            _G.C_QuestLog.AbandonQuest()
        end)
        return ok
    end
    if type(_G.GetQuestLogIndexByID) == "function"
        and type(_G.SelectQuestLogEntry) == "function"
        and type(_G.SetAbandonQuest) == "function"
        and type(_G.AbandonQuest) == "function"
    then
        local ok = pcall(function()
            local idx = _G.GetQuestLogIndexByID(questId)
            if idx and idx > 0 then
                _G.SelectQuestLogEntry(idx)
                _G.SetAbandonQuest()
                _G.AbandonQuest()
            end
        end)
        return ok
    end
    return false
end

function Adapter:LoadTargetGuide(guideGroup, guideName)
    local rxp = self.rxp
    if not (rxp and guideGroup and guideName) then return false end
    if type(rxp.LoadGuideTable) == "function" then
        local ok = pcall(rxp.LoadGuideTable, rxp, guideGroup, guideName)
        if ok then return true end
    end
    if type(rxp.FetchGuide) == "function" and type(rxp.LoadGuide) == "function" then
        local okF, g = pcall(rxp.FetchGuide, rxp, guideGroup, guideName)
        if okF and g then
            local okL = pcall(rxp.LoadGuide, rxp, g)
            if okL then return true end
        end
    end
    return false
end

function Adapter:GetMaxQuestLogSlots()
    if _G.C_QuestLog and type(_G.C_QuestLog.GetMaxNumQuestsCanAccept) == "function" then
        local ok, maxQ = pcall(_G.C_QuestLog.GetMaxNumQuestsCanAccept)
        if ok and type(maxQ) == "number" and maxQ > 0 then
            return maxQ
        end
    end
    if type(_G.MAX_QUESTS) == "number" and _G.MAX_QUESTS > 0 then
        return _G.MAX_QUESTS
    end
    return 20
end

function Adapter:GetPartySize()
    if _G.IsInRaid and _G.IsInRaid() then
        return 1
    end
    if _G.IsInGroup and not _G.IsInGroup() then
        return 1
    end
    if type(_G.GetNumSubgroupMembers) == "function" then
        local ok, n = pcall(_G.GetNumSubgroupMembers)
        if ok and type(n) == "number" then
            return 1 + n
        end
    end
    if type(_G.GetNumGroupMembers) == "function" then
        local ok, n = pcall(_G.GetNumGroupMembers)
        if ok and type(n) == "number" and n > 1 then
            return math_min(5, n)
        end
    end
    return 1
end

function Adapter:IsPartyMemberOnQuest(questId)
    if not questId or self:GetPartySize() <= 1 then
        return false
    end
    local partyCount = self:GetPartySize() - 1
    for i = 1, partyCount do
        local unit = "party" .. i
        if _G.C_QuestLog and type(_G.C_QuestLog.IsUnitOnQuest) == "function" then
            local ok, res = pcall(_G.C_QuestLog.IsUnitOnQuest, unit, questId)
            if ok and res then return true end
        elseif type(_G.IsUnitOnQuest) == "function" then
            local ok, res = pcall(_G.IsUnitOnQuest, questId, unit)
            if ok and res then return true end
        end
    end
    return false
end

function Adapter:IsDungeonZone(areaId)
    if not areaId or areaId <= 0 then return false end
    if self.ZoneDB and type(self.ZoneDB.IsDungeonZone) == "function" then
        local ok, res = pcall(self.ZoneDB.IsDungeonZone, areaId)
        if ok then return res and true or false end
    end
    return false
end

function Adapter:GetParentZoneId(areaId)
    if not areaId or areaId <= 0 then return areaId end
    if self.ZoneDB and type(self.ZoneDB.GetParentZoneId) == "function" then
        local ok, res = pcall(self.ZoneDB.GetParentZoneId, self.ZoneDB, areaId)
        if ok and res then return res end
    end
    return areaId
end

function Adapter:GetDungeonName(areaId)
    if not areaId or areaId <= 0 then return nil end
    if self.ZoneDB and type(self.ZoneDB.GetLocalizedDungeonName) == "function" then
        local ok, name = pcall(self.ZoneDB.GetLocalizedDungeonName, self.ZoneDB, areaId)
        if ok and name and name ~= "" then return name end
    end
    if _G.C_Map and type(_G.C_Map.GetAreaInfo) == "function" then
        local ok, name = pcall(_G.C_Map.GetAreaInfo, areaId)
        if ok and name and name ~= "" then return name end
    end
    return nil
end

function Adapter:IsQuestTurnedIn(questId)
    if not questId then return false end
    if self.rxp and type(self.rxp.IsQuestTurnedIn) == "function" then
        local ok, res = pcall(self.rxp.IsQuestTurnedIn, questId)
        if ok and res then return true end
    end
    if _G.C_QuestLog and _G.C_QuestLog.IsQuestFlaggedCompleted then
        local ok, res = pcall(_G.C_QuestLog.IsQuestFlaggedCompleted, questId)
        if ok and res then return true end
    end
    if _G.Questie and _G.Questie.db and _G.Questie.db.char and _G.Questie.db.char.complete then
        if _G.Questie.db.char.complete[questId] then return true end
    end
    return false
end

function Adapter:IsOnQuest(questId)
    if not questId then return false end
    if self.rxp and type(self.rxp.IsOnQuest) == "function" then
        local ok, res = pcall(self.rxp.IsOnQuest, questId)
        if ok and res then return true end
    end
    if _G.C_QuestLog and _G.C_QuestLog.IsOnQuest then
        local ok, res = pcall(_G.C_QuestLog.IsOnQuest, questId)
        if ok and res then return true end
    end
    return false
end

function Adapter:IsQuestComplete(questId)
    if not questId then return false end
    if self.rxp and type(self.rxp.IsQuestComplete) == "function" then
        local ok, res = pcall(self.rxp.IsQuestComplete, questId)
        if ok and res then return true end
    end
    if _G.C_QuestLog and _G.C_QuestLog.IsComplete then
        local ok, res = pcall(_G.C_QuestLog.IsComplete, questId)
        if ok and res then return true end
    end
    return false
end

function Adapter:QueryQuestField(questId, field)
    local qdb = self.QuestieDB
    if not qdb or not questId then return nil end
    if type(qdb.QueryQuestSingle) == "function" then
        local ok, val = pcall(qdb.QueryQuestSingle, questId, field)
        if ok then return val end
    end
    if type(qdb.GetQuest) == "function" then
        local ok, q = pcall(qdb.GetQuest, qdb, questId)
        if ok and type(q) == "table" then
            return q[field]
        end
    end
    return nil
end

function Adapter:GetQuestData(questId)
    if not questId then return nil end
    questId = tonumber(questId)
    if not questId or questId <= 0 then return nil end

    if questDataCache[questId] ~= nil then
        return questDataCache[questId] or nil
    end

    local name = self:QueryQuestField(questId, "name")
    if not name then
        questDataCache[questId] = false
        return nil
    end

    local data = {
        id = questId,
        name = name,
        requiredLevel = tonumber(self:QueryQuestField(questId, "requiredLevel")) or 1,
        questLevel = tonumber(self:QueryQuestField(questId, "questLevel")) or 1,
        requiredMaxLevel = tonumber(self:QueryQuestField(questId, "requiredMaxLevel")) or 0,
        requiredRaces = self:QueryQuestField(questId, "requiredRaces"),
        requiredClasses = self:QueryQuestField(questId, "requiredClasses"),
        preQuestSingle = self:QueryQuestField(questId, "preQuestSingle"),
        preQuestGroup = self:QueryQuestField(questId, "preQuestGroup"),
        breadcrumbs = self:QueryQuestField(questId, "breadcrumbs"),
        breadcrumbForQuestId = self:QueryQuestField(questId, "breadcrumbForQuestId"),
        exclusiveTo = self:QueryQuestField(questId, "exclusiveTo"),
        nextQuestInChain = self:QueryQuestField(questId, "nextQuestInChain"),
        parentQuest = self:QueryQuestField(questId, "parentQuest"),
        availableUntilCompleted = self:QueryQuestField(questId, "availableUntilCompleted"),
        disabledByQuest = self:QueryQuestField(questId, "disabledByQuest"),
        requiredSkill = self:QueryQuestField(questId, "requiredSkill"),
        requiredMinRep = self:QueryQuestField(questId, "requiredMinRep"),
        requiredMaxRep = self:QueryQuestField(questId, "requiredMaxRep"),
        startedBy = self:QueryQuestField(questId, "startedBy"),
        finishedBy = self:QueryQuestField(questId, "finishedBy"),
        objectives = self:QueryQuestField(questId, "objectives"),
        objectivesText = self:QueryQuestField(questId, "objectivesText"),
        triggerEnd = self:QueryQuestField(questId, "triggerEnd"),
        extraObjectives = self:QueryQuestField(questId, "extraObjectives"),
        sourceItemId = self:QueryQuestField(questId, "sourceItemId"),
        requiredSourceItems = self:QueryQuestField(questId, "requiredSourceItems"),
        zoneOrSort = tonumber(self:QueryQuestField(questId, "zoneOrSort")) or 0,
        questFlags = tonumber(self:QueryQuestField(questId, "questFlags")) or 0,
        specialFlags = tonumber(self:QueryQuestField(questId, "specialFlags")) or 0,
    }

    -- Determine quest tags (Dungeon / Elite / Raid) if available
    local qdb = self.QuestieDB
    if qdb and type(qdb.IsDungeonQuest) == "function" then
        local ok, res = pcall(qdb.IsDungeonQuest, questId)
        if ok then data.isDungeon = res end
    end
    if qdb and type(qdb.IsRaidQuest) == "function" then
        local ok, res = pcall(qdb.IsRaidQuest, questId)
        if ok then data.isRaid = res end
    end
    if qdb and type(qdb.IsEliteQuest) == "function" then
        local ok, res = pcall(qdb.IsEliteQuest, questId)
        if ok then data.isElite = res end
    end
    if qdb and type(qdb.IsRepeatable) == "function" then
        local ok, res = pcall(qdb.IsRepeatable, questId)
        if ok then data.isRepeatable = res end
    elseif data.specialFlags and bit_band and bit_band(data.specialFlags, 1) ~= 0 then
        data.isRepeatable = true
    end

    questDataCache[questId] = data
    return data
end

-- Checks whether the player can intrinsically do `questId` (ignoring uncompleted preQuestSingle/Group!)
function Adapter:IsQuestIntrinsicallyEligible(questId)
    local q = self:GetQuestData(questId)
    if not q then return false, "unknown_quest" end

    if self:IsQuestTurnedIn(questId) then
        return false, "already_completed"
    end

    if q.isRaid then
        return false, "raid_quest"
    end

    local playerLevel = self:GetPlayerLevel()
    if q.requiredLevel and q.requiredLevel > playerLevel then
        return false, "level_too_low"
    end
    if q.requiredMaxLevel and q.requiredMaxLevel > 0 and playerLevel > q.requiredMaxLevel then
        return false, "level_too_high"
    end

    local qdb = self.QuestieDB
    if qdb and qdb.autoBlacklist and qdb.autoBlacklist[questId] then
        return false, "blacklisted_" .. tostring(qdb.autoBlacklist[questId])
    end

    -- Race / Class check using QuestiePlayer's 64-bit Skyborne-safe helpers
    if q.requiredRaces and q.requiredRaces > 0 and not self:HasRequiredRace(q.requiredRaces) then
        return false, "wrong_race"
    end

    if q.requiredClasses and q.requiredClasses > 0 and not self:HasRequiredClass(q.requiredClasses) then
        return false, "wrong_class"
    end

    -- Exclusive quests: if any mutually exclusive quest is completed or active, this quest is locked
    if type(q.exclusiveTo) == "table" then
        for _, exId in ipairs(q.exclusiveTo) do
            if self:IsQuestTurnedIn(exId) or self:IsOnQuest(exId) then
                return false, "exclusive_locked"
            end
        end
    end

    -- Breadcrumb / availableUntilCompleted: invalid once target quest is started or completed
    local lockQuest = q.availableUntilCompleted or q.breadcrumbForQuestId
    if lockQuest and (self:IsQuestTurnedIn(lockQuest) or self:IsOnQuest(lockQuest)) then
        return false, "breadcrumb_expired"
    end

    if q.disabledByQuest and self:IsOnQuest(q.disabledByQuest) then
        return false, "disabled_by_active_quest"
    end

    -- Profession check via QuestieProfessions
    if q.requiredSkill and self.QuestieProfessions and type(self.QuestieProfessions.HasProfessionAndSkillLevel) == "function" then
        local ok, hasProf, hasLevel = pcall(self.QuestieProfessions.HasProfessionAndSkillLevel, self.QuestieProfessions, q.requiredSkill)
        if ok and not (hasProf and hasLevel) then
            return false, "missing_skill"
        end
    end

    -- Reputation check via QuestieReputation
    if (q.requiredMinRep or q.requiredMaxRep) and self.QuestieReputation and type(self.QuestieReputation.HasFactionAndReputationLevel) == "function" then
        local ok, aboveMin, hasMin, belowMax, hasMax = pcall(
            self.QuestieReputation.HasFactionAndReputationLevel,
            self.QuestieReputation,
            q.requiredMinRep,
            q.requiredMaxRep
        )
        if ok and not ((aboveMin and hasMin) and (belowMax and hasMax)) then
            return false, "missing_reputation"
        end
    end

    -- Parent quest requirement (child quest only available while parent is active)
    if q.parentQuest and q.parentQuest > 0 and not self:IsOnQuest(q.parentQuest) then
        return false, "parent_inactive"
    end

    return true, nil
end

function Adapter:GetQuestXP(questId)
    if not questId then return 0 end
    if self.QuestXP and type(self.QuestXP.GetQuestLogRewardXP) == "function" then
        local ok, xp = pcall(self.QuestXP.GetQuestLogRewardXP, self.QuestXP, questId, false)
        if ok and type(xp) == "number" and xp > 0 then
            return xp
        end
    end

    -- Fallback level-scaled estimate when QuestXP table lacks a custom quest entry
    local q = self:GetQuestData(questId)
    if not q or not q.questLevel or q.questLevel <= 0 then
        return 0
    end
    local playerLevel = self:GetPlayerLevel()
    if playerLevel >= (self.rxp and self.rxp.player and self.rxp.player.maxlevel or 60) then
        return 0
    end
    local baseXP = q.questLevel * 55 + 100
    local diff = q.questLevel - playerLevel
    local mult = math_min(1.0, math_max(0.1, (20 + 2 * diff) / 10))
    return math_floor(baseXP * mult)
end

function Adapter:GetNPC(npcId)
    local qdb = self.QuestieDB
    if not qdb or not npcId then return nil end
    if type(qdb.GetNPC) == "function" then
        local ok, npc = pcall(qdb.GetNPC, qdb, npcId)
        if ok and npc then return npc end
    end
    return nil
end

function Adapter:GetObject(objId)
    local qdb = self.QuestieDB
    if not qdb or not objId then return nil end
    if type(qdb.GetObject) == "function" then
        local ok, obj = pcall(qdb.GetObject, qdb, objId)
        if ok and obj then return obj end
    end
    return nil
end

function Adapter:GetItem(itemId)
    local qdb = self.QuestieDB
    if not qdb or not itemId then return nil end
    if type(qdb.GetItem) == "function" then
        local ok, item = pcall(qdb.GetItem, qdb, itemId)
        if ok and item then return item end
    end
    return nil
end

function Adapter:AreaIdToUiMapId(areaId)
    if not areaId then return nil end
    if self.ZoneDB and type(self.ZoneDB.GetUiMapIdByAreaId) == "function" then
        local ok, uiMapId = pcall(self.ZoneDB.GetUiMapIdByAreaId, self.ZoneDB, areaId)
        if ok and uiMapId then return uiMapId end
    end
    return nil
end

function Adapter:ZoneCoordsToWorld(uiMapId, xPct, yPct)
    if not uiMapId or not xPct or not yPct then return nil end
    if self.HBD and type(self.HBD.GetWorldCoordinatesFromZone) == "function" then
        local ok, wx, wy, instance = pcall(self.HBD.GetWorldCoordinatesFromZone, self.HBD, xPct / 100, yPct / 100, uiMapId)
        if ok and wx and wy then
            return wx, wy, instance
        end
    end
    return nil
end

function Adapter:WorldDistance(wx1, wy1, inst1, wx2, wy2, inst2)
    if not (wx1 and wy1 and wx2 and wy2) then
        return 999999
    end
    if inst1 ~= nil and inst2 ~= nil and inst1 ~= inst2 then
        -- Cross-continent / cross-instance penalty in effective yards
        return 25000
    end
    local dx = wx1 - wx2
    local dy = wy1 - wy2
    return math_sqrt(dx * dx + dy * dy)
end

-- Terrain-aware walking distance between two location tables `{ wx, wy, instance, uiMapId }`.
-- Penalizes cross-zone straight-line shortcuts that cut across mountain ridges / zone walls.
function Adapter:TravelDistance(p1, p2)
    if not (p1 and p2) then
        return 0
    end
    local raw = self:WorldDistance(p1.wx, p1.wy, p1.instance, p2.wx, p2.wy, p2.instance)
    if raw >= 20000 then
        return raw
    end
    local profile = addon.db and addon.db.profile or addon.DEFAULTS.profile
    if profile.crossZonePenalty ~= false
        and p1.uiMapId and p2.uiMapId
        and p1.uiMapId ~= p2.uiMapId
    then
        return (raw * 1.35) + 350
    end
    return raw
end

-- Selects the spawn point from a Questie spawnList (`table<AreaId, {x,y}[]>`) closest to `refPoint`
function Adapter:PickBestSpawn(spawns, refPoint)
    if type(spawns) ~= "table" then return nil end
    local best = nil
    local bestDist = 1e12

    for areaId, coordList in pairs(spawns) do
        local uiMapId = self:AreaIdToUiMapId(areaId)
        if uiMapId and type(coordList) == "table" and #coordList > 0 then
            -- Use first valid coordinate or centroid of first few spawns
            local c = coordList[1]
            if type(c) == "table" and c[1] and c[2] and c[1] >= 0 and c[2] >= 0 then
                local wx, wy, instance = self:ZoneCoordsToWorld(uiMapId, c[1], c[2])
                if wx and wy then
                    local candPoint = {
                        uiMapId = uiMapId,
                        areaId = areaId,
                        x = c[1],
                        y = c[2],
                        wx = wx,
                        wy = wy,
                        instance = instance,
                    }
                    local dist = refPoint and self:TravelDistance(candPoint, refPoint) or 0
                    if dist < bestDist then
                        bestDist = dist
                        best = candPoint
                    end
                end
            end
        end
    end

    return best
end

function Adapter:ResolveStarterInfo(questId, refPoint)
    local q = self:GetQuestData(questId)
    if not q or type(q.startedBy) ~= "table" then return nil end

    -- [1] = NPC starters
    local npcIds = q.startedBy[1]
    if type(npcIds) == "table" then
        for _, npcId in ipairs(npcIds) do
            local npc = self:GetNPC(npcId)
            if npc and npc.friendly ~= false and npc.spawns then
                local loc = self:PickBestSpawn(npc.spawns, refPoint)
                if loc then
                    loc.kind = "npc"
                    loc.id = npcId
                    loc.name = npc.name
                    return loc
                end
            end
        end
    end

    -- [2] = Object starters
    local objIds = q.startedBy[2]
    if type(objIds) == "table" then
        for _, objId in ipairs(objIds) do
            local obj = self:GetObject(objId)
            if obj and obj.spawns then
                local loc = self:PickBestSpawn(obj.spawns, refPoint)
                if loc then
                    loc.kind = "object"
                    loc.id = objId
                    loc.name = obj.name
                    return loc
                end
            end
        end
    end

    -- [3] = Item-drop starters (check player bags FIRST for instant 0-yd .use!)
    local itemIds = q.startedBy[3]
    if type(itemIds) == "table" then
        for _, itemId in ipairs(itemIds) do
            local item = self:GetItem(itemId)
            local itemName = (item and item.name)
                or (self.QuestieDB and self.QuestieDB.QueryItemSingle and select(2, pcall(self.QuestieDB.QueryItemSingle, itemId, "name")))
                or ("Item #" .. tostring(itemId))

            if self:PlayerHasItemInBags(itemId) then
                local bagLoc = refPoint and {
                    uiMapId = refPoint.uiMapId,
                    areaId = refPoint.areaId,
                    x = refPoint.x,
                    y = refPoint.y,
                    wx = refPoint.wx,
                    wy = refPoint.wy,
                    instance = refPoint.instance,
                } or {}
                bagLoc.kind = "item_in_bags"
                bagLoc.id = itemId
                bagLoc.itemName = itemName
                bagLoc.inBags = true
                return bagLoc
            end

            if item and type(item.npcDrops) == "table" then
                local dropMobCount = #item.npcDrops
                for _, npcId in ipairs(item.npcDrops) do
                    local npc = self:GetNPC(npcId)
                    if npc and npc.spawns then
                        local loc = self:PickBestSpawn(npc.spawns, refPoint)
                        if loc then
                            loc.kind = "item"
                            loc.id = itemId
                            loc.itemName = itemName
                            loc.mobId = npcId
                            loc.name = npc.name
                            loc.dropMobCount = dropMobCount
                            loc.isWorldDropStarter = (dropMobCount > 10)
                            return loc
                        end
                    end
                end
            end
        end
    end

    return nil
end

function Adapter:ResolveFinisherInfo(questId, refPoint)
    local q = self:GetQuestData(questId)
    if not q or type(q.finishedBy) ~= "table" then return nil end

    local npcIds = q.finishedBy[1]
    if type(npcIds) == "table" then
        for _, npcId in ipairs(npcIds) do
            local npc = self:GetNPC(npcId)
            if npc and npc.friendly ~= false and npc.spawns then
                local loc = self:PickBestSpawn(npc.spawns, refPoint)
                if loc then
                    loc.kind = "npc"
                    loc.id = npcId
                    loc.name = npc.name
                    return loc
                end
            end
        end
    end

    local objIds = q.finishedBy[2]
    if type(objIds) == "table" then
        for _, objId in ipairs(objIds) do
            local obj = self:GetObject(objId)
            if obj and obj.spawns then
                local loc = self:PickBestSpawn(obj.spawns, refPoint)
                if loc then
                    loc.kind = "object"
                    loc.id = objId
                    loc.name = obj.name
                    return loc
                end
            end
        end
    end

    return nil
end

function Adapter:ResolveObjectivesInfo(questId, refPoint)
    local q = self:GetQuestData(questId)
    if not q then return {} end

    local results = {}
    local objs = q.objectives
    local objIndex = 0

    if type(objs) == "table" then
        -- [1] Creature objectives
        if type(objs[1]) == "table" then
            for _, entry in ipairs(objs[1]) do
                objIndex = objIndex + 1
                local npc = self:GetNPC(entry[1])
                local loc = npc and npc.spawns and self:PickBestSpawn(npc.spawns, refPoint) or nil
                tinsert(results, {
                    objIndex = objIndex,
                    kind = "monster",
                    id = entry[1],
                    name = (npc and npc.name) or entry[2] or "Target",
                    text = entry[2],
                    loc = loc,
                })
            end
        end

        -- [2] Object objectives
        if type(objs[2]) == "table" then
            for _, entry in ipairs(objs[2]) do
                objIndex = objIndex + 1
                local obj = self:GetObject(entry[1])
                local loc = obj and obj.spawns and self:PickBestSpawn(obj.spawns, refPoint) or nil
                tinsert(results, {
                    objIndex = objIndex,
                    kind = "object",
                    id = entry[1],
                    name = (obj and obj.name) or entry[2] or "Object",
                    text = entry[2],
                    loc = loc,
                })
            end
        end

        -- [3] Item objectives
        if type(objs[3]) == "table" then
            for _, entry in ipairs(objs[3]) do
                objIndex = objIndex + 1
                local item = self:GetItem(entry[1])
                local loc, mobName
                if item then
                    if type(item.npcDrops) == "table" then
                        for _, npcId in ipairs(item.npcDrops) do
                            local npc = self:GetNPC(npcId)
                            if npc and npc.spawns then
                                local candidate = self:PickBestSpawn(npc.spawns, refPoint)
                                if candidate then
                                    loc = candidate
                                    mobName = npc.name
                                    break
                                end
                            end
                        end
                    end
                    if not loc and type(item.objectDrops) == "table" then
                        for _, objId in ipairs(item.objectDrops) do
                            local obj = self:GetObject(objId)
                            if obj and obj.spawns then
                                local candidate = self:PickBestSpawn(obj.spawns, refPoint)
                                if candidate then
                                    loc = candidate
                                    break
                                end
                            end
                        end
                    end
                end
                tinsert(results, {
                    objIndex = objIndex,
                    kind = "item",
                    id = entry[1],
                    name = (item and item.name) or entry[2] or "Quest Item",
                    mobName = mobName,
                    text = entry[2],
                    loc = loc,
                })
            end
        end

        -- [5] KillCredit objectives
        if type(objs[5]) == "table" then
            for _, entry in ipairs(objs[5]) do
                objIndex = objIndex + 1
                local rootNpc = self:GetNPC(entry[2])
                local loc = rootNpc and rootNpc.spawns and self:PickBestSpawn(rootNpc.spawns, refPoint) or nil
                if not loc and type(entry[1]) == "table" then
                    for _, npcId in ipairs(entry[1]) do
                        local npc = self:GetNPC(npcId)
                        if npc and npc.spawns then
                            loc = self:PickBestSpawn(npc.spawns, refPoint)
                            if loc then
                                rootNpc = rootNpc or npc
                                break
                            end
                        end
                    end
                end
                tinsert(results, {
                    objIndex = objIndex,
                    kind = "monster",
                    id = entry[2],
                    name = (rootNpc and rootNpc.name) or entry[3] or "Target",
                    text = entry[3],
                    loc = loc,
                })
            end
        end
    end

    -- TriggerEnd (exploration / escort / event objective)
    if q.triggerEnd and type(q.triggerEnd) == "table" and type(q.triggerEnd[2]) == "table" then
        local loc = self:PickBestSpawn(q.triggerEnd[2], refPoint)
        if loc then
            objIndex = objIndex + 1
            tinsert(results, {
                objIndex = objIndex,
                kind = "event",
                name = q.triggerEnd[1] or q.name,
                text = q.triggerEnd[1],
                loc = loc,
            })
        end
    end

    return results
end

--------------------------------------------------------------------------------
-- Addon Lifecycle
--------------------------------------------------------------------------------
function addon:OnInitialize()
    local AceDB = LibStub and LibStub("AceDB-3.0", true)
    if AceDB then
        self.db = AceDB:New("GuideWeaverDB", self.DEFAULTS, true)
        self.charDb = AceDB:New("GuideWeaverCharDB", { char = self.DEFAULTS.char })
    else
        _G.GuideWeaverDB = _G.GuideWeaverDB or { profile = self.DEFAULTS.profile }
        _G.GuideWeaverCharDB = _G.GuideWeaverCharDB or { char = self.DEFAULTS.char }
        self.db = _G.GuideWeaverDB
        self.charDb = _G.GuideWeaverCharDB
    end

    if self.SetupSettings then
        self:SafeCall("SetupSettings", self.SetupSettings, self)
    end
    if self.RegisterChatCommand then
        self:RegisterChatCommand("gw", "HandleSlashCommand")
        self:RegisterChatCommand("guideweaver", "HandleSlashCommand")
        self:RegisterChatCommand("rxpbq", "HandleSlashCommand")
    end
end

function addon:OnEnable()
    self:TryActivateIntegration()
end

function addon:TryActivateIntegration()
    if self.integrationActive then
        return true
    end

    if self.Adapter:Bind() then
        self.integrationActive = true
        if self.InstallInjectorHook then
            self:SafeCall("InstallInjectorHook", self.InstallInjectorHook, self)
        end
        if self.InitializeUI then
            self:SafeCall("InitializeUI", self.InitializeUI, self)
        end
        -- If RXP already loaded a guide while Questie was still warming up, refresh it once seamlessly
        local rxp = self.Adapter.rxp
        if rxp and rxp.currentGuide and not rxp.currentGuide.empty then
            self:RequestGuideReload()
        end
        return true
    end

    -- Poll gently while Questie finishes async database startup
    if not self.startupTicker and _G.C_Timer and _G.C_Timer.NewTicker then
        local attempts = 0
        self.startupTicker = _G.C_Timer.NewTicker(1.0, function(ticker)
            attempts = attempts + 1
            if self:TryActivateIntegration() or attempts >= 45 then
                ticker:Cancel()
                self.startupTicker = nil
            end
        end)
    end
    return false
end

function addon:GetQuestOverride(questId)
    local char = self.charDb and self.charDb.char
    if not char or not questId then return nil end
    if char.forcedQuests and char.forcedQuests[questId] then
        return "force"
    end
    if char.ignoredQuests and char.ignoredQuests[questId] then
        return "ignore"
    end
    return nil
end

function addon:IsAlertDismissed(questId)
    local char = self.charDb and self.charDb.char
    return char and char.dismissedAlerts and char.dismissedAlerts[questId] or false
end

function addon:DismissAlert(questId)
    local char = self.charDb and self.charDb.char
    if not char or not questId then return end
    char.dismissedAlerts = char.dismissedAlerts or {}
    char.dismissedAlerts[questId] = true
    self:RequestGuideReload()
end

function addon:SetQuestOverride(questId, mode)
    local char = self.charDb and self.charDb.char
    if not char or not questId then return end
    char.forcedQuests = char.forcedQuests or {}
    char.ignoredQuests = char.ignoredQuests or {}
    char.dismissedAlerts = char.dismissedAlerts or {}
    char.dismissedAlerts[questId] = nil

    if mode == "force" then
        char.forcedQuests[questId] = true
        char.ignoredQuests[questId] = nil
    elseif mode == "ignore" then
        char.ignoredQuests[questId] = true
        char.forcedQuests[questId] = nil
    else
        char.forcedQuests[questId] = nil
        char.ignoredQuests[questId] = nil
    end

    self:RequestGuideReload()
end

function addon:RequestGuideReload()
    local rxp = self.Adapter and self.Adapter.rxp
    if not rxp or not rxp.currentGuide or rxp.currentGuide.empty then
        return
    end
    if _G.InCombatLockdown and _G.InCombatLockdown() then
        self.reloadAfterCombat = true
        return
    end
    if self.reloadScheduled then return end
    self.reloadScheduled = true

    local function doReload()
        self.reloadScheduled = false
        if rxp.currentGuide and not rxp.currentGuide.empty and type(rxp.ReloadGuide) == "function" then
            self:SafeCall("ReloadGuide", rxp.ReloadGuide, rxp, true)
        end
    end

    if _G.C_Timer and _G.C_Timer.After then
        _G.C_Timer.After(0.05, doReload)
    else
        doReload()
    end
end

function addon:ToggleStockPreview(forceState)
    if forceState ~= nil then
        self.previewStockMode = forceState and true or false
    else
        self.previewStockMode = not self.previewStockMode
    end
    self:RequestGuideReload()
end

function addon:IsDungeonQuestQueued(questId)
    local char = self.charDb and self.charDb.char
    return char and char.queuedDungeonQuests and char.queuedDungeonQuests[questId] or false
end

function addon:SetDungeonQuestQueued(questId, queued)
    local char = self.charDb and self.charDb.char
    if not char or not questId then return end
    char.queuedDungeonQuests = char.queuedDungeonQuests or {}
    if queued then
        char.queuedDungeonQuests[questId] = true
    else
        char.queuedDungeonQuests[questId] = nil
    end
    self:RequestGuideReload()
end

function addon:HandleSlashCommand(input)
    input = (input or ""):match("^%s*(.-)%s*$"):lower()
    if input == "config" or input == "settings" or input == "options" then
        if self.OpenSettings then
            self:OpenSettings()
        end
    elseif input == "dungeons" or input == "dungeon" or input == "prep" then
        if self.ToggleInspector then
            self:ToggleInspector(true, "dungeons")
        end
    elseif input == "status" or input == "diag" then
        local ready = self.Adapter and self.Adapter:IsReady()
        local rep = self.lastReport
        local ms = self.ExcursionManager and self.ExcursionManager.pendingMilestone
        local ccList = self.ExcursionManager and self.ExcursionManager.availableClassChains
        local ccSummary = ms and string.format("%s (#%d)", tostring(ms.name), ms.rootQuestId)
            or ((ccList and ccList[1]) and string.format("%s (#%d)", tostring(ccList[1].name), ccList[1].questId) or "None")
        self:Notify("v%s | Ready=%s | ExcursionMgr=%s | Guide=%s | Woven=%d | ClassChain=%s",
            tostring(self.version),
            tostring(ready),
            tostring(self.ExcursionManager ~= nil),
            tostring(rep and rep.guideName or "None"),
            tonumber(rep and rep.injectedCount or 0),
            ccSummary)
    elseif input == "return" or input == "cancel" then
        if self.ChapterBridge and self.ChapterBridge:GetActiveBridge() then
            self.ChapterBridge:CancelBridge()
            self:Notify("Cancelled Chapter Bridge and restored your original guide.")
        elseif self.ExcursionManager and self.ExcursionManager:GetActiveExcursion() then
            self.ExcursionManager:CancelExcursion()
            self:Notify("Ended Excursion and returned focus to your guide step.")
        else
            self:Notify("No active Excursion or Chapter Bridge running.")
        end
    elseif input == "bridge" or input == "next" or input == "skip" then
        if self.ToggleInspector then
            self:ToggleInspector(true, "bridge")
        end
    elseif input == "stock" or input == "preview" then
        self:ToggleStockPreview()
        self:Notify(self.previewStockMode
            and "Stock Preview enabled (showing unmodified RXP guide)."
            or "Stock Preview disabled (woven steps active).")
    elseif input == "reload" or input == "refresh" then
        self.Adapter:InvalidateCache()
        self:RequestGuideReload()
        self:Notify("Re-evaluated and reloaded active guide.")
    elseif input == "reset" then
        if self.charDb and self.charDb.char then
            self.charDb.char.forcedQuests = {}
            self.charDb.char.ignoredQuests = {}
            self.charDb.char.dismissedAlerts = {}
            self.charDb.char.dismissedMilestones = {}
            self.charDb.char.dismissedBridges = {}
            self.charDb.char.approvedGuides = {}
            self.charDb.char.queuedDungeonQuests = {}
            self.charDb.char.activeExcursion = nil
            self.charDb.char.activeBridge = nil
        end
        self.previewStockMode = false
        self:RequestGuideReload()
        self:Notify("Cleared per-character overrides and dungeon prep queue.")
    else
        if self.ToggleInspector then
            self:ToggleInspector()
        elseif self.OpenSettings then
            self:OpenSettings()
        end
    end
end
