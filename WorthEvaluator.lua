local addonName, addon = ...
addon = _G.RXPBestQuest or addon

local ipairs, tonumber = ipairs, tonumber
local fmt = string.format
local math_max, math_min, math_floor = math.max, math.min, math.floor

--------------------------------------------------------------------------------
-- WorthEvaluator
-- Weighs the immediate + end-of-chain payoff (total XP, follow-up chain length,
-- Dungeon finales, Rare/Epic/upgrade rewards) against marginal route detour.
-- When a chain has an important payoff ahead yet is still too far/costly to
-- auto-inject, classifies it as `RECOMMENDED_SKIP` so the player is explicitly
-- alerted about what future chain/rewards will be missed.
--------------------------------------------------------------------------------
local WorthEvaluator = {}
addon.WorthEvaluator = WorthEvaluator

local function MarkSkippedOrAlert(candidate, profile, baseReason, code)
    candidate.reasonCode = code or "value_or_detour_policy"
    if candidate.isClassChainQueue then
        candidate.decision = "SKIPPED"
        candidate.isImportantSkip = false
        candidate.inject = false
        candidate.reason = fmt("Queued Class Chain (%s: auto-weaves when passing nearby)", baseReason)
        return candidate
    end
    if candidate.isDungeonPrep then
        candidate.decision = "SKIPPED"
        candidate.isImportantSkip = false
        candidate.inject = false
        candidate.reason = fmt("Queued for Dungeon Prep (%s: waiting until route passes nearby)", baseReason)
        return candidate
    end
    local payoff = candidate.payoff
    if profile.alertImportantSkips ~= false
        and payoff
        and payoff.isImportant
        and not addon:IsAlertDismissed(candidate.targetQuestId)
    then
        candidate.decision = "RECOMMENDED_SKIP"
        candidate.isImportantSkip = true
        candidate.inject = false
        local missedDesc = payoff.summaryText or fmt("+%d total chain XP", payoff.fullChainXP or candidate.totalXP or 0)
        candidate.reason = fmt("Held for your decision (%s). Completing this chain can lead to: %s", baseReason, missedDesc)
        candidate.alertNote = fmt(
            "|cffffaa33[Important Chain: Your Call]|r |cffffd100%s|r (%s) can lead to: %s (Est. +%d chain XP). Open |cff00ccff/gw|r to review.",
            tostring(candidate.targetQuestName),
            baseReason,
            missedDesc,
            payoff.fullChainXP or candidate.totalXP or 0
        )
        return candidate
    end

    candidate.decision = "SKIPPED"
    candidate.isImportantSkip = false
    candidate.inject = false
    candidate.reason = baseReason
    return candidate
end

function WorthEvaluator:Evaluate(candidate)
    local Adapter = addon.Adapter
    local profile = addon.db and addon.db.profile or addon.DEFAULTS.profile

    -- 0. Trace full downstream chain & item/dungeon payoffs first
    local payoff = nil
    if addon.PayoffAnalyzer then
        local ok, p = addon:SafeCall("EvaluateCandidatePayoff", addon.PayoffAnalyzer.EvaluateCandidatePayoff, addon.PayoffAnalyzer, candidate)
        if ok then payoff = p end
    end

    -- Sum immediate XP across prerequisite quests + unlocked target + in-guide downstream quests
    local totalXP = 0
    for _, qid in ipairs(candidate.rewardQuestIds or {}) do
        totalXP = totalXP + (Adapter:GetQuestXP(qid) or 0)
    end
    candidate.totalXP = totalXP
    candidate.fullChainXP = (payoff and payoff.fullChainXP) or totalXP

    local detourYards = candidate.detourYards or 0
    local numCompleteTasks = 0
    local hasRngWorldDropStarter = false
    local hasItemGrindStarter = false
    local hasBagItemStarter = false
    for _, t in ipairs(candidate.tasks or {}) do
        if t.stage == "complete" then
            numCompleteTasks = numCompleteTasks + 1
        elseif t.stage == "accept" and t.loc then
            if t.loc.kind == "item_in_bags" then
                hasBagItemStarter = true
            elseif t.loc.kind == "item" then
                if t.loc.isWorldDropStarter then
                    hasRngWorldDropStarter = true
                else
                    hasItemGrindStarter = true
                end
            end
        end
    end
    candidate.numCompleteTasks = numCompleteTasks
    candidate.hasBagItemStarter = hasBagItemStarter

    -- Normalize XP + end-of-chain payoff against a standard single yellow quest at player's level
    local playerLevel = Adapter:GetPlayerLevel()
    local refQuestXP = math_max(100, playerLevel * 55 + 100)

    local extraFutureXP = (payoff and payoff.extraFutureXP) or 0
    local rewardBonusEquiv = (payoff and payoff.rewardBonusEquiv) or 0

    -- Discount future chain XP slightly (0.55x) since those future quests still take future play time,
    -- while crediting notable item/spell/bag rewards directly!
    local rewardEquiv = ((totalXP + (extraFutureXP * 0.55)) / refQuestXP) + rewardBonusEquiv
    if candidate.isClassQuest then
        rewardEquiv = rewardEquiv * (tonumber(profile.classQuestBonusMultiplier) or 1.85)
    elseif candidate.isDungeon then
        rewardEquiv = rewardEquiv * (tonumber(profile.dungeonBonusMultiplier) or 1.65)
    end
    if candidate.partySync then
        rewardEquiv = rewardEquiv * 1.25
    end
    if hasBagItemStarter then
        rewardEquiv = rewardEquiv + 0.35
    end

    -- Estimate effort in "quest-equivalents":
    local travelCost = detourYards / 900
    local rngDropCost = (hasRngWorldDropStarter and 2.2 or (hasItemGrindStarter and 0.55 or 0))
    local actionCost = (numCompleteTasks * 0.45) + ((#candidate.tasks - numCompleteTasks) * 0.08) + rngDropCost
    local totalCost = math_max(0.25, travelCost + actionCost)
    local worthRatio = rewardEquiv / totalCost

    candidate.worthRatio = math_floor(worthRatio * 100 + 0.5) / 100

    -- Hard constraints apply to Auto, Prompt and Force alike.
    if candidate.routeBlocked or candidate.questLogBlocked then
        candidate.inject, candidate.decision = false, "UNRESOLVED"
        candidate.reasonCode = candidate.routeBlocked and "no_safe_slot" or "quest_log_full"
        candidate.reason = addon.Reliability:Reason(candidate.reasonCode)
        return candidate
    end
    -- 1. Explicit per-character user overrides win over discretionary policy
    local override = addon:GetQuestOverride(candidate.targetQuestId)
    if not override then
        for _, cid in ipairs(candidate.chainQuestIds or {}) do
            local co = addon:GetQuestOverride(cid)
            if co then
                override = co
                break
            end
        end
    end

    if override == "ignore" then
        candidate.decision = "IGNORED"
        candidate.isImportantSkip = false
        candidate.inject = false
        candidate.reason = "Dismissed for this character"
        return candidate
    elseif override == "force" then
        candidate.decision = "FORCED"
        candidate.isImportantSkip = false
        candidate.inject = true
        candidate.reason = "Forced on for this character"
        return candidate
    end

    if candidate.isCompletedTurnin then
        local limit = tonumber(profile.completedTurninMaxDetourYards) or 400
        candidate.inject = detourYards <= limit
        candidate.decision = candidate.inject and "INJECT" or "SKIPPED"
        candidate.reasonCode = candidate.inject and "completed_turnin_on_route" or "completed_turnin_far"
        candidate.reason = candidate.inject and "Complete in your quest log: turn in along the route before leaving."
            or "Complete in your quest log, but the turn-in needs a larger detour. Kept for later."
        return candidate
    end
    -- 2. Unreachable / cross-continent guard (alerts if chain ahead is important!)
    if detourYards >= 20000 then
        return MarkSkippedOrAlert(candidate, profile, "other continent / unreachable zone")
    end

    -- 2.2 Unowned RNG World-Drop Starter Guard (don't send player to grind 2% zone drops!)
    if hasRngWorldDropStarter and profile.penalizeRngDropStarters ~= false then
        return MarkSkippedOrAlert(candidate, profile, "RNG world-drop starter not in bags yet")
    end

    -- 2.5 Quest Log Capacity Guard (prevents overflowing 20/25 Quest Log mid-guide!)
    if candidate.questLogBlocked then
        local capStr = fmt("Quest Log near cap (%d/%d)", candidate.projectedQuestLog or 20, candidate.maxQuestLogSlots or 20)
        return MarkSkippedOrAlert(candidate, profile, capStr)
    end

    -- 3. Outdoor Elite filter (auto-relaxes when in a party of 2+ if enabled!)
    local partySize = Adapter:GetPartySize()
    local allowEliteForParty = (partySize >= 2) and (profile.autoAllowEliteInGroup ~= false)
    if candidate.hasOutdoorElite and profile.skipEliteSolo then
        if allowEliteForParty then
            candidate.groupAssistedElite = true
        else
            return MarkSkippedOrAlert(candidate, profile, "Outdoor Elite prerequisite")
        end
    end

    -- 4. Breadcrumb rules
    if candidate.isBreadcrumb then
        if profile.breadcrumbMode == "off" then
            candidate.decision = "SKIPPED"
            candidate.inject = false
            candidate.reason = "Breadcrumbs disabled"
            return candidate
        elseif profile.breadcrumbMode == "opportunistic" then
            local maxBcYards = tonumber(profile.breadcrumbMaxYards) or 150
            if detourYards <= maxBcYards and (totalXP > 0 or candidate.isDungeon) then
                candidate.decision = "INJECT"
                candidate.inject = true
                candidate.reason = fmt("On-route breadcrumb (+%d yd)", math_floor(detourYards))
                return candidate
            else
                candidate.decision = "SKIPPED"
                candidate.inject = false
                candidate.reason = fmt("Breadcrumb detour %d yd > %d yd limit", math_floor(detourYards), maxBcYards)
                return candidate
            end
        end
    end

    -- 5. Lookahead proximity cap (Dungeon Prep & Class Chain queues use full detour range so passing through the zone triggers them!)
    if candidate.isLookahead and not candidate.isDungeonPrep and not candidate.isClassChainQueue then
        local lookaheadLimit = math_min(650, (tonumber(profile.maxDetourYards) or 1800) * 0.5)
        if detourYards > lookaheadLimit then
            candidate.decision = "SKIPPED"
            candidate.inject = false
            candidate.reason = fmt("Next-chapter quest not near current route (+%d yd)", math_floor(detourYards))
            return candidate
        end
    end

    -- 6. Zero-XP / Gray check (unless Dungeon or notable item/chain payoff!)
    if candidate.fullChainXP <= 0 and not candidate.isDungeon and rewardBonusEquiv <= 0 then
        candidate.decision = "SKIPPED"
        candidate.inject = false
        candidate.reason = "Gray / 0 XP at your level"
        return candidate
    end

    -- 7. Max detour distance cap (expanded by 1.35x for high-payoff chains, 1.65x for Dungeon chains)
    local maxDetour = tonumber(profile.maxDetourYards) or 1800
    if candidate.isClassQuest then
        maxDetour = maxDetour * (tonumber(profile.classQuestBonusMultiplier) or 1.85)
    elseif candidate.isDungeon then
        maxDetour = maxDetour * (tonumber(profile.dungeonBonusMultiplier) or 1.65)
    elseif payoff and payoff.isImportant then
        maxDetour = maxDetour * 1.35
    end
    if detourYards > maxDetour then
        return MarkSkippedOrAlert(candidate, profile, fmt("+%d yd detour > %d yd cap", math_floor(detourYards), math_floor(maxDetour)))
    end

    -- 8. Reward-to-Cost ratio check
    local minRatio = tonumber(profile.minWorthRatio) or 0.75
    if worthRatio < minRatio then
        return MarkSkippedOrAlert(candidate, profile, fmt("score %.2f < %.2f (+%d yd)", worthRatio, minRatio, math_floor(detourYards)))
    end

    candidate.decision = "INJECT"
    candidate.isImportantSkip = false
    candidate.inject = true
    local payoffSuffix = (payoff and payoff.summaryText) and (" • " .. payoff.summaryText) or ""
    if candidate.groupAssistedElite then
        payoffSuffix = " • Party Elite OK" .. payoffSuffix
    elseif candidate.partySync then
        payoffSuffix = " • Party Sync" .. payoffSuffix
    end
    if detourYards <= 120 then
        candidate.reason = fmt("Right on route (+%d XP, +%d yd)%s", totalXP, math_floor(detourYards), payoffSuffix)
    else
        candidate.reason = fmt("Worth detour (+%d XP, +%d yd, score %.2f)%s", totalXP, math_floor(detourYards), worthRatio, payoffSuffix)
    end
    return candidate
end
