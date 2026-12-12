return function(T)
    local BQ, R, rxp = T.BQ, T.BQ.Reliability, T.rxp
    local popup
    local function isolated(name, fn)
        T.RunTest(name, function()
            local char, report, timers, time = BQ.charDb.char, BQ.lastReport, _G.C_Timer, _G.GetTime
            local interaction = BQ.questInteractionOpen
            BQ.questInteractionOpen = nil
            local reload, scan = BQ.RequestGuideReload, BQ.RequestAutomaticScan
            local dialogs,show=_G.StaticPopupDialogs,_G.StaticPopup_Show
            _G.StaticPopupDialogs={}
            _G.StaticPopup_Show=function(name,message,_,data) popup={dialog=_G.StaticPopupDialogs[name],message=message,data=data} return popup end
            BQ.charDb.char = {ignoredQuests={},forcedQuests={},dismissedAlerts={}}
            BQ.automaticScanScheduled, BQ.refreshTemplatesPending, BQ.majorScanPending = nil, nil, nil
            fn()
            BQ.charDb.char, BQ.lastReport, _G.C_Timer, _G.GetTime = char, report, timers, time
            BQ.questInteractionOpen = interaction
            BQ.RequestGuideReload, BQ.RequestAutomaticScan = reload, scan
            _G.StaticPopupDialogs,_G.StaticPopup_Show=dialogs,show
            BQ.automaticScanScheduled, BQ.refreshTemplatesPending, BQ.majorScanPending = nil, nil, nil
        end)
    end
    isolated("Every unresolved card supports a dismissal warning and Restore without abandoning a quest", function()
        local issue=R:Issue({questId=989999,name="Unknown quest",blocksGuide=true},"unknown_quest","test")
        BQ.lastReport={issues={issue},candidates={issue},questLogCount=8,questLogMax=20}
        BQ.RequestGuideReload=function() BQ:PopulateDrawer() end
        BQ:ToggleInspector(true,"guide")
        local row
        for _, candidate in ipairs(BQ.drawerFrame.rows) do
            if candidate:IsShown() and candidate.btn1.label.txt=="Review" then row=candidate break end
        end
        assert(row and row.dismissBtn:IsShown())
        row.dismissBtn.scripts.OnClick()
        assert(not BQ:GetQuestOverride(989999),"Dismissing must warn before saving the choice")
        popup.dialog.OnAccept(nil,popup.data)
        assert(BQ:GetQuestOverride(989999)=="ignore")
        local groups=BQ:GetGuideCardGroups(BQ.lastReport)
        assert(#groups.attention==0 and #groups.hidden==1,"Ignored issue still notifies or duplicates")
        BQ.showSkippedInDrawer=true
        BQ:PopulateDrawer()
        assert(row.btn2.label.txt=="Restore")
        row.btn2.scripts.OnClick()
        assert(BQ:GetQuestOverride(989999)==nil and #BQ:GetGuideCardGroups(BQ.lastReport).attention==1)
        BQ.showSkippedInDrawer=false
    end)
    isolated("Woven notes explain the prerequisite, route reason and chain with a direct chain target", function()
        local guide={key="UX||Woven hover",name="Woven hover",group="UX",steps={
            T.MakeStep(19801,{".goto 1426,10,10",">>Town"}),
            T.MakeStep(19802,{".goto 1426,25,10",".accept 1002 >> Target"}),
        }}
        local result=rxp.ProcessGuideTable(guide)
        local found=false
        for _,step in ipairs(result.steps) do
            for _,element in ipairs(step.elements) do
                if element.rxpbqHelp and element.rxpbqHelp.chainQuestId==1002 then
                    found=true
                    local help=element.rxpbqHelp
                    assert(element.tag and element.questId,"Help must belong to a quest paragraph")
                    assert(help.tooltip:find("Locations for",1,true) and help.tooltip:find("(this step):",1,true))
                    assert(help.tooltip:find("Why:",1,true))
                    assert(help.tooltip:find("Why this weave?",1,true) and help.tooltip:find("Chain:",1,true))
                    assert(help.tooltip:find(T.quests[1002].name,1,true))
                    local reason
                    for _,candidate in ipairs(BQ.lastReport.candidates) do if candidate.targetQuestId==1002 then reason=candidate.reason end end
                    assert(reason and help.tooltip:find(reason,1,true),"Hover omitted the actual routing decision")
                end
            end
        end
        assert(found,"The actual woven prerequisite lacks its hover note")
    end)
    isolated("Merged hub stops keep contextual help attached to each quest paragraph", function()
        local function step(id,target)
            local note={tag="accept",questId=id,text="Accept quest",rxpbqHelp={chainQuestId=target,tooltip="Reason "..target}}
            local out={stepId=id,rxpbq={questId=id,targetQuestId=target,stage="accept"},elements={
                {tag="goto",wx=200,wy=200,instance=0},note,
            }}
            note.step=out return out
        end
        local merged=BQ.StepSynthesizer:MergeSameHubSteps({step(1001,1002),step(1003,1002),step(2001,2002)})
        assert(#merged==1)
        local targets,count={},0
        for _,element in ipairs(merged[1].elements) do
            if element.rxpbqHelp then
                targets[element.rxpbqHelp.chainQuestId]=true count=count+1
                assert(element.step==merged[1] and element.rxpbqHelp.tooltip and element.questId)
            end
        end
        assert(count==3 and targets[1002] and targets[2002],"Every quest paragraph must retain its own chain reference")
    end)
    isolated("Woven hover shows actual pickup, objective and turn-in locations before the reason", function()
        local zone,authored=BQ.Adapter.GetZoneName,BQ.GuideStepIndex.GetAuthoredStages
        BQ.Adapter.GetZoneName=function() return "Dun Morogh" end
        BQ.GuideStepIndex.GetAuthoredStages=function() return nil end
        local tasks=BQ.ChainResolver:BuildQuestStageTasks(1001,{uiMapId=1426,x=10,y=10,wx=200,wy=200,instance=0},{},999,true)
        assert(tasks and #tasks==3)
        local candidate={targetQuestId=1002,targetQuestName=T.quests[1002].name,tasks=tasks,chainQuestIds={1001},reason="Required before the next guide quest"}
        local steps=BQ.StepSynthesizer:SynthesizeStepsForTask(tasks[1],candidate,{group="UX"})
        local note
        for _,element in ipairs(steps[1].elements) do if element.rxpbqHelp then note=element.rxpbqHelp end end
        assert(note)
        assert(note.tooltip:find("Pick up (this step): Captain Belgrum: Dun Morogh (10.0, 10.0)",1,true))
        assert(note.tooltip:find("Objectives:",1,true) and note.tooltip:find("(25.0, 10.0)",1,true))
        assert(note.tooltip:find("Turn in: Captain Belgrum: Dun Morogh (10.0, 10.0)",1,true))
        assert(note.tooltip:find("Locations for",1,true)<note.tooltip:find("Why:",1,true))
        assert(note.tooltip:find(candidate.reason,1,true))
        BQ.Adapter.GetZoneName,BQ.GuideStepIndex.GetAuthoredStages=zone,authored
    end)
    isolated("Authored hover locations use the actual instruction and do not invent locations from the previous stop", function()
        local zone,authored=BQ.Adapter.GetZoneName,BQ.GuideStepIndex.GetAuthoredStages
        local id=989997
        local old=T.quests[id]
        T.quests[id]={name="Authored destination",requiredLevel=1,questLevel=25,finishedBy={{999999}}}
        BQ.Adapter:InvalidateCache()
        BQ.Adapter.GetZoneName=function() return "Dun Morogh" end
        BQ.GuideStepIndex.GetAuthoredStages=function(_,quest_id)
            if quest_id==id then return {
                turnin=T.MakeStep(19701,{".goto 1426,50,10",".turnin "..id.." >> Deliver"}),
                complete={T.MakeStep(19702,{".complete "..id..",1"})},
            } end
        end
        local task={questId=id,questName="Authored destination",stage="turnin",loc={uiMapId=1426,x=10,y=10,name="Previous NPC"}}
        local candidate={targetQuestId=id,targetQuestName=task.questName,tasks={task},reason="Missing guide preparation"}
        local steps=BQ.StepSynthesizer:SynthesizeStepsForTask(task,candidate,{group="UX"})
        local note
        for _,element in ipairs(steps[1].elements) do if element.rxpbqHelp then note=element.rxpbqHelp end end
        assert(note.tooltip:find("Turn in (this step): Dun Morogh (50.0, 10.0)",1,true))
        assert(not note.tooltip:find("Previous NPC",1,true) and not note.tooltip:find("(10.0, 10.0)",1,true))
        task.stage="complete" task.objectives={} task.objIndices={1}
        steps=BQ.StepSynthesizer:SynthesizeStepsForTask(task,candidate,{group="UX"})
        for _,element in ipairs(steps[1].elements) do if element.rxpbqHelp then note=element.rxpbqHelp end end
        assert(note.tooltip:find("Objectives (this step): Location unavailable",1,true))
        T.quests[id]=old
        BQ.Adapter.GetZoneName,BQ.GuideStepIndex.GetAuthoredStages=zone,authored
        BQ.Adapter:InvalidateCache()
    end)
    isolated("Woven note hover and click reuse the chain viewer without leaking onto recycled quest rows", function()
        local create,tooltip,open=_G.CreateFrame,_G.GameTooltip,BQ.OpenChainLootWindow
        local owner,shown,selected,lines=nil,false,nil,{}
        _G.GameTooltip={IsForbidden=function() return false end,SetOwner=function(_,value) owner=value end,
            GetOwner=function() return owner end,ClearLines=function() lines={} end,
            AddLine=function(_,value) lines[#lines+1]=value end,Show=function() shown=true end,Hide=function() shown=false end}
        _G.CreateFrame=function(...)
            local frame=create(...)
            frame.SetAllPoints=function() end
            return frame
        end
        BQ.OpenChainLootWindow=function(_,quest_id) selected=quest_id end
        local row={GetFrameLevel=function() return 10 end,element={tag="accept",questId=1001,rxpbqHelp={chainQuestId=1002,tooltip="Needed for the next quest"}}}
        BQ:BindWovenNoteRow(row)
        local button=row.guideWeaverNoteButton
        assert(button and button:IsShown())
        assert(button.width==16 and button.height==16,"Hover/click target must stay compact")
        button.scripts.OnEnter(button)
        assert(button.label.txt=="|cff55ddff?|r","Help must use GuideWeaver blue")
        assert(shown and lines[1]==row.element.rxpbqHelp.tooltip)
        button.scripts.OnClick()
        assert(selected==1002)
        button.scripts.OnLeave(button) assert(not shown)
        row.element={tag="accept",questId=1003}
        BQ:BindWovenNoteRow(row)
        assert(not button:IsShown())
        selected=nil button.scripts.OnClick() assert(not selected)
        row.element={rxpbqHelp={chainQuestId=2002,tooltip="Another chain"}}
        BQ:BindWovenNoteRow(row)
        assert(row.guideWeaverNoteButton==button and button:IsShown())
        button.scripts.OnClick() assert(selected==2002)
        _G.CreateFrame,_G.GameTooltip,BQ.OpenChainLootWindow=create,tooltip,open
    end)
    isolated("Optional distant and next-chapter cards do not inflate the attention count", function()
        local report={issues={},candidates={
            {targetQuestId=1,decision="RECOMMENDED_SKIP",blocksGuide=false},
            {targetQuestId=2,decision="UNRESOLVED",isLookahead=true,blocksGuide=true},
            {targetQuestId=3,decision="UNRESOLVED",blocksGuide=true},
            {targetQuestId=4,decision="PENDING_PROMPT",blocksGuide=true},
            {targetQuestId=5,decision="INJECT",inject=true},
        }}
        local groups=BQ:GetGuideCardGroups(report)
        assert(#groups.attention==2 and #groups.optional==2 and #groups.woven==1)
        BQ.charDb.char.dismissedAlerts[3]=true
        groups=BQ:GetGuideCardGroups(report)
        assert(#groups.attention==1 and #groups.hidden==1)
        BQ.charDb.char.ignoredQuests[999991]=true
        groups=BQ:GetGuideCardGroups({candidates={},issues={}})
        assert(#groups.hidden==2 and #groups.attention==0,"Saved choices must remain restorable after switching guides")
    end)
    isolated("Automatic refresh coalesces event storms and honors a later readiness refresh", function()
        local callbacks,count={},0
        local now=0
        _G.GetTime=function() return now end
        _G.C_Timer={After=function(_,fn) callbacks[#callbacks+1]=fn end}
        BQ.RequestGuideReload=function() count=count+1 end
        BQ.GuideStepIndex.cache[999999]=false
        BQ:RequestAutomaticScan("First")
        BQ:RequestAutomaticScan("Database ready",true)
        BQ:RequestAutomaticScan("Quest changed")
        assert(#callbacks==1 and count==0)
        now=1 callbacks[1]()
        assert(count==1 and BQ.GuideStepIndex.cache[999999]==nil)
        assert(BQ.lastScanReason=="Quest changed")
    end)
    isolated("Late events extend the quiet period and quest conversations hold the refresh", function()
        local callbacks,now,count={},0,0
        _G.GetTime=function() return now end
        _G.C_Timer={After=function(delay,fn) callbacks[#callbacks+1]={delay,fn} end}
        BQ.RequestGuideReload=function() count=count+1 end
        BQ:RequestAutomaticScan("First turn-in")
        now=0.7 BQ:RequestAutomaticScan("Second turn-in")
        now=0.8 callbacks[1][2]()
        assert(count==0 and #callbacks==2,"A late event must extend the settling delay")
        T.events.QUEST_COMPLETE()
        now=1.6 callbacks[2][2]()
        assert(count==0 and #callbacks==3,"The open turn-in window must not be rebuilt")
        T.events.QUEST_FINISHED()
        now=2.5 callbacks[3][2]()
        assert(count==0 and BQ.routeScanPending and not BQ.automaticScanScheduled)
    end)
    isolated("Manual quest checkoff survives rebuilds and Restore resumes weaving", function()
        local g={key="UX||Manual skip",name="Manual skip",group="UX",steps={
            T.MakeStep(19901,{".goto 1426,10,10",">>Town"}),
            T.MakeStep(19902,{".goto 1426,25,10", ".accept 1002 >> Target"}),
        }}
        BQ.RequestGuideReload=function() end
        local before=rxp.ProcessGuideTable(g)
        local element
        for _,st in ipairs(before.steps) do
            for _,el in ipairs(st.elements) do
                if st.rxpbq and el.questId==1001 and el.tag=="accept" then element=el break end
            end
        end
        assert(element,"Fixture must contain a real woven prerequisite")
        local button={GetParent=function() return {element=element} end,GetChecked=function() return true end}
        R:RememberManualSkip(button)
        assert(BQ:GetQuestOverride(1001)=="ignore")
        for pass=1,2 do
            local after=rxp.ProcessGuideTable(g)
            for _,st in ipairs(after.steps) do assert(not BQ.StepContainsQuest(st,1001),"Ignored quest returned on rebuild") end
        end
        BQ:SetQuestOverride(1001,nil)
        local restored=rxp.ProcessGuideTable(g)
        local found=false
        for _,st in ipairs(restored.steps) do if BQ.StepContainsQuest(st,1001) then found=true end end
        assert(found,"Restore must allow the prerequisite again")
    end)
    isolated("Shared-hub checkoff ignores only the clicked quest and never normal completion", function()
        BQ.RequestGuideReload=function() end
        local step={rxpbq={questId=1001,mergedQuestIds={1001,1003}}}
        local element={step=step,questId=1003,tag="accept"}
        local checked=true
        local button={GetParent=function() return {element=element} end,GetChecked=function() return checked end}
        R:RememberManualSkip(button)
        assert(BQ:GetQuestOverride(1003)=="ignore" and not BQ:GetQuestOverride(1001))
        BQ:SetQuestOverride(1003,nil)
        element.completed=true R:RememberManualSkip(button)
        assert(not BQ:GetQuestOverride(1003))
        element.completed=nil checked=false R:RememberManualSkip(button)
        checked=true element.tag="goto" R:RememberManualSkip(button)
        element.tag="accept" step.rxpbq=nil R:RememberManualSkip(button)
        assert(not BQ:GetQuestOverride(1003),"Auto completion, unchecks, navigation and stock steps must not reject quests")
    end)
    isolated("Pooled checkbox hooks run once and preserve native click handling", function()
        BQ.RequestGuideReload=function() end
        local element={questId=1001,tag="complete",step={rxpbq={questId=1001}}}
        local hooks={}
        local button={GetParent=function() return {element=element} end,GetChecked=function() return true end,
            HookScript=function(_,event,fn) assert(not hooks[event],"Duplicate pooled hook") hooks[event]=fn end}
        R:HookManualSkipButton(button) R:HookManualSkipButton(button)
        hooks.PreClick(button)
        -- RXP's OnComplete may change the element before our PostClick hook.
        element.skip,element.completed=true,true
        hooks.PostClick(button)
        assert(BQ:GetQuestOverride(1001)=="ignore")
    end)
    isolated("Modern RXP row binding installs the checkbox hook without replacing native handlers", function()
        local binder,installed=rxp.BindActiveStepElement,R.manualSkipHookInstalled
        local calls,hooks=0,{}
        local row={button={HookScript=function(_,event,fn) hooks[event]=fn end}}
        rxp.BindActiveStepElement=function(frame,step,element,index)
            assert(frame==row and index==2) calls=calls+1 frame.element=element return "native"
        end
        R.manualSkipHookInstalled=nil R:InstallManualSkipHook()
        local result=rxp.BindActiveStepElement(row,{}, {},2)
        assert(result=="native" and calls==1 and hooks.PreClick and hooks.PostClick)
        rxp.BindActiveStepElement,R.manualSkipHookInstalled=binder,installed
    end)
    isolated("Legacy RXP hooks both existing and newly created pooled checkboxes", function()
        local binder,setstep,frame,installed=rxp.BindActiveStepElement,rxp.SetStep,rxp.RXPFrame,R.manualSkipHookInstalled
        local hooks=0
        local function row() return {button={HookScript=function() hooks=hooks+1 end}} end
        local pool={{elements={row()}}}
        rxp.BindActiveStepElement=nil
        rxp.RXPFrame={CurrentStepFrame={framePool=pool}}
        rxp.SetStep=function(index) assert(index==3) pool[1].elements[2]=row() return "native" end
        R.manualSkipHookInstalled=nil R:InstallManualSkipHook()
        assert(hooks==2)
        assert(rxp.SetStep(3)=="native" and hooks==4)
        rxp.BindActiveStepElement,rxp.SetStep,rxp.RXPFrame,R.manualSkipHookInstalled=binder,setstep,frame,installed
    end)
    isolated("Rejecting a quest in an explicit detour pauses it instead of regenerating the quest", function()
        BQ.RequestGuideReload=function() end
        local notice=R.notice
        local action={rootQuestId=1001}
        BQ.charDb.char.activeExcursion=action
        local element={questId=1001,tag="accept",step={rxpbq={questId=1001},rxpbqExcursion=true}}
        R:RememberManualSkip({GetParent=function() return {element=element} end,GetChecked=function() return true end})
        assert(action.suspended and BQ:GetQuestOverride(1001)=="ignore")
        assert(R.notice:find("Restore",1,true))
        R.notice=notice
    end)
    isolated("Minor updates preserve live step objects even when new route instructions are waiting", function()
        local oldGuide,oldSource=rxp.currentGuide,rxp.currentGuideSource
        local g={key="UX||Stable route",name="Stable route",group="UX",steps={T.MakeStep(19910,{">>Travel"})}}
        rxp.currentGuide=nil
        rxp.currentGuide=rxp.ProcessGuideTable(g)
        local current=rxp.currentGuide
        current.steps[1].elements[1].skip=true
        current.steps[1].elements[1].text="Live progress text set by RXP"
        local reloads=0
        BQ.RequestGuideReload=function() reloads=reloads+1 end
        BQ:RefreshLightweightState()
        BQ:RefreshLightweightState()
        assert(reloads==0 and rxp.currentGuide==current and current.steps[1].elements[1].skip)
        g.steps[1].elements[1].text="A changed instruction"
        BQ:RefreshLightweightState()
        assert(reloads==0 and BQ.routeScanPending,"Even a changed plan must wait for a major event")
        rxp.currentGuide,rxp.currentGuideSource=oldGuide,oldSource
    end)
    isolated("Guide reload saves do not schedule another automatic rebuild", function()
        local previous,flag=BQ.lastObservedProgress,BQ.guideReloadInProgress
        local scans=0
        BQ.RequestAutomaticScan=function() scans=scans+1 end
        local guide={key="UX||Reload save",steps={T.MakeStep(19920,{">>Continue"})}}
        BQ.guideReloadInProgress=true
        R:RememberProgress(guide,1,19920)
        assert(scans==0 and BQ.lastObservedProgress==guide.key..":19920")
        BQ.guideReloadInProgress=nil
        R:RememberProgress(guide,1,19921)
        assert(scans==1,"Real progress after a reload must still be observed")
        BQ.lastObservedProgress,BQ.guideReloadInProgress=previous,flag
    end)
    isolated("Quest log completion triggers a refresh; unchanged log events do not", function()
        local count=0
        BQ.RequestAutomaticScan=function() count=count+1 end
        local previous=BQ.questLogScanSignature
        BQ.questLogScanSignature=nil
        T.active[989998]=true
        T.complete[989998]=nil
        BQ:CheckQuestLogForChanges()
        BQ:CheckQuestLogForChanges()
        assert(count==1)
        T.complete[989998]=true
        BQ:CheckQuestLogForChanges()
        assert(count==2,"Ready turn-in was not noticed")
        T.active[989998],T.complete[989998]=nil,nil
        BQ.questLogScanSignature=previous
    end)
    isolated("All quest changes and world/zone changes are automatically observed", function()
        local reasons={}
        BQ.RequestAutomaticScan=function(_,reason,templates,major) reasons[#reasons+1]={reason,templates,major} end
        for _,event in ipairs({"QUEST_ACCEPTED","QUEST_REMOVED","QUEST_TURNED_IN","PLAYER_ENTERING_WORLD","ZONE_CHANGED_NEW_AREA"}) do
            assert(T.events[event],event.." has no listener")
            T.events[event](event,1,999999)
        end
        assert(#reasons==5 and reasons[4][3] and reasons[5][3] and not reasons[1][3])
    end)
    isolated("Login retries readiness and movement checks use world yards, not zone percentages", function()
        local after,tick,reasons={},nil,{}
        local started,ticker=BQ.automaticScanningStarted,BQ.routeScanTicker
        local ready=BQ.PayoffAnalyzer.indexReady
        BQ.PayoffAnalyzer.indexReady=true
        local posMethod,logMethod=BQ.Adapter.GetPlayerRoutePosition,BQ.CheckQuestLogForChanges
        local guide,oldPos=rxp.currentGuide,BQ.lastRouteScanPosition
        rxp.currentGuide={name="Route",steps={}}
        BQ.automaticScanningStarted=nil
        _G.C_Timer={After=function(delay,fn) after[#after+1]={delay,fn} end,
            NewTicker=function(delay,fn) assert(delay==15) tick=fn return {} end}
        BQ.RequestAutomaticScan=function(_,reason,templates) reasons[#reasons+1]={reason,templates} end
        BQ.CheckQuestLogForChanges=function() end
        local pos={instance=1,wx=0,wy=0,x=50,y=50}
        BQ.Adapter.GetPlayerRoutePosition=function() return pos end
        BQ.lastRouteScanPosition=nil
        BQ:StartAutomaticScanning()
        assert(#after==1 and after[1][1]==2)
        for _,entry in ipairs(after) do entry[2]() end
        assert(#reasons==1 and not reasons[1][2],"Readiness must not repeatedly reset static indexes")
        tick() assert(#reasons==2)
        tick() assert(#reasons==2,"Standing still must not repeatedly rebuild")
        pos={instance=1,wx=300,wy=0,x=50.1,y=50}
        tick() assert(#reasons==3,"300 world yards should queue light route reconsideration")
        BQ.Adapter.GetPlayerRoutePosition,BQ.CheckQuestLogForChanges=posMethod,logMethod
        BQ.PayoffAnalyzer.indexReady=ready
        BQ.automaticScanningStarted,BQ.routeScanTicker=started,ticker
        rxp.currentGuide,BQ.lastRouteScanPosition=guide,oldPos
    end)
    isolated("Saving the same guide step repeatedly does not create a refresh loop", function()
        local count=0
        BQ.RequestAutomaticScan=function() count=count+1 end
        local previous=BQ.lastObservedProgress
        BQ.lastObservedProgress=nil
        local guide={key="UX||Progress",steps={T.MakeStep(19001,{">>One"}),T.MakeStep(19002,{">>Two"})}}
        R:RememberProgress(guide,1,19001)
        R:RememberProgress(guide,1,19001)
        assert(count==1)
        R:RememberProgress(guide,2,19002)
        assert(count==2)
        BQ.lastObservedProgress=previous
    end)
    isolated("Controls use readable labels and hiding/showing additions preserves guide position", function()
        BQ:ToggleInspector(true,"guide")
        BQ.previewStockMode=true BQ:PopulateDrawer()
        assert(BQ.drawerFrame.stockBtn.label.txt=="Show added steps")
        BQ.previewStockMode=false BQ:PopulateDrawer()
        assert(BQ.drawerFrame.stockBtn.label.txt=="Hide added steps")
        -- Existing progress tests exercise real hide/show anchor restoration.
        for _, row in ipairs(BQ.drawerFrame.rows) do
            if row:IsShown() then assert(row.btn1.label.txt~="Copy" and row.btn2.label.txt~="Copy") end
        end
    end)
    isolated("An empty database is retried instead of permanently marking the reward index ready", function()
        local P=BQ.PayoffAnalyzer
        local original,lib=BQ.Adapter.QuestieDB,_G.LibQuestieDB
        local ready,started=P.indexReady,P.indexStarted
        _G.LibQuestieDB=nil
        BQ.Adapter.QuestieDB={QuestPointers={},ItemPointers={}}
        P.indexReady,P.indexStarted=false,false
        assert(P:EnsureReverseIndex()==false and not P.indexReady and not P.indexStarted)
        BQ.Adapter.QuestieDB,_G.LibQuestieDB=original,lib
        P.indexReady,P.indexStarted=ready,started
    end)
    isolated("Background index completion refreshes even an initially empty guide report", function()
        local P=BQ.PayoffAnalyzer
        local saved={}
        for k,v in pairs(P) do saved[k]=v end
        local original,lib=BQ.Adapter.QuestieDB,_G.LibQuestieDB
        local pointers={}
        for n=1,2501 do pointers[n]=true end
        _G.LibQuestieDB=nil
        BQ.Adapter.QuestieDB={QuestPointers=pointers,ItemPointers={},QueryQuestSingle=function() return nil end}
        local tick,count=nil,0
        _G.C_Timer={NewTicker=function(_,fn) tick=fn return {Cancel=function() end} end}
        BQ.RequestAutomaticScan=function(_,reason) assert(reason=="Quest index ready") count=count+1 end
        BQ.lastReport={issues={},candidates={},skippedCount=0,importantSkipCount=0}
        P.indexReady,P.indexStarted=false,false
        P.unlocksByQuest,P.rewardsByQuest={},{}
        assert(P:EnsureReverseIndex()==false and tick)
        local timer={Cancel=function() end}
        for n=1,27 do tick(timer) end
        assert(P.indexReady and count==1)
        for k in pairs(P) do if saved[k]==nil then P[k]=nil end end
        for k,v in pairs(saved) do P[k]=v end
        BQ.Adapter.QuestieDB,_G.LibQuestieDB=original,lib
    end)

end
