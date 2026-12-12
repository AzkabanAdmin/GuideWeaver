local addonName, addon = ...
addon = _G.RXPBestQuest or addon

local pairs, ipairs, type, tonumber, tostring = pairs, ipairs, type, tonumber, tostring
local tinsert = table.insert
local fmt = string.format
local math_max, math_floor = math.max, math.floor

--------------------------------------------------------------------------------
-- PayoffAnalyzer
-- Traces the FULL downstream quest chain (across all future zones/levels) and
-- item/dungeon/spell rewards unlocked by a candidate chain so:
--   1. Moderate detours leading to high-value finales (Rare/Epic gear, class
--      stat upgrades, bags, spells, Dungeon quests, long story chains) are
--      valued accurately rather than dismissed prematurely.
--   2. Truly far / cross-continent chains that still must be skipped trigger an
--      explicit `RECOMMENDED_SKIP` alert detailing what future chain & rewards
--      will be missed if skipped.
--------------------------------------------------------------------------------
local PayoffAnalyzer = {}
addon.PayoffAnalyzer = PayoffAnalyzer

PayoffAnalyzer.unlocksByQuest = {}      -- [prereqQuestId] = { followupQuestId, ... }
PayoffAnalyzer.rewardsByQuest = {}      -- [questId] = { itemId, ... }
PayoffAnalyzer.payoffCache = {}         -- [questId] = payoffTable
PayoffAnalyzer.indexReady = false
PayoffAnalyzer.indexStarted = false

local ITEM_CLASS_CONTAINER = 1
local ITEM_CLASS_WEAPON = 2
local ITEM_CLASS_ARMOR = 4

local function AddUnique(list, val)
    for i = 1, #list do
        if list[i] == val then return end
    end
    list[#list + 1] = val
end

function PayoffAnalyzer:ResetCache()
    self.payoffCache = {}
end

function PayoffAnalyzer:ResetIndex()
    if self.indexTicker then self.indexTicker:Cancel() end
    self.indexTicker = nil
    self.indexReady, self.indexStarted = false, false
    self.unlocksByQuest, self.rewardsByQuest, self.payoffCache = {}, {}, {}
end

-- Builds reverse prerequisite (`unlocksByQuest`) and quest item reward (`rewardsByQuest`)
-- lookup tables. Small databases index during full route loads; live databases
-- use bounded timer slices, checking elapsed work between entries.
function PayoffAnalyzer:EnsureReverseIndex()
    if self.indexReady or self.indexStarted then
        return self.indexReady
    end

    local qdb = addon.Adapter and addon.Adapter.QuestieDB
    local libQDB = _G.LibQuestieDB
    if not qdb then
        return false
    end

    local questIds = nil
    local itemIds = nil

    if libQDB and libQDB.Quest and type(libQDB.Quest.GetAllIds) == "function" then
        local ok, ids = pcall(libQDB.Quest.GetAllIds)
        if ok and type(ids) == "table" then questIds = ids end
    elseif type(qdb.QuestPointers) == "table" then
        questIds = {}
        for qid in pairs(qdb.QuestPointers) do
            questIds[#questIds + 1] = qid
        end
    end

    if libQDB and libQDB.Item and type(libQDB.Item.GetAllIds) == "function" then
        local ok, ids = pcall(libQDB.Item.GetAllIds)
        if ok and type(ids) == "table" then itemIds = ids end
    elseif type(qdb.ItemPointers) == "table" then
        itemIds = {}
        for iid in pairs(qdb.ItemPointers) do
            itemIds[#itemIds + 1] = iid
        end
    end

    if (not questIds or #questIds == 0) and (not itemIds or #itemIds == 0) then
        return false -- Modules can exist before Questie has populated its tables.
    end

    self.indexStarted = true
    local queryQuest = qdb.QueryQuestSingle
    local queryItem = qdb.QueryItemSingle

    local function indexQuestSlice(startIdx, stopIdx, deadline)
        if not questIds or type(queryQuest) ~= "function" then return end
        for i = startIdx, math.min(stopIdx, #questIds) do
            local qid = questIds[i]
            local ok1, pSingle = pcall(queryQuest, qid, "preQuestSingle")
            if ok1 and type(pSingle) == "table" then
                for _, preId in ipairs(pSingle) do
                    local list = self.unlocksByQuest[preId]
                    if not list then
                        list = {}
                        self.unlocksByQuest[preId] = list
                    end
                    AddUnique(list, qid)
                end
            end
            local ok2, pGroup = pcall(queryQuest, qid, "preQuestGroup")
            if ok2 and type(pGroup) == "table" then
                for _, preId in ipairs(pGroup) do
                    local list = self.unlocksByQuest[preId]
                    if not list then
                        list = {}
                        self.unlocksByQuest[preId] = list
                    end
                    AddUnique(list, qid)
                end
            end
            if deadline and _G.debugprofilestop() >= deadline then return i+1 end
        end
        return stopIdx+1
    end

    local function indexItemSlice(startIdx, stopIdx, deadline)
        if not itemIds or type(queryItem) ~= "function" then return end
        for i = startIdx, math.min(stopIdx, #itemIds) do
            local itemId = itemIds[i]
            local ok, qRewards = pcall(queryItem, itemId, "questRewards")
            if ok and type(qRewards) == "table" then
                for _, qid in ipairs(qRewards) do
                    local list = self.rewardsByQuest[qid]
                    if not list then
                        list = {}
                        self.rewardsByQuest[qid] = list
                    end
                    AddUnique(list, itemId)
                end
            end
            if deadline and _G.debugprofilestop() >= deadline then return i+1 end
        end
        return stopIdx+1
    end

    local totalWork = (questIds and #questIds or 0) + (itemIds and #itemIds or 0)
    -- Small DBs or offline tests: index immediately in one pass
    if totalWork <= 2500 or not (_G.C_Timer and _G.C_Timer.NewTicker) then
        if questIds then indexQuestSlice(1, #questIds) end
        if itemIds then indexItemSlice(1, #itemIds) end
        self.indexReady = true
        self:ResetCache()
        return true
    end

    -- Bound both entry count and elapsed work. Database query costs vary by
    -- client; a fixed 2000-entry batch is not a frame-time guarantee.
    local qCursor = 1
    local iCursor = 1
    local qLen = questIds and #questIds or 0
    local iLen = itemIds and #itemIds or 0
    local BATCH = 100

    self.indexTicker = _G.C_Timer.NewTicker(0.03, function(ticker)
        if _G.InCombatLockdown and _G.InCombatLockdown() then return end
        local flying = _G.UnitOnTaxi and _G.UnitOnTaxi("player")
        if addon.indexWorkUntil and _G.GetTime and _G.GetTime() > addon.indexWorkUntil and not flying then return end
        local deadline = _G.debugprofilestop and (_G.debugprofilestop() + 1.5)
        if qCursor <= qLen then
            qCursor = indexQuestSlice(qCursor, math.min(qLen, qCursor + BATCH - 1), deadline) or (qLen+1)
        elseif iCursor <= iLen then
            iCursor = indexItemSlice(iCursor, math.min(iLen, iCursor + BATCH - 1), deadline) or (iLen+1)
        else
            ticker:Cancel()
            self.indexReady = true
            self:ResetCache()
            addon:Debug("PayoffAnalyzer reverse index ready (%d quests, %d items).", qLen, iLen)
            -- Mark the cached plan pending; discovery waits for a major event.
            addon:RequestAutomaticScan("Quest index ready")
        end
    end)

    return false
end

-- Checks if `questId` can ever be done by the player's faction/race/class
-- (intentionally ignoring `requiredLevel > playerLevel` because end-of-chain
-- quests are often several levels higher than the chain starter!).
local function IsFutureChainQuestCompatible(questId)
    local Adapter = addon.Adapter
    local q = Adapter:GetQuestData(questId)
    if not q then return false end
    if Adapter:IsQuestTurnedIn(questId) then return false end
    if q.isRaid then return false end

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

-- Estimates full XP of a future quest (using ignorePlayerLevel=true when above player level so high-level finales aren't 0)
local function EstimateChainStepXP(questId)
    local Adapter = addon.Adapter
    if Adapter.QuestXP and type(Adapter.QuestXP.GetQuestLogRewardXP) == "function" then
        local ok, xp = pcall(Adapter.QuestXP.GetQuestLogRewardXP, Adapter.QuestXP, questId, false)
        if ok and type(xp) == "number" and xp > 0 then
            return xp
        end
    end
    local q = Adapter:GetQuestData(questId)
    if not q or not q.questLevel or q.questLevel <= 0 then return 0 end
    local playerLevel = Adapter:GetPlayerLevel()
    if q.questLevel < playerLevel - 7 then
        return 0 -- Gray quest
    end
    return math_floor(q.questLevel * 55 + 100)
end

-- Evaluates an item reward for rarity, bag/spell utility, or RXP ItemUpgrades stat gain
function PayoffAnalyzer:InspectRewardItem(itemId, questLevel)
    local Adapter = addon.Adapter
    local qdb = Adapter.QuestieDB
    local queryItem = qdb and qdb.QueryItemSingle

    local name, itemLink, quality, itemLevel, itemClassId, teachesSpell
    if _G.C_Item and _G.C_Item.GetItemInfo then
        name, itemLink, quality, itemLevel, _, _, _, _, _, _, _, itemClassId = _G.C_Item.GetItemInfo(itemId)
    elseif _G.GetItemInfo then
        name, itemLink, quality, itemLevel, _, _, _, _, _, _, _, itemClassId = _G.GetItemInfo(itemId)
    end

    if not quality and _G.C_Item and _G.C_Item.GetItemQualityByID then
        local ok, q = pcall(_G.C_Item.GetItemQualityByID, itemId)
        if ok then quality = q end
    end

    if type(queryItem) == "function" then
        if not name then
            local ok, v = pcall(queryItem, itemId, "name")
            if ok then name = v end
        end
        if not itemLevel then
            local ok, v = pcall(queryItem, itemId, "itemLevel")
            if ok then itemLevel = tonumber(v) end
        end
        if not itemClassId then
            local ok, v = pcall(queryItem, itemId, "class")
            if ok then itemClassId = tonumber(v) end
        end
        local okSpell, sp = pcall(queryItem, itemId, "teachesSpell")
        if okSpell and sp and tonumber(sp) and tonumber(sp) > 0 then
            teachesSpell = tonumber(sp)
        end
    end

    -- Request client item cache warm-up if uncached
    if not itemLink and _G.C_Item and _G.C_Item.RequestLoadItemDataByID then
        pcall(_G.C_Item.RequestLoadItemDataByID, itemId)
    end

    -- Check RXP's built-in ItemUpgrades module if itemLink is available
    local upgradeRatio = nil
    local rxp = Adapter.rxp
    if itemLink and rxp and rxp.itemUpgrades and type(rxp.itemUpgrades.CompareItemWeight) == "function" then
        local ok, comparisons = pcall(rxp.itemUpgrades.CompareItemWeight, rxp.itemUpgrades, itemLink)
        if ok and type(comparisons) == "table" then
            for _, comp in ipairs(comparisons) do
                if comp.Ratio and comp.Ratio > (upgradeRatio or 1.0) then
                    upgradeRatio = comp.Ratio
                elseif comp.ItemLink == _G.EMPTY and comp.WeightIncrease and comp.WeightIncrease > 0 then
                    upgradeRatio = math_max(upgradeRatio or 1.15, 1.15)
                end
            end
        end
    end

    name = name or ("Item #" .. tostring(itemId))
    local isNotable = false
    local tag = nil
    local bonusWeight = 0

    if quality and quality >= 4 then
        isNotable = true
        tag = fmt("|cffa335eeEpic: [%s]|r", name)
        bonusWeight = 2.0
    elseif quality and quality == 3 then
        isNotable = true
        tag = fmt("|cff0070ddRare: [%s]|r", name)
        bonusWeight = 1.35
    elseif upgradeRatio and upgradeRatio >= 1.08 then
        isNotable = true
        local pct = math_floor((upgradeRatio - 1.0) * 100 + 0.5)
        tag = fmt("|cff33ff99+%d%% Upgrade: [%s]|r", pct, name)
        bonusWeight = math.min(1.5, 0.5 + (upgradeRatio - 1.0) * 2.5)
    elseif teachesSpell then
        isNotable = true
        tag = fmt("|cff66ccffRecipe/Spell: [%s]|r", name)
        bonusWeight = 0.9
    elseif itemClassId == ITEM_CLASS_CONTAINER then
        isNotable = true
        tag = fmt("|cffffd100Bag: [%s]|r", name)
        bonusWeight = 0.8
    elseif (itemClassId == ITEM_CLASS_WEAPON or itemClassId == ITEM_CLASS_ARMOR)
        and not quality
        and itemLevel and questLevel and questLevel >= 15
        and itemLevel >= (questLevel + 5)
    then
        -- High iLvl relative to quest level (uncached blue/strong quest gear heuristic)
        isNotable = true
        tag = fmt("|cff66bbffHigh-iLvl Gear: [%s]|r", name)
        bonusWeight = 0.85
    end

    if not isNotable then return nil end
    return {
        itemId = itemId,
        name = name,
        quality = quality,
        upgradeRatio = upgradeRatio,
        tag = tag,
        bonusWeight = bonusWeight,
    }
end

-- Traces all downstream follow-ups starting from `rootQuestId`
function PayoffAnalyzer:TraceFromQuest(rootQuestId)
    if self.payoffCache[rootQuestId] then
        return self.payoffCache[rootQuestId]
    end

    self:EnsureReverseIndex()

    local Adapter = addon.Adapter
    local visited = {}
    local queue = { { id = rootQuestId, depth = 0 } }
    visited[rootQuestId] = true

    local followUpIds = {}
    local followUpNames = {}
    local futureXP = 0
    local hasDungeonFinale = false
    local dungeonQuestName = nil
    local hasClassQuest = false
    local classQuestName = nil
    local notableRewards = {}
    local seenItems = {}
    local maxBonusWeight = 0

    local head = 1
    while head <= #queue and #queue <= 25 do
        local curr = queue[head]
        head = head + 1
        local qid = curr.id
        local q = Adapter:GetQuestData(qid)

        if q then
            if qid ~= rootQuestId then
                tinsert(followUpIds, qid)
                tinsert(followUpNames, q.name)
                futureXP = futureXP + EstimateChainStepXP(qid)
            end

            if q.isDungeon then
                hasDungeonFinale = true
                dungeonQuestName = dungeonQuestName or q.name
            end

            if Adapter:IsPlayerClassQuest(qid) then
                hasClassQuest = true
                classQuestName = classQuestName or q.name
            end

            -- Inspect item rewards for `qid`
            local rewardItems = self.rewardsByQuest[qid]
            if type(rewardItems) == "table" then
                for _, itemId in ipairs(rewardItems) do
                    if not seenItems[itemId] then
                        seenItems[itemId] = true
                        local rInfo = self:InspectRewardItem(itemId, q.questLevel)
                        if rInfo then
                            rInfo.fromQuestId = qid
                            rInfo.fromQuestName = q.name
                            tinsert(notableRewards, rInfo)
                            if rInfo.bonusWeight > maxBonusWeight then
                                maxBonusWeight = rInfo.bonusWeight
                            end
                        end
                    end
                end
            end

            -- Enqueue forward chain links up to 10 hops
            if curr.depth < 10 then
                local nextCandidates = {}
                if q.nextQuestInChain and q.nextQuestInChain > 0 then
                    AddUnique(nextCandidates, q.nextQuestInChain)
                end
                if type(q.childQuests) == "table" then
                    for _, cid in ipairs(q.childQuests) do
                        AddUnique(nextCandidates, cid)
                    end
                end
                local revUnlocks = self.unlocksByQuest[qid]
                if type(revUnlocks) == "table" then
                    for _, uid in ipairs(revUnlocks) do
                        AddUnique(nextCandidates, uid)
                    end
                end

                for _, nextId in ipairs(nextCandidates) do
                    if not visited[nextId] and IsFutureChainQuestCompatible(nextId) then
                        visited[nextId] = true
                        tinsert(queue, { id = nextId, depth = curr.depth + 1 })
                    end
                end
            end
        end
    end

    local result = {
        rootQuestId = rootQuestId,
        followUpIds = followUpIds,
        followUpNames = followUpNames,
        followUpCount = #followUpIds,
        futureXP = futureXP,
        hasDungeonFinale = hasDungeonFinale,
        dungeonQuestName = dungeonQuestName,
        hasClassQuest = hasClassQuest,
        classQuestName = classQuestName,
        notableRewards = notableRewards,
        rewardBonusEquiv = maxBonusWeight,
    }

    self.payoffCache[rootQuestId] = result
    return result
end

-- Computes combined payoff summary across a candidate chain + its target quest
function PayoffAnalyzer:EvaluateCandidatePayoff(candidate)
    local Adapter = addon.Adapter
    local trace = self:TraceFromQuest(candidate.targetQuestId)

    -- Also check rewards on the prerequisite quests themselves!
    local allRewards = {}
    local seenItem = {}
    local maxRewardWeight = trace.rewardBonusEquiv or 0

    for _, qid in ipairs(candidate.chainQuestIds or {}) do
        if qid ~= candidate.targetQuestId then
            local q = Adapter:GetQuestData(qid)
            local items = self.rewardsByQuest[qid]
            if q and type(items) == "table" then
                for _, itemId in ipairs(items) do
                    if not seenItem[itemId] then
                        seenItem[itemId] = true
                        local rInfo = self:InspectRewardItem(itemId, q.questLevel)
                        if rInfo then
                            rInfo.fromQuestId = qid
                            rInfo.fromQuestName = q.name
                            tinsert(allRewards, rInfo)
                            if rInfo.bonusWeight > maxRewardWeight then
                                maxRewardWeight = rInfo.bonusWeight
                            end
                        end
                    end
                end
            end
        end
    end

    for _, rInfo in ipairs(trace.notableRewards) do
        if not seenItem[rInfo.itemId] then
            seenItem[rInfo.itemId] = true
            tinsert(allRewards, rInfo)
        end
    end

    -- Calculate full-chain XP (prereqs + target + all downstream follow-ups not already counted in rewardQuestIds)
    local countedSet = {}
    local baseXP = 0
    for _, qid in ipairs(candidate.rewardQuestIds or {}) do
        countedSet[qid] = true
        baseXP = baseXP + (Adapter:GetQuestXP(qid) or 0)
    end

    local extraFutureXP = 0
    for _, fId in ipairs(trace.followUpIds) do
        if not countedSet[fId] then
            extraFutureXP = extraFutureXP + EstimateChainStepXP(fId)
        end
    end

    local fullChainXP = baseXP + extraFutureXP
    local hasDungeon = candidate.isDungeon or trace.hasDungeonFinale
    local hasClassQuest = candidate.isClassQuest or trace.hasClassQuest or Adapter:IsPlayerClassQuest(candidate.targetQuestId)
    if not hasClassQuest then
        for _, qid in ipairs(candidate.chainQuestIds or {}) do
            if Adapter:IsPlayerClassQuest(qid) then
                hasClassQuest = true
                break
            end
        end
    end
    local playerLevel = Adapter:GetPlayerLevel()
    local refQuestXP = math_max(100, playerLevel * 55 + 100)

    -- Determine whether skipping this chain forfeits something genuinely important!
    local highlights = {}
    local isImportant = false

    if hasClassQuest then
        isImportant = true
        local _, _, classLabel = Adapter:GetPlayerClassInfo()
        tinsert(highlights, fmt("|cff66ddff%s Class Quest|r", tostring(classLabel or "Class")))
    end

    if trace.followUpCount >= 1 then
        if trace.followUpCount >= 2 then
            isImportant = true
        end
        local preview = trace.followUpNames[1]
        if trace.followUpCount > 1 then
            preview = fmt("%s -> ... -> %s", trace.followUpNames[1], trace.followUpNames[#trace.followUpNames])
        end
        tinsert(highlights, fmt("%d follow-up quest%s ahead (%s)",
            trace.followUpCount, trace.followUpCount == 1 and "" or "s", preview))
    end

    if hasDungeon then
        isImportant = true
        tinsert(highlights, trace.dungeonQuestName and fmt("Dungeon Quest (%s)", trace.dungeonQuestName) or "Dungeon Quest")
    end

    if #allRewards > 0 then
        isImportant = true
        local rewardTags = {}
        for i = 1, math.min(2, #allRewards) do
            rewardTags[#rewardTags + 1] = allRewards[i].tag
        end
        tinsert(highlights, table.concat(rewardTags, ", "))
    end

    if fullChainXP >= (refQuestXP * 2.5) then
        isImportant = true
    end

    local payoff = {
        followUpCount = trace.followUpCount,
        followUpNames = trace.followUpNames,
        extraFutureXP = extraFutureXP,
        fullChainXP = fullChainXP,
        hasDungeonFinale = hasDungeon,
        hasClassQuest = hasClassQuest,
        notableRewards = allRewards,
        rewardBonusEquiv = maxRewardWeight,
        isImportant = (not candidate.isBreadcrumb) and isImportant or false,
        highlights = highlights,
        summaryText = #highlights > 0 and table.concat(highlights, " • ") or nil,
    }

    candidate.payoff = payoff
    if hasDungeon then
        candidate.isDungeon = true
    end
    if hasClassQuest then
        candidate.isClassQuest = true
    end

    return payoff
end
