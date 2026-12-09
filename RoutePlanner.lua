local addonName, addon = ...
addon = _G.RXPBestQuest or addon

local ipairs, pairs, type, tonumber = ipairs, pairs, type, tonumber
local math_max, math_min = math.max, math.min

--------------------------------------------------------------------------------
-- RoutePlanner
-- 1. Propagates world-space coordinates `(wx, wy, instance, uiMapId)` across steps.
-- 2. Detects non-walkable teleport/flight/boat/deathskip transitions so steps
--    underneath a Hearthstone or Flight Path line never get a fake 0-yd detour.
-- 3. Tracks projected 20/25 Quest Log occupancy across the guide timeline.
-- 4. Uses monotonic Dynamic Programming (`dp[task][slot]`) to weave sub-tasks
--    onto hubs/camps with minimum terrain-aware detour while protecting
--    `#completewith next` step pairs and Quest Log capacity.
--------------------------------------------------------------------------------
local RoutePlanner = {}
addon.RoutePlanner = RoutePlanner

local INF = 1e12

function RoutePlanner:TurninFitsDeparture(location, origin, destination)
    if not location or not origin then return false end
    local limit = tonumber(addon.db.profile.completedTurninMaxDetourYards) or 400
    local first = addon.Adapter:TravelDistance(origin, location)
    if first <= limit * 0.5 then return true end
    -- Only infer a walking corridor within one known map. Cross-zone flights,
    -- boats and unknown terrain must not create a fictitious cheap turn-in.
    if not destination or origin.instance ~= destination.instance or origin.instance ~= location.instance
        or origin.uiMapId ~= destination.uiMapId or origin.uiMapId ~= location.uiMapId then return false end
    local baseline = addon.Adapter:TravelDistance(origin, destination)
    local extra = first + addon.Adapter:TravelDistance(location, destination) - baseline
    return extra <= limit
end

local HEARTH_TAGS = {
    hs = true,
    hsNoItem = true,
}

local TELEPORT_TAGS = {
    hs = true,
    hsNoItem = true,
    fly = true,
    deathskip = true,
    boat = true,
    zep = true,
}

local ACCEPT_TAGS = { accept = true, daily = true, acceptmultiple = true }
local TURNIN_TAGS = { turnin = true, dailyturnin = true, turninmultiple = true }
local HUB_SETUP_TAGS = { fp = true, home = true }

local function StepHasHubSetupTag(step)
    if not step or type(step.elements) ~= "table" then return false end
    for _, el in ipairs(step.elements) do
        if el.tag and HUB_SETUP_TAGS[el.tag] then
            return true
        end
    end
    return false
end

function RoutePlanner:ExtractLocationFromElements(elements)
    if type(elements) ~= "table" then return nil end
    for _, el in ipairs(elements) do
        if el.wx and el.wy then
            return {
                wx = el.wx,
                wy = el.wy,
                instance = el.instance,
                uiMapId = el.zone or el.map,
                x = el.x,
                y = el.y,
            }
        end
    end
    return nil
end

local function ClassifyStepTravelMode(step)
    if not step or type(step.elements) ~= "table" then return nil end
    for _, el in ipairs(step.elements) do
        local tag = el.tag
        if tag and HEARTH_TAGS[tag] then
            return "hearth"
        elseif tag and TELEPORT_TAGS[tag] then
            return "transit"
        elseif el.text and type(el.text) == "string" then
            local lower = el.text:lower()
            if lower:find("take the boat", 1, true)
                or lower:find("take the zeppelin", 1, true)
                or lower:find("take the tram", 1, true)
                or lower:find("portal to ", 1, true)
            then
                return "transit"
            end
        end
    end
    return nil
end

function RoutePlanner:BuildStepCoordinateMap(guide)
    local coords = {}
    if not guide or type(guide.steps) ~= "table" then
        return coords
    end

    local nSteps = #guide.steps
    local lastCoord = nil

    -- Forward pass: inherit previous step's coordinates when a step has no .goto
    -- (stop inheriting across explicit hearth/flight/deathskip transitions so post-teleport coords win)
    for i = 1, nSteps do
        local step = guide.steps[i]
        local c = step and self:ExtractLocationFromElements(step.elements)
        local travelMode = ClassifyStepTravelMode(step)
        if c then
            coords[i] = c
            lastCoord = c
        elseif travelMode then
            -- Leave coords[i] unset so backward pass or explicit neighbor anchors handle the jump cleanly
            lastCoord = nil
        elseif lastCoord then
            coords[i] = lastCoord
        end
    end

    -- Backward pass: fill leading / post-teleport steps from the next known destination coordinate
    local nextCoord = nil
    for i = nSteps, 1, -1 do
        if coords[i] then
            nextCoord = coords[i]
        elseif nextCoord then
            coords[i] = nextCoord
        end
    end

    -- Final safety forward pass if trailing steps followed a teleport with no subsequent .goto
    lastCoord = nil
    for i = 1, nSteps do
        if coords[i] then
            lastCoord = coords[i]
        elseif lastCoord then
            coords[i] = lastCoord
        end
    end

    return coords
end

-- Builds projected Quest Log occupancy across steps `1 .. #guide.steps + 1`
function RoutePlanner:BuildQuestLogProfile(guide, startStep)
    local Adapter = addon.Adapter
    local nSteps = (guide and guide.steps and #guide.steps) or 1
    startStep = math_max(1, math_min(startStep or 1, nSteps))

    local baseCount = Adapter:GetActiveQuestLogCount()
    local maxSlots = Adapter:GetMaxQuestLogSlots()

    local activeSim = {}
    local currentCount = baseCount
    local loadAtSlot = {}

    for s = 1, nSteps do
        loadAtSlot[s] = currentCount
        if s >= startStep then
            local step = guide.steps[s]
            if step and type(step.elements) == "table" then
                for _, el in ipairs(step.elements) do
                    local tag = el.tag
                    if tag and (ACCEPT_TAGS[tag] or TURNIN_TAGS[tag]) then
                        local ids = el.ids or (el.questId and { el.questId })
                        if type(ids) == "table" then
                            for _, rawId in ipairs(ids) do
                                local qid = math.abs(tonumber(rawId) or 0)
                                if qid > 0 then
                                    if ACCEPT_TAGS[tag] then
                                        if not Adapter:IsOnQuest(qid) and not Adapter:IsQuestTurnedIn(qid) and not activeSim[qid] then
                                            activeSim[qid] = true
                                            currentCount = currentCount + 1
                                        end
                                    elseif TURNIN_TAGS[tag] then
                                        if activeSim[qid] then
                                            activeSim[qid] = nil
                                            currentCount = math_max(0, currentCount - 1)
                                        elseif Adapter:IsOnQuest(qid) then
                                            currentCount = math_max(0, currentCount - 1)
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    loadAtSlot[nSteps + 1] = currentCount

    local peakLoad = baseCount
    for s = startStep, nSteps + 1 do
        if (loadAtSlot[s] or 0) > peakLoad then
            peakLoad = loadAtSlot[s]
        end
    end

    return {
        baseCount = baseCount,
        maxSlots = maxSlots,
        peakLoad = peakLoad,
        nSteps = nSteps,
        startStep = startStep,
        loadAtSlot = loadAtSlot,
    }
end

-- Checks if `candidate.tasks` (with `assignedSlot`) fits within Quest Log capacity
function RoutePlanner:CheckQuestLogFit(candidate, logProfile)
    if not logProfile then return true, nil end
    local profile = addon.db and addon.db.profile or addon.DEFAULTS.profile
    if profile.protectQuestLogCap == false then
        return true, nil
    end

    local reserve = tonumber(profile.questLogReserve) or 1
    local allowedCap = math_max(1, logProfile.maxSlots - reserve)
    local nSteps = logProfile.nSteps

    -- Group accept/turnin spans by questId within this candidate
    local spans = {}
    for _, t in ipairs(candidate.tasks or {}) do
        local qid = t.questId
        if qid and not addon.Adapter:IsOnQuest(qid) then
            local sp = spans[qid]
            if not sp then
                sp = {}
                spans[qid] = sp
            end
            if t.stage == "accept" then
                sp.acceptSlot = t.assignedSlot or logProfile.startStep
            elseif t.stage == "turnin" then
                sp.turninSlot = t.assignedSlot or (nSteps + 1)
            end
        end
    end

    -- Check peak combined load across all steps
    local maxProjected = 0
    for s = logProfile.startStep, nSteps + 1 do
        local extra = 0
        for _, sp in pairs(spans) do
            if sp.acceptSlot then
                local endSlot = sp.turninSlot or candidate.deadlineStep or (nSteps + 1)
                -- Even if accepted and turned in at the same slot `s`, it momentarily occupies 1 log slot at `s`
                if s >= sp.acceptSlot and s <= math_max(sp.acceptSlot, endSlot - 1) then
                    extra = extra + 1
                end
            end
        end
        if extra > 0 then
            local projected = (logProfile.loadAtSlot[s] or logProfile.baseCount) + extra
            if projected > maxProjected then
                maxProjected = projected
            end
            if projected > allowedCap then
                return false, projected
            end
        end
    end

    return true, maxProjected
end

-- Commits an approved candidate's quest-holding spans into `logProfile` so subsequent chains see updated load
function RoutePlanner:CommitQuestLogLoad(candidate, logProfile)
    if not logProfile then return end
    local nSteps = logProfile.nSteps
    local spans = {}

    for _, t in ipairs(candidate.tasks or {}) do
        local qid = t.questId
        if qid and addon.Adapter:IsOnQuest(qid) and t.stage == "turnin" then
            for slot = (t.assignedSlot or logProfile.startStep) + 1, nSteps+1 do
                logProfile.loadAtSlot[slot] = math_max(0, (logProfile.loadAtSlot[slot] or logProfile.baseCount)-1)
            end
        end
        if qid and not addon.Adapter:IsOnQuest(qid) then
            spans[qid] = spans[qid] or {}
            if t.stage == "accept" then
                spans[qid].acceptSlot = t.assignedSlot or logProfile.startStep
            elseif t.stage == "turnin" then
                spans[qid].turninSlot = t.assignedSlot or (nSteps + 1)
            end
        end
    end

    for _, sp in pairs(spans) do
        if sp.acceptSlot then
            local endSlot = math_max(sp.acceptSlot, (sp.turninSlot or candidate.deadlineStep or (nSteps + 1)) - 1)
            for s = sp.acceptSlot, math_min(nSteps + 1, endSlot) do
                logProfile.loadAtSlot[s] = (logProfile.loadAtSlot[s] or logProfile.baseCount) + 1
                if logProfile.loadAtSlot[s] > logProfile.peakLoad then
                    logProfile.peakLoad = logProfile.loadAtSlot[s]
                end
            end
        end
    end
end

-- Enriches any task missing `loc` using authored RXP step `.goto` coordinates when available
function RoutePlanner:HydrateTaskLocationsFromAuthored(candidate, activeGroup)
    if not addon.GuideStepIndex then return end
    for _, task in ipairs(candidate.tasks or {}) do
        if not task.loc then
            local authored = addon.GuideStepIndex:GetAuthoredStages(task.questId, activeGroup)
            if authored then
                local tmpl = nil
                if task.stage == "accept" then
                    tmpl = authored.accept
                elseif task.stage == "turnin" then
                    tmpl = authored.turnin
                elseif task.stage == "complete" and authored.complete and #authored.complete > 0 then
                    tmpl = authored.complete[1]
                end
                if tmpl and tmpl.elements then
                    task.loc = self:ExtractLocationFromElements(tmpl.elements)
                end
            end
        end
    end
end

-- Checks if inserting immediately before `slot` would split a `#completewith next` step pair
local function IsSlotForbidden(guide, slot)
    if not guide or type(guide.steps) ~= "table" then return false end
    if slot > 1 and slot <= #guide.steps then
        local prevStep = guide.steps[slot - 1]
        if prevStep and prevStep.completewith == "next" then
            return true
        end
    end
    return false
end

local function DistPoints(p1, p2)
    if not (p1 and p2) then
        return 0
    end
    return addon.Adapter:TravelDistance(p1, p2)
end

local function RawWorldDist(p1, p2)
    if not (p1 and p2) then
        return 0
    end
    return addon.Adapter:WorldDistance(p1.wx, p1.wy, p1.instance, p2.wx, p2.wy, p2.instance)
end

-- Determines whether the boundary at `slot` (between `step[slot-1]` and `step[slot]`)
-- is a non-walkable teleport / hearth / flight / boat transition rather than a ground walk.
local function GetSlotBoundaryKind(guide, slot, anchorBefore, anchorAfter)
    local steps = guide and guide.steps
    local prevMode = (steps and slot > 1 and steps[slot - 1]) and ClassifyStepTravelMode(steps[slot - 1]) or nil
    local nextMode = (steps and slot <= #steps and steps[slot]) and ClassifyStepTravelMode(steps[slot]) or nil

    if prevMode then
        -- `slot` runs AFTER `step[slot - 1]` completed its hearth/flight -> player is now at `anchorAfter`
        return "after_teleport"
    end
    if nextMode == "hearth" then
        -- `slot` runs right BEFORE a `.hs` step -> player departs from `anchorBefore` and can hearth directly from `lastLoc`!
        return "before_hearth"
    end
    if nextMode == "transit" then
        -- `slot` runs right BEFORE `.fly` / boat -> player must return to flight master / dock at `anchorBefore`!
        return "before_transit"
    end
    if anchorBefore and anchorAfter and RawWorldDist(anchorBefore, anchorAfter) >= 2200 then
        return "discontinuous_jump"
    end
    return "walk"
end

-- Computes exact marginal travel cost of inserting contiguous tasks [p..k] together at `slot`
local function ComputeGroupSlotDetour(tasks, p, k, anchorBefore, anchorAfter, boundaryKind)
    local firstLoc = nil
    local lastLoc = nil
    local internalChainDist = 0

    for r = p, k do
        local loc = tasks[r].loc
        if loc then
            if not firstLoc then
                firstLoc = loc
            end
            if lastLoc then
                internalChainDist = internalChainDist + DistPoints(lastLoc, loc)
            end
            lastLoc = loc
        end
    end

    if not firstLoc then
        return 0
    end

    -- Guard against teleport / flight / boat / discontinuous edges!
    if boundaryKind == "after_teleport" and anchorAfter then
        return DistPoints(anchorAfter, firstLoc) + internalChainDist + DistPoints(lastLoc, anchorAfter)
    elseif boundaryKind == "before_hearth" and anchorBefore then
        return DistPoints(anchorBefore, firstLoc) + internalChainDist
    elseif boundaryKind == "before_transit" and anchorBefore then
        return DistPoints(anchorBefore, firstLoc) + internalChainDist + DistPoints(lastLoc, anchorBefore)
    elseif boundaryKind == "discontinuous_jump" and anchorBefore and anchorAfter then
        local roundTripBefore = DistPoints(anchorBefore, firstLoc) + DistPoints(lastLoc, anchorBefore)
        local roundTripAfter = DistPoints(anchorAfter, firstLoc) + DistPoints(lastLoc, anchorAfter)
        return math_min(roundTripBefore, roundTripAfter) + internalChainDist
    end

    if anchorBefore and anchorAfter then
        local baseEdge = DistPoints(anchorBefore, anchorAfter)
        local detourEdge = DistPoints(anchorBefore, firstLoc) + internalChainDist + DistPoints(lastLoc, anchorAfter)
        if baseEdge >= 20000 then
            local toBefore = DistPoints(anchorBefore, firstLoc) + DistPoints(lastLoc, anchorBefore)
            local toAfter = DistPoints(anchorAfter, firstLoc) + DistPoints(lastLoc, anchorAfter)
            return math_min(toBefore, toAfter) + internalChainDist
        end
        return math_max(0, detourEdge - baseEdge)
    elseif anchorAfter then
        return DistPoints(firstLoc, anchorAfter) + internalChainDist
    elseif anchorBefore then
        return DistPoints(anchorBefore, firstLoc) + internalChainDist
    end

    return internalChainDist
end

function RoutePlanner:PlanChain(candidate, guide, startStep, stepCoords, logProfile)
    candidate.routeBlocked, candidate.questLogBlocked = nil, nil
    local tasks = candidate.tasks or {}
    local m = #tasks
    if m == 0 then
        candidate.detourYards = 0
        return candidate
    end

    self:HydrateTaskLocationsFromAuthored(candidate, guide and guide.group)

    local nSteps = (guide and guide.steps and #guide.steps) or 1
    startStep = math_max(1, math_min(startStep or 1, nSteps))

    local maxSlot = (candidate.isLookahead or candidate.allowAfterLast) and (nSteps + 1) or math_min(candidate.deadlineStep or nSteps, nSteps)
    maxSlot = math_max(startStep, maxSlot)

    local slots = {}
    for s = startStep, maxSlot do
        if not IsSlotForbidden(guide, s) then
            slots[#slots + 1] = s
        end
    end
    if #slots == 0 then
        candidate.routeBlocked, candidate.detourYards = true, 25000
        return candidate
    end

    local numSlots = #slots
    local profile = addon.db and addon.db.profile or addon.DEFAULTS.profile
    local enforceLogCap = logProfile and (profile.protectQuestLogCap ~= false)
    local allowedCap = logProfile and math_max(1, logProfile.maxSlots - (tonumber(profile.questLogReserve) or 1)) or 99
    local playerOrigin = addon.Adapter:GetPlayerRoutePosition()

    local function runDP(penalizeFullLogSlots)
        local dp = {}
        local choice = {}
        for k = 0, m do
            dp[k] = {}
            choice[k] = {}
            for si = 0, numSlots do
                dp[k][si] = (k == 0) and 0 or INF
                choice[k][si] = 0
            end
        end

        for si = 1, numSlots do
            local s = slots[si]
            local steps = guide and guide.steps
            -- Resolve true physical coordinates right before and right after slot `s`
            local rawBefore = (steps and s > 1 and steps[s - 1]) and self:ExtractLocationFromElements(steps[s - 1].elements) or nil
            local rawAfter = (steps and s <= nSteps and steps[s]) and self:ExtractLocationFromElements(steps[s].elements) or nil
            local anchorBefore = rawBefore or ((s > 1) and stepCoords[s - 1] or stepCoords[s])
            local anchorAfter = rawAfter or ((s <= nSteps) and stepCoords[s] or stepCoords[nSteps])
            -- The first available slot begins at the player, not at the guide's
            -- destination. This also permits recovery before a chapter's step 1.
            if s == startStep and playerOrigin then anchorBefore = playerOrigin end
            local boundaryKind = GetSlotBoundaryKind(guide, s, anchorBefore, anchorAfter)
            if s == startStep and playerOrigin and not ClassifyStepTravelMode(steps[s]) then boundaryKind = "walk" end
            -- Prefer placing hub tasks right AFTER `.fp` (Flight Path) or `.home` (Hearth bind) on coordinate ties!
            local beforeHubSetupPenalty = (steps and s <= nSteps and StepHasHubSetupTag(steps[s])) and 0.25 or 0

            for k = 1, m do
                local best = dp[k][si - 1]
                local bestP = 0

                local maxAllowedForSlice = maxSlot
                local sliceHasAcceptWithoutTurnin = false
                local seenTurninsInSlice = {}
                for p = k, 1, -1 do
                    if tasks[p].maxStep and tasks[p].maxStep < maxAllowedForSlice then
                        maxAllowedForSlice = tasks[p].maxStep
                    end
                    if tasks[p].stage == "turnin" then
                        seenTurninsInSlice[tasks[p].questId] = true
                    elseif tasks[p].stage == "accept" and not addon.Adapter:IsOnQuest(tasks[p].questId) then
                        if not seenTurninsInSlice[tasks[p].questId] then
                            sliceHasAcceptWithoutTurnin = true
                        end
                    end

                    if s <= maxAllowedForSlice then
                        -- Check if accepting at `s` immediately overflows Quest Log at slot `s`
                        local logOverflowAtSlot = false
                        if penalizeFullLogSlots and enforceLogCap then
                            local slotLoad = logProfile.loadAtSlot[s] or logProfile.baseCount
                            local needSlot = (sliceHasAcceptWithoutTurnin or tasks[p].stage == "accept") and 1 or 0
                            if needSlot > 0 and (slotLoad + needSlot) > allowedCap then
                                logOverflowAtSlot = true
                            end
                        end

                        if not logOverflowAtSlot then
                            local prevCost = dp[p - 1][si - 1]
                            if prevCost < INF then
                                local groupCost = ComputeGroupSlotDetour(tasks, p, k, anchorBefore, anchorAfter, boundaryKind)
                                local total = prevCost + groupCost + (si * 0.01) + beforeHubSetupPenalty
                                if total < best then
                                    best = total
                                    bestP = p
                                end
                            end
                        end
                    else
                        break
                    end
                end

                dp[k][si] = best
                choice[k][si] = bestP
            end
        end

        return dp, choice
    end

    local dp, choice = runDP(enforceLogCap)
    -- If strict log-cap DP found no feasible placement, re-run unconstrained DP so detour is still computed accurately,
    -- and `CheckQuestLogFit` will flag `questLogBlocked = true` for `WorthEvaluator`.
    if dp[m][numSlots] >= INF and enforceLogCap then
        dp, choice = runDP(false)
    end

    local finalCost = dp[m][numSlots]
    if finalCost >= INF then
        candidate.routeBlocked = true
        for _, t in ipairs(tasks) do
            t.assignedSlot = slots[1]
        end
        candidate.detourYards = 25000
        return candidate
    end

    local k = m
    local si = numSlots
    while k > 0 and si > 0 do
        local p = choice[k][si]
        if p == 0 then
            si = si - 1
        else
            local assignedSlot = slots[si]
            for r = p, k do
                tasks[r].assignedSlot = assignedSlot
            end
            k = p - 1
            si = si - 1
        end
    end

    for _, t in ipairs(tasks) do
        if not t.assignedSlot then
            t.assignedSlot = slots[1]
        end
    end

    candidate.detourYards = math_max(0, finalCost - (numSlots * 0.01) - 0.25)

    if enforceLogCap then
        local fits, projectedPeak = self:CheckQuestLogFit(candidate, logProfile)
        candidate.questLogBlocked = not fits
        candidate.projectedQuestLog = projectedPeak
        candidate.maxQuestLogSlots = logProfile.maxSlots
    else
        candidate.questLogBlocked = false
    end

    return candidate
end
