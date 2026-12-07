local addonName, addon = ...
addon = _G.RXPBestQuest or addon

local pairs, ipairs, type, tonumber, tostring = pairs, ipairs, type, tonumber, tostring
local tinsert = table.insert
local fmt = string.format

--------------------------------------------------------------------------------
-- ExcursionManager
-- Powers "Drop Everything & Come Back Optimally" (`Go Now ↩`) for high-impact
-- Class Quests (e.g., Level 10 Druid Bear Form, Hunter Tame Beast, Warlock
-- Voidwalker, Warrior Defensive Stance, Shaman Totems) or any important chain:
--   1. Scans QuestieDB for newly unlocked Class Quest chains at your level,
--      deduplicating racial `exclusiveTo` variants by picking the starter
--      closest to your current guide position.
--   2. Chains all currently doable stages (`requiredLevel <= playerLevel`)
--      end-to-end (`Pt 1 -> Pt 2 -> Pt 3 -> Finale`) and appends an Optimal
--      Return `.goto` step back to your exact paused guide step (`anchorStepId`).
--   3. Lets players pick their style via an optional minimal popup or drawer:
--        • [Go Now ↩]   — Detour immediately & auto-return to exact guide step
--        • [Weave Later] — Finish current loop first; weave when passing hub
--        • [Dismiss]     — Keep stock guide untouched
--------------------------------------------------------------------------------
local ExcursionManager = {}
addon.ExcursionManager = ExcursionManager

ExcursionManager.classQuestIds = nil
ExcursionManager.pendingMilestone = nil -- `{ rootQuestId, finalQuestId, title, level, chainCount, totalXP }`

function ExcursionManager:ResetCache()
    self.classQuestIds = nil
end

function ExcursionManager:EnsureClassQuestList()
    if self.classQuestIds then
        return self.classQuestIds
    end

    local Adapter = addon.Adapter
    local qdb = Adapter and Adapter.QuestieDB
    if not qdb then return {} end

    local allIds = nil
    local libQDB = _G.LibQuestieDB
    if libQDB and libQDB.Quest and type(libQDB.Quest.GetAllIds) == "function" then
        local ok, ids = pcall(libQDB.Quest.GetAllIds)
        if ok and type(ids) == "table" then allIds = ids end
    elseif type(qdb.QuestPointers) == "table" then
        allIds = {}
        for qid in pairs(qdb.QuestPointers) do
            allIds[#allIds + 1] = qid
        end
    end

    local matches = {}
    if allIds then
        for i = 1, #allIds do
            local qid = allIds[i]
            if Adapter:IsPlayerClassQuest(qid) then
                matches[#matches + 1] = qid
            end
        end
    end

    self.classQuestIds = matches
    return matches
end

-- Checks if all immediate prerequisites of `questId` are already turned in
local function AreImmediatePrereqsSatisfied(questId)
    local Adapter = addon.Adapter
    local q = Adapter:GetQuestData(questId)
    if not q then return false end

    if type(q.preQuestSingle) == "table" and #q.preQuestSingle > 0 then
        local anyDone = false
        for _, pid in ipairs(q.preQuestSingle) do
            if Adapter:IsQuestTurnedIn(pid) then
                anyDone = true
                break
            end
        end
        if not anyDone then return false end
    end

    if type(q.preQuestGroup) == "table" and #q.preQuestGroup > 0 then
        for _, pid in ipairs(q.preQuestGroup) do
            if not Adapter:IsQuestTurnedIn(pid) then
                return false
            end
        end
    end

    return true
end

-- Traces forward through same-level follow-ups (`requiredLevel <= playerLevel`)
-- so multi-part Class Quests (`Taming the Beast I -> II -> III -> Training`) run end-to-end!
function ExcursionManager:TraceDoableForwardChain(startQuestId, refPoint)
    local Adapter = addon.Adapter
    if addon.PayoffAnalyzer then
        addon.PayoffAnalyzer:EnsureReverseIndex()
    end

    local playerLevel = Adapter:GetPlayerLevel()
    local chain = {}
    local visited = {}
    local currId = startQuestId
    local cursorLoc = refPoint

    -- 1. Include uncompleted prerequisites first (if user clicked `Go Now` on a mid/end-of-chain quest)
    if not Adapter:IsOnQuest(startQuestId) and addon.ChainResolver then
        local prereqs = addon.ChainResolver:ResolvePrereqList(startQuestId, 9999, {}, refPoint, 6)
        if type(prereqs) == "table" then
            for _, pid in ipairs(prereqs) do
                if not visited[pid] and not Adapter:IsQuestTurnedIn(pid) then
                    visited[pid] = true
                    tinsert(chain, pid)
                    local fin = Adapter:ResolveFinisherInfo(pid, cursorLoc)
                    if fin then cursorLoc = fin end
                end
            end
        end
    end

    -- 2. Walk forward from `startQuestId` across all unlocked follow-ups doable at `playerLevel`
    local hops = 0
    while currId and not visited[currId] and hops < 8 do
        visited[currId] = true
        hops = hops + 1

        local q = Adapter:GetQuestData(currId)
        if not q then break end

        if not Adapter:IsQuestTurnedIn(currId) then
            tinsert(chain, currId)
            local fin = Adapter:ResolveFinisherInfo(currId, cursorLoc)
            if fin then cursorLoc = fin end
        end

        -- Discover candidate next step(s) in chain
        local nextOptions = {}
        local function addOpt(id)
            if id and id > 0 and not visited[id] then
                for _, existing in ipairs(nextOptions) do
                    if existing == id then return end
                end
                nextOptions[#nextOptions + 1] = id
            end
        end

        if q.nextQuestInChain and q.nextQuestInChain > 0 then
            addOpt(q.nextQuestInChain)
        end
        local rev = addon.PayoffAnalyzer and addon.PayoffAnalyzer.unlocksByQuest and addon.PayoffAnalyzer.unlocksByQuest[currId]
        if type(rev) == "table" then
            for _, uid in ipairs(rev) do
                addOpt(uid)
            end
        end

        local bestNext = nil
        local bestDist = 1e12
        for _, nextId in ipairs(nextOptions) do
            local nq = Adapter:GetQuestData(nextId)
            if nq and (nq.requiredLevel or 1) <= playerLevel and Adapter:IsQuestIntrinsicallyEligible(nextId) then
                -- Ensure any OTHER AND-prereqs besides our chain are satisfied
                local groupBlocked = false
                if type(nq.preQuestGroup) == "table" then
                    for _, gpid in ipairs(nq.preQuestGroup) do
                        if not visited[gpid] and not Adapter:IsQuestTurnedIn(gpid) then
                            groupBlocked = true
                            break
                        end
                    end
                end
                if not groupBlocked then
                    local st = Adapter:ResolveStarterInfo(nextId, cursorLoc)
                    local d = (st and cursorLoc) and Adapter:TravelDistance(st, cursorLoc) or 1000
                    if d < bestDist then
                        bestDist = d
                        bestNext = nextId
                    end
                end
            end
        end

        currId = bestNext
    end

    return chain
end

-- Scans for available uncompleted Class Quest chains at the player's current level
-- (deduplicating racial `exclusiveTo` starters by closest distance to `refPoint`).
-- Even if the guide schedules `.accept` much later (4+ steps away), we STILL surface it
-- so players who hit Level 10 can jump straight to their Class Quest (`Go Now ↩`)!
function ExcursionManager:ScanAvailableClassChains(refPoint, currentSchedule, startStep)
    local Adapter = addon.Adapter
    local ids = self:EnsureClassQuestList()
    if #ids == 0 then return {} end
    startStep = startStep or 1

    local rawRoots = {}
    for _, qid in ipairs(ids) do
        if not Adapter:IsQuestTurnedIn(qid) then
            local onQuest = Adapter:IsOnQuest(qid)
            local eligible = onQuest or (Adapter:IsQuestIntrinsicallyEligible(qid) and AreImmediatePrereqsSatisfied(qid))
            if eligible then
                -- Only suppress if the active guide is ALREADY picking up / doing this quest within the next 3 steps!
                local sched = currentSchedule and currentSchedule[qid]
                local imminentInGuide = sched and (
                    (sched.firstAccept and sched.firstAccept <= (startStep + 3))
                    or (onQuest and sched.firstComplete and sched.firstComplete <= (startStep + 3))
                    or (onQuest and sched.firstTurnin and sched.firstTurnin <= (startStep + 3))
                )
                if not imminentInGuide then
                    local starter = Adapter:ResolveStarterInfo(qid, refPoint)
                    local finisher = Adapter:ResolveFinisherInfo(qid, refPoint)
                    if starter or finisher or onQuest then
                        local primaryLoc = starter or finisher
                        -- Guard: While on an isolated starting-island instance (e.g. Skyborne's Zephras Isle `uiMapId = 2521`),
                        -- mainland quests in another `instance` (like `Child of Nature` in Dalaran/Stormwind) cannot be
                        -- reached until you finish the island storyline and take the Zeppelin!
                        local unreachableFromIsland = (not onQuest)
                            and refPoint and primaryLoc
                            and refPoint.uiMapId == 2521
                            and refPoint.instance ~= nil and primaryLoc.instance ~= nil
                            and refPoint.instance ~= primaryLoc.instance

                        if not unreachableFromIsland then
                            local dist = (primaryLoc and refPoint) and Adapter:TravelDistance(primaryLoc, refPoint) or 500
                            local q = Adapter:GetQuestData(qid)
                            tinsert(rawRoots, {
                                questId = qid,
                                name = q.name,
                                requiredLevel = q.requiredLevel or 1,
                                questLevel = q.questLevel or 1,
                                exclusiveTo = q.exclusiveTo,
                                dist = dist,
                                isCrossContinent = (dist >= 20000),
                                inGuideStep = sched and (sched.firstAccept or sched.firstStep) or nil,
                                starter = primaryLoc,
                            })
                        end
                    end
                end
            end
        end
    end

    -- Sort closest first so racial `exclusiveTo` deduplication always keeps your home-zone trainer!
    table.sort(rawRoots, function(a, b)
        if a.dist ~= b.dist then return a.dist < b.dist end
        return a.questId < b.questId
    end)

    local results = {}
    local excluded = {}
    for _, r in ipairs(rawRoots) do
        if not excluded[r.questId] then
            if type(r.exclusiveTo) == "table" then
                for _, exId in ipairs(r.exclusiveTo) do
                    excluded[exId] = true
                end
            end
            local fullIds = self:TraceDoableForwardChain(r.questId, refPoint)
            if #fullIds > 0 then
                local totalXP = 0
                for _, cid in ipairs(fullIds) do
                    totalXP = totalXP + (Adapter:GetQuestXP(cid) or 0)
                end
                r.chainQuestIds = fullIds
                r.finalQuestId = fullIds[#fullIds]
                r.totalXP = totalXP
                tinsert(results, r)
                -- Mark downstream quests in `excluded` so only the root appears once
                for _, cid in ipairs(fullIds) do
                    excluded[cid] = true
                end
            end
        end
    end

    return results
end

-- Checks if a newly unlocked Class Quest milestone should trigger the optional mini-popup
function ExcursionManager:CheckForMilestonePrompt(guide, startStep, stepCoords, currentSchedule, leveledUpTo)
    local refPoint = (stepCoords and stepCoords[startStep]) or nil
    local classChains = self:ScanAvailableClassChains(refPoint, currentSchedule, startStep)
    self.availableClassChains = classChains

    local profile = addon.db and addon.db.profile or addon.DEFAULTS.profile
    if profile.milestonePopupMode == "off" then
        self.pendingMilestone = nil
        return nil
    end

    local char = addon.charDb and addon.charDb.char
    if not char or char.activeExcursion then
        self.pendingMilestone = nil
        return nil
    end

    local dismissed = char.dismissedMilestones or {}

    for _, cc in ipairs(classChains) do
        local qid = cc.questId
        local finId = cc.finalQuestId or qid
        local alreadyQueued = addon:IsDungeonQuestQueued(finId) or (addon:GetQuestOverride(finId) ~= nil)
        if not dismissed[qid] and not alreadyQueued then
            -- Show immediately on level-up unlock OR if player is within 4 levels of a major class milestone (e.g. Lvl 10-14, 20-24, 30-34)
            local playerLevel = leveledUpTo or addon.Adapter:GetPlayerLevel()
            local isFreshUnlock = (leveledUpTo and cc.requiredLevel == leveledUpTo)
                or (playerLevel >= cc.requiredLevel and (playerLevel - cc.requiredLevel) <= 4)

            -- Don't pop an urgent floating toast for a cross-continent class quest (still visible in the drawer!)
            if isFreshUnlock and not cc.isCrossContinent then
                local _, _, classLabel = addon.Adapter:GetPlayerClassInfo()
                self.pendingMilestone = {
                    rootQuestId = qid,
                    finalQuestId = finId,
                    name = cc.name,
                    classLabel = classLabel or "Class",
                    requiredLevel = cc.requiredLevel,
                    chainQuestIds = cc.chainQuestIds,
                    chainCount = #cc.chainQuestIds,
                    totalXP = cc.totalXP,
                    dist = cc.dist,
                    inGuideStep = cc.inGuideStep,
                }
                return self.pendingMilestone
            end
        end
    end

    self.pendingMilestone = nil
    return nil
end

function ExcursionManager:DismissMilestone(questId)
    local char = addon.charDb and addon.charDb.char
    if char and questId then
        char.dismissedMilestones = char.dismissedMilestones or {}
        char.dismissedMilestones[questId] = true
    end
    if self.pendingMilestone and self.pendingMilestone.rootQuestId == questId then
        self.pendingMilestone = nil
    end
    if addon.RefreshUI then
        addon:SafeCall("RefreshUI", addon.RefreshUI, addon)
    end
end

-- Option B ("Finish What I'm Doing First"): keeps later in-guide step if present, or queues into hub-weaving!
function ExcursionManager:DeferMilestoneToRoute(milestoneOrQuestId)
    local rootId = type(milestoneOrQuestId) == "table" and milestoneOrQuestId.rootQuestId or tonumber(milestoneOrQuestId)
    local finalId = type(milestoneOrQuestId) == "table" and milestoneOrQuestId.finalQuestId or nil
    local inGuideStep = type(milestoneOrQuestId) == "table" and milestoneOrQuestId.inGuideStep or nil
    if not rootId then return end

    self:DismissMilestone(rootId)
    if not inGuideStep then
        if not finalId then
            local chain = self:TraceDoableForwardChain(rootId, nil)
            finalId = (#chain > 0) and chain[#chain] or rootId
        end
        addon:SetDungeonQuestQueued(finalId, true)
    end
end

-- Option A ("Go Now & Return Optimally"): starts an immediate Excursion anchored to the current step!
function ExcursionManager:StartExcursion(rootQuestId)
    local rxp = addon.Adapter and addon.Adapter.rxp
    local char = addon.charDb and addon.charDb.char
    if not (rxp and char and rootQuestId) then return false end

    local guide = rxp.currentGuide
    if not guide or guide.empty or type(guide.steps) ~= "table" or #guide.steps == 0 then
        return false
    end

    -- Find first non-injected RXP step at or after current progress as our exact resume anchor!
    local savedIdx, savedStepId = 1, nil
    if type(rxp.GetGuideProgress) == "function" then
        local ok, sIdx, sId = pcall(rxp.GetGuideProgress, guide)
        if ok then savedIdx, savedStepId = sIdx or 1, sId end
    end

    local anchorIdx = math.max(1, math.min(tonumber(savedIdx) or 1, #guide.steps))
    if savedStepId then
        for i, st in ipairs(guide.steps) do
            if st.stepId == savedStepId then
                anchorIdx = i
                break
            end
        end
    end
    while anchorIdx < #guide.steps and guide.steps[anchorIdx] and guide.steps[anchorIdx].rxpbq do
        anchorIdx = anchorIdx + 1
    end

    local stepCoords = addon.RoutePlanner:BuildStepCoordinateMap(guide)
    local returnLoc = stepCoords[anchorIdx]
    local anchorStep = guide.steps[anchorIdx]
    local guideKey = guide.key or ((guide.group or "") .. "|" .. (guide.name or ""))

    char.activeExcursion = {
        rootQuestId = tonumber(rootQuestId),
        anchorGuideKey = guideKey,
        anchorStepId = anchorStep and anchorStep.stepId or nil,
        anchorFallbackIdx = anchorIdx,
        returnLoc = returnLoc,
    }

    self:DismissMilestone(rootQuestId)
    self.jumpToExcursionStart = true
    addon:RequestGuideReload()
    return true
end

function ExcursionManager:CancelExcursion()
    local char = addon.charDb and addon.charDb.char
    if not (char and char.activeExcursion) then return end
    local anchorStepId = char.activeExcursion.anchorStepId
    char.activeExcursion = nil
    self.restoreAnchorStepId = anchorStepId
    addon:RequestGuideReload()
end

function ExcursionManager:GetActiveExcursion()
    local char = addon.charDb and addon.charDb.char
    return char and char.activeExcursion or nil
end

-- Synthesizes all steps for an active Excursion + the Optimal Return Step back to `returnLoc`!
function ExcursionManager:BuildActiveExcursionSteps(processedGuide, startStep, stepCoords)
    local char = addon.charDb and addon.charDb.char
    local exc = char and char.activeExcursion
    if not exc or not exc.rootQuestId then
        return nil, nil
    end

    local guideKey = processedGuide.key or ((processedGuide.group or "") .. "|" .. (processedGuide.name or ""))
    if exc.anchorGuideKey and exc.anchorGuideKey ~= guideKey then
        return nil, nil
    end

    -- Resolve exact slot of `anchorStepId` in `processedGuide`
    local anchorSlot = nil
    if exc.anchorStepId then
        for idx, st in ipairs(processedGuide.steps) do
            if st.stepId == exc.anchorStepId then
                anchorSlot = idx
                break
            end
        end
    end
    anchorSlot = anchorSlot or math.max(1, math.min(exc.anchorFallbackIdx or startStep or 1, #processedGuide.steps))
    -- Never split a `#completewith next` step pair when splicing an Excursion!
    while anchorSlot > 1 and processedGuide.steps[anchorSlot - 1] and processedGuide.steps[anchorSlot - 1].completewith == "next" do
        anchorSlot = anchorSlot - 1
    end
    local returnLoc = exc.returnLoc or stepCoords[anchorSlot]

    local chainIds = self:TraceDoableForwardChain(exc.rootQuestId, returnLoc)
    if #chainIds == 0 then
        -- Entire excursion chain is finished! Auto-clear cleanly.
        char.activeExcursion = nil
        return nil, nil
    end

    local rootQ = addon.Adapter:GetQuestData(exc.rootQuestId)
    local excTitle = (rootQ and rootQ.name) or ("Quest #" .. tostring(exc.rootQuestId))
    local synthSteps = {}
    local cursorLoc = returnLoc
    local lastFinisherLoc = nil

    local pseudoCandidate = {
        targetQuestId = chainIds[#chainIds],
        targetQuestName = excTitle,
        isExcursion = true,
        isClassQuest = addon.Adapter:IsPlayerClassQuest(exc.rootQuestId),
    }

    for _, qid in ipairs(chainIds) do
        local tasks = addon.ChainResolver:BuildQuestStageTasks(qid, cursorLoc, {}, 9999, true)
        if tasks then
            for _, t in ipairs(tasks) do
                if t.loc then
                    cursorLoc = t.loc
                    lastFinisherLoc = t.loc
                end
                local stList = addon.StepSynthesizer:SynthesizeStepsForTask(t, pseudoCandidate, processedGuide)
                for _, st in ipairs(stList) do
                    st.rxpbqExcursion = true
                    tinsert(synthSteps, st)
                end
            end
        end
    end

    if #synthSteps == 0 then
        char.activeExcursion = nil
        return nil, nil
    end

    -- Append Optimal Return Step back to the exact paused guide coordinates!
    if returnLoc and returnLoc.uiMapId and returnLoc.x and returnLoc.y then
        local retDist = lastFinisherLoc and addon.Adapter:TravelDistance(lastFinisherLoc, returnLoc) or 999
        if retDist > 80 then
            local rxp = addon.Adapter.rxp
            local retStep = {
                title = "|TInterface/AddOns/GuideWeaver/Media/icon.png:13:13:0:0|t |cff33ff99↩ Return to Guide|r",
                elements = {},
                stepId = 0x4E000000 + (exc.rootQuestId * 4),
                rxpbq = { questId = exc.rootQuestId, targetQuestId = exc.rootQuestId, stage = "return" },
                rxpbqExcursion = true,
            }
            local gName = tostring(processedGuide.displayname or processedGuide.name or "Guide")
            local retLines = {
                fmt(".goto %s,%.2f,%.2f", tostring(returnLoc.uiMapId), returnLoc.x, returnLoc.y),
                fmt(">>Return to resume |cffffd100%s|r", gName),
            }
            if retDist >= 900 then
                tinsert(retLines, ">>|cff88ccffTip: Use Hearthstone or Flight Master if bound closer to your guide spot|r")
            end
            for _, line in ipairs(retLines) do
                pcall(rxp.ParseLine, line, retStep, rxp.functions)
            end
            if #retStep.elements > 0 then
                tinsert(synthSteps, retStep)
            end
        end
    end

    exc.chainIds = chainIds
    exc.stepCount = #synthSteps
    return anchorSlot, synthSteps
end
