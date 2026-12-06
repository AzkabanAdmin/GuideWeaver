local addonName, addon = ...
addon = _G.RXPBestQuest or addon

local ipairs, type, tostring = ipairs, type, tostring
local tinsert = table.insert
local math_max, math_min = math.max, math.min

--------------------------------------------------------------------------------
-- Injector
-- Non-destructively hooks `rxp.ProcessGuideTable` with `xpcall` fault isolation.
-- Evaluates candidate chains, handles Auto-Inject vs. Prompt modes, attaches
-- non-blocking heads-up warnings for `RECOMMENDED_SKIP` important chains, and
-- splices synthesized steps into the runtime `currentGuide.steps` array.
--------------------------------------------------------------------------------
local Injector = {}
addon.Injector = Injector

addon.lastReport = nil
local lastAlertedGuideKey = nil

local function ResolveActiveStepIndex(rxp, guide)
    if not rxp or type(rxp.GetGuideProgress) ~= "function" then
        return 1
    end
    local ok, savedStep, savedStepId = pcall(rxp.GetGuideProgress, guide)
    if not ok then
        return 1
    end
    if savedStepId and type(guide.steps) == "table" then
        for idx, step in ipairs(guide.steps) do
            if step.stepId == savedStepId then
                return idx
            end
        end
    end
    local nSteps = (guide.steps and #guide.steps) or 1
    return math_max(1, math_min(tonumber(savedStep) or 1, nSteps))
end

local function AppendInlineAlertToStep(rxp, guide, targetStep, alertText)
    if not (rxp and targetStep and type(targetStep.elements) == "table" and alertText) then
        return
    end
    local fullText = "|TInterface/DialogFrame/UI-Dialog-Icon-AlertNew:13:13:0:0|t " .. alertText
    for _, el in ipairs(targetStep.elements) do
        if el.rxpbqAlert and el.text == fullText then
            return
        end
    end
    local alertEl = {
        text = fullText,
        textOnly = true,
        hideTooltip = false, -- Visible in BOTH Current Step and scrollable Step List!
        step = targetStep,
        rxpbqAlert = true,
    }
    if rxp.settings and type(rxp.settings.ReplaceColors) == "function" then
        pcall(rxp.settings.ReplaceColors, alertEl)
    end
    tinsert(targetStep.elements, alertEl)
end

function Injector:IsApprovedInPromptMode(guideKey, targetQuestId)
    local char = addon.charDb and addon.charDb.char
    if not char or not guideKey or not targetQuestId then return false end
    return char.approvedGuides and char.approvedGuides[guideKey] and char.approvedGuides[guideKey][targetQuestId] or false
end

function addon:ApprovePromptCandidate(guideKey, targetQuestId)
    local char = self.charDb and self.charDb.char
    if not char or not guideKey or not targetQuestId then return end
    char.approvedGuides = char.approvedGuides or {}
    char.approvedGuides[guideKey] = char.approvedGuides[guideKey] or {}
    char.approvedGuides[guideKey][targetQuestId] = true
    self:RequestGuideReload()
end

function addon:ApproveAllPromptCandidates()
    local report = self.lastReport
    local char = self.charDb and self.charDb.char
    if not (report and report.guideKey and char) then return end
    char.approvedGuides = char.approvedGuides or {}
    char.approvedGuides[report.guideKey] = char.approvedGuides[report.guideKey] or {}

    local count = 0
    for _, cand in ipairs(report.candidates or {}) do
        if cand.decision == "PENDING_PROMPT" then
            char.approvedGuides[report.guideKey][cand.targetQuestId] = true
            count = count + 1
        end
    end
    if count > 0 then
        self:RequestGuideReload()
    end
end

function Injector:ProcessRuntimeGuide(processedGuide)
    if not processedGuide or processedGuide.empty or type(processedGuide.steps) ~= "table" or #processedGuide.steps == 0 then
        return processedGuide
    end

    local profile = addon.db and addon.db.profile or addon.DEFAULTS.profile
    if not profile.enabled then
        addon.lastReport = {
            guideKey = processedGuide.key,
            guideName = processedGuide.displayname or processedGuide.name,
            candidates = {},
            injectedCount = 0,
            injectedStepCount = 0,
            pendingCount = 0,
            importantSkipCount = 0,
            skippedCount = 0,
        }
        if addon.RefreshUI then
            addon:SafeCall("RefreshUI", addon.RefreshUI, addon)
        end
        return processedGuide
    end

    if not addon.Adapter:IsReady() then
        return processedGuide
    end

    -- Kick off background reverse chain / quest reward indexing if not yet built
    if addon.PayoffAnalyzer then
        addon:SafeCall("EnsureReverseIndex", addon.PayoffAnalyzer.EnsureReverseIndex, addon.PayoffAnalyzer)
    end

    local rxp = addon.Adapter.rxp
    local startStep = ResolveActiveStepIndex(rxp, processedGuide)
    local stepCoords = addon.RoutePlanner:BuildStepCoordinateMap(processedGuide)
    local logProfile = addon.RoutePlanner:BuildQuestLogProfile(processedGuide, startStep)
    local candidates = addon.ChainResolver:AnalyzeGuide(processedGuide, startStep, stepCoords)
    local isStockPreview = addon.previewStockMode and true or false

    -- Bucket approved steps by insertion slot `1 .. #steps + 1`
    local slotInsertions = {}
    local injectedCount = 0
    local injectedStepCount = 0
    local previewHeldCount = 0
    local pendingCount = 0
    local importantSkipCount = 0
    local skippedCount = 0
    local guideKey = processedGuide.key or ((processedGuide.group or "") .. "|" .. (processedGuide.name or ""))

    for _, cand in ipairs(candidates) do
        addon.RoutePlanner:PlanChain(cand, processedGuide, startStep, stepCoords, logProfile)
        addon.WorthEvaluator:Evaluate(cand)

        if cand.inject then
            if profile.injectionMode == "prompt"
                and cand.decision ~= "FORCED"
                and not self:IsApprovedInPromptMode(guideKey, cand.targetQuestId)
            then
                cand.decision = "PENDING_PROMPT"
                cand.inject = false
                pendingCount = pendingCount + 1
            elseif isStockPreview then
                cand.previewSuppressed = true
                cand.inject = false
                previewHeldCount = previewHeldCount + 1
            else
                local chainStepTotal = 0
                local firstInsertedSlot = nil
                for _, task in ipairs(cand.tasks) do
                    local synthSteps = addon.StepSynthesizer:SynthesizeStepsForTask(task, cand, processedGuide)
                    local slot = task.assignedSlot or startStep
                    if #synthSteps > 0 then
                        slotInsertions[slot] = slotInsertions[slot] or {}
                        for _, st in ipairs(synthSteps) do
                            tinsert(slotInsertions[slot], st)
                            chainStepTotal = chainStepTotal + 1
                            injectedStepCount = injectedStepCount + 1
                        end
                        firstInsertedSlot = firstInsertedSlot or slot
                    end
                end
                cand.injectedSteps = chainStepTotal
                cand.firstSlot = firstInsertedSlot
                if chainStepTotal > 0 then
                    injectedCount = injectedCount + 1
                    addon.RoutePlanner:CommitQuestLogLoad(cand, logProfile)
                end
            end
        elseif cand.decision == "RECOMMENDED_SKIP" then
            importantSkipCount = importantSkipCount + 1
            if not isStockPreview and profile.inlineImportantSkipNote ~= false and not cand.isLookahead and cand.alertNote then
                local stepIdx = math_max(1, math_min(cand.deadlineStep or #processedGuide.steps, #processedGuide.steps))
                AppendInlineAlertToStep(rxp, processedGuide, processedGuide.steps[stepIdx], cand.alertNote)
            end
        else
            skippedCount = skippedCount + 1
        end
    end

    -- Rebuild `processedGuide.steps` in a single linear pass if any steps were injected
    if injectedStepCount > 0 then
        local origSteps = processedGuide.steps
        local origLen = #origSteps
        local mergedSteps = {}

        for s = 1, origLen do
            if slotInsertions[s] then
                for _, injStep in ipairs(slotInsertions[s]) do
                    tinsert(mergedSteps, injStep)
                end
            end
            tinsert(mergedSteps, origSteps[s])
        end
        if slotInsertions[origLen + 1] then
            for _, injStep in ipairs(slotInsertions[origLen + 1]) do
                tinsert(mergedSteps, injStep)
            end
        end

        processedGuide.steps = mergedSteps
    end

    addon.lastReport = {
        guideKey = guideKey,
        guideName = processedGuide.displayname or processedGuide.name,
        candidates = candidates,
        injectedCount = injectedCount,
        injectedStepCount = injectedStepCount,
        previewHeldCount = previewHeldCount,
        isStockPreview = isStockPreview,
        pendingCount = pendingCount,
        importantSkipCount = importantSkipCount,
        skippedCount = skippedCount,
        questLogCount = logProfile and logProfile.baseCount or 0,
        questLogPeak = logProfile and logProfile.peakLoad or 0,
        questLogMax = logProfile and logProfile.maxSlots or 20,
    }

    -- One-line chat heads-up when an important chain is skipped due to distance (once per guide switch)
    if importantSkipCount > 0 and profile.chatAlertImportantSkips ~= false and lastAlertedGuideKey ~= guideKey then
        lastAlertedGuideKey = guideKey
        addon:Notify("|cffffaa33Heads up:|r %d far prerequisite chain%s in |cffffd100%s|r %s recommended to skip, which also skips follow-up chains/rewards ahead. Click the RXP badge or type |cff00ccff/rxpbq|r to inspect or Force Inject.",
            importantSkipCount,
            importantSkipCount == 1 and "" or "s",
            tostring(processedGuide.displayname or processedGuide.name),
            importantSkipCount == 1 and "is" or "are")
    elseif profile.chatNotifications and (injectedCount > 0 or pendingCount > 0) then
        if pendingCount > 0 then
            addon:Notify("%d worthwhile prerequisite chain(s) ready to review (/rxpbq).", pendingCount)
        else
            addon:Notify("Wove %d missing quest chain(s) (%d step%s) into %s.",
                injectedCount, injectedStepCount, injectedStepCount == 1 and "" or "s",
                tostring(processedGuide.displayname or processedGuide.name))
        end
    end

    if addon.RefreshUI then
        addon:SafeCall("RefreshUI", addon.RefreshUI, addon)
    end

    return processedGuide
end

function addon:InstallInjectorHook()
    if self.hookInstalled then return end
    local rxp = self.Adapter and self.Adapter.rxp
    if not rxp or type(rxp.ProcessGuideTable) ~= "function" then
        return
    end

    local origProcessGuideTable = rxp.ProcessGuideTable
    self.origProcessGuideTable = origProcessGuideTable

    rxp.ProcessGuideTable = function(guide)
        local processed = origProcessGuideTable(guide)
        if not processed or processed.empty then
            return processed
        end
        local ok, augmented = self:SafeCall("ProcessRuntimeGuide", Injector.ProcessRuntimeGuide, Injector, processed)
        if ok and type(augmented) == "table" then
            return augmented
        end
        return processed
    end

    if self.RegisterEvent then
        self:RegisterEvent("PLAYER_REGEN_ENABLED", function()
            if self.reloadAfterCombat then
                self.reloadAfterCombat = false
                self:RequestGuideReload()
            end
        end)
        self:RegisterEvent("PLAYER_LEVEL_UP", function()
            self.Adapter:InvalidateCache()
        end)
    end

    self.hookInstalled = true
    self:Debug("Installed fail-safe hook on RXPGuides.ProcessGuideTable.")
end
