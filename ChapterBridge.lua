local addonName, addon = ...
addon = _G.GuideWeaver or _G.RXPBestQuest or addon

local pairs, ipairs, type, tonumber, tostring = pairs, ipairs, type, tonumber, tostring
local tinsert = table.insert
local fmt = string.format
local math_max, math_min = math.max, math.min

--------------------------------------------------------------------------------
-- ChapterBridge ("Move On Cleanly" / Outleveled Chapter Wrap-Up & Bridge)
-- Solves the classic leveling dilemma: you hit Level 28 after running a couple
-- dungeons with friends, your active guide is still "25-27", and you want to
-- advance to "28-30" WITHOUT clogging your Quest Log with dead-end quests or
-- missing prerequisites / Flight Paths that "28-30" expects you to have!
--
--   1. Detects when `playerLevel >= guideMaxLevel + outlevelBuffer` and walks
--      the `#next` chain up to 6 chapters ahead to find the ideal chapter for
--      your current level.
--   2. Audits your active Quest Log + skipped steps into 3 clear buckets:
--        • Safe to Abandon (dead-end quests not needed in target chapters)
--        • Finish Before Moving On (100%-complete turn-ins, `.fp` Flight Paths,
--          prerequisites required by Target Guide, and Rare/Class/Dungeon chains)
--        • Skipped Filler Steps count
--   3. Builds a compact non-destructive "Interim Bridge Guide" right inside RXP
--      (`.abandon` -> wrap-up steps -> `.next <TargetGuide>`) so you transition
--      into the next zone cleanly prepared!
--------------------------------------------------------------------------------
local ChapterBridge = {}
addon.ChapterBridge = ChapterBridge

ChapterBridge.pendingPrompt = nil

-- Extracts `(minLevel, maxLevel)` from RXP guide metadata or title strings like
-- `"25-27 Wetlands"`, `"09-13 Zephras Isle"`, `"02. 12-17 The Barrens"`
function ChapterBridge:ParseGuideLevelBracket(guide)
    if type(guide) ~= "table" then return nil, nil end

    local minL = tonumber(guide.minLevel)
    local maxL = tonumber(guide.maxLevel)
    if minL and maxL and minL > 0 and maxL >= minL then
        return minL, maxL
    end

    local candidates = { guide.displayname, guide.name }
    for _, raw in ipairs(candidates) do
        if type(raw) == "string" then
            local a, b = raw:match("(%d+)%s*%-%s*(%d+)")
            a, b = tonumber(a), tonumber(b)
            if a and b and a >= 1 and b >= a and b <= 80 then
                return a, b
            end
        end
    end

    return nil, nil
end

local function IsStoryLockedStartingGuide(guide, stepCoords)
    if not guide then return false end
    local name = tostring(guide.displayname or guide.name or ""):lower()
    if name:find("skyborne", 1, true) or name:find("zephras", 1, true) then
        return true
    end
    if stepCoords then
        for _, c in pairs(stepCoords) do
            if c and c.uiMapId == 2521 then
                return true
            end
            break
        end
    end
    return false
end

-- Walks `#next` up to `maxHops` chapters ahead and returns `{ { guide, minLevel, maxLevel, hop }, ... }`
function ChapterBridge:GetUpcomingChapterChain(guide, maxHops)
    local list = {}
    if not (guide and addon.ChainResolver) then return list end
    maxHops = maxHops or 6

    local seenKeys = {}
    if guide.key then seenKeys[guide.key] = true end

    local cursor = guide
    for hop = 1, maxHops do
        local nxt = addon.ChainResolver:FetchNextGuide(cursor)
        if not nxt then break end
        local k = nxt.key or ((nxt.group or "") .. "|" .. (nxt.name or ""))
        if seenKeys[k] then break end
        seenKeys[k] = true

        local minL, maxL = self:ParseGuideLevelBracket(nxt)
        tinsert(list, {
            hop = hop,
            guide = nxt,
            key = k,
            group = nxt.group or guide.group,
            name = nxt.name,
            displayName = nxt.displayname or nxt.name,
            minLevel = minL,
            maxLevel = maxL,
        })
        cursor = nxt
    end

    return list
end

-- Picks the best hop index for the player's current level (first upcoming chapter where `playerLevel <= maxLevel`)
function ChapterBridge:GetRecommendedHopIndex(guide)
    local chain = self:GetUpcomingChapterChain(guide, 6)
    if #chain == 0 then return nil, chain end

    local playerLevel = addon.Adapter:GetPlayerLevel()
    for idx, entry in ipairs(chain) do
        if entry.maxLevel and playerLevel <= entry.maxLevel then
            return idx, chain
        end
    end
    -- If player outleveled multiple chapters, recommend the furthest reachable chapter
    return #chain, chain
end

-- Collects all quest IDs required by `targetGuide` (+1 chapter after `targetGuide`),
-- including quests referenced without `.accept` AND all recursive prerequisites!
local function BuildFutureRequiredQuestSet(targetGuide, refPoint)
    local required = {} -- `[questId] = reasonString`
    local referenced = {}
    local issues = {}
    if not (targetGuide and addon.ChainResolver) then
        return required, referenced
    end

    local Adapter = addon.Adapter
    local targetName = tostring(targetGuide.displayname or targetGuide.name or "Next Guide")

    local guidesToCheck = { targetGuide }

    for gIdx, g in ipairs(guidesToCheck) do
        local sched = addon.ChainResolver:BuildGuideQuestSchedule(g, 1, true, gIdx)
        for qid, entry in pairs(sched) do
            referenced[qid] = true
            if not Adapter:IsQuestTurnedIn(qid) and not Adapter:GetQuestData(qid) then
                issues[#issues+1] = addon.Reliability:Issue({questId=qid,guideName=targetName}, "unknown_quest", "bridge_prerequisites", qid)
            elseif not Adapter:IsQuestTurnedIn(qid) and (Adapter:IsOnQuest(qid) or Adapter:IsQuestIntrinsicallyEligible(qid))
                and (not entry.isOptionalTurnin or entry.firstAccept or entry.firstComplete) then
                -- If `g` completes or turns in `qid` WITHOUT accepting it in `g` (and not purely optional), we MUST have `qid`!
                if not entry.firstAccept and (entry.firstComplete or (entry.firstTurnin and not entry.isOptionalTurnin)) then
                    required[qid] = fmt("Needed directly in %s", gIdx == 1 and targetName or (g.displayname or g.name))
                end

                -- Also mark all uncompleted prerequisites of `qid`!
                local prereqs, code, detail = addon.ChainResolver:ResolvePrereqList(qid, 9999, sched, refPoint,
                    (addon.db.profile.maxChainDepth or 5))
                if type(prereqs) == "table" then
                    local qData = Adapter:GetQuestData(qid)
                    local unlockLabel = (qData and qData.name) or ("#" .. tostring(qid))
                    for _, pid in ipairs(prereqs) do
                        if not Adapter:IsQuestTurnedIn(pid) then
                            required[pid] = required[pid] or fmt("Unlocks %s in %s", unlockLabel, targetName)
                        end
                    end
                else
                    issues[#issues+1] = addon.Reliability:Issue({questId=qid, guideName=targetName}, code, "bridge_prerequisites", nil, detail)
                end
            end
        end
    end

    return required, referenced, issues
end

-- Scans skipped chapters `[currentGuide[startStep..N], intermediate_1..H-1]` for `.fp` Flight Path steps
local function ExtractMissedFlightPathSteps(skippedSlices)
    local fpSteps = {}
    local seenText = {}

    for _, slice in ipairs(skippedSlices) do
        local g = slice.guide
        local fromIdx = slice.fromStep or 1
        if g and type(g.steps) == "table" then
            for i = fromIdx, #g.steps do
                local st = g.steps[i]
                if st and type(st.elements) == "table" and not st.rxpbq then
                    for _, el in ipairs(st.elements) do
                        if el.tag == "fp" then
                            local key = tostring(el.text or i)
                            local guide_key = addon.Reliability:GuideKey(g)
                            local step_key = tostring(st.stepId or addon.Reliability:Signature(st))
                            local char = addon.charDb and addon.charDb.char
                            local dismissed = char and char.dismissedGuideSteps and char.dismissedGuideSteps[guide_key]
                            if not seenText[key] and not (dismissed and dismissed[step_key]) then
                                seenText[key] = true
                                tinsert(fpSteps, {
                                    step = st,
                                    label = el.text or "Get Flight Path",
                                    guideName = g.displayname or g.name,
                                    guideKey = guide_key, stepKey = step_key,
                                })
                            end
                            break
                        end
                    end
                end
            end
        end
    end

    return fpSteps
end

-- Performs the complete 3-bucket Chapter Bridge audit for `guide` -> `chain[hopIndex]`
function ChapterBridge:EvaluateBridge(guide, startStep, stepCoords, hopIndex)
    if not guide or type(guide.steps) ~= "table" then return nil end

    local Adapter = addon.Adapter
    if addon.PayoffAnalyzer then
        addon.PayoffAnalyzer:EnsureReverseIndex()
    end

    local curMin, curMax = self:ParseGuideLevelBracket(guide)
    local playerLevel = Adapter:GetPlayerLevel()
    local profile = addon.db and addon.db.profile or addon.DEFAULTS.profile
    local buffer = tonumber(profile.outlevelBuffer) or 1
    local isLockedIsland = IsStoryLockedStartingGuide(guide, stepCoords)
    local isOutleveled = (not isLockedIsland) and (curMax ~= nil) and (playerLevel >= (curMax + buffer))

    local recHop, chain = self:GetRecommendedHopIndex(guide)
    if #chain == 0 then
        return {
            hasNextGuide = false,
            isOutleveled = false,
            currentMin = curMin,
            currentMax = curMax,
            playerLevel = playerLevel,
        }
    end

    hopIndex = math_max(1, math_min(tonumber(hopIndex) or recHop or 1, #chain))
    local targetInfo = chain[hopIndex]
    local targetGuide = targetInfo.guide

    startStep = math_max(1, math_min(startStep or 1, #guide.steps))
    local refPoint = Adapter:GetPlayerRoutePosition() or (stepCoords and stepCoords[startStep]) or nil

    -- Build skipped slices `[currentGuide[startStep..end], chain[1..hopIndex-1]]`
    local skippedSlices = {
        { guide = guide, fromStep = startStep },
    }
    local skippedStepCount = math_max(0, #guide.steps - startStep + 1)
    for h = 1, hopIndex - 1 do
        local ig = chain[h].guide
        if ig and ig.steps then
            tinsert(skippedSlices, { guide = ig, fromStep = 1 })
            skippedStepCount = skippedStepCount + #ig.steps
        end
    end

    local futureRequired, futureReferenced, blockedIssues = BuildFutureRequiredQuestSet(targetGuide, refPoint)

    -- 1. Audit every quest currently in the player's Quest Log!
    local activeQuestIds = Adapter:GetActiveQuestIds()
    local abandonList = {}
    local wrapUpQuests = {}
    local wrapUpSeen = {}

    for _, qid in ipairs(activeQuestIds) do
        if not Adapter:IsQuestTurnedIn(qid) and not addon:IsSuggestionDismissed(qid) then
            local q = Adapter:GetQuestData(qid)
            local qName = (q and q.name) or ("Quest #" .. tostring(qid))
            local isComplete = Adapter:IsQuestComplete(qid)
            local isClass = Adapter:IsPlayerClassQuest(qid)
            local isDung = q and q.isDungeon or false

            local trace = addon.PayoffAnalyzer and addon.PayoffAnalyzer:TraceFromQuest(qid) or nil
            local hasMajorPayoff = trace and (trace.hasDungeonFinale or trace.hasClassQuest or #trace.notableRewards > 0 or trace.followUpCount >= 2)

            if isComplete then
                local finLoc = Adapter:ResolveFinisherInfo(qid, refPoint)
                local dist = (finLoc and refPoint) and Adapter:TravelDistance(finLoc, refPoint) or 400
                if dist < 3000 or futureRequired[qid] or isClass or isDung then
                    wrapUpSeen[qid] = true
                    tinsert(wrapUpQuests, {
                        questId = qid,
                        name = qName,
                        kind = "READY_TURNIN",
                        required = futureRequired[qid] ~= nil,
                        includeTurnin = true,
                        xp = Adapter:GetQuestXP(qid) or 0,
                        reason = "100% complete in log: turn in before leaving",
                    })
                end
            elseif futureRequired[qid] then
                wrapUpSeen[qid] = true
                -- If targetGuide itself turns it in, we only need pickup/complete unless it's a pre-req that must be turned in!
                local targetSched = addon.ChainResolver:BuildGuideQuestSchedule(targetGuide, 1, true, 1)
                local targetTurnsIn = targetSched[qid] and targetSched[qid].firstTurnin ~= nil
                tinsert(wrapUpQuests, {
                    questId = qid,
                    name = qName,
                    kind = "NEXT_PREREQ",
                    includeTurnin = not targetTurnsIn,
                    xp = Adapter:GetQuestXP(qid) or 0,
                    reason = futureRequired[qid],
                })
            elseif isClass or isDung or hasMajorPayoff or futureReferenced[qid] then
                -- Keep in Quest Log (or finish if local & high-payoff): NEVER recommend abandoning!
                if isClass or hasMajorPayoff then
                    local finLoc = Adapter:ResolveFinisherInfo(qid, refPoint)
                    local dist = (finLoc and refPoint) and Adapter:TravelDistance(finLoc, refPoint) or 9999
                    if dist <= 2200 then
                        wrapUpSeen[qid] = true
                        tinsert(wrapUpQuests, {
                            questId = qid,
                            name = qName,
                            kind = "HIGH_PAYOFF",
                            includeTurnin = true,
                            xp = Adapter:GetQuestXP(qid) or 0,
                            reason = isClass and "Class Quest in progress" or "Unlocks major chain / reward",
                        })
                    end
                end
            elseif q then
                -- Dead-end outleveled filler sitting incomplete in Quest Log -> Safe to Abandon!
                tinsert(abandonList, {
                    questId = qid,
                    name = qName,
                    questLevel = q and q.questLevel or playerLevel,
                    reason = fmt("Not referenced by %s. Keep it unless you choose to abandon it.", targetInfo.displayName),
                })
            end
        end
    end

    -- 2. Add unstarted `futureRequired` prerequisites from skipped chapters so `<TargetGuide>` starts with 0 missing pre-reqs!
    local orderedReqIds = {}
    for qid in pairs(futureRequired) do
        if not wrapUpSeen[qid] and not Adapter:IsQuestTurnedIn(qid) and Adapter:IsQuestIntrinsicallyEligible(qid) then
            orderedReqIds[#orderedReqIds + 1] = qid
        end
    end
    table.sort(orderedReqIds)

    local targetSched = addon.ChainResolver:BuildGuideQuestSchedule(targetGuide, 1, true, 1)
    for _, qid in ipairs(orderedReqIds) do
        -- Ensure topological prereq order via `ResolvePrereqList`
        local preChain, resolveError = addon.ChainResolver:ResolvePrereqList(qid, 9999, {}, refPoint, addon.db.profile.maxChainDepth or 5)
        if not preChain then
            blockedIssues[#blockedIssues+1] = addon.Reliability:Issue({questId=qid}, resolveError, "bridge_prerequisites", qid)
            preChain = {}
        else
            tinsert(preChain, qid)
        end
        for _, cid in ipairs(preChain) do
            if not wrapUpSeen[cid] and not Adapter:IsQuestTurnedIn(cid) then
                local starter = Adapter:ResolveStarterInfo(cid, refPoint)
                local dist = (starter and refPoint) and Adapter:TravelDistance(starter, refPoint) or 900
                -- Only include reachable prerequisites (`< 4500 yd`, not on another continent)
                if dist < 4500 then
                    wrapUpSeen[cid] = true
                    local cq = Adapter:GetQuestData(cid)
                    local targetTurnsIn = (cid == qid) and targetSched[cid] and targetSched[cid].firstTurnin ~= nil
                    tinsert(wrapUpQuests, {
                        questId = cid,
                        name = (cq and cq.name) or ("#" .. tostring(cid)),
                        kind = "NEXT_PREREQ",
                        includeTurnin = not targetTurnsIn,
                        xp = Adapter:GetQuestXP(cid) or 0,
                        reason = futureRequired[qid] or ("Pre-req for " .. targetInfo.displayName),
                    })
                else
                    blockedIssues[#blockedIssues+1] = addon.Reliability:Issue({questId=qid}, "required_detour_far", "bridge_route", cid)
                end
            end
        end
    end

    -- 3. Scan skipped steps for missed `.fp` Flight Paths!
    local missedFPs = ExtractMissedFlightPathSteps(skippedSlices)

    local requiredQuests, optionalQuests, departureTurnins = {}, {}, {}
    local destination = addon.RoutePlanner:BuildStepCoordinateMap(targetGuide)[1]
    for _, wq in ipairs(wrapUpQuests) do
        if addon:IsSuggestionDismissed(wq.questId) then
            if wq.kind == "NEXT_PREREQ" or wq.required then
                blockedIssues[#blockedIssues+1] = addon.Reliability:Issue({questId=wq.questId}, "user_dismissed", "bridge_tasks", wq.questId)
            end
        elseif wq.kind == "NEXT_PREREQ" or wq.required then
            requiredQuests[#requiredQuests+1] = wq
            local tasks, code = addon.ChainResolver:BuildQuestStageTasks(wq.questId, refPoint, {}, 9999, wq.includeTurnin)
            if not tasks then
                blockedIssues[#blockedIssues+1] = addon.Reliability:Issue({questId=wq.questId}, code, "bridge_tasks", wq.questId)
            end
        elseif wq.kind == "READY_TURNIN" and profile.recoverCompletedTurnins ~= false
            and addon.RoutePlanner:TurninFitsDeparture(Adapter:ResolveFinisherInfo(wq.questId, refPoint), refPoint, destination) then
            departureTurnins[#departureTurnins+1] = wq
        else
            optionalQuests[#optionalQuests+1] = wq
        end
    end

    return {
        hasNextGuide = true,
        isOutleveled = isOutleveled,
        isLockedIsland = isLockedIsland,
        currentMin = curMin,
        currentMax = curMax,
        playerLevel = playerLevel,
        hopIndex = hopIndex,
        recommendedHop = recHop,
        chain = chain,
        targetInfo = targetInfo,
        abandonList = abandonList,
        wrapUpQuests = wrapUpQuests,
        requiredQuests = requiredQuests,
        optionalQuests = optionalQuests,
        departureTurnins = departureTurnins,
        blockedIssues = blockedIssues,
        canStart = #blockedIssues == 0,
        missedFPs = missedFPs,
        skippedStepCount = skippedStepCount,
    }
end

-- Checks if an outleveled guide toast should appear beside RXP
function ChapterBridge:CheckForOutlevelPrompt(guide, startStep, stepCoords)
    local profile = addon.db and addon.db.profile or addon.DEFAULTS.profile
    if profile.outlevelPopupMode == "off" then
        self.pendingPrompt = nil
        return nil
    end

    local char = addon.charDb and addon.charDb.char
    if not char or char.activeBridge or char.activeExcursion then
        self.pendingPrompt = nil
        return nil
    end

    local guideKey = guide and (guide.key or ((guide.group or "") .. "|" .. (guide.name or "")))
    if guideKey and char.dismissedBridges and char.dismissedBridges[guideKey] then
        self.pendingPrompt = nil
        return nil
    end

    local eval = self:EvaluateBridge(guide, startStep, stepCoords, nil)
    if eval and eval.hasNextGuide and eval.isOutleveled and eval.targetInfo then
        self.pendingPrompt = {
            guideKey = guideKey,
            currentName = guide.displayname or guide.name,
            currentMax = eval.currentMax,
            playerLevel = eval.playerLevel,
            targetDisplay = eval.targetInfo.displayName,
            hopIndex = eval.hopIndex,
            abandonCount = #eval.abandonList,
            wrapUpCount = #eval.wrapUpQuests + #eval.missedFPs,
        }
        return self.pendingPrompt
    end

    self.pendingPrompt = nil
    return nil
end

function ChapterBridge:DismissOutlevelPrompt(guideKey, name)
    local char = addon.charDb and addon.charDb.char
    if char and guideKey then
        char.dismissedBridges = char.dismissedBridges or {}
        char.dismissedBridges[guideKey] = name and tostring(name):sub(1,120) or true
    end
    self.pendingPrompt = nil
    if addon.RefreshUI then
        addon:SafeCall("RefreshUI", addon.RefreshUI, addon)
    end
end

-- 1-Click helper to abandon all `abandonList` filler quests immediately
function ChapterBridge:AbandonSafeQuests(guide)
    local rxp = addon.Adapter and addon.Adapter.rxp
    guide = guide or (rxp and rxp.currentGuide)
    if not guide then return 0 end

    local stepCoords = addon.RoutePlanner:BuildStepCoordinateMap(guide)
    local eval = self:EvaluateBridge(guide, 1, stepCoords, self.selectedHopIndex)
    if not eval then return 0 end

    local count = 0
    for _, item in ipairs(eval.abandonList) do
        if addon.Adapter:AbandonQuestById(item.questId) then
            count = count + 1
        end
    end
    if count > 0 then
        addon:RequestGuideReload()
    end
    return count
end

function ChapterBridge:GetActiveBridge()
    local char = addon.charDb and addon.charDb.char
    return char and char.activeBridge or nil
end

function ChapterBridge:OrderBridgeQuests(items, origin)
    local pending, result = {}, {}
    for _, item in ipairs(items) do pending[item.questId] = item end
    while next(pending) do
        local best, bestCost
        for id, item in pairs(pending) do
            local prerequisites = addon.ChainResolver:ResolvePrereqList(id, 9999, {}, origin, addon.db.profile.maxChainDepth or 5)
            local ready = prerequisites ~= nil
            for _, pid in ipairs(prerequisites or {}) do if pending[pid] then ready = false end end
            if ready then
                local loc = addon.Adapter:IsQuestComplete(id) and addon.Adapter:ResolveFinisherInfo(id, origin)
                    or addon.Adapter:ResolveStarterInfo(id, origin)
                local cost = loc and origin and addon.Adapter:TravelDistance(origin, loc) or 0
                if not best or cost < bestCost or (cost == bestCost and id < best.questId) then best, bestCost = item, cost end
            end
        end
        -- Evaluation reports unresolved dependencies; retain deterministic order
        -- here so the generation guard can surface rather than execute them.
        if not best then
            local id = next(pending)
            best = pending[id]
        end
        result[#result+1], pending[best.questId] = best, nil
        origin = addon.Adapter:ResolveFinisherInfo(best.questId, origin) or origin
    end
    return result
end

function ChapterBridge:StartBridge(hopIndex)
    local rxp = addon.Adapter and addon.Adapter.rxp
    local char = addon.charDb and addon.charDb.char
    if not (rxp and char and rxp.currentGuide and not rxp.currentGuide.empty) then
        return false
    end
    if char.activeExcursion or char.activeBridge then
        addon:Notify("Finish, cancel, or discard the saved detour before starting another Chapter Bridge.")
        return false
    end

    local guide = rxp.currentGuide
    local savedIdx, savedStepId = 1, nil
    if type(rxp.GetGuideProgress) == "function" then
        local ok, sIdx, sId = pcall(rxp.GetGuideProgress, guide)
        if ok then savedIdx, savedStepId = sIdx or 1, sId end
    end
    local startStep = math_max(1, math_min(tonumber(savedIdx) or 1, #(guide.steps or {})))
    local stepCoords = addon.RoutePlanner:BuildStepCoordinateMap(guide)
    local eval = self:EvaluateBridge(guide, startStep, stepCoords, hopIndex)
    if not (eval and eval.hasNextGuide and eval.targetInfo) then
        return false
    end

    local target = eval.targetInfo
    if eval.canStart == false then
        addon:Notify("Bridge not started: a prerequisite cannot be prepared safely. Review the Bridge tab or /gw diagnose.")
        self.lastIssues = eval.blockedIssues
        return false
    end
    local guideKey = guide.key or ((guide.group or "") .. "|" .. (guide.name or ""))
    self:DismissOutlevelPrompt(guideKey)

    -- If there are ZERO quests to abandon and ZERO wrap-up tasks/FPs, jump straight into the target guide!
    if #eval.requiredQuests == 0 and #eval.departureTurnins == 0 and (not addon.bridgeIncludeExtras or (#eval.optionalQuests == 0 and #eval.missedFPs == 0)) then
        char.activeBridge = nil
        return addon.Adapter:LoadTargetGuide(target.group, target.name)
    end

    local anchorStep = guide.steps and guide.steps[startStep]
    char.activeBridge = {
        anchor = addon.Reliability:CaptureAnchor(guide, startStep),
        sourceGuideKey = guideKey,
        anchorStepId = anchorStep and anchorStep.stepId or nil,
        anchorFallbackIdx = startStep,
        targetGroup = target.group,
        targetName = target.name,
        targetDisplay = target.displayName,
        hopIndex = eval.hopIndex,
        includeExtras = addon.bridgeIncludeExtras == true,
    }

    self.jumpToBridgeStart = true
    addon:RequestGuideReload()
    return true
end

function ChapterBridge:CancelBridge()
    local char = addon.charDb and addon.charDb.char
    if not (char and char.activeBridge) then return end
    local anchor = addon.Reliability:ActionAnchor(char.activeBridge)
    char.activeBridge = nil
    self.restoreBridgeAnchorId = nil
    self.jumpToBridgeStart = nil
    addon.Reliability:Restore(anchor)
end

-- Synthesizes the compact Interim Bridge step sequence (`[1..startStep-1]` + Bridge Steps -> `.next <Target>`)!
function ChapterBridge:BuildBridgeGuideSteps(processedGuide, startStep, stepCoords)
    local char = addon.charDb and addon.charDb.char
    local br = char and char.activeBridge
    if not br then return nil end
    if br.suspended then return nil end

    local guideKey = processedGuide.key or ((processedGuide.group or "") .. "|" .. (processedGuide.name or ""))
    if br.sourceGuideKey ~= guideKey then
        -- Player already transitioned into the next guide! Clear `activeBridge` cleanly.
        br.suspended = true
        return nil
    end

    local anchorSlot = addon.Reliability:ResolveAnchor(addon.Reliability:ActionAnchor(br), processedGuide)
    if not anchorSlot then
        br.suspended = true
        addon.Reliability.notice = "Chapter Bridge paused: its original step changed. Resume to review or Discard."
        return nil
    end
    startStep = anchorSlot
    local eval = self:EvaluateBridge(processedGuide, startStep, stepCoords, br.hopIndex)
    if not (eval and eval.hasNextGuide and eval.targetInfo) then
        char.activeBridge = nil
        return nil
    end
    if eval.canStart == false then
        local issue = eval.blockedIssues[1]
        return addon.Reliability:ActionFailure(issue.blockingQuestId or issue.targetQuestId or 0, issue.reasonCode, "bridge")
    end

    local rxp = addon.Adapter.rxp
    local bridgeSteps = {}
    local usedIds, actionTasks = {}, {}
    local ICON = "|TInterface/AddOns/GuideWeaver/Media/icon.png:13:13:0:0|t"

    -- Quest cleanup is a separate, explicit review action; never a bridge step.
    -- 2. Missed `.fp` Flight Path steps
    for fpIdx, fp in ipairs(br.includeExtras and eval.missedFPs or {}) do
        local fpCopy = {
            title = ICON .. " |cff66ddffBridge: Grab Flight Path|r",
            elements = {},
            stepId = 0x4D000100 + fpIdx,
            rxpbq = { questId = 0, stage = "fp" },
            rxpbqBridge = true,
        }
        for _, srcEl in ipairs(fp.step.elements or {}) do
            local ec = {}
            for k, v in pairs(srcEl) do ec[k] = v end
            ec.step = fpCopy
            tinsert(fpCopy.elements, ec)
        end
        if #fpCopy.elements > 0 then
            tinsert(bridgeSteps, fpCopy)
        end
    end

    -- 3. Must-finish turn-ins & next-guide prerequisites
    local cursorLoc = (stepCoords and stepCoords[startStep]) or nil
    local selected = {}
    for _, wq in ipairs(eval.requiredQuests or {}) do selected[#selected+1] = wq end
    for _, wq in ipairs(eval.departureTurnins or {}) do selected[#selected+1] = wq end
    if br.includeExtras then
        for _, wq in ipairs(eval.optionalQuests or {}) do selected[#selected+1] = wq end
    end
    selected = self:OrderBridgeQuests(selected, cursorLoc)
    for _, wq in ipairs(selected) do
        local tasks, taskError = addon.ChainResolver:BuildQuestStageTasks(wq.questId, cursorLoc, {}, 9999, wq.includeTurnin)
        if not tasks then return addon.Reliability:ActionFailure(wq.questId, taskError, "bridge") end
        if tasks and #tasks > 0 then
            local pseudoCand = {
                targetQuestId = wq.questId,
                targetQuestName = eval.targetInfo.displayName,
                isLookahead = true,
                isBridge = true,
                isCompletedTurnin = wq.kind == "READY_TURNIN",
            }
            for _, t in ipairs(tasks) do
                if t.loc then cursorLoc = t.loc end
                actionTasks[#actionTasks+1] = t
                local stList, code = addon.Reliability:BuildActionStage(t, pseudoCand, processedGuide, usedIds)
                if not stList then return addon.Reliability:ActionFailure(wq.questId, code, "bridge") end
                for _, st in ipairs(stList) do
                    st.title = ICON .. " |cff55ffaaBridge Wrap-Up|r"
                    st.rxpbqBridge = true
                    tinsert(bridgeSteps, st)
                end
            end
        end
    end

    -- 4. Final Auto-Advance Step into `<TargetGuide>`!
    local nextSpec = fmt("%s\\%s", eval.targetInfo.group or processedGuide.group or "", eval.targetInfo.name)
    if not addon.Reliability:CheckActionLog(actionTasks) then
        return addon.Reliability:ActionFailure(0, "quest_log_full", "bridge")
    end

    local finStep = {
        title = ICON .. " |cff33ff99>> Advance to Next Guide|r",
        elements = {},
        stepId = 0x4D000FFF,
        rxpbq = { questId = 0, stage = "bridge_next" },
        rxpbqBridge = true,
    }
    local finLines = {
        fmt(">>Wrap-up complete! Ready for |cffffd100%s|r.", eval.targetInfo.displayName),
        fmt(".next %s", nextSpec),
    }
    if not addon.StepSynthesizer:CompileLines(rxp, processedGuide, finLines, finStep) then
        return addon.Reliability:ActionFailure(0, "parser_failed", "bridge")
    end
    processedGuide.next = nextSpec
    if #finStep.elements == 0 then
        tinsert(finStep.elements, {
            text = fmt("Bridge complete: load %s", eval.targetInfo.displayName),
            textOnly = true,
            step = finStep,
        })
    end
    tinsert(bridgeSteps, finStep)

    -- Keep completed prefix `[1 .. startStep - 1]` and replace remaining filler with `bridgeSteps`!
    local newSteps = {}
    for i = 1, math_max(0, startStep - 1) do
        tinsert(newSteps, processedGuide.steps[i])
    end
    local firstBridgeIdx = #newSteps + 1
    for _, bs in ipairs(bridgeSteps) do
        tinsert(newSteps, bs)
    end

    br.stepCount = #bridgeSteps
    return newSteps, firstBridgeIdx
end
