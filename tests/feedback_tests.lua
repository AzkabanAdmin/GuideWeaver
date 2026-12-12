return function(T)
    local BQ, rxp, R = T.BQ, T.rxp, T.BQ.Reliability
    local function clone(t) local out={} for k,v in pairs(t) do out[k]=v end return out end
    local function run(name, fn)
        T.RunTest(name, function()
            local profile, char = BQ.db.profile, BQ.charDb.char
            BQ.db.profile = clone(BQ.DEFAULTS.profile)
            BQ.charDb.char = {forcedQuests={},ignoredQuests={},queuedDungeonQuests={},queuedClassQuests={}}
            R.pendingRestore,R.pendingSyntheticRestore,R.notice,R.confirmApproximate=nil,nil,nil,nil
            BQ.previewStockMode,BQ.bridgeIncludeExtras=false,false
            BQ.reloadScheduled,BQ.reloadAfterCombat=nil,nil
            BQ.Adapter:InvalidateCache()
            fn()
            BQ.db.profile,BQ.charDb.char=profile,char
            BQ.Adapter:InvalidateCache()
        end)
    end
    local function source(name,target)
        return {key="Feedback||"..name,group="Feedback",name=name,steps={
            T.MakeStep(99501,{".goto 1426,50,10",">>Arrive in town"}),
            T.MakeStep(99502,{".goto 1426,50,10", ".accept "..(target or 1002).." >> Target"}),
        }}
    end
    local function seedLetter()
        T.quests[373]={name="The Unsent Letter",requiredLevel=16,questLevel=22,startedBy={nil,nil,{2874}},finishedBy={{101}},xp=1000}
        T.items[2874]={name="An Unsent Letter",npcDrops={639}}
        T.npcs[639]={name="Edwin VanCleef",spawns={[1]={{25,10}}}}
        T.bags[2874],T.active[373],T.completed[373]=nil,nil,nil
        BQ.Adapter:InvalidateCache()
    end
    local function cleanLetter()
        T.quests[373],T.items[2874],T.npcs[639],T.bags[2874],T.active[373]=nil,nil,nil,nil,nil
        BQ.Adapter:InvalidateCache()
    end
    run("Unsent Letter cannot be woven from a single boss drop without the item, even when Forced", function()
        seedLetter()
        BQ.charDb.char.forcedQuests[373]=true
        local g=source("Unsent letter",373)
        -- A turn-in without pickup is the recovery trigger.
        g.steps[2]=T.MakeStep(99502,{".goto 1426,50,10", ".turnin 373 >> Deliver letter"})
        local result=rxp.ProcessGuideTable(g)
        for _, st in ipairs(result.steps) do assert(not BQ.StepContainsQuest(st,373)) end
        local found=false
        for _, issue in ipairs(BQ.lastReport.issues or {}) do if issue.reasonCode=="starter_item_missing" then found=true end end
        assert(found,"Unavailable boss item must have an explicit waiting reason")
        local stages,code=BQ.StepSynthesizer:SynthesizeStepsForTask({questId=373,stage="accept"}, {targetQuestId=373,targetQuestName="Letter"},g)
        assert(#stages==0 and code=="starter_item_missing","Authored/synthesis path must also enforce possession")
        cleanLetter()
    end)
    run("Owned quest-start items can be used and an already accepted item quest remains actionable", function()
        seedLetter() T.bags[2874]=1
        local available= BQ.Adapter:GetQuestStartAvailability(373)
        local tasks=BQ.ChainResolver:BuildQuestStageTasks(373,nil,{},9,true)
        assert(available and tasks and tasks[1].loc.kind=="item_in_bags")
        T.bags[2874],T.active[373]=nil,true
        assert(BQ.Adapter:GetQuestStartAvailability(373))
        tasks=BQ.ChainResolver:BuildQuestStageTasks(373,nil,{},9,true)
        for _, task in ipairs(tasks) do assert(task.stage~="accept") end
        cleanLetter()
    end)
    run("NPC alternatives are not blocked just because an item alternative is unowned", function()
        seedLetter() T.quests[373].startedBy[1]={101} BQ.Adapter:InvalidateCache()
        assert(BQ.Adapter:GetQuestStartAvailability(373))
        assert(BQ.Adapter:ResolveStarterInfo(373).kind=="npc")
        cleanLetter()
    end)
    run("Journal starter-item metadata also prevents a false direct pickup", function()
        seedLetter()
        local old=_G.ForeverDungeonJournal_NS
        T.quests[373].startedBy={}
        _G.ForeverDungeonJournal_NS={DB={Deadmines={quests={{id=373,startItem={2874,"An Unsent Letter"}}}}}}
        BQ.Adapter:InvalidateCache()
        local available,reason=BQ.Adapter:GetQuestStartAvailability(373)
        assert(not available and reason=="starter_item_missing")
        _G.ForeverDungeonJournal_NS=old
        cleanLetter()
    end)
    run("Player-origin routing finishes an on-the-way prerequisite before entering the city at step 1", function()
        local old=BQ.Adapter.GetPlayerRoutePosition
        BQ.Adapter.GetPlayerRoutePosition=function() return {wx=0,wy=200,instance=0,uiMapId=1426,x=0,y=10} end
        T.npcs[98500]={name="Roadside quest giver",friendly=true,spawns={[1]={{25,10}}}}
        T.quests[98510]={name="Roadside prerequisite",requiredLevel=1,questLevel=25,startedBy={{98500}},finishedBy={{103}},xp=1500}
        T.quests[98511]={name="City dependent",requiredLevel=1,questLevel=25,preQuestSingle={98510},startedBy={{103}},finishedBy={{103}},xp=1500}
        BQ.Adapter:InvalidateCache()
        local g=source("Road to city",98511)
        local candidates=BQ.ChainResolver:AnalyzeGuide(g,1,BQ.RoutePlanner:BuildStepCoordinateMap(g))
        local c=candidates[1]
        assert(c, "Road candidate missing: " .. (BQ.ChainResolver.lastIssues[1] and BQ.ChainResolver.lastIssues[1].reasonCode or "no issue"))
        BQ.RoutePlanner:PlanChain(c,g,1,BQ.RoutePlanner:BuildStepCoordinateMap(g))
        assert(c.tasks[1].assignedSlot==1,"Roadside pickup must precede city arrival")
        assert(c.detourYards<5,"A pickup along the initial approach should not require a return trip")
        BQ.Adapter.GetPlayerRoutePosition=old
        T.quests[98510],T.quests[98511],T.npcs[98500]=nil,nil,nil
    end)
    run("Required catch-up inserted before the original first step receives focus after native guide load", function()
        local queue,oldTimer,oldProgress,oldStep={},_G.C_Timer.After,rxp.GetGuideProgress,rxp.SetStep
        _G.C_Timer.After=function(_,fn) queue[#queue+1]=fn end
        rxp.GetGuideProgress=function() return 1,99501 end
        local selected
        rxp.SetStep=function(n) selected=n end
        local g=source("Entry focus")
        rxp.currentGuide=rxp.ProcessGuideTable(g)
        for _, fn in ipairs(queue) do fn() end
        assert(selected and rxp.currentGuide.steps[selected].rxpbq,"Original step restoration must not skip required catch-up")
        _G.C_Timer.After,rxp.GetGuideProgress,rxp.SetStep=oldTimer,oldProgress,oldStep
    end)
    run("Reload during a woven stage scans from its original anchor instead of the synthetic numeric index", function()
        local old=rxp.GetGuideProgress
        local g=source("Reload weave")
        local result=rxp.ProcessGuideTable(g)
        local index,step
        for i, st in ipairs(result.steps) do
            if st.rxpbq and st.rxpbq.questId==1001 and st.rxpbq.stage=="complete" then index,step=i,st break end
        end
        assert(step)
        R:RememberProgress(result,index,step.stepId)
        rxp.GetGuideProgress=function() return index,step.stepId end
        local reloaded=rxp.ProcessGuideTable(g)
        local found=false
        for _, st in ipairs(reloaded.steps) do if st.stepId==step.stepId then found=true end end
        assert(found,"Active synthetic step disappeared because its index was interpreted as an original index")
        rxp.GetGuideProgress=old
    end)
    local function bridge()
        local g=source("20-22 current")
        g.next="Feedback\\24-26 target"
        local target=source("24-26 target",98520)
        rxp.guides["Feedback||24-26 target"]=target
        T.quests[98520]={name="Next chapter quest",requiredLevel=1,questLevel=25,preQuestSingle={1001},startedBy={{103}},finishedBy={{103}},xp=1000}
        BQ.Adapter:InvalidateCache()
        return g,target
    end
    run("Bridge defaults preserve other quests and exclude flight-path and bonus turn-in chores", function()
        local g=bridge()
        g.steps[1]=T.MakeStep(99501,{".goto 1426,50,10", ".fp >> Optional flight path"})
        rxp.currentGuideSource=g rxp.currentGuide=rxp.ProcessGuideTable(g)
        assert(BQ.ChapterBridge:StartBridge(1))
        local nextStep=false
        for _, st in ipairs(rxp.currentGuide.steps) do
            if st.rxpbqBridge then
                assert(st.rxpbq.stage~="abandon" and st.rxpbq.stage~="fp")
                if st.rxpbq.stage=="bridge_next" then nextStep=true end
            end
        end
        assert(nextStep)
        BQ.ChapterBridge:CancelBridge()
        T.quests[98520]=nil
    end)
    run("Bridge does not advance when its next chapter depends on an unowned dungeon item", function()
        seedLetter()
        local g=bridge()
        T.quests[98520].preQuestSingle={373}
        BQ.Adapter:InvalidateCache()
        rxp.currentGuideSource=g rxp.currentGuide=rxp.ProcessGuideTable(g)
        local before=rxp.currentGuide
        assert(not BQ.ChapterBridge:StartBridge(1))
        assert(not BQ.charDb.char.activeBridge and rxp.currentGuide==before)
        assert(BQ.ChapterBridge.lastIssues[1].reasonCode=="starter_item_missing")
        T.quests[98520]=nil cleanLetter()
    end)
    run("Bridge preview describes required preparation without a Drop All action", function()
        local g=bridge()
        rxp.currentGuideSource=g rxp.currentGuide=rxp.ProcessGuideTable(g)
        BQ:ToggleInspector(true,"bridge")
        for _, row in ipairs(BQ.drawerFrame.rows) do
            if row:IsShown() then assert(row.btn1.label.txt~="Drop All") end
        end
        assert(BQ.drawerFrame.subActionBtn.label.txt=="Start")
        T.quests[98520]=nil
    end)
    run("Inventory acquisition queues item-start discovery without a mid-play route rebuild", function()
        seedLetter()
        local g=source("Bag refresh",373)
        g.steps[2]=T.MakeStep(99502,{".goto 1426,50,10", ".turnin 373 >> Letter"})
        rxp.currentGuideSource=g rxp.currentGuide=rxp.ProcessGuideTable(g)
        local previous,calls=BQ.RequestGuideReload,0
        BQ.RequestGuideReload=function() calls=calls+1 end
        T.events.BAG_UPDATE_DELAYED()
        assert(calls==0,"Unrelated inventory changes must not reload the guide")
        T.bags[2874]=1
        T.events.BAG_UPDATE_DELAYED()
        assert(calls==0 and BQ.routeScanPending,"Item acquisition must wait for a major route update")
        T.events.ZONE_CHANGED_NEW_AREA()
        assert(calls==1,"The pending discovery must run on zoning")
        BQ.RequestGuideReload=previous
        cleanLetter()
    end)
    run("Dungeon checklist does not call an unowned item-start quest ready", function()
        seedLetter()
        local old=_G.ForeverDungeonJournal_NS
        _G.ForeverDungeonJournal_NS={DB={["The Deadmines"]={level="17-26",quests={{id=373,name="The Unsent Letter",startItem={2874}}}}}}
        BQ.DungeonPrep:ResetCache()
        local evaluated=BQ.DungeonPrep:EvaluateDungeon(1581)
        local found
        for _, e in ipairs(evaluated.entries) do if e.questId==373 then found=e break end end
        assert(found and found.status=="WAITING_ITEM")
        _G.ForeverDungeonJournal_NS=old
        cleanLetter() BQ.DungeonPrep:ResetCache()
    end)
    run("Bridge extras are included only after explicit opt-in and never add abandonment instructions", function()
        local g=bridge()
        g.steps[1]=T.MakeStep(99501,{".goto 1426,50,10", ".fp >> Optional flight path"})
        BQ.bridgeIncludeExtras=true
        rxp.currentGuideSource=g rxp.currentGuide=rxp.ProcessGuideTable(g)
        assert(BQ.ChapterBridge:StartBridge(1))
        local fp=false
        for _, st in ipairs(rxp.currentGuide.steps) do
            if st.rxpbqBridge then
                assert(st.rxpbq.stage~="abandon")
                if st.rxpbq.stage=="fp" then fp=true end
            end
        end
        assert(fp)
        BQ.ChapterBridge:CancelBridge() T.quests[98520]=nil
    end)
    run("Old overlapping IDs are held for explicit recovery review instead of selecting the turn-in", function()
        local g=source("Legacy progress")
        BQ.charDb.char.stepIdentityVersion=1
        R:ObserveGuide(g)
        local old=rxp.GetGuideProgress
        rxp.GetGuideProgress=function() return 2,123456 end
        local anchor=R:CaptureAnchor(g,1)
        assert(not R:CheckLegacyProgress({{legacyStepId=123456}},g,anchor))
        assert(R.pendingRestore.manualReview)
        R:ApplyPendingRestore(g)
        assert(R.pendingRestore.manualReview,"Migration must not auto-jump")
        rxp.GetGuideProgress=old
    end)
    run("Bank-only items do not satisfy an in-bags quest starter requirement", function()
        seedLetter()
        local old=_G.C_Item.GetItemCount
        _G.C_Item.GetItemCount=function(_,includeBank) return includeBank and 1 or 0 end
        assert(not BQ.Adapter:GetQuestStartAvailability(373))
        _G.C_Item.GetItemCount=old cleanLetter()
    end)
    local function completedQuest(finisher)
        T.quests[98530]={name="Finished quest awaiting hand-in",requiredLevel=1,questLevel=25,startedBy={{101}},finishedBy={{finisher or 103}},xp=1000}
        T.active[98530],T.complete[98530]=true,true
        BQ.Adapter:InvalidateCache()
    end
    local function clearCompleted()
        T.quests[98530],T.active[98530],T.complete[98530],T.completed[98530]=nil,nil,nil,nil
    end
    run("A nearby completed quest omitted by the new guide is woven as a turn-in only", function()
        completedQuest()
        local g=source("Completed hand-in")
        local result=rxp.ProcessGuideTable(g)
        local found=false
        for _, st in ipairs(result.steps) do
            if BQ.StepContainsQuest(st,98530) then
                found=true assert(st.rxpbq.stage=="turnin","Completed quests must never be reaccepted or re-completed")
            end
        end
        assert(found,"The live completed quest was omitted by the stock guide")
        clearCompleted()
    end)
    run("Completed quests without a turn-in location stay optional and explain their log status", function()
        completedQuest(989999)
        rxp.ProcessGuideTable(source("Unknown hand-in"))
        local groups=BQ:GetGuideCardGroups(BQ.lastReport)
        for _, c in ipairs(groups.attention) do assert(c.targetQuestId~=98530) end
        local found=false
        for _, c in ipairs(groups.optional) do
            if c.targetQuestId==98530 then
                found=true
                assert(c.isCompletedTurnin and not c.blocksGuide)
                assert(c.reason:find("Complete in your quest log",1,true))
                assert(R:Describe(c):find("Ready turn-in",1,true))
            end
        end
        assert(found,"Missing turn-in data must remain inspectable as optional")
        clearCompleted()
    end)
    run("Completed recovery uses installed turn-in coordinates when Questie has none", function()
        completedQuest(989999)
        local index=BQ.GuideStepIndex
        local old=index.cache[98530]
        index.cache[98530]={turnin=T.MakeStep(99503,{".goto 1426,50,10", ".turnin 98530 >> Deliver"})}
        local result=rxp.ProcessGuideTable(source("Authored hand-in"))
        local found=false
        for _, st in ipairs(result.steps) do
            if BQ.StepContainsQuest(st,98530) then
                found=true assert(st.rxpbq.stage=="turnin")
            end
        end
        assert(found,"Installed turn-in coordinates were not used")
        index.cache[98530]=old
        clearCompleted()
    end)
    run("Distant completed turn-ins are held instead of adding an overseas detour", function()
        completedQuest(106)
        local result=rxp.ProcessGuideTable(source("Distant hand-in"))
        for _, st in ipairs(result.steps) do assert(not BQ.StepContainsQuest(st,98530)) end
        local held=false
        for _, c in ipairs(BQ.lastReport.candidates) do if c.targetQuestId==98530 then held=c.reasonCode=="completed_turnin_far" end end
        assert(held)
        clearCompleted()
    end)
    run("The live quest log overrides stale guide completion flags", function()
        completedQuest()
        local oldTurned,oldComplete=rxp.IsQuestTurnedIn,rxp.IsQuestComplete
        rxp.IsQuestTurnedIn=function(id) return id==98530 or oldTurned(id) end
        rxp.IsQuestComplete=function() return true end
        T.completed[98530]=true
        assert(not BQ.Adapter:IsQuestTurnedIn(98530),"Still in the log means not handed in")
        T.complete[98530]=false
        assert(not BQ.Adapter:IsQuestComplete(98530),"A stale provider flag must not turn an unfinished quest into a completed hand-in")
        rxp.IsQuestTurnedIn,rxp.IsQuestComplete=oldTurned,oldComplete
        clearCompleted()
    end)
    run("Bridge includes nearby completed turn-ins by default without adding optional unfinished quests", function()
        completedQuest()
        local g=bridge()
        local eval=BQ.ChapterBridge:EvaluateBridge(g,1,BQ.RoutePlanner:BuildStepCoordinateMap(g),1)
        local found=false
        for _, q in ipairs(eval.departureTurnins) do if q.questId==98530 then found=true end end
        assert(found,"Ready turn-in near departure was incorrectly treated as an opt-in chore")
        rxp.currentGuideSource=g rxp.currentGuide=rxp.ProcessGuideTable(g)
        assert(BQ.ChapterBridge:StartBridge(1))
        found=false
        for _, st in ipairs(rxp.currentGuide.steps) do if BQ.StepContainsQuest(st,98530) then found=true end end
        assert(found)
        BQ.ChapterBridge:CancelBridge() T.quests[98520]=nil
        clearCompleted()
    end)
    run("Completed turn-in recovery respects the toggle and does not duplicate a stock turn-in", function()
        completedQuest()
        local g=source("Existing turn-in")
        g.steps[2]=T.MakeStep(99502,{".goto 1426,50,10", ".turnin 98530 >> Already scheduled"})
        local result=rxp.ProcessGuideTable(g)
        for _, st in ipairs(result.steps) do assert(not BQ.StepContainsQuest(st,98530)) end
        BQ.db.profile.recoverCompletedTurnins=false
        result=rxp.ProcessGuideTable(source("Turn-in disabled"))
        for _, st in ipairs(result.steps) do assert(not BQ.StepContainsQuest(st,98530)) end
        clearCompleted()
    end)
    run("A silently omitted objective prevents the whole task from being accepted", function()
        local step=T.MakeStep(99555,{".complete 1001,1"})
        local valid,reason=BQ.StepSynthesizer:ValidateTaskSteps({questId=1001,stage="complete",objIndices={1,2}},{step})
        assert(not valid and reason=="missing_quest_objective")
    end)
    run("Merged hub steps preserve identities for newly focused and previously unmerged stages", function()
        local first=T.MakeStep(10101,{".goto 1426,10,10", ".turnin 1001 >> First"})
        local second=T.MakeStep(10102,{".goto 1426,10,10", ".accept 1002 >> Second"})
        first.rxpbq={questId=1001,targetQuestId=1001,stage="turnin"}
        second.rxpbq={questId=1002,targetQuestId=1002,stage="accept"}
        local merged=BQ.StepSynthesizer:MergeSameHubSteps({first,second})
        assert(#merged==1 and R:StepHasIdentity(merged[1],10101) and R:StepHasIdentity(merged[1],10102))
    end)
    run("Diagnostic copy window renders selectable text without writing or sending anything", function()
        local old=_G.CreateFrame
        _G.CreateFrame=function(...)
            local frame=old(...)
            frame.TitleText={SetText=function(self,text) self.text=text end}
            frame.SetMovable=function() end frame.RegisterForDrag=function() end
            frame.StartMoving=function() end frame.StopMovingOrSizing=function() end
            frame.SetMultiLine=function() end frame.SetAutoFocus=function() end frame.SetFontObject=function() end
            frame.SetFocus=function() end frame.HighlightText=function(self) self.selected=true end
            frame.SetText=function(self,text) self.text=text end
            return frame
        end
        BQ.diagnosticFrame=nil
        local text=BQ:ShowDiagnosticReport()
        assert(BQ.diagnosticFrame:IsShown() and BQ.diagnosticFrame.edit.selected)
        assert(BQ.diagnosticFrame.edit.text==text and text:find("GuideWeaver diagnostic",1,true))
        BQ.diagnosticFrame:Hide() _G.CreateFrame=old
    end)
    run("The native progress hook preserves the original save and records the source anchor", function()
        local previous,hook=rxp.SaveGuideProgress,R.progressHookInstalled
        local saved
        rxp.SaveGuideProgress=function(_,index,id) saved={index,id} end
        R.progressHookInstalled=false
        R:InstallProgressHook()
        local g=source("Native save")
        local st=T.MakeStep(66555,{".accept 1001 >> Woven"})
        st.rxpbq={questId=1001,stage="accept"}
        table.insert(g.steps,1,st)
        rxp.SaveGuideProgress(g,1,66555)
        assert(saved[1]==1 and saved[2]==66555)
        local progress=BQ.charDb.char.weaveProgress[g.key]
        assert(progress.stepId==66555 and progress.anchor.stepId==99501)
        rxp.SaveGuideProgress,R.progressHookInstalled=previous,hook
    end)
    run("Starting a bridge cannot overwrite an active excursion", function()
        local g=bridge()
        rxp.currentGuide=g
        local action={rootQuestId=9101}
        BQ.charDb.char.activeExcursion=action
        assert(not BQ.ChapterBridge:StartBridge(1))
        assert(BQ.charDb.char.activeExcursion==action and not BQ.charDb.char.activeBridge)
        T.quests[98520]=nil
    end)
end
