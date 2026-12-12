local _, addon = ...
addon = _G.GuideWeaver or addon
local R = { generation = 0 }
addon.Reliability = R

local REASONS = {
    user_dismissed = "Dismissed for this character. Restore under Dismissed / Not added to include this requirement.",
    legacy_progress_ambiguous = "A previous build saved overlapping step IDs. Review the saved return point before continuing.",
    starter_item_missing = "Requires a quest-start item you do not have. Obtain it first; this pickup has not been woven.",
    required_detour_far = "A prerequisite needs a large or unreachable detour. Review it before changing chapters.",
    unknown_quest = "Questie has no data for a quest in this chain.",
    no_starter_location = "No usable pickup location or authored pickup step was found.",
    no_objective_location = "No usable objective location or authored objective step was found.",
    no_finisher_location = "No usable turn-in location or authored turn-in step was found.",
    max_depth_exceeded = "This chain exceeds your configured prerequisite depth.",
    cycle_detected = "The prerequisite data contains a loop.",
    unfulfillable_preQuestSingle = "None of the alternative prerequisite branches could be verified.",
    unfulfillable_preQuestGroup = "A required prerequisite could not be resolved.",
    no_safe_slot = "No safe insertion point exists before the guide needs this quest.",
    quest_log_full = "Quest Log near cap: the planned chain would exceed your reserved capacity.",
    synthesis_failed = "The complete chain could not be generated; no new steps were added.",
    parser_failed = "RestedXP could not compile a required instruction.",
    missing_quest_action = "A generated step has no usable quest action.",
    missing_quest_objective = "A required objective instruction is missing. The chain has not been added.",
    duplicate_step_id = "Generated steps have conflicting progress identities.",
}

function R:Reason(code)
    if REASONS[code] then return REASONS[code] end
    if tostring(code):find("ineligible_prereq_", 1, true) then
        return "A required quest is not available to this character (" .. tostring(code):sub(19) .. ")."
    end
    return "The chain could not be verified safely."
end

function R:GuideKey(guide)
    return guide and (guide.key or ((guide.group or "") .. "|" .. (guide.name or "")))
end

function R:StepHasIdentity(step, id)
    if not id or not step then return false end
    if step.stepId == id then return true end
    for _, alias in ipairs(step.rxpbq and step.rxpbq.mergedStepIds or {}) do if alias == id then return true end end
    return false
end

function R:InstallProgressHook()
    local rxp = addon.Adapter.rxp
    if self.progressHookInstalled or not rxp or type(rxp.SaveGuideProgress) ~= "function" then return end
    local original = rxp.SaveGuideProgress
    rxp.SaveGuideProgress = function(guide, index, id)
        local result = original(guide, index, id)
        addon:SafeCall("RememberWovenProgress", self.RememberProgress, self, guide, index, id)
        return result
    end
    self.progressHookInstalled = true
end

-- Bind through the public row binder: pooled V1/V2 rows may already hold the
-- original PostClick function by the time GuideWeaver loads.
function R:InstallManualSkipHook()
    local rxp = addon.Adapter.rxp
    if self.manualSkipHookInstalled or not rxp then return end
    local function hook_pool()
        local current = rxp.RXPFrame and rxp.RXPFrame.CurrentStepFrame
        for _, frame in ipairs(current and current.framePool or {}) do
            for _, row in ipairs(frame.elements or {}) do
                self:HookManualSkipButton(row.button)
                if addon.BindWovenNoteRow then addon:BindWovenNoteRow(row) end
            end
        end
    end
    if type(rxp.BindActiveStepElement) == "function" then
        local original = rxp.BindActiveStepElement
        rxp.BindActiveStepElement = function(frame, ...)
            local result = original(frame, ...)
            self:HookManualSkipButton(frame and frame.button)
            if addon.BindWovenNoteRow then addon:BindWovenNoteRow(frame) end
            return result
        end
    elseif type(rxp.SetStep) == "function" then
        -- Older RXP versions create/bind V1 rows inside SetStep itself.
        local original = rxp.SetStep
        rxp.SetStep = function(...)
            local result = original(...)
            hook_pool()
            return result
        end
    else return end
    hook_pool()
    self.manualSkipHookInstalled = true
end

function R:HookManualSkipButton(button)
    if not button or button.guideWeaverSkipHook or type(button.HookScript) ~= "function" then return end
    button.guideWeaverSkipHook = true
    button:HookScript("PreClick", function(clicked)
        local element = clicked:GetParent().element
        clicked.guideWeaverWasComplete = element and element.completed and true or false
    end)
    button:HookScript("PostClick", function(clicked)
        addon:SafeCall("RememberManualSkip", self.RememberManualSkip, self, clicked, clicked.guideWeaverWasComplete)
    end)
end

function R:RememberManualSkip(button, was_complete)
    local frame = button and button:GetParent()
    local element = frame and frame.element
    local step = element and element.step
    if was_complete == nil then was_complete = element and element.completed end
    if not element or element.optional or was_complete or not button:GetChecked()
        or not step or not step.rxpbq then return end
    -- A shared hub can contain unrelated quests. Only reject the quest whose
    -- action was checked, never every quest sharing its coordinates.
    local quest_id = tonumber(element.questId)
    local actions = {accept=true, complete=true, turnin=true, dailyturnin=true, turninmultiple=true}
    if not quest_id or not actions[element.tag] then return end
    local char = addon.charDb and addon.charDb.char
    local action = char and (step.rxpbqBridge and char.activeBridge or step.rxpbqExcursion and char.activeExcursion)
    if action then
        action.suspended = true
        self.notice = "Detour paused after a quest was dismissed. Restore the quest before Resume, or dismiss the detour to keep the original guide."
    end
    local quest = addon.Adapter:GetQuestData(quest_id)
    local payoff = ""
    for _, candidate in ipairs(addon.lastReport and addon.lastReport.candidates or {}) do
        for _, task in ipairs(candidate.tasks or {}) do
            if task.questId == quest_id then
                payoff = candidate.payoff and candidate.payoff.summaryText or ""
                break
            end
        end
        if payoff ~= "" then break end
    end
    addon:Notify("Dismissed %s.%s Restore in /gw under Dismissed / Not added.", quest and quest.name or ("Quest #" .. quest_id),
        payoff ~= "" and (" Giving up this chain: " .. payoff .. ".") or "")
    addon:SetQuestOverride(quest_id, "ignore")
end

function R:RememberProgress(guide, index, id)
    local char = addon.charDb and addon.charDb.char
    local key = self:GuideKey(guide)
    local step = guide and guide.steps and guide.steps[index or 0]
    if not char or not key or not step then return end
    local identity = key .. ":" .. tostring(id or step.stepId)
    if addon.lastObservedProgress ~= identity then
        addon.lastObservedProgress = identity
        if not addon.guideReloadInProgress then addon:RequestAutomaticScan("Guide step changed") end
    end
    char.weaveProgress = char.weaveProgress or {}
    if step.rxpbq then
        local anchor = self:CaptureAnchor(guide, index)
        if anchor then char.weaveProgress[key] = {stepId=id or step.stepId, anchor=anchor} end
    else
        char.weaveProgress[key] = nil
    end
end

function R:Issue(target, code, stage, blockingId, detail)
    target = target or {}
    return {
        targetQuestId = target.targetQuestId or target.questId,
        targetQuestName = target.targetQuestName or target.questName or target.name,
        guideName = target.guideName or target.lookaheadGuideName,
        deadlineStep = target.deadlineStep or target.firstStep,
        isLookahead = target.isLookahead, blockingQuestId = blockingId,
        reasonCode = code or "unknown_quest", failureStage = stage,
        reason = self:Reason(code), detail = detail,
        blocksGuide = target.blocksGuide and true or false,
        decision = "UNRESOLVED", inject = false, tasks = {}, chainQuestIds = {},
    }
end

function R:Describe(c)
    local lines = {}
    local targets = c.neededBy or {}
    if #targets > 0 then
        local names = {}
        for _, t in ipairs(targets) do
            names[#names + 1] = tostring(t.name or ("Quest #" .. tostring(t.questId)))
                .. (t.guideName and (" (" .. t.guideName .. ")") or "")
                .. (t.step and (", step " .. t.step) or "")
        end
        lines[#lines + 1] = "Needed for: " .. table.concat(names, "; ")
    elseif c.blocksGuide then
        lines[#lines + 1] = "Needed for: " .. tostring(c.targetQuestName or "Upcoming guide quest")
    end
    if c.missingPrereqIds and #c.missingPrereqIds > 0 then
        local names = {}
        for _, id in ipairs(c.missingPrereqIds) do
            local q = addon.Adapter:GetQuestData(id)
            names[#names + 1] = q and q.name or ("Quest #" .. id)
        end
        lines[#lines + 1] = "Missing: " .. table.concat(names, " -> ")
    elseif c.blockingQuestId then
        local q = addon.Adapter:GetQuestData(c.blockingQuestId)
        lines[#lines + 1] = "Check: " .. tostring(q and q.name or ("Quest #" .. c.blockingQuestId))
    end
    if c.decision == "UNRESOLVED" then
        lines[#lines + 1] = "Could not verify/build safely: " .. self:Reason(c.reasonCode)
    elseif c.previewSuppressed then
        lines[#lines + 1] = "Plan: paused during Stock Preview."
    elseif c.injectedSteps and c.injectedSteps > 0 then
        lines[#lines + 1] = "Plan: validated steps woven before the quest is needed."
    elseif c.sharedCovered then
        lines[#lines + 1] = "Plan: covered by another validated woven chain."
    elseif c.decision == "PENDING_PROMPT" then
        lines[#lines + 1] = "Plan: waiting for your approval."
    else
        lines[#lines + 1] = "Plan: not woven into this route."
    end
    if c.reason then lines[#lines + 1] = "Why: " .. c.reason end
    if c.detourYards and c.detourYards < 20000 then
        lines[#lines + 1] = string.format("Estimated detour: about %d yd.", math.floor(c.detourYards))
    end
    if c.blocksGuide and not c.inject and not c.sharedCovered then
        lines[#lines + 1] = "If unresolved: the guide quest may remain unavailable until its prerequisites are met."
    elseif c.isCompletedTurnin then
        lines[#lines + 1] = "Ready turn-in: confirmed complete and still in your quest log."
    elseif not c.blocksGuide and c.decision ~= "UNRESOLVED" then
        lines[#lines + 1] = "Optional opportunity; not established as a guide blocker."
    end
    return table.concat(lines, "\n")
end

-- Preserve v1.4.0 IDs for the first stage. Additional/contextual stages use
-- a persistent collision-checked numeric namespace below signed 32-bit limits.
function R:ExtraStepId(key)
    local char = addon.charDb and addon.charDb.char
    local owner = char or self
    owner.generatedStepIds = owner.generatedStepIds or {}
    local ids = owner.generatedStepIds
    if ids[key] and not (self.nativeIds and self.nativeIds[ids[key]]) then return ids[key] end
    local hash = 0
    for i = 1, #key do hash = (hash * 33 + key:byte(i)) % 0x10000000 end
    local id = 0x60000000 + hash
    local used = {}
    for k, v in pairs(ids) do used[v] = k end
    while used[id] or (self.nativeIds and self.nativeIds[id]) do
        id = 0x60000000 + ((id - 0x60000000 + 1) % 0x10000000)
    end
    ids[key] = id
    if char then char.stepIdentityVersion = 2 end
    return id
end

function R:Signature(step)
    if not step or step.rxpbq then return nil end
    local parts = {}
    for _, el in ipairs(step.elements or {}) do
        if not el.rxpbqAlert then
            parts[#parts + 1] = table.concat({tostring(el.tag or ""), tostring(el.questId or ""),
                type(el.ids) == "table" and table.concat(el.ids, ",") or "", tostring(el.zone or ""),
                tostring(el.x or ""), tostring(el.y or ""), tostring(el.text or "")}, ":")
        end
    end
    return table.concat(parts, "|")
end

function R:CaptureAnchor(guide, index)
    if not guide or not guide.steps then return nil end
    local rxp = addon.Adapter.rxp
    local savedId
    if not index and rxp and rxp.GetGuideProgress then
        local ok, n, id = pcall(rxp.GetGuideProgress, guide)
        if ok then index, savedId = n, id end
    end
    if savedId then
        for i, st in ipairs(guide.steps) do if st.stepId == savedId then index = i break end end
    end
    index = math.max(1, math.min(tonumber(index) or 1, #guide.steps))
    local st = guide.steps[index]
    if st and st.rxpbq then
        local exc = addon.ExcursionManager and addon.ExcursionManager:GetActiveExcursion()
        local br = addon.ChapterBridge and addon.ChapterBridge:GetActiveBridge()
        local action = st.rxpbqBridge and br or exc
        if action and action.anchor and action.anchor.guideKey == self:GuideKey(guide) then return action.anchor end
        while index <= #guide.steps and guide.steps[index].rxpbq do index = index + 1 end
        if index > #guide.steps then
            index = #guide.steps
            while index > 0 and guide.steps[index].rxpbq do index = index - 1 end
        end
        st = guide.steps[index]
    end
    if not st or st.rxpbq then return nil end
    return {guideKey = self:GuideKey(guide), stepId = st.stepId,
        signature = self:Signature(st), fallbackIndex = index}
end

function R:ActionAnchor(action)
    if not action then return nil end
    return action.anchor or {guideKey = action.anchorGuideKey or action.sourceGuideKey,
        stepId = action.anchorStepId, fallbackIndex = action.anchorFallbackIdx}
end

function R:ResolveAnchor(anchor, guide, approximate)
    if not anchor or anchor.guideKey ~= self:GuideKey(guide) then return nil, "wrong_guide" end
    local match, count = nil, 0
    for i, st in ipairs(guide.steps or {}) do
        if not st.rxpbq and anchor.stepId and st.stepId == anchor.stepId
            and (not anchor.signature or self:Signature(st) == anchor.signature) then
            match, count = i, count + 1
        end
    end
    if count == 1 then return match, "exact" end
    match, count = nil, 0
    if anchor.signature then
        for i, st in ipairs(guide.steps or {}) do
            if not st.rxpbq and self:Signature(st) == anchor.signature then match, count = i, count + 1 end
        end
        if count == 1 then return match, "signature" end
    end
    if approximate and anchor.fallbackIndex then
        local index = math.max(1, math.min(anchor.fallbackIndex, #guide.steps))
        while index <= #guide.steps and guide.steps[index].rxpbq do index = index + 1 end
        if guide.steps[index] and not guide.steps[index].rxpbq then return index, "approximate" end
    end
    return nil, "anchor_missing"
end

function R:ObserveGuide(guide)
    self.generation = self.generation + 1
    self.actionIssues = {}
    self.nativeIds = {}
    for _, st in ipairs(guide.steps or {}) do self.nativeIds[st.stepId or false] = true end
    local char = addon.charDb and addon.charDb.char
    if not char then return end
    self.previousIdentityVersion = char.stepIdentityVersion
    local key = self:GuideKey(guide)
    for _, field in ipairs({"activeExcursion", "activeBridge"}) do
        local action = char[field]
        if action then
            local anchor = self:ActionAnchor(action)
            if anchor.guideKey ~= key then
                local prior = self.lastGuide
                local rxp = addon.Adapter.rxp
                local _, lastId
                if prior and rxp.GetGuideProgress then
                    local ok, n, id = pcall(rxp.GetGuideProgress, prior)
                    if ok then lastId = id or (prior.steps[n or 1] and prior.steps[n or 1].stepId) end
                end
                local targetKey = (action.targetGroup or "") .. "|" .. (action.targetName or "")
                if field == "activeBridge" and (key == targetKey or (guide.group == action.targetGroup and guide.name == action.targetName))
                    and lastId == 0x4D000FFF then
                    char[field] = nil
                else
                    action.suspended = true
                    self.notice = "Detour paused after a guide change. Open its source guide, then Resume or Discard."
                end
            elseif action.suspended then
                self.notice = "Saved detour paused. Resume to verify its return point, or Discard."
            end
        end
    end
    self.lastGuide = guide
end

function R:ActionFailure(questId, code, kind)
    local q = addon.Adapter:GetQuestData(questId)
    local issue = self:Issue({targetQuestId=questId, targetQuestName=q and q.name, blocksGuide=kind=="bridge"},
        code or "synthesis_failed", kind .. "_generation", questId)
    self.actionIssues = self.actionIssues or {}
    self.actionIssues[#self.actionIssues+1] = issue
    self.notice = "Detour could not be built safely. Review the issue below, retry after correcting it, or cancel with /gw return."
    return nil, nil
end

function R:CheckLegacyProgress(steps, guide, anchor)
    if self.pendingRestore and self.pendingRestore.manualReview and self.pendingRestore.guideKey == self:GuideKey(guide) then
        return false
    end
    if self.previousIdentityVersion == 2 then return true end
    local rxp = addon.Adapter.rxp
    if not rxp.GetGuideProgress then return true end
    local ok, _, savedId = pcall(rxp.GetGuideProgress, guide)
    if not ok or not savedId then return true end
    for _, step in ipairs(steps) do
        if step.legacyStepId == savedId then
            if anchor then
                local copy = {}
                for k,v in pairs(anchor) do copy[k]=v end
                copy.manualReview = true
                self.pendingRestore = copy
            end
            self.notice = "Previous progress IDs overlapped. Resume returns to the original guide step for review; Discard keeps the current guide."
            return false
        end
    end
    return true
end

function R:BuildActionStage(task, candidate, guide, usedIds)
    if addon:IsSuggestionDismissed(task.questId) then return nil, "user_dismissed" end
    local ok, steps, code = addon:SafeCall("SynthesizeActionStage", addon.StepSynthesizer.SynthesizeStepsForTask,
        addon.StepSynthesizer, task, candidate, guide)
    if not ok then return nil, "parser_failed" end
    local valid, validation = addon.StepSynthesizer:ValidateTaskSteps(task, steps)
    if not valid then return nil, code or validation end
    local char = addon.charDb and addon.charDb.char
    local action = char and (char.activeBridge or char.activeExcursion)
    if not self:CheckLegacyProgress(steps, guide, self:ActionAnchor(action)) then
        if action then action.suspended = true end
        return nil, "legacy_progress_ambiguous"
    end
    for _, st in ipairs(steps) do
        if not st.stepId or usedIds[st.stepId] or (self.nativeIds and self.nativeIds[st.stepId]) then return nil, "duplicate_step_id" end
        usedIds[st.stepId] = true
    end
    return steps
end

function R:CheckActionLog(tasks)
    local profile = addon.db and addon.db.profile or addon.DEFAULTS.profile
    if profile.protectQuestLogCap == false then return true end
    local A, active = addon.Adapter, {}
    for _, id in ipairs(A:GetActiveQuestIds()) do active[id] = true end
    local load = A:GetActiveQuestLogCount()
    local limit = math.max(1, A:GetMaxQuestLogSlots() - (tonumber(profile.questLogReserve) or 1))
    for _, task in ipairs(tasks) do
        if task.stage == "accept" and not active[task.questId] then
            load, active[task.questId] = load + 1, true
            if load > limit then return false end
        elseif task.stage == "turnin" and active[task.questId] then
            load, active[task.questId] = math.max(0, load-1), nil
        end
    end
    return true
end

function R:ScheduleJump(guide, index)
    local token, key = self.generation, self:GuideKey(guide)
    local function jump()
        local rxp = addon.Adapter.rxp
        if token ~= self.generation or not rxp or self:GuideKey(rxp.currentGuide) ~= key then return end
        if _G.InCombatLockdown and _G.InCombatLockdown() then
            self.deferredJump = {guideKey = key, stepId = guide.steps[index] and guide.steps[index].stepId, token = token}
            return
        end
        if guide.steps[index] and rxp.SetStep then pcall(rxp.SetStep, index) end
    end
    if _G.C_Timer and _G.C_Timer.After then _G.C_Timer.After(0.02, jump) else jump() end
end

function R:Restore(anchor)
    if not anchor then return end
    self.pendingRestore = anchor
    addon:RequestGuideReload()
end

function R:ApplyPendingRestore(guide)
    local progress = self.pendingSyntheticRestore
    if progress then
        self.pendingSyntheticRestore = nil
        if progress.guideKey == self:GuideKey(guide) then
            for i, st in ipairs(guide.steps or {}) do
                if self:StepHasIdentity(st, progress.stepId) then
                    self.pendingRestore = nil
                    self:ScheduleJump(guide, i)
                    return
                end
            end
            self.pendingRestore = progress.anchor
        end
    end
    local anchor = self.pendingRestore
    if not anchor then return end
    if anchor.manualReview then return end
    local index = self:ResolveAnchor(anchor, guide, anchor.confirmApproximate)
    if index then
        self.pendingRestore, self.notice, self.confirmApproximate = nil, nil, nil
        self:ScheduleJump(guide, index)
    else
        self.notice = "Exact return point unavailable. Open the source guide and use Resume to review an approximate return."
    end
end

function R:RestoreWovenProgress(guide)
    if self.pendingRestore or self.pendingSyntheticRestore then return end
    local char = addon.charDb and addon.charDb.char
    local progress = char and char.weaveProgress and char.weaveProgress[self:GuideKey(guide)]
    local rxp = addon.Adapter.rxp
    if not progress or not rxp.GetGuideProgress then return end
    local ok, _, id = pcall(rxp.GetGuideProgress, guide)
    if not ok or id ~= progress.stepId then return end
    for index, step in ipairs(guide.steps) do
        if self:StepHasIdentity(step, id) then
            if step.stepId ~= id then self:ScheduleJump(guide,index) end
            return
        end
    end
    local action = char.activeBridge or char.activeExcursion
    if action and not action.suspended then
        for index, step in ipairs(guide.steps) do
            if step.rxpbqBridge or step.rxpbqExcursion then self:ScheduleJump(guide,index) return end
        end
    end
    local index = self:ResolveAnchor(progress.anchor,guide)
    if index then
        for i=1,index do if guide.steps[i].rxpbq then self:ScheduleJump(guide,i) return end end
        self:ScheduleJump(guide,index)
    else
        self.pendingRestore = progress.anchor
        if self.pendingRestore then self.pendingRestore.manualReview = true end
        self.notice = "Saved catch-up finished. Review your position before returning to the original guide step."
    end
end

function addon:ResumeRecovery(confirm)
    local R, char = self.Reliability, self.charDb and self.charDb.char
    local rxp = self.Adapter.rxp
    local guide = rxp and rxp.currentGuide
    local action = char and (char.activeBridge or char.activeExcursion)
    local anchor = R.pendingRestore or R:ActionAnchor(action)
    if not anchor or not guide then return end
    if anchor.guideKey ~= R:GuideKey(guide) then
        self:Notify("Open the saved detour's source guide before resuming; GuideWeaver will not switch guides for you.")
        return
    end
    local index = R:ResolveAnchor(anchor, guide)
    if not index and not confirm then
        R.confirmApproximate = true
        R.notice = "Exact step missing. Confirm Resume uses the nearest saved position; Discard keeps your current position."
        self:Notify(R.notice .. " Use /gw resume confirm or /gw discard.")
        if self.RefreshUI then self:RefreshUI() end
        return
    end
    index = index or R:ResolveAnchor(anchor, guide, true)
    if not index then self:Notify("No safe original step is available. Discard this saved detour.") return end
    if action then
        local fresh = R:CaptureAnchor(guide, index)
        action.anchor, action.anchorStepId, action.anchorFallbackIdx = fresh, fresh.stepId, index
        action.suspended = nil
    end
    anchor.confirmApproximate = confirm and true or nil
    anchor.manualReview = nil
    R.pendingRestore = action and nil or anchor
    R.notice, R.confirmApproximate = nil, nil
    self:RequestGuideReload()
end

function addon:DiscardRecovery()
    local char = self.charDb and self.charDb.char
    if char then
        char.activeExcursion, char.activeBridge = nil, nil
        char.weaveProgress = nil
    end
    self.Reliability.pendingRestore, self.Reliability.notice, self.Reliability.confirmApproximate = nil, nil, nil
    self:RequestGuideReload()
end

local function clean(value)
    return tostring(value or "-"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("[\r\n\t]", " "):sub(1, 220)
end

function addon:BuildDiagnosticReport()
    local rep, A, R = self.lastReport or {}, self.Adapter, self.Reliability
    local rxp, lines = A.rxp, {"GuideWeaver diagnostic v2", "GuideWeaver: " .. clean(self.version)}
    local metadata = _G.C_AddOns and _G.C_AddOns.GetAddOnMetadata or _G.GetAddOnMetadata
    for _, name in ipairs({"RXPGuides", "Questie", "ForeverDungeonJournal"}) do
        local ok, version = false, nil
        if metadata then ok, version = pcall(metadata, name, "Version") end
        lines[#lines+1] = name .. ": " .. clean(ok and version or "unknown/not installed")
    end
    local guide = rxp and rxp.currentGuide
    local step, id
    if guide and rxp.GetGuideProgress then
        local ok, n, sid = pcall(rxp.GetGuideProgress, guide)
        if ok then step, id = n, sid end
    end
    local raceId = _G.UnitRace and select(3, _G.UnitRace("player"))
    local _, classId = A:GetPlayerClassInfo()
    lines[#lines+1] = string.format("Character: level=%s class=%s race=%s", clean(A:GetPlayerLevel()), clean(classId), clean(raceId))
    lines[#lines+1] = "Guide: " .. clean(R:GuideKey(guide)) .. " step=" .. clean(step) .. " id=" .. clean(id)
    local stats = self.refreshStats or {}
    lines[#lines+1] = "Refresh: light=" .. clean(stats.lightCount) .. " lastMs=" .. clean(stats.lightMs)
        .. " full=" .. clean(stats.fullCount) .. " lastMs=" .. clean(stats.fullMs) .. " routePending=" .. tostring(self.routeScanPending and true or false)
    local profile = self.db and self.db.profile or {}
    for _, field in ipairs({"injectionMode", "maxChainDepth", "lookaheadGuides", "maxDetourYards", "minWorthRatio", "protectQuestLogCap", "questLogReserve"}) do
        lines[#lines+1] = field .. "=" .. clean(profile[field])
    end
    local char = self.charDb and self.charDb.char or {}
    for _, field in ipairs({"activeExcursion", "activeBridge"}) do
        local action = char[field]
        local anchor = R:ActionAnchor(action)
        lines[#lines+1] = field .. ": source=" .. clean(anchor and anchor.guideKey) .. " anchor=" .. clean(anchor and anchor.stepId)
            .. " fallback=" .. clean(anchor and anchor.fallbackIndex) .. " suspended=" .. clean(action and action.suspended)
    end
    lines[#lines+1] = "Recovery: " .. clean(R.notice)
    lines[#lines+1] = "Step identity version: " .. clean(char.stepIdentityVersion or 1)
    local records, related, seen = {}, {}, {}
    for _, c in ipairs(rep.issues or {}) do records[#records+1] = c end
    for _, c in ipairs(self.ChapterBridge and self.ChapterBridge.lastIssues or {}) do records[#records+1] = c end
    for _, c in ipairs(rep.candidates or {}) do records[#records+1] = c end
    for _, c in ipairs(rep.covered or {}) do records[#records+1] = c end
    for i = 1, math.min(50, #records) do
        local c = records[i]
        lines[#lines+1] = string.format("Target %s: decision=%s code=%s stage=%s blocker=%s deadline=%s", clean(c.targetQuestId),
            clean(c.decision), clean(c.reasonCode), clean(c.failureStage), clean(c.blockingQuestId), clean(c.deadlineStep))
        lines[#lines+1] = "  " .. clean(c.reason)
        local ids = {c.targetQuestId}
        for _, qid in ipairs(c.chainQuestIds or {}) do ids[#ids+1] = qid end
        if c.blockingQuestId then ids[#ids+1] = c.blockingQuestId end
        for _, qid in ipairs(ids) do if not seen[qid] then seen[qid]=true related[#related+1]=qid end end
        for index, branch in ipairs(c.detail or {}) do
            if index > 16 then lines[#lines+1] = "  Remaining branch details omitted" break end
            lines[#lines+1] = "  branch=" .. clean(branch.questId) .. " code=" .. clean(branch.reasonCode)
        end
    end
    lines[#lines+1] = "Omitted targets: " .. math.max(0, #records - 50)
    for i = 1, math.min(200, #related) do
        local qid = related[i]
        local q = A:GetQuestData(qid)
        lines[#lines+1] = string.format("Quest %s: known=%s log=%s complete=%s turnedIn=%s OR=[%s] AND=[%s]", qid,
            tostring(q~=nil), tostring(A:IsOnQuest(qid)), tostring(A:IsQuestComplete(qid)), tostring(A:IsQuestTurnedIn(qid)),
            clean(q and table.concat(q.preQuestSingle or {}, ",")), clean(q and table.concat(q.preQuestGroup or {}, ",")))
    end
    lines[#lines+1] = "Omitted related quests: " .. math.max(0, #related - 200)
    lines[#lines+1] = "Scan scope: current guide plus configured lookahead/queues; not a full database audit."
    return table.concat(lines, "\n")
end

function addon:ShowDiagnosticReport()
    local text = self:BuildDiagnosticReport()
    if not _G.CreateFrame then return text end
    local frame = self.diagnosticFrame
    if not frame then
        frame = _G.CreateFrame("Frame", "GuideWeaverDiagnostics", _G.UIParent, "BasicFrameTemplateWithInset")
        frame:SetSize(650, 450)
        frame:SetPoint("CENTER")
        frame:SetFrameStrata("DIALOG")
        frame:SetMovable(true) frame:EnableMouse(true) frame:RegisterForDrag("LeftButton")
        frame:SetScript("OnDragStart", frame.StartMoving) frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
        frame.TitleText:SetText("GuideWeaver diagnostics - Ctrl+A, Ctrl+C to copy")
        local scroll = _G.CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", 15, -35) scroll:SetPoint("BOTTOMRIGHT", -32, 15)
        local edit = _G.CreateFrame("EditBox", nil, scroll)
        edit:SetMultiLine(true) edit:SetAutoFocus(false) edit:SetFontObject(_G.ChatFontNormal)
        edit:SetWidth(590)
        edit:SetHeight(360)
        edit:SetScript("OnTextChanged", function(self)
            self:SetHeight(math.max(360, self:GetNumLines() * 14 + 20))
        end)
        edit:SetScript("OnEscapePressed", function() frame:Hide() end)
        scroll:SetScrollChild(edit)
        frame.edit = edit
        if _G.UISpecialFrames then table.insert(_G.UISpecialFrames, "GuideWeaverDiagnostics") end
        self.diagnosticFrame = frame
    end
    frame.edit:SetText(text) frame:Show() frame.edit:SetFocus() frame.edit:HighlightText()
    return text
end
