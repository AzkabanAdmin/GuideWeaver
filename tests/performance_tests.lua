return function(T)
    local BQ, rxp = T.BQ, T.rxp
    local function run(name, fn)
        T.RunTest(name, function()
            local saved={}
            for _,field in ipairs({"lastReport","automaticScanScheduled","majorScanPending","refreshTemplatesPending",
                "routeScanPending","wasOnTaxi","refreshStats","questInteractionOpen","lastObservedProgress","indexWorkUntil"}) do saved[field]=BQ[field] end
            BQ.automaticScanScheduled,BQ.majorScanPending,BQ.refreshTemplatesPending,BQ.questInteractionOpen=nil,nil,nil,nil
            local timers,time,profile,taxi,combat=_G.C_Timer,_G.GetTime,_G.debugprofilestop,_G.UnitOnTaxi,_G.InCombatLockdown
            fn()
            for _,field in ipairs({"lastReport","automaticScanScheduled","majorScanPending","refreshTemplatesPending",
                "routeScanPending","wasOnTaxi","refreshStats","questInteractionOpen","lastObservedProgress","indexWorkUntil"}) do BQ[field]=saved[field] end
            _G.C_Timer,_G.GetTime,_G.debugprofilestop,_G.UnitOnTaxi,_G.InCombatLockdown=timers,time,profile,taxi,combat
        end)
    end
    run("A 100-event routine burst does zero guide parsing, planning, catalog rebuilding or drawer rebuilding", function()
        local queue,now={},0
        _G.GetTime=function() return now end
        _G.C_Timer={After=function(_,fn) queue[#queue+1]=fn end}
        local replacements,heavy_calls={},0
        local function forbid(object,key)
            replacements[#replacements+1]={object,key,object[key]}
            object[key]=function() heavy_calls=heavy_calls+1 error("Heavy routine work: "..key) end
        end
        forbid(rxp,"ProcessGuideTable") forbid(rxp,"ReloadGuide")
        forbid(BQ.ChainResolver,"AnalyzeGuide") forbid(BQ.RoutePlanner,"PlanChain")
        forbid(BQ.StepSynthesizer,"SynthesizeStepsForTask") forbid(BQ.GuideStepIndex,"GetAuthoredStages")
        forbid(BQ.DungeonPrep,"EnsureCatalog") forbid(BQ.ExcursionManager,"EnsureClassQuestList")
        forbid(BQ.Adapter,"InvalidateCache") forbid(BQ,"PopulateDrawer")
        forbid(BQ.Adapter,"GetQuestData")
        local original=rxp.currentGuide
        local guide={key="Performance||Large guide",steps={}}
        for n=1,5000 do guide.steps[n]={stepId=900000+n,elements={}} end
        rxp.currentGuide=guide
        BQ.lastReport={candidates={{targetQuestId=989990,inject=true,tasks={{questId=1001,stage="accept"}}}},issues={},questLogMax=20}
        BQ.refreshStats={lightCount=0,fullCount=0}
        for n=1,20 do
            T.events.QUEST_ACCEPTED("QUEST_ACCEPTED",1,1001)
            T.events.QUEST_TURNED_IN("QUEST_TURNED_IN",1003)
            T.events.BAG_UPDATE_DELAYED()
            T.events.PLAYER_LEVEL_UP("PLAYER_LEVEL_UP",25)
            BQ.Reliability:RememberProgress(guide,n,guide.steps[n].stepId)
        end
        assert(#queue==1,"Routine event storms must coalesce")
        now=1 queue[1]()
        assert(BQ.refreshStats.lightCount==1 and BQ.refreshStats.fullCount==0)
        assert(heavy_calls==0,"A guarded error must not hide forbidden heavy work")
        assert(BQ.routeScanPending and rxp.currentGuide==guide and #guide.steps==5000)
        for _,entry in ipairs(replacements) do entry[1][entry[2]]=entry[3] end
        rxp.currentGuide=original
        print("[WORK] 100 routine events / 5000-step guide: 1 light refresh, 0 full parses/plans/reloads/catalog rebuilds")
    end)
    run("Light refreshes update acceptance and objective status without replacing native guide steps", function()
        local active,complete=T.active[1001],T.complete[1001]
        local candidate={targetQuestId=989990,inject=true,tasks={{questId=1001,stage="accept"},{questId=1001,stage="complete"}}}
        BQ.lastReport={candidates={candidate},issues={}}
        T.active[1001],T.complete[1001]=true,nil
        BQ:RefreshLightweightState()
        assert(not candidate.liveCompleted and BQ.lastReport.liveInjectedCount==1)
        T.complete[1001]=true
        BQ:RefreshLightweightState()
        assert(candidate.liveCompleted and BQ.lastReport.liveInjectedCount==0)
        assert(#BQ:GetGuideCardGroups(BQ.lastReport).woven==0)
        T.active[1001],T.complete[1001]=nil,nil
        BQ:RefreshLightweightState()
        assert(not candidate.liveCompleted,"An abandoned unfinished quest must become visible again")
        local turned_in=T.completed[989990]
        T.completed[989990]=true
        BQ:RefreshLightweightState()
        assert(candidate.liveCompleted,"Finishing the target must dismiss obsolete prerequisite suggestions")
        T.completed[989990]=turned_in
        T.active[1001],T.complete[1001]=active,complete
    end)
    run("Zoning remains a single full request even when routine events arrive later, and waits through combat", function()
        local queue,now,combat,calls={},0,true,0
        _G.GetTime=function() return now end
        _G.InCombatLockdown=function() return combat end
        _G.C_Timer={After=function(_,fn) queue[#queue+1]=fn end}
        local reload=BQ.RequestGuideReload
        BQ.RequestGuideReload=function() calls=calls+1 end
        T.events.ZONE_CHANGED_NEW_AREA()
        T.events.BAG_UPDATE_DELAYED()
        assert(#queue==1 and BQ.majorScanPending)
        now=1 queue[1]() assert(calls==0 and #queue==2)
        combat=false now=2 queue[2]()
        assert(calls==1 and not BQ.majorScanPending)
        BQ.RequestGuideReload=reload
    end)
    run("Taxi entry allows a full refresh once per flight, never on every travel heartbeat", function()
        local flying,calls=false,0
        local request=BQ.RequestAutomaticScan
        BQ.RequestAutomaticScan=function(_,reason,templates,major)
            assert(reason=="Flight started" and not templates and major) calls=calls+1
        end
        _G.UnitOnTaxi=function() return flying end
        BQ.wasOnTaxi=nil BQ:CheckFlightForScan() assert(calls==0)
        flying=true BQ:CheckFlightForScan() BQ:CheckFlightForScan() assert(calls==1)
        flying=false BQ:CheckFlightForScan()
        flying=true T.events.PLAYER_CONTROL_LOST() assert(calls==2)
        BQ.RequestAutomaticScan=request
    end)
    run("RXP quest-log previews bypass discovery while actual LoadGuide calls plan exactly once", function()
        local adapter,register,hook,load_hook,loading=BQ.Adapter.rxp,BQ.RegisterEvent,BQ.hookInstalled,BQ.runtimeLoadHookInstalled,BQ.loadingRuntimeGuide
        local process=BQ.Injector.ProcessRuntimeGuide
        local calls=0
        local fake={ProcessGuideTable=function(guide) return guide end}
        fake.LoadGuide=function(self,guide)
            self.currentGuide=self.ProcessGuideTable(guide)
            self.ProcessGuideTable({key="Performance||Internal preview",steps={}})
            return "loaded",guide
        end
        BQ.Adapter.rxp=fake BQ.RegisterEvent=nil BQ.hookInstalled=nil
        BQ.Injector.ProcessRuntimeGuide=function(_,guide) calls=calls+1 return guide end
        BQ:InstallInjectorHook()
        local guide={key="Performance||Preview",steps={{stepId=1,elements={}}}}
        fake.ProcessGuideTable(guide) assert(calls==0)
        local result,loaded=fake:LoadGuide(guide)
        assert(result=="loaded" and loaded==guide and calls==1 and not BQ.loadingRuntimeGuide)
        fake.ProcessGuideTable(guide) assert(calls==1)
        BQ.Injector.ProcessRuntimeGuide=process
        BQ.Adapter.rxp,BQ.RegisterEvent,BQ.hookInstalled,BQ.runtimeLoadHookInstalled,BQ.loadingRuntimeGuide=adapter,register,hook,load_hook,loading
    end)
    run("Automatic major scans reuse populated catalogs while manual cache resets still rebuild them", function()
        local D,E,P=BQ.DungeonPrep,BQ.ExcursionManager,BQ.PayoffAnalyzer
        local dungeons,by_id,built,class_ids,payoff=D.dungeons,D.dungeonById,D.catalogBuilt,E.classQuestIds,P.payoffCache
        local catalog,classes={{name="Cached dungeon"}},{1001}
        D.dungeons,D.dungeonById,D.catalogBuilt,E.classQuestIds=catalog,{},true,classes
        BQ.Adapter:InvalidateCache(true)
        assert(D.dungeons==catalog and D.catalogBuilt and E.classQuestIds==classes)
        BQ.Adapter:InvalidateCache()
        assert(D.dungeons~=catalog and not D.catalogBuilt and not E.classQuestIds)
        D.dungeons,D.dungeonById,D.catalogBuilt,E.classQuestIds,P.payoffCache=dungeons,by_id,built,class_ids,payoff
    end)
    run("Item-info arrivals and combat completion do not rebuild open inspectors", function()
        local ui,populate,chain,drawer,inspector,combat_pending=BQ.RefreshUI,BQ.PopulateDrawer,BQ.RefreshChainLootWindow,BQ.drawerFrame,BQ.chainLootFrame,BQ.reloadAfterCombat
        local calls=0
        BQ.drawerFrame={IsShown=function() return true end}
        BQ.chainLootFrame={IsShown=function() return true end}
        BQ.reloadAfterCombat=nil
        BQ.RefreshUI=function(_,status_only) assert(status_only) calls=calls+1 end
        BQ.PopulateDrawer=function() error("Routine event rebuilt drawer") end
        BQ.RefreshChainLootWindow=function() error("Routine event rebuilt chain") end
        T.events.GET_ITEM_INFO_RECEIVED()
        T.events.PLAYER_REGEN_ENABLED()
        assert(calls==2)
        BQ.RefreshUI,BQ.PopulateDrawer,BQ.RefreshChainLootWindow,BQ.drawerFrame,BQ.chainLootFrame,BQ.reloadAfterCombat=ui,populate,chain,drawer,inspector,combat_pending
    end)
    run("Background indexing obeys elapsed budget, pauses in combat, and visits every quest once", function()
        local P=BQ.PayoffAnalyzer
        local saved={} for key,value in pairs(P) do saved[key]=value end
        local database,lib,request=BQ.Adapter.QuestieDB,_G.LibQuestieDB,BQ.RequestAutomaticScan
        local pointers,visited={},{}
        for n=1,2501 do pointers[n]=true end
        local clock,queries,combat,tick,cancelled=0,0,true,nil,false
        local flying=false
        _G.GetTime=function() return 100 end
        _G.UnitOnTaxi=function() return flying end
        BQ.indexWorkUntil=90
        _G.debugprofilestop=function() return clock end
        _G.InCombatLockdown=function() return combat end
        _G.LibQuestieDB=nil
        BQ.Adapter.QuestieDB={QuestPointers=pointers,ItemPointers={},QueryQuestSingle=function(id,field)
            clock=clock+0.4 queries=queries+1
            if field=="preQuestSingle" then assert(not visited[id],"Quest indexed twice") visited[id]=true end
        end}
        BQ.RequestAutomaticScan=function(_,_,_,major) assert(not major,"Index completion must remain light") end
        _G.C_Timer={NewTicker=function(_,fn) tick=fn return {Cancel=function() cancelled=true end} end}
        P.indexReady,P.indexStarted=false,false P.unlocksByQuest,P.rewardsByQuest={},{}
        P:EnsureReverseIndex()
        local timer={Cancel=function() cancelled=true end}
        tick(timer) assert(queries==0)
        combat=false tick(timer) assert(queries==0,"Index work must pause outside a major-event window")
        flying=true tick(timer) assert(queries==4,"The 1.5ms budget should stop after two simulated quests")
        for n=1,1300 do if cancelled then break end tick(timer) end
        assert(cancelled and P.indexReady and queries==5002)
        for n=1,2501 do assert(visited[n],"A budget boundary lost a quest") end
        for key in pairs(P) do if saved[key]==nil then P[key]=nil end end
        for key,value in pairs(saved) do P[key]=value end
        BQ.Adapter.QuestieDB,_G.LibQuestieDB,BQ.RequestAutomaticScan=database,lib,request
    end)
end
