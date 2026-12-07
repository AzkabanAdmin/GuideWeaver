local addonName, addon = ...
addon = _G.GuideWeaver or _G.RXPBestQuest or addon

local ipairs, tostring = ipairs, tostring
local fmt = string.format
local math_floor, math_max, math_min = math.floor, math.max, math.min
local tinsert = table.insert

--------------------------------------------------------------------------------
-- UI (Minimalist Sidecar Edition)
-- 1. Ultra-compact corner tab (`RXPBestQuestBadge`) tucked flush against the
--    edge of RXP's Guide Window (~26-54px wide, zero titlebar clutter).
-- 2. Slim pop-out side drawer (`RXPBestQuestDrawer`, 276px wide, pure native
--    WoW frames — zero AceGUI dependency) that slides out beside RXP when
--    clicked, with:
--      • [Guide] tab: 1-click Skip / Force / Approve + Quest Log meter
--      • [Dungeons] tab: Dungeon Pre-Quest Ready Check & 1-click route queue
--      • [Stock] 1-click toggle to compare unmodified RXP vs. Woven live
-- 3. Tiny right-click quick-skip popup menu directly on the tab.
--------------------------------------------------------------------------------
local LINK_ICON = "|TInterface/AddOns/GuideWeaver/Media/icon.png:13:13:0:0|t"

local STATUS_SHORT = {
    INJECT           = "|cff33ff99●|r",
    FORCED           = "|cff00ccff★|r",
    PENDING_PROMPT   = "|cffffcc33?|r",
    RECOMMENDED_SKIP = "|cffff9933!|r",
    SKIPPED          = "|cff777777·|r",
    IGNORED          = "|cffff5555×|r",
}

local STATUS_LABELS = {
    INJECT           = "|cff33ff99Injected|r",
    FORCED           = "|cff00ccffForced|r",
    PENDING_PROMPT   = "|cffffcc33Needs Approval|r",
    RECOMMENDED_SKIP = "|cffff9933Important — Far (Skip Rec.)|r",
    SKIPPED          = "|cff999999Skipped|r",
    IGNORED          = "|cffff6666Ignored|r",
}

local DECISION_SORT_PRIORITY = {
    RECOMMENDED_SKIP = 1,
    PENDING_PROMPT   = 2,
    FORCED           = 3,
    INJECT           = 4,
    SKIPPED          = 5,
    IGNORED          = 6,
}

local DRAWER_WIDTH = 276
local DRAWER_MIN_HEIGHT = 240
local DRAWER_MAX_HEIGHT = 340
local ROW_HEIGHT = 40

local function ResolveRxpAnchorFrame()
    local rxp = addon.Adapter and addon.Adapter.rxp
    if not rxp then return nil end
    if rxp.v2 and type(rxp.v2.IsEnabled) == "function" and rxp.v2:IsEnabled() then
        if type(rxp.v2.GetGuideWindowAnchorFrame) == "function" then
            local ok, f = pcall(rxp.v2.GetGuideWindowAnchorFrame, rxp.v2)
            if ok and f then return f end
        end
    end
    return rxp.RXPFrame or _G.RXPFrame
end

local function ShouldDockLeftOf(anchor, neededWidth)
    if not (anchor and anchor.GetRight and _G.GetScreenWidth) then
        return false
    end
    local ok, rightEdge = pcall(anchor.GetRight, anchor)
    local screenW = _G.GetScreenWidth() or 1920
    if ok and rightEdge and (rightEdge + neededWidth > screenW - 12) then
        return true
    end
    return false
end

local function AnchorBadgeToCorner(badge, anchor, cornerMode)
    badge:ClearAllPoints()
    cornerMode = cornerMode or "AUTO"
    if cornerMode == "AUTO" then
        if ShouldDockLeftOf(anchor, 58) then
            badge:SetPoint("TOPRIGHT", anchor, "TOPLEFT", -1, -4)
        else
            badge:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 1, -4)
        end
    elseif cornerMode == "TOPLEFT" then
        badge:SetPoint("TOPRIGHT", anchor, "TOPLEFT", -1, -4)
    elseif cornerMode == "BOTTOMRIGHT" then
        badge:SetPoint("BOTTOMLEFT", anchor, "BOTTOMRIGHT", 1, 4)
    elseif cornerMode == "BOTTOMLEFT" then
        badge:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMLEFT", -1, 4)
    else
        badge:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 1, -4)
    end
end

local function ApplyDarkBackdrop(frame, bgR, bgG, bgB, bgA, brR, brG, brB, brA)
    if not frame or not frame.SetBackdrop then return end
    frame:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = 1,
    })
    frame:SetBackdropColor(bgR or 0.05, bgG or 0.08, bgB or 0.11, bgA or 0.94)
    frame:SetBackdropBorderColor(brR or 0.18, brG or 0.48, brB or 0.68, brA or 0.85)
end

local function CreateMiniPillButton(parent, width, height, text)
    local template = _G.BackdropTemplateMixin and "BackdropTemplate" or nil
    local btn = _G.CreateFrame("Button", nil, parent, template)
    btn:SetSize(width, height)
    ApplyDarkBackdrop(btn, 0.10, 0.15, 0.21, 0.95, 0.24, 0.52, 0.72, 0.75)

    local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    fs:SetPoint("CENTER", btn, "CENTER", 0, 0)
    fs:SetText(text or "")
    btn.label = fs

    btn:SetScript("OnEnter", function(selfBtn)
        if selfBtn.SetBackdropColor then
            selfBtn:SetBackdropColor(0.16, 0.26, 0.36, 1.0)
        end
        if selfBtn.tooltipText and _G.GameTooltip and not _G.GameTooltip:IsForbidden() then
            _G.GameTooltip:SetOwner(selfBtn, "ANCHOR_TOP")
            _G.GameTooltip:ClearLines()
            _G.GameTooltip:AddLine(selfBtn.tooltipText, 0.9, 0.95, 1.0, true)
            _G.GameTooltip:Show()
        end
    end)
    btn:SetScript("OnLeave", function(selfBtn)
        if selfBtn.UpdateVisualState then
            selfBtn:UpdateVisualState()
        elseif selfBtn.SetBackdropColor then
            selfBtn:SetBackdropColor(0.10, 0.15, 0.21, 0.95)
        end
        if _G.GameTooltip and not _G.GameTooltip:IsForbidden() then
            _G.GameTooltip:Hide()
        end
    end)

    return btn
end

local function FormatCompactXP(xp)
    xp = xp or 0
    if xp >= 1000 then
        return fmt("+%.1fk XP", xp / 1000)
    end
    return fmt("+%d XP", xp)
end

--------------------------------------------------------------------------------
-- Rich Hover Tooltip for Candidate Rows
--------------------------------------------------------------------------------
local function ShowCandidateTooltip(owner, cand)
    if not (_G.GameTooltip and not _G.GameTooltip:IsForbidden() and cand) then return end
    _G.GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    _G.GameTooltip:ClearLines()
    _G.GameTooltip:AddLine(fmt("%s (#%d)", tostring(cand.targetQuestName), cand.targetQuestId), 1.0, 0.84, 0.2)

    local statusText = cand.previewSuppressed
        and "|cff66ccffStock Preview (Paused)|r"
        or (STATUS_LABELS[cand.decision] or tostring(cand.decision))
    _G.GameTooltip:AddDoubleLine("Status:", statusText, 0.7, 0.7, 0.7, 1, 1, 1)

    local names = {}
    for _, qid in ipairs(cand.chainQuestIds or {}) do
        local q = addon.Adapter:GetQuestData(qid)
        names[#names + 1] = q and q.name or ("#" .. tostring(qid))
    end
    if #names > 0 then
        _G.GameTooltip:AddLine("Chain: " .. table.concat(names, " -> "), 0.85, 0.92, 1.0, true)
    end

    local detourStr = (cand.detourYards and cand.detourYards >= 20000)
        and "Other Continent / Far"
        or fmt("+%d yd", math_floor(cand.detourYards or 0))
    _G.GameTooltip:AddDoubleLine(
        fmt("Immediate: +%d XP", cand.totalXP or 0),
        "Detour: " .. detourStr,
        0.4, 0.95, 0.6, 0.55, 0.85, 1.0
    )

    if cand.fullChainXP and cand.fullChainXP > (cand.totalXP or 0) then
        _G.GameTooltip:AddLine(fmt("Full Chain Ahead: +%d XP", cand.fullChainXP), 1.0, 0.82, 0.35)
    end
    if cand.payoff and cand.payoff.summaryText then
        _G.GameTooltip:AddLine("Payoff: " .. cand.payoff.summaryText, 1.0, 0.78, 0.4, true)
    end
    if cand.reason then
        _G.GameTooltip:AddLine(cand.reason, 0.72, 0.72, 0.72, true)
    end
    _G.GameTooltip:Show()
end

local function ShowDungeonEntryTooltip(owner, entry)
    if not (_G.GameTooltip and not _G.GameTooltip:IsForbidden() and entry) then return end
    _G.GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    _G.GameTooltip:ClearLines()
    _G.GameTooltip:AddLine(fmt("%s (Lvl %d)", tostring(entry.name), entry.questLevel or 1), 1.0, 0.84, 0.2)

    if entry.status == "DONE" then
        _G.GameTooltip:AddLine("Already completed on this character.", 0.45, 0.9, 0.55)
    elseif entry.status == "IN_LOG" then
        _G.GameTooltip:AddLine("Already in your Quest Log — ready for the dungeon!", 0.4, 0.95, 0.65)
    elseif entry.status == "READY" then
        _G.GameTooltip:AddLine("No missing prerequisites — pick up directly for the dungeon.", 0.6, 0.9, 1.0)
    elseif entry.status == "NEEDS_CHAIN" then
        _G.GameTooltip:AddLine(fmt("Missing %d outdoor pre-quest(s):", #entry.prereqNames), 1.0, 0.72, 0.3)
        _G.GameTooltip:AddLine("  " .. table.concat(entry.prereqNames, " -> ") .. " -> " .. entry.name, 0.9, 0.9, 0.95, true)
        _G.GameTooltip:AddLine(fmt("Total Chain Value: +%d XP", entry.chainXP or 0), 0.45, 0.95, 0.65)
        if entry.isQueued then
            _G.GameTooltip:AddLine("Queued: Auto-weaves whenever your active guide passes nearby.", 0.4, 0.85, 1.0, true)
        else
            _G.GameTooltip:AddLine("Click [Queue] to weave automatically when passing nearby, or [Force] to inject now.", 0.7, 0.8, 0.9, true)
        end
    end

    if entry.notableRewards and #entry.notableRewards > 0 then
        local tags = {}
        for _, r in ipairs(entry.notableRewards) do tags[#tags + 1] = r.tag end
        _G.GameTooltip:AddLine("Rewards: " .. table.concat(tags, ", "), 1, 1, 1, true)
    end
    _G.GameTooltip:Show()
end

--------------------------------------------------------------------------------
-- Compact Right-Click Quick Menu (Zero Taint, Pure Frame)
--------------------------------------------------------------------------------
function addon:ShowQuickMenu(anchorBtn)
    if not _G.CreateFrame then return end
    if self.quickMenu and self.quickMenu:IsShown() then
        self.quickMenu:Hide()
        return
    end

    if not self.quickMenu then
        local template = _G.BackdropTemplateMixin and "BackdropTemplate" or nil
        local m = _G.CreateFrame("Frame", "RXPBestQuestQuickMenu", _G.UIParent, template)
        m:SetFrameStrata("DIALOG")
        m:SetFrameLevel(120)
        m:EnableMouse(true)
        ApplyDarkBackdrop(m, 0.05, 0.08, 0.12, 0.97, 0.22, 0.58, 0.82, 0.9)
        m.rows = {}
        self.quickMenu = m
    end

    local menu = self.quickMenu
    local items = {}

    local activeBr = self.ChapterBridge and self.ChapterBridge:GetActiveBridge()
    if activeBr then
        tinsert(items, {
            text = "|cff33ff99↩ Cancel Chapter Bridge|r",
            fn = function() addon.ChapterBridge:CancelBridge() end,
        })
    end

    local activeExc = self.ExcursionManager and self.ExcursionManager:GetActiveExcursion()
    if activeExc then
        tinsert(items, {
            text = "|cff33ffcc↩ End Excursion & Return|r",
            fn = function() addon.ExcursionManager:CancelExcursion() end,
        })
    end

    local milestone = self.ExcursionManager and self.ExcursionManager.pendingMilestone
    if milestone and not activeExc then
        local mName = tostring(milestone.name)
        if #mName > 18 then mName = mName:sub(1, 16) .. ".." end
        tinsert(items, {
            text = fmt("|cff66ffcc⚡ Go Now ↩:|r %s", mName),
            fn = function() addon.ExcursionManager:StartExcursion(milestone.rootQuestId) end,
        })
    end

    tinsert(items, {
        text = self.previewStockMode and "|cff33ff99✓ Resume Woven Guide|r" or "|cff88ddffPreview Stock Guide|r",
        fn = function() addon:ToggleStockPreview() end,
    })

    local report = self.lastReport
    if report and report.candidates then
        for _, cand in ipairs(report.candidates) do
            if cand.inject or cand.previewSuppressed then
                local qid = cand.targetQuestId
                local qName = tostring(cand.targetQuestName)
                if #qName > 22 then qName = qName:sub(1, 20) .. ".." end
                tinsert(items, {
                    text = fmt("|cffff7777× Skip:|r %s", qName),
                    fn = function() addon:SetQuestOverride(qid, "ignore") end,
                })
            elseif cand.decision == "RECOMMENDED_SKIP" then
                local qid = cand.targetQuestId
                local qName = tostring(cand.targetQuestName)
                if #qName > 20 then qName = qName:sub(1, 18) .. ".." end
                tinsert(items, {
                    text = fmt("|cff55ddff+ Force:|r %s", qName),
                    fn = function() addon:SetQuestOverride(qid, "force") end,
                })
            end
        end
    end

    tinsert(items, {
        text = "|cffffcc55⏩ Chapter Bridge (Outlevel)|r",
        fn = function() addon:ToggleInspector(true, "bridge") end,
    })
    tinsert(items, {
        text = "|cffcc99ffDungeon Prep Check|r",
        fn = function() addon:ToggleInspector(true, "dungeons") end,
    })
    tinsert(items, {
        text = "|cffccccccSettings (/rxpbq config)|r",
        fn = function() addon:OpenSettings() end,
    })

    local rowH = 20
    local width = 196
    for idx, item in ipairs(items) do
        local r = menu.rows[idx]
        if not r then
            r = CreateMiniPillButton(menu, width - 8, rowH - 2, "")
            r.label:ClearAllPoints()
            r.label:SetPoint("LEFT", r, "LEFT", 6, 0)
            r.label:SetJustifyH("LEFT")
            menu.rows[idx] = r
        end
        r:SetPoint("TOPLEFT", menu, "TOPLEFT", 4, -4 - ((idx - 1) * rowH))
        r:SetWidth(width - 8)
        r.label:SetText(item.text)
        r:SetScript("OnClick", function()
            menu:Hide()
            item.fn()
        end)
        r:Show()
    end
    for idx = #items + 1, #menu.rows do
        menu.rows[idx]:Hide()
    end

    menu:SetSize(width, (#items * rowH) + 8)
    menu:ClearAllPoints()
    if ShouldDockLeftOf(anchorBtn, width) then
        menu:SetPoint("TOPRIGHT", anchorBtn, "BOTTOMRIGHT", 0, -2)
    else
        menu:SetPoint("TOPLEFT", anchorBtn, "BOTTOMLEFT", 0, -2)
    end
    menu:Show()
end

--------------------------------------------------------------------------------
-- Minimal Corner Tab (`RXPBestQuestBadge`)
--------------------------------------------------------------------------------
function addon:InitializeUI()
    if self.badgeFrame or not _G.CreateFrame then return end

    local template = _G.BackdropTemplateMixin and "BackdropTemplate" or nil
    local btn = _G.CreateFrame("Button", "RXPBestQuestBadge", _G.UIParent, template)
    btn:SetSize(38, 18)
    btn:SetFrameStrata("MEDIUM")
    btn:SetFrameLevel(55)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    ApplyDarkBackdrop(btn, 0.05, 0.09, 0.13, 0.90, 0.20, 0.58, 0.82, 0.80)

    local label = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("CENTER", btn, "CENTER", 0, 0)
    btn.label = label

    btn:SetScript("OnEnter", function(selfBtn)
        selfBtn:SetAlpha(1.0)
        if not _G.GameTooltip or _G.GameTooltip:IsForbidden() then return end
        _G.GameTooltip:SetOwner(selfBtn, "ANCHOR_TOP")
        _G.GameTooltip:ClearLines()
        _G.GameTooltip:AddLine("GuideWeaver", 0.25, 0.82, 1.0)

        local report = addon.lastReport
        if addon.previewStockMode then
            _G.GameTooltip:AddLine("Stock Preview Active — Woven steps paused", 0.55, 0.85, 1.0)
        end
        if report then
            _G.GameTooltip:AddLine(
                fmt("Quest Log: %d/%d (Peak in chapter: %d/%d)",
                    report.questLogCount or 0, report.questLogMax or 20,
                    report.questLogPeak or 0, report.questLogMax or 20),
                0.72, 0.78, 0.85
            )
            if (report.importantSkipCount or 0) > 0 then
                _G.GameTooltip:AddLine(
                    fmt("! %d far chain(s) skipped — forfeits rewards ahead", report.importantSkipCount),
                    1.0, 0.65, 0.2
                )
            end
            if (report.pendingCount or 0) > 0 then
                _G.GameTooltip:AddLine(fmt("? %d chain(s) awaiting approval", report.pendingCount), 1.0, 0.82, 0.25)
            end
            if (report.injectedCount or 0) > 0 then
                _G.GameTooltip:AddLine(fmt("+%d chain(s) woven (%d steps)", report.injectedCount, report.injectedStepCount or 0), 0.3, 1.0, 0.6)
            elseif (report.previewHeldCount or 0) > 0 then
                _G.GameTooltip:AddLine(fmt("%d chain(s) paused by Stock Preview", report.previewHeldCount), 0.55, 0.82, 1.0)
            end
        end

        local qDung = addon.DungeonPrep and addon.DungeonPrep:GetTotalQueuedCount() or 0
        if qDung > 0 then
            _G.GameTooltip:AddLine(fmt("Dungeon Prep: %d pre-chain(s) queued", qDung), 0.8, 0.6, 1.0)
        end

        _G.GameTooltip:AddLine(" ")
        _G.GameTooltip:AddLine("Click: Pop-Out Tab  |  Alt-Click: Stock Preview  |  Right-Click: Quick Skip", 0.55, 0.75, 0.95)
        _G.GameTooltip:Show()
    end)

    btn:SetScript("OnLeave", function(selfBtn)
        if selfBtn.idleAlpha then
            selfBtn:SetAlpha(selfBtn.idleAlpha)
        end
        if _G.GameTooltip and not _G.GameTooltip:IsForbidden() then
            _G.GameTooltip:Hide()
        end
    end)

    btn:SetScript("OnClick", function(selfBtn, mouseButton)
        if mouseButton == "RightButton" then
            addon:ShowQuickMenu(selfBtn)
        elseif _G.IsAltKeyDown and _G.IsAltKeyDown() then
            addon:ToggleStockPreview()
        elseif _G.IsShiftKeyDown and _G.IsShiftKeyDown() then
            addon:ApproveAllPromptCandidates()
        else
            addon:ToggleInspector()
        end
    end)

    btn:Hide()
    self.badgeFrame = btn
    self:RefreshUI()

    -- Ensure UI re-anchors if RXP's v2/v1 Guide Window finishes showing slightly after ProcessGuideTable on login
    if _G.C_Timer and _G.C_Timer.After then
        _G.C_Timer.After(0.6, function() addon:SafeCall("RefreshUI", addon.RefreshUI, addon) end)
        _G.C_Timer.After(2.5, function() addon:SafeCall("RefreshUI", addon.RefreshUI, addon) end)
    end
end

--------------------------------------------------------------------------------
-- Slim Pop-Out Side Drawer (`RXPBestQuestDrawer`)
--------------------------------------------------------------------------------
function addon:EnsureDrawer()
    if self.drawerFrame or not _G.CreateFrame then
        return self.drawerFrame
    end

    local template = _G.BackdropTemplateMixin and "BackdropTemplate" or nil
    local d = _G.CreateFrame("Frame", "RXPBestQuestDrawer", _G.UIParent, template)
    d:SetSize(DRAWER_WIDTH, 286)
    d:SetFrameStrata("MEDIUM")
    d:SetFrameLevel(60)
    d:EnableMouse(true)
    d:SetClampedToScreen(true)
    ApplyDarkBackdrop(d, 0.05, 0.07, 0.10, 0.95, 0.20, 0.54, 0.78, 0.90)

    if type(_G.UISpecialFrames) == "table" then
        tinsert(_G.UISpecialFrames, "RXPBestQuestDrawer")
    end

    -- Top Header Bar (22px): [Guide] [Bridge] [Dungeons] ... [Stock] [⚙] [×]
    local tabGuide = CreateMiniPillButton(d, 46, 18, "Guide")
    tabGuide:SetPoint("TOPLEFT", d, "TOPLEFT", 5, -4)
    tabGuide:SetScript("OnClick", function()
        self.activeDrawerTab = "guide"
        self:PopulateDrawer()
    end)
    d.tabGuide = tabGuide

    local tabBridge = CreateMiniPillButton(d, 50, 18, "Bridge")
    tabBridge:SetPoint("LEFT", tabGuide, "RIGHT", 2, 0)
    tabBridge.tooltipText = "Outleveled Chapter Wrap-Up & Bridge into next guide"
    tabBridge:SetScript("OnClick", function()
        self.activeDrawerTab = "bridge"
        self.selectedBridgeHop = nil
        self:PopulateDrawer()
    end)
    d.tabBridge = tabBridge

    local tabDungeons = CreateMiniPillButton(d, 60, 18, "Dungeons")
    tabDungeons:SetPoint("LEFT", tabBridge, "RIGHT", 2, 0)
    tabDungeons:SetScript("OnClick", function()
        self.activeDrawerTab = "dungeons"
        if not self.selectedDungeonIdx and addon.DungeonPrep then
            self.selectedDungeonIdx = addon.DungeonPrep:GetRecommendedDungeonIndex()
        end
        self:PopulateDrawer()
    end)
    d.tabDungeons = tabDungeons

    local closeBtn = CreateMiniPillButton(d, 20, 18, "×")
    closeBtn:SetPoint("TOPRIGHT", d, "TOPRIGHT", -4, -4)
    closeBtn.tooltipText = "Close (/gw)"
    closeBtn:SetScript("OnClick", function()
        d:Hide()
        addon:RefreshUI()
    end)

    local gearBtn = CreateMiniPillButton(d, 22, 18, "⚙")
    gearBtn:SetPoint("RIGHT", closeBtn, "LEFT", -2, 0)
    gearBtn.tooltipText = "Settings (/gw config)"
    gearBtn:SetScript("OnClick", function() addon:OpenSettings() end)

    local stockBtn = CreateMiniPillButton(d, 42, 18, "Stock")
    stockBtn:SetPoint("RIGHT", gearBtn, "LEFT", -2, 0)
    stockBtn.tooltipText = "Toggle unmodified Stock guide preview"
    stockBtn:SetScript("OnClick", function() addon:ToggleStockPreview() end)
    d.stockBtn = stockBtn

    -- Compact Sub-Header Bar (20px)
    local subText = d:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subText:SetPoint("TOPLEFT", d, "TOPLEFT", 7, -26)
    subText:SetWidth(175)
    subText:SetJustifyH("LEFT")
    d.subText = subText

    local prevDungBtn = CreateMiniPillButton(d, 18, 16, "<")
    prevDungBtn:SetPoint("TOPLEFT", d, "TOPLEFT", 5, -25)
    prevDungBtn:SetScript("OnClick", function()
        if self.activeDrawerTab == "bridge" then
            if (self.selectedBridgeHop or 1) > 1 then
                self.selectedBridgeHop = (self.selectedBridgeHop or 1) - 1
                self:PopulateDrawer()
            end
            return
        end
        local list = addon.DungeonPrep and addon.DungeonPrep:GetDungeons() or {}
        if #list > 0 then
            self.selectedDungeonIdx = ((self.selectedDungeonIdx or 1) - 2) % #list + 1
            self:PopulateDrawer()
        end
    end)
    d.prevDungBtn = prevDungBtn

    local dungTitle = d:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    dungTitle:SetPoint("LEFT", prevDungBtn, "RIGHT", 4, 0)
    dungTitle:SetWidth(148)
    dungTitle:SetJustifyH("CENTER")
    d.dungTitle = dungTitle

    local nextDungBtn = CreateMiniPillButton(d, 18, 16, ">")
    nextDungBtn:SetPoint("LEFT", dungTitle, "RIGHT", 4, 0)
    nextDungBtn:SetScript("OnClick", function()
        if self.activeDrawerTab == "bridge" then
            self.selectedBridgeHop = (self.selectedBridgeHop or 1) + 1
            self:PopulateDrawer()
            return
        end
        local list = addon.DungeonPrep and addon.DungeonPrep:GetDungeons() or {}
        if #list > 0 then
            self.selectedDungeonIdx = (self.selectedDungeonIdx or 1) % #list + 1
            self:PopulateDrawer()
        end
    end)
    d.nextDungBtn = nextDungBtn

    local subActionBtn = CreateMiniPillButton(d, 74, 16, "Re-Scan")
    subActionBtn:SetPoint("TOPRIGHT", d, "TOPRIGHT", -5, -25)
    d.subActionBtn = subActionBtn

    -- Thin divider line
    local div = d:CreateTexture(nil, "ARTWORK")
    div:SetColorTexture(0.20, 0.45, 0.65, 0.45)
    div:SetHeight(1)
    div:SetPoint("TOPLEFT", d, "TOPLEFT", 5, -44)
    div:SetPoint("TOPRIGHT", d, "TOPRIGHT", -5, -44)

    -- ScrollFrame + Child Container
    local scroll = _G.CreateFrame("ScrollFrame", "RXPBestQuestDrawerScroll", d, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", d, "TOPLEFT", 5, -47)
    scroll:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -25, 5)
    d.scroll = scroll

    local content = _G.CreateFrame("Frame", nil, scroll)
    content:SetSize(DRAWER_WIDTH - 32, 100)
    scroll:SetScrollChild(content)
    d.content = content
    d.rows = {}

    local emptyText = content:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    emptyText:SetPoint("TOPLEFT", content, "TOPLEFT", 4, -8)
    emptyText:SetWidth(DRAWER_WIDTH - 40)
    emptyText:SetJustifyH("LEFT")
    d.emptyText = emptyText

    d:Hide()
    self.activeDrawerTab = "guide"
    self.drawerFrame = d
    return d
end

function addon:AnchorDrawer()
    local d = self.drawerFrame
    if not d then return end
    local anchor = ResolveRxpAnchorFrame()

    d:ClearAllPoints()
    if anchor and anchor:IsShown() then
        local h = anchor.GetHeight and anchor:GetHeight() or 286
        d:SetHeight(math_max(DRAWER_MIN_HEIGHT, math_min(DRAWER_MAX_HEIGHT, h)))
        if ShouldDockLeftOf(anchor, DRAWER_WIDTH + 6) then
            d:SetPoint("TOPRIGHT", anchor, "TOPLEFT", -2, 0)
        else
            d:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 2, 0)
        end
    else
        d:SetHeight(286)
        d:SetPoint("CENTER", _G.UIParent, "CENTER", 0, 0)
    end
end

local function AcquireDrawerRow(drawer, index)
    local row = drawer.rows[index]
    if row then
        row:Show()
        return row
    end

    local template = _G.BackdropTemplateMixin and "BackdropTemplate" or nil
    row = _G.CreateFrame("Frame", nil, drawer.content, template)
    row:SetSize(DRAWER_WIDTH - 32, ROW_HEIGHT - 2)
    ApplyDarkBackdrop(row, 0.08, 0.11, 0.16, 0.85, 0.16, 0.30, 0.44, 0.55)
    row:EnableMouse(true)

    local title = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    title:SetPoint("TOPLEFT", row, "TOPLEFT", 5, -4)
    title:SetWidth(156)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    row.title = title

    local sub = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    sub:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 5, 4)
    sub:SetWidth(232)
    sub:SetJustifyH("LEFT")
    sub:SetWordWrap(false)
    row.sub = sub

    row.btn1 = CreateMiniPillButton(row, 42, 15, "")
    row.btn1:SetPoint("TOPRIGHT", row, "TOPRIGHT", -3, -3)

    row.btn2 = CreateMiniPillButton(row, 42, 15, "")
    row.btn2:SetPoint("RIGHT", row.btn1, "LEFT", -2, 0)

    row:SetScript("OnLeave", function()
        if _G.GameTooltip and not _G.GameTooltip:IsForbidden() then
            _G.GameTooltip:Hide()
        end
    end)

    drawer.rows[index] = row
    return row
end

function addon:PopulateDrawer()
    local d = self.drawerFrame
    if not (d and d:IsShown()) then return end

    self:AnchorDrawer()

    local tabMode = self.activeDrawerTab or "guide"

    -- Highlight active header tab & Stock toggle
    local function styleTab(btn, active)
        btn.UpdateVisualState = function(b)
            if active then
                ApplyDarkBackdrop(b, 0.14, 0.28, 0.40, 1.0, 0.35, 0.78, 1.0, 0.95)
            else
                ApplyDarkBackdrop(b, 0.08, 0.12, 0.17, 0.90, 0.20, 0.40, 0.58, 0.65)
            end
        end
        btn:UpdateVisualState()
    end
    styleTab(d.tabGuide, tabMode == "guide")
    styleTab(d.tabBridge, tabMode == "bridge")
    styleTab(d.tabDungeons, tabMode == "dungeons")
    styleTab(d.stockBtn, self.previewStockMode)

    for _, r in ipairs(d.rows) do
        r:Hide()
    end
    d.emptyText:Hide()

    if tabMode == "guide" then
        d.prevDungBtn:Hide()
        d.dungTitle:Hide()
        d.nextDungBtn:Hide()
        d.subText:Show()
        d.subActionBtn:Show()

        local report = self.lastReport
        if report then
            d.subText:SetText(fmt(
                "Log |cffffd100%d/%d|r • |cff33ff99+%d|r woven%s",
                report.questLogCount or 0,
                report.questLogMax or 20,
                report.injectedCount or 0,
                (report.importantSkipCount or 0) > 0 and fmt(" • |cffffaa33!%d|r", report.importantSkipCount) or ""
            ))
        else
            d.subText:SetText("No active RXP guide loaded")
        end

        if report and (report.pendingCount or 0) > 0 then
            d.subActionBtn.label:SetText("|cffffcc33Approve All|r")
            d.subActionBtn:SetScript("OnClick", function() addon:ApproveAllPromptCandidates() end)
        else
            d.subActionBtn.label:SetText("Re-Scan")
            d.subActionBtn:SetScript("OnClick", function() addon:HandleSlashCommand("reload") end)
        end

        local raw = (report and report.candidates) or {}
        local activeExc = addon.ExcursionManager and addon.ExcursionManager:GetActiveExcursion()
        local milestone = (not activeExc) and addon.ExcursionManager and addon.ExcursionManager.pendingMilestone or nil
        -- Even if user dismissed the floating toast, keep available Class Chains accessible right inside the drawer!
        if not activeExc and not milestone and addon.ExcursionManager and addon.ExcursionManager.availableClassChains then
            local cc = addon.ExcursionManager.availableClassChains[1]
            if cc then
                local _, _, classLabel = addon.Adapter:GetPlayerClassInfo()
                milestone = {
                    rootQuestId = cc.questId,
                    finalQuestId = cc.finalQuestId or cc.questId,
                    name = cc.name,
                    classLabel = classLabel or "Class",
                    requiredLevel = cc.requiredLevel,
                    chainCount = #(cc.chainQuestIds or { cc.questId }),
                    totalXP = cc.totalXP,
                    inGuideStep = cc.inGuideStep,
                }
            end
        end

        if #raw == 0 and not activeExc and not milestone then
            d.emptyText:SetText("All quests and prerequisites in this guide are already satisfied or in your Quest Log.")
            d.emptyText:Show()
            d.content:SetHeight(60)
            return
        end

        local rowCursor = 0

        -- Priority Banner Row: Active Excursion OR Unlocked Class Power-Spike!
        if activeExc then
            rowCursor = rowCursor + 1
            local row = AcquireDrawerRow(d, rowCursor)
            row:SetPoint("TOPLEFT", d.content, "TOPLEFT", 0, 0)
            local rq = addon.Adapter:GetQuestData(activeExc.rootQuestId)
            local qTitle = (rq and rq.name) or ("Quest #" .. tostring(activeExc.rootQuestId))
            row.title:SetText(fmt("|cff33ffcc↩ Excursion:|r |cffffe088%s|r", qTitle))
            row.sub:SetText(fmt("%d step(s) active • Auto-returns to paused guide step", activeExc.stepCount or 1))
            row.btn1.label:SetText("|cffff8888End ↩|r")
            row.btn1:SetWidth(46)
            row.btn1.tooltipText = "Cancel excursion and snap right back to your paused guide step"
            row.btn1:SetScript("OnClick", function() addon.ExcursionManager:CancelExcursion() end)
            row.btn1:Show()
            row.btn2:Hide()
            row.title:SetWidth(185)
            row:SetScript("OnEnter", nil)
        elseif milestone then
            rowCursor = rowCursor + 1
            local row = AcquireDrawerRow(d, rowCursor)
            row:SetPoint("TOPLEFT", d.content, "TOPLEFT", 0, 0)
            row.title:SetText(fmt("|cff66ffcc⚡ Lv%d %s:|r |cffffe088%s|r", milestone.requiredLevel or 1, milestone.classLabel or "Class", milestone.name))
            row.sub:SetText(fmt("%d-part chain • %s • Pick your style:", milestone.chainCount or 1, FormatCompactXP(milestone.totalXP)))

            row.btn1.label:SetText("|cff33ffccGo ↩|r")
            row.btn1:SetWidth(42)
            row.btn1.tooltipText = "Go do this Class Chain right now, then auto-return to your exact guide spot!"
            row.btn1:SetScript("OnClick", function()
                addon.ExcursionManager:StartExcursion(milestone.rootQuestId)
            end)
            row.btn1:Show()

            row.btn2.label:SetText("Later")
            row.btn2:SetWidth(38)
            row.btn2.tooltipText = "Finish what you're doing now; weave it when passing town"
            row.btn2:SetScript("OnClick", function()
                addon.ExcursionManager:DeferMilestoneToRoute(milestone)
            end)
            row.btn2:Show()
            row.title:SetWidth(148)
            row:SetScript("OnEnter", nil)
        end

        local sorted = {}
        for i, c in ipairs(raw) do sorted[i] = c end
        table.sort(sorted, function(a, b)
            local pa = DECISION_SORT_PRIORITY[a.decision] or 99
            local pb = DECISION_SORT_PRIORITY[b.decision] or 99
            if pa ~= pb then return pa < pb end
            return (a.deadlineStep or 999) < (b.deadlineStep or 999)
        end)

        for _, cand in ipairs(sorted) do
            rowCursor = rowCursor + 1
            local row = AcquireDrawerRow(d, rowCursor)
            row:SetPoint("TOPLEFT", d.content, "TOPLEFT", 0, -((rowCursor - 1) * ROW_HEIGHT))

            local dot = cand.previewSuppressed and "|cff66ccff⏸|r" or (STATUS_SHORT[cand.decision] or "·")
            local badge = cand.isClassQuest and "|cff66ddff[Class]|r "
                or (cand.isDungeonPrep and "|cffcc88ff[D]|r "
                or (cand.isLookahead and "|cff88ccff[Next]|r "
                or (cand.isBreadcrumb and "|cffaaddee[BC]|r " or "")))
            row.title:SetText(fmt("%s %s|cffffe088%s|r", dot, badge, tostring(cand.targetQuestName)))

            local detourTxt = (cand.detourYards and cand.detourYards >= 20000)
                and "Far"
                or fmt("+%dyd", math_floor(cand.detourYards or 0))
            local extraInfo = (cand.payoff and cand.payoff.summaryText) or cand.reason or ""
            row.sub:SetText(fmt("|cff66ee99%s|r • %s • %s", FormatCompactXP(cand.totalXP), detourTxt, extraInfo))

            row:SetScript("OnEnter", function(selfRow) ShowCandidateTooltip(selfRow, cand) end)

            local override = addon:GetQuestOverride(cand.targetQuestId)
            row.btn1:Hide()
            row.btn2:Hide()

            if cand.decision == "PENDING_PROMPT" then
                row.btn1.label:SetText("|cff33ff99✓|r")
                row.btn1:SetWidth(26)
                row.btn1.tooltipText = "Approve & weave chain"
                row.btn1:SetScript("OnClick", function()
                    addon:ApprovePromptCandidate(report.guideKey, cand.targetQuestId)
                end)
                row.btn1:Show()

                row.btn2.label:SetText("Skip")
                row.btn2:SetWidth(36)
                row.btn2.tooltipText = "Ignore this quest for this character"
                row.btn2:SetScript("OnClick", function()
                    addon:SetQuestOverride(cand.targetQuestId, "ignore")
                end)
                row.btn2:Show()
            elseif override then
                row.btn1.label:SetText("Auto")
                row.btn1:SetWidth(38)
                row.btn1.tooltipText = "Clear manual override"
                row.btn1:SetScript("OnClick", function()
                    addon:SetQuestOverride(cand.targetQuestId, nil)
                end)
                row.btn1:Show()
            elseif cand.inject or cand.previewSuppressed then
                row.btn1.label:SetText("Skip")
                row.btn1:SetWidth(38)
                row.btn1.tooltipText = "Ignore & remove from guide"
                row.btn1:SetScript("OnClick", function()
                    addon:SetQuestOverride(cand.targetQuestId, "ignore")
                end)
                row.btn1:Show()
            elseif cand.decision == "RECOMMENDED_SKIP" then
                row.btn1.label:SetText("|cff33ffccGo ↩|r")
                row.btn1:SetWidth(42)
                row.btn1.tooltipText = "Excursion Now: detour immediately & auto-return to your paused guide step"
                row.btn1:SetScript("OnClick", function()
                    if addon.ExcursionManager then
                        local firstQ = (cand.chainQuestIds and cand.chainQuestIds[1]) or cand.targetQuestId
                        addon.ExcursionManager:StartExcursion(firstQ)
                    else
                        addon:SetQuestOverride(cand.targetQuestId, "force")
                    end
                end)
                row.btn1:Show()

                row.btn2.label:SetText("Hide")
                row.btn2:SetWidth(36)
                row.btn2.tooltipText = "Dismiss alert"
                row.btn2:SetScript("OnClick", function()
                    addon:DismissAlert(cand.targetQuestId)
                end)
                row.btn2:Show()
            else
                row.btn1.label:SetText("Force")
                row.btn1:SetWidth(42)
                row.btn1.tooltipText = "Force weave this chain"
                row.btn1:SetScript("OnClick", function()
                    addon:SetQuestOverride(cand.targetQuestId, "force")
                end)
                row.btn1:Show()
            end

            row.title:SetWidth(row.btn2:IsShown() and 152 or 190)
        end

        d.content:SetHeight(math_max(60, rowCursor * ROW_HEIGHT))
    elseif tabMode == "bridge" then
        -- [Bridge] Outleveled Chapter Wrap-Up & Bridge Tab
        d.subText:Hide()
        d.prevDungBtn:Show()
        d.dungTitle:Show()
        d.nextDungBtn:Show()
        d.subActionBtn:Show()

        local rxp = addon.Adapter and addon.Adapter.rxp
        local curGuide = rxp and rxp.currentGuide
        if not (curGuide and not curGuide.empty and addon.ChapterBridge) then
            d.dungTitle:SetText("No Active Guide")
            d.subActionBtn:Hide()
            d.emptyText:SetText("Load a guide first to preview wrapping up & bridging into the next chapter.")
            d.emptyText:Show()
            d.content:SetHeight(60)
            return
        end

        local activeBr = addon.ChapterBridge:GetActiveBridge()
        local stepCoords = addon.RoutePlanner:BuildStepCoordinateMap(curGuide)
        local eval = addon.ChapterBridge:EvaluateBridge(curGuide, 1, stepCoords, self.selectedBridgeHop)
        if not (eval and eval.hasNextGuide and eval.targetInfo) then
            d.dungTitle:SetText("Final Chapter")
            d.subActionBtn:Hide()
            d.emptyText:SetText("This guide has no #next chapter configured to bridge into.")
            d.emptyText:Show()
            d.content:SetHeight(60)
            return
        end

        self.selectedBridgeHop = eval.hopIndex
        if addon.ChapterBridge then
            addon.ChapterBridge.selectedHopIndex = eval.hopIndex
        end
        d.dungTitle:SetText(fmt("-> |cffffe088%s|r", tostring(eval.targetInfo.displayName)))

        if activeBr then
            d.subActionBtn.label:SetText("|cffff8888Cancel ↩|r")
            d.subActionBtn.tooltipText = "Cancel Interim Bridge and restore original guide"
            d.subActionBtn:SetScript("OnClick", function()
                addon.ChapterBridge:CancelBridge()
            end)
        else
            local totalPrep = #eval.abandonList + #eval.wrapUpQuests + #eval.missedFPs
            d.subActionBtn.label:SetText(totalPrep == 0 and "|cff33ff99Jump ⏩|r" or "|cff33ffccBridge ⏩|r")
            d.subActionBtn.tooltipText = totalPrep == 0
                and "0 missing pre-reqs or filler — load target guide immediately!"
                or "Replace remaining filler with a compact Bridge route (drop filler -> finish pre-reqs/FPs -> advance)"
            d.subActionBtn:SetScript("OnClick", function()
                addon.ChapterBridge:StartBridge(eval.hopIndex)
            end)
        end

        local rowIdx = 0

        -- Overview Banner Row
        rowIdx = rowIdx + 1
        local sumRow = AcquireDrawerRow(d, rowIdx)
        sumRow:SetPoint("TOPLEFT", d.content, "TOPLEFT", 0, 0)
        local statusTag = eval.isOutleveled
            and fmt("|cffffcc44Outleveled (Lv%d > %s)|r", eval.playerLevel, tostring(eval.currentMax))
            or fmt("|cff88ccffPreview (Lv%d)|r", eval.playerLevel)
        sumRow.title:SetText(fmt("⏩ %s", statusTag))
        sumRow.sub:SetText(fmt("Skips %d filler steps • %d drop • %d finish",
            eval.skippedStepCount or 0, #eval.abandonList, #eval.wrapUpQuests + #eval.missedFPs))
        sumRow.btn1:Hide()
        sumRow.btn2:Hide()
        sumRow.title:SetWidth(180)
        if #eval.abandonList > 0 then
            sumRow.btn1.label:SetText("|cffff8866Drop All|r")
            sumRow.btn1:SetWidth(54)
            sumRow.btn1.tooltipText = "Abandon all safe outleveled filler quests in your Quest Log now"
            sumRow.btn1:SetScript("OnClick", function()
                addon.ChapterBridge:AbandonSafeQuests(curGuide)
            end)
            sumRow.btn1:Show()
        end
        sumRow:SetScript("OnEnter", nil)

        -- Must-Finish Flight Paths
        for _, fp in ipairs(eval.missedFPs) do
            rowIdx = rowIdx + 1
            local row = AcquireDrawerRow(d, rowIdx)
            row:SetPoint("TOPLEFT", d.content, "TOPLEFT", 0, -((rowIdx - 1) * ROW_HEIGHT))
            row.title:SetText(fmt("|cff66ddff✈ %s|r", tostring(fp.label)))
            row.sub:SetText("Grab Flight Path before leaving zone")
            row.title:SetWidth(225)
            row.btn1:Hide()
            row.btn2:Hide()
            row:SetScript("OnEnter", nil)
        end

        -- Must-Finish Quests (Ready Turn-Ins & Next-Guide Pre-Reqs)
        for _, wq in ipairs(eval.wrapUpQuests) do
            rowIdx = rowIdx + 1
            local row = AcquireDrawerRow(d, rowIdx)
            row:SetPoint("TOPLEFT", d.content, "TOPLEFT", 0, -((rowIdx - 1) * ROW_HEIGHT))
            local icon = (wq.kind == "READY_TURNIN") and "|cff33ff99✓|r" or "|cffffcc55⚡|r"
            row.title:SetText(fmt("%s |cffffe088%s|r", icon, tostring(wq.name)))
            row.sub:SetText(fmt("%s • %s", FormatCompactXP(wq.xp), tostring(wq.reason)))
            row.title:SetWidth(225)
            row.btn1:Hide()
            row.btn2:Hide()
            row:SetScript("OnEnter", nil)
        end

        -- Safe-to-Abandon Quests in Quest Log
        for _, ab in ipairs(eval.abandonList) do
            rowIdx = rowIdx + 1
            local row = AcquireDrawerRow(d, rowIdx)
            row:SetPoint("TOPLEFT", d.content, "TOPLEFT", 0, -((rowIdx - 1) * ROW_HEIGHT))
            row.title:SetText(fmt("|cffff7766× %s|r", tostring(ab.name)))
            row.sub:SetText(tostring(ab.reason))
            row.title:SetWidth(185)
            row.btn1.label:SetText("Drop")
            row.btn1:SetWidth(40)
            row.btn1.tooltipText = "Abandon this outleveled quest now"
            row.btn1:SetScript("OnClick", function()
                if addon.Adapter:AbandonQuestById(ab.questId) then
                    addon:RequestGuideReload()
                end
            end)
            row.btn1:Show()
            row.btn2:Hide()
            row:SetScript("OnEnter", nil)
        end

        d.content:SetHeight(math_max(60, rowIdx * ROW_HEIGHT))
    else
        -- [Dungeons] Pre-Quest Ready Check Tab
        d.subText:Hide()
        d.prevDungBtn:Show()
        d.dungTitle:Show()
        d.nextDungBtn:Show()
        d.subActionBtn:Show()

        local dungeons = addon.DungeonPrep and addon.DungeonPrep:GetDungeons() or {}
        if #dungeons == 0 then
            d.dungTitle:SetText("No Dungeons")
            d.subActionBtn:Hide()
            d.emptyText:SetText("Waiting for QuestieDB dungeon catalog...")
            d.emptyText:Show()
            d.content:SetHeight(60)
            return
        end

        if not self.selectedDungeonIdx or self.selectedDungeonIdx > #dungeons then
            self.selectedDungeonIdx = addon.DungeonPrep:GetRecommendedDungeonIndex()
        end
        local dInfo = dungeons[self.selectedDungeonIdx]
        d.dungTitle:SetText(fmt("%s |cffaaaaaa(%d-%d)|r", dInfo.name, dInfo.minLevel, dInfo.maxLevel))

        local eval = addon.DungeonPrep:EvaluateDungeon(dInfo.id)
        local entries = (eval and eval.entries) or {}

        if eval and eval.needsChainCount > 0 and eval.queuedCount < eval.needsChainCount then
            d.subActionBtn.label:SetText(fmt("|cff55ddffQueue (%d)|r", eval.needsChainCount - eval.queuedCount))
            d.subActionBtn.tooltipText = "Queue missing pre-chains so they auto-weave when your route passes nearby"
            d.subActionBtn:SetScript("OnClick", function()
                addon.DungeonPrep:QueueAllMissingForDungeon(dInfo.id)
            end)
        elseif eval and eval.queuedCount > 0 then
            d.subActionBtn.label:SetText("Unqueue")
            d.subActionBtn.tooltipText = "Clear queued pre-chains for this dungeon"
            d.subActionBtn:SetScript("OnClick", function()
                addon.DungeonPrep:ClearQueueForDungeon(dInfo.id)
            end)
        else
            d.subActionBtn.label:SetText("|cff33ff99All Ready|r")
            d.subActionBtn:SetScript("OnClick", function() end)
        end

        for idx, entry in ipairs(entries) do
            local row = AcquireDrawerRow(d, idx)
            row:SetPoint("TOPLEFT", d.content, "TOPLEFT", 0, -((idx - 1) * ROW_HEIGHT))
            row:SetScript("OnEnter", function(selfRow) ShowDungeonEntryTooltip(selfRow, entry) end)

            row.btn1:Hide()
            row.btn2:Hide()

            if entry.status == "DONE" then
                row.title:SetText(fmt("|cff55aa66✓ %s|r", entry.name))
                row.sub:SetText("Completed")
                row.title:SetWidth(225)
            elseif entry.status == "IN_LOG" then
                row.title:SetText(fmt("|cff33ff99● %s|r", entry.name))
                row.sub:SetText("In Quest Log — ready for dungeon")
                row.title:SetWidth(225)
            elseif entry.status == "READY" then
                row.title:SetText(fmt("|cff88ddff○ %s|r", entry.name))
                row.sub:SetText(fmt("No pre-reqs needed • %s", FormatCompactXP(entry.chainXP)))
                row.title:SetWidth(225)
            else
                local dot = entry.isForced and "|cff00ccff★|r" or (entry.isQueued and "|cffcc88ff◉|r" or "|cffffaa33•|r")
                row.title:SetText(fmt("%s |cffffe088%s|r", dot, entry.name))
                row.sub:SetText(fmt(
                    "Needs %d pre-req%s • %s",
                    #entry.prereqIds,
                    #entry.prereqIds == 1 and "" or "s",
                    FormatCompactXP(entry.chainXP)
                ))

                row.btn1.label:SetText(entry.isQueued and "|cffcc88ffQueued|r" or "Queue")
                row.btn1:SetWidth(46)
                row.btn1.tooltipText = entry.isQueued
                    and "Click to unqueue"
                    or "Auto-weave pre-chain when your route passes nearby"
                row.btn1:SetScript("OnClick", function()
                    addon:SetDungeonQuestQueued(entry.questId, not entry.isQueued)
                end)
                row.btn1:Show()

                row.btn2.label:SetText(entry.isForced and "Auto" or "Force")
                row.btn2:SetWidth(38)
                row.btn2.tooltipText = entry.isForced
                    and "Clear Force override"
                    or "Force weave into current guide immediately"
                row.btn2:SetScript("OnClick", function()
                    addon:SetQuestOverride(entry.questId, entry.isForced and nil or "force")
                end)
                row.btn2:Show()
                row.title:SetWidth(145)
            end
        end

        d.content:SetHeight(math_max(60, #entries * ROW_HEIGHT))
    end
end

function addon:EnsureMilestonePopup()
    if self.milestonePopup or not _G.CreateFrame then
        return self.milestonePopup
    end

    local template = _G.BackdropTemplateMixin and "BackdropTemplate" or nil
    local p = _G.CreateFrame("Frame", "RXPBestQuestMilestonePopup", _G.UIParent, template)
    p:SetSize(256, 54)
    p:SetFrameStrata("MEDIUM")
    p:SetFrameLevel(58)
    p:EnableMouse(true)
    p:SetClampedToScreen(true)
    ApplyDarkBackdrop(p, 0.05, 0.09, 0.12, 0.96, 0.25, 0.82, 0.72, 0.92)

    local title = p:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    title:SetPoint("TOPLEFT", p, "TOPLEFT", 7, -6)
    title:SetWidth(220)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    p.title = title

    local sub = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    sub:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 7, 7)
    sub:SetWidth(112)
    sub:SetJustifyH("LEFT")
    sub:SetWordWrap(false)
    p.sub = sub

    local closeBtn = CreateMiniPillButton(p, 18, 16, "×")
    closeBtn:SetPoint("TOPRIGHT", p, "TOPRIGHT", -4, -4)
    closeBtn.tooltipText = "Dismiss for now (still available in the side tab)"
    p.closeBtn = closeBtn

    local laterBtn = CreateMiniPillButton(p, 52, 17, "Later")
    laterBtn:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -5, 5)
    laterBtn.tooltipText = "Finish what you're doing now; weave it when passing town"
    p.laterBtn = laterBtn

    local goBtn = CreateMiniPillButton(p, 68, 17, "|cff33ffccGo Now ↩|r")
    goBtn:SetPoint("RIGHT", laterBtn, "LEFT", -3, 0)
    goBtn.tooltipText = "Do your Class / Power-Spike chain now, then auto-return to this exact guide step!"
    p.goBtn = goBtn

    p:Hide()
    self.milestonePopup = p
    return p
end

function addon:RefreshMilestonePopup(anchor, profile)
    local milestone = (profile.milestonePopupMode == "popup") and self.ExcursionManager and self.ExcursionManager.pendingMilestone or nil
    local bridgePrompt = (not milestone) and (profile.outlevelPopupMode == "popup") and self.ChapterBridge and self.ChapterBridge.pendingPrompt or nil
    local activeExc = self.ExcursionManager and self.ExcursionManager:GetActiveExcursion()
    local activeBr = self.ChapterBridge and self.ChapterBridge:GetActiveBridge()
    local inCombat = _G.InCombatLockdown and _G.InCombatLockdown()
    local drawerShown = self.drawerFrame and self.drawerFrame:IsShown()

    if not (profile.enabled and (milestone or bridgePrompt) and not activeExc and not activeBr and not inCombat and not drawerShown) then
        if self.milestonePopup then
            self.milestonePopup:Hide()
        end
        return
    end

    local p = self:EnsureMilestonePopup()
    if not p then return end

    if milestone then
        ApplyDarkBackdrop(p, 0.05, 0.09, 0.12, 0.96, 0.25, 0.82, 0.72, 0.92)
        p.title:SetText(fmt("|cff66ffcc⚡ Lv%d %s:|r |cffffe088%s|r", milestone.requiredLevel or 1, milestone.classLabel or "Class", milestone.name))
        p.sub:SetText(fmt("%d-step • %s", milestone.chainCount or 1, FormatCompactXP(milestone.totalXP)))
        p.goBtn.label:SetText("|cff33ffccGo Now ↩|r")
        p.laterBtn.label:SetText("Later")

        p.goBtn:SetScript("OnClick", function()
            p:Hide()
            addon.ExcursionManager:StartExcursion(milestone.rootQuestId)
        end)
        p.laterBtn:SetScript("OnClick", function()
            p:Hide()
            addon.ExcursionManager:DeferMilestoneToRoute(milestone)
        end)
        p.closeBtn:SetScript("OnClick", function()
            p:Hide()
            addon.ExcursionManager:DismissMilestone(milestone.rootQuestId)
        end)
    elseif bridgePrompt then
        ApplyDarkBackdrop(p, 0.06, 0.09, 0.11, 0.96, 0.88, 0.72, 0.25, 0.92)
        p.title:SetText(fmt("|cffffcc44⏩ Lv%d > %s:|r Bridge to |cffffe088%s|r?",
            bridgePrompt.playerLevel or 1, tostring(bridgePrompt.currentMax or ""), tostring(bridgePrompt.targetDisplay)))
        p.sub:SetText(fmt("Drop %d • Finish %d", bridgePrompt.abandonCount or 0, bridgePrompt.wrapUpCount or 0))
        p.goBtn.label:SetText("|cff33ff99Bridge ⏩|r")
        p.laterBtn.label:SetText("Review")

        p.goBtn:SetScript("OnClick", function()
            p:Hide()
            addon.ChapterBridge:StartBridge(bridgePrompt.hopIndex)
        end)
        p.laterBtn:SetScript("OnClick", function()
            p:Hide()
            addon:ToggleInspector(true, "bridge")
        end)
        p.closeBtn:SetScript("OnClick", function()
            p:Hide()
            addon.ChapterBridge:DismissOutlevelPrompt(bridgePrompt.guideKey)
        end)
    end

    p:ClearAllPoints()
    if anchor and anchor:IsShown() then
        if ShouldDockLeftOf(anchor, 264) then
            p:SetPoint("TOPRIGHT", anchor, "TOPLEFT", -2, -24)
        else
            p:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 2, -24)
        end
    else
        p:SetPoint("TOP", _G.UIParent, "TOP", 0, -120)
    end
    p:Show()
end

function addon:RefreshUI()
    local profile = self.db and self.db.profile or self.DEFAULTS.profile
    local anchor = ResolveRxpAnchorFrame()

    -- Hook RXP anchor OnShow/OnHide once so our corner tab tracks RXP visibility automatically
    if anchor and not anchor.rxpbqHooked and type(anchor.HookScript) == "function" then
        anchor.rxpbqHooked = true
        pcall(anchor.HookScript, anchor, "OnShow", function()
            addon:SafeCall("RefreshUI", addon.RefreshUI, addon)
        end)
        pcall(anchor.HookScript, anchor, "OnHide", function()
            if addon.badgeFrame then addon.badgeFrame:Hide() end
            if addon.milestonePopup then addon.milestonePopup:Hide() end
            if addon.drawerFrame then addon.drawerFrame:Hide() end
        end)
    end

    if self.badgeFrame then
        local report = self.lastReport

        local inj = report and (report.injectedCount or 0) or 0
        local held = report and (report.previewHeldCount or 0) or 0
        local pend = report and (report.pendingCount or 0) or 0
        local impSkip = report and (report.importantSkipCount or 0) or 0
        local qDung = self.DungeonPrep and self.DungeonPrep:GetTotalQueuedCount() or 0
        local activeExc = self.ExcursionManager and self.ExcursionManager:GetActiveExcursion()
        local activeBr = self.ChapterBridge and self.ChapterBridge:GetActiveBridge()
        local milestone = (profile.milestonePopupMode ~= "off") and self.ExcursionManager and self.ExcursionManager.pendingMilestone or nil
        local bridgePrompt = (profile.outlevelPopupMode ~= "off") and self.ChapterBridge and self.ChapterBridge.pendingPrompt or nil
        local hasActivity = (activeBr ~= nil or activeExc ~= nil or milestone ~= nil or bridgePrompt ~= nil or inj > 0 or held > 0 or pend > 0 or impSkip > 0 or qDung > 0 or self.previewStockMode)

        if profile.enabled
            and profile.showRXPBadge
            and anchor
            and anchor:IsShown()
            and (hasActivity or profile.showIdleTab ~= false)
        then
            self.badgeFrame:SetParent(anchor)
            AnchorBadgeToCorner(self.badgeFrame, anchor, profile.badgeCorner)

            if activeBr then
                self.badgeFrame.label:SetText("|cff33ff99⏩Brg|r")
                self.badgeFrame.idleAlpha = 0.96
                ApplyDarkBackdrop(self.badgeFrame, 0.05, 0.13, 0.10, 0.94, 0.30, 0.92, 0.55, 0.92)
            elseif activeExc then
                self.badgeFrame.label:SetText("|cff33ffcc↩ Exc|r")
                self.badgeFrame.idleAlpha = 0.96
                ApplyDarkBackdrop(self.badgeFrame, 0.05, 0.13, 0.14, 0.94, 0.25, 0.90, 0.75, 0.92)
            elseif self.previewStockMode then
                self.badgeFrame.label:SetText("|cff88ddffStock|r")
                self.badgeFrame.idleAlpha = 0.92
                ApplyDarkBackdrop(self.badgeFrame, 0.06, 0.13, 0.20, 0.92, 0.35, 0.75, 0.95, 0.9)
            elseif milestone then
                self.badgeFrame.label:SetText(inj > 0 and fmt("|cff66ffcc⚡|r|cff55ddff+%d|r", inj) or "|cff66ffcc⚡Class|r")
                self.badgeFrame.idleAlpha = 0.95
                ApplyDarkBackdrop(self.badgeFrame, 0.05, 0.11, 0.13, 0.93, 0.30, 0.88, 0.78, 0.90)
            elseif bridgePrompt then
                self.badgeFrame.label:SetText(inj > 0 and fmt("|cffffcc44⏩|r|cff55ddff+%d|r", inj) or "|cffffcc44⏩Next|r")
                self.badgeFrame.idleAlpha = 0.95
                ApplyDarkBackdrop(self.badgeFrame, 0.08, 0.09, 0.08, 0.93, 0.90, 0.72, 0.25, 0.90)
            elseif pend > 0 then
                self.badgeFrame.label:SetText(fmt("|cffffcc33?%d|r", pend))
                self.badgeFrame.idleAlpha = 0.95
                ApplyDarkBackdrop(self.badgeFrame, 0.08, 0.09, 0.11, 0.92, 0.95, 0.75, 0.20, 0.9)
            elseif impSkip > 0 and inj > 0 then
                self.badgeFrame.label:SetText(fmt("|cff55ddff+%d|r |cffffaa33!%d|r", inj, impSkip))
                self.badgeFrame.idleAlpha = 0.95
                ApplyDarkBackdrop(self.badgeFrame, 0.07, 0.09, 0.12, 0.92, 0.95, 0.62, 0.20, 0.9)
            elseif impSkip > 0 then
                self.badgeFrame.label:SetText(fmt("|cffffaa33!%d|r", impSkip))
                self.badgeFrame.idleAlpha = 0.95
                ApplyDarkBackdrop(self.badgeFrame, 0.07, 0.09, 0.12, 0.92, 0.95, 0.62, 0.20, 0.9)
            elseif inj > 0 then
                self.badgeFrame.label:SetText(fmt("%s|cff55ddff+%d|r", LINK_ICON, inj))
                self.badgeFrame.idleAlpha = 0.90
                ApplyDarkBackdrop(self.badgeFrame, 0.05, 0.09, 0.13, 0.90, 0.20, 0.65, 0.85, 0.80)
            elseif qDung > 0 then
                self.badgeFrame.label:SetText(fmt("|cffcc88ffD:%d|r", qDung))
                self.badgeFrame.idleAlpha = 0.82
                ApplyDarkBackdrop(self.badgeFrame, 0.06, 0.07, 0.12, 0.88, 0.55, 0.38, 0.85, 0.75)
            else
                -- Ultra-subtle idle tab (`[🔗]`)
                self.badgeFrame.label:SetText(LINK_ICON)
                self.badgeFrame.idleAlpha = 0.50
                ApplyDarkBackdrop(self.badgeFrame, 0.05, 0.07, 0.10, 0.75, 0.18, 0.38, 0.52, 0.55)
            end

            self.badgeFrame:SetAlpha(self.badgeFrame.idleAlpha or 0.9)
            local textW = self.badgeFrame.label:GetStringWidth() or 16
            self.badgeFrame:SetWidth(math_max(24, textW + 12))
            self.badgeFrame:Show()
        else
            self.badgeFrame:Hide()
        end
    end

    self:RefreshMilestonePopup(anchor, profile)

    if self.drawerFrame and self.drawerFrame:IsShown() then
        self:PopulateDrawer()
    end
end

function addon:ToggleInspector(forceShow, targetTab)
    if _G.InCombatLockdown and _G.InCombatLockdown() then
        self:Notify("Cannot open GuideWeaver drawer during combat.")
        return
    end

    local d = self:EnsureDrawer()
    if not d then return end

    if targetTab then
        self.activeDrawerTab = targetTab
        if targetTab == "dungeons" and not self.selectedDungeonIdx and self.DungeonPrep then
            self.selectedDungeonIdx = self.DungeonPrep:GetRecommendedDungeonIndex()
        end
    end

    if d:IsShown() and not forceShow then
        d:Hide()
        self:RefreshUI()
        return
    end

    if self.milestonePopup then
        self.milestonePopup:Hide()
    end
    d:Show()
    self:PopulateDrawer()
end
