local addonName, addon = ...
addon = _G.RXPBestQuest or addon

local ipairs, tostring = ipairs, tostring
local fmt = string.format
local math_floor = math.floor

--------------------------------------------------------------------------------
-- UI
-- 1. Subtle status pill anchored to RXP's active Guide Window (v2 or v1),
--    lighting up in amber when `RECOMMENDED_SKIP` alerts warn about far chains
--    with major downstream payoffs (chains ahead, Rare/Epic gear, Dungeons).
-- 2. Rich AceGUI Chain Inspector (/rxpbq) for reviewing, approving, forcing,
--    dismissing alerts, or ignoring individual quest/prerequisite chains.
--------------------------------------------------------------------------------
local STATUS_COLORS = {
    INJECT = "|cff33ff99[Injected]|r",
    FORCED = "|cff00ccff[Forced]|r",
    PENDING_PROMPT = "|cffffcc33[Needs Approval]|r",
    RECOMMENDED_SKIP = "|cffff9933[Important — Far (Skip Rec.)]|r",
    SKIPPED = "|cffaaaaaa[Skipped]|r",
    IGNORED = "|cffff6666[Ignored]|r",
}

local DECISION_SORT_PRIORITY = {
    RECOMMENDED_SKIP = 1,
    PENDING_PROMPT = 2,
    FORCED = 3,
    INJECT = 4,
    SKIPPED = 5,
    IGNORED = 6,
}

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

function addon:InitializeUI()
    if self.badgeFrame or not _G.CreateFrame then return end

    local template = _G.BackdropTemplateMixin and "BackdropTemplate" or nil
    local btn = _G.CreateFrame("Button", "RXPBestQuestBadge", _G.UIParent, template)
    btn:SetSize(110, 18)
    btn:SetFrameStrata("MEDIUM")
    btn:SetFrameLevel(50)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    if btn.SetBackdrop then
        btn:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\Buttons\\WHITE8x8",
            edgeSize = 1,
        })
        btn:SetBackdropColor(0.06, 0.11, 0.16, 0.88)
        btn:SetBackdropBorderColor(0.20, 0.60, 0.85, 0.75)
    end

    local label = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("CENTER", btn, "CENTER", 0, 0)
    btn.label = label

    btn:SetScript("OnEnter", function(selfBtn)
        if not _G.GameTooltip or _G.GameTooltip:IsForbidden() then return end
        _G.GameTooltip:SetOwner(selfBtn, "ANCHOR_TOP")
        _G.GameTooltip:ClearLines()
        _G.GameTooltip:AddLine("RXP Best Quest", 0.2, 0.8, 1.0)

        local report = addon.lastReport
        if report then
            if (report.importantSkipCount or 0) > 0 then
                _G.GameTooltip:AddLine(
                    fmt("! %d far chain(s) recommended to skip — forfeits chain/rewards ahead!", report.importantSkipCount),
                    1.0, 0.65, 0.2
                )
            end
            if (report.pendingCount or 0) > 0 then
                _G.GameTooltip:AddLine(fmt("%d chain(s) awaiting review (Prompt Mode)", report.pendingCount), 1.0, 0.82, 0.2)
            end
            if (report.injectedCount or 0) > 0 then
                _G.GameTooltip:AddLine(fmt("%d chain(s) woven into guide (%d steps)", report.injectedCount, report.injectedStepCount or 0), 0.3, 1.0, 0.6)
            end
            if (report.skippedCount or 0) > 0 then
                _G.GameTooltip:AddLine(fmt("%d low-value/far chain(s) skipped", report.skippedCount), 0.65, 0.65, 0.65)
            end

            -- Show Important Skips first in tooltip so player sees what would be missed!
            local shownImportant = 0
            for _, cand in ipairs(report.candidates or {}) do
                if cand.decision == "RECOMMENDED_SKIP" then
                    shownImportant = shownImportant + 1
                    if shownImportant == 1 then
                        _G.GameTooltip:AddLine(" ")
                        _G.GameTooltip:AddLine("Important Far Chains (Skip Recommended):", 1.0, 0.7, 0.25)
                    end
                    if shownImportant <= 4 then
                        local payoffSummary = (cand.payoff and cand.payoff.summaryText) or "Follow-up chain"
                        _G.GameTooltip:AddDoubleLine(
                            fmt("  ! %s", tostring(cand.targetQuestName)),
                            fmt("Total +%d XP", cand.fullChainXP or cand.totalXP or 0),
                            1.0, 0.82, 0.4, 1.0, 0.75, 0.3
                        )
                        _G.GameTooltip:AddLine(fmt("     Also skips: %s", payoffSummary), 0.85, 0.85, 0.85, true)
                    end
                end
            end

            -- Show Injected / Pending chains
            local shownActive = 0
            for _, cand in ipairs(report.candidates or {}) do
                if cand.inject or cand.decision == "PENDING_PROMPT" then
                    shownActive = shownActive + 1
                    if shownActive == 1 then
                        _G.GameTooltip:AddLine(" ")
                        _G.GameTooltip:AddLine("Active / Woven Chains:", 0.4, 0.95, 0.65)
                    end
                    if shownActive <= 5 then
                        local tag = cand.isLookahead and "[Next] " or (cand.isBreadcrumb and "[BC] " or "")
                        _G.GameTooltip:AddDoubleLine(
                            fmt("  %s%s", tag, tostring(cand.targetQuestName)),
                            fmt("+%d XP (+%d yd)", cand.totalXP or 0, math_floor(cand.detourYards or 0)),
                            0.9, 0.9, 0.9, 0.4, 0.9, 0.6
                        )
                    end
                end
            end
        end

        _G.GameTooltip:AddLine(" ")
        if report and (report.pendingCount or 0) > 0 then
            _G.GameTooltip:AddLine("Left-Click: Inspect / Force  |  Shift-Click: Approve All  |  Right-Click: Settings", 0.55, 0.75, 0.95)
        else
            _G.GameTooltip:AddLine("Left-Click: Inspect / Force Inject  |  Right-Click: Settings", 0.55, 0.75, 0.95)
        end
        _G.GameTooltip:Show()
    end)

    btn:SetScript("OnLeave", function()
        if _G.GameTooltip and not _G.GameTooltip:IsForbidden() then
            _G.GameTooltip:Hide()
        end
    end)

    btn:SetScript("OnClick", function(_, mouseButton)
        if mouseButton == "RightButton" then
            addon:OpenSettings()
        elseif _G.IsShiftKeyDown and _G.IsShiftKeyDown() then
            addon:ApproveAllPromptCandidates()
        else
            addon:ToggleInspector()
        end
    end)

    btn:Hide()
    self.badgeFrame = btn
    self:RefreshUI()
end

function addon:RefreshUI()
    if self.badgeFrame then
        local profile = self.db and self.db.profile or self.DEFAULTS.profile
        local report = self.lastReport
        local anchor = ResolveRxpAnchorFrame()

        local inj = report and (report.injectedCount or 0) or 0
        local pend = report and (report.pendingCount or 0) or 0
        local impSkip = report and (report.importantSkipCount or 0) or 0

        if profile.enabled
            and profile.showRXPBadge
            and anchor
            and anchor:IsShown()
            and (inj > 0 or pend > 0 or impSkip > 0)
        then
            self.badgeFrame:SetParent(anchor)
            self.badgeFrame:ClearAllPoints()
            self.badgeFrame:SetPoint("BOTTOMRIGHT", anchor, "TOPRIGHT", -2, 2)

            if pend > 0 then
                self.badgeFrame.label:SetText(fmt("|cffffcc33Review +%d Pre-Req%s|r", pend, pend == 1 and "" or "s"))
                if self.badgeFrame.SetBackdropBorderColor then
                    self.badgeFrame:SetBackdropBorderColor(0.95, 0.75, 0.20, 0.9)
                end
            elseif impSkip > 0 and inj > 0 then
                self.badgeFrame.label:SetText(fmt("|cff55ddff+%d|r |cffffaa33| ! %d Far Chain%s|r", inj, impSkip, impSkip == 1 and "" or "s"))
                if self.badgeFrame.SetBackdropBorderColor then
                    self.badgeFrame:SetBackdropBorderColor(0.95, 0.62, 0.20, 0.9)
                end
            elseif impSkip > 0 then
                self.badgeFrame.label:SetText(fmt("|cffffaa33! %d Far Chain%s|r", impSkip, impSkip == 1 and "" or "s"))
                if self.badgeFrame.SetBackdropBorderColor then
                    self.badgeFrame:SetBackdropBorderColor(0.95, 0.62, 0.20, 0.9)
                end
            else
                self.badgeFrame.label:SetText(fmt("|cff55ddff+%d Pre-Req%s|r", inj, inj == 1 and "" or "s"))
                if self.badgeFrame.SetBackdropBorderColor then
                    self.badgeFrame:SetBackdropBorderColor(0.20, 0.65, 0.85, 0.75)
                end
            end

            local textWidth = self.badgeFrame.label:GetStringWidth() or 80
            self.badgeFrame:SetWidth(math.max(84, textWidth + 16))
            self.badgeFrame:Show()
        else
            self.badgeFrame:Hide()
        end
    end

    if self.inspectorWindow and self.inspectorWindow.frame and self.inspectorWindow.frame:IsShown() then
        self:PopulateInspector()
    end
end

local function FormatChainDetail(cand)
    local names = {}
    for _, qid in ipairs(cand.chainQuestIds or {}) do
        local q = addon.Adapter:GetQuestData(qid)
        names[#names + 1] = q and fmt("%s (#%d)", q.name, qid) or fmt("#%d", qid)
    end
    local chainStr = #names > 0 and table.concat(names, " -> ") or fmt("#%d", cand.targetQuestId)

    local badges = {}
    if cand.isDungeon then badges[#badges + 1] = "|cffcc88ff[Dungeon]|r" end
    if cand.isLookahead then badges[#badges + 1] = "|cff88ccff[Next Chapter]|r" end
    if cand.isBreadcrumb then badges[#badges + 1] = "|cffaaddee[Breadcrumb]|r" end
    if cand.isOptionalTurnin then badges[#badges + 1] = "|cffeecc88[Cross-Guide Turn-In]|r" end

    local prefix = #badges > 0 and (table.concat(badges, " ") .. " ") or ""
    local slotInfo = cand.firstSlot and fmt(" • Woven before Step %d", cand.firstSlot) or ""
    local detourText = (cand.detourYards and cand.detourYards >= 20000)
        and "Other Continent / Far Zone"
        or fmt("+%d yd", math_floor(cand.detourYards or 0))

    local xpLine = fmt("|cff55ff88+%d XP|r", cand.totalXP or 0)
    if cand.fullChainXP and cand.fullChainXP > (cand.totalXP or 0) then
        xpLine = fmt("%s (Full Chain Ahead: |cffffd100+%d XP|r)", xpLine, cand.fullChainXP)
    end

    local payoffLine = ""
    if cand.payoff and cand.payoff.summaryText then
        payoffLine = fmt("\n   Chain Ahead / Rewards: |cffffcc66%s|r", cand.payoff.summaryText)
    end

    return fmt(
        "%s %s|cffffd100%s|r\n   Pre-Req Chain: %s\n   Est. Value: %s • Detour: |cff88ddff%s|r%s%s\n   Status: |cffbbbbbb%s|r",
        STATUS_COLORS[cand.decision] or "[Info]",
        prefix,
        tostring(cand.targetQuestName),
        chainStr,
        xpLine,
        detourText,
        slotInfo,
        payoffLine,
        tostring(cand.reason or "")
    )
end

function addon:PopulateInspector()
    local AceGUI = _G.LibStub and _G.LibStub("AceGUI-3.0", true)
    local win = self.inspectorWindow
    if not (AceGUI and win) then return end

    win:ReleaseChildren()
    win:SetLayout("Flow")

    local report = self.lastReport
    local summaryText = report
        and fmt(
            "Guide: |cffffd100%s|r  |  Injected: |cff33ff99%d|r  Alerts (Far): |cffff9933%d|r  Pending: |cffffcc33%d|r  Skipped: |cffaaaaaa%d|r",
            tostring(report.guideName or "None"),
            report.injectedCount or 0,
            report.importantSkipCount or 0,
            report.pendingCount or 0,
            report.skippedCount or 0
        )
        or "No active RestedXP guide loaded yet."

    local summaryLabel = AceGUI:Create("Label")
    summaryLabel:SetText(summaryText)
    summaryLabel:SetFullWidth(true)
    win:AddChild(summaryLabel)

    -- Top toolbar buttons
    if report and (report.pendingCount or 0) > 0 then
        local approveAllBtn = AceGUI:Create("Button")
        approveAllBtn:SetText("Approve All Pending")
        approveAllBtn:SetWidth(170)
        approveAllBtn:SetCallback("OnClick", function()
            addon:ApproveAllPromptCandidates()
        end)
        win:AddChild(approveAllBtn)
    end

    local rescanBtn = AceGUI:Create("Button")
    rescanBtn:SetText("Re-Scan Guide")
    rescanBtn:SetWidth(140)
    rescanBtn:SetCallback("OnClick", function()
        addon:HandleSlashCommand("reload")
    end)
    win:AddChild(rescanBtn)

    local settingsBtn = AceGUI:Create("Button")
    settingsBtn:SetText("Settings")
    settingsBtn:SetWidth(120)
    settingsBtn:SetCallback("OnClick", function()
        addon:OpenSettings()
    end)
    win:AddChild(settingsBtn)

    local scroll = AceGUI:Create("ScrollFrame")
    scroll:SetLayout("List")
    scroll:SetFullWidth(true)
    scroll:SetFullHeight(true)
    win:AddChild(scroll)

    local rawCandidates = report and report.candidates or {}
    if #rawCandidates == 0 then
        local emptyMsg = AceGUI:Create("Label")
        emptyMsg:SetText("\n|cff88ffaaAll quests and prerequisites in this guide (and lookahead) are already satisfied or in your Quest Log!|r")
        emptyMsg:SetFullWidth(true)
        scroll:AddChild(emptyMsg)
        return
    end

    -- Sort Important Skips & Pending Prompts to the top so high-impact decisions appear first
    local sorted = {}
    for i, c in ipairs(rawCandidates) do
        sorted[i] = c
    end
    table.sort(sorted, function(a, b)
        local pa = DECISION_SORT_PRIORITY[a.decision] or 99
        local pb = DECISION_SORT_PRIORITY[b.decision] or 99
        if pa ~= pb then return pa < pb end
        return (a.deadlineStep or 999) < (b.deadlineStep or 999)
    end)

    for _, cand in ipairs(sorted) do
        local box = AceGUI:Create("InlineGroup")
        box:SetTitle(fmt("%s (#%d)", tostring(cand.targetQuestName), cand.targetQuestId))
        box:SetFullWidth(true)
        box:SetLayout("Flow")

        local desc = AceGUI:Create("Label")
        desc:SetText(FormatChainDetail(cand))
        desc:SetFullWidth(true)
        box:AddChild(desc)

        local override = addon:GetQuestOverride(cand.targetQuestId)

        if cand.decision == "PENDING_PROMPT" then
            local approveBtn = AceGUI:Create("Button")
            approveBtn:SetText("Approve & Inject")
            approveBtn:SetWidth(150)
            approveBtn:SetCallback("OnClick", function()
                addon:ApprovePromptCandidate(report.guideKey, cand.targetQuestId)
            end)
            box:AddChild(approveBtn)
        end

        if override ~= "force" then
            local forceBtn = AceGUI:Create("Button")
            forceBtn:SetText("Force Inject")
            forceBtn:SetWidth(130)
            forceBtn:SetCallback("OnClick", function()
                addon:SetQuestOverride(cand.targetQuestId, "force")
            end)
            box:AddChild(forceBtn)
        end

        if cand.decision == "RECOMMENDED_SKIP" then
            local dismissBtn = AceGUI:Create("Button")
            dismissBtn:SetText("Dismiss Alert")
            dismissBtn:SetWidth(130)
            dismissBtn:SetCallback("OnClick", function()
                addon:DismissAlert(cand.targetQuestId)
            end)
            box:AddChild(dismissBtn)
        end

        if override ~= "ignore" then
            local ignoreBtn = AceGUI:Create("Button")
            ignoreBtn:SetText("Ignore Quest")
            ignoreBtn:SetWidth(130)
            ignoreBtn:SetCallback("OnClick", function()
                addon:SetQuestOverride(cand.targetQuestId, "ignore")
            end)
            box:AddChild(ignoreBtn)
        end

        if override then
            local autoBtn = AceGUI:Create("Button")
            autoBtn:SetText("Reset to Auto")
            autoBtn:SetWidth(130)
            autoBtn:SetCallback("OnClick", function()
                addon:SetQuestOverride(cand.targetQuestId, nil)
            end)
            box:AddChild(autoBtn)
        end

        scroll:AddChild(box)
    end
end

function addon:ToggleInspector(forceShow)
    if _G.InCombatLockdown and _G.InCombatLockdown() then
        self:Notify("Cannot open Chain Inspector during combat.")
        return
    end

    local AceGUI = _G.LibStub and _G.LibStub("AceGUI-3.0", true)
    if not AceGUI then
        self:Notify("AceGUI-3.0 not available.")
        return
    end

    if self.inspectorWindow then
        if not forceShow then
            self.inspectorWindow:Release()
            self.inspectorWindow = nil
            return
        else
            self:PopulateInspector()
            return
        end
    end

    local win = AceGUI:Create("Frame")
    win:SetTitle("RXP Best Quest — Chain & Pre-Req Inspector")
    win:SetStatusText("/rxpbq  •  /rxpbq config  •  /rxpbq reset")
    win:SetLayout("Flow")
    win:SetWidth(640)
    win:SetHeight(500)
    win:SetCallback("OnClose", function(widget)
        AceGUI:Release(widget)
        self.inspectorWindow = nil
    end)

    self.inspectorWindow = win
    self:PopulateInspector()
end
