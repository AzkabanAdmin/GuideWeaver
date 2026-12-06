local addonName, addon = ...
addon = _G.RXPBestQuest or addon

local ipairs, type = ipairs, type
local math_max, math_min = math.max, math.min

--------------------------------------------------------------------------------
-- RoutePlanner
-- Assigns world-space coordinates to every step in `guide.steps` and uses
-- monotonic Dynamic Programming to weave ordered sub-tasks (T_1 .. T_M) into
-- the guide's timeline [startStep .. deadlineStep] with minimum marginal detour,
-- naturally splitting chains onto hubs/camps you already pass or grouping them
-- into a single compact excursion when appropriate.
--------------------------------------------------------------------------------
local RoutePlanner = {}
addon.RoutePlanner = RoutePlanner

local INF = 1e12

function RoutePlanner:ExtractLocationFromElements(elements)
    if type(elements) ~= "table" then return nil end
    for _, el in ipairs(elements) do
        if el.wx and el.wy then
            return {
                wx = el.wx,
                wy = el.wy,
                instance = el.instance,
                uiMapId = el.zone,
                x = el.x,
                y = el.y,
            }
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
    for i = 1, nSteps do
        local step = guide.steps[i]
        local c = step and self:ExtractLocationFromElements(step.elements)
        if c then
            coords[i] = c
            lastCoord = c
        elseif lastCoord then
            coords[i] = lastCoord
        end
    end

    -- Backward pass: fill leading steps prior to the first .goto in the guide
    local nextCoord = nil
    for i = nSteps, 1, -1 do
        if coords[i] then
            nextCoord = coords[i]
        elseif nextCoord then
            coords[i] = nextCoord
        end
    end

    return coords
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
    return addon.Adapter:WorldDistance(p1.wx, p1.wy, p1.instance, p2.wx, p2.wy, p2.instance)
end

-- Computes exact marginal travel cost of inserting contiguous tasks [p..k] together at `slot`
-- (i.e. right between step `slot - 1` and step `slot`)
local function ComputeGroupSlotDetour(tasks, p, k, anchorBefore, anchorAfter)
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

    if anchorBefore and anchorAfter then
        local baseEdge = DistPoints(anchorBefore, anchorAfter)
        local detourEdge = DistPoints(anchorBefore, firstLoc) + internalChainDist + DistPoints(lastLoc, anchorAfter)
        -- If baseEdge was already cross-continent (25000), don't subtract 25000 to mask a cross-continent task
        if baseEdge >= 20000 then
            local toBefore = DistPoints(anchorBefore, firstLoc)
            local toAfter = DistPoints(lastLoc, anchorAfter)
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

function RoutePlanner:PlanChain(candidate, guide, startStep, stepCoords)
    local tasks = candidate.tasks or {}
    local m = #tasks
    if m == 0 then
        candidate.detourYards = 0
        return candidate
    end

    self:HydrateTaskLocationsFromAuthored(candidate, guide and guide.group)

    local nSteps = (guide and guide.steps and #guide.steps) or 1
    startStep = math_max(1, math_min(startStep or 1, nSteps))

    -- Slot `s` means "insert immediately before guide.steps[s]".
    -- For lookahead quests, allow `nSteps + 1` ("append at end of current guide").
    local maxSlot = candidate.isLookahead and (nSteps + 1) or math_min(candidate.deadlineStep or nSteps, nSteps)
    maxSlot = math_max(startStep, maxSlot)

    -- Build allowed slot list (filtering out `#completewith next` mid-pair slots,
    -- while always guaranteeing at least one valid fallback slot).
    local slots = {}
    for s = startStep, maxSlot do
        if not IsSlotForbidden(guide, s) then
            slots[#slots + 1] = s
        end
    end
    if #slots == 0 then
        slots[1] = startStep
    end

    local numSlots = #slots

    -- dp[k][si] = min detour for placing tasks[1..k] using slots[1..si]
    -- choice[k][si] = 0 (inherited from si - 1) OR `p` (tasks[p..k] placed together at slots[si])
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
        local anchorBefore = (s > 1) and stepCoords[s - 1] or stepCoords[s]
        local anchorAfter = (s <= nSteps) and stepCoords[s] or stepCoords[nSteps]

        for k = 1, m do
            -- Option 1: All tasks 1..k were already placed in slots[1 .. si-1]
            local best = dp[k][si - 1]
            local bestP = 0

            -- Option 2: Place contiguous slice tasks[p..k] at slot `s`
            -- Walk backwards from p = k down to 1 to check task-level maxStep constraints
            local maxAllowedForSlice = maxSlot
            for p = k, 1, -1 do
                if tasks[p].maxStep and tasks[p].maxStep < maxAllowedForSlice then
                    maxAllowedForSlice = tasks[p].maxStep
                end
                if s <= maxAllowedForSlice or si == 1 then
                    local prevCost = dp[p - 1][si - 1]
                    if prevCost < INF then
                        local groupCost = ComputeGroupSlotDetour(tasks, p, k, anchorBefore, anchorAfter)
                        -- Slight tie-breaker preference (+0.05 yd per slot index) to pick up quests earlier on ties
                        local total = prevCost + groupCost + (si * 0.01)
                        if total < best then
                            best = total
                            bestP = p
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

    -- Backtrack optimal slot assignments
    local finalCost = dp[m][numSlots]
    if finalCost >= INF then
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

    -- Safety fallback if any task remained unassigned
    for _, t in ipairs(tasks) do
        if not t.assignedSlot then
            t.assignedSlot = slots[1]
        end
    end

    -- Strip tiny tie-breaker epsilon from reported detour yards
    candidate.detourYards = math_max(0, finalCost - (numSlots * 0.01))
    return candidate
end
