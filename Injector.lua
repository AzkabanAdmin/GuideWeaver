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

local function StepContainsQuest(step, qid)
    if not (step and step.rxpbq and qid) then return false end
    if step.rxpbq.questId == qid then return true end
    if type(step.rxpbq.mergedQuestIds) == "table" then
        for _, id in ipairs(step.rxpbq.mergedQuestIds) do
            if id == qid then return true end
        end
    end
    return false
end
addon.StepContainsQuest = StepContainsQuest

local function ResolveActiveStepIndex(rxp, guide)
    if not rxp or type(rxp.GetGuideProgress) ~= "function" then
        return 1
    end
    local ok, savedStep, savedStepId = pcall(rxp.GetGuideProgress, guide)
    if not ok then
        return 1
    end
    local char = addon.charDb and addon.charDb.char
    local progress = char and char.weaveProgress and char.weaveProgress[addon.Reliability:GuideKey(guide)]
    if progress and savedStepId == progress.stepId then
        local index = addon.Reliability:ResolveAnchor(progress.anchor, guide)
        if index then return index end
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

function Injector:StageCandidate(cand, guide, startStep, usedIds)
    if cand.routeBlocked or cand.questLogBlocked then
        return nil, cand.routeBlocked and "no_safe_slot" or "quest_log_full"
    end
    local staged, ids, previousSlot = {}, {}, startStep
    for _, task in ipairs(cand.tasks or {}) do
        local slot = task.assignedSlot
        if not slot or slot < previousSlot or slot > (task.maxStep or cand.deadlineStep or #guide.steps+1)
            or slot < startStep or slot > #guide.steps+1
            or (slot > 1 and guide.steps[slot-1] and guide.steps[slot-1].completewith == "next") then
            return nil, "no_safe_slot", task.questId
        end
        local ok, steps, code = addon:SafeCall("SynthesizeQuestStage", addon.StepSynthesizer.SynthesizeStepsForTask,
            addon.StepSynthesizer, task, cand, guide)
        if not ok then return nil, "parser_failed", task.questId end
        local valid, validationCode = addon.StepSynthesizer:ValidateTaskSteps(task, steps)
        if not valid then return nil, code or validationCode, task.questId end
        for _, step in ipairs(steps) do
            if not step.stepId or ids[step.stepId] or (usedIds and usedIds[step.stepId]) then
                return nil, "duplicate_step_id", task.questId
            end
            ids[step.stepId] = true
            staged[#staged+1] = {slot=slot, step=step}
        end
        previousSlot = slot
    end
    if #staged == 0 then return nil, "synthesis_failed" end
    local steps = {}
    for _, item in ipairs(staged) do steps[#steps+1] = item.step end
    local fallback = addon.Reliability:CaptureAnchor(guide, math.min(cand.deadlineStep or startStep, #guide.steps))
    if not addon.Reliability:CheckLegacyProgress(steps, guide, fallback) then return nil, "legacy_progress_ambiguous", cand.targetQuestId end
    return staged
end

function Injector:ProcessRuntimeGuide(processedGuide)
    if not processedGuide or processedGuide.empty or type(processedGuide.steps) ~= "table" or #processedGuide.steps == 0 then
        return processedGuide
    end

    local R = addon.Reliability
    R:ObserveGuide(processedGuide)
    addon.routeScanPending = nil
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
    local nativeStartId = processedGuide.steps[startStep] and processedGuide.steps[startStep].stepId
    local _, savedProgressId = rxp.GetGuideProgress(processedGuide)
    local savedWasSynthetic = false
    if savedProgressId then
        local matchesOriginal = false
        for _, step in ipairs(processedGuide.steps) do if step.stepId == savedProgressId then matchesOriginal = true end end
        savedWasSynthetic = not matchesOriginal
    end
    local firstRecoveryId
    -- A mid-guide jump into the second half of a protected pair must recover
    -- before the pair, rather than splitting it or silently dropping recovery.
    while startStep > 1 and processedGuide.steps[startStep-1].completewith == "next" do startStep = startStep - 1 end
    local stepCoords = addon.RoutePlanner:BuildStepCoordinateMap(processedGuide)
    local logProfile = addon.RoutePlanner:BuildQuestLogProfile(processedGuide, startStep)
    local isStockPreview = addon.previewStockMode and true or false
    local guideKey = processedGuide.key or ((processedGuide.group or "") .. "|" .. (processedGuide.name or ""))

    -- 0A. Active Interim Chapter Bridge Mode ("Move On Cleanly" route)
    if not isStockPreview and addon.ChapterBridge and addon.ChapterBridge:GetActiveBridge() then
        local okBr, bridgeStepsList, firstBridgeIdx = addon:SafeCall(
            "BuildBridgeGuideSteps",
            addon.ChapterBridge.BuildBridgeGuideSteps,
            addon.ChapterBridge,
            processedGuide,
            startStep,
            stepCoords
        )
        if okBr and type(bridgeStepsList) == "table" and #bridgeStepsList > 0 then
            processedGuide.steps = bridgeStepsList
            addon.lastReport = {
                guideKey = guideKey,
                guideName = processedGuide.displayname or processedGuide.name,
                candidates = {},
                injectedCount = 0,
                injectedStepCount = 0,
                activeBridge = addon.ChapterBridge:GetActiveBridge(),
                isStockPreview = false,
                pendingCount = 0,
                importantSkipCount = 0,
                skippedCount = 0,
                questLogCount = logProfile and logProfile.baseCount or 0,
                questLogPeak = logProfile and logProfile.baseCount or 0,
                questLogMax = logProfile and logProfile.maxSlots or 20,
            }
            if addon.ChapterBridge.jumpToBridgeStart and firstBridgeIdx and type(rxp.SetStep) == "function" then
                addon.ChapterBridge.jumpToBridgeStart = nil
                R:ScheduleJump(processedGuide, firstBridgeIdx)
            end
            R:RestoreWovenProgress(processedGuide)
            R:ApplyPendingRestore(processedGuide)
            if addon.RefreshUI then
                addon:SafeCall("RefreshUI", addon.RefreshUI, addon)
            end
            return processedGuide
        end
    end

    -- Bucket approved steps by insertion slot `1 .. #steps + 1`
    local slotInsertions = {}
    local excursionQuestSet = {}
    local excursionStepCount = 0

    -- 0. Splice active Power-Spike Excursion (`Go Now ↩`) + Optimal Return if running!
    if not isStockPreview and addon.ExcursionManager then
        local okExc, excSlot, excSteps = addon:SafeCall(
            "BuildActiveExcursionSteps",
            addon.ExcursionManager.BuildActiveExcursionSteps,
            addon.ExcursionManager,
            processedGuide,
            startStep,
            stepCoords
        )
        if okExc and excSlot and type(excSteps) == "table" and #excSteps > 0 then
            slotInsertions[excSlot] = slotInsertions[excSlot] or {}
            for _, st in ipairs(excSteps) do
                tinsert(slotInsertions[excSlot], st)
                excursionStepCount = excursionStepCount + 1
                if st.rxpbq and st.rxpbq.questId then
                    excursionQuestSet[st.rxpbq.questId] = true
                end
            end
        end
    end

    local candidates, issues = addon.ChainResolver:AnalyzeGuide(processedGuide, startStep, stepCoords)
    issues = issues or {}
    for _, issue in ipairs(R.actionIssues or {}) do issues[#issues+1] = issue end
    local committedStages, usedStepIds = {}, {}
    for _, st in ipairs(processedGuide.steps) do if st.stepId then usedStepIds[st.stepId] = true end end
    local injectedCount = 0
    local injectedStepCount = 0
    local previewHeldCount = 0
    local pendingCount = 0
    local importantSkipCount = 0
    local skippedCount = 0

    for _, cand in ipairs(candidates) do
        local remaining, sharedOwners = {}, {}
        for _, task in ipairs(cand.tasks or {}) do
            local key = task.questId .. ":" .. task.stage
            local committed = committedStages[key]
            if committed and committed.slot <= (task.maxStep or cand.deadlineStep or #processedGuide.steps + 1) then
                sharedOwners[committed.owner] = true
            else
                remaining[#remaining+1] = task
            end
        end
        cand.tasks = remaining
        cand.sharedOwners = sharedOwners
        local ignoredQuest
        for _, task in ipairs(cand.tasks or {}) do
            if addon:GetQuestOverride(task.questId) == "ignore" then ignoredQuest = task.questId break end
        end
        if ignoredQuest then
            cand.decision, cand.inject = "IGNORED", false
            cand.reasonCode, cand.reason = "manually_ignored", "A quest in this chain was dismissed for this character. Restore it to resume weaving."
        elseif excursionQuestSet[cand.targetQuestId] then
            cand.decision = "FORCED"
            cand.inject = false
            cand.reason = "Active in current Excursion"
        elseif #cand.tasks == 0 then
            cand.decision, cand.inject, cand.sharedCovered = "INJECT", false, true
            cand.reasonCode, cand.reason = "already_covered", "Covered by another validated woven chain"
        else
            addon.RoutePlanner:PlanChain(cand, processedGuide, startStep, stepCoords, logProfile)
            addon.WorthEvaluator:Evaluate(cand)
        end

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
                local staged, code, failedQuest = self:StageCandidate(cand, processedGuide, startStep, usedStepIds)
                if staged then
                    cand.injectedSteps = #staged
                    for _, item in ipairs(staged) do
                        local slot, st = item.slot, item.step
                        slotInsertions[slot] = slotInsertions[slot] or {}
                        tinsert(slotInsertions[slot], st)
                        usedStepIds[st.stepId] = true
                        cand.firstSlot = cand.firstSlot or slot
                        if (cand.blocksGuide or cand.isCompletedTurnin) and slot <= startStep and not firstRecoveryId then firstRecoveryId = st.stepId end
                        injectedStepCount = injectedStepCount + 1
                    end
                    for _, task in ipairs(cand.tasks) do
                        committedStages[task.questId .. ":" .. task.stage] = {slot=task.assignedSlot, owner=cand}
                    end
                    injectedCount = injectedCount + 1
                    addon.RoutePlanner:CommitQuestLogLoad(cand, logProfile)
                    cand.reasonCode = "woven"
                else
                    cand.inject, cand.decision, cand.injectedSteps = false, "UNRESOLVED", 0
                    cand.reasonCode, cand.failureStage, cand.blockingQuestId = code or "synthesis_failed", "synthesis", failedQuest
                    cand.reason = R:Reason(cand.reasonCode)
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
        if cand.decision == "UNRESOLVED" then
            cand.failureStage = cand.failureStage or "route_planning"
            issues[#issues+1] = cand
        end
        if cand.sharedCovered or (cand.injectedSteps and cand.injectedSteps > 0) then
            for owner in pairs(sharedOwners) do
                owner.neededBy = owner.neededBy or {}
                for _, target in ipairs(cand.neededBy or {}) do
                    local found = false
                    for _, prior in ipairs(owner.neededBy) do if prior.questId == target.questId then found = true end end
                    if not found then owner.neededBy[#owner.neededBy+1] = target end
                end
            end
        end
        cand.reasonCode = cand.reasonCode or cand.decision:lower()
        cand.explanation = R:Describe(cand)
    end
    for _, c in ipairs(candidates) do c.explanation = R:Describe(c) end

    -- Consolidate same-hub `accept`/`turnin` steps per slot and rebuild `processedGuide.steps`
    if injectedStepCount > 0 or excursionStepCount > 0 then
        local origSteps = processedGuide.steps
        local origLen = #origSteps
        local mergedSteps = {}
        local actualWovenSteps = 0

        for s = 1, origLen + 1 do
            if slotInsertions[s] then
                slotInsertions[s] = addon.StepSynthesizer:MergeSameHubSteps(slotInsertions[s])
                for _, injStep in ipairs(slotInsertions[s]) do
                    tinsert(mergedSteps, injStep)
                    if not injStep.rxpbqExcursion then
                        actualWovenSteps = actualWovenSteps + 1
                    end
                end
            end
            if s <= origLen then
                tinsert(mergedSteps, origSteps[s])
            end
        end

        injectedStepCount = actualWovenSteps
        processedGuide.steps = mergedSteps
    end

    -- Check for newly available Class Quest / Power-Spike milestone prompt
    if addon.ExcursionManager then
        local leveledTo = addon.lastLevelUpLevel
        addon.lastLevelUpLevel = nil
        local currentSched = addon.ChainResolver:BuildGuideQuestSchedule(processedGuide, startStep, false, 0)
        addon:SafeCall(
            "CheckForMilestonePrompt",
            addon.ExcursionManager.CheckForMilestonePrompt,
            addon.ExcursionManager,
            processedGuide,
            startStep,
            stepCoords,
            currentSched,
            leveledTo
        )
    end

    -- Check for Outleveled Chapter Bridge prompt
    if addon.ChapterBridge then
        addon:SafeCall(
            "CheckForOutlevelPrompt",
            addon.ChapterBridge.CheckForOutlevelPrompt,
            addon.ChapterBridge,
            processedGuide,
            startStep,
            stepCoords
        )
    end

    -- Post-reload step focus jump for Excursion / Bridge start or cancel
    local restoreBridgeId = addon.ChapterBridge and addon.ChapterBridge.restoreBridgeAnchorId or nil
    if addon.ChapterBridge then addon.ChapterBridge.restoreBridgeAnchorId = nil end

    if (addon.ExcursionManager and (addon.ExcursionManager.jumpToExcursionStart or addon.ExcursionManager.restoreAnchorStepId)) or restoreBridgeId then
        local jumpExcursion = addon.ExcursionManager and addon.ExcursionManager.jumpToExcursionStart
        local restoreId = (addon.ExcursionManager and addon.ExcursionManager.restoreAnchorStepId) or restoreBridgeId
        if addon.ExcursionManager then
            addon.ExcursionManager.jumpToExcursionStart = nil
            addon.ExcursionManager.restoreAnchorStepId = nil
        end

        local targetStepIndex = nil
        for idx, st in ipairs(processedGuide.steps) do
            if jumpExcursion and st.rxpbqExcursion then
                targetStepIndex = idx
                break
            elseif restoreId and st.stepId == restoreId then
                targetStepIndex = idx
                break
            end
        end

        if targetStepIndex and type(rxp.SetStep) == "function" then
            R:ScheduleJump(processedGuide, targetStepIndex)
        end
    end

    addon.lastReport = {
        guideKey = guideKey,
        guideName = processedGuide.displayname or processedGuide.name,
        candidates = candidates,
        issues = issues,
        covered = addon.ChainResolver.lastCovered,
        injectedCount = injectedCount,
        injectedStepCount = injectedStepCount,
        excursionStepCount = excursionStepCount,
        activeExcursion = addon.ExcursionManager and addon.ExcursionManager:GetActiveExcursion() or nil,
        previewHeldCount = previewHeldCount,
        isStockPreview = isStockPreview,
        pendingCount = pendingCount,
        importantSkipCount = importantSkipCount,
        skippedCount = skippedCount,
        questLogCount = logProfile and logProfile.baseCount or 0,
        questLogPeak = logProfile and logProfile.peakLoad or 0,
        questLogMax = logProfile and logProfile.maxSlots or 20,
    }
    -- RestedXP normally restores the original step ID after processing. On a
    -- fresh chapter entry that would skip required insertions before step 1.
    if firstRecoveryId and not savedWasSynthetic and not isStockPreview and not R.pendingRestore then
        for index, st in ipairs(processedGuide.steps) do
            if R:StepHasIdentity(st, firstRecoveryId) then R:ScheduleJump(processedGuide, index) break end
            if st.stepId == nativeStartId then break end
        end
    end
    R:RestoreWovenProgress(processedGuide)
    R:ApplyPendingRestore(processedGuide)

    -- Notify only about visible current-route decisions, matching the drawer.
    local attentionCount = addon.GetGuideCardGroups and #addon:GetGuideCardGroups(addon.lastReport).attention or importantSkipCount
    if attentionCount > 0 and profile.chatAlertImportantSkips ~= false and lastAlertedGuideKey ~= guideKey then
        lastAlertedGuideKey = guideKey
        addon:Notify("%d current-route item(s) need review in %s. Open /gw for the reason and Review / dismiss controls.",
            attentionCount, tostring(processedGuide.displayname or processedGuide.name))
    elseif profile.chatNotifications and (injectedCount > 0 or pendingCount > 0) then
        if pendingCount > 0 then
            addon:Notify("%d worthwhile prerequisite chain(s) ready to review (/gw).", pendingCount)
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

-- Routine events only read the live quest flags for already-known candidates.
-- They never parse guides, traverse chains, build catalogs or synthesize steps.
function addon:RefreshLightweightState()
    local started = _G.debugprofilestop and _G.debugprofilestop()
    local stats = self.refreshStats or {lightCount=0, fullCount=0}
    self.refreshStats = stats
    stats.lightCount = stats.lightCount + 1
    self.routeScanPending = true
    local report, states = self.lastReport, {}
    local function state(id)
        if not id then return {} end
        if not states[id] then
            local active = self.Adapter:IsOnQuest(id)
            states[id] = {active=active, ready=active and self.Adapter:IsQuestComplete(id), turnedIn=self.Adapter:IsQuestTurnedIn(id)}
        end
        return states[id]
    end
    local function update(candidate)
        local done = state(candidate.targetQuestId).turnedIn
        if not done and candidate.inject and #(candidate.tasks or {}) > 0 then
            done = true
            for _, task in ipairs(candidate.tasks) do
                local live = state(task.questId)
                local finished = live.turnedIn or (task.stage == "accept" and live.active)
                    or (task.stage == "complete" and live.ready)
                if not finished then done=false break end
            end
        end
        candidate.liveCompleted = done and true or false
    end
    if report then
        local count = 0
        for _, candidate in ipairs(report.candidates or {}) do
            update(candidate)
            if candidate.inject and not candidate.liveCompleted then count=count+1 end
        end
        for _, issue in ipairs(report.issues or {}) do update(issue) end
        report.liveInjectedCount = count
        report.questLogCount = self.Adapter:GetActiveQuestLogCount()
    end
    if self.RefreshUI then self:SafeCall("RefreshQuestStatus", self.RefreshUI, self, true) end
    stats.lightMs = started and (_G.debugprofilestop() - started) or nil
end

function addon:InstallInjectorHook()
    if self.hookInstalled then return end
    local rxp = self.Adapter and self.Adapter.rxp
    if not rxp or type(rxp.ProcessGuideTable) ~= "function" then
        return
    end

    local origProcessGuideTable = rxp.ProcessGuideTable
    self.Reliability:InstallProgressHook()
    self.Reliability:InstallManualSkipHook()
    -- RXP also processes guides for quest-log previews. Those calls must not
    -- run GuideWeaver discovery or overwrite the active route report.
    if type(rxp.LoadGuide) == "function" then
        local original_load = rxp.LoadGuide
        rxp.LoadGuide = function(...)
            local previous, previous_pending = self.loadingRuntimeGuide, self.runtimeProcessPending
            self.loadingRuntimeGuide = true
            self.runtimeProcessPending = true
            local ok, r1, r2, r3 = self:SafeCall("LoadRestedXPGuide", original_load, ...)
            self.loadingRuntimeGuide, self.runtimeProcessPending = previous, previous_pending
            if ok then return r1, r2, r3 end
        end
        self.runtimeLoadHookInstalled = true
    end
    rxp.ProcessGuideTable = function(guide)
        local started = _G.debugprofilestop and _G.debugprofilestop()
        local processed = origProcessGuideTable(guide)
        if not processed or processed.empty then
            return processed
        end
        if self.runtimeLoadHookInstalled then
            if not self.loadingRuntimeGuide or not self.runtimeProcessPending then return processed end
            -- Only the loaded guide is augmented. LoadGuide can subsequently
            -- process several other guides while building its quest-log preview.
            self.runtimeProcessPending = nil
        end
        self.indexWorkUntil = (_G.GetTime and _G.GetTime() or 0) + 5
        local ok, augmented = self:SafeCall("ProcessRuntimeGuide", Injector.ProcessRuntimeGuide, Injector, processed)
        local stats = self.refreshStats or {lightCount=0, fullCount=0}
        self.refreshStats = stats
        stats.fullCount = stats.fullCount + 1
        stats.fullMs = started and (_G.debugprofilestop() - started) or nil
        if ok and type(augmented) == "table" then
            return augmented
        end
        return processed
    end

    if self.RegisterEvent then
        local function OnQuestChanged()
            self:RequestAutomaticScan("Quest accepted, removed or turned in")
        end
        self:RegisterEvent("QUEST_ACCEPTED", OnQuestChanged)
        self:RegisterEvent("QUEST_REMOVED", OnQuestChanged)
        self:RegisterEvent("QUEST_TURNED_IN", OnQuestChanged)
        self:RegisterEvent("QUEST_LOG_UPDATE", function() self:CheckQuestLogForChanges() end)
        for _, event in ipairs({"QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "QUEST_GREETING", "GOSSIP_SHOW"}) do
            self:RegisterEvent(event, function() self.questInteractionOpen = true end)
        end
        for _, event in ipairs({"QUEST_FINISHED", "GOSSIP_CLOSED"}) do
            self:RegisterEvent(event, function()
                self.questInteractionOpen = nil
                self:RequestAutomaticScan("Quest conversation finished")
            end)
        end
        self:RegisterEvent("PLAYER_ENTERING_WORLD", function() self:RequestAutomaticScan("Entered world", false, true) end)
        self:RegisterEvent("ZONE_CHANGED_NEW_AREA", function() self:RequestAutomaticScan("Zone changed", false, true) end)
        self:RegisterEvent("PLAYER_CONTROL_LOST", function()
            -- Taxi state can settle just after the control-loss event.
            if _G.C_Timer and _G.C_Timer.After then
                _G.C_Timer.After(0.1, function() self:CheckFlightForScan() end)
            else self:CheckFlightForScan() end
        end)
        self:RegisterEvent("BAG_UPDATE_DELAYED", function()
            self:RequestAutomaticScan("Inventory changed")
        end)

        self:RegisterEvent("PLAYER_REGEN_ENABLED", function()
            if self.reloadAfterCombat then
                self.reloadAfterCombat = false
                local current = self.Adapter and self.Adapter.rxp and self.Adapter.rxp.currentGuide
                if self.pendingReloadKey == self.Reliability:GuideKey(current) then self:RequestGuideReload() end
            elseif self.RefreshUI then
                self:SafeCall("RefreshUI", self.RefreshUI, self, true)
            end
            local jump = self.Reliability.deferredJump
            self.Reliability.deferredJump = nil
            if jump and jump.token == self.Reliability.generation then
                local current = self.Adapter.rxp.currentGuide
                if self.Reliability:GuideKey(current) == jump.guideKey then
                    for i, st in ipairs(current.steps or {}) do
                        if st.stepId == jump.stepId then self.Reliability:ScheduleJump(current, i) break end
                    end
                end
            end
        end)
        self:RegisterEvent("PLAYER_LEVEL_UP", function(_, newLevel)
            self.lastLevelUpLevel = tonumber(newLevel) or (self.Adapter and self.Adapter:GetPlayerLevel())
            self:RequestAutomaticScan("Level changed")
        end)
        self:RegisterEvent("GET_ITEM_INFO_RECEIVED", function()
            local hasOpenInspector = (self.drawerFrame and self.drawerFrame:IsShown())
                or (self.chainLootFrame and self.chainLootFrame:IsShown())
            if not hasOpenInspector or self.itemInfoRefreshScheduled then
                return
            end
            self.itemInfoRefreshScheduled = true
            local function doRefresh()
                self.itemInfoRefreshScheduled = false
                -- Item arrival must not rebuild every quest card or chain.
                -- Item tooltips read server stats directly when hovered.
                if self.RefreshUI then self:SafeCall("RefreshItemStatus", self.RefreshUI, self, true) end
            end
            if _G.C_Timer and _G.C_Timer.After then
                _G.C_Timer.After(0.15, doRefresh)
            else
                doRefresh()
            end
        end)
    end

    self.hookInstalled = true
    self:Debug("Installed fail-safe hook on RXPGuides.ProcessGuideTable.")
end
