return function(T)
    local BQ, R, rxp = T.BQ, T.BQ.Reliability, T.rxp
    local function isolated(name, fn)
        T.RunTest(name, function()
            local char, report, timers = BQ.charDb.char, BQ.lastReport, _G.C_Timer
            local reload, scan = BQ.RequestGuideReload, BQ.RequestAutomaticScan
            BQ.charDb.char = {ignoredQuests={},forcedQuests={},dismissedAlerts={}}
            BQ.automaticScanScheduled, BQ.refreshTemplatesPending = nil, nil
            fn()
            BQ.charDb.char, BQ.lastReport, _G.C_Timer = char, report, timers
            BQ.RequestGuideReload, BQ.RequestAutomaticScan = reload, scan
            BQ.automaticScanScheduled, BQ.refreshTemplatesPending = nil, nil
        end)
    end
    isolated("Every unresolved card supports Ignore and Restore without abandoning a quest", function()
        local issue=R:Issue({questId=989999,name="Unknown quest",blocksGuide=true},"unknown_quest","test")
        BQ.lastReport={issues={issue},candidates={issue},questLogCount=8,questLogMax=20}
        BQ.RequestGuideReload=function() BQ:PopulateDrawer() end
        BQ:ToggleInspector(true,"guide")
        local row
        for _, candidate in ipairs(BQ.drawerFrame.rows) do
            if candidate:IsShown() and candidate.btn1.label.txt=="Review" then row=candidate break end
        end
        assert(row and row.btn2.label.txt=="Ignore")
        row.btn2.scripts.OnClick()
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
        _G.C_Timer={After=function(_,fn) callbacks[#callbacks+1]=fn end}
        BQ.RequestGuideReload=function() count=count+1 end
        BQ.GuideStepIndex.cache[999999]=false
        BQ:RequestAutomaticScan("First")
        BQ:RequestAutomaticScan("Database ready",true)
        BQ:RequestAutomaticScan("Quest changed")
        assert(#callbacks==1 and count==0)
        callbacks[1]()
        assert(count==1 and BQ.GuideStepIndex.cache[999999]==nil)
        assert(BQ.lastScanReason=="Quest changed")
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
        BQ.RequestAutomaticScan=function(_,reason,templates) reasons[#reasons+1]={reason,templates} end
        for _,event in ipairs({"QUEST_ACCEPTED","QUEST_REMOVED","QUEST_TURNED_IN","PLAYER_ENTERING_WORLD","ZONE_CHANGED_NEW_AREA"}) do
            assert(T.events[event],event.." has no listener")
            T.events[event](event,1,999999)
        end
        assert(#reasons==5 and reasons[4][2]==true)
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
        assert(#after==3 and after[1][1]==2 and after[3][1]==15)
        for _,entry in ipairs(after) do entry[2]() end
        assert(#reasons==3 and reasons[3][2])
        tick() assert(#reasons==4)
        tick() assert(#reasons==4,"Standing still must not repeatedly rebuild")
        pos={instance=1,wx=300,wy=0,x=50.1,y=50}
        tick() assert(#reasons==5,"300 world yards should cause route reconsideration")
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
        tick(timer) tick(timer) tick(timer)
        assert(P.indexReady and count==1)
        for k in pairs(P) do if saved[k]==nil then P[k]=nil end end
        for k,v in pairs(saved) do P[k]=v end
        BQ.Adapter.QuestieDB,_G.LibQuestieDB=original,lib
    end)

end
