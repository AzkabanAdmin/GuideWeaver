local addonName, addon = ...
addon = _G.GuideWeaver or _G.RXPBestQuest or addon

local LibStub = _G.LibStub

function addon:GetOptionsTable()
    local p = function() return self.db.profile end

    return {
        type = "group",
        name = "GuideWeaver",
        get = function(info)
            return p()[info[#info]]
        end,
        set = function(info, value)
            p()[info[#info]] = value
            self:RequestGuideReload()
            if self.RefreshUI then
                self:SafeCall("RefreshUI", self.RefreshUI, self)
            end
        end,
        args = {
            headerDesc = {
                order = 1,
                type = "description",
                name = "Dynamically scans your active leveling guide (and upcoming chapters) to weave worthwhile prerequisites, bridge outleveled chapters cleanly, and prep Class & Dungeon chains.",
                fontSize = "medium",
            },
            enabled = {
                order = 2,
                type = "toggle",
                name = "Enable GuideWeaver",
                desc = "Master toggle. Disabling immediately restores the stock RestedXP guide steps.",
                width = "full",
            },
            generalGroup = {
                order = 10,
                type = "group",
                inline = true,
                name = "Injection Behavior",
                args = {
                    injectionMode = {
                        order = 1,
                        type = "select",
                        name = "Injection Mode",
                        desc = "Auto-Inject weaves worthwhile prerequisites directly into the guide. Prompt Mode holds candidate chains until you approve them via the RXP frame badge or /rxpbq.",
                        values = {
                            auto = "Auto-Inject (Seamless)",
                            prompt = "Prompt / Review First",
                        },
                    },
                    showStepNote = {
                        order = 2,
                        type = "toggle",
                        name = "Show Blue Help Icons on Woven Steps",
                        desc = "Adds a blue question mark beside each woven quest paragraph. Hover for locations and reasons; click for its chain.",
                    },
                    preferAuthoredSteps = {
                        order = 3,
                        type = "toggle",
                        name = "Prefer RXP-Authored Steps",
                        desc = "Reuses hand-written step instructions (gossip, items, hints) from other installed RXP guides before falling back to QuestieDB step synthesis.",
                    },
                    mergeHubSteps = {
                        order = 3.5,
                        type = "toggle",
                        name = "Merge Same-Hub Woven Steps",
                        desc = "Consolidates adjacent woven quest pickups and turn-ins at the same town hub (within 45 yds) into a single clean step card.",
                    },
                    lookaheadGuides = {
                        order = 4,
                        type = "range",
                        name = "Chapter Lookahead (#next)",
                        desc = "How many upcoming guide chapters to scan ahead so prerequisites can be picked up while your current guide passes nearby.",
                        min = 0,
                        max = 3,
                        step = 1,
                    },
                },
            },
            scopeGroup = {
                order = 20,
                type = "group",
                inline = true,
                name = "Quest Types & Breadcrumbs",
                args = {
                    recoverCompletedTurnins = {
                        order = 0.5, type = "toggle", name = "Recover Completed Turn-ins",
                        desc = "Weave completed quests still in your log when nearby or along your route (up to 400 estimated extra yards). Also include nearby departure turn-ins in Chapter Bridge.",
                    },
                    includeOptionalTurnIns = {
                        order = 1,
                        type = "toggle",
                        name = "Recover Cross-Guide Optional Turn-Ins",
                        desc = "Evaluates #optional / skip-if-missing turn-ins (quests started in earlier chapters) and injects their pickup/objectives when XP vs. detour is worthwhile.",
                        width = "double",
                    },
                    breadcrumbMode = {
                        order = 2,
                        type = "select",
                        name = "Optional Breadcrumbs",
                        desc = "Controls how optional breadcrumb quests are handled before their follow-up quest is accepted.",
                        values = {
                            off = "Off (Never inject breadcrumbs)",
                            opportunistic = "Opportunistic Only (Zero/Near Detour)",
                            worth_it = "Whenever Worth XP/Detour Score",
                        },
                    },
                    breadcrumbMaxYards = {
                        order = 3,
                        type = "range",
                        name = "Opportunistic Breadcrumb Radius (yds)",
                        desc = "Maximum marginal detour distance (in yards) to grab an optional breadcrumb in Opportunistic mode.",
                        min = 50,
                        max = 500,
                        step = 25,
                        disabled = function() return p().breadcrumbMode ~= "opportunistic" end,
                    },
                    skipEliteSolo = {
                        order = 4,
                        type = "toggle",
                        name = "Skip Outdoor Elite Prerequisites (Solo)",
                        desc = "Avoids auto-injecting non-dungeon Elite prerequisite quests when solo unless manually forced.",
                    },
                    autoAllowEliteInGroup = {
                        order = 5,
                        type = "toggle",
                        name = "Allow Outdoor Elites in Party (2+)",
                        desc = "Automatically relaxes the Outdoor Elite filter while you are in a party of 2 or more players.",
                        disabled = function() return not p().skipEliteSolo end,
                    },
                    protectQuestLogCap = {
                        order = 6,
                        type = "toggle",
                        name = "Protect 20/25 Quest Log Capacity",
                        desc = "Prevents weaving extra held quests across guide spans where your Quest Log is near full.",
                    },
                    crossZonePenalty = {
                        order = 7,
                        type = "toggle",
                        name = "Terrain / Cross-Zone Wall Penalty",
                        desc = "Penalizes straight-line shortcuts across zone borders so quests behind mountain ridges aren't misjudged as close.",
                    },
                    penalizeRngDropStarters = {
                        order = 8,
                        type = "toggle",
                        name = "Skip Unowned RNG World-Drop Starters",
                        desc = "Uses quest-starting items immediately if already in your bags, while skipping low-chance world-drop grinds if you don't own the item yet.",
                    },
                },
            },
            excursionGroup = {
                order = 25,
                type = "group",
                inline = true,
                name = "Class Quests & Power-Spike Excursions",
                args = {
                    milestonePopupMode = {
                        order = 1,
                        type = "select",
                        name = "Class / Power-Spike Unlock Prompt",
                        desc = "When you unlock a major Class Quest (e.g. Level 10 Hunter Pet / Druid Bear Form), offers a compact choice: Go Now & Return Optimally vs. Weave Later.",
                        values = {
                            popup = "Compact Toast Beside RXP (Go Now / Later)",
                            badge = "Corner Tab Indicator Only (No Popup)",
                            off = "Off",
                        },
                    },
                    classQuestBonusMultiplier = {
                        order = 2,
                        type = "range",
                        name = "Class Quest Priority Multiplier",
                        desc = "Boosts the value and detour allowance of your Class Quest chains.",
                        min = 1.0,
                        max = 3.0,
                        step = 0.05,
                    },
                    outlevelPopupMode = {
                        order = 3,
                        type = "select",
                        name = "Outleveled Guide Bridge Prompt",
                        desc = "When you outlevel your active guide (e.g. Lv28 in a 25-27 guide), offers an Interim Bridge route that drops filler quests and finishes only needed pre-reqs/flight paths before advancing.",
                        values = {
                            popup = "Compact Toast Beside Guide (Bridge / Stay)",
                            badge = "Corner Tab Indicator Only",
                            off = "Off",
                        },
                    },
                    outlevelBuffer = {
                        order = 4,
                        type = "range",
                        name = "Outlevel Trigger Buffer (Levels)",
                        desc = "How many levels above the active guide's max level before suggesting Chapter Bridge (1 = Lv28 in a 25-27 guide).",
                        min = 1,
                        max = 4,
                        step = 1,
                        disabled = function() return p().outlevelPopupMode == "off" end,
                    },
                },
            },
            worthGroup = {
                order = 30,
                type = "group",
                inline = true,
                name = "Worth-It Scoring & Detour Limits",
                args = {
                    minWorthRatio = {
                        order = 1,
                        type = "range",
                        name = "Worth-It Strictness",
                        desc = "Minimum Reward-to-Cost score required to auto-inject a chain. Lower values inject more quests; higher values only inject high-XP / very close chains.",
                        min = 0.25,
                        max = 2.0,
                        step = 0.05,
                    },
                    maxDetourYards = {
                        order = 2,
                        type = "range",
                        name = "Max Route Detour (yds)",
                        desc = "Maximum extra travel distance allowed for a standard prerequisite chain before marking it Skipped.",
                        min = 300,
                        max = 5000,
                        step = 100,
                    },
                    dungeonBonusMultiplier = {
                        order = 3,
                        type = "range",
                        name = "Dungeon Quest Priority Multiplier",
                        desc = "Boosts the value score of Dungeon quest chains so dungeon prerequisites are prioritized.",
                        min = 1.0,
                        max = 3.0,
                        step = 0.05,
                    },
                    maxChainDepth = {
                        order = 4,
                        type = "range",
                        name = "Max Prerequisite Chain Depth",
                        desc = "Maximum number of uncompleted quests in a prerequisite chain to resolve recursively.",
                        min = 1,
                        max = 8,
                        step = 1,
                    },
                },
            },
            alertsGroup = {
                order = 35,
                type = "group",
                inline = true,
                name = "Important Chain & Reward Alerts",
                args = {
                    alertImportantSkips = {
                        order = 1,
                        type = "toggle",
                        name = "Alert When Far Skips Forfeit Major Chains/Rewards",
                        desc = "Flags far/cross-continent prerequisites when skipping them also forfeits multi-quest chains ahead, Dungeon quests, Rare/Epic items, or class gear upgrades.",
                        width = "full",
                    },
                    inlineImportantSkipNote = {
                        order = 2,
                        type = "toggle",
                        name = "Inline Heads-Up on Affected Guide Step",
                        desc = "Appends a non-blocking warning note on the guide step explaining what downstream chain/reward will be skipped and how to Force Inject.",
                        width = "double",
                        disabled = function() return not p().alertImportantSkips end,
                    },
                    chatAlertImportantSkips = {
                        order = 3,
                        type = "toggle",
                        name = "One-Line Chat Alert on Guide Switch",
                        desc = "Prints a single heads-up line in chat when loading a guide that recommends skipping a far but high-value chain.",
                        width = "double",
                        disabled = function() return not p().alertImportantSkips end,
                    },
                },
            },
            uiGroup = {
                order = 40,
                type = "group",
                inline = true,
                name = "UI & Diagnostics",
                args = {
                    showRXPBadge = {
                        order = 1,
                        type = "toggle",
                        name = "Show Mini-Tab on RXP Window",
                        desc = "Displays a compact pop-out tab on the corner of the RXP Guide Window.",
                    },
                    showIdleTab = {
                        order = 1.5,
                        type = "toggle",
                        name = "Keep Subtle Tab Visible When Idle",
                        desc = "Shows a subtle link icon tab even when 0 chains are active so Dungeon Prep and Stock Preview stay 1 click away.",
                        disabled = function() return not p().showRXPBadge end,
                    },
                    badgeCorner = {
                        order = 1.8,
                        type = "select",
                        name = "Mini-Tab Corner Position",
                        desc = "Choose which corner of the RXP Guide Window the mini-tab attaches to.",
                        disabled = function() return not p().showRXPBadge end,
                        values = {
                            AUTO = "Auto (Top-Right, flips Left near edge)",
                            TOPRIGHT = "Top-Right",
                            TOPLEFT = "Top-Left",
                            BOTTOMRIGHT = "Bottom-Right",
                            BOTTOMLEFT = "Bottom-Left",
                        },
                    },
                    chatNotifications = {
                        order = 2,
                        type = "toggle",
                        name = "Chat Summary on Guide Load",
                        desc = "Prints a one-line summary in chat when prerequisites are woven into a newly loaded guide.",
                    },
                    debug = {
                        order = 3,
                        type = "toggle",
                        name = "Debug Logging",
                        desc = "Outputs detailed chain scoring and route placement logs to chat.",
                    },
                    openInspector = {
                        order = 4,
                        type = "execute",
                        name = "Open GuideWeaver Drawer (/gw)",
                        func = function()
                            if self.ToggleInspector then
                                self:ToggleInspector(true)
                            end
                        end,
                    },
                    resetOverrides = {
                        order = 5,
                        type = "execute",
                        name = "Clear Character Overrides",
                        desc = "Clears saved dismissals and quest choices for this character.",
                        func = function()
                            self:HandleSlashCommand("reset")
                        end,
                    },
                },
            },
        },
    }
end

function addon:SetupSettings()
    if not LibStub then return end
    local AceConfig = LibStub("AceConfig-3.0", true)
    local AceConfigDialog = LibStub("AceConfigDialog-3.0", true)
    if not (AceConfig and AceConfigDialog) then return end

    AceConfig:RegisterOptionsTable(addonName, function()
        return self:GetOptionsTable()
    end)

    local ok, frameOrCategory, categoryId = pcall(AceConfigDialog.AddToBlizOptions, AceConfigDialog, addonName, "GuideWeaver")
    if ok then
        self.optionsFrame = frameOrCategory
        self.optionsCategoryId = categoryId
    end

    local AceDBOptions = LibStub("AceDBOptions-3.0", true)
    if AceDBOptions and self.db then
        local profileOpts = AceDBOptions:GetOptionsTable(self.db)
        AceConfig:RegisterOptionsTable(addonName .. "_Profiles", profileOpts)
        pcall(AceConfigDialog.AddToBlizOptions, AceConfigDialog, addonName .. "_Profiles", "Profiles", "GuideWeaver")
    end
end

function addon:OpenSettings()
    if _G.InCombatLockdown and _G.InCombatLockdown() then
        self:Notify("Cannot open settings during combat.")
        return
    end
    local AceConfigDialog = LibStub and LibStub("AceConfigDialog-3.0", true)
    if _G.Settings and _G.Settings.OpenToCategory and self.optionsCategoryId then
        local ok = pcall(_G.Settings.OpenToCategory, self.optionsCategoryId)
        if ok then return end
    end
    if AceConfigDialog then
        AceConfigDialog:Open(addonName)
    else
        self:Notify("AceConfigDialog-3.0 not loaded; use /rxpbq to toggle chains or Stock Preview.")
    end
end
