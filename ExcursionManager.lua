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
--        • [Go Now ↩]  : Detour immediately & auto-return to exact guide step
--        • [Weave Later]: Finish current loop first; weave when passing hub
--        • [Dismiss]    : Keep stock guide untouched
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
        if not Adapter:IsQuestTurnedIn(qid) and not addon:IsSuggestionDismissed(qid) then
            local onQuest = Adapter:IsOnQuest(qid)
            local eligible = onQuest or (Adapter:IsQuestIntrinsicallyEligible(qid) and AreImmediatePrereqsSatisfied(qid))
            if eligible then
                local sched = currentSchedule and currentSchedule[qid]
                local imminentInGuide = sched and (
                    (sched.firstAccept and sched.firstAccept <= (startStep + 3))
                    or (onQuest and sched.firstComplete and sched.firstComplete <= (startStep + 3))
                    or (onQuest and sched.firstTurnin and sched.firstTurnin <= (startStep + 3))
                ) or false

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
                            isOnQuest = onQuest,
                            imminentInGuide = imminentInGuide,
                            inGuideStep = sched and (sched.firstAccept or sched.firstStep) or nil,
                            starter = primaryLoc,
                        })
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
            if #fullIds > 0 and not addon:IsSuggestionDismissed(r.questId, fullIds) then
                local totalXP = 0
                local anyOnQuest = r.isOnQuest or false
                for _, cid in ipairs(fullIds) do
                    totalXP = totalXP + (Adapter:GetQuestXP(cid) or 0)
                    if not anyOnQuest and Adapter:IsOnQuest(cid) then
                        anyOnQuest = true
                    end
                end
                r.chainQuestIds = fullIds
                r.finalQuestId = fullIds[#fullIds]
                r.totalXP = totalXP
                r.isOnQuest = anyOnQuest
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

function ExcursionManager:GetVisibleClassChains()
    local visible = {}
    for _, chain in ipairs(self.availableClassChains or {}) do
        if not addon:IsSuggestionDismissed(chain.questId, chain.chainQuestIds) then visible[#visible+1]=chain end
    end
    return visible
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
        local alreadyQueued = (addon.IsClassQuestQueued and addon:IsClassQuestQueued(finId))
            or addon:IsDungeonQuestQueued(finId)
            or (addon:GetQuestOverride(finId) ~= nil)
            or self:IsChainInActiveExcursion(qid)
        if not cc.imminentInGuide and not dismissed[qid] and not alreadyQueued then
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

function ExcursionManager:GetExcursionRootIds(exc)
    exc = exc or self:GetActiveExcursion()
    if not exc then return {} end
    local roots = {}
    local seen = {}
    if type(exc.rootQuestIds) == "table" then
        for _, id in ipairs(exc.rootQuestIds) do
            local nid = tonumber(id)
            if nid and nid > 0 and not seen[nid] then
                seen[nid] = true
                tinsert(roots, nid)
            end
        end
    end
    local legacyId = tonumber(exc.rootQuestId)
    if legacyId and legacyId > 0 and not seen[legacyId] then
        tinsert(roots, 1, legacyId)
    end
    return roots
end

function ExcursionManager:IsChainInActiveExcursion(questId)
    questId = tonumber(questId)
    if not questId then return false end
    local exc = self:GetActiveExcursion()
    if not exc then return false end
    for _, rid in ipairs(self:GetExcursionRootIds(exc)) do
        if rid == questId then return true end
    end
    for _, cid in ipairs(exc.chainIds or {}) do
        if cid == questId then return true end
    end
    return false
end

-- Option B ("Finish What I'm Doing First" / "Weave into Route"): queues full class chain into hub-weaving!
function ExcursionManager:DeferMilestoneToRoute(milestoneOrQuestId)
    local rootId = type(milestoneOrQuestId) == "table" and (milestoneOrQuestId.rootQuestId or milestoneOrQuestId.questId) or tonumber(milestoneOrQuestId)
    local finalId = type(milestoneOrQuestId) == "table" and milestoneOrQuestId.finalQuestId or nil
    local inGuideStep = type(milestoneOrQuestId) == "table" and milestoneOrQuestId.inGuideStep or nil
    if not rootId then return end

    self:DismissMilestone(rootId)
    if not finalId then
        local chain = self:TraceDoableForwardChain(rootId, nil)
        finalId = (#chain > 0) and chain[#chain] or rootId
    end
    if not inGuideStep then
        if addon.SetClassQuestQueued then
            addon:SetClassQuestQueued(finalId, true)
        else
            addon:SetDungeonQuestQueued(finalId, true)
        end
    end
end

function ExcursionManager:ToggleClassChainRouteWeave(chainOrQuestId)
    local rootId = type(chainOrQuestId) == "table" and (chainOrQuestId.rootQuestId or chainOrQuestId.questId) or tonumber(chainOrQuestId)
    local finalId = type(chainOrQuestId) == "table" and chainOrQuestId.finalQuestId or nil
    if not rootId then return false end
    if not finalId then
        local chain = self:TraceDoableForwardChain(rootId, nil)
        finalId = (#chain > 0) and chain[#chain] or rootId
    end
    self:DismissMilestone(rootId)
    local currentlyQueued = addon.IsClassQuestQueued and addon:IsClassQuestQueued(finalId) or false
    if addon.SetClassQuestQueued then
        addon:SetClassQuestQueued(finalId, not currentlyQueued)
    end
    return not currentlyQueued
end

-- Option A ("Go Now & Return Optimally"): starts an immediate Excursion anchored to the current step,
-- OR stacks another chain onto an already-running Excursion while preserving the original return anchor!
function ExcursionManager:StartExcursion(rootQuestId)
    local rxp = addon.Adapter and addon.Adapter.rxp
    local char = addon.charDb and addon.charDb.char
    rootQuestId = tonumber(rootQuestId)
    if not (rxp and char and rootQuestId) then return false end
    if addon:IsSuggestionDismissed(rootQuestId) then
        addon:Notify("This suggestion is dismissed. Restore it under Dismissed / Not added before starting its detour.")
        return false
    end
    if char.activeBridge or (char.activeExcursion and char.activeExcursion.suspended) then
        addon:Notify("Resume or cancel the saved detour before starting another excursion.")
        return false
    end

    local guide = rxp.currentGuide
    if not guide or guide.empty or type(guide.steps) ~= "table" or #guide.steps == 0 then
        return false
    end

    local guideKey = guide.key or ((guide.group or "") .. "|" .. (guide.name or ""))

    -- Clear any route-weave queue entry for this chain so it isn't double-planned
    local forwardIds = self:TraceDoableForwardChain(rootQuestId, nil)
    local finId = (#forwardIds > 0) and forwardIds[#forwardIds] or rootQuestId
    if char.queuedClassQuests then
        char.queuedClassQuests[rootQuestId] = nil
        char.queuedClassQuests[finId] = nil
    end

    local existing = char.activeExcursion
    if existing and (not existing.anchorGuideKey or existing.anchorGuideKey == guideKey) then
        local roots = self:GetExcursionRootIds(existing)
        local alreadyIn = false
        for _, rid in ipairs(roots) do
            if rid == rootQuestId then
                alreadyIn = true
                break
            end
        end
        if not alreadyIn then
            tinsert(roots, rootQuestId)
        end
        existing.rootQuestIds = roots
        existing.rootQuestId = roots[1]
        self:DismissMilestone(rootQuestId)
        addon:RequestGuideReload()
        return true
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

    char.activeExcursion = {
        anchor = addon.Reliability:CaptureAnchor(guide, anchorIdx),
        rootQuestId = rootQuestId,
        rootQuestIds = { rootQuestId },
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

function ExcursionManager:RemoveFromExcursion(rootQuestId)
    local char = addon.charDb and addon.charDb.char
    local exc = char and char.activeExcursion
    rootQuestId = tonumber(rootQuestId)
    if not (exc and rootQuestId) then return end

    local roots = self:GetExcursionRootIds(exc)
    local remaining = {}
    for _, rid in ipairs(roots) do
        if rid ~= rootQuestId then
            tinsert(remaining, rid)
        end
    end
    if #remaining == 0 then
        self:CancelExcursion()
        return
    end
    exc.rootQuestIds = remaining
    exc.rootQuestId = remaining[1]
    addon:RequestGuideReload()
end

function ExcursionManager:CancelExcursion()
    local char = addon.charDb and addon.charDb.char
    if not (char and char.activeExcursion) then return end
    local anchor = addon.Reliability:ActionAnchor(char.activeExcursion)
    char.activeExcursion = nil
    self.restoreAnchorStepId = nil
    self.jumpToExcursionStart = nil
    addon.Reliability:Restore(anchor)
end

function ExcursionManager:GetActiveExcursion()
    local char = addon.charDb and addon.charDb.char
    return char and char.activeExcursion or nil
end

-- Synthesizes all steps for an active Excursion (including stacked multi-chains!) + the Optimal Return Step back to `returnLoc`!
function ExcursionManager:BuildActiveExcursionSteps(processedGuide, startStep, stepCoords)
    local char = addon.charDb and addon.charDb.char
    local exc = char and char.activeExcursion
    local roots = self:GetExcursionRootIds(exc)
    if not exc or #roots == 0 then
        return nil, nil
    end
    if exc.suspended then return nil, nil end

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
    anchorSlot = addon.Reliability:ResolveAnchor(addon.Reliability:ActionAnchor(exc), processedGuide)
    if not anchorSlot then
        exc.suspended = true
        addon.Reliability.notice = "Excursion paused: its original step changed. Resume to review or Discard."
        return nil, nil
    end
    -- Never split a `#completewith next` step pair when splicing an Excursion!
    while anchorSlot > 1 and processedGuide.steps[anchorSlot - 1] and processedGuide.steps[anchorSlot - 1].completewith == "next" do
        anchorSlot = anchorSlot - 1
    end
    local returnLoc = exc.returnLoc or stepCoords[anchorSlot]

    local activeRoots = {}
    local allChainIds = {}
    local seenQuest = {}
    local synthSteps = {}
    local usedIds, actionTasks = {}, {}
    local cursorLoc = returnLoc
    local lastFinisherLoc = nil

    for _, rootId in ipairs(roots) do
        local subIds = self:TraceDoableForwardChain(rootId, cursorLoc)
        local rootStepsAdded = 0
        if #subIds > 0 then
            local rootQ = addon.Adapter:GetQuestData(rootId)
            local excTitle = (rootQ and rootQ.name) or ("Quest #" .. tostring(rootId))
            local pseudoCandidate = {
                targetQuestId = subIds[#subIds],
                targetQuestName = excTitle,
                isExcursion = true,
                isClassQuest = addon.Adapter:IsPlayerClassQuest(rootId),
            }

            for _, qid in ipairs(subIds) do
                if not seenQuest[qid] then
                    seenQuest[qid] = true
                    tinsert(allChainIds, qid)
                    local tasks, taskError = addon.ChainResolver:BuildQuestStageTasks(qid, cursorLoc, {}, 9999, true)
                    if not tasks then return addon.Reliability:ActionFailure(qid, taskError, "excursion") end
                    if tasks then
                        for _, t in ipairs(tasks) do
                            if t.loc then
                                cursorLoc = t.loc
                                lastFinisherLoc = t.loc
                            end
                            actionTasks[#actionTasks+1] = t
                            local stList, code = addon.Reliability:BuildActionStage(t, pseudoCandidate, processedGuide, usedIds)
                            if not stList then return addon.Reliability:ActionFailure(qid, code, "excursion") end
                            for _, st in ipairs(stList) do
                                st.rxpbqExcursion = true
                                st.rxpbqExcursionRoot = rootId
                                tinsert(synthSteps, st)
                                rootStepsAdded = rootStepsAdded + 1
                            end
                        end
                    end
                end
            end
        end
        if rootStepsAdded > 0 then
            tinsert(activeRoots, rootId)
        end
    end

    if not addon.Reliability:CheckActionLog(actionTasks) then
        return addon.Reliability:ActionFailure(roots[1], "quest_log_full", "excursion")
    end
    if #synthSteps == 0 or #activeRoots == 0 then
        -- Entire excursion (including all stacked chains) is finished! Auto-clear cleanly.
        char.activeExcursion = nil
        addon.Reliability.pendingRestore = addon.Reliability:ActionAnchor(exc)
        return nil, nil
    end

    exc.rootQuestIds = activeRoots
    exc.rootQuestId = activeRoots[1]

    -- Append Optimal Return Step back to the exact paused guide coordinates!
    if returnLoc and returnLoc.uiMapId and returnLoc.x and returnLoc.y then
        local retDist = lastFinisherLoc and addon.Adapter:TravelDistance(lastFinisherLoc, returnLoc) or 999
        if retDist > 80 then
            local rxp = addon.Adapter.rxp
            local primaryRoot = activeRoots[1]
            local retStep = {
                title = "|TInterface/AddOns/GuideWeaver/Media/icon.png:13:13:0:0|t |cff33ff99<< Return to Guide|r",
                elements = {},
                stepId = 0x4E000000 + (primaryRoot * 4),
                rxpbq = { questId = primaryRoot, targetQuestId = primaryRoot, stage = "return" },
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
            if not addon.StepSynthesizer:CompileLines(rxp, processedGuide, retLines, retStep) then
                return addon.Reliability:ActionFailure(primaryRoot, "parser_failed", "excursion")
            end
            if #retStep.elements > 0 then
                tinsert(synthSteps, retStep)
            end
        end
    end

    exc.chainIds = allChainIds
    exc.stepCount = #synthSteps
    return anchorSlot, synthSteps
end
