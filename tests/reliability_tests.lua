return function(T)
    local BQ, RunTest, rxp = T.BQ, T.RunTest, T.rxp
    RunTest("Authored completion substeps have identities distinct from the turn-in", function()
        local synth = BQ.StepSynthesizer
        assert(synth:ComputeDeterministicStepId(1001, "complete", 1) ~= synth:ComputeDeterministicStepId(1001, "turnin", 0),
            "Second completion step collides with turn-in; reload can select the wrong stage")
    end)
    RunTest("Discovery retains shared prerequisites for every dependent target until commit", function()
        T.quests[98002] = { name = "Second dependent", requiredLevel = 1, questLevel = 25, preQuestSingle = {1001}, startedBy = {{101}}, finishedBy = {{101}}, xp = 1000 }
        BQ.Adapter:InvalidateCache()
        local guide = {key="Reliability||Shared", group="Reliability", name="Shared", steps={
            T.MakeStep(98101, {".goto 1426,10,10", ".accept 1002 >> First"}),
            T.MakeStep(98102, {".goto 1426,10,10", ".accept 98002 >> Second"}),
        }}
        local candidates = BQ.ChainResolver:AnalyzeGuide(guide, 1, BQ.RoutePlanner:BuildStepCoordinateMap(guide))
        local count = 0
        for _, c in ipairs(candidates) do
            for _, task in ipairs(c.tasks or {}) do
                if task.questId == 1001 and task.stage == "turnin" then count = count + 1 end
            end
        end
        assert(count == 2, "Later target lost its prerequisite before first target was approved")
        T.quests[98002] = nil
        BQ.Adapter:InvalidateCache()
    end)
    RunTest("An empty generated stage prevents the entire chain from being committed", function()
        local oldSynth, oldEval = BQ.StepSynthesizer.SynthesizeStepsForTask, BQ.WorthEvaluator.Evaluate
        BQ.WorthEvaluator.Evaluate = function(_, c) c.inject=true c.decision="INJECT" return c end
        BQ.StepSynthesizer.SynthesizeStepsForTask = function(self, task, ...)
            if task.questId == 1001 and task.stage == "complete" then return {} end
            return oldSynth(self, task, ...)
        end
        local guide = {key="Reliability||Atomic", group="Reliability", name="Atomic", steps={T.MakeStep(98201,{".goto 1426,10,10", ".accept 1002 >> Dependent"})}}
        local result = rxp.ProcessGuideTable(guide)
        BQ.StepSynthesizer.SynthesizeStepsForTask, BQ.WorthEvaluator.Evaluate = oldSynth, oldEval
        for _, step in ipairs(result.steps) do
            assert(not BQ.StepContainsQuest(step, 1001), "Partial chain was inserted despite missing objective generation")
        end
    end)

    local R = BQ.Reliability
    local function guide(name, lines)
        return {key="Reliability||"..name, group="Reliability", name=name, steps={
            T.MakeStep(99001, {".goto 1426,10,10", ">>Original one"}),
            T.MakeStep(99002, lines or {".goto 1426,25,10", ">>Original two"}),
        }}
    end
    local function reset()
        BQ.charDb.char.activeExcursion, BQ.charDb.char.activeBridge = nil, nil
        BQ.charDb.char.forcedQuests, BQ.charDb.char.ignoredQuests = {}, {}
        BQ.previewStockMode, BQ.charDb.char.previewStockMode = false, false
        BQ.reloadScheduled, BQ.reloadAfterCombat, BQ.pendingReloadKey = nil, nil, nil
        BQ.ExcursionManager.jumpToExcursionStart, BQ.ChapterBridge.jumpToBridgeStart = nil, nil
        R.pendingRestore, R.pendingSyntheticRestore, R.notice, R.confirmApproximate, R.deferredJump = nil,nil,nil,nil,nil
        T.active[1001], T.completed[1001], T.active[1002], T.completed[1002] = nil,nil,nil,nil
        BQ.db.profile.injectionMode = "auto"
        BQ.Adapter:InvalidateCache()
    end
    local function run(name, fn)
        RunTest(name, function() reset() fn() reset() end)
    end

    run("A parser exception restores RestedXP parser context and rejects the stage", function()
        local previous = rxp.ParseLine
        local g = guide("Parser")
        local previousAuthored = BQ.GuideStepIndex.GetAuthoredStages
        BQ.GuideStepIndex.GetAuthoredStages = function() end
        local sentinel = {}
        rxp.guide, rxp.step = sentinel, sentinel
        rxp.ParseLine = function() error("Simulated parser error") end
        local result, code = BQ.StepSynthesizer:SynthesizeStepsForTask({questId=1001,stage="accept"}, {targetQuestId=1001,targetQuestName="Example"}, g)
        rxp.ParseLine = previous
        BQ.GuideStepIndex.GetAuthoredStages = previousAuthored
        assert(#result == 0 and code == "parser_failed")
        assert(rxp.guide == sentinel and rxp.step == sentinel, "Parser context leaked after failure")
        rxp.guide, rxp.step = nil, nil
    end)

    run("Unknown scheduled quests remain visible as unverified issues", function()
        local g = guide("Unknown", {".accept 989999 >> Unknown quest"})
        rxp.ProcessGuideTable(g)
        assert(#BQ.lastReport.issues > 0)
        local issue = BQ.lastReport.issues[1]
        assert(issue.targetQuestId == 989999 and issue.reasonCode == "unknown_quest" and not issue.blocksGuide)
    end)

    run("A failed OR alternative does not hide a valid prerequisite branch", function()
        T.quests[98011] = {name="OR target",requiredLevel=1,preQuestSingle={989999,1001}}
        BQ.Adapter:InvalidateCache()
        local list = BQ.ChainResolver:ResolvePrereqList(98011, 10, {}, nil, 5)
        assert(list and #list == 1 and list[1] == 1001)
        T.quests[98011] = nil
    end)

    run("All failed OR alternatives retain per-branch reasons", function()
        T.quests[98011] = {name="OR target",requiredLevel=1,preQuestSingle={989998,989999}}
        BQ.Adapter:InvalidateCache()
        local list, reason, detail = BQ.ChainResolver:ResolvePrereqList(98011, 10, {}, nil, 5)
        assert(not list and reason == "unfulfillable_preQuestSingle" and #detail == 2)
        assert(detail[1].reasonCode == "unknown_quest")
        T.quests[98011] = nil
    end)

    run("Known objective data without coordinates cannot invent an objective location", function()
        T.quests[98011] = {name="Unknown objective",requiredLevel=1,startedBy={{101}},finishedBy={{101}},objectives={{{989999,"Missing creature"}}}}
        BQ.Adapter:InvalidateCache()
        local tasks, code = BQ.ChainResolver:BuildQuestStageTasks(98011, nil, {}, 10, true)
        assert(not tasks and code == "no_objective_location")
        T.quests[98011] = nil
    end)

    local function sharedGuide()
        T.quests[98021] = {name="First target",requiredLevel=1,questLevel=25,preQuestSingle={1001},startedBy={{101}},finishedBy={{101}},xp=1000}
        T.quests[98022] = {name="Second target",requiredLevel=1,questLevel=25,preQuestSingle={1001},startedBy={{101}},finishedBy={{101}},xp=1000}
        BQ.Adapter:InvalidateCache()
        return {key="Reliability||Commit",group="Reliability",name="Commit",steps={
            T.MakeStep(99001,{".goto 1426,10,10", ".accept 98021 >> First"}),
            T.MakeStep(99002,{".goto 1426,10,10", ".accept 98022 >> Second"})}}
    end
    local function countTurnin(g)
        local count = 0
        for _, st in ipairs(g.steps) do
            for _, el in ipairs(st.elements or {}) do if el.tag=="turnin" and el.questId==1001 then count=count+1 end end
        end
        return count
    end
    run("Rejecting a first target still recovers the shared prerequisite for a later target", function()
        local g, previous = sharedGuide(), BQ.WorthEvaluator.Evaluate
        BQ.WorthEvaluator.Evaluate = function(_, c)
            c.inject = c.targetQuestId ~= 98021
            c.decision = c.inject and "INJECT" or "SKIPPED"
            return c
        end
        local result = rxp.ProcessGuideTable(g)
        BQ.WorthEvaluator.Evaluate = previous
        assert(countTurnin(result)==1, "Second approved target did not receive the shared turn-in")
        T.quests[98021],T.quests[98022]=nil,nil
    end)
    run("Approved shared work is inserted once and attributed to both dependent targets", function()
        local g, previous = sharedGuide(), BQ.WorthEvaluator.Evaluate
        BQ.WorthEvaluator.Evaluate = function(_, c) c.inject=true c.decision="INJECT" return c end
        local result = rxp.ProcessGuideTable(g)
        BQ.WorthEvaluator.Evaluate = previous
        assert(countTurnin(result)==1, "Shared turn-in was duplicated")
        local owner
        for _, c in ipairs(BQ.lastReport.candidates) do if c.injectedSteps and c.injectedSteps>0 then owner=c break end end
        assert(owner and #owner.neededBy==2 and owner.explanation:find("Second target",1,true))
        T.quests[98021],T.quests[98022]=nil,nil
    end)

    run("Force cannot bypass quest-log or protected-boundary constraints", function()
        local g = guide("Capacity", {".accept 1002 >> Target"})
        local coords = BQ.RoutePlanner:BuildStepCoordinateMap(g)
        local c = BQ.ChainResolver:AnalyzeGuide(g, 1, coords)[1]
        assert(c)
        BQ.charDb.char.forcedQuests[c.targetQuestId]=true
        BQ.RoutePlanner:PlanChain(c,g,1,coords,{nSteps=2,startStep=1,baseCount=19,maxSlots=20,loadAtSlot={19,19,19}})
        BQ.WorthEvaluator:Evaluate(c)
        assert(not c.inject and c.reasonCode=="quest_log_full")
        g.steps[1].completewith="next"
        c.tasks[1].maxStep=2
        BQ.RoutePlanner:PlanChain(c,g,2,coords,nil)
        BQ.WorthEvaluator:Evaluate(c)
        assert(not c.inject and c.reasonCode=="no_safe_slot")
    end)

    run("Additional authored steps remain unique and stable across all stages", function()
        local synth, seen = BQ.StepSynthesizer, {}
        assert(synth:ComputeDeterministicStepId(1001,"turnin",0)==0x40000000+1001*16+3)
        for _, stage in ipairs({"accept","complete","turnin"}) do
            for index=0,40 do
                local id=synth:ComputeDeterministicStepId(1001,stage,index)
                assert(not seen[id] and id<0x80000000)
                seen[id]=true
                assert(id==synth:ComputeDeterministicStepId(1001,stage,index))
            end
        end
    end)

    run("Anchor lookup tolerates a unique source signature but refuses ambiguous position-only recovery", function()
        local g=guide("Anchors")
        local anchor=R:CaptureAnchor(g,2)
        g.steps[2].stepId=12345
        local index, kind=R:ResolveAnchor(anchor,g)
        assert(index==2 and kind=="signature")
        g.steps[2].elements[2].text="Changed upstream instruction"
        assert(not R:ResolveAnchor(anchor,g), "Position-only fallback must require confirmation")
        assert(R:ResolveAnchor(anchor,g,true)==2)
        assert(not R:ResolveAnchor(anchor,guide("Different"),true))
        assert(R:ResolveAnchor({guideKey=g.key,stepId=99001,fallbackIndex=1},g)==1, "Legacy anchor should retain exact original ID support")
    end)

    run("Delayed step jumps are discarded after a guide change or cancellation", function()
        local queue, calls, timer, setstep = {},0,_G.C_Timer.After,rxp.SetStep
        _G.C_Timer.After=function(_,fn) queue[#queue+1]=fn end
        rxp.SetStep=function() calls=calls+1 end
        local g=guide("Delayed")
        rxp.currentGuide=g
        R:ObserveGuide(g)
        R:ScheduleJump(g,1)
        rxp.currentGuide=guide("Other")
        for _, fn in ipairs(queue) do fn() end
        assert(calls==0)
        queue={}
        rxp.currentGuide=g
        R:ScheduleJump(g,1)
        R.generation=R.generation+1
        for _, fn in ipairs(queue) do fn() end
        assert(calls==0)
        _G.C_Timer.After,rxp.SetStep=timer,setstep
    end)

    run("Coalesced reloads do not refresh an unrelated guide after switching or combat", function()
        local queue,calls,timer,reload,combat={},0,_G.C_Timer.After,rxp.ReloadGuide,_G.InCombatLockdown
        _G.C_Timer.After=function(_,fn) queue[#queue+1]=fn end
        rxp.ReloadGuide=function() calls=calls+1 end
        rxp.currentGuide=guide("Reload source")
        BQ:RequestGuideReload() BQ:RequestGuideReload()
        assert(#queue==1)
        rxp.currentGuide=guide("Reload other")
        queue[1]() assert(calls==0)
        _G.InCombatLockdown=function() return true end
        BQ:RequestGuideReload()
        rxp.currentGuide=guide("After combat other")
        _G.InCombatLockdown=function() return false end
        T.events.PLAYER_REGEN_ENABLED()
        assert(calls==0)
        _G.C_Timer.After,rxp.ReloadGuide,_G.InCombatLockdown=timer,reload,combat
    end)

    run("Changing guides suspends an excursion until explicit source-guide resume", function()
        local source=guide("Suspension")
        BQ.charDb.char.activeExcursion={rootQuestId=9101,anchorGuideKey=source.key,anchor=R:CaptureAnchor(source,2)}
        R:ObserveGuide(guide("Switched"))
        assert(BQ.charDb.char.activeExcursion.suspended)
        R:ObserveGuide(source)
        assert(BQ.charDb.char.activeExcursion.suspended, "Opening source guide must not silently restart a detour")
        local previous=BQ.RequestGuideReload
        BQ.RequestGuideReload=function() end
        rxp.currentGuide=source
        BQ:ResumeRecovery(false)
        BQ.RequestGuideReload=previous
        assert(not BQ.charDb.char.activeExcursion.suspended)
    end)

    run("Missing anchors require a separate explicit approximate-resume confirmation", function()
        local g=guide("Confirm")
        R.pendingRestore={guideKey=g.key,stepId=999999,signature="removed",fallbackIndex=2}
        rxp.currentGuide=g
        local previous=BQ.RequestGuideReload
        BQ.RequestGuideReload=function() end
        BQ:ResumeRecovery(false)
        assert(R.confirmApproximate and not R.pendingRestore.confirmApproximate)
        BQ:ResumeRecovery(true)
        assert(R.pendingRestore.confirmApproximate)
        BQ.RequestGuideReload=previous
    end)

    run("Stock preview restores an unfinished synthetic step when weaving is re-enabled", function()
        local g=guide("Stock progress")
        local synthetic={stepId=123456,elements={},rxpbq={questId=1001,stage="complete"}}
        table.insert(g.steps,2,synthetic)
        rxp.currentGuide=g
        local oldProgress,oldReload,oldStep=rxp.GetGuideProgress,BQ.RequestGuideReload,rxp.SetStep
        rxp.GetGuideProgress=function() return 2,123456 end
        BQ.RequestGuideReload=function() end
        BQ:ToggleStockPreview(true)
        assert(BQ.charDb.char.stockReturn.stepId==123456 and BQ.charDb.char.previewStockMode)
        R.pendingRestore=nil
        BQ:ToggleStockPreview(false)
        local selected
        rxp.SetStep=function(n) selected=n end
        R:ApplyPendingRestore(g)
        assert(selected==2 and not BQ.charDb.char.previewStockMode)
        rxp.GetGuideProgress,BQ.RequestGuideReload,rxp.SetStep=oldProgress,oldReload,oldStep
    end)

    run("Failed excursion generation leaves no partial steps and retains the saved action", function()
        local g=guide("Excursion failure")
        local anchor=R:CaptureAnchor(g,1)
        BQ.charDb.char.activeExcursion={rootQuestId=9101,anchorGuideKey=g.key,anchor=anchor}
        R:ObserveGuide(g)
        local previous=BQ.StepSynthesizer.SynthesizeStepsForTask
        BQ.StepSynthesizer.SynthesizeStepsForTask=function(self,task,...)
            if task.stage=="turnin" then return {},"parser_failed" end
            return previous(self,task,...)
        end
        local slot,steps=BQ.ExcursionManager:BuildActiveExcursionSteps(g,1,BQ.RoutePlanner:BuildStepCoordinateMap(g))
        BQ.StepSynthesizer.SynthesizeStepsForTask=previous
        assert(not slot and not steps and BQ.charDb.char.activeExcursion)
        assert(R.actionIssues[1].failureStage=="excursion_generation")
    end)

    run("Diagnostic output is bounded and never reads a player name or full saved variables", function()
        local oldName=_G.UnitName
        _G.UnitName=function() error("Player identity must not be read") end
        BQ.lastReport={issues={},candidates={}}
        for i=1,60 do BQ.lastReport.issues[i]=R:Issue({questId=98000+i},"unknown_quest","test") end
        local report=BQ:BuildDiagnosticReport()
        _G.UnitName=oldName
        assert(report:find("Omitted targets: 10",1,true))
        assert(not report:find("Target 98051",1,true))
        assert(report:find("Scan scope:",1,true))
    end)

    run("Unresolved rows expose Review and a dismiss control, and Review expands the reason", function()
        local g=guide("UI issue", {".accept 989999 >> Unknown"})
        rxp.currentGuide=rxp.ProcessGuideTable(g)
        BQ:ToggleInspector(true,"guide")
        local found
        for _, row in ipairs(BQ.drawerFrame.rows) do
            if row:IsShown() and row.btn1.label.txt=="Review" then found=row break end
        end
        assert(found and found.dismissBtn:IsShown())
        found.btn1.scripts.OnClick()
        assert(BQ.expandedRowKey=="cand:989999")
        assert(found.detailText:IsShown(), "Review must expose a readable explanation")
    end)
end
