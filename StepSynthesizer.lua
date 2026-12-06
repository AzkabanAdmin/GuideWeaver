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
function StepSynthesizer:ComputeDeterministicStepId(questId, stage, subIdx)
    return 0x40000000 + ((questId or 0) * 16) + (STAGE_OFFSET[stage] or 0) + (subIdx or 0)
end

local WOVEN_ICON = "|TInterface/FriendsFrame/UI-FriendsFrame-Link:13:13:0:0|t"
local WOVEN_STEP_TITLE = WOVEN_ICON .. " |cff55ddffWoven Step|r"

local function BuildSubtleStepNote(task, candidate)
    if candidate.isBreadcrumb and candidate.unlocksQuestName then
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

local function AppendVisibleNoteElement(step, noteLine)
    if not noteLine then return end
    tinsert(step.elements, {
        text = noteLine,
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

    for _, line in ipairs(lines) do
        if line and line ~= "" then
            pcall(rxp.ParseLine, line, step, rxp.functions)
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
end

local function BuildStepFromAuthoredTemplate(rxp, tmpl, step, noteLine, guide)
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

    AppendVisibleNoteElement(step, noteLine)
end

local function FormatGotoLine(loc)
    if not (loc and loc.uiMapId and loc.x and loc.y) then
        return nil
    end
    return fmt(".goto %s,%.2f,%.2f", tostring(loc.uiMapId), loc.x, loc.y)
end

function StepSynthesizer:SynthesizeStepsForTask(task, candidate, guide)
    local rxp = addon.Adapter and addon.Adapter.rxp
    if not rxp or type(rxp.ParseLine) ~= "function" then
        return {}
    end

    local profile = addon.db and addon.db.profile or addon.DEFAULTS.profile
    local noteLine = profile.showStepNote and BuildSubtleStepNote(task, candidate) or nil
    local results = {}

    -- 1. Try RXP-authored step template first
    local authored = addon.GuideStepIndex and addon.GuideStepIndex:GetAuthoredStages(task.questId, guide and guide.group)
    if authored then
        if task.stage == "accept" and authored.accept then
            local step = {
                title = profile.showStepNote and WOVEN_STEP_TITLE or nil,
                elements = {},
                stepId = self:ComputeDeterministicStepId(task.questId, "accept", 0),
                rxpbq = { questId = task.questId, targetQuestId = candidate.targetQuestId, stage = "accept" },
            }
            BuildStepFromAuthoredTemplate(rxp, authored.accept, step, noteLine, guide)
            if #step.elements > 0 then
                return { step }
            end
        elseif task.stage == "turnin" and authored.turnin then
            local step = {
                title = profile.showStepNote and WOVEN_STEP_TITLE or nil,
                elements = {},
                stepId = self:ComputeDeterministicStepId(task.questId, "turnin", 0),
                rxpbq = { questId = task.questId, targetQuestId = candidate.targetQuestId, stage = "turnin" },
            }
            BuildStepFromAuthoredTemplate(rxp, authored.turnin, step, noteLine, guide)
            if #step.elements > 0 then
                return { step }
            end
        elseif task.stage == "complete" and authored.complete and #authored.complete > 0 then
            for subIdx, tmpl in ipairs(authored.complete) do
                local step = {
                    title = profile.showStepNote and WOVEN_STEP_TITLE or nil,
                    elements = {},
                    stepId = self:ComputeDeterministicStepId(task.questId, "complete", subIdx - 1),
                    rxpbq = { questId = task.questId, targetQuestId = candidate.targetQuestId, stage = "complete" },
                }
                BuildStepFromAuthoredTemplate(rxp, tmpl, step, (subIdx == 1) and noteLine or nil, guide)
                if #step.elements > 0 then
                    tinsert(results, step)
                end
            end
            if #results > 0 then
                return results
            end
        end
    end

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
        title = profile.showStepNote and WOVEN_STEP_TITLE or nil,
        elements = {},
        stepId = self:ComputeDeterministicStepId(task.questId, task.stage, 0),
        rxpbq = {
            questId = task.questId,
            targetQuestId = candidate.targetQuestId,
            stage = task.stage,
        },
    }
    CompileDslLinesToStep(rxp, guide, lines, step)
    AppendVisibleNoteElement(step, noteLine)

    if #step.elements > 0 then
        tinsert(results, step)
    end

    return results
end
