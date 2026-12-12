local addonName, addon = ...
addon = _G.GuideWeaver or _G.RXPBestQuest or addon

local pairs, ipairs, tostring, tonumber, type = pairs, ipairs, tostring, tonumber, type
local fmt = string.format
local math_floor, math_max, math_min, math_ceil = math.floor, math.max, math.min, math.ceil
local tinsert = table.insert

--------------------------------------------------------------------------------
-- UI (Honed Minimalist Sidecar Edition)
-- 1. Ultra-compact corner tab (`RXPBestQuestBadge`) tucked flush against the
--    edge of RXP's Guide Window (~26-56px wide, zero titlebar clutter).
-- 2. Clean pop-out side drawer (`RXPBestQuestDrawer`, 304px wide, pure native
--    WoW frames: zero AceGUI dependency) organized for fast decisions:
--      • [Guide] tab: Grouped sections (Class & Excursions, Needs Your Call,
--        Woven Into Route, plus a 1-click collapsible Other/Skipped section),
--        plain-English zone/chain/reward subtitles, and multi-Class-Quest
--        support (simultaneous route-weaving + stacked Excursions).
--      • [Dungeons] tab: Clickable Dungeon Picker dropdown (`▼`), grouped
--        readiness sections, starter NPC/location info, and 1-click deep-link
--        straight to the exact quest page in Forever Dungeon Journal (or
--        Questie Quest Details fallback).
--      • Click ANY quest card to expand an inline detail panel (Start, Goal,
--        Chain progress, Loot, and [Open in Dungeon Journal / Questie Details]).
--      • [Bridge] tab: Outleveled Chapter Wrap-Up & Bridge preview.
--      • [Stock] 1-click toggle to compare unmodified RXP vs. Woven live.
--------------------------------------------------------------------------------
local LINK_ICON = "|TInterface/AddOns/GuideWeaver/Media/icon.png:13:13:0:0|t"
local ICON_READY = "|TInterface/RaidFrame/ReadyCheck-Ready:11:11:0:0|t"
local ICON_ALERT = "|TInterface/DialogFrame/UI-Dialog-Icon-AlertNew:11:11:0:0|t"
local ICON_GEAR  = "|TInterface/Buttons/UI-OptionsButton:12:12:0:0|t"
local ICON_QUEST = "|TInterface/GossipFrame/AvailableQuestIcon:11:11:0:0|t"

local STATUS_SHORT = {
    UNRESOLVED       = "|cffffaa44!|r",
    INJECT           = "|cff33ff99+|r",
    FORCED           = "|cff00ccff*|r",
    PENDING_PROMPT   = "|cffffcc33?|r",
    RECOMMENDED_SKIP = "|cffff9933!|r",
    SKIPPED          = "|cff777777-|r",
    IGNORED          = "|cffff5555x|r",
}

local STATUS_LABELS = {
    UNRESOLVED       = "|cffffbb44Cannot Build Safely|r",
    INJECT           = "|cff33ff99Woven Into Route|r",
    FORCED           = "|cff00ccffForced On|r",
    PENDING_PROMPT   = "|cffffcc33Awaiting Approval|r",
    RECOMMENDED_SKIP = "|cffff9933Far Chain (Your Call)|r",
    SKIPPED          = "|cff999999Skipped|r",
    IGNORED          = "|cffff6666Dismissed|r",
}

local DRAWER_WIDTH = 360
local DRAWER_MIN_HEIGHT = 260
local DRAWER_MAX_HEIGHT = 390
local ROW_COLLAPSED_HEIGHT = 40
local HEADER_ROW_HEIGHT = 19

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
        for _, stroke in ipairs(selfBtn.dismissStrokes or {}) do stroke:SetColorTexture(1,0.4,0.35,1) end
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
        for _, stroke in ipairs(selfBtn.dismissStrokes or {}) do stroke:SetColorTexture(0.8,0.94,1,1) end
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

local function CreateDismissButton(parent)
    local button=CreateMiniPillButton(parent,26,26,"")
    button:SetBackdrop(nil)
    button.dismissStrokes={}
    for _, angle in ipairs({math.pi/4,-math.pi/4}) do
        local stroke=button:CreateTexture(nil,"OVERLAY")
        stroke:SetColorTexture(0.8,0.94,1,1)
        stroke:SetSize(18,2)
        stroke:SetPoint("CENTER",button,"CENTER",0,0)
        stroke:SetRotation(angle)
        button.dismissStrokes[#button.dismissStrokes+1]=stroke
    end
    return button
end

function addon:ConfirmSuggestionDismissal(item)
    if not (_G.StaticPopupDialogs and _G.StaticPopup_Show) then return false end
    local ids = {}
    for _, id in ipairs(item.chainQuestIds or {}) do ids[#ids+1]=id end
    local quest_id, name, accept = item.questId, item.name or "this suggestion", item.onConfirm
    local warning = "Dismiss " .. name .. " for this character?\n\n"
        .. (item.warning or "GuideWeaver will stop suggesting and weaving this work. It may unlock abilities, rewards or later quests.")
    if item.payoff and item.payoff ~= "" then warning=warning.."\n\nChain payoff: "..item.payoff end
    warning=warning.."\n\nQuests stay in your log. Original RestedXP steps stay unchanged. "
        .. (item.restoreHint or "Restore suggestions under Dismissed / Not added.")
    _G.StaticPopupDialogs.GUIDEWEAVER_DISMISS = {
        text="%s", button1="Dismiss", button2="Keep", showAlert=true, timeout=0, whileDead=true, hideOnEscape=true,
        OnAccept=function(_, data) data.accept() end,
    }
    _G.StaticPopup_Show("GUIDEWEAVER_DISMISS", warning, nil, {accept=function()
        if accept then accept() else addon:DismissQuestSuggestion(quest_id, ids, name) end
    end})
    return true
end

local function BindDismissButton(row, item)
    row.dismissBtn.tooltipText = "Dismiss this suggestion (shows consequences first)"
    row.dismissBtn:SetScript("OnClick", function() addon:ConfirmSuggestionDismissal(item) end)
    row.dismissBtn:Show()
end

local function ResetDrawerRow(row)
    row:SetHeight(ROW_COLLAPSED_HEIGHT - 2)
    row:SetScript("OnClick", nil) row:SetScript("OnEnter", nil)
    row.sub:SetWordWrap(false)
    if row.sub.SetHeight then row.sub:SetHeight(0) end
    for _, key in ipairs({"btn1","btn2","dismissBtn","detailDiv","detailText","detailBtn1","detailBtn2"}) do
        if row[key] then row[key]:Hide() end
    end
    for _, pill in ipairs(row.itemPills or {}) do pill:Hide() end
end

local function LayoutRowActions(row)
    local gap = row.dismissBtn:IsShown() and 34 or 3
    row.btn1:ClearAllPoints() row.btn1:SetPoint("TOPRIGHT", row, "TOPRIGHT", -gap, -3)
    row.btn2:ClearAllPoints() row.btn2:SetPoint("RIGHT", row.btn1, "LEFT", -3, 0)
    local reserved = gap + 8
    for _, button in ipairs({row.btn1,row.btn2}) do
        if button:IsShown() then reserved=reserved+(button.GetWidth and button:GetWidth() or button.width or 50)+3 end
    end
    row.title:SetWidth(DRAWER_WIDTH - 32 - reserved)
end

local function FormatCompactXP(xp)
    xp = xp or 0
    if xp >= 1000 then
        return fmt("+%.1fk XP", xp / 1000)
    end
    return fmt("+%d XP", xp)
end

--------------------------------------------------------------------------------
-- Shared Physical Item Hover Tooltip (Live Stats + Shift-Compare + Ctrl Try-On)
--------------------------------------------------------------------------------
local function HideComparisonTooltips()
    if _G.ShoppingTooltip1 and _G.ShoppingTooltip1.Hide then _G.ShoppingTooltip1:Hide() end
    if _G.ShoppingTooltip2 and _G.ShoppingTooltip2.Hide then _G.ShoppingTooltip2:Hide() end
end

local function ShowPhysicalItemTooltip(owner, rec)
    if not (rec and _G.GameTooltip and not _G.GameTooltip:IsForbidden()) then return end
    _G.GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    _G.GameTooltip:ClearLines()

    local shown = false
    if rec.hyperlink and type(_G.GameTooltip.SetHyperlink) == "function" then
        local ok = pcall(_G.GameTooltip.SetHyperlink, _G.GameTooltip, rec.hyperlink)
        if ok and (_G.GameTooltip.NumLines == nil or _G.GameTooltip:NumLines() > 0) then
            shown = true
        end
    end
    if not shown and rec.itemId and type(_G.GameTooltip.SetItemByID) == "function" then
        local ok = pcall(_G.GameTooltip.SetItemByID, _G.GameTooltip, rec.itemId)
        if ok then shown = true end
    end
    if not shown then
        _G.GameTooltip:AddLine((rec.colorCode or "|cffffffff") .. tostring(rec.name) .. "|r")
        if rec.slotSummary then
            _G.GameTooltip:AddLine(rec.slotSummary, 0.75, 0.82, 0.90)
        end
        _G.GameTooltip:AddLine("Loading item stats from server...", 0.55, 0.65, 0.75)
    end

    if rec.upgradePct and rec.upgradePct > 0 then
        _G.GameTooltip:AddLine(fmt("GuideWeaver: +%d%% Stat Upgrade", rec.upgradePct), 0.2, 1.0, 0.6)
    end
    if rec.fromStepIndex and rec.fromQuestName then
        _G.GameTooltip:AddLine(fmt("Chain Reward: Step %d (%s)", rec.fromStepIndex, tostring(rec.fromQuestName)), 1.0, 0.82, 0.35)
    end
    _G.GameTooltip:AddLine("Shift: Compare Equipped  |  Ctrl-Click: 3D Try-On", 0.45, 0.72, 0.95)
    _G.GameTooltip:Show()

    if _G.IsShiftKeyDown and _G.IsShiftKeyDown() and type(_G.GameTooltip_ShowCompareItem) == "function" then
        pcall(_G.GameTooltip_ShowCompareItem, _G.GameTooltip)
    else
        HideComparisonTooltips()
    end
end

local function HandlePhysicalItemClick(rec, fallbackOpenQuestId, dungeonHint)
    if not rec then return end
    local link = rec.itemLink or rec.hyperlink
    if _G.IsControlKeyDown and _G.IsControlKeyDown() and link and type(_G.DressUpItemLink) == "function" then
        pcall(_G.DressUpItemLink, link)
        return
    end
    if _G.IsShiftKeyDown and _G.IsShiftKeyDown() and link and type(_G.ChatEdit_InsertLink) == "function" then
        if pcall(_G.ChatEdit_InsertLink, link) then
            return
        end
    end
    local targetQid = rec.fromQuestId or fallbackOpenQuestId
    if targetQid then
        addon.Adapter:OpenExternalQuestView(targetQid, dungeonHint)
    end
end

local function AttachShiftCompareWatcher(btn)
    if not btn or not btn.SetScript then return end
    btn:SetScript("OnUpdate", function(selfBtn)
        if not (selfBtn.itemRecord and _G.GameTooltip and _G.GameTooltip:IsOwned(selfBtn)) then
            return
        end
        local shiftDown = (_G.IsShiftKeyDown and _G.IsShiftKeyDown()) and true or false
        if shiftDown ~= selfBtn.lastShiftState then
            selfBtn.lastShiftState = shiftDown
            if shiftDown and type(_G.GameTooltip_ShowCompareItem) == "function" then
                pcall(_G.GameTooltip_ShowCompareItem, _G.GameTooltip)
            else
                HideComparisonTooltips()
            end
        end
    end)
end

local function StripColorCodes(s)
    if type(s) ~= "string" then return "" end
    return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""))
end

local function FormatChainTrail(questIds, highlightTargetId, followUpNames)
    local Adapter = addon.Adapter
    local parts = {}
    for _, qid in ipairs(questIds or {}) do
        local q = Adapter:GetQuestData(qid)
        local name = (q and q.name) or ("#" .. tostring(qid))
        if Adapter:IsQuestTurnedIn(qid) then
            parts[#parts + 1] = "|cff55cc77[Done] " .. name .. "|r"
        elseif Adapter:IsOnQuest(qid) then
            parts[#parts + 1] = "|cff33ff99[Log] " .. name .. "|r"
        elseif highlightTargetId and qid == highlightTargetId then
            parts[#parts + 1] = "|cffffe088> " .. name .. "|r"
        else
            parts[#parts + 1] = "|cffdde6f0" .. name .. "|r"
        end
    end
    if type(followUpNames) == "table" and #followUpNames > 0 then
        if #followUpNames == 1 then
            parts[#parts + 1] = "|cff88bbdd" .. tostring(followUpNames[1]) .. "|r"
        else
            parts[#parts + 1] = fmt("|cff88bbdd%s (+%d more)|r", tostring(followUpNames[1]), #followUpNames - 1)
        end
    end
    return table.concat(parts, " |cff6688aa->|r ")
end

local function BuildPlainCandidateSubtitle(cand)
    if addon:GetQuestOverride(cand.targetQuestId) == "ignore" or addon:IsAlertDismissed(cand.targetQuestId) or cand.decision == "IGNORED" then
        return "Dismissed for this character; Restore to reconsider"
    end
    if cand.decision == "UNRESOLVED" then
        return cand.reason or addon.Reliability:Reason(cand.reasonCode)
    end
    local Adapter = addon.Adapter
    local firstQ = (cand.chainQuestIds and cand.chainQuestIds[1]) or cand.targetQuestId
    local ctx = Adapter.GetQuestContextInfo and Adapter:GetQuestContextInfo(firstQ, nil, nil) or nil
    local zone = ctx and ctx.shortLocation or nil

    local locTag
    local yd = math_floor(cand.detourYards or 0)
    if yd >= 20000 then
        locTag = zone and ("Far: " .. zone) or "Other Continent"
    elseif yd <= 75 then
        locTag = zone and ("On route • " .. zone) or "On route"
    else
        locTag = zone and fmt("+%dyd • %s", yd, zone) or fmt("+%dyd detour", yd)
    end

    local chainCount = cand.chainQuestIds and #cand.chainQuestIds or 1
    local xpVal = (cand.fullChainXP and cand.fullChainXP > (cand.totalXP or 0) and cand.decision == "RECOMMENDED_SKIP")
        and cand.fullChainXP or (cand.totalXP or 0)
    local xpTag = FormatCompactXP(xpVal)

    local highlight = nil
    local payoff = cand.payoff
    if payoff then
        if payoff.notableRewards and #payoff.notableRewards > 0 then
            highlight = payoff.notableRewards[1].tag
        elseif payoff.hasDungeonFinale then
            highlight = "|cffcc88ffUnlocks Dungeon|r"
        elseif payoff.followUpCount and payoff.followUpCount >= 1 then
            highlight = fmt("|cff88ccff+%d follow-up%s|r", payoff.followUpCount, payoff.followUpCount == 1 and "" or "s")
        end
    end

    if not highlight then
        if cand.questLogBlocked then
            highlight = "|cffff8866Log nearly full|r"
        elseif cand.hasOutdoorElite and not cand.inject then
            highlight = "|cffffaa55Elite (Solo)|r"
        elseif cand.isClassChainQueue and not cand.inject then
            highlight = "|cff88ccffWeaves when nearby|r"
        elseif cand.isDungeonPrep and not cand.inject then
            highlight = "|cffcc88ffWeaves when nearby|r"
        elseif chainCount > 1 then
            highlight = fmt("%d-part chain", chainCount)
        end
    end

    if highlight then
        return fmt("|cff66ee99%s|r • %s • %s", xpTag, locTag, highlight)
    end
    return fmt("|cff66ee99%s|r • %s", xpTag, locTag)
end

local function BuildInlineDetailLines(questId, opts)
    opts = opts or {}
    local Adapter = addon.Adapter
    local ctx = Adapter.GetQuestContextInfo and Adapter:GetQuestContextInfo(questId, nil, opts.dungeonName) or nil
    local lines = {}

    if ctx and ctx.pickupText then
        tinsert(lines, fmt("|cff77bbffStart:|r |cffe8f0f8%s|r", ctx.pickupText))
    end
    if ctx and ctx.objectiveText then
        tinsert(lines, fmt("|cff77bbffGoal:|r |cffd6e0ea%s|r", ctx.objectiveText))
    end
    if opts.chainQuestIds and #opts.chainQuestIds > 0 then
        local trail = FormatChainTrail(opts.chainQuestIds, opts.highlightTargetId or questId, opts.followUpNames)
        if trail ~= "" then
            tinsert(lines, fmt("|cff77bbffChain:|r %s", trail))
        end
    end

    local rewardParts = {}
    local xpToShow = opts.totalXP or (ctx and ctx.xp) or 0
    if xpToShow > 0 then
        rewardParts[#rewardParts + 1] = "|cff66ee99" .. FormatCompactXP(xpToShow) .. "|r"
    end
    if opts.fullChainXP and opts.fullChainXP > xpToShow then
        rewardParts[#rewardParts + 1] = fmt("|cffffd166(%s full chain)|r", FormatCompactXP(opts.fullChainXP))
    end
    local rLabels = opts.rewardLabels or (ctx and ctx.rewardLabels) or {}
    if #rLabels > 0 then
        local maxItems = math_min(3, #rLabels)
        local itemSlice = {}
        for i = 1, maxItems do itemSlice[i] = rLabels[i] end
        rewardParts[#rewardParts + 1] = table.concat(itemSlice, ", ")
    end
    if #rewardParts > 0 then
        tinsert(lines, fmt("|cff77bbffPayoff:|r %s", table.concat(rewardParts, " • ")))
    end

    if opts.whyText and opts.whyText ~= "" then
        tinsert(lines, fmt("|cffffcc66Note:|r |cffc8d2dc%s|r", opts.whyText))
    elseif ctx and ctx.noteText then
        tinsert(lines, fmt("|cffffcc66Tip:|r |cffc8d2dc%s|r", ctx.noteText))
    end

    return table.concat(lines, "\n"), ctx
end

--------------------------------------------------------------------------------
-- Rich Hover Tooltips (Kept crisp & complementary to click-to-expand)
--------------------------------------------------------------------------------
local function ShowCandidateTooltip(owner, cand)
    if not (_G.GameTooltip and not _G.GameTooltip:IsForbidden() and cand) then return end
    _G.GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    _G.GameTooltip:ClearLines()
    _G.GameTooltip:AddLine(fmt("%s (#%d)", tostring(cand.targetQuestName), cand.targetQuestId), 1.0, 0.84, 0.2)

    local statusText = cand.previewSuppressed
        and "|cff66ccffAdded steps hidden|r"
        or (STATUS_LABELS[cand.decision] or tostring(cand.decision))
    _G.GameTooltip:AddDoubleLine("Status:", statusText, 0.7, 0.7, 0.7, 1, 1, 1)

    local detourStr = (cand.detourYards and cand.detourYards >= 20000)
        and "Other Continent / Far"
        or fmt("+%d yd", math_floor(cand.detourYards or 0))
    _G.GameTooltip:AddDoubleLine(
        fmt("Immediate: +%d XP", cand.totalXP or 0),
        "Detour: " .. detourStr,
        0.4, 0.95, 0.6, 0.55, 0.85, 1.0
    )

    if cand.payoff and cand.payoff.summaryText then
        _G.GameTooltip:AddLine("Payoff: " .. cand.payoff.summaryText, 1.0, 0.78, 0.4, true)
    end
    if cand.reason then
        _G.GameTooltip:AddLine(cand.explanation or addon.Reliability:Describe(cand), 0.72, 0.78, 0.84, true)
    end
    _G.GameTooltip:AddLine("Click card for quest details  |  Right-Click: Open Journal/Details", 0.45, 0.72, 0.95)
    _G.GameTooltip:Show()
end

local function ShowDungeonEntryTooltip(owner, entry)
    if not (_G.GameTooltip and not _G.GameTooltip:IsForbidden() and entry) then return end
    _G.GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    _G.GameTooltip:ClearLines()
    _G.GameTooltip:AddLine(fmt("%s (Lvl %d)", tostring(entry.name), entry.questLevel or 1), 1.0, 0.84, 0.2)

    if entry.pickupText then
        _G.GameTooltip:AddLine("Start: " .. entry.pickupText, 0.78, 0.88, 1.0, true)
    end
    if entry.objectiveText then
        _G.GameTooltip:AddLine("Goal: " .. entry.objectiveText, 0.86, 0.88, 0.92, true)
    end

    if entry.status == "DONE" then
        _G.GameTooltip:AddLine("Already completed on this character.", 0.45, 0.9, 0.55)
    elseif entry.status == "IN_LOG" then
        _G.GameTooltip:AddLine("Already in your Quest Log: ready for the dungeon!", 0.4, 0.95, 0.65)
    elseif entry.status == "READY" then
        _G.GameTooltip:AddLine("No missing prerequisites: pick up directly.", 0.6, 0.9, 1.0)
    elseif entry.status == "NEEDS_CHAIN" then
        _G.GameTooltip:AddLine(fmt("Missing %d outdoor pre-quest(s):", #entry.prereqNames), 1.0, 0.72, 0.3)
        _G.GameTooltip:AddLine("  " .. table.concat(entry.prereqNames, " -> ") .. " -> " .. entry.name, 0.9, 0.9, 0.95, true)
    end

    if entry.rewardLabels and #entry.rewardLabels > 0 then
        _G.GameTooltip:AddLine("Rewards: " .. table.concat(entry.rewardLabels, ", "), 1, 1, 1, true)
    end
    local extLabel = entry.externalLabel or "Quest Details"
    _G.GameTooltip:AddLine(fmt("Click card to expand  |  Right-Click: Open %s", extLabel), 0.45, 0.72, 0.95)
    _G.GameTooltip:Show()
end

--------------------------------------------------------------------------------
-- Compact Popup List Helper (Right-Click Quick Menu & Dungeon Picker Dropdown)
--------------------------------------------------------------------------------
local function PopulatePopupMenu(menu, anchorBtn, items, width)
    local rowH = 20
    width = width or 212
    menu.rows = menu.rows or {}

    for idx, item in ipairs(items) do
        local r = menu.rows[idx]
        if not r then
            r = CreateMiniPillButton(menu, width - 8, rowH - 2, "")
            r.label:ClearAllPoints()
            r.label:SetPoint("LEFT", r, "LEFT", 6, 0)
            r.label:SetJustifyH("LEFT")
            r.label:SetWidth(width - 18)
            r.label:SetWordWrap(false)
            menu.rows[idx] = r
        end
        r:SetPoint("TOPLEFT", menu, "TOPLEFT", 4, -4 - ((idx - 1) * rowH))
        r:SetWidth(width - 8)
        r.label:SetWidth(width - 18)
        r.label:SetText(item.text)
        r.UpdateVisualState = function(b)
            if item.active then
                ApplyDarkBackdrop(b, 0.15, 0.29, 0.42, 1.0, 0.35, 0.78, 1.0, 0.92)
            else
                ApplyDarkBackdrop(b, 0.10, 0.15, 0.21, 0.95, 0.22, 0.44, 0.62, 0.65)
            end
        end
        r:UpdateVisualState()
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

function addon:ShowDungeonPickerMenu(anchorBtn)
    if not _G.CreateFrame then return end
    if self.dungeonPickerMenu and self.dungeonPickerMenu:IsShown() then
        self.dungeonPickerMenu:Hide()
        return
    end

    if not self.dungeonPickerMenu then
        local template = _G.BackdropTemplateMixin and "BackdropTemplate" or nil
        local m = _G.CreateFrame("Frame", "RXPBestQuestDungeonPicker", _G.UIParent, template)
        m:SetFrameStrata("DIALOG")
        m:SetFrameLevel(130)
        m:EnableMouse(true)
        m:SetClampedToScreen(true)
        ApplyDarkBackdrop(m, 0.04, 0.07, 0.11, 0.98, 0.24, 0.62, 0.86, 0.95)
        self.dungeonPickerMenu = m
        if type(_G.UISpecialFrames) == "table" then
            tinsert(_G.UISpecialFrames, "RXPBestQuestDungeonPicker")
        end
    end

    local items = {}
    if self.activeDrawerTab == "bridge" and self.ChapterBridge then
        local rxp = self.Adapter and self.Adapter.rxp
        local curGuide = rxp and rxp.currentGuide
        if curGuide and not curGuide.empty then
            local stepCoords = self.RoutePlanner:BuildStepCoordinateMap(curGuide)
            for hop = 1, 5 do
                local ev = self.ChapterBridge:EvaluateBridge(curGuide, 1, stepCoords, hop)
                if not (ev and ev.hasNextGuide and ev.targetInfo and ev.hopIndex == hop) then
                    break
                end
                local hIdx = hop
                tinsert(items, {
                    active = (self.selectedBridgeHop == hIdx),
                    text = fmt(">> %s", tostring(ev.targetInfo.displayName)),
                    fn = function()
                        self.selectedBridgeHop = hIdx
                        self:PopulateDrawer()
                    end,
                })
            end
        end
    else
        local list = self.DungeonPrep and self.DungeonPrep:GetDungeons() or {}
        local recIdx = self.DungeonPrep and self.DungeonPrep:GetRecommendedDungeonIndex() or 1
        for idx, d in ipairs(list) do
            local dIdx = idx
            local eval = self.DungeonPrep:EvaluateDungeon(d.id)
            local statusBadge = ""
            if eval then
                if eval.needsChainCount > 0 then
                    statusBadge = fmt(" |cffffaa33(%d pre)|r", eval.needsChainCount)
                elseif eval.readyCount > 0 then
                    statusBadge = fmt(" |cff55ee99(%d rdy)|r", eval.readyCount)
                elseif eval.doneCount > 0 then
                    statusBadge = " |cff77aa88(Done)|r"
                end
            end
            local star = (dIdx == recIdx) and "|cffffd100*|r " or ""
            tinsert(items, {
                active = (self.selectedDungeonIdx == dIdx),
                text = fmt("%s%s |cff99aabb%d-%d|r%s", star, d.name, d.minLevel, d.maxLevel, statusBadge),
                fn = function()
                    self.selectedDungeonIdx = dIdx
                    self.expandedRowKey = nil
                    self:PopulateDrawer()
                end,
            })
        end
    end

    if #items > 0 then
        PopulatePopupMenu(self.dungeonPickerMenu, anchorBtn, items, 244)
    end
end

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
        m:SetFrameLevel(125)
        m:EnableMouse(true)
        ApplyDarkBackdrop(m, 0.05, 0.08, 0.12, 0.97, 0.22, 0.58, 0.82, 0.9)
        m.rows = {}
        self.quickMenu = m
    end

    local items = {}

    local activeBr = self.ChapterBridge and self.ChapterBridge:GetActiveBridge()
    if activeBr then
        tinsert(items, {
            text = "|cff33ff99<< Cancel Chapter Bridge|r",
            fn = function() addon.ChapterBridge:CancelBridge() end,
        })
    end

    local activeExc = self.ExcursionManager and self.ExcursionManager:GetActiveExcursion()
    if activeExc then
        tinsert(items, {
            text = "|cff33ffcc<< End Excursion & Return|r",
            fn = function() addon.ExcursionManager:CancelExcursion() end,
        })
    end

    local classChains = self.ExcursionManager and self.ExcursionManager:GetVisibleClassChains() or {}
    for _, cc in ipairs(classChains) do
        if not (self.ExcursionManager and self.ExcursionManager:IsChainInActiveExcursion(cc.questId)) then
            local mName = tostring(cc.name)
            if #mName > 18 then mName = mName:sub(1, 16) .. ".." end
            local qid = cc.questId
            local verb = activeExc and "+Stack:" or "Go Now:"
            tinsert(items, {
                text = fmt("|cff66ffcc* %s|r %s", verb, mName),
                fn = function() addon.ExcursionManager:StartExcursion(qid) end,
            })
        end
    end

    tinsert(items, {
        text = self.previewStockMode and "|cff33ff99Show GuideWeaver steps|r" or "|cff88ddffHide GuideWeaver steps|r",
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
                    text = fmt("|cffff7777x Skip:|r %s", qName),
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
        text = "|cffffcc55>> Chapter Bridge (Outlevel)|r",
        fn = function() addon:ToggleInspector(true, "bridge") end,
    })
    tinsert(items, {
        text = "|cffcc99ffDungeon Prep Check|r",
        fn = function() addon:ToggleInspector(true, "dungeons") end,
    })
    tinsert(items, {
        text = "|cffccccccSettings (/gw config)|r",
        fn = function() addon:OpenSettings() end,
    })

    PopulatePopupMenu(self.quickMenu, anchorBtn, items, 212)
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
            _G.GameTooltip:AddLine("GuideWeaver steps hidden; RestedXP remains visible", 0.55, 0.85, 1.0)
        end
        if report then
            _G.GameTooltip:AddLine(
                fmt("Quest Log: %d/%d (Peak in chapter: %d/%d)",
                    report.questLogCount or 0, report.questLogMax or 20,
                    report.questLogPeak or 0, report.questLogMax or 20),
                0.72, 0.78, 0.85
            )
            local reviewCount = #addon:GetGuideCardGroups(report).attention
            if reviewCount > 0 then
                _G.GameTooltip:AddLine(fmt("%d current-route item(s) to review", reviewCount), 1.0, 0.65, 0.2)
            end
            if (report.pendingCount or 0) > 0 then
                _G.GameTooltip:AddLine(fmt("? %d chain(s) awaiting approval", report.pendingCount), 1.0, 0.82, 0.25)
            end
            if (report.injectedCount or 0) > 0 then
                _G.GameTooltip:AddLine(fmt("+%d chain(s) woven (%d steps)", report.injectedCount, report.injectedStepCount or 0), 0.3, 1.0, 0.6)
            elseif (report.previewHeldCount or 0) > 0 then
                _G.GameTooltip:AddLine(fmt("%d chain(s) hidden from the guide", report.previewHeldCount), 0.55, 0.82, 1.0)
            end
        end

        local cChains = addon.ExcursionManager and addon.ExcursionManager:GetVisibleClassChains() or {}
        if #cChains > 0 then
            _G.GameTooltip:AddLine(fmt("* %d Class Quest chain(s) available", #cChains), 0.4, 1.0, 0.82)
        end

        local qDung = addon.DungeonPrep and addon.DungeonPrep:GetTotalQueuedCount() or 0
        if qDung > 0 then
            _G.GameTooltip:AddLine(fmt("Dungeon Prep: %d pre-chain(s) queued", qDung), 0.8, 0.6, 1.0)
        end

        _G.GameTooltip:AddLine(" ")
        _G.GameTooltip:AddLine("Click: Open Sidecar  |  Alt-Click: Hide/show added steps  |  Right-Click: Quick Menu", 0.55, 0.75, 0.95)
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
    d:SetSize(DRAWER_WIDTH, 310)
    d:SetFrameStrata("MEDIUM")
    d:SetFrameLevel(60)
    d:EnableMouse(true)
    d:SetClampedToScreen(true)
    ApplyDarkBackdrop(d, 0.04, 0.07, 0.10, 0.96, 0.20, 0.54, 0.78, 0.92)

    if type(_G.UISpecialFrames) == "table" then
        tinsert(_G.UISpecialFrames, "RXPBestQuestDrawer")
    end

    -- Tabs above clearly labeled visibility/settings controls. [⚙] [×]
    local tabGuide = CreateMiniPillButton(d, 60, 22, "Guide")
    tabGuide:SetPoint("TOPLEFT", d, "TOPLEFT", 5, -4)
    tabGuide.tooltipText = "Active route weaving, Class Quests & chain decisions"
    tabGuide:SetScript("OnClick", function()
        self.activeDrawerTab = "guide"
        if self.dungeonPickerMenu then self.dungeonPickerMenu:Hide() end
        self:PopulateDrawer()
    end)
    d.tabGuide = tabGuide

    local tabBridge = CreateMiniPillButton(d, 60, 22, "Bridge")
    tabBridge:SetPoint("LEFT", tabGuide, "RIGHT", 2, 0)
    tabBridge.tooltipText = "Outleveled Chapter Wrap-Up & Bridge into next guide"
    tabBridge:SetScript("OnClick", function()
        self.activeDrawerTab = "bridge"
        self.selectedBridgeHop = nil
        if self.dungeonPickerMenu then self.dungeonPickerMenu:Hide() end
        self:PopulateDrawer()
    end)
    d.tabBridge = tabBridge

    local tabDungeons = CreateMiniPillButton(d, 80, 22, "Dungeons")
    tabDungeons:SetPoint("LEFT", tabBridge, "RIGHT", 2, 0)
    tabDungeons.tooltipText = "Dungeon Quest Checklist & Forever Dungeon Journal links"
    tabDungeons:SetScript("OnClick", function()
        self.activeDrawerTab = "dungeons"
        if not self.selectedDungeonIdx and addon.DungeonPrep then
            self.selectedDungeonIdx = addon.DungeonPrep:GetRecommendedDungeonIndex()
        end
        if self.dungeonPickerMenu then self.dungeonPickerMenu:Hide() end
        self:PopulateDrawer()
    end)
    d.tabDungeons = tabDungeons

    local closeBtn = CreateMiniPillButton(d, 48, 22, "Close")
    closeBtn:SetPoint("TOPRIGHT", d, "TOPRIGHT", -4, -4)
    closeBtn.tooltipText = "Close (/gw)"
    closeBtn:SetScript("OnClick", function()
        if self.dungeonPickerMenu then self.dungeonPickerMenu:Hide() end
        d:Hide()
        addon:RefreshUI()
    end)

    local gearBtn = CreateMiniPillButton(d, 70, 22, "Settings")
    gearBtn:SetPoint("TOPRIGHT", d, "TOPRIGHT", -5, -30)
    gearBtn.tooltipText = "Settings (/gw config)"
    gearBtn:SetScript("OnClick", function() addon:OpenSettings() end)

    local stockBtn = CreateMiniPillButton(d, 150, 22, "Hide added steps")
    stockBtn:SetPoint("TOPLEFT", d, "TOPLEFT", 5, -30)
    stockBtn.tooltipText = "Hide only GuideWeaver-added steps. RestedXP stays visible. Click again to show added steps and return to your saved place."
    stockBtn:SetScript("OnClick", function() addon:ToggleStockPreview() end)
    d.stockBtn = stockBtn
    for _, control in ipairs({tabGuide, tabBridge, tabDungeons, closeBtn, gearBtn, stockBtn}) do
        if control.label.SetFontObject then control.label:SetFontObject("GameFontNormal") end
    end


    -- Compact Sub-Header Bar (20px)
    local subText = d:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subText:SetPoint("TOPLEFT", d, "TOPLEFT", 7, -59)
    subText:SetWidth(255)
    subText:SetJustifyH("LEFT")
    d.subText = subText

    local prevDungBtn = CreateMiniPillButton(d, 18, 16, "<")
    prevDungBtn:SetPoint("TOPLEFT", d, "TOPLEFT", 5, -58)
    prevDungBtn:SetScript("OnClick", function()
        if self.dungeonPickerMenu then self.dungeonPickerMenu:Hide() end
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
            self.expandedRowKey = nil
            self:PopulateDrawer()
        end
    end)
    d.prevDungBtn = prevDungBtn

    -- Clickable Picker Pill (replaces static label so clicking opens full Dungeon / Chapter list!)
    local dungPickerBtn = CreateMiniPillButton(d, 174, 16, "")
    dungPickerBtn:SetPoint("LEFT", prevDungBtn, "RIGHT", 3, 0)
    dungPickerBtn.label:SetWidth(166)
    dungPickerBtn.label:SetWordWrap(false)
    dungPickerBtn.tooltipText = "Click to pick from full list"
    dungPickerBtn:SetScript("OnClick", function(selfBtn)
        addon:ShowDungeonPickerMenu(selfBtn)
    end)
    d.dungPickerBtn = dungPickerBtn
    d.dungTitle = dungPickerBtn.label

    local nextDungBtn = CreateMiniPillButton(d, 18, 16, ">")
    nextDungBtn:SetPoint("LEFT", dungPickerBtn, "RIGHT", 3, 0)
    nextDungBtn:SetScript("OnClick", function()
        if self.dungeonPickerMenu then self.dungeonPickerMenu:Hide() end
        if self.activeDrawerTab == "bridge" then
            self.selectedBridgeHop = (self.selectedBridgeHop or 1) + 1
            self:PopulateDrawer()
            return
        end
        local list = addon.DungeonPrep and addon.DungeonPrep:GetDungeons() or {}
        if #list > 0 then
            self.selectedDungeonIdx = (self.selectedDungeonIdx or 1) % #list + 1
            self.expandedRowKey = nil
            self:PopulateDrawer()
        end
    end)
    d.nextDungBtn = nextDungBtn

    local subActionBtn = CreateMiniPillButton(d, 74, 16, "Re-Scan")
    subActionBtn:SetPoint("TOPRIGHT", d, "TOPRIGHT", -5, -58)
    d.subActionBtn = subActionBtn

    -- Thin divider line
    local div = d:CreateTexture(nil, "ARTWORK")
    div:SetColorTexture(0.20, 0.45, 0.65, 0.45)
    div:SetHeight(1)
    div:SetPoint("TOPLEFT", d, "TOPLEFT", 5, -78)
    div:SetPoint("TOPRIGHT", d, "TOPRIGHT", -5, -78)

    -- ScrollFrame + Child Container
    local scroll = _G.CreateFrame("ScrollFrame", "RXPBestQuestDrawerScroll", d, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", d, "TOPLEFT", 5, -81)
    scroll:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -25, 5)
    d.scroll = scroll

    local content = _G.CreateFrame("Frame", nil, scroll)
    content:SetSize(DRAWER_WIDTH - 32, 100)
    scroll:SetScrollChild(content)
    d.content = content
    d.rows = {}
    d.headers = {}

    local emptyText = content:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    emptyText:SetPoint("TOPLEFT", content, "TOPLEFT", 4, -8)
    emptyText:SetWidth(DRAWER_WIDTH - 40)
    emptyText:SetJustifyH("LEFT")
    d.emptyText = emptyText

    d:Hide()
    self.activeDrawerTab = "guide"
    self.showSkippedInDrawer = false
    self.expandedRowKey = nil
    self.drawerFrame = d
    return d
end

function addon:AnchorDrawer()
    local d = self.drawerFrame
    if not d then return end
    local anchor = ResolveRxpAnchorFrame()

    d:ClearAllPoints()
    if anchor and anchor:IsShown() then
        local h = anchor.GetHeight and anchor:GetHeight() or 320
        d:SetHeight(math_max(DRAWER_MIN_HEIGHT, math_min(DRAWER_MAX_HEIGHT, math_max(h, 310))))
        if ShouldDockLeftOf(anchor, DRAWER_WIDTH + 6) then
            d:SetPoint("TOPRIGHT", anchor, "TOPLEFT", -2, 0)
        else
            d:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 2, 0)
        end
    else
        d:SetHeight(320)
        d:SetPoint("CENTER", _G.UIParent, "CENTER", 0, 0)
    end
end

local function AcquireSectionHeader(drawer, index)
    local hdr = drawer.headers[index]
    if hdr then
        hdr:Show()
        return hdr
    end

    local template = _G.BackdropTemplateMixin and "BackdropTemplate" or nil
    hdr = _G.CreateFrame("Button", nil, drawer.content, template)
    hdr:SetSize(DRAWER_WIDTH - 32, HEADER_ROW_HEIGHT - 2)
    ApplyDarkBackdrop(hdr, 0.06, 0.11, 0.16, 0.78, 0.16, 0.34, 0.50, 0.40)

    local title = hdr:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    title:SetPoint("LEFT", hdr, "LEFT", 6, 0)
    title:SetWidth(DRAWER_WIDTH - 44)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    hdr.title = title

    drawer.headers[index] = hdr
    return hdr
end

local CARD_STYLES = {
    class    = { 0.06, 0.13, 0.16, 0.92,  0.22, 0.74, 0.68, 0.85 },
    decision = { 0.11, 0.10, 0.08, 0.92,  0.86, 0.58, 0.18, 0.88 },
    woven    = { 0.07, 0.12, 0.15, 0.90,  0.20, 0.56, 0.46, 0.75 },
    ready    = { 0.07, 0.11, 0.16, 0.88,  0.20, 0.48, 0.70, 0.68 },
    muted    = { 0.06, 0.09, 0.13, 0.76,  0.14, 0.24, 0.34, 0.45 },
    expanded = { 0.07, 0.13, 0.19, 0.97,  0.34, 0.78, 1.00, 0.95 },
}

local function ApplyCardStyle(row, styleKey, isExpanded)
    local s = isExpanded and CARD_STYLES.expanded or (CARD_STYLES[styleKey] or CARD_STYLES.ready)
    row.UpdateVisualState = function(r)
        ApplyDarkBackdrop(r, s[1], s[2], s[3], s[4], s[5], s[6], s[7], s[8])
    end
    row:UpdateVisualState()
end

local function AcquireDrawerRow(drawer, index)
    local row = drawer.rows[index]
    if row then
        row:Show()
        return row
    end

    local rowW = DRAWER_WIDTH - 32
    local template = _G.BackdropTemplateMixin and "BackdropTemplate" or nil
    row = _G.CreateFrame("Button", nil, drawer.content, template)
    row:SetSize(rowW, ROW_COLLAPSED_HEIGHT - 2)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    ApplyDarkBackdrop(row, 0.08, 0.11, 0.16, 0.85, 0.16, 0.30, 0.44, 0.55)
    row:EnableMouse(true)

    local title = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    title:SetPoint("TOPLEFT", row, "TOPLEFT", 6, -4)
    title:SetWidth(rowW - 96)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    row.title = title

    local sub = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    sub:SetPoint("TOPLEFT", row, "TOPLEFT", 6, -21)
    sub:SetWidth(rowW - 12)
    sub:SetJustifyH("LEFT")
    sub:SetWordWrap(false)
    row.sub = sub

    row.btn1 = CreateMiniPillButton(row, 44, 15, "")
    row.btn1:SetPoint("TOPRIGHT", row, "TOPRIGHT", -3, -3)

    row.btn2 = CreateMiniPillButton(row, 42, 15, "")
    row.btn2:SetPoint("RIGHT", row.btn1, "LEFT", -2, 0)
    row.dismissBtn = CreateDismissButton(row)
    row.dismissBtn:SetPoint("TOPRIGHT", row, "TOPRIGHT", -2, -1)

    -- Inline Expandable Detail Section (hidden when collapsed)
    local detailDiv = row:CreateTexture(nil, "ARTWORK")
    detailDiv:SetColorTexture(0.24, 0.54, 0.78, 0.35)
    detailDiv:SetHeight(1)
    detailDiv:SetPoint("TOPLEFT", row, "TOPLEFT", 5, -37)
    detailDiv:SetPoint("TOPRIGHT", row, "TOPRIGHT", -5, -37)
    row.detailDiv = detailDiv

    local detailText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    detailText:SetPoint("TOPLEFT", row, "TOPLEFT", 7, -42)
    detailText:SetWidth(rowW - 14)
    detailText:SetJustifyH("LEFT")
    detailText:SetWordWrap(true)
    row.detailText = detailText

    row.detailBtn1 = CreateMiniPillButton(row, 134, 16, "")
    row.detailBtn1:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 6, 4)

    row.detailBtn2 = CreateMiniPillButton(row, 114, 16, "")
    row.detailBtn2:SetPoint("LEFT", row.detailBtn1, "RIGHT", 4, 0)

    row.itemPills = {}

    row:SetScript("OnLeave", function(selfRow)
        if selfRow.UpdateVisualState then
            selfRow:UpdateVisualState()
        end
        if _G.GameTooltip and not _G.GameTooltip:IsForbidden() then
            _G.GameTooltip:Hide()
        end
    end)

    drawer.rows[index] = row
    return row
end

local function AcquireInlineItemPill(row, idx)
    local pill = row.itemPills[idx]
    if pill then
        pill:Show()
        return pill
    end

    local rowW = DRAWER_WIDTH - 32
    local template = _G.BackdropTemplateMixin and "BackdropTemplate" or nil
    pill = _G.CreateFrame("Button", nil, row, template)
    pill:SetSize(rowW - 14, 21)
    pill:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    ApplyDarkBackdrop(pill, 0.04, 0.08, 0.12, 0.96, 0.22, 0.56, 0.36, 0.80)

    local icon = pill:CreateTexture(nil, "ARTWORK")
    if icon.SetSize then icon:SetSize(17, 17) end
    icon:SetPoint("LEFT", pill, "LEFT", 3, 0)
    if icon.SetTexCoord then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    pill.icon = icon

    local label = pill:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("LEFT", pill, "LEFT", 24, 0)
    label:SetWidth(rowW - 42)
    label:SetJustifyH("LEFT")
    label:SetWordWrap(false)
    pill.label = label

    pill:SetScript("OnEnter", function(selfBtn)
        selfBtn.lastShiftState = nil
        if selfBtn.SetBackdropColor then
            selfBtn:SetBackdropColor(0.10, 0.18, 0.26, 1.0)
        end
        ShowPhysicalItemTooltip(selfBtn, selfBtn.itemRecord)
    end)
    pill:SetScript("OnLeave", function(selfBtn)
        selfBtn.lastShiftState = nil
        if selfBtn.UpdateVisualState then selfBtn:UpdateVisualState() end
        HideComparisonTooltips()
        if _G.GameTooltip and not _G.GameTooltip:IsForbidden() then
            _G.GameTooltip:Hide()
        end
    end)
    AttachShiftCompareWatcher(pill)

    row.itemPills[idx] = pill
    return pill
end

local function ConfigureRowExpansion(row, rowKey, questId, detailOpts, styleKey, onHoverFn)
    LayoutRowActions(row)
    local isExpanded = (rowKey ~= nil and addon.expandedRowKey == rowKey)
    ApplyCardStyle(row, styleKey, isExpanded)

    if row.detailDiv and row.detailDiv.Hide then row.detailDiv:Hide() end
    row.detailText:Hide()
    row.detailBtn1:Hide()
    row.detailBtn2:Hide()
    for _, p in ipairs(row.itemPills or {}) do p:Hide() end

    local dungeonHint = detailOpts and detailOpts.dungeonName or nil

    row:SetScript("OnEnter", function(selfRow)
        if selfRow.SetBackdropColor then
            selfRow:SetBackdropColor(0.11, 0.18, 0.26, 0.98)
        end
        if onHoverFn then onHoverFn(selfRow) end
    end)

    if not questId then
        row:SetScript("OnClick", nil)
        row:SetHeight(ROW_COLLAPSED_HEIGHT - 2)
        return ROW_COLLAPSED_HEIGHT
    end

    row:SetScript("OnClick", function(_, mouseButton)
        if mouseButton == "RightButton" then
            addon.Adapter:OpenExternalQuestView(questId, dungeonHint)
            return
        end
        if addon.expandedRowKey == rowKey then
            addon.expandedRowKey = nil
        else
            addon.expandedRowKey = rowKey
        end
        addon:PopulateDrawer()
    end)

    if not isExpanded then
        row:SetHeight(ROW_COLLAPSED_HEIGHT - 2)
        return ROW_COLLAPSED_HEIGHT
    end

    -- Resolve physical reward items across this quest AND its downstream chain!
    local itemRecords = {}
    if addon.Adapter.BuildFullQuestChainTimeline then
        local tl = addon.Adapter:BuildFullQuestChainTimeline(questId, dungeonHint)
        if tl and type(tl.downstreamRewards) == "table" and #tl.downstreamRewards > 0 then
            itemRecords = tl.downstreamRewards
        end
    end
    if #itemRecords == 0 and addon.Adapter.GetRewardItemRecords then
        itemRecords = addon.Adapter:GetRewardItemRecords(questId, dungeonHint)
    end

    local bodyStr, ctx = BuildInlineDetailLines(questId, detailOpts)
    if bodyStr == "" then
        bodyStr = "|cff99aabbNo extra quest details recorded.|r"
    end
    row.detailText:SetText(bodyStr)
    row.detailText:Show()
    if row.detailDiv and row.detailDiv.Show then row.detailDiv:Show() end

    local measuredH = row.detailText.GetStringHeight and row.detailText:GetStringHeight() or nil
    if not measuredH or measuredH <= 0 then
        local plain = StripColorCodes(bodyStr)
        local lineCount = 1
        for line in plain:gmatch("[^\n]+") do
            lineCount = lineCount + math_max(1, math_ceil(#line / 41)) - 1
        end
        local _, nlCount = plain:gsub("\n", "\n")
        lineCount = lineCount + nlCount
        measuredH = lineCount * 12
    end

    -- Render interactive physical item icon pills (hover for real WoW tooltip, Shift-compare, Ctrl-click 3D try-on!)
    local maxPills = math_min(4, #itemRecords)
    local pillsHeight = 0
    local pillTopY = 45 + measuredH
    for i = 1, maxPills do
        local rec = itemRecords[i]
        local pill = AcquireInlineItemPill(row, i)
        pill.itemRecord = rec
        pill:SetPoint("TOPLEFT", row, "TOPLEFT", 7, -(pillTopY + ((i - 1) * 23)))
        if pill.icon and pill.icon.SetTexture then
            pill.icon:SetTexture(rec.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
        end

        local rgb = rec.rgb or { 0.2, 0.8, 0.3 }
        pill.UpdateVisualState = function(b)
            ApplyDarkBackdrop(b, 0.04, 0.08, 0.12, 0.96, rgb[1], rgb[2], rgb[3], 0.78)
        end
        pill:UpdateVisualState()

        local suffix = ""
        if rec.upgradePct and rec.upgradePct > 0 then
            suffix = fmt(" |cff33ff99+%d%%|r", rec.upgradePct)
        elseif rec.slotSummary then
            suffix = fmt(" |cff8899aa(%s)|r", rec.slotSummary)
        end
        if rec.fromQuestId and rec.fromQuestId ~= questId and rec.fromStepIndex then
            suffix = suffix .. fmt(" |cffffd166• Step %d|r", rec.fromStepIndex)
        end
        pill.label:SetText(fmt("%s[%s]|r%s", rec.colorCode or "|cffffffff", tostring(rec.name), suffix))
        pill:SetScript("OnClick", function()
            HandlePhysicalItemClick(rec, questId, (ctx and ctx.fdjDungeonName) or dungeonHint)
        end)
    end
    if maxPills > 0 then
        pillsHeight = (maxPills * 23) + 2
    end

    local extLabel = (ctx and ctx.externalLabel) or "Chain & Loot"
    local hasBtnRow = false

    if ctx and ctx.externalProvider then
        local btnTitle = (extLabel == "Dungeon Journal") and "|cff66ddffOpen Dungeon Journal|r" or "|cff66ddffInspect Chain & Loot|r"
        row.detailBtn1.label:SetText(btnTitle)
        row.detailBtn1:SetWidth(140)
        row.detailBtn1.tooltipText = "Open visual quest chain & physical item preview (" .. extLabel .. ")"
        row.detailBtn1:SetScript("OnClick", function()
            addon.Adapter:OpenExternalQuestView(questId, (ctx and ctx.fdjDungeonName) or dungeonHint)
        end)
        row.detailBtn1:Show()
        hasBtnRow = true
    end

    if detailOpts and detailOpts.secondaryBtnText and type(detailOpts.secondaryBtnFn) == "function" then
        local targetBtn = hasBtnRow and row.detailBtn2 or row.detailBtn1
        targetBtn.label:SetText(detailOpts.secondaryBtnText)
        targetBtn:SetWidth(112)
        targetBtn.tooltipText = detailOpts.secondaryBtnTooltip
        targetBtn:SetScript("OnClick", detailOpts.secondaryBtnFn)
        targetBtn:Show()
        hasBtnRow = true
    end

    local cardHeight = 46 + measuredH + pillsHeight + (hasBtnRow and 24 or 6)
    row:SetHeight(cardHeight)
    return cardHeight + 3
end

-- One classification drives both cards and notification counts.
function addon:GetGuideCardGroups(report, statusOnly)
    local groups = {attention={}, woven={}, optional={}, hidden={}}
    local raw, seen, listed, dismissed_groups = {}, {}, {}, {}
    local function add_dismissed_group(id)
        local root, group = self:GetDismissedQuestGroup(id)
        if not group then return false end
        listed[root] = true
        if not dismissed_groups[root] and not statusOnly then
            dismissed_groups[root] = true
            groups.hidden[#groups.hidden+1]={targetQuestId=root,targetQuestName=group.name,chainQuestIds=group.questIds,
                decision="IGNORED",inject=false,reason="Dismissed for this character. Restore resumes suggestions; no quest was abandoned."}
        end
        return true
    end
    for _, c in ipairs(report and report.issues or {}) do
        raw[#raw+1] = c
        seen[c.targetQuestId] = true
    end
    for _, c in ipairs(report and report.candidates or {}) do
        if not (c.decision == "UNRESOLVED" and seen[c.targetQuestId]) then raw[#raw+1] = c end
    end
    for _, c in ipairs(raw) do
        listed[c.targetQuestId] = true
        if not c.liveCompleted and not add_dismissed_group(c.targetQuestId) then
        local ignored = self:GetQuestOverride(c.targetQuestId) == "ignore" or self:IsAlertDismissed(c.targetQuestId)
        local bucket
        if ignored or c.decision == "IGNORED" then bucket = groups.hidden
        elseif c.isClassChainQueue and not c.inject then bucket = groups.optional
        elseif c.inject or c.previewSuppressed then bucket = groups.woven
        elseif c.sharedCovered then bucket = groups.hidden
        elseif c.decision == "PENDING_PROMPT" then bucket = groups.attention
        elseif c.isLookahead or ((c.isCompletedTurnin or c.decision == "RECOMMENDED_SKIP") and not c.blocksGuide) then bucket = groups.optional
        elseif c.decision == "UNRESOLVED" or c.blocksGuide then bucket = groups.attention
        else bucket = groups.hidden end
        bucket[#bucket+1] = c
        end
    end
    local char = self.charDb and self.charDb.char or {}
    for _, choices in ipairs(statusOnly and {} or {char.ignoredQuests or {}, char.dismissedAlerts or {}}) do
        for id, ignored in pairs(choices) do
            if ignored and not listed[id] then
                listed[id] = true
                if not add_dismissed_group(id) then
                local quest = self.Adapter:GetQuestData(id)
                groups.hidden[#groups.hidden+1] = {targetQuestId=id, targetQuestName=quest and quest.name or ("Quest #" .. id),
                    decision="IGNORED", inject=false, chainQuestIds={},
                    reason="Dismissed for this character. Restore resumes suggestions; no quest was abandoned."}
                end
            end
        end
    end
    if not statusOnly then
        for key, name in pairs(char.dismissedBridges or {}) do
            if type(name)=="string" then groups.hidden[#groups.hidden+1]={dismissalKind="bridge",guideKey=key,targetQuestName=name,decision="IGNORED"} end
        end
        for guide_key, steps in pairs(char.dismissedGuideSteps or {}) do
            for step_key, name in pairs(steps) do
                groups.hidden[#groups.hidden+1]={dismissalKind="step",guideKey=guide_key,stepKey=step_key,targetQuestName=name,decision="IGNORED"}
            end
        end
    end
    return groups
end

function addon:PopulateDrawer()
    local d = self.drawerFrame
    if not (d and d:IsShown()) then return end

    self:AnchorDrawer()

    local tabMode = self.activeDrawerTab or "guide"
    local rowW = DRAWER_WIDTH - 32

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
    d.stockBtn.label:SetText(self.previewStockMode and "Show added steps" or "Hide added steps")

    for _, r in ipairs(d.rows) do r:Hide() end
    for _, h in ipairs(d.headers) do h:Hide() end
    d.emptyText:Hide()

    local rowCursor = 0
    local hdrCursor = 0
    local yOffset = 0

    local function AddSectionHeader(labelText, toggleFn)
        hdrCursor = hdrCursor + 1
        local hdr = AcquireSectionHeader(d, hdrCursor)
        hdr:SetPoint("TOPLEFT", d.content, "TOPLEFT", 0, -yOffset)
        hdr.title:SetText(labelText)
        if toggleFn then
            hdr:EnableMouse(true)
            hdr:SetScript("OnClick", toggleFn)
            ApplyDarkBackdrop(hdr, 0.08, 0.14, 0.20, 0.90, 0.22, 0.46, 0.66, 0.60)
        else
            hdr:SetScript("OnClick", nil)
            ApplyDarkBackdrop(hdr, 0.05, 0.10, 0.15, 0.72, 0.15, 0.32, 0.48, 0.38)
        end
        yOffset = yOffset + HEADER_ROW_HEIGHT
    end

    local function NextRowAtCurrentY()
        rowCursor = rowCursor + 1
        local row = AcquireDrawerRow(d, rowCursor)
        ResetDrawerRow(row)
        row:SetPoint("TOPLEFT", d.content, "TOPLEFT", 0, -yOffset)
        return row
    end

    if tabMode == "guide" then
        d.prevDungBtn:Hide()
        d.dungPickerBtn:Hide()
        d.nextDungBtn:Hide()
        d.subText:Show()
        d.subActionBtn:Show()

        local report = self.lastReport
        local groups = self:GetGuideCardGroups(report)
        local excMgr = addon.ExcursionManager
        local activeExc = excMgr and excMgr:GetActiveExcursion()
        local excRoots = (excMgr and activeExc) and excMgr:GetExcursionRootIds(activeExc) or {}
        local allClassChains = (excMgr and excMgr:GetVisibleClassChains()) or {}

        -- Filter available Class Chains not already inside `activeExc`
        local pendingClassChains = {}
        for _, cc in ipairs(allClassChains) do
            if not (excMgr and excMgr:IsChainInActiveExcursion(cc.questId)) then
                tinsert(pendingClassChains, cc)
            end
        end

        -- Bucket guide candidates into intuitive decision sections
        local decisionList, wovenList, skippedList, optionalList = groups.attention, groups.woven, groups.hidden, groups.optional
        d.subText:SetText(not report and "Waiting for an active RestedXP guide" or self.previewStockMode and "Added steps hidden; RestedXP visible" or fmt(
            "Log %d/%d | +%d woven | %d to review", report and report.questLogCount or 0,
            report and report.questLogMax or 20, report and report.injectedCount or 0, #decisionList))
        d.subActionBtn.label:SetText("Refresh")
        d.subActionBtn.tooltipText = "Quest, step and inventory events update cached status. Full routes update on login, guide changes, zoning or flight. Last check: " .. tostring(self.lastScanReason or "Guide loaded") .. ". Click for a full refresh now."
        d.subActionBtn:SetScript("OnClick", function() addon:RequestAutomaticScan("Manual refresh", true) end)

        if #excRoots == 0 and #pendingClassChains == 0 and #decisionList == 0 and #wovenList == 0 and #skippedList == 0 and #optionalList == 0 and not addon.Reliability.notice then
            d.emptyText:SetText("All quests and prerequisites in this guide are already satisfied or in your Quest Log.")
            d.emptyText:Show()
            d.content:SetHeight(60)
            return
        end

        -- SECTION 1: Class Quests & Active Excursions (supports multiple simultaneous Class Chains!)
        local totalClassItems = #excRoots + #pendingClassChains
        if totalClassItems > 0 then
            local _, _, classLabel = addon.Adapter:GetPlayerClassInfo()
            AddSectionHeader(fmt("%s |cff66ffcc%s & EXCURSIONS (%d)|r", ICON_QUEST, (classLabel or "CLASS"):upper(), totalClassItems))

            -- 1A. Render each active/stacked Excursion chain
            for idx, rid in ipairs(excRoots) do
                local row = NextRowAtCurrentY()
                local rq = addon.Adapter:GetQuestData(rid)
                local qTitle = (rq and rq.name) or ("Quest #" .. tostring(rid))
                local chainIds = excMgr:TraceDoableForwardChain(rid, activeExc and activeExc.returnLoc)
                local prefix = (#excRoots > 1) and fmt("|cff33ffccActive (%d/%d):|r", idx, #excRoots) or "|cff33ffccExcursion:|r"
                row.title:SetText(fmt("%s |cffffe088%s|r", prefix, qTitle))
                row.sub:SetText(fmt("%d stage(s) left • Auto-returns to paused guide step", math_max(1, #chainIds)))

                if #excRoots > 1 then
                    row.btn1.label:SetText("|cffff8888End All|r")
                    row.btn1:SetWidth(48)
                    row.btn1.tooltipText = "Cancel all stacked excursions and return to your paused guide step"
                    row.btn1:SetScript("OnClick", function() excMgr:CancelExcursion() end)
                    row.btn1:Show()

                    row.title:SetWidth(rowW - 96)
                else
                    row.btn1.label:SetText("|cffff8888Return|r")
                    row.btn1:SetWidth(46)
                    row.btn1.tooltipText = "End excursion and snap right back to your paused guide step"
                    row.btn1:SetScript("OnClick", function() excMgr:CancelExcursion() end)
                    row.btn1:Show()
                    row.title:SetWidth(rowW - 56)
                end

                BindDismissButton(row, {questId=rid,name=qTitle,chainQuestIds=chainIds,
                    warning="This ends this chain's excursion and stops suggesting it. Other stacked chains stay active. You may miss its abilities, rewards or follow-ups."})

                local adv = ConfigureRowExpansion(row, "exc:" .. tostring(rid), rid, {
                    chainQuestIds = (#chainIds > 0) and chainIds or { rid },
                    whyText = "Active Excursion: GuideWeaver will guide you back to your exact paused step afterward.",
                }, "class")
                yOffset = yOffset + adv
            end

            -- 1B. Render ALL available / in-progress Class Quest chains (e.g. Cure Poison + Aquatic Form together!)
            for _, cc in ipairs(pendingClassChains) do
                local row = NextRowAtCurrentY()
                local qid = cc.questId
                local finId = cc.finalQuestId or qid
                local isQueued = addon.IsClassQuestQueued and addon:IsClassQuestQueued(finId) or false
                local ctx = addon.Adapter.GetQuestContextInfo and addon.Adapter:GetQuestContextInfo(qid, nil, nil) or nil
                local locStr = cc.isOnQuest and "|cff33ff99In Log|r"
                    or (isQueued and "|cffcc88ffWeaving|r"
                    or (cc.inGuideStep and fmt("Guide #%d", cc.inGuideStep)
                    or (ctx and ctx.shortLocation or "Available")))

                row.title:SetText(fmt("|cff66ffccLv%d:|r |cffffe088%s|r", cc.requiredLevel or 1, tostring(cc.name)))
                row.sub:SetText(fmt("%s • %d-part • |cff66ee99%s|r", locStr, #(cc.chainQuestIds or { qid }), FormatCompactXP(cc.totalXP)))

                local goLabel = (#excRoots > 0) and "|cff33ffcc+Stack|r" or "|cff33ffccGo Now|r"
                row.btn1.label:SetText(goLabel)
                row.btn1:SetWidth(48)
                row.btn1.tooltipText = (#excRoots > 0)
                    and "Chain this Class Quest right onto your active Excursion before returning to your guide!"
                    or "Do this Class Chain right now, then auto-return to your exact guide spot!"
                row.btn1:SetScript("OnClick", function()
                    excMgr:StartExcursion(qid)
                end)
                row.btn1:Show()

                row.btn2.label:SetText(isQueued and "|cffcc88ffQueued|r" or "Weave")
                row.btn2:SetWidth(44)
                row.btn2.tooltipText = isQueued
                    and "Queued to auto-weave when your route passes nearby (click to unqueue)"
                    or "Weave this Class Chain into your route automatically when passing nearby"
                row.btn2:SetScript("OnClick", function()
                    excMgr:ToggleClassChainRouteWeave(cc)
                end)
                row.btn2:Show()
                row.title:SetWidth(rowW - 102)
                BindDismissButton(row, {questId=qid,name=cc.name,chainQuestIds=cc.chainQuestIds,
                    warning="This removes the class-chain suggestion and its queued weave. The chain may grant class abilities or unlock later quests. If you already have its ability, you can choose to dismiss it."})

                local adv = ConfigureRowExpansion(row, "cc:" .. tostring(qid), qid, {
                    chainQuestIds = cc.chainQuestIds,
                    totalXP = cc.totalXP,
                    whyText = cc.isCrossContinent
                        and "Starts on another continent (or Moonglade). Use Go Now / +Stack to detour & auto-return, or Weave for later."
                        or "Click Go Now to knock it out now & return automatically, or Weave to pick it up along your route.",
                }, "class")
                yOffset = yOffset + adv
            end
        end

        local function RenderCandidateRow(cand, styleKey)
            local row = NextRowAtCurrentY()
            if cand.dismissalKind then
                row.title:SetText(cand.targetQuestName)
                row.sub:SetText("Dismissed for this character")
                row.btn1.label:SetText("Restore") row.btn1:SetWidth(52)
                row.btn1:SetScript("OnClick", function()
                    local char=addon.charDb.char
                    if cand.dismissalKind=="bridge" then char.dismissedBridges[cand.guideKey]=nil
                    else char.dismissedGuideSteps[cand.guideKey][cand.stepKey]=nil end
                    addon:RequestGuideReload() addon:RefreshUI()
                end)
                row.btn1:Show()
                yOffset=yOffset+ConfigureRowExpansion(row,nil,nil,nil,"muted")
                return
            end
            local dot = cand.previewSuppressed and "|cff66ccff||r" or (STATUS_SHORT[cand.decision] or "-")
            local badge = cand.isClassQuest and "|cff66ddff[Class]|r "
                or (cand.isDungeon and "|cffcc88ff[Dung]|r "
                or (cand.isLookahead and "|cff88ccff[Next]|r "
                or (cand.isBreadcrumb and "|cffaaddee[Lead]|r " or "")))

            row.title:SetText(fmt("%s %s|cffffe088%s|r", dot, badge, tostring(cand.targetQuestName)))
            row.sub:SetText(BuildPlainCandidateSubtitle(cand))

            local ignored = addon:GetQuestOverride(cand.targetQuestId) == "ignore" or addon:IsAlertDismissed(cand.targetQuestId) or cand.decision == "IGNORED"
            row.btn1.label:SetText("Review")
            row.btn1:SetWidth(52)
            row.btn1.tooltipText = "Expand why this quest appears, what is missing and the available actions"
            row.btn1:SetScript("OnClick", function()
                local key = "cand:" .. tostring(cand.targetQuestId)
                addon.expandedRowKey = addon.expandedRowKey ~= key and key or nil
                addon:PopulateDrawer()
            end)
            row.btn1:Show()
            row.btn2.label:SetText("Restore")
            row.btn2:SetWidth(52)
            row.btn2.tooltipText = ignored and "Restore automatic handling and show this quest again" or
                "Dismiss for this character and remove its added steps. Restore under Dismissed / Not added. Quests stay in your log."
            row.btn2:SetScript("OnClick", function()
                if ignored then
                    local _, group=addon:GetDismissedQuestGroup(cand.targetQuestId)
                    if not group then
                        for _, id in ipairs(cand.chainQuestIds or {}) do
                            if addon:GetQuestOverride(id) == "ignore" then addon:SetQuestOverride(id, nil) end
                        end
                    end
                    addon:SetQuestOverride(cand.targetQuestId, nil)
                end
            end)
            if ignored then row.btn2:Show()
            else BindDismissButton(row, {questId=cand.targetQuestId,name=cand.targetQuestName,
                payoff=cand.payoff and cand.payoff.summaryText,
                warning=cand.blocksGuide and "This stops weaving the preparation for this guide quest. The quest or a later chain may remain unavailable until its prerequisites are met." or nil}) end
            row.title:SetWidth(rowW - 118)

            local rewardLabels = {}
            if cand.payoff and cand.payoff.notableRewards then
                for _, r in ipairs(cand.payoff.notableRewards) do
                    rewardLabels[#rewardLabels + 1] = r.tag
                end
            end
            local firstQ = (cand.chainQuestIds and cand.chainQuestIds[1]) or cand.targetQuestId
            local adv = ConfigureRowExpansion(row, "cand:" .. tostring(cand.targetQuestId), cand.targetQuestId, {
                chainQuestIds = cand.chainQuestIds,
                highlightTargetId = cand.targetQuestId,
                followUpNames = cand.payoff and cand.payoff.followUpNames or nil,
                totalXP = cand.totalXP,
                fullChainXP = cand.fullChainXP,
                rewardLabels = (#rewardLabels > 0) and rewardLabels or nil,
                whyText = addon.Reliability:Describe(cand),
                secondaryBtnText = (not ignored and cand.decision == "PENDING_PROMPT") and "Approve catch-up" or
                    (not ignored and not cand.inject and not cand.previewSuppressed and cand.decision ~= "UNRESOLVED" and excMgr) and "Take detour now" or nil,
                secondaryBtnTooltip = "Approve adds validated steps to your route. A detour pauses the guide and returns afterward.",
                secondaryBtnFn = function()
                    if cand.decision == "PENDING_PROMPT" then addon:ApprovePromptCandidate(report.guideKey, cand.targetQuestId)
                    elseif excMgr then excMgr:StartExcursion(firstQ) end
                end,
            }, styleKey, function(selfRow) ShowCandidateTooltip(selfRow, cand) end)
            yOffset = yOffset + adv
        end

        if addon.Reliability.notice then
            AddSectionHeader("|cffffbb44SAVED RETURN / DETOUR|r")
            local row = NextRowAtCurrentY()
            row.title:SetText("Saved progress needs your review")
            row.title:SetWidth(rowW - 110)
            row.sub:SetText(addon.Reliability.notice)
            row.btn1.label:SetText(addon.Reliability.confirmApproximate and "Confirm" or "Resume")
            row.btn1:SetWidth(50)
            row.btn1:SetScript("OnClick", function() addon:ResumeRecovery(addon.Reliability.confirmApproximate) end)
            if addon.Reliability.pendingRestore or activeExc or (addon.ChapterBridge and addon.ChapterBridge:GetActiveBridge()) then row.btn1:Show() end
            BindDismissButton(row, {name="the saved return point",onConfirm=function() addon:DiscardRecovery() end,
                warning="This discards the saved detour/return point and keeps your current guide position. Automatic return will no longer be available.",
                restoreHint="The discarded return point cannot be restored."})
            ConfigureRowExpansion(row, nil, nil, nil, "decision")
            row.sub:SetWordWrap(true)
            local height = row.sub.GetStringHeight and row.sub:GetStringHeight() or math_ceil(#StripColorCodes(addon.Reliability.notice)/48)*12
            row:SetHeight(26 + math_max(12,height) + 6)
            yOffset = yOffset + 26 + math_max(12,height) + 9
        end
        table.sort(decisionList, function(a,b)
            if (a.decision == "UNRESOLVED") ~= (b.decision == "UNRESOLVED") then return a.decision == "UNRESOLVED" end
            if (a.blocksGuide and true or false) ~= (b.blocksGuide and true or false) then return a.blocksGuide and true or false end
            return (a.deadlineStep or 99999) < (b.deadlineStep or 99999)
        end)
        -- SECTION 2: Needs Your Call
        if #decisionList > 0 then
            AddSectionHeader(fmt("%s |cffffbb44NEEDS YOUR CALL (%d)|r", ICON_ALERT, #decisionList))
            for _, c in ipairs(decisionList) do
                RenderCandidateRow(c, "decision")
            end
        end

        if #optionalList > 0 then
            AddSectionHeader(fmt("%s OPTIONAL DETOURS (%d)", self.showOptionalInDrawer and "v" or ">", #optionalList), function()
                self.showOptionalInDrawer = not self.showOptionalInDrawer
                self:PopulateDrawer()
            end)
            if self.showOptionalInDrawer then
                for _, c in ipairs(optionalList) do RenderCandidateRow(c, "muted") end
            end
        end

        -- SECTION 3: Woven Into Route (`INJECT` / `FORCED`)
        if #wovenList > 0 then
            AddSectionHeader(fmt("%s |cff44ee99WOVEN INTO ROUTE (%d)|r", ICON_READY, #wovenList))
            for _, c in ipairs(wovenList) do
                RenderCandidateRow(c, "woven")
            end
        end

        -- SECTION 4: Collapsible Other / Skipped (keeps noise tucked away until clicked!)
        if #skippedList > 0 then
            local arrow = self.showSkippedInDrawer and "v" or ">"
            local hint = self.showSkippedInDrawer and "Click to collapse" or "Click to inspect"
            AddSectionHeader(fmt("|cff99aabb%s DISMISSED / NOT ADDED (%d)|r |cff667788- %s|r", arrow, #skippedList, hint), function()
                self.showSkippedInDrawer = not self.showSkippedInDrawer
                self:PopulateDrawer()
            end)
            if self.showSkippedInDrawer then
                for _, c in ipairs(skippedList) do
                    RenderCandidateRow(c, "muted")
                end
            end
        end

        d.content:SetHeight(math_max(60, yOffset + 4))
    elseif tabMode == "bridge" then
        -- [Bridge] Outleveled Chapter Wrap-Up & Bridge Tab
        d.subText:Hide()
        d.prevDungBtn:Show()
        d.dungPickerBtn:Show()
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
        local guide_key=addon.Reliability:GuideKey(curGuide)
        local char=addon.charDb and addon.charDb.char
        if not activeBr and char and char.dismissedBridges and type(char.dismissedBridges[guide_key])=="string" then
            d.dungTitle:SetText("Chapter bridge dismissed")
            d.subActionBtn.label:SetText("Restore")
            d.subActionBtn:SetScript("OnClick", function() char.dismissedBridges[guide_key]=nil addon:RequestGuideReload() addon:PopulateDrawer() end)
            d.emptyText:SetText("This suggestion is dismissed for your character. Restore it to review preparation for the next chapter.")
            d.emptyText:Show() d.content:SetHeight(80)
            return
        end
        local stepCoords = addon.RoutePlanner:BuildStepCoordinateMap(curGuide)
        local startStep = 1
        if rxp.GetGuideProgress then
            local ok, index = pcall(rxp.GetGuideProgress, curGuide)
            if ok then startStep = index or 1 end
        end
        local eval = addon.ChapterBridge:EvaluateBridge(curGuide, startStep, stepCoords, self.selectedBridgeHop)
        if not (eval and eval.hasNextGuide and eval.targetInfo) then
            d.dungTitle:SetText("No next chapter")
            d.subActionBtn:Hide()
            d.emptyText:SetText("This guide has no next chapter configured.")
            d.emptyText:Show()
            d.content:SetHeight(60)
            return
        end
        addon.ChapterBridge.lastIssues = eval.blockedIssues
        self.selectedBridgeHop = eval.hopIndex
        addon.ChapterBridge.selectedHopIndex = eval.hopIndex
        d.dungTitle:SetText(tostring(eval.targetInfo.displayName))
        local extras = activeBr and activeBr.includeExtras or (not activeBr and addon.bridgeIncludeExtras)
        local required = eval.requiredQuests or {}
        local optional = eval.optionalQuests or {}
        local departure = eval.departureTurnins or {}
        local blocked = eval.blockedIssues or {}
        if activeBr then
            d.subActionBtn.label:SetText("Cancel")
            d.subActionBtn.tooltipText = "Cancel preparation and return to the original guide step"
            d.subActionBtn:SetScript("OnClick", function() addon.ChapterBridge:CancelBridge() end)
        elseif not eval.canStart then
            d.subActionBtn.label:SetText("Review")
            d.subActionBtn.tooltipText = "A required quest could not be verified; review the issues before changing chapters"
            d.subActionBtn:SetScript("OnClick", function() addon:ShowDiagnosticReport() end)
        else
            local count = #required + #departure + (extras and (#optional + #eval.missedFPs) or 0)
            d.subActionBtn.label:SetText(count == 0 and "Load" or "Start")
            d.subActionBtn.tooltipText = "Follow the preparation steps, then load the selected chapter. Other quests stay in your log."
            d.subActionBtn:SetScript("OnClick", function() addon.ChapterBridge:StartBridge(eval.hopIndex) end)
        end
        local summary = NextRowAtCurrentY()
        summary.title:SetText(activeBr and "Follow the Bridge steps in RestedXP" or "Prepare, then change chapter")
        summary.sub:SetText(#blocked > 0 and "Resolve the requirements below before starting."
            or (#required + #departure == 0 and "No catch-up needed. Other quests stay in your log."
            or string.format("%d required + %d nearby turn-in(s), then change chapter.", #required, #departure)))
        summary.title:SetWidth(rowW - 14)
        BindDismissButton(summary, {name="Chapter bridge to "..tostring(eval.targetInfo.displayName),
            warning="This dismisses the chapter-bridge suggestion and ends its active detour. Stay in your current guide; later chapters may still need their prerequisites.",onConfirm=function()
                addon.ChapterBridge:DismissOutlevelPrompt(guide_key,"Chapter bridge to "..tostring(eval.targetInfo.displayName))
                if activeBr then addon.ChapterBridge:CancelBridge() end
                addon:RefreshUI()
            end})
        yOffset = yOffset + ConfigureRowExpansion(summary, nil, nil, nil, "decision")
        if #blocked > 0 then
            AddSectionHeader("|cffffbb44RESOLVE BEFORE STARTING|r")
            for _, issue in ipairs(blocked) do
                local row = NextRowAtCurrentY()
                local qid = issue.blockingQuestId or issue.targetQuestId
                local q = qid and addon.Adapter:GetQuestData(qid)
                row.title:SetText(q and q.name or "Unverified prerequisite")
                row.title:SetWidth(rowW - 14)
                row.sub:SetText(issue.reason)
                if addon:IsSuggestionDismissed(qid) then
                    row.btn1.label:SetText("Restore") row.btn1:SetWidth(52)
                    row.btn1:SetScript("OnClick",function() addon:SetQuestOverride(qid,nil) end) row.btn1:Show()
                else BindDismissButton(row,{questId=qid,name=q and q.name or "this prerequisite",warning="This hides the preparation quest. Automatic chapter transition stays blocked while a required prerequisite is dismissed."}) end
                yOffset = yOffset + ConfigureRowExpansion(row, "bri:" .. tostring(qid), qid, {whyText=issue.reason}, "decision")
            end
        end
        if #required > 0 then
            AddSectionHeader("|cff66ee99REQUIRED FOR NEXT CHAPTER|r")
            for _, item in ipairs(addon.ChapterBridge:OrderBridgeQuests(required, addon.Adapter:GetPlayerRoutePosition())) do
                local row = NextRowAtCurrentY()
                row.title:SetText(item.name)
                row.title:SetWidth(rowW - 14)
                row.sub:SetText(item.reason)
                BindDismissButton(row,{questId=item.questId,name=item.name,warning="This hides this required preparation. The next chapter may remain unavailable; automatic Bridge transition will stop until you restore the requirement."})
                yOffset = yOffset + ConfigureRowExpansion(row, "brw:"..item.questId, item.questId, {whyText=item.reason}, "woven")
            end
        end
        if #departure > 0 then
            AddSectionHeader("|cff66ee99COMPLETED TURN-INS ON THE WAY|r")
            for _, item in ipairs(departure) do
                local row = NextRowAtCurrentY()
                row.title:SetText(item.name) row.title:SetWidth(rowW - 14)
                row.sub:SetText("Complete in your quest log. Turn in before leaving.")
                BindDismissButton(row,{questId=item.questId,name=item.name})
                yOffset = yOffset + ConfigureRowExpansion(row, "brt:"..item.questId, item.questId, {whyText=item.reason}, "ready")
            end
        end
        if #optional > 0 or #eval.missedFPs > 0 then
            AddSectionHeader(extras and "|cff88bbdd[-] OPTIONAL EXTRAS INCLUDED|r" or "|cff88bbdd[+] OPTIONAL TURN-INS / FLIGHT PATHS|r", not activeBr and function()
                addon.bridgeIncludeExtras = not addon.bridgeIncludeExtras
                addon:PopulateDrawer()
            end or nil)
            if extras then
                for _, item in ipairs(optional) do
                    local row = NextRowAtCurrentY()
                    row.title:SetText(item.name) row.title:SetWidth(rowW - 14)
                    row.sub:SetText("Optional: " .. item.reason)
                    BindDismissButton(row,{questId=item.questId,name=item.name})
                    yOffset = yOffset + ConfigureRowExpansion(row, "bro:"..item.questId, item.questId, {whyText=item.reason}, "ready")
                end
                for _, fp in ipairs(eval.missedFPs) do
                    local row = NextRowAtCurrentY()
                    row.title:SetText(fp.label) row.title:SetWidth(rowW - 14)
                    row.sub:SetText("Optional guide flight path; check whether you already know it.")
                    BindDismissButton(row,{name=fp.label,warning="GuideWeaver will stop adding this optional flight-path stop. You can still learn the flight path yourself.",onConfirm=function()
                        local char=addon.charDb.char
                        char.dismissedGuideSteps=char.dismissedGuideSteps or {}
                        char.dismissedGuideSteps[fp.guideKey]=char.dismissedGuideSteps[fp.guideKey] or {}
                        char.dismissedGuideSteps[fp.guideKey][fp.stepKey]=tostring(fp.label):sub(1,120)
                        addon:RequestGuideReload() addon:PopulateDrawer()
                    end})
                    yOffset = yOffset + ConfigureRowExpansion(row, nil, nil, nil, "ready")
                end
            end
        end
        if #eval.abandonList > 0 then
            AddSectionHeader("|cff8899aa[+] REVIEW OTHER QUESTS (OPTIONAL)|r", function()
                addon.reviewBridgeCleanup = not addon.reviewBridgeCleanup
                addon:PopulateDrawer()
            end)
            if addon.reviewBridgeCleanup then
                for _, item in ipairs(eval.abandonList) do
                    local row = NextRowAtCurrentY()
                    row.title:SetText(item.name) row.title:SetWidth(rowW-52)
                    row.sub:SetText("Not used by this chapter. Keep unless you choose otherwise.")
                    BindDismissButton(row,{questId=item.questId,name=item.name,warning="This hides this optional cleanup suggestion. The quest stays in your quest log."})
                    yOffset = yOffset + ConfigureRowExpansion(row,"bra:"..item.questId,item.questId,{whyText=item.reason},"muted")
                end
            end
        end
        d.content:SetHeight(math_max(60, yOffset + 4))
    else
        -- [Dungeons] Pre-Quest Ready Check & Forever Dungeon Journal Deep-Link Tab
        d.subText:Hide()
        d.prevDungBtn:Show()
        d.dungPickerBtn:Show()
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
        d.dungTitle:SetText(fmt("v %s |cffaaaaaa(%d-%d)|r", dInfo.name, dInfo.minLevel, dInfo.maxLevel))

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

        -- Group Dungeon entries cleanly so players immediately see what needs outdoor prep vs direct pickup!
        local needsList, activeOrReadyList, doneList, waitingList = {}, {}, {}, {}
        for _, e in ipairs(entries) do
            if e.status == "NEEDS_CHAIN" then
                tinsert(needsList, e)
            elseif e.status == "WAITING_ITEM" then
                tinsert(waitingList, e)
            elseif e.status == "DONE" then
                tinsert(doneList, e)
            else
                tinsert(activeOrReadyList, e)
            end
        end

        local function RenderDungeonRow(entry)
            local row = NextRowAtCurrentY()
            local lootHint = ""
            if entry.rewardLabels and #entry.rewardLabels > 0 then
                lootHint = fmt(" • %d loot", #entry.rewardLabels)
            end

            local styleKey = "ready"
            if entry.status == "NEEDS_CHAIN" then
                styleKey = entry.isQueued and "woven" or "decision"
                local dot = entry.isForced and "|cff00ccff*|r" or (entry.isQueued and "|cffcc88ff+|r" or "|cffffaa33!|r")
                row.title:SetText(fmt("%s |cffffe088%s|r |cff8899aa(Lv%d)|r", dot, entry.name, entry.questLevel or 1))
                local startWhere = entry.prereqStartZone and (" in " .. entry.prereqStartZone) or ""
                row.sub:SetText(fmt(
                    "Needs %d pre-req%s%s • |cff66ee99%s|r%s",
                    #entry.prereqIds,
                    #entry.prereqIds == 1 and "" or "s",
                    startWhere,
                    FormatCompactXP(entry.chainXP),
                    lootHint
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
                    or "Force weave pre-chain into current guide now"
                row.btn2:SetScript("OnClick", function()
                    addon:SetQuestOverride(entry.questId, entry.isForced and nil or "force")
                end)
                row.btn2:Show()
                row.title:SetWidth(rowW - 94)
            else
                if entry.status == "WAITING_ITEM" then
                    styleKey = "muted"
                    row.title:SetText(entry.name)
                    row.sub:SetText("Requires a starter item you do not have")
                elseif entry.status == "DONE" then
                    styleKey = "muted"
                    row.title:SetText(fmt("%s |cff55aa66%s|r |cff667788(Lv%d)|r", ICON_READY, entry.name, entry.questLevel or 1))
                    row.sub:SetText("Completed on this character")
                elseif entry.status == "IN_LOG" then
                    styleKey = "woven"
                    row.title:SetText(fmt("|cff33ff99[Log] %s|r |cff8899aa(Lv%d)|r", entry.name, entry.questLevel or 1))
                    row.sub:SetText(fmt("In Quest Log • |cff66ee99%s|r%s", FormatCompactXP(entry.chainXP), lootHint))
                else
                    styleKey = "ready"
                    local whereStr = entry.shortLocation and ("Start: " .. entry.shortLocation) or "No pre-reqs needed"
                    row.title:SetText(fmt("%s |cff88ddff%s|r |cff8899aa(Lv%d)|r", ICON_QUEST, entry.name, entry.questLevel or 1))
                    row.sub:SetText(fmt("%s • |cff66ee99%s|r%s", whereStr, FormatCompactXP(entry.chainXP), lootHint))
                end

                if entry.externalLabel then
                    local shortBtn = (entry.externalLabel == "Dungeon Journal") and "|cff66ddffJournal|r" or "|cff88ccffDetails|r"
                    row.btn1.label:SetText(shortBtn)
                    row.btn1:SetWidth(48)
                    row.btn1.tooltipText = "Open this quest directly in " .. entry.externalLabel
                    row.btn1:SetScript("OnClick", function()
                        addon.Adapter:OpenExternalQuestView(entry.questId, dInfo.name)
                    end)
                    row.btn1:Show()
                    row.title:SetWidth(rowW - 56)
                else
                    row.title:SetWidth(rowW - 12)
                end
            end

            local fullChain = {}
            for _, pid in ipairs(entry.prereqIds or {}) do tinsert(fullChain, pid) end
            tinsert(fullChain, entry.questId)
            if entry.status~="DONE" then BindDismissButton(row,{questId=entry.questId,name=entry.name,
                warning="This hides this dungeon suggestion and removes its queued preparation. You may miss this quest's XP, loot or dungeon follow-ups."}) end

            local firstPrereq = entry.prereqIds and entry.prereqIds[1] or nil
            local adv = ConfigureRowExpansion(row, "dung:" .. tostring(entry.questId), entry.questId, {
                dungeonName = dInfo.name,
                chainQuestIds = fullChain,
                highlightTargetId = entry.questId,
                totalXP = entry.chainXP,
                rewardLabels = entry.rewardLabels,
                secondaryBtnText = (entry.status == "NEEDS_CHAIN" and firstPrereq and addon.ExcursionManager) and "|cff33ffccDo Pre-Chain|r" or nil,
                secondaryBtnTooltip = "Start an immediate Excursion to knock out the outdoor pre-chain now & return to your guide",
                secondaryBtnFn = (entry.status == "NEEDS_CHAIN" and firstPrereq and addon.ExcursionManager) and function()
                    addon.ExcursionManager:StartExcursion(firstPrereq)
                end or nil,
            }, styleKey, function(selfRow) ShowDungeonEntryTooltip(selfRow, entry) end)
            yOffset = yOffset + adv
        end

        if #needsList > 0 then
            AddSectionHeader(fmt("%s |cffffbb44OUTDOOR PRE-CHAINS NEEDED (%d)|r", ICON_ALERT, #needsList))
            for _, e in ipairs(needsList) do RenderDungeonRow(e) end
        end

        if #waitingList > 0 then
            AddSectionHeader("|cffffbb44WAITING FOR QUEST-START ITEM|r")
            for _, entry in ipairs(waitingList) do RenderDungeonRow(entry) end
        end
        if #activeOrReadyList > 0 then
            AddSectionHeader(fmt("%s |cff66ddffREADY / IN QUEST LOG (%d)|r", ICON_QUEST, #activeOrReadyList))
            for _, e in ipairs(activeOrReadyList) do RenderDungeonRow(e) end
        end

        if #doneList > 0 then
            AddSectionHeader(fmt("%s |cff66aa77COMPLETED (%d)|r", ICON_READY, #doneList))
            for _, e in ipairs(doneList) do RenderDungeonRow(e) end
        end

        d.content:SetHeight(math_max(60, yOffset + 4))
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

    local closeBtn = CreateDismissButton(p)
    closeBtn:SetPoint("TOPRIGHT", p, "TOPRIGHT", -4, -4)
    closeBtn.tooltipText = "Dismiss this suggestion (shows consequences first)"
    p.closeBtn = closeBtn

    local laterBtn = CreateMiniPillButton(p, 52, 17, "Weave")
    laterBtn:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -5, 5)
    laterBtn.tooltipText = "Finish what you're doing now; weave it when passing nearby"
    p.laterBtn = laterBtn

    local goBtn = CreateMiniPillButton(p, 68, 17, "|cff33ffccGo Now|r")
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
        p.title:SetText(fmt("%s |cff66ffccLv%d %s:|r |cffffe088%s|r", ICON_QUEST, milestone.requiredLevel or 1, milestone.classLabel or "Class", milestone.name))
        p.sub:SetText(fmt("%d-step • %s", milestone.chainCount or 1, FormatCompactXP(milestone.totalXP)))
        p.goBtn.label:SetText("|cff33ffccGo Now|r")
        p.laterBtn.label:SetText("Weave")

        p.goBtn:SetScript("OnClick", function()
            p:Hide()
            addon.ExcursionManager:StartExcursion(milestone.rootQuestId)
        end)
        p.laterBtn:SetScript("OnClick", function()
            p:Hide()
            addon.ExcursionManager:DeferMilestoneToRoute(milestone)
        end)
        p.closeBtn:SetScript("OnClick", function()
            addon:ConfirmSuggestionDismissal({questId=milestone.rootQuestId,name=milestone.name,chainQuestIds=milestone.chainQuestIds,
                warning="This hides this class chain and removes its queued weave. It may unlock class abilities, rewards or later quests."})
        end)
    elseif bridgePrompt then
        ApplyDarkBackdrop(p, 0.06, 0.09, 0.11, 0.96, 0.88, 0.72, 0.25, 0.92)
        p.title:SetText(fmt("|cffffcc44>> Lv%d > %s:|r Bridge to |cffffe088%s|r?",
            bridgePrompt.playerLevel or 1, tostring(bridgePrompt.currentMax or ""), tostring(bridgePrompt.targetDisplay)))
        p.sub:SetText(fmt("Drop %d • Finish %d", bridgePrompt.abandonCount or 0, bridgePrompt.wrapUpCount or 0))
        p.goBtn.label:SetText("|cff33ff99Bridge >>|r")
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
            addon:ConfirmSuggestionDismissal({name="Chapter bridge to "..bridgePrompt.targetDisplay,onConfirm=function()
                addon.ChapterBridge:DismissOutlevelPrompt(bridgePrompt.guideKey,"Chapter bridge to "..bridgePrompt.targetDisplay)
            end})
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

function addon:RefreshUI(statusOnly)
    local profile = self.db and self.db.profile or self.DEFAULTS.profile
    local anchor = ResolveRxpAnchorFrame()

    if anchor and not anchor.rxpbqHooked and type(anchor.HookScript) == "function" then
        anchor.rxpbqHooked = true
        pcall(anchor.HookScript, anchor, "OnShow", function()
            addon:SafeCall("RefreshUI", addon.RefreshUI, addon)
        end)
        pcall(anchor.HookScript, anchor, "OnHide", function()
            if addon.badgeFrame then addon.badgeFrame:Hide() end
            if addon.milestonePopup then addon.milestonePopup:Hide() end
            if addon.dungeonPickerMenu then addon.dungeonPickerMenu:Hide() end
            if addon.drawerFrame then addon.drawerFrame:Hide() end
        end)
    end

    if self.badgeFrame then
        local report = self.lastReport

        local inj = report and (report.liveInjectedCount or report.injectedCount or 0) or 0
        local held = report and (report.previewHeldCount or 0) or 0
        local pend = report and (report.pendingCount or 0) or 0
        local impSkip = #self:GetGuideCardGroups(report, statusOnly).attention
        local qDung = self.DungeonPrep and self.DungeonPrep:GetTotalQueuedCount() or 0
        local qClass = self.GetQueuedClassQuestCount and self:GetQueuedClassQuestCount() or 0
        local activeExc = self.ExcursionManager and self.ExcursionManager:GetActiveExcursion()
        local activeBr = self.ChapterBridge and self.ChapterBridge:GetActiveBridge()
        local milestone = (profile.milestonePopupMode ~= "off") and self.ExcursionManager and self.ExcursionManager.pendingMilestone or nil
        local availClassCount = self.ExcursionManager and #self.ExcursionManager:GetVisibleClassChains() or 0
        local bridgePrompt = (profile.outlevelPopupMode ~= "off") and self.ChapterBridge and self.ChapterBridge.pendingPrompt or nil
        local hasActivity = (activeBr ~= nil or activeExc ~= nil or milestone ~= nil or availClassCount > 0 or bridgePrompt ~= nil or inj > 0 or held > 0 or pend > 0 or impSkip > 0 or qDung > 0 or qClass > 0 or self.previewStockMode)

        if profile.enabled
            and profile.showRXPBadge
            and anchor
            and anchor:IsShown()
            and (hasActivity or profile.showIdleTab ~= false)
        then
            self.badgeFrame:SetParent(anchor)
            AnchorBadgeToCorner(self.badgeFrame, anchor, profile.badgeCorner)

            if activeBr then
                self.badgeFrame.label:SetText("|cff33ff99>>Brg|r")
                self.badgeFrame.idleAlpha = 0.96
                ApplyDarkBackdrop(self.badgeFrame, 0.05, 0.13, 0.10, 0.94, 0.30, 0.92, 0.55, 0.92)
            elseif activeExc then
                local roots = self.ExcursionManager:GetExcursionRootIds(activeExc)
                self.badgeFrame.label:SetText(#roots > 1 and fmt("|cff33ffccExc x%d|r", #roots) or "|cff33ffccExc|r")
                self.badgeFrame.idleAlpha = 0.96
                ApplyDarkBackdrop(self.badgeFrame, 0.05, 0.13, 0.14, 0.94, 0.25, 0.90, 0.75, 0.92)
            elseif self.previewStockMode then
                self.badgeFrame.label:SetText("|cff88ddffHidden|r")
                self.badgeFrame.idleAlpha = 0.92
                ApplyDarkBackdrop(self.badgeFrame, 0.06, 0.13, 0.20, 0.92, 0.35, 0.75, 0.95, 0.9)
            elseif milestone or availClassCount > 0 then
                local cBadge = availClassCount > 1 and fmt("|cff66ffccC:%d|r ", availClassCount) or "|cff66ffccC|r "
                self.badgeFrame.label:SetText(inj > 0 and fmt("%s|cff55ddff+%d|r", cBadge, inj) or (availClassCount > 1 and fmt("|cff66ffccClass x%d|r", availClassCount) or "|cff66ffccClass|r"))
                self.badgeFrame.idleAlpha = 0.95
                ApplyDarkBackdrop(self.badgeFrame, 0.05, 0.11, 0.13, 0.93, 0.30, 0.88, 0.78, 0.90)
            elseif bridgePrompt then
                self.badgeFrame.label:SetText(inj > 0 and fmt("|cffffcc44>>|r|cff55ddff+%d|r", inj) or "|cffffcc44>>Next|r")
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

    if statusOnly then
        local drawer, report = self.drawerFrame, self.lastReport
        if drawer and drawer:IsShown() and report and (self.activeDrawerTab or "guide") == "guide" then
            drawer.subText:SetText(fmt("Log %d/%d | %s", report.questLogCount or 0, report.questLogMax or 20,
                self.routeScanPending and "Route update at next zone/flight" or "Cached quest status"))
        end
        return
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
        if self.dungeonPickerMenu then self.dungeonPickerMenu:Hide() end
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

--------------------------------------------------------------------------------
-- Native Dungeon-Journal-Style Visual Chain & Loot Window (`RXPBestQuestChainLootFrame`)
-- For non-dungeon quests (or players without ForeverDungeonJournal):
--   • Left Pane: Interactive clickable quest chain timeline (1..N) with ✓/●/▶/○ & loot icons
--   • Right Pane: Quest Start / Goal / Turn-In + physical 30x30 WoW Item Cards
--     (live GameTooltip stats on hover, Shift-hover equipped comparison, Ctrl-Click 3D Try-On)
--   • 1-Click [Show on Map] & [Excursion Now ↩]
--------------------------------------------------------------------------------
local CL_WIDTH = 492
local CL_HEIGHT = 336
local CL_LEFT_W = 182
local CL_RIGHT_W = CL_WIDTH - CL_LEFT_W - 22

function addon:EnsureChainLootWindow()
    if self.chainLootFrame or not _G.CreateFrame then
        return self.chainLootFrame
    end

    local template = _G.BackdropTemplateMixin and "BackdropTemplate" or nil
    local f = _G.CreateFrame("Frame", "RXPBestQuestChainLootFrame", _G.UIParent, template)
    f:SetSize(CL_WIDTH, CL_HEIGHT)
    f:SetFrameStrata("DIALOG")
    f:SetFrameLevel(95)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    if f.SetMovable then
        f:SetMovable(true)
        if f.RegisterForDrag then f:RegisterForDrag("LeftButton") end
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
    end
    ApplyDarkBackdrop(f, 0.04, 0.07, 0.11, 0.98, 0.24, 0.62, 0.88, 0.95)

    if type(_G.UISpecialFrames) == "table" then
        tinsert(_G.UISpecialFrames, "RXPBestQuestChainLootFrame")
    end

    -- Top Header Bar
    local hdrTitle = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hdrTitle:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -8)
    hdrTitle:SetWidth(275)
    hdrTitle:SetJustifyH("LEFT")
    hdrTitle:SetWordWrap(false)
    f.hdrTitle = hdrTitle

    local closeBtn = CreateMiniPillButton(f, 22, 18, "x")
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)
    closeBtn.tooltipText = "Close (Esc)"
    closeBtn:SetScript("OnClick", function() f:Hide() end)

    local mapBtn = CreateMiniPillButton(f, 84, 18, "|cff66ddffShow on Map|r")
    mapBtn:SetPoint("RIGHT", closeBtn, "LEFT", -4, 0)
    mapBtn.tooltipText = "Spotlight the quest starter NPC/object on your World Map"
    f.mapBtn = mapBtn

    local excBtn = CreateMiniPillButton(f, 88, 18, "|cff33ffccExcursion|r")
    excBtn:SetPoint("RIGHT", mapBtn, "LEFT", -4, 0)
    excBtn.tooltipText = "Detour immediately to run this chain & auto-return to your paused guide step"
    f.excBtn = excBtn

    local topDiv = f:CreateTexture(nil, "ARTWORK")
    topDiv:SetColorTexture(0.22, 0.52, 0.76, 0.45)
    topDiv:SetHeight(1)
    topDiv:SetPoint("TOPLEFT", f, "TOPLEFT", 6, -30)
    topDiv:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -30)

    -- Left Pane: Chain Timeline Box
    local leftPane = _G.CreateFrame("Frame", nil, f, template)
    leftPane:SetPoint("TOPLEFT", f, "TOPLEFT", 6, -35)
    leftPane:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 6, 6)
    leftPane:SetWidth(CL_LEFT_W)
    ApplyDarkBackdrop(leftPane, 0.03, 0.05, 0.08, 0.92, 0.14, 0.32, 0.48, 0.55)
    f.leftPane = leftPane

    local leftHdr = leftPane:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    leftHdr:SetPoint("TOPLEFT", leftPane, "TOPLEFT", 7, -6)
    leftHdr:SetWidth(CL_LEFT_W - 14)
    leftHdr:SetJustifyH("LEFT")
    f.leftHdr = leftHdr

    local leftScroll = _G.CreateFrame("ScrollFrame", "RXPBestQuestChainTimelineScroll", leftPane, "UIPanelScrollFrameTemplate")
    leftScroll:SetPoint("TOPLEFT", leftPane, "TOPLEFT", 4, -23)
    leftScroll:SetPoint("BOTTOMRIGHT", leftPane, "BOTTOMRIGHT", -24, 4)

    local leftContent = _G.CreateFrame("Frame", nil, leftScroll)
    leftContent:SetSize(CL_LEFT_W - 30, 100)
    leftScroll:SetScrollChild(leftContent)
    f.leftContent = leftContent
    f.stepRows = {}

    -- Right Pane: Selected Step Details + Physical Loot Cards
    local rightPane = _G.CreateFrame("Frame", nil, f, template)
    rightPane:SetPoint("TOPLEFT", leftPane, "TOPRIGHT", 6, 0)
    rightPane:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 6)
    ApplyDarkBackdrop(rightPane, 0.05, 0.08, 0.12, 0.92, 0.16, 0.36, 0.54, 0.55)
    f.rightPane = rightPane

    local rightScroll = _G.CreateFrame("ScrollFrame", "RXPBestQuestChainDetailScroll", rightPane, "UIPanelScrollFrameTemplate")
    rightScroll:SetPoint("TOPLEFT", rightPane, "TOPLEFT", 6, -6)
    rightScroll:SetPoint("BOTTOMRIGHT", rightPane, "BOTTOMRIGHT", -24, 6)

    local rightContent = _G.CreateFrame("Frame", nil, rightScroll)
    rightContent:SetSize(CL_RIGHT_W - 26, 100)
    rightScroll:SetScrollChild(rightContent)
    f.rightContent = rightContent

    local qTitle = rightContent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    qTitle:SetPoint("TOPLEFT", rightContent, "TOPLEFT", 2, -2)
    qTitle:SetWidth(CL_RIGHT_W - 30)
    qTitle:SetJustifyH("LEFT")
    qTitle:SetWordWrap(true)
    f.qTitle = qTitle

    local qMeta = rightContent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    qMeta:SetPoint("TOPLEFT", rightContent, "TOPLEFT", 2, -22)
    qMeta:SetWidth(CL_RIGHT_W - 30)
    qMeta:SetJustifyH("LEFT")
    f.qMeta = qMeta

    local qBody = rightContent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    qBody:SetPoint("TOPLEFT", rightContent, "TOPLEFT", 2, -40)
    qBody:SetWidth(CL_RIGHT_W - 30)
    qBody:SetJustifyH("LEFT")
    qBody:SetWordWrap(true)
    f.qBody = qBody

    local lootHdr = rightContent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lootHdr:SetWidth(CL_RIGHT_W - 30)
    lootHdr:SetJustifyH("LEFT")
    f.lootHdr = lootHdr

    f.lootCards = {}

    f:Hide()
    self.chainLootFrame = f
    return f
end

local function AcquireChainStepButton(frame, idx)
    local btn = frame.stepRows[idx]
    if btn then
        btn:Show()
        return btn
    end

    local w = CL_LEFT_W - 30
    local template = _G.BackdropTemplateMixin and "BackdropTemplate" or nil
    btn = _G.CreateFrame("Button", nil, frame.leftContent, template)
    btn:SetSize(w, 28)

    local title = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    title:SetPoint("TOPLEFT", btn, "TOPLEFT", 5, -3)
    title:SetWidth(w - 10)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    btn.title = title

    local sub = btn:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    sub:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 5, 3)
    sub:SetWidth(w - 10)
    sub:SetJustifyH("LEFT")
    sub:SetWordWrap(false)
    btn.sub = sub

    btn:SetScript("OnEnter", function(selfBtn)
        if selfBtn.SetBackdropColor then
            selfBtn:SetBackdropColor(0.14, 0.24, 0.34, 1.0)
        end
    end)
    btn:SetScript("OnLeave", function(selfBtn)
        if selfBtn.UpdateVisualState then selfBtn:UpdateVisualState() end
    end)

    frame.stepRows[idx] = btn
    return btn
end

local function AcquireVisualLootCard(frame, idx)
    local card = frame.lootCards[idx]
    if card then
        card:Show()
        return card
    end

    local w = CL_RIGHT_W - 30
    local template = _G.BackdropTemplateMixin and "BackdropTemplate" or nil
    card = _G.CreateFrame("Button", nil, frame.rightContent, template)
    card:SetSize(w, 38)
    card:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    local iconBox = _G.CreateFrame("Frame", nil, card, template)
    iconBox:SetSize(32, 32)
    iconBox:SetPoint("LEFT", card, "LEFT", 3, 0)
    card.iconBox = iconBox

    local icon = iconBox:CreateTexture(nil, "ARTWORK")
    if icon.SetSize then icon:SetSize(28, 28) end
    icon:SetPoint("CENTER", iconBox, "CENTER", 0, 0)
    if icon.SetTexCoord then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    card.icon = icon

    local nameFs = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    nameFs:SetPoint("TOPLEFT", card, "TOPLEFT", 40, -5)
    nameFs:SetWidth(w - 46)
    nameFs:SetJustifyH("LEFT")
    nameFs:SetWordWrap(false)
    card.nameFs = nameFs

    local metaFs = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    metaFs:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 40, 5)
    metaFs:SetWidth(w - 46)
    metaFs:SetJustifyH("LEFT")
    metaFs:SetWordWrap(false)
    card.metaFs = metaFs

    card:SetScript("OnEnter", function(selfBtn)
        selfBtn.lastShiftState = nil
        if selfBtn.SetBackdropColor then
            selfBtn:SetBackdropColor(0.11, 0.19, 0.28, 1.0)
        end
        ShowPhysicalItemTooltip(selfBtn, selfBtn.itemRecord)
    end)
    card:SetScript("OnLeave", function(selfBtn)
        selfBtn.lastShiftState = nil
        if selfBtn.UpdateVisualState then selfBtn:UpdateVisualState() end
        HideComparisonTooltips()
        if _G.GameTooltip and not _G.GameTooltip:IsForbidden() then
            _G.GameTooltip:Hide()
        end
    end)
    AttachShiftCompareWatcher(card)

    frame.lootCards[idx] = card
    return card
end

-- Reserve the right edge before native RXP measures/wraps the paragraph.
-- Track native dimensions so pooled rows restore their full width on reuse.
local function BindWovenHelpSpacing(row)
    local text = row.text
    if not text or not _G.hooksecurefunc then return end
    local function apply()
        if row.guideWeaverSpacingGuard then return end
        row.guideWeaverSpacingGuard=true
        local inset = row.element and row.element.rxpbqHelp and 18 or 0
        local point=row.guideWeaverNativeRight
        if point then text:SetPoint(point[1],point[2],point[3],point[4]-inset,point[5]) end
        if row.guideWeaverNativeWidth then text:SetWidth(math_max(1,row.guideWeaverNativeWidth-inset)) end
        row.guideWeaverSpacingGuard=nil
    end
    if not row.guideWeaverSpacingHook then
        row.guideWeaverSpacingHook=true
        _G.hooksecurefunc(text,"SetPoint",function(_,point,relative,a,b,c)
            if row.guideWeaverSpacingGuard or (point~="RIGHT" and point~="TOPRIGHT") then return end
            if type(a)=="number" then row.guideWeaverNativeRight={point,relative,point,a,b or 0}
            else row.guideWeaverNativeRight={point,relative,a or point,b or 0,c or 0} end
            apply()
        end)
        _G.hooksecurefunc(text,"SetWidth",function(_,width)
            if row.guideWeaverSpacingGuard then return end
            row.guideWeaverNativeWidth=width
            apply()
        end)
        if text.GetNumPoints and text.GetPoint then
            for i=1,text:GetNumPoints() do
                local point,relative,relative_point,x,y=text:GetPoint(i)
                if point=="RIGHT" or point=="TOPRIGHT" then row.guideWeaverNativeRight={point,relative,relative_point,x or 0,y or 0} end
            end
        end
    end
    apply()
end

-- A blue help mark belongs to its actual quest paragraph, including merged
-- steps. Only its small top-right target intercepts clicks.
function addon:BindWovenNoteRow(row)
    if not row then return end
    local element = row.element
    local is_note = element and element.rxpbqHelp
    BindWovenHelpSpacing(row)
    local button = row.guideWeaverNoteButton
    if button and _G.GameTooltip and not _G.GameTooltip:IsForbidden() and _G.GameTooltip:GetOwner() == button then
        _G.GameTooltip:Hide()
    end
    if not is_note then
        if button then button:Hide() end
        return
    end
    if not button then
        button = _G.CreateFrame("Button", nil, row)
        button:SetSize(16, 16)
        button:SetPoint("TOPRIGHT", row, "TOPRIGHT", -2, -1)
        button:SetFrameLevel(row:GetFrameLevel() + 4)
        button.label=button:CreateFontString(nil,"OVERLAY","GameFontNormalSmall")
        button.label:SetPoint("CENTER",button,"CENTER",0,0)
        button.label:SetText("|cff55ddff?|r")
        button:SetScript("OnEnter", function(owner)
            local note = row.element and row.element.rxpbqHelp
            if not (note and _G.GameTooltip and not _G.GameTooltip:IsForbidden()) then return end
            _G.GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
            _G.GameTooltip:ClearLines()
            _G.GameTooltip:AddLine(note.tooltip, 0.85, 0.92, 1, true)
            _G.GameTooltip:Show()
        end)
        button:SetScript("OnLeave", function(owner)
            if _G.GameTooltip and not _G.GameTooltip:IsForbidden() and _G.GameTooltip:GetOwner() == owner then
                _G.GameTooltip:Hide()
            end
        end)
        button:SetScript("OnClick", function()
            local note = row.element and row.element.rxpbqHelp
            if note and note.chainQuestId then
                if _G.GameTooltip and not _G.GameTooltip:IsForbidden() and _G.GameTooltip:GetOwner() == button then
                    _G.GameTooltip:Hide()
                end
                addon:OpenChainLootWindow(note.chainQuestId)
            end
        end)
        row.guideWeaverNoteButton = button
    end
    button:Show()
end

function addon:OpenChainLootWindow(questId, dungeonNameHint)
    questId = tonumber(questId)
    if not (questId and questId > 0) then return false end

    local f = self:EnsureChainLootWindow()
    if not f then return false end

    self.chainLootFocusQuestId = questId
    self.chainLootSelectedQuestId = questId
    self.chainLootDungeonHint = dungeonNameHint

    -- Position cleanly beside drawer (if open) or center-right of screen without overlapping RXP
    if not f:IsShown() then
        f:ClearAllPoints()
        local d = self.drawerFrame
        if d and d:IsShown() then
            if ShouldDockLeftOf(d, CL_WIDTH + 8) then
                f:SetPoint("TOPRIGHT", d, "TOPLEFT", -4, 0)
            else
                f:SetPoint("TOPLEFT", d, "TOPRIGHT", 4, 0)
            end
        else
            f:SetPoint("CENTER", _G.UIParent, "CENTER", 60, 20)
        end
    end

    f:Show()
    self:RefreshChainLootWindow()
    return true
end

function addon:RefreshChainLootWindow()
    local f = self.chainLootFrame
    if not (f and f:IsShown() and self.chainLootFocusQuestId) then return end

    local timeline = self.Adapter:BuildFullQuestChainTimeline(self.chainLootFocusQuestId, self.chainLootDungeonHint)
    if not timeline or #timeline.steps == 0 then
        f:Hide()
        return
    end

    local selectedQid = self.chainLootSelectedQuestId or timeline.focusQuestId
    local selectedStep = timeline.steps[timeline.focusStepIndex] or timeline.steps[1]
    for _, st in ipairs(timeline.steps) do
        if st.questId == selectedQid then
            selectedStep = st
            break
        end
    end
    self.chainLootSelectedQuestId = selectedStep.questId

    -- Top Header
    f.hdrTitle:SetText(fmt("%s |cffffe088%s|r", LINK_ICON, tostring(selectedStep.name)))
    f.leftHdr:SetText(fmt("|cff88ccffCHAIN (%d STEP%s)|r • |cff66ee99%s|r",
        timeline.totalSteps, timeline.totalSteps == 1 and "" or "S", FormatCompactXP(timeline.totalRemainingXP)))

    f.mapBtn:SetScript("OnClick", function()
        addon.Adapter:ShowQuestStarterOnMap(selectedStep.questId)
    end)

    if self.ExcursionManager and not self.Adapter:IsQuestTurnedIn(selectedStep.questId) then
        f.excBtn:Show()
        f.excBtn:SetScript("OnClick", function()
            local firstUnfinished = selectedStep.questId
            for _, st in ipairs(timeline.steps) do
                if st.state ~= "DONE" then
                    firstUnfinished = st.questId
                    break
                end
            end
            addon.ExcursionManager:StartExcursion(firstUnfinished)
        end)
    else
        f.excBtn:Hide()
    end

    -- Left Pane: Chain Steps
    for _, r in ipairs(f.stepRows) do r:Hide() end
    for idx, st in ipairs(timeline.steps) do
        local row = AcquireChainStepButton(f, idx)
        row:SetPoint("TOPLEFT", f.leftContent, "TOPLEFT", 0, -((idx - 1) * 30))

        local isSelected = (st.questId == selectedStep.questId)
        local stateIcon = (st.state == "DONE") and ICON_READY
            or ((st.state == "IN_LOG") and "|cff33ff99+|r"
            or ((st.questId == timeline.focusQuestId) and "|cffffcc44>|r" or "|cff7799bb-|r"))

        local lootBadge = ""
        if #st.rewards > 0 then
            local bestQual = 2
            for _, rw in ipairs(st.rewards) do
                if (rw.quality or 2) > bestQual then bestQual = rw.quality end
            end
            local lCol = (bestQual >= 4) and "|cffa335ee" or ((bestQual == 3) and "|cff3399ff" or "|cff33ee66")
            lootBadge = fmt(" %s[%d loot]|r", lCol, #st.rewards)
        end

        row.title:SetText(fmt("%s |cffffe088%d.|r %s", stateIcon, idx, tostring(st.name)))
        row.sub:SetText(fmt("Lv%d • %s%s", st.questLevel or 1, FormatCompactXP(st.xp), lootBadge))

        row.UpdateVisualState = function(b)
            if isSelected then
                ApplyDarkBackdrop(b, 0.14, 0.26, 0.38, 1.0, 0.35, 0.78, 1.0, 0.95)
            elseif st.state == "DONE" then
                ApplyDarkBackdrop(b, 0.05, 0.09, 0.09, 0.75, 0.15, 0.32, 0.24, 0.45)
            else
                ApplyDarkBackdrop(b, 0.07, 0.11, 0.16, 0.88, 0.16, 0.32, 0.48, 0.55)
            end
        end
        row:UpdateVisualState()

        local targetStepId = st.questId
        row:SetScript("OnClick", function()
            self.chainLootSelectedQuestId = targetStepId
            self:RefreshChainLootWindow()
        end)
    end
    f.leftContent:SetHeight(math_max(60, #timeline.steps * 30))

    -- Right Pane: Selected Quest Brief
    local ctx = selectedStep.context or {}
    local stateText = (selectedStep.state == "DONE") and "|cff55cc77Completed|r"
        or ((selectedStep.state == "IN_LOG") and "|cff33ff99In Quest Log|r"
        or ((selectedStep.isDungeon and "|cffcc88ffDungeon Quest|r") or "|cff88ccffAvailable|r"))

    f.qTitle:SetText(fmt("|cffffd100%s|r |cff8899aa(#%d)|r", tostring(selectedStep.name), selectedStep.questId))
    f.qMeta:SetText(fmt("Step %d of %d • Level %d (Req %d) • |cff66ee99%s|r • %s",
        selectedStep.index, timeline.totalSteps, selectedStep.questLevel or 1, selectedStep.requiredLevel or 1,
        FormatCompactXP(selectedStep.xp), stateText))

    local bodyLines = {}
    if ctx.pickupText then
        tinsert(bodyLines, fmt("|cff77bbffStart:|r |cffeef4fa%s|r", ctx.pickupText))
    end
    if ctx.objectiveText then
        tinsert(bodyLines, fmt("|cff77bbffGoal:|r |cffd8e2ec%s|r", ctx.objectiveText))
    end
    if ctx.turninText then
        tinsert(bodyLines, fmt("|cff77bbffTurn-In:|r |cffd8e2ec%s|r", ctx.turninText))
    end
    if ctx.noteText then
        tinsert(bodyLines, fmt("|cffffcc66Tip:|r |cffc8d2dc%s|r", ctx.noteText))
    end
    local bodyText = (#bodyLines > 0) and table.concat(bodyLines, "\n") or "|cff8899aaNo objective text recorded.|r"
    f.qBody:SetText(bodyText)

    local bodyH = f.qBody.GetStringHeight and f.qBody:GetStringHeight() or nil
    if not bodyH or bodyH <= 0 then
        local plain = StripColorCodes(bodyText)
        local lines = 1
        for line in plain:gmatch("[^\n]+") do
            lines = lines + math_max(1, math_ceil(#line / 42)) - 1
        end
        local _, nls = plain:gsub("\n", "\n")
        bodyH = (lines + nls) * 13
    end

    -- Physical Loot Cards: Show this step's rewards, OR if this early step has 0 items, preview the Chain Finale rewards ahead!
    local cardsToShow = selectedStep.rewards or {}
    local showingDownstream = false
    if #cardsToShow == 0 then
        local ahead = {}
        for _, st in ipairs(timeline.steps) do
            if st.index > selectedStep.index and #st.rewards > 0 then
                for _, rw in ipairs(st.rewards) do
                    local copy = {}
                    for k, v in pairs(rw) do copy[k] = v end
                    copy.fromStepIndex = st.index
                    copy.fromQuestId = st.questId
                    copy.fromQuestName = st.name
                    tinsert(ahead, copy)
                end
            end
        end
        if #ahead > 0 then
            cardsToShow = ahead
            showingDownstream = true
        end
    end

    local lootTopY = 46 + bodyH
    f.lootHdr:ClearAllPoints()
    f.lootHdr:SetPoint("TOPLEFT", f.rightContent, "TOPLEFT", 2, -lootTopY)

    for _, c in ipairs(f.lootCards) do c:Hide() end

    if #cardsToShow == 0 then
        f.lootHdr:SetText("|cff778899REWARDS: XP & Chain Progression (No gear items on this chain)|r")
        f.rightContent:SetHeight(math_max(100, lootTopY + 28))
        return
    end

    if showingDownstream then
        f.lootHdr:SetText(fmt("|cffffcc55CHAIN PAYOFF REWARDS AHEAD (%d ITEM%s)|r", #cardsToShow, #cardsToShow == 1 and "" or "S"))
    else
        local modeTxt = ctx.rewardChoice and "CHOOSE ONE" or "REWARD ITEMS"
        f.lootHdr:SetText(fmt("|cff66ee99%s (%d)|r |cff7799aa— Hover stats • Shift compare • Ctrl-Click try on|r", modeTxt, #cardsToShow))
    end

    local cardsStartY = lootTopY + 18
    for idx, rec in ipairs(cardsToShow) do
        local card = AcquireVisualLootCard(f, idx)
        card.itemRecord = rec
        card:SetPoint("TOPLEFT", f.rightContent, "TOPLEFT", 2, -(cardsStartY + ((idx - 1) * 41)))

        if card.icon and card.icon.SetTexture then
            card.icon:SetTexture(rec.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
        end
        local rgb = rec.rgb or { 0.12, 0.94, 0.08 }
        ApplyDarkBackdrop(card.iconBox, 0.02, 0.03, 0.05, 1.0, rgb[1], rgb[2], rgb[3], 0.95)

        card.UpdateVisualState = function(b)
            ApplyDarkBackdrop(b, 0.06, 0.10, 0.15, 0.95, rgb[1] * 0.7, rgb[2] * 0.7, rgb[3] * 0.7, 0.75)
        end
        card:UpdateVisualState()

        local upgBadge = (rec.upgradePct and rec.upgradePct > 0) and fmt("  |cff33ff99+%d%% Upgrade|r", rec.upgradePct) or ""
        card.nameFs:SetText(fmt("%s%s|r%s", rec.colorCode or "|cffffffff", tostring(rec.name), upgBadge))

        local metaParts = {}
        if rec.slotSummary then metaParts[#metaParts + 1] = rec.slotSummary end
        if rec.itemLevel and rec.itemLevel > 0 then metaParts[#metaParts + 1] = "iLvl " .. tostring(rec.itemLevel) end
        if showingDownstream and rec.fromStepIndex then
            metaParts[#metaParts + 1] = fmt("|cffffd166Step %d: %s|r", rec.fromStepIndex, tostring(rec.fromQuestName or ""))
        end
        card.metaFs:SetText(#metaParts > 0 and table.concat(metaParts, " • ") or "Quest Reward")

        card:SetScript("OnClick", function()
            if rec.fromQuestId and rec.fromQuestId ~= selectedStep.questId
                and not (_G.IsControlKeyDown and _G.IsControlKeyDown())
                and not (_G.IsShiftKeyDown and _G.IsShiftKeyDown())
            then
                self.chainLootSelectedQuestId = rec.fromQuestId
                self:RefreshChainLootWindow()
                return
            end
            HandlePhysicalItemClick(rec, selectedStep.questId, self.chainLootDungeonHint)
        end)
    end

    f.rightContent:SetHeight(math_max(120, cardsStartY + (#cardsToShow * 41) + 8))
end
