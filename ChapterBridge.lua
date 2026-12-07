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
    if not (targetGuide and addon.ChainResolver) then
        return required, referenced
    end

    local Adapter = addon.Adapter
    local targetName = tostring(targetGuide.displayname or targetGuide.name or "Next Guide")

    local guidesToCheck = { targetGuide }
    local afterTarget = addon.ChainResolver:FetchNextGuide(targetGuide)
    if afterTarget then
        tinsert(guidesToCheck, afterTarget)
    end

    for gIdx, g in ipairs(guidesToCheck) do
        local sched = addon.ChainResolver:BuildGuideQuestSchedule(g, 1, true, gIdx)
        for qid, entry in pairs(sched) do
            referenced[qid] = true
            if not Adapter:IsQuestTurnedIn(qid) then
                -- If `g` completes or turns in `qid` WITHOUT accepting it in `g` (and not purely optional), we MUST have `qid`!
                if not entry.firstAccept and (entry.firstComplete or (entry.firstTurnin and not entry.isOptionalTurnin)) then
                    required[qid] = fmt("Needed directly in %s", gIdx == 1 and targetName or (g.displayname or g.name))
                end

                -- Also mark all uncompleted prerequisites of `qid`!
                local prereqs = addon.ChainResolver:ResolvePrereqList(qid, 9999, sched, refPoint, 5)
                if type(prereqs) == "table" then
                    local qData = Adapter:GetQuestData(qid)
                    local unlockLabel = (qData and qData.name) or ("#" .. tostring(qid))
                    for _, pid in ipairs(prereqs) do
                        if not Adapter:IsQuestTurnedIn(pid) then
                            required[pid] = required[pid] or fmt("Unlocks %s in %s", unlockLabel, targetName)
                        end
                    end
                end
            end
        end
    end

    return required, referenced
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
                            if not seenText[key] then
                                seenText[key] = true
                                tinsert(fpSteps, {
                                    step = st,
                                    label = el.text or "Get Flight Path",
                                    guideName = g.displayname or g.name,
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
    local refPoint = (stepCoords and stepCoords[startStep]) or nil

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

    local futureRequired, futureReferenced = BuildFutureRequiredQuestSet(targetGuide, refPoint)

    -- 1. Audit every quest currently in the player's Quest Log!
    local activeQuestIds = Adapter:GetActiveQuestIds()
    local abandonList = {}
    local wrapUpQuests = {}
    local wrapUpSeen = {}

    for _, qid in ipairs(activeQuestIds) do
        if not Adapter:IsQuestTurnedIn(qid) then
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
                        includeTurnin = true,
                        xp = Adapter:GetQuestXP(qid) or 0,
                        reason = "100% complete in log — turn in before leaving",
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
                -- Keep in Quest Log (or finish if local & high-payoff) — NEVER recommend abandoning!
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
            else
                -- Dead-end outleveled filler sitting incomplete in Quest Log -> Safe to Abandon!
                tinsert(abandonList, {
                    questId = qid,
                    name = qName,
                    questLevel = q and q.questLevel or playerLevel,
                    reason = fmt("Lv%d standalone filler — not needed in %s", q and q.questLevel or playerLevel, targetInfo.displayName),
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
        local preChain = addon.ChainResolver:ResolvePrereqList(qid, 9999, {}, refPoint, 5) or {}
        tinsert(preChain, qid)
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
                end
            end
        end
    end

    -- 3. Scan skipped steps for missed `.fp` Flight Paths!
    local missedFPs = ExtractMissedFlightPathSteps(skippedSlices)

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

function ChapterBridge:DismissOutlevelPrompt(guideKey)
    local char = addon.charDb and addon.charDb.char
    if char and guideKey then
        char.dismissedBridges = char.dismissedBridges or {}
        char.dismissedBridges[guideKey] = true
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

function ChapterBridge:StartBridge(hopIndex)
    local rxp = addon.Adapter and addon.Adapter.rxp
    local char = addon.charDb and addon.charDb.char
    if not (rxp and char and rxp.currentGuide and not rxp.currentGuide.empty) then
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
    local guideKey = guide.key or ((guide.group or "") .. "|" .. (guide.name or ""))
    self:DismissOutlevelPrompt(guideKey)

    -- If there are ZERO quests to abandon and ZERO wrap-up tasks/FPs, jump straight into the target guide!
    if #eval.abandonList == 0 and #eval.wrapUpQuests == 0 and #eval.missedFPs == 0 then
        char.activeBridge = nil
        return addon.Adapter:LoadTargetGuide(target.group, target.name)
    end

    local anchorStep = guide.steps and guide.steps[startStep]
    char.activeBridge = {
        sourceGuideKey = guideKey,
        anchorStepId = anchorStep and anchorStep.stepId or nil,
        anchorFallbackIdx = startStep,
        targetGroup = target.group,
        targetName = target.name,
        targetDisplay = target.displayName,
        hopIndex = eval.hopIndex,
    }

    self.jumpToBridgeStart = true
    addon:RequestGuideReload()
    return true
end

function ChapterBridge:CancelBridge()
    local char = addon.charDb and addon.charDb.char
    if not (char and char.activeBridge) then return end
    local anchorStepId = char.activeBridge.anchorStepId
    char.activeBridge = nil
    self.restoreBridgeAnchorId = anchorStepId
    addon:RequestGuideReload()
end

-- Synthesizes the compact Interim Bridge step sequence (`[1..startStep-1]` + Bridge Steps -> `.next <Target>`)!
function ChapterBridge:BuildBridgeGuideSteps(processedGuide, startStep, stepCoords)
    local char = addon.charDb and addon.charDb.char
    local br = char and char.activeBridge
    if not br then return nil end

    local guideKey = processedGuide.key or ((processedGuide.group or "") .. "|" .. (processedGuide.name or ""))
    if br.sourceGuideKey ~= guideKey then
        -- Player already transitioned into the next guide! Clear `activeBridge` cleanly.
        char.activeBridge = nil
        return nil
    end

    local eval = self:EvaluateBridge(processedGuide, startStep, stepCoords, br.hopIndex)
    if not (eval and eval.hasNextGuide and eval.targetInfo) then
        char.activeBridge = nil
        return nil
    end

    local rxp = addon.Adapter.rxp
    local bridgeSteps = {}
    local ICON = "|TInterface/AddOns/GuideWeaver/Media/icon.png:13:13:0:0|t"

    -- 1. Consolidated `.abandon` step for outleveled dead-end filler quests still in log
    if #eval.abandonList > 0 then
        local abStep = {
            title = ICON .. " |cffffaa44Bridge: Drop Filler|r",
            elements = {},
            stepId = 0x4D000001,
            rxpbq = { questId = eval.abandonList[1].questId, stage = "abandon" },
            rxpbqBridge = true,
        }
        local lines = {
            fmt(">>Clean up %d outleveled quest%s not needed in |cffffd100%s|r:",
                #eval.abandonList, #eval.abandonList == 1 and "" or "s", eval.targetInfo.displayName),
        }
        for _, item in ipairs(eval.abandonList) do
            tinsert(lines, fmt(".abandon %d >> Abandon %s", item.questId, item.name))
        end
        for _, l in ipairs(lines) do
            pcall(rxp.ParseLine, l, abStep, rxp.functions)
        end
        if #abStep.elements > 0 then
            tinsert(bridgeSteps, abStep)
        end
    end

    -- 2. Missed `.fp` Flight Path steps
    for fpIdx, fp in ipairs(eval.missedFPs) do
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
    for _, wq in ipairs(eval.wrapUpQuests) do
        local tasks = addon.ChainResolver:BuildQuestStageTasks(wq.questId, cursorLoc, {}, 9999, wq.includeTurnin)
        if tasks and #tasks > 0 then
            local pseudoCand = {
                targetQuestId = wq.questId,
                targetQuestName = eval.targetInfo.displayName,
                isLookahead = true,
            }
            for _, t in ipairs(tasks) do
                if t.loc then cursorLoc = t.loc end
                local stList = addon.StepSynthesizer:SynthesizeStepsForTask(t, pseudoCand, processedGuide)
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
    processedGuide.next = nextSpec

    local finStep = {
        title = ICON .. " |cff33ff99⏩ Advance to Next Guide|r",
        elements = {},
        stepId = 0x4D000FFF,
        rxpbq = { questId = 0, stage = "bridge_next" },
        rxpbqBridge = true,
    }
    local finLines = {
        fmt(">>Wrap-up complete! Ready for |cffffd100%s|r.", eval.targetInfo.displayName),
        fmt(".next %s", nextSpec),
    }
    for _, l in ipairs(finLines) do
        pcall(rxp.ParseLine, l, finStep, rxp.functions)
    end
    if #finStep.elements == 0 then
        tinsert(finStep.elements, {
            text = fmt("Bridge complete — load %s", eval.targetInfo.displayName),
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
