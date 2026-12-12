return function(T)
    local BQ,R,E,rxp=T.BQ,T.BQ.Reliability,T.BQ.ExcursionManager,T.rxp
    local popup
    local function run(name,fn)
        T.RunTest(name,function()
            local char,report,reload,chains=BQ.charDb.char,BQ.lastReport,BQ.RequestGuideReload,E.availableClassChains
            local notice,pending=R.notice,R.pendingRestore
            local dialogs,show,hook,create=_G.StaticPopupDialogs,_G.StaticPopup_Show,_G.hooksecurefunc,_G.CreateFrame
            local guide,source=rxp.currentGuide,rxp.currentGuideSource
            local tab,expanded,hidden=BQ.activeDrawerTab,BQ.expandedRowKey,BQ.showSkippedInDrawer
            BQ.charDb.char={ignoredQuests={},forcedQuests={},queuedClassQuests={},queuedDungeonQuests={}}
            BQ.lastReport={candidates={},issues={}} BQ.RequestGuideReload=function() end
            E.availableClassChains={} R.notice,R.pendingRestore=nil,nil
            BQ.activeDrawerTab,BQ.expandedRowKey,BQ.showSkippedInDrawer="guide",nil,false
            _G.StaticPopupDialogs={}
            _G.StaticPopup_Show=function(key,message,_,data) popup={dialog=_G.StaticPopupDialogs[key],message=message,data=data} return popup end
            fn()
            BQ.charDb.char,BQ.lastReport,BQ.RequestGuideReload,E.availableClassChains=char,report,reload,chains
            R.notice,R.pendingRestore=notice,pending
            _G.StaticPopupDialogs,_G.StaticPopup_Show,_G.hooksecurefunc,_G.CreateFrame=dialogs,show,hook,create
            rxp.currentGuide,rxp.currentGuideSource=guide,source
            BQ.activeDrawerTab,BQ.expandedRowKey,BQ.showSkippedInDrawer=tab,expanded,hidden
            BQ.Adapter:InvalidateCache()
        end)
    end
    local function seed_class()
        local ids={96123,96124,90029,90272}
        local old,pointers={},{}
        for _,id in ipairs(ids) do old[id]=T.quests[id] pointers[id]=BQ.Adapter.QuestieDB.QuestPointers[id] end
        local unit=_G.UnitClass
        _G.UnitClass=function() return "Druid","DRUID",11 end
        for i,id in ipairs(ids) do
            T.quests[id]={name=({"Gathering the Cure","Curing the Sick","Aquatic Form","Trial of the Sea Lion"})[i],
                requiredLevel=14,questLevel=14,requiredClasses=1024,zoneOrSort=-263,startedBy={{101}},finishedBy={{101}},xp=1000,
                objectives={{{102,"Objective",1}}}}
            BQ.Adapter.QuestieDB.QuestPointers[id]=true
        end
        T.quests[96123].nextQuestInChain=96124 T.quests[96124].preQuestSingle={96123}
        T.quests[90029].nextQuestInChain=90272 T.quests[90272].preQuestSingle={90029}
        BQ.Adapter:InvalidateCache()
        E.availableClassChains=E:ScanAvailableClassChains({uiMapId=1426,wx=200,wy=200,instance=0},{},1)
        return function()
            for _,id in ipairs(ids) do T.quests[id]=old[id] BQ.Adapter.QuestieDB.QuestPointers[id]=pointers[id] end
            _G.UnitClass=unit
        end
    end
    run("Gathering the Cure has a warned dismiss control, persists across scans and restores as one chain",function()
        local cleanup=seed_class()
        local char=BQ.charDb.char
        char.queuedClassQuests[96124]=true char.queuedDungeonQuests[96124]=true
        E.pendingMilestone={rootQuestId=96123,chainQuestIds={96123,96124},name="Gathering the Cure"}
        BQ:ToggleInspector(true,"guide")
        local row
        for _,item in ipairs(BQ.drawerFrame.rows) do if item:IsShown() and item.title.txt:find("Gathering the Cure",1,true) then row=item break end end
        assert(row and row.dismissBtn:IsShown(),"The class chain must expose the same dismiss control as other cards")
        row.dismissBtn.scripts.OnClick()
        assert(popup.message:find("class abilities",1,true) and popup.dialog.button2=="Keep")
        assert(not BQ:GetQuestOverride(96123),"The warning must not dismiss before confirmation")
        popup.dialog.OnAccept(nil,popup.data)
        assert(BQ:GetQuestOverride(96123)=="ignore" and BQ:GetQuestOverride(96124)=="ignore")
        assert(not char.queuedClassQuests[96124] and not char.queuedDungeonQuests[96124] and not E.pendingMilestone)
        local found_aquatic=false
        for _,chain in ipairs(E:ScanAvailableClassChains({wx=200,wy=200,instance=0},{},1)) do
            assert(chain.questId~=96123 and chain.questId~=96124,"A dismissed class chain returned after scanning")
            if chain.questId==90029 then found_aquatic=true end
        end
        assert(found_aquatic,"Dismissing Cure Poison must not suppress Aquatic Form")
        local groups=BQ:GetGuideCardGroups({candidates={},issues={}})
        assert(#groups.hidden==1 and groups.hidden[1].targetQuestId==96123,"A dismissed chain must have one restorable card")
        BQ:SetQuestOverride(96124,nil)
        assert(not BQ:GetQuestOverride(96123) and not BQ:GetQuestOverride(96124),"Restore from any member must restore the saved group")
        local found=false
        for _,chain in ipairs(E:ScanAvailableClassChains({wx=200,wy=200,instance=0},{},1)) do if chain.questId==96123 then found=true end end
        assert(found)
        char.queuedClassQuests[96124]=true
        BQ:SetQuestOverride(96123,"ignore")
        assert(not char.queuedClassQuests[96124],"A manual checkoff must not leave a hidden class-chain queue badge")
        BQ:SetQuestOverride(96123,nil)
        cleanup()
    end)
    run("Dismissing one stacked excursion preserves the unrelated chain and exact return anchor",function()
        local cleanup=seed_class()
        local anchor={guideKey="Dismiss||Guide",stepId=1}
        local excursion={rootQuestId=96123,rootQuestIds={96123,90029},chainIds={96123,96124,90029,90272},anchor=anchor}
        BQ.charDb.char.activeExcursion=excursion
        BQ:DismissQuestSuggestion(96123,{96123,96124},"Gathering the Cure")
        assert(BQ.charDb.char.activeExcursion==excursion and excursion.rootQuestId==90029)
        assert(#excursion.rootQuestIds==1 and excursion.anchor==anchor and not excursion.suspended)
        BQ:DismissQuestSuggestion(90029,{90029,90272},"Aquatic Form")
        assert(not BQ.charDb.char.activeExcursion and R.pendingRestore==anchor)
        cleanup()
    end)
    run("The dismissal warning snapshots its quest and chain before a pooled row can change",function()
        local ids={1001,1002}
        BQ:ConfirmSuggestionDismissal({questId=1001,name="Original chain",chainQuestIds=ids,payoff="Class reward"})
        ids[2]=2001
        assert(popup.message:find("Class reward",1,true) and popup.message:find("Quests stay in your log",1,true))
        assert(not BQ:GetQuestOverride(1001))
        popup.dialog.OnAccept(nil,popup.data)
        assert(BQ:GetQuestOverride(1002)=="ignore" and not BQ:GetQuestOverride(2001))
    end)
    run("Saved-return rows hide unused controls both when fresh and when reused after an expanded quest",function()
        BQ:ToggleInspector(true,"guide")
        local old_rows=BQ.drawerFrame.rows
        for _,row in ipairs(old_rows) do row:Hide() end
        BQ.drawerFrame.rows={}
        R.notice="Detour paused after a guide change. Open the source guide, then resume or dismiss the saved return point."
        R.pendingRestore={guideKey="Dismiss||Guide",stepId=1}
        BQ:PopulateDrawer()
        local row=BQ.drawerFrame.rows[1]
        assert(not row.detailDiv.shown and not row.detailText:IsShown() and not row.detailBtn1:IsShown() and not row.detailBtn2:IsShown())
        row.detailText:Show() row.detailBtn1:Show() row.detailBtn2:Show() row.detailDiv:Show()
        row.itemPills[1]=_G.CreateFrame("Button",nil,row) row.itemPills[1]:Show()
        BQ:PopulateDrawer()
        assert(not row.detailText:IsShown() and not row.detailBtn1:IsShown() and not row.detailBtn2:IsShown() and not row.itemPills[1]:IsShown())
        assert(row.height>=44)
        assert(row.dismissBtn:IsShown())
        row:Hide() BQ.drawerFrame.rows=old_rows
    end)
    run("Blue help sits at the paragraph's top right and reserves native V1/V2 text space without accumulating inset",function()
        local create=_G.CreateFrame
        _G.CreateFrame=function(...)
            local frame=create(...)
            frame.SetPoint=function(self,...) self.anchor={...} end
            return frame
        end
        _G.hooksecurefunc=function(object,key,callback)
            local original=object[key]
            object[key]=function(...) original(...) callback(...) end
        end
        local text={SetPoint=function(self,...) self.point={...} end,SetWidth=function(self,width) self.width=width end}
        local row={element={tag="accept",questId=1001,rxpbqHelp={chainQuestId=1002,tooltip="Location and reason"}},text=text,GetFrameLevel=function() return 10 end}
        BQ:BindWovenNoteRow(row)
        local button=row.guideWeaverNoteButton
        assert(button.label.txt=="|cff55ddff?|r" and button.anchor[1]=="TOPRIGHT" and button.anchor[2]==row)
        text:SetPoint("TOPRIGHT",row,"TOPRIGHT",0,-1) text:SetWidth(200)
        assert(text.point[4]==-18 and text.width==182)
        text:SetWidth(200) assert(text.width==182,"Native relayout must not keep shrinking the paragraph")
        text:SetPoint("RIGHT",row,-5,0) assert(text.point[4]==-23,"Legacy anchor form must also reserve space")
        row.element={tag="accept",questId=2001}
        BQ:BindWovenNoteRow(row)
        assert(not button:IsShown() and text.width==200 and text.point[4]==-5,"A recycled stock paragraph must regain its full width")
    end)
    run("Dismissed dungeon recommendations stay out of the dungeon list and Queue All",function()
        local D=BQ.DungeonPrep
        local built,dungeons,by_id=D.catalogBuilt,D.dungeons,D.dungeonById
        local dungeon={id=1581,name="Test dungeon",questIds={1002}}
        D.catalogBuilt,D.dungeons,D.dungeonById=true,{dungeon},{[1581]=dungeon}
        local before=D:EvaluateDungeon(1581)
        assert(before and #before.entries==1)
        BQ:DismissQuestSuggestion(1002,nil,"Assault the Hold")
        assert(#D:EvaluateDungeon(1581).entries==0 and D:QueueAllMissingForDungeon(1581)==0)
        BQ:SetQuestOverride(1002,nil)
        assert(#D:EvaluateDungeon(1581).entries==1)
        D.catalogBuilt,D.dungeons,D.dungeonById=built,dungeons,by_id
    end)
    run("Every authored completion substep keeps help on its own quest paragraph with no extra yellow row",function()
        local index=BQ.GuideStepIndex
        local original=index.GetAuthoredStages
        index.GetAuthoredStages=function() return {complete={
            T.MakeStep(69701,{".goto 1426,25,10",".complete 1001,1"}),
            T.MakeStep(69702,{".goto 1426,30,20",".complete 1001,1"}),
        }} end
        local task={questId=1001,stage="complete",objIndices={1},objectives={}}
        local steps=BQ.StepSynthesizer:SynthesizeStepsForTask(task,{targetQuestId=1002,targetQuestName="Assault the Hold",tasks={task},reason="Required for the next quest"},{group="Dismiss"})
        assert(#steps==2)
        for _,step in ipairs(steps) do
            local help=false
            for _,element in ipairs(step.elements) do
                assert(not element.rxpbqNote,"Help must not add a standalone row")
                if element.rxpbqHelp then help=true assert(element.tag=="complete" and element.questId==1001) end
            end
            assert(help,"An authored substep lost its contextual help")
        end
        index.GetAuthoredStages=original
    end)
    run("Dismissed bridge requirements prevent automatic advancement, while optional flight paths can be dismissed independently",function()
        local g={key="Dismiss||20-22 current",group="Dismiss",name="20-22 current",next="Dismiss\\24-26 next",steps={
            T.MakeStep(69601,{".goto 1426,10,10",".fp >> Learn the flight path"}),
        }}
        local target={key="Dismiss||24-26 next",group="Dismiss",name="24-26 next",steps={T.MakeStep(69602,{".goto 1426,25,10",".accept 1002 >> Target"})}}
        local old=rxp.guides["Dismiss||24-26 next"] rxp.guides["Dismiss||24-26 next"]=target
        rxp.currentGuide=g
        local coords=BQ.RoutePlanner:BuildStepCoordinateMap(g)
        local before=BQ.ChapterBridge:EvaluateBridge(g,1,coords,1)
        assert(before and before.canStart and #before.missedFPs==1)
        local fp=before.missedFPs[1]
        BQ.charDb.char.dismissedGuideSteps={[fp.guideKey]={[fp.stepKey]=fp.label}}
        assert(#BQ.ChapterBridge:EvaluateBridge(g,1,coords,1).missedFPs==0)
        BQ:DismissQuestSuggestion(1001,nil,"Scout the Ridge")
        local after=BQ.ChapterBridge:EvaluateBridge(g,1,coords,1)
        assert(not after.canStart)
        local found=false for _,issue in ipairs(after.blockedIssues) do if issue.reasonCode=="user_dismissed" then found=true end end
        assert(found and not BQ.ChapterBridge:StartBridge(1))
        assert(g.steps[1].elements[2].tag=="fp" and not g.steps[1].rxpbq,"Dismissal must not alter stock guide instructions")
        BQ:SetQuestOverride(1001,nil)
        assert(BQ.ChapterBridge:EvaluateBridge(g,1,coords,1).canStart)
        rxp.guides["Dismiss||24-26 next"]=old
    end)
end
