local addonName, addon = ...
addon = _G.RXPBestQuest or addon

local pairs, ipairs, type, tonumber = pairs, ipairs, type, tonumber
local tinsert = table.insert
local math_min = math.min

--------------------------------------------------------------------------------
-- ChainResolver
-- Scans upcoming steps in `currentGuide` (plus configurable `#next` lookahead
-- guides) to discover:
--   1. Missing quest pickups (.complete/.turnin without prior .accept)
--   2. Unfulfilled recursive prerequisite chains (preQuestSingle / preQuestGroup)
--   3. Opportunistic breadcrumbs leading into upcoming .accept steps
--------------------------------------------------------------------------------
local ChainResolver = {}
addon.ChainResolver = ChainResolver

local ACCEPT_TAGS = { accept = true, daily = true, acceptmultiple = true }
local COMPLETE_TAGS = { complete = true }
local TURNIN_TAGS = { turnin = true, dailyturnin = true, turninmultiple = true }
local CONDITIONAL_QUEST_GATES = {
    isOnQuest = true,
    isQuestComplete = true,
    isQuestTurnedIn = true,
}

local function ExtractElementQuestIds(el)
    if not el then return nil end
    if type(el.ids) == "table" and #el.ids > 0 then
        return el.ids
    end
    if el.questId and tonumber(el.questId) then
        return { tonumber(el.questId) }
    end
    return nil
end

local function StepHasConditionalQuestGate(step, questId)
    if not step or type(step.elements) ~= "table" then return false end
    for _, el in ipairs(step.elements) do
        if el.tag and CONDITIONAL_QUEST_GATES[el.tag] then
            if el.questId == questId then return true end
            if type(el.ids) == "table" then
                for _, id in ipairs(el.ids) do
                    if id == questId then return true end
                end
            end
        end
    end
    return false
end

-- Scans a guide's steps from `fromStep` onward and builds a schedule map per questId
function ChainResolver:BuildGuideQuestSchedule(guide, fromStep, isLookahead, chapterOffset)
    local schedule = {} -- [questId] = { firstAccept, firstComplete, firstTurnin, isOptionalTurnin, firstStep, chapterOffset }
    if not guide or type(guide.steps) ~= "table" then
        return schedule
    end

    fromStep = fromStep or 1
    for idx = fromStep, #guide.steps do
        local step = guide.steps[idx]
        if step and type(step.elements) == "table" and not step.rxpbq then
            for _, el in ipairs(step.elements) do
                local tag = el.tag
                if tag and (ACCEPT_TAGS[tag] or COMPLETE_TAGS[tag] or TURNIN_TAGS[tag]) then
                    local ids = ExtractElementQuestIds(el)
                    if ids then
                        for _, rawId in ipairs(ids) do
                            local qid = rawId and math.abs(tonumber(rawId) or 0)
                            if qid and qid > 0 then
                                local entry = schedule[qid]
                                if not entry then
                                    entry = {
                                        questId = qid,
                                        isLookahead = isLookahead or false,
                                        chapterOffset = chapterOffset or 0,
                                        guideName = guide.displayname or guide.name,
                                    }
                                    schedule[qid] = entry
                                end
                                entry.firstStep = entry.firstStep and math_min(entry.firstStep, idx) or idx

                                if ACCEPT_TAGS[tag] then
                                    entry.firstAccept = entry.firstAccept and math_min(entry.firstAccept, idx) or idx
                                elseif COMPLETE_TAGS[tag] then
                                    entry.firstComplete = entry.firstComplete and math_min(entry.firstComplete, idx) or idx
                                elseif TURNIN_TAGS[tag] then
                                    if not entry.firstTurnin or idx < entry.firstTurnin then
                                        entry.firstTurnin = idx
                                        entry.isOptionalTurnin = (step.optional and true or false)
                                            or (el.skipIfMissing and true or false)
                                            or (el.skipIfIncomplete and true or false)
                                            or StepHasConditionalQuestGate(step, qid)
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    return schedule
end

-- Resolves `guide.next` into a fetched RXP guide table without mutating active state
function ChainResolver:FetchNextGuide(guide)
    local rxp = addon.Adapter and addon.Adapter.rxp
    if not (rxp and guide and guide.next and type(rxp.FetchGuide) == "function") then
        return nil
    end

    local nextSpec = guide.next
    if type(nextSpec) ~= "string" or nextSpec == "" then
        return nil
    end

    -- RXP `#next` can have `;` fallback alternatives, e.g. `Group\Name1;Group\Name2`
    for rawEntry in string.gmatch(nextSpec, "[^;]+") do
        local entry = rawEntry:match("^%s*(.-)%s*$")
        local grp, name = entry:match("^(.-)\\([^\\]+)$")
        if not grp then
            grp = guide.group
            name = entry
        end
        local ok, nextGuide = pcall(rxp.FetchGuide, rxp, grp, name)
        if ok and type(nextGuide) == "table" and type(nextGuide.steps) == "table" and nextGuide.key ~= guide.key then
            return nextGuide
        end
    end

    return nil
end

-- Checks whether `questId` is already turned in OR already scheduled to be accepted & turned in before `deadlineStep`
function ChainResolver:IsQuestCoveredBefore(questId, deadlineStep, currentSchedule)
    local Adapter = addon.Adapter
    if Adapter:IsQuestTurnedIn(questId) then
        return true
    end

    local sched = currentSchedule and currentSchedule[questId]
    if sched and sched.firstTurnin and sched.firstTurnin <= deadlineStep then
        if Adapter:IsOnQuest(questId) or (sched.firstAccept and sched.firstAccept <= sched.firstTurnin) then
            return true
        end
    end

    return false
end

-- Builds the ordered list of sub-tasks (`accept`, `complete`, `turnin`) needed to complete `questId`
function ChainResolver:BuildQuestStageTasks(questId, refPoint, currentSchedule, deadlineStep, includeTurnin)
    local Adapter = addon.Adapter
    local q = Adapter:GetQuestData(questId)
    if not q then return nil, "unknown_quest" end

    local tasks = {}
    local sched = currentSchedule and currentSchedule[questId]
    local isOnQuest = Adapter:IsOnQuest(questId)
    local isComplete = isOnQuest and Adapter:IsQuestComplete(questId)

    local starterLoc = nil
    if not isOnQuest then
        local alreadyAcceptedInWindow = sched and sched.firstAccept and sched.firstAccept <= deadlineStep
        if not alreadyAcceptedInWindow then
            local available, reason = Adapter:GetQuestStartAvailability(questId)
            if not available then return nil, reason end
            starterLoc = Adapter:ResolveStarterInfo(questId, refPoint)
            -- Even if Questie lacks starter coords, RXP authored steps might have them
            local authored = addon.GuideStepIndex and addon.GuideStepIndex:GetAuthoredStages(questId, self.activeGroup)
            if not starterLoc and not (authored and authored.accept) then
                return nil, "no_starter_location"
            end
            tinsert(tasks, {
                questId = questId,
                questName = q.name,
                stage = "accept",
                loc = starterLoc,
            })
        end
    end

    local prevLoc = starterLoc or refPoint
    if not isComplete then
        local alreadyCompletedInWindow = sched and sched.firstComplete and sched.firstComplete <= deadlineStep
        if not alreadyCompletedInWindow then
            local objInfos = Adapter:ResolveObjectivesInfo(questId, prevLoc)
            local authored = addon.GuideStepIndex and addon.GuideStepIndex:GetAuthoredStages(questId, self.activeGroup)
            if #objInfos > 0 then
                for _, objective in ipairs(objInfos) do
                    if not objective.loc and not (authored and authored.complete and #authored.complete > 0) then
                        return nil, "no_objective_location"
                    end
                end
                -- Group objectives that share the exact same coordinates into a single complete task,
                -- or emit ordered objective tasks
                local primaryLoc = objInfos[1].loc
                local objIndices = {}
                for _, oi in ipairs(objInfos) do
                    tinsert(objIndices, oi.objIndex)
                    if not primaryLoc and oi.loc then
                        primaryLoc = oi.loc
                    end
                end
                if primaryLoc then prevLoc = primaryLoc end
                tinsert(tasks, {
                    questId = questId,
                    questName = q.name,
                    stage = "complete",
                    objectives = objInfos,
                    objIndices = objIndices,
                    loc = primaryLoc or prevLoc,
                })
            elseif authored and authored.complete and #authored.complete > 0 then
                tinsert(tasks, {
                    questId = questId,
                    questName = q.name,
                    stage = "complete",
                    objectives = {},
                    loc = prevLoc,
                })
            elseif q.objectives and next(q.objectives) then
                return nil, "no_objective_location"
            end
        end
    end

    if includeTurnin then
        local alreadyTurnedInWindow = sched and sched.firstTurnin and sched.firstTurnin <= deadlineStep
        if not alreadyTurnedInWindow then
            local finisherLoc = Adapter:ResolveFinisherInfo(questId, prevLoc)
            local authored = addon.GuideStepIndex and addon.GuideStepIndex:GetAuthoredStages(questId, self.activeGroup)
            if not finisherLoc and not (authored and authored.turnin) then
                return nil, "no_finisher_location"
            end
            tinsert(tasks, {
                questId = questId,
                questName = q.name,
                stage = "turnin",
                loc = finisherLoc or prevLoc,
            })
        end
    end

    return tasks, nil
end

-- Recursively resolves uncompleted prerequisites for `questId` in topological order
function ChainResolver:ResolvePrereqList(questId, deadlineStep, currentSchedule, refPoint, maxDepth, visited, depth)
    local Adapter = addon.Adapter
    depth = depth or 0
    if depth > maxDepth then
        return nil, "max_depth_exceeded"
    end

    visited = visited or {}
    if visited[questId] then
        return nil, "cycle_detected"
    end
    visited[questId] = true

    local q = Adapter:GetQuestData(questId)
    if not q then
        visited[questId] = nil
        return nil, "unknown_quest"
    end

    local orderedPrereqs = {}
    local seen = {}
    local function appendUnique(list)
        for _, pid in ipairs(list) do
            if not seen[pid] then
                seen[pid] = true
                tinsert(orderedPrereqs, pid)
            end
        end
    end

    -- 1. preQuestSingle (OR-prerequisites: only ONE branch needs to be fulfilled)
    if type(q.preQuestSingle) == "table" and #q.preQuestSingle > 0 then
        local alreadyFulfilled = false
        for _, pid in ipairs(q.preQuestSingle) do
            if self:IsQuestCoveredBefore(pid, deadlineStep, currentSchedule) then
                alreadyFulfilled = true
                break
            end
        end

        if not alreadyFulfilled then
            local bestBranch = nil
            local branchFailures = {}
            local bestScore = 1e12

            for _, pid in ipairs(q.preQuestSingle) do
                local eligible, eligibilityReason = Adapter:IsQuestIntrinsicallyEligible(pid)
                if eligible then
                    local subVisit = {}
                    for k, v in pairs(visited) do subVisit[k] = v end
                    local subList, subError = self:ResolvePrereqList(pid, deadlineStep, currentSchedule, refPoint, maxDepth, subVisit, depth + 1)
                    if subList then
                        tinsert(subList, pid)
                        -- Prefer shorter prerequisite chain and closer starter NPC (terrain-aware)
                        local starter = Adapter:ResolveStarterInfo(subList[1], refPoint)
                        local dist = (starter and refPoint)
                            and Adapter:TravelDistance(starter, refPoint)
                            or 2000
                        local branchCost = (#subList * 1200) + dist
                        if branchCost < bestScore then
                            bestScore = branchCost
                            bestBranch = subList
                        end
                    else
                        branchFailures[#branchFailures+1] = {questId=pid, reasonCode=subError}
                    end
                else
                    branchFailures[#branchFailures+1] = {questId=pid, reasonCode=eligibilityReason}
                end
            end

            if not bestBranch then
                visited[questId] = nil
                return nil, "unfulfillable_preQuestSingle", branchFailures
            end
            appendUnique(bestBranch)
        end
    end

    -- 2. preQuestGroup (AND-prerequisites: EVERY quest in the group must be fulfilled)
    if type(q.preQuestGroup) == "table" and #q.preQuestGroup > 0 then
        for _, pid in ipairs(q.preQuestGroup) do
            if not self:IsQuestCoveredBefore(pid, deadlineStep, currentSchedule) then
                local eligible, reason = Adapter:IsQuestIntrinsicallyEligible(pid)
                if not eligible then
                    visited[questId] = nil
                    return nil, "ineligible_prereq_" .. tostring(reason)
                end
                local subList, err = self:ResolvePrereqList(pid, deadlineStep, currentSchedule, refPoint, maxDepth, visited, depth + 1)
                if not subList then
                    visited[questId] = nil
                    return nil, err or "unfulfillable_preQuestGroup"
                end
                appendUnique(subList)
                if not seen[pid] then
                    seen[pid] = true
                    tinsert(orderedPrereqs, pid)
                end
            end
        end
    end

    visited[questId] = nil
    return orderedPrereqs, nil
end

-- Counts downstream quests in current/lookahead schedules that depend on `rootQuestId`
local function CollectDownstreamUnlockedQuests(rootQuestId, allScheduledIds, Adapter)
    local unlocked = {}
    for qid in pairs(allScheduledIds) do
        if qid ~= rootQuestId and not Adapter:IsQuestTurnedIn(qid) then
            local q = Adapter:GetQuestData(qid)
            if q then
                local depends = false
                if type(q.preQuestSingle) == "table" then
                    for _, p in ipairs(q.preQuestSingle) do
                        if p == rootQuestId then depends = true break end
                    end
                end
                if not depends and type(q.preQuestGroup) == "table" then
                    for _, p in ipairs(q.preQuestGroup) do
                        if p == rootQuestId then depends = true break end
                    end
                end
                if depends then
                    tinsert(unlocked, qid)
                end
            end
        end
    end
    return unlocked
end

function ChainResolver:AnalyzeGuide(guide, startStep, stepCoords)
    local Adapter = addon.Adapter
    local profile = addon.db and addon.db.profile or addon.DEFAULTS.profile
    self.activeGroup = guide and guide.group
    local issues, covered = {}, {}

    local currentSchedule = self:BuildGuideQuestSchedule(guide, startStep, false, 0)
    local allScheduledIds = {}
    for qid in pairs(currentSchedule) do
        allScheduledIds[qid] = true
    end

    -- Collect lookahead schedules from `#next` chapters
    local lookaheadEntries = {}
    local maxLookahead = tonumber(profile.lookaheadGuides) or 0
    local cursorGuide = guide
    for offset = 1, maxLookahead do
        local nextGuide = self:FetchNextGuide(cursorGuide)
        if not nextGuide then break end
        local nextSched = self:BuildGuideQuestSchedule(nextGuide, 1, true, offset)
        for qid, entry in pairs(nextSched) do
            allScheduledIds[qid] = true
            if not currentSchedule[qid] and not lookaheadEntries[qid] then
                lookaheadEntries[qid] = entry
            end
        end
        cursorGuide = nextGuide
    end

    -- Combine current + lookahead entries sorted by chapterOffset then firstStep
    local orderedTargets = {}
    for _, entry in pairs(currentSchedule) do
        tinsert(orderedTargets, entry)
    end
    for _, entry in pairs(lookaheadEntries) do
        tinsert(orderedTargets, entry)
    end
    table.sort(orderedTargets, function(a, b)
        if a.chapterOffset ~= b.chapterOffset then
            return a.chapterOffset < b.chapterOffset
        end
        return (a.firstStep or 1) < (b.firstStep or 1)
    end)

    -- Append any user-queued Class Quest chains (`char.queuedClassQuests`) so full chains (including final turn-in) weave along route
    local queuedClass = addon.charDb and addon.charDb.char and addon.charDb.char.queuedClassQuests
    if type(queuedClass) == "table" then
        for rawCqId, enabled in pairs(queuedClass) do
            local cqid = tonumber(rawCqId)
            if enabled and cqid and not currentSchedule[cqid] and not lookaheadEntries[cqid] then
                if Adapter:IsQuestTurnedIn(cqid) then
                    queuedClass[cqid] = nil
                else
                    local cqData = Adapter:GetQuestData(cqid)
                    if cqData then
                        allScheduledIds[cqid] = true
                        tinsert(orderedTargets, {
                            questId = cqid,
                            isLookahead = true,
                            isClassChainQueue = true,
                            isClassQuest = true,
                            chapterOffset = 50,
                            firstStep = #guide.steps,
                            guideName = "Class Quest",
                        })
                    end
                end
            end
        end
    end

    -- Append any user-queued Dungeon Prep quests (`char.queuedDungeonQuests`) as route-aware lookahead targets
    local queuedDungeon = addon.charDb and addon.charDb.char and addon.charDb.char.queuedDungeonQuests
    if type(queuedDungeon) == "table" then
        for rawDqId, enabled in pairs(queuedDungeon) do
            local dqid = tonumber(rawDqId)
            if enabled and dqid and not currentSchedule[dqid] and not lookaheadEntries[dqid] then
                if Adapter:IsQuestTurnedIn(dqid) then
                    queuedDungeon[dqid] = nil
                else
                    local dqData = Adapter:GetQuestData(dqid)
                    if dqData then
                        allScheduledIds[dqid] = true
                        tinsert(orderedTargets, {
                            questId = dqid,
                            isLookahead = true,
                            isDungeonPrep = true,
                            chapterOffset = 99,
                            firstStep = #guide.steps,
                            guideName = "Dungeon Prep",
                        })
                    end
                end
            end
        end
    end

    local candidates = {}
    local routeOrigin = Adapter:GetPlayerRoutePosition()
    for _, entry in ipairs(orderedTargets) do
        local qid = entry.questId
        if not Adapter:IsQuestTurnedIn(qid) then
            local qData = Adapter:GetQuestData(qid)
            local eligible = qData and (Adapter:IsOnQuest(qid) or Adapter:IsQuestIntrinsicallyEligible(qid))

            if not qData then
                issues[#issues+1] = addon.Reliability:Issue(entry, "unknown_quest", "quest_data", qid)
            end
            if qData and eligible and not qData.isRepeatable then
                local deadlineStep = entry.isLookahead and #guide.steps or (entry.firstAccept or entry.firstComplete or entry.firstTurnin or #guide.steps)
                local refPoint = routeOrigin or (stepCoords and stepCoords[startStep]) or (stepCoords and stepCoords[deadlineStep]) or nil

                -- Skip optional cross-guide turn-ins if the user turned off `includeOptionalTurnIns`
                local skipOptional = entry.isOptionalTurnin
                    and not entry.firstAccept
                    and not entry.firstComplete
                    and not profile.includeOptionalTurnIns
                    and addon:GetQuestOverride(qid) ~= "force"

                if not skipOptional then
                    local tasks = {}
                    local chainQuestIds = {}
                    local rewardQuestIds = {}
                    local rewardSeen = {}
                    local function addRewardQuest(id)
                        if not rewardSeen[id] and not Adapter:IsQuestTurnedIn(id) then
                            rewardSeen[id] = true
                            tinsert(rewardQuestIds, id)
                        end
                    end

                    local prereqFailed = false
                    local missingPrereqIds = {}
                    local blocksGuide = not entry.isOptionalTurnin and not entry.isDungeonPrep and not entry.isClassChainQueue
                    -- 1. Resolve missing prerequisites if player is not already on `qid`
                    if not Adapter:IsOnQuest(qid) then
                        local effectiveDepth = (entry.isDungeonPrep or entry.isClassChainQueue)
                            and math.max(16, tonumber(profile.maxChainDepth) or 5)
                            or (tonumber(profile.maxChainDepth) or 5)
                        local prereqs, err, detail = self:ResolvePrereqList(
                            qid,
                            deadlineStep,
                            entry.isLookahead and {} or currentSchedule,
                            refPoint,
                            effectiveDepth
                        )
                        if prereqs and #prereqs == 0 and entry.isDungeonPrep and addon.DungeonPrep and addon.DungeonPrep.GetExplicitMissingPrereqs then
                            local explicit = addon.DungeonPrep:GetExplicitMissingPrereqs(qid)
                            if explicit and #explicit > 0 then
                                prereqs = explicit
                            end
                        end
                        if not prereqs then
                            prereqFailed = true
                            local issue = addon.Reliability:Issue(entry, err, "prerequisite_resolution", nil, detail)
                            issue.blocksGuide = blocksGuide
                            issues[#issues+1] = issue
                            addon:Debug("Skipping %d (%s): prereq unfulfillable (%s)", qid, qData.name, tostring(err))
                        else
                            for _, pid in ipairs(prereqs) do
                                do -- Reservation/deduplication happens only after successful injection.
                                    local pTasks, taskError = self:BuildQuestStageTasks(
                                        pid,
                                        refPoint,
                                        entry.isLookahead and {} or currentSchedule,
                                        deadlineStep,
                                        true -- prerequisites must be turned in!
                                    )
                                    if not pTasks then
                                        prereqFailed = true
                                        local issue = addon.Reliability:Issue(entry, taskError, "prerequisite_tasks", pid)
                                        issue.blocksGuide = blocksGuide
                                        issues[#issues+1] = issue
                                        break
                                    end
                                    if #pTasks > 0 then
                                        tinsert(chainQuestIds, pid)
                                        tinsert(missingPrereqIds, pid)
                                        addRewardQuest(pid)
                                        for _, t in ipairs(pTasks) do
                                            tinsert(tasks, t)
                                            if t.loc then refPoint = t.loc end
                                        end
                                    end
                                end
                            end
                        end
                    end

                    -- 2. Check if `qid` itself is missing its `.accept` or `.complete` (or full turn-in for queued Class Chains) in the guide!
                    if not prereqFailed then
                        local needSelfStages = false
                        local includeSelfTurnin = false
                        if entry.isClassChainQueue then
                            needSelfStages = true
                            includeSelfTurnin = true
                        elseif not entry.isLookahead then
                            if not Adapter:IsOnQuest(qid) and not entry.firstAccept then
                                needSelfStages = true
                            elseif Adapter:IsOnQuest(qid) and not Adapter:IsQuestComplete(qid) and entry.firstTurnin and not entry.firstComplete then
                                needSelfStages = true
                            end
                        elseif entry.isLookahead and not entry.isDungeonPrep and not entry.firstAccept and not Adapter:IsOnQuest(qid) then
                            needSelfStages = true
                        end

                        if needSelfStages then
                            local selfDeadline = entry.isLookahead and #guide.steps or (entry.firstComplete or entry.firstTurnin or #guide.steps)
                            local selfTasks, selfError = self:BuildQuestStageTasks(
                                qid,
                                refPoint,
                                (entry.isLookahead and not entry.isClassChainQueue) and {} or currentSchedule,
                                selfDeadline,
                                includeSelfTurnin -- Queued Class Chains complete & turn in; in-guide targets let guide turn in
                            )
                            if selfTasks and #selfTasks > 0 then
                                tinsert(chainQuestIds, qid)
                                for _, t in ipairs(selfTasks) do
                                    t.maxStep = selfDeadline
                                    tinsert(tasks, t)
                                end
                            elseif not selfTasks then
                                prereqFailed = true
                                issues[#issues+1] = addon.Reliability:Issue(entry, selfError, "target_tasks", qid)
                            end
                        end
                    end

                    if not prereqFailed and #tasks == 0 then
                        covered[#covered+1] = {targetQuestId=qid, targetQuestName=qData.name,
                            reasonCode="already_covered", decision="COVERED", reason="Already completed or scheduled before its deadline"}
                    end
                    if not prereqFailed and #tasks > 0 then
                        addRewardQuest(qid)
                        for _, downId in ipairs(CollectDownstreamUnlockedQuests(qid, allScheduledIds, Adapter)) do
                            addRewardQuest(downId)
                        end

                        local isDungeon = qData.isDungeon or entry.isDungeonPrep or false
                        local hasOutdoorElite = false
                        local partySync = Adapter:IsPartyMemberOnQuest(qid)
                        for _, cid in ipairs(chainQuestIds) do
                            local cq = Adapter:GetQuestData(cid)
                            if cq then
                                if cq.isDungeon then isDungeon = true end
                                if cq.isElite and not cq.isDungeon then hasOutdoorElite = true end
                            end
                            if not partySync and Adapter:IsPartyMemberOnQuest(cid) then
                                partySync = true
                            end
                        end

                        tinsert(candidates, {
                            targetQuestId = qid,
                            targetQuestName = qData.name,
                            chainQuestIds = chainQuestIds,
                            rewardQuestIds = rewardQuestIds,
                            tasks = tasks,
                            guideName = entry.guideName or guide.displayname or guide.name,
                            blocksGuide = blocksGuide and (#missingPrereqIds > 0 or not entry.firstAccept),
                            missingPrereqIds = missingPrereqIds,
                            neededBy = blocksGuide and {{questId=qid, name=qData.name,
                                guideName=entry.guideName or guide.displayname or guide.name,
                                step=entry.firstAccept or entry.firstComplete or entry.firstTurnin or entry.firstStep}} or {},
                            deadlineStep = deadlineStep,
                            isOptionalTurnin = entry.isOptionalTurnin or false,
                            isBreadcrumb = false,
                            isLookahead = entry.isLookahead or false,
                            isDungeonPrep = entry.isDungeonPrep or false,
                            isClassChainQueue = entry.isClassChainQueue or false,
                            isClassQuest = entry.isClassQuest or Adapter:IsPlayerClassQuest(qid) or false,
                            chapterOffset = entry.chapterOffset or 0,
                            lookaheadGuideName = entry.isLookahead and entry.guideName or nil,
                            isDungeon = isDungeon,
                            hasOutdoorElite = hasOutdoorElite,
                            partySync = partySync or false,
                        })
                    end

                    -- 3. Check opportunistic breadcrumbs leading into `qid` (when `qid` is accepted in this guide)
                    if not entry.isLookahead
                        and profile.breadcrumbMode ~= "off"
                        and entry.firstAccept
                        and not Adapter:IsOnQuest(qid)
                        and type(qData.breadcrumbs) == "table"
                    then
                        for _, bcId in ipairs(qData.breadcrumbs) do
                            if not currentSchedule[bcId]
                                and not Adapter:IsQuestTurnedIn(bcId)
                                and not Adapter:IsOnQuest(bcId)
                                and Adapter:IsQuestIntrinsicallyEligible(bcId)
                            then
                                local bcData = Adapter:GetQuestData(bcId)
                                local bcTasks = bcData and self:BuildQuestStageTasks(bcId, refPoint, currentSchedule, entry.firstAccept, true)
                                if bcTasks and #bcTasks > 0 then
                                    tinsert(candidates, {
                                        targetQuestId = bcId,
                                        targetQuestName = bcData.name,
                                        unlocksQuestId = qid,
                                        unlocksQuestName = qData.name,
                                        chainQuestIds = { bcId },
                                        rewardQuestIds = { bcId },
                                        tasks = bcTasks,
                                        deadlineStep = entry.firstAccept,
                                        isOptionalTurnin = false,
                                        isBreadcrumb = true,
                                        isLookahead = false,
                                        chapterOffset = 0,
                                        isDungeon = qData.isDungeon or false,
                                        hasOutdoorElite = bcData.isElite and not bcData.isDungeon or false,
                                    })
                                    break -- Only one mutually-exclusive breadcrumb can be turned in
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    if profile.recoverCompletedTurnins ~= false then
        for _, qid in ipairs(Adapter:GetActiveQuestIds()) do
            local entry = currentSchedule[qid]
            if Adapter:IsOnQuest(qid) and Adapter:IsQuestComplete(qid) and not Adapter:IsQuestTurnedIn(qid)
                and not (entry and entry.firstTurnin) then
                local q = Adapter:GetQuestData(qid)
                local location = Adapter:ResolveFinisherInfo(qid, routeOrigin or (stepCoords and stepCoords[startStep]))
                if not location and addon.GuideStepIndex then
                    local authored = addon.GuideStepIndex:GetAuthoredStages(qid, guide.group)
                    location = authored and authored.turnin and addon.RoutePlanner:ExtractLocationFromElements(authored.turnin.elements)
                end
                if q and location then
                    table.insert(candidates, 1, {targetQuestId=qid, targetQuestName=q.name, chainQuestIds={qid}, rewardQuestIds={qid},
                        tasks={{questId=qid,questName=q.name,stage="turnin",loc=location}},
                        deadlineStep=#guide.steps+1, allowAfterLast=true, isCompletedTurnin=true, blocksGuide=false,
                        guideName=guide.displayname or guide.name})
                elseif q then
                    local issue = addon.Reliability:Issue({questId=qid,targetQuestName=q.name}, "no_finisher_location", "completed_turnin", qid)
                    issue.isCompletedTurnin = true
                    issue.reason = "Complete in your quest log. Could not locate the turn-in in Questie or installed guide steps; turn it in manually."
                    issues[#issues+1] = issue
                end
            end
        end
    end
    self.lastIssues, self.lastCovered = issues, covered
    return candidates, issues
end
