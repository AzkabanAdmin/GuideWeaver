local addonName, addon = ...
addon = _G.RXPBestQuest or addon

local ipairs, pairs, type, tostring = ipairs, pairs, type, tostring
local fmt = string.format
local tinsert = table.insert

--------------------------------------------------------------------------------
-- StepSynthesizer
-- Produces valid RXP `step` objects for each planned sub-task (`accept`,
-- `complete`, `turnin`), preferring RXP-authored step templates when available
-- and falling back to compiling RXP DSL lines via `rxp.ParseLine` from QuestieDB.
--------------------------------------------------------------------------------
local StepSynthesizer = {}
addon.StepSynthesizer = StepSynthesizer

local STAGE_OFFSET = {
    accept = 1,
    complete = 2,
    turnin = 3,
}

-- Deterministic stepId in a reserved high range so RXP's `SaveGuideProgress` /
-- `GetGuideProgress` keeps exact step lock across `/reload` and re-injections.
function StepSynthesizer:ComputeDeterministicStepId(questId, stage, subIdx, context)
    if (subIdx or 0) > 0 or context then
        return addon.Reliability:ExtraStepId(table.concat({questId or 0, stage or "", subIdx or 0, context or "route"}, ":"))
    end
    return 0x40000000 + ((questId or 0) * 16) + (STAGE_OFFSET[stage] or 0) + (subIdx or 0)
end

local WOVEN_ICON = "|TInterface/AddOns/GuideWeaver/Media/icon.png:13:13:0:0|t"
local WOVEN_STEP_TITLE = WOVEN_ICON .. " |cff55ddffWoven Step|r"
local WOVEN_HUB_TITLE = WOVEN_ICON .. " |cff55ddffWoven Hub Step|r"
local EXCURSION_STEP_TITLE = WOVEN_ICON .. " |cff66ffccExcursion Step|r"

local function BuildSubtleStepNote(task, candidate)
    if candidate.isCompletedTurnin then
        return fmt("%s |cff66ffccReady turn-in: %s|r", WOVEN_ICON, candidate.targetQuestName)
    elseif candidate.isExcursion then
        return fmt("%s |cff66ffccPower-Spike Excursion: %s|r", WOVEN_ICON, candidate.targetQuestName)
    elseif candidate.isBreadcrumb and candidate.unlocksQuestName then
        return fmt("%s |cff88ccffBreadcrumb for %s|r", WOVEN_ICON, candidate.unlocksQuestName)
    elseif candidate.isDungeonPrep then
        return fmt("%s |cffcc88ffDungeon Prep: %s|r", WOVEN_ICON, candidate.targetQuestName)
    elseif candidate.isLookahead and candidate.lookaheadGuideName then
        return fmt("%s |cff88ccffPrep for next guide: %s|r", WOVEN_ICON, candidate.targetQuestName)
    elseif task.questId ~= candidate.targetQuestId then
        return fmt("%s |cff88ccffPre-req for %s|r", WOVEN_ICON, candidate.targetQuestName)
    elseif candidate.isOptionalTurnin then
        return fmt("%s |cff88ccffBonus turn-in in this guide|r", WOVEN_ICON)
    else
        return fmt("%s |cff88ccffMissing pickup for %s|r", WOVEN_ICON, candidate.targetQuestName)
    end
end

local WOVEN_HELP_ICON = "|TInterface/GossipFrame/ActiveQuestIcon:12:12|t"
local STAGE_LABELS = {accept="Pick up", complete="Objectives", turnin="Turn in"}

local function StepLocation(step)
    for _, element in ipairs(step and step.elements or {}) do
        if (element.tag == "goto" or element.tag == "groundgoto" or element.tag == "flygoto")
            and element.x and element.y then
            return {uiMapId=element.zone or element.map, x=element.x, y=element.y}
        end
    end
end

local function FormatLocation(location, name)
    if not location then return "Location unavailable" end
    if location.kind == "item_in_bags" then return "In your bags: " .. (location.itemName or "Quest item") end
    local zone = addon.Adapter:GetZoneName(location.areaId, location.uiMapId) or "Unknown zone"
    local coords = location.x and location.y and fmt(" (%.1f, %.1f)", location.x, location.y) or " (coordinates unavailable)"
    local actor = name or location.name
    return (actor and (actor .. ": ") or "") .. zone .. coords
end

local function AppendLocations(lines, step, task, candidate, guide)
    local authored = not candidate.isCompletedTurnin and addon.GuideStepIndex
        and addon.GuideStepIndex:GetAuthoredStages(task.questId, guide and guide.group)
    local function stage_locations(stage_task, current)
        local locations, seen = {}, {}
        local function add(location, name)
            if not location then return end
            local text = FormatLocation(location, name)
            if not seen[text] then seen[text]=true locations[#locations+1]=text end
        end
        local current_location = current and StepLocation(step)
        local actor_location = stage_task.stage == "turnin" and addon.Adapter:ResolveFinisherInfo(stage_task.questId, stage_task.loc)
            or (stage_task.stage == "accept" and stage_task.loc)
        if stage_task.stage == "accept" and stage_task.loc and stage_task.loc.kind == "item_in_bags" then
            add(stage_task.loc)
        elseif current_location then
            local objective = stage_task.stage == "complete" and (stage_task.objectives or {})[1]
            add(current_location, (actor_location and actor_location.name) or (objective and objective.name))
        elseif authored then
            local templates = stage_task.stage == "complete" and authored.complete or {authored[stage_task.stage]}
            for _, template in ipairs(templates or {}) do add(StepLocation(template), actor_location and actor_location.name) end
        end
        if stage_task.stage == "complete" then
            for _, objective in ipairs(stage_task.objectives or {}) do add(objective.loc, objective.name) end
        elseif #locations == 0 then
            -- Turn-in tasks can inherit the previous route point when Questie
            -- has no finisher. Resolve the actual finisher instead of labeling
            -- that inherited point as the turn-in location.
            add(actor_location)
        end
        return #locations > 0 and table.concat(locations, "; ") or "Location unavailable"
    end
    local quest = addon.Adapter:GetQuestData(task.questId)
    local location_lines = {"Locations for " .. (task.questName or (quest and quest.name) or "this quest") .. ":"}
    location_lines[#location_lines+1] = (STAGE_LABELS[task.stage] or "This step") .. " (this step): " .. stage_locations(task, true)
    local shown = {[task.stage]=true}
    for _, other in ipairs(candidate.tasks or {}) do
        if other.questId == task.questId and not shown[other.stage] then
            shown[other.stage] = true
            location_lines[#location_lines+1] = (STAGE_LABELS[other.stage] or other.stage) .. ": " .. stage_locations(other, false)
        end
    end
    lines[#lines+1] = table.concat(location_lines, "\n")
end

local function AppendVisibleNoteElement(step, noteLine, task, candidate, guide)
    if not noteLine then return end
    local lines = {"Why this weave?"}
    AppendLocations(lines, step, task, candidate, guide)
    lines[#lines+1] = "Why: " .. noteLine
    if candidate.reason then lines[#lines+1] = "Route: " .. candidate.reason end
    if candidate.payoff and candidate.payoff.summaryText then lines[#lines+1] = "Payoff: " .. candidate.payoff.summaryText end
    local names, seen = {}, {}
    for _, quest_id in ipairs(candidate.chainQuestIds or {task.questId}) do
        if not seen[quest_id] then
            seen[quest_id] = true
            local quest = addon.Adapter:GetQuestData(quest_id)
            names[#names+1] = quest and quest.name or ("Quest #" .. quest_id)
        end
        if #names >= 6 then break end
    end
    if #(candidate.chainQuestIds or {}) > 6 then names[#names+1] = "..." end
    if not seen[candidate.targetQuestId] and candidate.targetQuestName then names[#names+1] = candidate.targetQuestName end
    if #names > 0 then lines[#lines+1] = "Chain: " .. table.concat(names, " -> ") end
    lines[#lines+1] = "Click ? to view the full chain and rewards."
    tinsert(step.elements, {
        text = WOVEN_HELP_ICON,
        tooltip = table.concat(lines, "\n\n"),
        rxpbqChainQuestId = candidate.targetQuestId or task.questId,
        textOnly = true,
        hideTooltip = false, -- Visible in BOTH Current Step and scrollable Step List!
        step = step,
        rxpbqNote = true,
    })
end

-- Safely executes `rxp.ParseLine` with temporary guide parser context restored afterwards
local function CompileDslLinesToStep(rxp, guide, lines, step)
    local prevGuide = rxp.guide
    local prevName = rxp.currentGuideName
    local prevGroup = rxp.currentGuideGroup
    local prevStep = rxp.step
    local prevLastObj = rxp.lastObjective
    local prevLastEl = rxp.lastElement

    rxp.guide = guide
    rxp.currentGuideName = guide and guide.name or "RXPBestQuest"
    rxp.currentGuideGroup = guide and guide.group or "RXPBestQuest"
    rxp.step = step
    rxp.lastObjective = nil
    rxp.lastElement = nil

    local success = true
    for _, line in ipairs(lines) do
        if line and line ~= "" then
            local ok, result = pcall(rxp.ParseLine, line, step, rxp.functions)
            if not ok or result == false then success = false break end
        end
    end

    if rxp.settings and type(rxp.settings.ReplaceColors) == "function" then
        for _, el in ipairs(step.elements) do
            pcall(rxp.settings.ReplaceColors, el)
        end
    end

    rxp.guide = prevGuide
    rxp.currentGuideName = prevName
    rxp.currentGuideGroup = prevGroup
    rxp.step = prevStep
    rxp.lastObjective = prevLastObj
    rxp.lastElement = prevLastEl
    return success
end

local STAGES = {accept = {accept=true, daily=true, acceptmultiple=true},
    complete = {complete=true}, turnin = {turnin=true, dailyturnin=true, turninmultiple=true}}

function StepSynthesizer:ValidateTaskSteps(task, steps)
    if type(steps) ~= "table" or #steps == 0 then return false, "synthesis_failed" end
    local tags, found, objectives = STAGES[task.stage], false, {}
    if not tags then return false, "missing_quest_action" end
    for _, step in ipairs(steps) do
        local hasAction = false
        for _, el in ipairs(step.elements or {}) do
            local matches = el.questId == task.questId
            for _, qid in ipairs(el.ids or {}) do if math.abs(qid) == task.questId then matches = true end end
            if tags[el.tag] and matches then
                if el.step ~= step then return false, "missing_quest_action" end
                hasAction, found = true, true
                if el.obj then objectives[tonumber(el.obj)] = true end
            end
        end
        if not hasAction then return false, "missing_quest_action" end
    end
    for _, index in ipairs(task.objIndices or {}) do
        if not objectives[tonumber(index)] then return false, "missing_quest_objective" end
    end
    return found, found and nil or "missing_quest_action"
end

function StepSynthesizer:CompileLines(rxp, guide, lines, step)
    return CompileDslLinesToStep(rxp, guide, lines, step)
end

local function BuildStepFromAuthoredTemplate(rxp, tmpl, step, noteLine, guide, task, candidate)
    local primaryObjective = nil
    for _, srcEl in ipairs(tmpl.elements) do
        local el = {}
        for k, v in pairs(srcEl) do
            if type(v) == "table" then
                local sub = {}
                for sk, sv in pairs(v) do sub[sk] = sv end
                el[k] = sub
            else
                el[k] = v
            end
        end
        el.step = step
        if el.text and not el.textOnly then
            primaryObjective = el
        end
        if rxp.settings and type(rxp.settings.ReplaceColors) == "function" then
            pcall(rxp.settings.ReplaceColors, el)
        end
        tinsert(step.elements, el)
    end

    -- Bind `.goto` parent pointers to the primary quest objective for map pin tooltips
    if primaryObjective then
        for _, el in ipairs(step.elements) do
            if el.tag == "goto" or el.tag == "groundgoto" or el.tag == "flygoto" then
                el.parent = primaryObjective
            end
        end
    end

    AppendVisibleNoteElement(step, noteLine, task, candidate, guide)
end

local function FormatGotoLine(loc)
    if not (loc and loc.uiMapId and loc.x and loc.y) then
        return nil
    end
    return fmt(".goto %s,%.2f,%.2f", tostring(loc.uiMapId), loc.x, loc.y)
end

function StepSynthesizer:SynthesizeStepsForTask(task, candidate, guide)
    if task.stage == "accept" then
        local available, code = addon.Adapter:GetQuestStartAvailability(task.questId)
        if not available then return {}, code end
    end
    local rxp = addon.Adapter and addon.Adapter.rxp
    if not rxp or type(rxp.ParseLine) ~= "function" then
        return {}
    end

    local profile = addon.db and addon.db.profile or addon.DEFAULTS.profile
    local noteLine = profile.showStepNote and BuildSubtleStepNote(task, candidate) or nil
    local stepTitle = profile.showStepNote and (candidate.isExcursion and EXCURSION_STEP_TITLE or WOVEN_STEP_TITLE) or nil
    local results = {}

    -- 1. Try RXP-authored step template first
    local authored = not candidate.isCompletedTurnin and addon.GuideStepIndex and addon.GuideStepIndex:GetAuthoredStages(task.questId, guide and guide.group)
    if authored then
        if task.stage == "accept" and authored.accept then
            local step = {
                title = stepTitle,
                elements = {},
                stepId = self:ComputeDeterministicStepId(task.questId, "accept", 0),
                rxpbq = { questId = task.questId, targetQuestId = candidate.targetQuestId, stage = "accept" },
            }
            BuildStepFromAuthoredTemplate(rxp, authored.accept, step, noteLine, guide, task, candidate)
            if self:ValidateTaskSteps(task, {step}) then
                return { step }
            end
        elseif task.stage == "turnin" and authored.turnin then
            local step = {
                title = stepTitle,
                elements = {},
                stepId = self:ComputeDeterministicStepId(task.questId, "turnin", 0),
                rxpbq = { questId = task.questId, targetQuestId = candidate.targetQuestId, stage = "turnin" },
            }
            BuildStepFromAuthoredTemplate(rxp, authored.turnin, step, noteLine, guide, task, candidate)
            if self:ValidateTaskSteps(task, {step}) then
                return { step }
            end
        elseif task.stage == "complete" and authored.complete and #authored.complete > 0 then
            for subIdx, tmpl in ipairs(authored.complete) do
                local step = {
                    title = stepTitle,
                    elements = {},
                    stepId = self:ComputeDeterministicStepId(task.questId, "complete", subIdx - 1),
                    legacyStepId = subIdx > 1 and (0x40000000 + task.questId * 16 + 2 + subIdx - 1) or nil,
                    rxpbq = { questId = task.questId, targetQuestId = candidate.targetQuestId, stage = "complete" },
                }
                BuildStepFromAuthoredTemplate(rxp, tmpl, step, (subIdx == 1) and noteLine or nil, guide, task, candidate)
                if #step.elements > 0 then
                    tinsert(results, step)
                end
            end
            if self:ValidateTaskSteps(task, results) then
                return results
            end
        end
    end

    results = {}
    -- 2. Synthesize RXP DSL lines directly from QuestieDB metadata
    local lines = {}
    local loc = task.loc
    local qName = task.questName or ("Quest #" .. tostring(task.questId))

    if task.stage == "accept" then
        local gotoLine = FormatGotoLine(loc)
        if gotoLine then tinsert(lines, gotoLine) end

        if loc and loc.kind == "npc" and loc.name then
            tinsert(lines, fmt(">>|Tinterface/worldmap/chatbubble_64grey.blp:20|tTalk to |cRXP_FRIENDLY_%s|r", loc.name))
            tinsert(lines, fmt(".accept %d >> Accept %s", task.questId, qName))
            tinsert(lines, fmt(".target %s", loc.name))
        elseif loc and loc.kind == "item_in_bags" and loc.id then
            tinsert(lines, fmt(">>Use |cRXP_LOOT_[%s]|r in your bags to start the quest", loc.itemName or "Quest Item"))
            tinsert(lines, fmt(".use %d", loc.id))
            tinsert(lines, fmt(".accept %d >> Accept %s", task.questId, qName))
        elseif loc and loc.kind == "item" and loc.id then
            if loc.name then
                tinsert(lines, fmt(">>Kill |cRXP_ENEMY_%s|r and loot |cRXP_LOOT_[%s]|r to start the quest", loc.name, loc.itemName or "Quest Item"))
                tinsert(lines, fmt(".mob %s", loc.name))
            end
            tinsert(lines, fmt(".use %d", loc.id))
            tinsert(lines, fmt(".accept %d >> Accept %s", task.questId, qName))
        elseif loc and loc.kind == "object" and loc.name then
            tinsert(lines, fmt(">>Interact with |cRXP_PICK_%s|r", loc.name))
            tinsert(lines, fmt(".accept %d >> Accept %s", task.questId, qName))
        else
            tinsert(lines, fmt(".accept %d >> Accept %s", task.questId, qName))
        end
    elseif task.stage == "complete" then
        local objs = task.objectives or {}
        if #objs > 0 then
            local primaryLoc = objs[1].loc or loc
            local gotoLine = FormatGotoLine(primaryLoc)
            if gotoLine then tinsert(lines, gotoLine) end

            local seenMobs = {}
            for _, oi in ipairs(objs) do
                if oi.kind == "monster" and oi.name then
                    tinsert(lines, fmt(">>Kill |cRXP_ENEMY_%s|r", oi.name))
                    if not seenMobs[oi.name] then
                        seenMobs[oi.name] = true
                        tinsert(lines, fmt(".mob %s", oi.name))
                    end
                elseif oi.kind == "item" and oi.name then
                    if oi.mobName then
                        tinsert(lines, fmt(">>Kill |cRXP_ENEMY_%s|r for |cRXP_LOOT_%s|r", oi.mobName, oi.name))
                        if not seenMobs[oi.mobName] then
                            seenMobs[oi.mobName] = true
                            tinsert(lines, fmt(".mob %s", oi.mobName))
                        end
                    else
                        tinsert(lines, fmt(">>Collect |cRXP_LOOT_%s|r", oi.name))
                    end
                elseif oi.kind == "object" and oi.name then
                    tinsert(lines, fmt(">>Interact with |cRXP_PICK_%s|r", oi.name))
                end
                tinsert(lines, fmt(".complete %d,%d", task.questId, oi.objIndex or 1))
            end
        else
            local gotoLine = FormatGotoLine(loc)
            if gotoLine then tinsert(lines, gotoLine) end
            tinsert(lines, fmt(".complete %d,1", task.questId))
        end
    elseif task.stage == "turnin" then
        local gotoLine = FormatGotoLine(loc)
        if gotoLine then tinsert(lines, gotoLine) end

        if loc and loc.kind == "npc" and loc.name then
            tinsert(lines, fmt(">>|Tinterface/worldmap/chatbubble_64grey.blp:20|tTalk to |cRXP_FRIENDLY_%s|r", loc.name))
            tinsert(lines, fmt(".turnin %d >> Turn in %s", task.questId, qName))
            tinsert(lines, fmt(".target %s", loc.name))
        elseif loc and loc.kind == "object" and loc.name then
            tinsert(lines, fmt(">>Interact with |cRXP_PICK_%s|r", loc.name))
            tinsert(lines, fmt(".turnin %d >> Turn in %s", task.questId, qName))
        else
            tinsert(lines, fmt(".turnin %d >> Turn in %s", task.questId, qName))
        end
    end

    local step = {
        title = stepTitle,
        elements = {},
        stepId = self:ComputeDeterministicStepId(task.questId, task.stage, 0),
        rxpbq = {
            questId = task.questId,
            targetQuestId = candidate.targetQuestId,
            stage = task.stage,
        },
    }
    if not CompileDslLinesToStep(rxp, guide, lines, step) then return {}, "parser_failed" end
    AppendVisibleNoteElement(step, noteLine, task, candidate, guide)

    if #step.elements > 0 then
        tinsert(results, step)
    end

    local valid, reason = self:ValidateTaskSteps(task, results)
    if not valid then return {}, reason end
    return results
end

local function ExtractStepPrimaryCoord(step)
    if not step or type(step.elements) ~= "table" then return nil end
    for _, el in ipairs(step.elements) do
        if el.wx and el.wy then
            return { wx = el.wx, wy = el.wy, instance = el.instance, zone = el.zone, x = el.x, y = el.y }
        end
    end
    return nil
end

local function IsHubMergeableStep(step)
    if not (step and step.rxpbq and not step.rxpbqExcursion) then return false end
    local stg = step.rxpbq.stage
    return stg == "accept" or stg == "turnin"
end

-- Consolidates adjacent woven `accept` / `turnin` steps at the same slot & hub (`<= 45 yds`)
-- into a single clean `Woven Hub Step`, deduplicating repeated NPC dialogue/goto headers.
function StepSynthesizer:MergeSameHubSteps(stepsAtSlot)
    local profile = addon.db and addon.db.profile or addon.DEFAULTS.profile
    if profile.mergeHubSteps == false or type(stepsAtSlot) ~= "table" or #stepsAtSlot <= 1 then
        return stepsAtSlot
    end

    local merged = {}
    local i = 1
    while i <= #stepsAtSlot do
        local base = stepsAtSlot[i]
        local baseCoord = IsHubMergeableStep(base) and ExtractStepPrimaryCoord(base) or nil

        if not baseCoord then
            tinsert(merged, base)
            i = i + 1
        else
            local group = { base }
            local j = i + 1
            while j <= #stepsAtSlot do
                local nxt = stepsAtSlot[j]
                local nxtCoord = IsHubMergeableStep(nxt) and ExtractStepPrimaryCoord(nxt) or nil
                if nxtCoord then
                    local d = addon.Adapter:WorldDistance(
                        baseCoord.wx, baseCoord.wy, baseCoord.instance,
                        nxtCoord.wx, nxtCoord.wy, nxtCoord.instance
                    )
                    if d <= 45 then
                        tinsert(group, nxt)
                        j = j + 1
                    else
                        break
                    end
                else
                    break
                end
            end

            if #group == 1 then
                tinsert(merged, base)
            else
                local combined = {
                    title = profile.showStepNote and WOVEN_HUB_TITLE or nil,
                    elements = {},
                    stepId = base.stepId,
                    rxpbq = {
                        questId = base.rxpbq.questId,
                        targetQuestId = base.rxpbq.targetQuestId,
                        stage = base.rxpbq.stage,
                        mergedQuestIds = {},
                        mergedTargetIds = {},
                        mergedStepIds = {},
                        stagesByQuest = {},
                    },
                }

                local seenDialogue = {}
                local lastGotoCoord = nil
                local noteLines = {}

                for _, srcStep in ipairs(group) do
                    tinsert(combined.rxpbq.mergedStepIds, srcStep.stepId)
                    for _, alias in ipairs(srcStep.rxpbq.mergedStepIds or {}) do tinsert(combined.rxpbq.mergedStepIds, alias) end
                    tinsert(combined.rxpbq.mergedQuestIds, srcStep.rxpbq.questId)
                    tinsert(combined.rxpbq.mergedTargetIds, srcStep.rxpbq.targetQuestId)
                    combined.rxpbq.stagesByQuest[srcStep.rxpbq.questId] = srcStep.rxpbq.stage

                    for _, el in ipairs(srcStep.elements or {}) do
                        if el.rxpbqNote then
                            noteLines[#noteLines + 1] = el
                        elseif (el.tag == "goto" or el.tag == "groundgoto") and el.wx and el.wy then
                            local isSameSpot = lastGotoCoord and (addon.Adapter:WorldDistance(
                                lastGotoCoord.wx, lastGotoCoord.wy, lastGotoCoord.instance,
                                el.wx, el.wy, el.instance
                            ) <= 8)
                            if not isSameSpot then
                                lastGotoCoord = el
                                el.step = combined
                                tinsert(combined.elements, el)
                            end
                        elseif el.textOnly and el.text and not el.tag then
                            if not seenDialogue[el.text] then
                                seenDialogue[el.text] = true
                                el.step = combined
                                tinsert(combined.elements, el)
                            end
                        else
                            el.step = combined
                            tinsert(combined.elements, el)
                        end
                    end
                end

                -- Each distinct chain keeps its own hover/click target, even
                -- when several quest actions share the same hub stop.
                local seenChains = {}
                for _, note in ipairs(noteLines) do
                    local key = note.rxpbqChainQuestId or note.text
                    if not seenChains[key] then
                        seenChains[key] = true
                        note.step = combined
                        tinsert(combined.elements, note)
                    end
                end

                tinsert(merged, combined)
            end

            i = j
        end
    end

    return merged
end
