local addonName, addon = ...
addon = _G.RXPBestQuest or addon

local pairs, ipairs, type = pairs, ipairs, type
local tinsert = table.insert

--------------------------------------------------------------------------------
-- GuideStepIndex
-- Lazily extracts hand-authored quest steps (.accept / .complete / .turnin)
-- from installed RXP guides in memory, isolating only elements relevant to the
-- target questId so multi-quest hub steps never leak unrelated quests.
--------------------------------------------------------------------------------
local GuideStepIndex = {}
addon.GuideStepIndex = GuideStepIndex

GuideStepIndex.cache = {}           -- [questId] = { accept = stepTemplate, complete = { stepTemplate... }, turnin = stepTemplate } | false
GuideStepIndex.scannedGroups = {}   -- [groupName] = true

local QUEST_ACTION_TAGS = {
    accept = "accept",
    daily = "accept",
    acceptmultiple = "accept",
    complete = "complete",
    turnin = "turnin",
    dailyturnin = "turnin",
    turninmultiple = "turnin",
}

local SHARED_CONTEXT_TAGS = {
    ["goto"] = true,
    groundgoto = true,
    flygoto = true,
    target = true,
    mob = true,
    unitscan = true,
    gossip = true,
    gossipoption = true,
    skipgossip = true,
    skipgossipid = true,
    use = true,
    aura = true,
    emote = true,
    cast = true,
}

local function ElementMatchesQuest(element, questId)
    if not element then return false end
    if element.questId == questId then
        return true
    end
    if type(element.ids) == "table" then
        for _, id in ipairs(element.ids) do
            if id == questId then
                return true
            end
        end
    end
    return false
end

local function ElementBelongsToOtherQuest(element, questId)
    if not element then return false end
    if element.questId and element.questId ~= questId then
        return true
    end
    if type(element.ids) == "table" then
        for _, id in ipairs(element.ids) do
            if id == questId then return false end
        end
        return #element.ids > 0
    end
    return false
end

local function ShallowCopyElement(el)
    local copy = {}
    for k, v in pairs(el) do
        if k ~= "step" and k ~= "container" and k ~= "parent" and k ~= "element" then
            if type(v) == "table" then
                local sub = {}
                for sk, sv in pairs(v) do
                    sub[sk] = sv
                end
                copy[k] = sub
            else
                copy[k] = v
            end
        end
    end
    -- Normalize acceptmultiple / turninmultiple down to single-quest IDs
    copy.completed = nil
    copy.skip = nil
    copy.requestFromServer = nil
    return copy
end

-- Builds a clean single-quest step template from a source RXP step
local function ExtractSingleQuestStep(step, questId, stage)
    if not step or type(step.elements) ~= "table" then return nil end

    local hasTargetAction = false
    local hasOtherQuestActions = false
    for _, el in ipairs(step.elements) do
        local kind = el.tag and QUEST_ACTION_TAGS[el.tag]
        if kind then
            if kind == stage and ElementMatchesQuest(el, questId) then
                hasTargetAction = true
            elseif ElementBelongsToOtherQuest(el, questId) then
                hasOtherQuestActions = true
            end
        end
    end

    if not hasTargetAction then
        return nil
    end

    local extractedElements = {}
    for idx, el in ipairs(step.elements) do
        local kind = el.tag and QUEST_ACTION_TAGS[el.tag]
        if kind then
            if kind == stage and ElementMatchesQuest(el, questId) then
                local copy = ShallowCopyElement(el)
                if copy.ids then
                    copy.ids = { questId }
                    copy.multiple = false
                end
                copy.questId = questId
                -- Strip negative skipIfMissing behaviour if we deliberately inject a quest
                copy.skipIfMissing = nil
                copy.skipIfIncomplete = nil
                tinsert(extractedElements, copy)
            end
        elseif SHARED_CONTEXT_TAGS[el.tag] then
            -- Keep shared navigation/NPC/item elements (unless tied to a different questId)
            if not ElementBelongsToOtherQuest(el, questId) then
                tinsert(extractedElements, ShallowCopyElement(el))
            end
        elseif el.textOnly and el.text then
            -- Keep dialogue / hint text if this step wasn't a noisy multi-quest hub step,
            -- or if it sits immediately before our target quest element.
            local nextEl = step.elements[idx + 1]
            if not hasOtherQuestActions or (nextEl and ElementMatchesQuest(nextEl, questId)) then
                tinsert(extractedElements, ShallowCopyElement(el))
            end
        end
    end

    if #extractedElements == 0 then
        return nil
    end

    return {
        elements = extractedElements,
        sourceGuide = step.sourceGuideName,
    }
end

function GuideStepIndex:IndexSingleGuide(guide)
    if type(guide) ~= "table" or type(guide.steps) ~= "table" then return end

    for _, step in ipairs(guide.steps) do
        if type(step.elements) == "table" and not step.sticky then
            for _, el in ipairs(step.elements) do
                local stage = el.tag and QUEST_ACTION_TAGS[el.tag]
                if stage then
                    local qids = el.ids or (el.questId and { el.questId })
                    if type(qids) == "table" then
                        for _, qid in ipairs(qids) do
                            if qid and qid > 0 then
                                local bucket = self.cache[qid]
                                if type(bucket) ~= "table" then
                                    bucket = { complete = {} }
                                    self.cache[qid] = bucket
                                end
                                local extracted = ExtractSingleQuestStep(step, qid, stage)
                                if extracted then
                                    extracted.sourceGuide = guide.name
                                    if stage == "accept" and not bucket.accept then
                                        bucket.accept = extracted
                                    elseif stage == "turnin" and not bucket.turnin then
                                        bucket.turnin = extracted
                                    elseif stage == "complete" and #bucket.complete < 4 then
                                        -- Avoid duplicate complete steps from multiple guides
                                        local objNum = el.obj or 1
                                        if not bucket.seenObj then bucket.seenObj = {} end
                                        if not bucket.seenObj[objNum] then
                                            bucket.seenObj[objNum] = true
                                            tinsert(bucket.complete, extracted)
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
end

-- Ensures guides in the active guide's group (and already-parsed RXP tables) are indexed
function GuideStepIndex:EnsureIndexedForQuest(questId, activeGroup)
    local rxp = addon.Adapter and addon.Adapter.rxp
    if not rxp then return nil end

    if type(self.cache[questId]) == "table" then
        local b = self.cache[questId]
        if b.accept and b.turnin then
            return b
        end
    end

    -- 1. Check RXP's own pickUpList / turnInList first (already parsed guides)
    local function scanRxpList(listTable)
        local entries = listTable and listTable[questId]
        if type(entries) == "table" then
            for _, entry in ipairs(entries) do
                if entry.guide and entry.guide.steps then
                    self:IndexSingleGuide(entry.guide)
                end
            end
        end
    end
    scanRxpList(rxp.pickUpList)
    scanRxpList(rxp.turnInList)

    if type(self.cache[questId]) == "table" and self.cache[questId].accept then
        return self.cache[questId]
    end

    -- 2. Scan already-parsed guides in rxp.guides (zero parsing cost)
    if not self.parsedGuidesScanned and type(rxp.guides) == "table" then
        self.parsedGuidesScanned = true
        for _, g in pairs(rxp.guides) do
            if type(g) == "table" and type(g.steps) == "table" then
                self:IndexSingleGuide(g)
            end
        end
    end

    if type(self.cache[questId]) == "table" and self.cache[questId].accept then
        return self.cache[questId]
    end

    -- 3. Lazily fetch unparsed guides in the current guide group (bounded to prevent frame spikes)
    if activeGroup and not self.scannedGroups[activeGroup] and type(rxp.guides) == "table" and type(rxp.FetchGuide) == "function" then
        self.scannedGroups[activeGroup] = true
        local fetchedCount = 0
        for _, g in pairs(rxp.guides) do
            if type(g) == "table" and g.group == activeGroup and not g.steps then
                local ok, fetched = pcall(rxp.FetchGuide, rxp, g)
                if ok and fetched and fetched.steps then
                    self:IndexSingleGuide(fetched)
                end
                fetchedCount = fetchedCount + 1
                if fetchedCount >= 20 then
                    break
                end
            end
        end
    end

    -- 4. Fallback: check other Forever/RestedXP leveling groups (e.g. Skyborne V2 when running Dungeon Guide pack)
    if type(self.cache[questId]) ~= "table" and not self.crossGroupsScanned and type(rxp.guides) == "table" and type(rxp.FetchGuide) == "function" then
        self.crossGroupsScanned = true
        local fetchedOther = 0
        for _, g in pairs(rxp.guides) do
            if type(g) == "table" and g.group ~= activeGroup and not g.steps then
                local gName = tostring(g.name or "")
                if gName:find("Skyborne") or gName:find("Zephras") or (g.group and tostring(g.group):find("Forever Guide")) then
                    local ok, fetched = pcall(rxp.FetchGuide, rxp, g)
                    if ok and fetched and fetched.steps then
                        self:IndexSingleGuide(fetched)
                    end
                    fetchedOther = fetchedOther + 1
                    if fetchedOther >= 12 then
                        break
                    end
                end
            end
        end
    end

    return type(self.cache[questId]) == "table" and self.cache[questId] or nil
end

function GuideStepIndex:GetAuthoredStages(questId, activeGroup)
    if not (addon.db and addon.db.profile and addon.db.profile.preferAuthoredSteps) then
        return nil
    end
    return self:EnsureIndexedForQuest(questId, activeGroup)
end
