local addonName, addon = ...
addon = _G.RXPBestQuest or addon

local pairs, ipairs, type, tonumber, tostring = pairs, ipairs, type, tonumber, tostring
local tinsert = table.insert
local math_abs, math_min, math_max = math.abs, math.min, math.max

--------------------------------------------------------------------------------
-- DungeonPrep
-- Discovers Classic & custom Forever dungeons from QuestieDB + ZoneDB, audits
-- every faction/class-compatible dungeon quest for missing outdoor prerequisite
-- chains, and lets players 1-click queue missing pre-chains so they weave
-- automatically onto their leveling guide whenever passing nearby.
--------------------------------------------------------------------------------
local DungeonPrep = {}
addon.DungeonPrep = DungeonPrep

DungeonPrep.catalogBuilt = false
DungeonPrep.dungeons = {}       -- Ordered array of `{ id, name, minLevel, maxLevel, questIds = {} }`
DungeonPrep.dungeonById = {}    -- `[areaId] = dungeonEntry`

local CLASSIC_DUNGEONS = {
    [2437] = { name = "Ragefire Chasm",       minLevel = 13, maxLevel = 18, faction = "Horde" },
    [1581] = { name = "The Deadmines",        minLevel = 17, maxLevel = 24 },
    [718]  = { name = "Wailing Caverns",      minLevel = 17, maxLevel = 24 },
    [209]  = { name = "Shadowfang Keep",      minLevel = 20, maxLevel = 27 },
    [719]  = { name = "Blackfathom Deeps",    minLevel = 22, maxLevel = 30 },
    [717]  = { name = "The Stockade",         minLevel = 22, maxLevel = 30, faction = "Alliance" },
    [721]  = { name = "Gnomeregan",           minLevel = 26, maxLevel = 35 },
    [491]  = { name = "Razorfen Kraul",       minLevel = 29, maxLevel = 36 },
    [796]  = { name = "Scarlet Monastery",    minLevel = 29, maxLevel = 42 },
    [722]  = { name = "Razorfen Downs",       minLevel = 35, maxLevel = 43 },
    [1337] = { name = "Uldaman",              minLevel = 38, maxLevel = 47 },
    [1176] = { name = "Zul'Farrak",           minLevel = 42, maxLevel = 50 },
    [2100] = { name = "Maraudon",             minLevel = 45, maxLevel = 52 },
    [1477] = { name = "Sunken Temple",        minLevel = 49, maxLevel = 55 },
    [1584] = { name = "Blackrock Depths",     minLevel = 50, maxLevel = 60 },
    [1583] = { name = "Blackrock Spire",      minLevel = 55, maxLevel = 60 },
    [2557] = { name = "Dire Maul",            minLevel = 55, maxLevel = 60 },
    [2057] = { name = "Scholomance",          minLevel = 57, maxLevel = 60 },
    [2017] = { name = "Stratholme",           minLevel = 57, maxLevel = 60 },
}

-- Checks if player's faction/race/class can ever do `questId` (ignoring current level so upcoming dungeons appear)
local function IsQuestCharacterCompatible(questId)
    local Adapter = addon.Adapter
    local q = Adapter:GetQuestData(questId)
    if not q or q.isRaid then return false end

    local qdb = Adapter.QuestieDB
    if qdb and qdb.autoBlacklist and qdb.autoBlacklist[questId] then
        return false
    end

    if q.requiredRaces and q.requiredRaces > 0 and not Adapter:HasRequiredRace(q.requiredRaces) then
        return false
    end

    if q.requiredClasses and q.requiredClasses > 0 and not Adapter:HasRequiredClass(q.requiredClasses) then
        return false
    end

    if type(q.exclusiveTo) == "table" then
        for _, exId in ipairs(q.exclusiveTo) do
            if Adapter:IsQuestTurnedIn(exId) then
                return false
            end

        end
    end

    return true
end

-- Checks ForeverDungeonJournal's explicit prerequisite chain table (handles item-bridged chains like #92753 Destruction in Deadmines)
function DungeonPrep:GetExplicitMissingPrereqs(questId)
    local FDJ = _G.ForeverDungeonJournal_NS
    local chains = FDJ and FDJ.QUEST_PREREQ_CHAINS
    local chain = chains and chains[questId]
    if type(chain) ~= "table" or #chain == 0 then
        return nil
    end

    local Adapter = addon.Adapter
    local missing = {}
    local seen = {}
    for _, step in ipairs(chain) do
        local pid = tonumber(step and step.id)
        if pid == questId then
            break
        end
        if pid and pid > 0 and not seen[pid] and not (step and step.optional) then
            local pq = Adapter:GetQuestData(pid)
            if pq and not Adapter:IsQuestTurnedIn(pid) and IsQuestCharacterCompatible(pid) then
                seen[pid] = true
                tinsert(missing, pid)
            end
        end
    end
    return (#missing > 0) and missing or nil
end

-- Resolves uncompleted prerequisite quest IDs for `questId` (relaxed level check so upcoming dungeon chains preview cleanly)
local function TraceMissingPrereqsForPreview(questId, visited, depth)
    local Adapter = addon.Adapter
    depth = depth or 0
    if depth > 18 then return {} end

    visited = visited or {}
    if visited[questId] then return nil end
    visited[questId] = true

    local q = Adapter:GetQuestData(questId)
    if not q then
        visited[questId] = nil
        return nil
    end

    local ordered = {}
    local seen = {}
    local function addList(list)
        for _, id in ipairs(list) do
            if not seen[id] then
                seen[id] = true
                tinsert(ordered, id)
            end
        end
    end

    -- OR-prerequisites
    if type(q.preQuestSingle) == "table" and #q.preQuestSingle > 0 then
        local done = false
        for _, pid in ipairs(q.preQuestSingle) do
            if Adapter:IsQuestTurnedIn(pid) then
                done = true
                break
            end
        end
        if not done then
            local bestBranch = nil
            for _, pid in ipairs(q.preQuestSingle) do
                if IsQuestCharacterCompatible(pid) then
                    local subVis = {}
                    for k, v in pairs(visited) do subVis[k] = v end
                    local sub = TraceMissingPrereqsForPreview(pid, subVis, depth + 1)
                    if sub then
                        tinsert(sub, pid)
                        if not bestBranch or #sub < #bestBranch then
                            bestBranch = sub
                        end
                    end
                end
            end
            if not bestBranch then
                visited[questId] = nil
                return nil
            end
            addList(bestBranch)
        end
    end

    -- AND-prerequisites
    if type(q.preQuestGroup) == "table" and #q.preQuestGroup > 0 then
        for _, pid in ipairs(q.preQuestGroup) do
            if not Adapter:IsQuestTurnedIn(pid) then
                if not IsQuestCharacterCompatible(pid) then
                    visited[questId] = nil
                    return nil
                end
                local sub = TraceMissingPrereqsForPreview(pid, visited, depth + 1)
                if not sub then
                    visited[questId] = nil
                    return nil
                end
                addList(sub)
                if not seen[pid] then
                    seen[pid] = true
                    tinsert(ordered, pid)
                end
            end
        end
    end

    visited[questId] = nil
    return ordered
end

function DungeonPrep:ResetCache()
    self.catalogBuilt = false
    self.dungeons = {}
    self.dungeonById = {}
end

function DungeonPrep:EnsureCatalog()
    if self.catalogBuilt then
        return self.dungeons
    end

    local Adapter = addon.Adapter
    local qdb = Adapter and Adapter.QuestieDB
    if not qdb then return self.dungeons end

    local questIds = nil
    local libQDB = _G.LibQuestieDB
    if libQDB and libQDB.Quest and type(libQDB.Quest.GetAllIds) == "function" then
        local ok, ids = pcall(libQDB.Quest.GetAllIds)
        if ok and type(ids) == "table" then questIds = ids end
    elseif type(qdb.QuestPointers) == "table" then
        questIds = {}
        for qid in pairs(qdb.QuestPointers) do
            questIds[#questIds + 1] = qid
        end
    end

    if not questIds then
        self.catalogBuilt = true
        return self.dungeons
    end

    local buckets = {}
    local queryQuest = qdb.QueryQuestSingle
    local isDungeonFn = qdb.IsDungeonQuest

    for i = 1, #questIds do
        local qid = questIds[i]
        local zoneOrSort = 0
        if type(queryQuest) == "function" then
            local okZ, z = pcall(queryQuest, qid, "zoneOrSort")
            if okZ and tonumber(z) then zoneOrSort = tonumber(z) end
        end

        local isDung = false
        if zoneOrSort > 0 and (CLASSIC_DUNGEONS[zoneOrSort] or Adapter:IsDungeonZone(zoneOrSort)) then
            isDung = true
        elseif type(isDungeonFn) == "function" then
            local okD, resD = pcall(isDungeonFn, qid)
            if okD and resD then isDung = true end
        end

        if isDung and zoneOrSort > 0 and IsQuestCharacterCompatible(qid) then
            local parentAreaId = Adapter:GetParentZoneId(zoneOrSort) or zoneOrSort
            local preset = CLASSIC_DUNGEONS[parentAreaId] or CLASSIC_DUNGEONS[zoneOrSort]
            local dungId = CLASSIC_DUNGEONS[parentAreaId] and parentAreaId or (CLASSIC_DUNGEONS[zoneOrSort] and zoneOrSort or parentAreaId)

            local bucket = buckets[dungId]
            if not bucket then
                local dName = (preset and preset.name) or Adapter:GetDungeonName(dungId) or ("Dungeon #" .. tostring(dungId))
                bucket = {
                    id = dungId,
                    name = dName,
                    minLevel = preset and preset.minLevel or 99,
                    maxLevel = preset and preset.maxLevel or 1,
                    hasPresetRange = (preset ~= nil),
                    questIds = {},
                }
                buckets[dungId] = bucket
            end

            tinsert(bucket.questIds, qid)
            if not bucket.hasPresetRange then
                local q = Adapter:GetQuestData(qid)
                local qlvl = q and q.questLevel or 0
                if qlvl > 0 then
                    bucket.minLevel = math_min(bucket.minLevel, math_max(1, qlvl - 3))
                    bucket.maxLevel = math_max(bucket.maxLevel, qlvl + 2)
                end
            end
        end
    end

    -- Also merge ForeverDungeonJournal's dungeon quest catalog when installed so outdoor-zone-tagged
    -- dungeon quests (e.g. #92753 Destruction in Deadmines, #373 The Unsent Letter, class dungeon quests) appear!
    local FDJ = _G.ForeverDungeonJournal_NS
    if FDJ and type(FDJ.DB) == "table" then
        local playerFaction = Adapter:GetPlayerFaction()
        local classToken = Adapter:GetPlayerClassInfo()
        local bucketByLowerName = {}
        local seenQuestInBucket = {}
        for _, b in pairs(buckets) do
            bucketByLowerName[b.name:lower()] = b
            seenQuestInBucket[b.id] = {}
            for _, existingQid in ipairs(b.questIds) do
                seenQuestInBucket[b.id][existingQid] = true
            end
        end

        local WING_PARENTS = {
            ["scarlet monastery"] = 796,
            ["dire maul"]         = 2557,
            ["stratholme"]        = 2017,
            ["lower blackrock spire"] = 1583,
            ["upper blackrock spire"] = 1583,
        }

        local syntheticId = 900000
        for pageName, pageData in pairs(FDJ.DB) do
            if type(pageName) == "string" and not pageName:match("^__")
                and type(pageData) == "table" and not pageData.previewOnly
                and type(pageData.quests) == "table" and #pageData.quests > 0
            then
                local lp = pageName:lower()
                local targetBucket = bucketByLowerName[lp]
                if not targetBucket then
                    local prefix = lp:match("^([^:]+):")
                    local mappedAreaId = (prefix and WING_PARENTS[prefix]) or WING_PARENTS[lp]
                    if mappedAreaId and buckets[mappedAreaId] then
                        targetBucket = buckets[mappedAreaId]
                    elseif mappedAreaId and CLASSIC_DUNGEONS[mappedAreaId] then
                        local preset = CLASSIC_DUNGEONS[mappedAreaId]
                        targetBucket = {
                            id = mappedAreaId,
                            name = preset.name,
                            minLevel = preset.minLevel,
                            maxLevel = preset.maxLevel,
                            hasPresetRange = true,
                            questIds = {},
                        }
                        buckets[mappedAreaId] = targetBucket
                        bucketByLowerName[preset.name:lower()] = targetBucket
                        seenQuestInBucket[mappedAreaId] = {}
                    else
                        syntheticId = syntheticId + 1
                        local minL, maxL = 15, 60
                        if type(pageData.level) == "string" then
                            local l1, l2 = pageData.level:match("(%d+)%s*%-%s*(%d+)")
                            if l1 and l2 then minL, maxL = tonumber(l1), tonumber(l2) end
                        end
                        targetBucket = {
                            id = syntheticId,
                            name = pageName,
                            minLevel = minL,
                            maxLevel = maxL,
                            hasPresetRange = true,
                            questIds = {},
                        }
                        buckets[syntheticId] = targetBucket
                        bucketByLowerName[lp] = targetBucket
                        seenQuestInBucket[syntheticId] = {}
                    end
                end

                local seenSet = seenQuestInBucket[targetBucket.id]
                for _, fq in ipairs(pageData.quests) do
                    local fqid = tonumber(fq and fq.id)
                    if fqid and fqid > 0 and not seenSet[fqid] then
                        local facOk = (not fq.faction or fq.faction == "Both" or fq.faction == playerFaction)
                        local clsOk = (not fq.classOnly or fq.classOnly == classToken)
                        if facOk and clsOk and Adapter:GetQuestData(fqid) and IsQuestCharacterCompatible(fqid) then
                            seenSet[fqid] = true
                            tinsert(targetBucket.questIds, fqid)
                        end
                    end
                end
            end
        end
    end

    local list = {}
    for _, b in pairs(buckets) do
        if #b.questIds > 0 then
            if b.minLevel > b.maxLevel then
                b.minLevel = 15
                b.maxLevel = 60
            end
            table.sort(b.questIds, function(a, bId)
                local qa = Adapter:GetQuestData(a)
                local qb = Adapter:GetQuestData(bId)
                local la = qa and qa.questLevel or 0
                local lb = qb and qb.questLevel or 0
                if la ~= lb then return la < lb end
                return a < bId
            end)
            tinsert(list, b)
            self.dungeonById[b.id] = b
        end
    end

    table.sort(list, function(a, b)
        if a.minLevel ~= b.minLevel then return a.minLevel < b.minLevel end
        return a.name < b.name
    end)

    self.dungeons = list
    self.catalogBuilt = true
    return self.dungeons
end

function DungeonPrep:GetDungeons()
    return self:EnsureCatalog()
end

function DungeonPrep:GetRecommendedDungeonIndex()
    local list = self:EnsureCatalog()
    if #list == 0 then return 1 end
    local lvl = addon.Adapter:GetPlayerLevel()
    local bestIdx = 1
    local bestDiff = 999

    for idx, d in ipairs(list) do
        local mid = (d.minLevel + d.maxLevel) * 0.5
        -- Slight preference for dungeons slightly ahead of player level (`lvl + 1`)
        local diff = math_abs(mid - (lvl + 1))
        if lvl >= d.minLevel - 3 and lvl <= d.maxLevel + 2 then
            diff = diff * 0.4
        end
        if diff < bestDiff then
            bestDiff = diff
            bestIdx = idx
        end
    end
    return bestIdx
end

function DungeonPrep:EvaluateDungeon(dungeonId)
    self:EnsureCatalog()
    local d = self.dungeonById[dungeonId]
    if not d then return nil end

    local Adapter = addon.Adapter
    if addon.PayoffAnalyzer then
        addon.PayoffAnalyzer:EnsureReverseIndex()
    end

    local entries = {}
    local readyCount = 0
    local doneCount = 0
    local needsChainCount = 0
    local queuedCount = 0

    for _, qid in ipairs(d.questIds) do
        local q = Adapter:GetQuestData(qid)
        if q and not addon:IsSuggestionDismissed(qid) then
            local status = "READY"
            local prereqIds = {}
            local prereqNames = {}
            local chainXP = Adapter:GetQuestXP(qid) or 0

            if Adapter:IsQuestTurnedIn(qid) then
                status = "DONE"
                doneCount = doneCount + 1
            elseif Adapter:IsOnQuest(qid) then
                status = "IN_LOG"
                readyCount = readyCount + 1
            else
                local missing = TraceMissingPrereqsForPreview(qid)
                if missing and #missing == 0 then
                    local explicitMissing = self:GetExplicitMissingPrereqs(qid)
                    if explicitMissing and #explicitMissing > 0 then
                        missing = explicitMissing
                    end
                end
                if missing == nil then
                    status = "LOCKED"
                elseif #missing == 0 then
                    status = "READY"
                    readyCount = readyCount + 1
                else
                    status = "NEEDS_CHAIN"
                    needsChainCount = needsChainCount + 1
                    prereqIds = missing
                    for _, pid in ipairs(missing) do
                        local pq = Adapter:GetQuestData(pid)
                        tinsert(prereqNames, pq and pq.name or ("#" .. tostring(pid)))
                        chainXP = chainXP + (Adapter:GetQuestXP(pid) or 0)
                    end
                end
            end

            local startAvailable, startReason = Adapter:GetQuestStartAvailability(qid)
            if status == "READY" and not startAvailable then
                status = "WAITING_ITEM"
                readyCount = math_max(0, readyCount - 1)
            end
            if addon:IsSuggestionDismissed(qid, prereqIds) then
                if status=="NEEDS_CHAIN" then needsChainCount=math_max(0,needsChainCount-1) end
                if status=="READY" then readyCount=math_max(0,readyCount-1) end
                status="LOCKED"
            end
            if status ~= "LOCKED" then
                local isQueued = addon:IsDungeonQuestQueued(qid)
                if isQueued and status == "NEEDS_CHAIN" then
                    queuedCount = queuedCount + 1
                end

                local notableRewards = {}
                if addon.PayoffAnalyzer and addon.PayoffAnalyzer.rewardsByQuest then
                    local rItems = addon.PayoffAnalyzer.rewardsByQuest[qid]
                    if type(rItems) == "table" then
                        for _, iid in ipairs(rItems) do
                            local rInfo = addon.PayoffAnalyzer:InspectRewardItem(iid, q.questLevel)
                            if rInfo then
                                tinsert(notableRewards, rInfo)
                            end
                        end
                    end
                end

                local ctx = Adapter.GetQuestContextInfo and Adapter:GetQuestContextInfo(qid, nil, d.name) or nil
                local prereqStartZone = nil
                if #prereqIds > 0 and Adapter.GetQuestContextInfo then
                    local firstCtx = Adapter:GetQuestContextInfo(prereqIds[1], nil, nil)
                    prereqStartZone = firstCtx and firstCtx.shortLocation or nil
                end

                tinsert(entries, {
                    questId = qid,
                    name = q.name,
                    dungeonName = d.name,
                    questLevel = q.questLevel or d.minLevel,
                    requiredLevel = q.requiredLevel or 1,
                    status = status,
                    startReason = startReason,
                    isQueued = isQueued,
                    isForced = (addon:GetQuestOverride(qid) == "force"),
                    prereqIds = prereqIds,
                    prereqNames = prereqNames,
                    prereqStartZone = prereqStartZone,
                    chainXP = chainXP,
                    notableRewards = notableRewards,
                    shortLocation = ctx and ctx.shortLocation or nil,
                    pickupText = ctx and ctx.pickupText or nil,
                    turninText = ctx and ctx.turninText or nil,
                    objectiveText = ctx and ctx.objectiveText or nil,
                    rewardLabels = ctx and ctx.rewardLabels or nil,
                    externalLabel = ctx and ctx.externalLabel or nil,
                })
            end
        end
    end

    local STATUS_ORDER = {
        NEEDS_CHAIN = 1,
        READY       = 2,
        IN_LOG      = 3,
        DONE        = 4,
    }
    table.sort(entries, function(a, b)
        local sa = STATUS_ORDER[a.status] or 9
        local sb = STATUS_ORDER[b.status] or 9
        if sa ~= sb then return sa < sb end
        if (a.questLevel or 0) ~= (b.questLevel or 0) then
            return (a.questLevel or 0) < (b.questLevel or 0)
        end
        return a.questId < b.questId
    end)

    return {
        dungeon = d,
        entries = entries,
        readyCount = readyCount,
        doneCount = doneCount,
        needsChainCount = needsChainCount,
        queuedCount = queuedCount,
    }
end

function DungeonPrep:QueueAllMissingForDungeon(dungeonId)
    local summary = self:EvaluateDungeon(dungeonId)
    if not summary then return 0 end
    local char = addon.charDb and addon.charDb.char
    if not char then return 0 end
    char.queuedDungeonQuests = char.queuedDungeonQuests or {}

    local added = 0
    for _, e in ipairs(summary.entries) do
        if e.status == "NEEDS_CHAIN" and not char.queuedDungeonQuests[e.questId] then
            char.queuedDungeonQuests[e.questId] = true
            added = added + 1
        end
    end
    if added > 0 then
        addon:RequestGuideReload()
    end
    return added
end

function DungeonPrep:ClearQueueForDungeon(dungeonId)
    local summary = self:EvaluateDungeon(dungeonId)
    if not summary then return 0 end
    local char = addon.charDb and addon.charDb.char
    if not (char and char.queuedDungeonQuests) then return 0 end

    local removed = 0
    for _, e in ipairs(summary.entries) do
        if char.queuedDungeonQuests[e.questId] then
            char.queuedDungeonQuests[e.questId] = nil
            removed = removed + 1
        end
    end
    if removed > 0 then
        addon:RequestGuideReload()
    end
    return removed
end

function DungeonPrep:GetTotalQueuedCount()
    local char = addon.charDb and addon.charDb.char
    local q = char and char.queuedDungeonQuests
    if type(q) ~= "table" then return 0 end
    local count = 0
    for qid, enabled in pairs(q) do
        if enabled and not addon.Adapter:IsQuestTurnedIn(tonumber(qid)) then
            count = count + 1
        end
    end
    return count
end
